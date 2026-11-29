#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Compose raw simulator screenshots into App Store Connect marketing screenshots.

Reads   build/appstore-screenshots/raw/<device>/<lang>/<screen>.png
Writes  build/appstore-screenshots/final/<lang>/<device>/<screen>.png

style.mode "plain" (default, like the current App Store listing) outputs the
full-screen capture; "framed" adds a device frame, background and captions.
Every output has exactly the pixel size App Store Connect expects for that
display class (see config.json) and is saved as RGB PNG without alpha channel.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def hex_color(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def load_font(candidates: list[str], size: int) -> ImageFont.FreeTypeFont:
    for path in candidates:
        if Path(path).exists():
            font = ImageFont.truetype(path, size)
            # San Francisco is a variable font: pick the bold instance if available
            try:
                font.set_variation_by_name("Bold")
            except (OSError, ValueError, AttributeError):
                pass
            return font
    return ImageFont.load_default(size)


def gradient(size: tuple[int, int], stops: list[str]) -> Image.Image:
    """Diagonal gradient (top left to bottom right) through the given colour stops."""
    width, height = size
    colors = [hex_color(c) for c in stops]
    # render small and scale up: smooth, and fast for 3000 px canvases
    small_w, small_h = 64, max(2, round(64 * height / width))
    small = Image.new("RGB", (small_w, small_h))
    for y in range(small_h):
        for x in range(small_w):
            t = (x / (small_w - 1) + y / (small_h - 1)) / 2
            pos = t * (len(colors) - 1)
            i = min(int(pos), len(colors) - 2)
            f = pos - i
            small.putpixel((x, y), tuple(round(a + (b - a) * f) for a, b in zip(colors[i], colors[i + 1])))
    return small.resize(size, Image.BICUBIC)


def add_glows(canvas: Image.Image, glows: list[dict]) -> Image.Image:
    """Large, very soft colour blobs (positions and radius relative to the canvas)."""
    width, height = canvas.size
    unit = min(width, height)
    for glow in glows:
        layer = Image.new("RGB", canvas.size, hex_color(glow["color"]))
        mask = Image.new("L", canvas.size, 0)
        cx, cy, r = glow["x"] * width, glow["y"] * height, glow["radius"] * unit
        ImageDraw.Draw(mask).ellipse((cx - r, cy - r, cx + r, cy + r), fill=round(255 * glow.get("opacity", 0.4)))
        # blur on a downscaled mask: same look, a fraction of the time
        scale = 8
        mask = mask.resize((width // scale, height // scale), Image.BILINEAR) \
                   .filter(ImageFilter.GaussianBlur(r / scale * 0.6)) \
                   .resize(canvas.size, Image.BILINEAR)
        canvas.paste(layer, (0, 0), mask)
    return canvas


def parse_markup(text: str) -> list[tuple[str, bool]]:
    """'All your *bread recipes*' -> [('All', False), ('your', False), ('bread', True), ('recipes', True)]"""
    words, highlighted = [], False
    for part in re.split(r"(\*)", text):
        if part == "*":
            highlighted = not highlighted
        else:
            words += [(word, highlighted) for word in part.split()]
    return words


def wrap_words(draw: ImageDraw.ImageDraw, words: list[tuple[str, bool]], font: ImageFont.FreeTypeFont,
               max_width: int) -> list[list[tuple[str, bool]]]:
    lines: list[list[tuple[str, bool]]] = [[]]
    for word in words:
        candidate = lines[-1] + [word]
        if lines[-1] and draw.textlength(" ".join(w for w, _ in candidate), font=font) > max_width:
            lines.append([word])
        else:
            lines[-1] = candidate
    lines = [line for line in lines if line]
    if len(lines) == 2:
        # balance two lines instead of leaving a single word on the second one
        def width(ws):
            return draw.textlength(" ".join(w for w, _ in ws), font=font)
        best = min(range(1, len(words)), key=lambda i: max(width(words[:i]), width(words[i:])))
        if max(width(words[:best]), width(words[best:])) <= max_width:
            lines = [words[:best], words[best:]]
    return lines


def fit_words(draw: ImageDraw.ImageDraw, words: list[tuple[str, bool]], fonts: list[str], max_width: int,
              start_size: int, min_size: int, max_lines: int):
    """Largest font size at which the words fit into `max_lines` lines."""
    size = start_size
    while True:
        font = load_font(fonts, size)
        lines = wrap_words(draw, words, font, max_width)
        fits = len(lines) <= max_lines and all(
            draw.textlength(" ".join(w for w, _ in line), font=font) <= max_width for line in lines)
        if fits or size <= min_size:
            return font, lines
        size -= max(1, size // 40)


def draw_words(draw: ImageDraw.ImageDraw, lines, font: ImageFont.FreeTypeFont, center_x: int, top: int,
               color: tuple, highlight: tuple, line_spacing: float = 1.08) -> int:
    ascent, descent = font.getmetrics()
    line_height = round((ascent + descent) * line_spacing)
    space = draw.textlength(" ", font=font)
    y = top
    for line in lines:
        total = draw.textlength(" ".join(w for w, _ in line), font=font)
        x = center_x - total / 2
        for word, highlighted in line:
            draw.text((x, y), word, font=font, fill=highlight if highlighted else color)
            x += draw.textlength(word, font=font) + space
        y += line_height
    return y


def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    # draw at 3x and downsample for smooth anti-aliased corners
    scale = 3
    big = Image.new("L", (size[0] * scale, size[1] * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1),
                                          radius=radius * scale, fill=255)
    return big.resize(size, Image.LANCZOS)


def device_frame(screen: Image.Image, device: dict, style: dict) -> Image.Image:
    """The screen inside a device: metal edge, black bezel, side buttons, Dynamic Island. RGBA."""
    sw, sh = screen.size
    bezel = max(4, round(sw * device.get("bezel", 0.03)))
    edge = max(3, round(bezel * 0.45))                    # metal band around the bezel
    button_depth = max(3, round(edge * 0.9))
    screen_radius = round(sw * device.get("screen_corner_radius", 0.1))
    inner_w, inner_h = sw + 2 * bezel, sh + 2 * bezel
    outer_w, outer_h = inner_w + 2 * edge, inner_h + 2 * edge
    pad = button_depth                                    # room for the buttons on both sides
    frame = Image.new("RGBA", (outer_w + 2 * pad, outer_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(frame)

    # side buttons (drawn first, the body covers their inner half)
    metal_dark = hex_color(style.get("frame_metal_dark", "#3A3A3F"))
    button_radius = button_depth
    portrait = sh >= sw
    if device.get("buttons", True):
        if portrait:   # action + volume buttons left, side button right (iPhone style)
            for top, length in ((0.17, 0.045), (0.25, 0.08), (0.345, 0.08)):
                y0 = round(outer_h * top)
                draw.rounded_rectangle((0, y0, pad + edge, y0 + round(outer_h * length)), button_radius, fill=metal_dark)
            y0 = round(outer_h * 0.27)
            draw.rounded_rectangle((pad + outer_w - edge, y0, frame.width - 1, y0 + round(outer_h * 0.12)),
                                   button_radius, fill=metal_dark)

    # metal band with a light top-left and darker bottom-right
    body = gradient((outer_w, outer_h), [style.get("frame_metal_light", "#8E8E95"), style.get("frame_metal_dark", "#3A3A3F")])
    outer_radius = screen_radius + bezel + edge
    frame.paste(body, (pad, 0), rounded_mask((outer_w, outer_h), outer_radius))
    # black bezel
    bezel_layer = Image.new("RGB", (inner_w, inner_h), hex_color(style.get("frame_bezel", "#0B0B0D")))
    frame.paste(bezel_layer, (pad + edge, edge), rounded_mask((inner_w, inner_h), screen_radius + bezel))
    # screen
    frame.paste(screen.convert("RGB"), (pad + edge + bezel, edge + bezel), rounded_mask((sw, sh), screen_radius))

    # Dynamic Island (simulator screenshots don't contain it)
    if device.get("dynamic_island") and portrait:
        iw, ih = round(sw * 0.31), round(sw * 0.09)
        ix = pad + edge + bezel + (sw - iw) // 2
        iy = edge + bezel + round(sw * 0.03)
        island = Image.new("RGB", (iw, ih), (0, 0, 0))
        frame.paste(island, (ix, iy), rounded_mask((iw, ih), ih // 2))
    return frame


def compose(raw: Image.Image, canvas_size: tuple[int, int], device: dict, style: dict,
            caption: str, subtitle: str) -> Image.Image:
    """Marketing screenshot: brand gradient, soft glows, headline with highlighted words and
    the screen in a device frame that runs off the bottom edge."""
    width, height = canvas_size
    canvas = gradient(canvas_size, style["background"])
    canvas = add_glows(canvas, style.get("glows", []))
    draw = ImageDraw.Draw(canvas)
    fonts = style["fonts"]
    landscape = width > height

    # --- headline and subtitle ------------------------------------------------
    unit = min(width, height * 0.62)
    margin_x = round(width * (0.1 if landscape else 0.08))
    text_width = width - 2 * margin_x
    top = round(height * (0.055 if landscape else 0.05))
    caption_font, caption_lines = fit_words(draw, parse_markup(caption), fonts, text_width,
                                            round(unit * 0.105), round(unit * 0.06), max_lines=2)
    y = draw_words(draw, caption_lines, caption_font, width // 2, top,
                   hex_color(style["caption_color"]), hex_color(style["highlight_color"]))
    if subtitle:
        sub_font, sub_lines = fit_words(draw, parse_markup(subtitle), [style.get("subtitle_font", fonts[0])] + fonts,
                                        text_width, round(unit * 0.046), round(unit * 0.032), max_lines=2)
        y = draw_words(draw, sub_lines, sub_font, width // 2, y + round(unit * 0.015),
                       hex_color(style["subtitle_color"]), hex_color(style["highlight_color"]), 1.15)
    device_top = y + round(height * 0.04)

    # --- device ----------------------------------------------------------------
    raw = raw.convert("RGB")
    bleed = device.get("bleed", 0.12)        # share of the device that runs off the bottom edge
    max_w = width * (0.72 if landscape else 0.8)
    max_h = (height - device_top) / (1 - bleed)
    bezel_ratio = device.get("bezel", 0.03)
    scale = min(max_w / (raw.width * (1 + 2.9 * bezel_ratio)),
                max_h / (raw.height + 2.9 * bezel_ratio * raw.width))
    screen = raw.resize((round(raw.width * scale), round(raw.height * scale)), Image.LANCZOS)
    frame = device_frame(screen, device, style)
    left = (width - frame.width) // 2

    # soft shadow below the device
    shadow_alpha = frame.getchannel("A").point(lambda a: round(a * style.get("shadow_opacity", 0.45)))
    shadow = Image.new("L", canvas_size, 0)
    offset = round(frame.height * 0.02)
    shadow.paste(shadow_alpha, (left, device_top + offset))
    blur = frame.width * 0.035
    shadow = shadow.resize((width // 4, height // 4), Image.BILINEAR) \
                   .filter(ImageFilter.GaussianBlur(blur / 4)).resize(canvas_size, Image.BILINEAR)
    canvas.paste(Image.new("RGB", canvas_size, hex_color(style.get("shadow_color", "#0B0F2E"))), (0, 0), shadow)

    canvas.paste(frame, (left, device_top), frame)   # parts below the canvas are simply cut off
    return canvas


def plain(raw: Image.Image, canvas_size: tuple[int, int]) -> Image.Image:
    """Full-screen screenshot without frame or caption (style of the current App Store listing).

    The raw capture is scaled to the target width. If the aspect ratio differs (e.g. a
    fallback device was captured), the bottom is cropped or padded with the colour of the
    capture's last row so the status bar and navigation bar always stay intact.
    """
    width, height = canvas_size
    raw = raw.convert("RGB")
    scaled = raw.resize((width, round(raw.height * width / raw.width)), Image.LANCZOS)
    if scaled.height >= height:
        return scaled.crop((0, 0, width, height))
    bottom_row = scaled.crop((0, scaled.height - 1, width, scaled.height)).resize((1, 1), Image.BOX)
    canvas = Image.new("RGB", canvas_size, bottom_row.getpixel((0, 0)))
    canvas.paste(scaled, (0, 0))
    return canvas


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--config", type=Path, default=HERE / "config.json")
    parser.add_argument("--raw", type=Path, default=ROOT / "build" / "appstore-screenshots" / "raw")
    parser.add_argument("--out", type=Path, default=ROOT / "build" / "appstore-screenshots" / "final")
    parser.add_argument("--devices", nargs="*", help="only these device keys")
    parser.add_argument("--mode", choices=["plain", "framed"],
                        help="override style.mode from config.json")
    parser.add_argument("--languages", nargs="*", help="only these languages")
    args = parser.parse_args()

    config = json.loads(args.config.read_text())
    style = config["style"]
    mode = args.mode or style.get("mode", "framed")
    languages = args.languages or config["languages"]
    devices = {k: v for k, v in config["devices"].items() if not args.devices or k in args.devices}

    written, missing = 0, []
    for key, device in devices.items():
        size = tuple(device["size"])
        if device.get("orientation") == "landscape":
            size = (max(size), min(size))
        source_key = key if (args.raw / key).is_dir() else device.get("fallback")
        if not source_key or not (args.raw / source_key).is_dir():
            missing.append(f"{key}: no raw screenshots in {args.raw / key}")
            continue
        if source_key != key:
            print(f"note: {key} uses raw screenshots of {source_key} (no dedicated simulator capture)")

        for lang in languages:
            for screen in config["screens"]:
                raw_path = args.raw / source_key / lang / f"{screen['id']}.png"
                if not raw_path.exists():
                    missing.append(str(raw_path))
                    continue
                # landscape iPad captures are stored rotated with an EXIF orientation
                raw = ImageOps.exif_transpose(Image.open(raw_path))
                if mode == "framed":
                    image = compose(raw, size, device, style,
                                    screen["caption"].get(lang, screen["caption"].get("en", "")),
                                    screen.get("subtitle", {}).get(lang, ""))
                else:
                    image = plain(raw, size)
                assert image.size == size and image.mode == "RGB"
                out_path = args.out / lang / key / f"{screen['id']}.png"
                out_path.parent.mkdir(parents=True, exist_ok=True)
                image.save(out_path, "PNG")
                written += 1

    print(f"wrote {written} screenshots to {args.out}")
    for item in missing:
        print(f"missing: {item}", file=sys.stderr)
    return 0 if written else 1


if __name__ == "__main__":
    sys.exit(main())
