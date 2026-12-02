#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Apple's product bezels (Apple Design Resources) for the device frames.

The bezels may only be used for mock-ups of apps for Apple's platforms and may not be
redistributed, so they are not in the repository: the archive named in config.json's
"bezel_downloads" is downloaded on first use, only the PNGs the devices need are
extracted into build/appstore-screenshots/bezels/, and the disk image is deleted again. The disk image is opened with
hdiutil on macOS and with 7-Zip (7z / 7zz) elsewhere.

    python3 scripts/screenshots/bezels.py      # downloads every bezel config.json uses
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CACHE = ROOT / "build" / "appstore-screenshots" / "bezels"


class BezelUnavailable(Exception):
    pass


def _download(url: str, target: Path) -> None:
    print(f"downloading {url}")
    partial = target.with_suffix(".partial")
    with urllib.request.urlopen(url) as response, partial.open("wb") as out:
        shutil.copyfileobj(response, out, 1 << 20)
    partial.rename(target)


def _extract(archive: Path, names: list[str], folder: Path) -> None:
    """Copies the files called `names` (anywhere in the disk image) into `folder`."""
    def copy_from(root: Path) -> None:
        for name in names:
            found = next(root.rglob(name), None)
            if found is None:
                raise BezelUnavailable(f"{name} is not in {archive.name}")
            shutil.copyfile(found, folder / name)

    if shutil.which("hdiutil"):
        with tempfile.TemporaryDirectory() as mount:
            subprocess.run(["hdiutil", "attach", "-nobrowse", "-readonly", "-noverify", "-quiet",
                            "-mountpoint", mount, str(archive)], check=True)
            try:
                copy_from(Path(mount))
            finally:
                subprocess.run(["hdiutil", "detach", "-quiet", mount], check=False)
        return
    seven_zip = shutil.which("7zz") or shutil.which("7z")
    if not seven_zip:
        raise BezelUnavailable("can't open the disk image: neither hdiutil nor 7-Zip (7z/7zz) is installed")
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run([seven_zip, "x", "-y", f"-o{temp}", str(archive), "-r", *[f"*/{name}" for name in names]],
                       check=True, stdout=subprocess.DEVNULL)
        copy_from(Path(temp))


def bezel_path(config: dict, spec: dict) -> Path:
    """The PNG of a device's "apple_bezel" ({"download": key of bezel_downloads, "file": name}),
    downloaded and extracted if needed. All PNGs config.json uses from the same download are
    extracted at once, then the disk image is deleted (they are hundreds of MB)."""
    downloads = config.get("bezel_downloads", {})
    if spec["download"] not in downloads:
        raise BezelUnavailable(f"no bezel_downloads entry '{spec['download']}' in config.json")
    url = downloads[spec["download"]]
    folder = CACHE / spec["download"]
    target = folder / spec["file"]
    if target.exists():
        return target
    folder.mkdir(parents=True, exist_ok=True)
    archive = folder / Path(url).name
    wanted = sorted({device["apple_bezel"]["file"] for device in config["devices"].values()
                     if device.get("apple_bezel", {}).get("download") == spec["download"]} | {spec["file"]})
    missing = [name for name in wanted if not (folder / name).exists()]
    try:
        if not archive.exists():
            _download(url, archive)
        _extract(archive, missing, folder)
    except (OSError, subprocess.CalledProcessError) as error:
        raise BezelUnavailable(f"{spec['file']}: {error}") from error
    archive.unlink()
    return target


def screen_area(bezel: Image.Image) -> tuple[tuple[int, int, int, int], Image.Image]:
    """The screen cutout: the transparent area around the centre of the bezel.

    Returns its bounding box and a mask (the size of the bezel) that is white inside it.
    Opaque parts inside the cutout, like the camera, are not part of the mask; the bezel
    is drawn over the screen anyway."""
    alpha = bezel.getchannel("A")
    region = alpha.point(lambda a: 255 if a < 250 else 0)   # transparent and nearly so
    center = (bezel.width // 2, bezel.height // 2)
    if region.getpixel(center) != 255:
        raise BezelUnavailable("the centre of the bezel isn't transparent, it has no screen there")
    ImageDraw.floodfill(region, center, 128)
    mask = region.point(lambda v: 255 if v == 128 else 0)
    box = mask.getbbox()
    assert box is not None
    return box, mask


def main() -> int:
    config = json.loads((HERE / "config.json").read_text())
    for key, device in config["devices"].items():
        spec = device.get("apple_bezel")
        if spec:
            path = bezel_path(config, spec)
            box, _ = screen_area(Image.open(path).convert("RGBA"))
            print(f"{key}: {path.name}, screen {box[2] - box[0]} × {box[3] - box[1]} at {box[:2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
