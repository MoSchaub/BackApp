#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Compose raw simulator screenshots into App Store Connect marketing screenshots.

Reads   build/appstore-screenshots/raw/<device>/<lang>/<screen>.png
Writes  build/appstore-screenshots/final/<lang>/<device>/<screen>.png

"framed" (default) puts the screen into a device frame on a soft background under a
large headline; a screen can show a second screen behind it ("companion"), the
app icon above the headline ("icon"), or the light and dark appearance side by side
("appearance": "split" in one device, "pair" in two; the dark captures are in
raw/<device>/<lang>/dark/). The look is chosen from "styles" in
config.json ("style" or --style). "plain" outputs the full-screen capture.
Every output has exactly the pixel size App Store Connect expects for that
display class (see config.json) and is saved as RGB PNG without alpha channel.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont, ImageOps

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def hex_color(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def load_font(candidates: list[str], size: int, variation: str | None = "Bold") -> ImageFont.FreeTypeFont:
    for path in candidates:
        if Path(path).exists():
            font = ImageFont.truetype(path, size)
            # San Francisco and New York are variable fonts: pick the wanted instance
            if variation:
                try:
                    font.set_variation_by_name(variation)
                except (OSError, ValueError, AttributeError):
                    pass
            return font
    return ImageFont.load_default(size)


def gradient(size: tuple[int, int], stops: list[str], direction: str = "diagonal") -> Image.Image:
    """Gradient through the given colour stops, top left to bottom right or top to bottom."""
    width, height = size
    colors = [hex_color(c) for c in stops]
    # render small and scale up: smooth, and fast for 3000 px canvases
    small_w, small_h = 64, max(2, round(64 * height / width))
    small = Image.new("RGB", (small_w, small_h))
    for y in range(small_h):
        for x in range(small_w):
            if direction == "vertical":
                t = y / (small_h - 1)
            else:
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


def add_grain(canvas: Image.Image, amount: float) -> Image.Image:
    """Fine paper-like noise, so large soft gradients don't look flat or band."""
    if amount <= 0:
        return canvas
    noise = Image.effect_noise(canvas.size, 64).convert("RGB")   # grey noise around 128
    grainy = ImageChops.overlay(canvas, noise)
    return Image.blend(canvas, grainy, amount)


# --- text ---------------------------------------------------------------------

class Fonts:
    """Regular and highlight font of a text block (highlighted words can use another face)."""

    def __init__(self, regular: ImageFont.FreeTypeFont, highlight: ImageFont.FreeTypeFont):
        self.regular, self.highlight = regular, highlight

    def of(self, highlighted: bool) -> ImageFont.FreeTypeFont:
        return self.highlight if highlighted else self.regular


def parse_markup(text: str) -> list[tuple[str, bool]]:
    """'All your *bread recipes*' -> [('All', False), ('your', False), ('bread', True), ('recipes', True)]"""
    words, highlighted = [], False
    for part in re.split(r"(\*)", text):
        if part == "*":
            highlighted = not highlighted
        else:
            words += [(word, highlighted) for word in part.split()]
    return words


def line_width(draw: ImageDraw.ImageDraw, words: list[tuple[str, bool]], fonts: Fonts) -> float:
    if not words:
        return 0
    space = draw.textlength(" ", font=fonts.regular)
    return sum(draw.textlength(w, font=fonts.of(h)) for w, h in words) + space * (len(words) - 1)


def wrap_words(draw: ImageDraw.ImageDraw, words: list[tuple[str, bool]], fonts: Fonts,
               max_width: int) -> list[list[tuple[str, bool]]]:
    lines: list[list[tuple[str, bool]]] = [[]]
    for word in words:
        candidate = lines[-1] + [word]
        if lines[-1] and line_width(draw, candidate, fonts) > max_width:
            lines.append([word])
        else:
            lines[-1] = candidate
    lines = [line for line in lines if line]
    if len(lines) == 2:
        # balance two lines instead of leaving a single word on the second one
        best = min(range(1, len(words)), key=lambda i: max(line_width(draw, words[:i], fonts),
                                                           line_width(draw, words[i:], fonts)))
        if max(line_width(draw, words[:best], fonts), line_width(draw, words[best:], fonts)) <= max_width:
            lines = [words[:best], words[best:]]
    return lines


def fit_words(draw: ImageDraw.ImageDraw, words: list[tuple[str, bool]], font_spec: dict, max_width: int,
              start_size: int, min_size: int, max_lines: int):
    """Largest font size at which the words fit into `max_lines` lines."""
    size = start_size
    while True:
        fonts = Fonts(load_font(font_spec["regular"], size, font_spec.get("variation")),
                      load_font(font_spec["highlight"], size, font_spec.get("highlight_variation")))
        lines = wrap_words(draw, words, fonts, max_width)
        fits = len(lines) <= max_lines and all(line_width(draw, line, fonts) <= max_width for line in lines)
        if fits or size <= min_size:
            return fonts, lines
        size -= max(1, size // 40)


def draw_words(draw: ImageDraw.ImageDraw, lines, fonts: Fonts, center_x: int, top: int,
               color: tuple, highlight: tuple, line_spacing: float = 1.08) -> int:
    """Centred lines; words of both fonts share the baseline. Returns the bottom."""
    ascent, descent = fonts.regular.getmetrics()
    line_height = round((ascent + descent) * line_spacing)
    space = draw.textlength(" ", font=fonts.regular)
    y = top
    for line in lines:
        x = center_x - line_width(draw, line, fonts) / 2
        for word, highlighted in line:
            font = fonts.of(highlighted)
            draw.text((x, y + ascent), word, font=font, fill=highlight if highlighted else color, anchor="ls")
            x += draw.textlength(word, font=font) + space
        y += line_height
    return y


def font_spec(style: dict, role: str) -> dict:
    """Font lists of a text role ('caption' or 'subtitle'), falling back to the shared 'fonts'."""
    regular = style.get(f"{role}_fonts") or style["fonts"]
    return {"regular": regular,
            "variation": style.get(f"{role}_weight", "Bold"),
            "highlight": style.get(f"{role}_highlight_fonts") or regular,
            "highlight_variation": style.get(f"{role}_highlight_weight", style.get(f"{role}_weight", "Bold"))}


# --- device -------------------------------------------------------------------

def rounded_mask(size: tuple[int, int], radius: int) -> Image.Image:
    # draw at 3x and downsample for smooth anti-aliased corners
    scale = 3
    big = Image.new("L", (size[0] * scale, size[1] * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1),
                                          radius=radius * scale, fill=255)
    return big.resize(size, Image.LANCZOS)


def device_frame(screen: Image.Image, device: dict, style: dict) -> Image.Image:
    """The screen inside a device: metal edge, black bezel, side buttons, camera and, for
    foldables, the hinge. RGBA.

    device keys: "camera" ("dynamic_island", "punch_hole" or none; "dynamic_island": true
    still works), "camera_x" (its centre, relative to the screen width), "buttons"
    (true/"iphone": action and volume left, side button right; "right": all on the right;
    false), "hinge" (a fold across the middle of an unfolded foldable)."""
    sw, sh = screen.size
    bezel = max(4, round(sw * device.get("bezel", 0.03) * style.get("bezel_scale", 1)))
    edge = max(3, round(bezel * style.get("edge_ratio", 0.45)))   # metal band around the bezel
    button_depth = max(3, round(edge * 0.9))
    screen_radius = round(sw * device.get("screen_corner_radius", 0.1))
    inner_w, inner_h = sw + 2 * bezel, sh + 2 * bezel
    outer_w, outer_h = inner_w + 2 * edge, inner_h + 2 * edge
    pad = button_depth                                    # room for the buttons on both sides
    frame = Image.new("RGBA", (outer_w + 2 * pad, outer_h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(frame)
    ox, oy = pad, 0                                       # top left of the body
    metal_dark = hex_color(style.get("frame_metal_dark", "#3A3A3F"))
    portrait = sh >= sw
    hinge = device.get("hinge", False)

    # side buttons (drawn first, the body covers their inner half)
    buttons = device.get("buttons", True)
    if buttons and portrait:
        left_side = [(0.17, 0.045), (0.25, 0.08), (0.345, 0.08)]
        right_side = [(0.27, 0.12)]
        if buttons == "right":            # e.g. a foldable: volume and side button on the right
            left_side, right_side = [], [(0.16, 0.1), (0.3, 0.07), (0.39, 0.07)]
        for top, length in left_side:
            y0 = oy + round(outer_h * top)
            draw.rounded_rectangle((0, y0, ox + edge, y0 + round(outer_h * length)), button_depth, fill=metal_dark)
        for top, length in right_side:
            y0 = oy + round(outer_h * top)
            draw.rounded_rectangle((ox + outer_w - edge, y0, frame.width - 1, y0 + round(outer_h * length)),
                                   button_depth, fill=metal_dark)

    # metal band with a light top-left and darker bottom-right
    body = gradient((outer_w, outer_h), [style.get("frame_metal_light", "#8E8E95"),
                                         style.get("frame_metal_dark", "#3A3A3F")])
    outer_radius = screen_radius + bezel + edge
    frame.paste(body, (ox, oy), rounded_mask((outer_w, outer_h), outer_radius))
    if hinge:
        # the two halves meet in the middle of the metal band
        x = ox + outer_w // 2
        width = max(2, edge // 2)
        draw.rectangle((x - width, oy, x + width, oy + edge), fill=metal_dark)
        draw.rectangle((x - width, oy + outer_h - edge, x + width, oy + outer_h - 1), fill=metal_dark)
    # black bezel
    bezel_layer = Image.new("RGB", (inner_w, inner_h), hex_color(style.get("frame_bezel", "#0B0B0D")))
    frame.paste(bezel_layer, (ox + edge, oy + edge), rounded_mask((inner_w, inner_h), screen_radius + bezel))
    # screen
    sx, sy = ox + edge + bezel, oy + edge + bezel
    frame.paste(screen.convert("RGB"), (sx, sy), rounded_mask((sw, sh), screen_radius))

    if hinge:
        # the crease: a faint shadow and highlight down the middle of the screen
        crease_w = max(6, round(sw * 0.025))
        crease = Image.new("L", (crease_w, 1))
        for x in range(crease_w):
            t = (x / (crease_w - 1)) * 2 - 1           # -1 … 1
            crease.putpixel((x, 0), round(255 * max(0.0, 1 - abs(t)) ** 2))
        crease = crease.resize((crease_w, sh))
        cx = sx + (sw - crease_w) // 2
        shade = Image.new("RGB", (crease_w, sh), (0, 0, 0))
        frame.paste(shade, (cx - crease_w // 4, sy), crease.point(lambda a: round(a * 0.16)))
        light = Image.new("RGB", (crease_w, sh), (255, 255, 255))
        frame.paste(light, (cx + crease_w // 4, sy), crease.point(lambda a: round(a * 0.12)))

    # camera (simulator screenshots don't contain it)
    camera = device.get("camera") or ("dynamic_island" if device.get("dynamic_island") else None)
    if camera == "dynamic_island" and portrait:
        iw, ih = round(sw * 0.31), round(sw * 0.09)
        ix = sx + (sw - iw) // 2
        iy = sy + round(sw * 0.03)
        island = Image.new("RGB", (iw, ih), (0, 0, 0))
        frame.paste(island, (ix, iy), rounded_mask((iw, ih), ih // 2))
    elif camera == "punch_hole":
        d = max(6, round(min(sw, sh) * device.get("camera_size", 0.035)))
        cx = sx + round(sw * device.get("camera_x", 0.5)) - d // 2
        cy = sy + round(min(sw, sh) * 0.03)
        lens = Image.new("RGB", (d, d), (0, 0, 0))
        frame.paste(lens, (cx, cy), rounded_mask((d, d), d // 2))
        # a faint reflection on the lens
        glint = max(2, d // 4)
        frame.paste(Image.new("RGB", (glint, glint), (40, 44, 60)), (cx + d // 4, cy + d // 4),
                    rounded_mask((glint, glint), glint // 2))
    return frame


def split_screen(light: Image.Image, dark: Image.Image, slant: float = 0.12) -> Image.Image:
    """Light appearance on the left, dark on the right, divided by a slanted line."""
    light = light.convert("RGB")
    dark = dark.convert("RGB").resize(light.size, Image.LANCZOS)
    w, h = light.size
    scale = 3   # anti-aliased edge
    mask = Image.new("L", (w * scale, h * scale), 0)
    top_x, bottom_x = (0.5 + slant) * w * scale, (0.5 - slant) * w * scale
    ImageDraw.Draw(mask).polygon([(top_x, 0), (w * scale, 0), (w * scale, h * scale), (bottom_x, h * scale)],
                                 fill=255)
    result = light.copy()
    result.paste(dark, (0, 0), mask.resize((w, h), Image.LANCZOS))
    return result


def framed_device(raw: Image.Image, device: dict, style: dict, max_w: float, max_h: float) -> Image.Image:
    """The raw screen in its device frame, as large as fits into max_w × max_h."""
    raw = raw.convert("RGB")
    bezel_ratio = device.get("bezel", 0.03) * style.get("bezel_scale", 1)
    extra = 2 * bezel_ratio * (1 + style.get("edge_ratio", 0.45)) + 0.02   # bezel, edge and buttons
    scale = min(max_w / (raw.width * (1 + extra)), max_h / (raw.height + extra * raw.width))
    screen = raw.resize((round(raw.width * scale), round(raw.height * scale)), Image.LANCZOS)
    return device_frame(screen, device, style)


def drop_shadow(canvas: Image.Image, frame: Image.Image, position: tuple[int, int], style: dict) -> None:
    """Soft shadow of the device, a bit below it."""
    width, height = canvas.size
    left, top = position
    shadow_alpha = frame.getchannel("A").point(lambda a: round(a * style.get("shadow_opacity", 0.45)))
    shadow = Image.new("L", canvas.size, 0)
    shadow.paste(shadow_alpha, (left, top + round(frame.height * style.get("shadow_offset", 0.02))))
    blur = frame.width * style.get("shadow_blur", 0.035)
    shadow = shadow.resize((max(1, width // 4), max(1, height // 4)), Image.BILINEAR) \
                   .filter(ImageFilter.GaussianBlur(blur / 4)).resize(canvas.size, Image.BILINEAR)
    canvas.paste(Image.new("RGB", canvas.size, hex_color(style.get("shadow_color", "#0B0F2E"))), (0, 0), shadow)


def app_icon(path: Path, size: int) -> Image.Image:
    """The app icon with the iOS corner radius. RGBA."""
    icon = Image.open(path).convert("RGB").resize((size, size), Image.LANCZOS)
    result = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    result.paste(icon, (0, 0), rounded_mask((size, size), round(size * 0.225)))
    return result


# --- composition --------------------------------------------------------------

def compose(raw: Image.Image, canvas_size: tuple[int, int], device: dict, style: dict,
            caption: str, subtitle: str, companion: Image.Image | None = None,
            companion_side: str = "left", icon: Path | None = None) -> Image.Image:
    """Marketing screenshot: soft background, headline (highlighted words in their own colour
    and face), optional subtitle and app icon, and the screen in a device frame that runs
    off the bottom edge, optionally with a second screen behind it."""
    width, height = canvas_size
    canvas = gradient(canvas_size, style["background"], style.get("background_direction", "diagonal"))
    canvas = add_glows(canvas, style.get("glows", []))
    canvas = add_grain(canvas, style.get("grain", 0))
    draw = ImageDraw.Draw(canvas)
    landscape = width > height
    sizes = style.get("text_sizes", {})

    # --- icon, headline and subtitle -------------------------------------------
    unit = min(width, height * 0.62)
    margin_x = round(width * (0.1 if landscape else 0.07))
    text_width = width - 2 * margin_x
    y = round(height * (0.05 if landscape else 0.045))
    if icon and icon.exists():
        icon_image = app_icon(icon, round(unit * sizes.get("icon", 0.16)))
        position = ((width - icon_image.width) // 2, y)
        drop_shadow(canvas, icon_image, position, {**style, "shadow_blur": 0.12, "shadow_offset": 0.06,
                                                   "shadow_opacity": style.get("shadow_opacity", 0.45) * 0.8})
        canvas.paste(icon_image, position, icon_image)
        y += icon_image.height + round(unit * 0.035)
    caption_fonts, caption_lines = fit_words(draw, parse_markup(caption), font_spec(style, "caption"), text_width,
                                             round(unit * sizes.get("caption", 0.105)),
                                             round(unit * sizes.get("caption_min", 0.06)), max_lines=2)
    y = draw_words(draw, caption_lines, caption_fonts, width // 2, y,
                   hex_color(style["caption_color"]), hex_color(style["highlight_color"]),
                   style.get("caption_line_spacing", 1.08))
    if subtitle and style.get("subtitles", True):
        sub_fonts, sub_lines = fit_words(draw, parse_markup(subtitle), font_spec(style, "subtitle"), text_width,
                                         round(unit * sizes.get("subtitle", 0.046)),
                                         round(unit * sizes.get("subtitle_min", 0.032)), max_lines=2)
        y = draw_words(draw, sub_lines, sub_fonts, width // 2, y + round(unit * 0.02),
                       hex_color(style["subtitle_color"]), hex_color(style.get("subtitle_highlight_color",
                                                                               style["highlight_color"])), 1.15)
    device_top = y + round(height * 0.04)

    # --- devices ---------------------------------------------------------------
    bleed = device.get("bleed", 0.12)        # share of the device that runs off the bottom edge
    max_w = width * style.get("device_width_landscape" if landscape else "device_width", 0.72 if landscape else 0.8)
    max_h = (height - device_top) / (1 - bleed)

    if companion is None:
        frame = framed_device(raw, device, style, max_w, max_h)
        position = ((width - frame.width) // 2, device_top)
        drop_shadow(canvas, frame, position, style)
        canvas.paste(frame, position, frame)   # parts below the canvas are simply cut off
        return canvas

    # two devices: the companion behind, raised and to one side, the main screen in front, lower
    layout = style.get("companion", {})
    shift = width * layout.get("shift", 0.1)            # how far the devices move apart
    drop = height * layout.get("drop", 0.05)             # how much lower the front device starts
    front_scale = layout.get("front_scale", 0.88)       # narrower devices, so both show
    behind_scale = layout.get("scale", 0.94)             # the one behind is a bit smaller still
    front = framed_device(raw, device, style, max_w * front_scale, max_h - drop / (1 - bleed))
    back = framed_device(companion, device, style, max_w * front_scale * behind_scale, max_h * behind_scale)
    direction = -1 if companion_side == "left" else 1
    # keep the pair centred: the front device moves to the other side
    # the narrower devices sit lower, so they still run off the bottom edge
    front_top = max(round(device_top + drop), height - round(front.height * (1 - bleed)))
    back_pos = (round(width / 2 + direction * shift - back.width / 2), round(front_top - drop))
    front_pos = (round(width / 2 - direction * shift * 0.8 - front.width / 2), front_top)
    drop_shadow(canvas, back, back_pos, style)
    canvas.paste(back, back_pos, back)
    drop_shadow(canvas, front, front_pos, {**style, "shadow_opacity": style.get("shadow_opacity", 0.45) * 1.3})
    canvas.paste(front, front_pos, front)
    return canvas


def plain(raw: Image.Image, canvas_size: tuple[int, int]) -> Image.Image:
    """Full-screen screenshot without frame or caption (style of the old App Store listing).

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


def resolve_style(config: dict, name: str | None) -> tuple[str, dict]:
    """The style dict by name from "styles" ("style" names the default); an inline "style"
    dict (older config) still works."""
    styles = config.get("styles", {})
    if isinstance(config.get("style"), dict) and not name:
        return "style", config["style"]
    name = name or config.get("style") or next(iter(styles), None)
    if name not in styles:
        raise SystemExit(f"unknown style '{name}', config.json has: {', '.join(styles) or 'none'}")
    return name, styles[name]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--config", type=Path, default=HERE / "config.json")
    parser.add_argument("--raw", type=Path, default=ROOT / "build" / "appstore-screenshots" / "raw")
    parser.add_argument("--out", type=Path, default=ROOT / "build" / "appstore-screenshots" / "final")
    parser.add_argument("--devices", nargs="*", help="only these device keys")
    parser.add_argument("--mode", choices=["plain", "framed"], help="override the mode from config.json")
    parser.add_argument("--style", help="a style from config.json's styles, default: config.json's style")
    parser.add_argument("--languages", nargs="*", help="only these languages")
    parser.add_argument("--screens", nargs="*", help="only these screen ids")
    args = parser.parse_args()

    config = json.loads(args.config.read_text())
    style_name, style = resolve_style(config, args.style)
    mode = args.mode or config.get("mode") or style.get("mode", "framed")
    languages = args.languages or config["languages"]
    devices = {k: v for k, v in config["devices"].items() if not args.devices or k in args.devices}
    screens = [s for s in config["screens"] if not args.screens or s["id"] in args.screens]
    icon = ROOT / style["icon"] if style.get("icon") else None
    if mode == "framed":
        print(f"style: {style_name}")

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

        def load(lang: str, screen_id: str, appearance: str = "light") -> Image.Image | None:
            path = raw_path(lang, screen_id, appearance)
            if not path.exists():
                return None
            # landscape iPad captures are stored rotated with an EXIF orientation
            return ImageOps.exif_transpose(Image.open(path))

        def raw_path(lang: str, screen_id: str, appearance: str = "light") -> Path:
            folder = args.raw / source_key / lang
            return (folder / "dark" if appearance == "dark" else folder) / f"{screen_id}.png"

        for lang in languages:
            for screen in screens:
                source = screen.get("screen", screen["id"])   # the captured screen to show
                appearance = screen.get("appearance")          # "split" or "pair": light and dark
                raw = load(lang, source)
                dark = load(lang, source, "dark") if appearance else None
                if raw is None or (appearance and dark is None and mode == "framed"):
                    missing.append(str(raw_path(lang, source, "dark" if raw else "light")))
                    continue
                if mode == "framed":
                    companion = screen.get("companion") or {}
                    companion_raw = load(lang, companion["screen"]) if companion.get("screen") else None
                    side = companion.get("side", "left")
                    if appearance == "split":
                        raw = split_screen(raw, dark, style.get("split_slant", 0.12))
                    elif appearance == "pair":     # light behind, dark in front
                        raw, companion_raw, side = dark, raw, screen.get("side", "left")
                    image = compose(raw, size, device, style,
                                    screen["caption"].get(lang, screen["caption"].get("en", "")),
                                    screen.get("subtitle", {}).get(lang, ""),
                                    companion=companion_raw, companion_side=side,
                                    icon=icon if screen.get("icon") else None)
                elif appearance:
                    continue   # a light/dark showcase needs the frame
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
