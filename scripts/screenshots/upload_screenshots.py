#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Upload the composed App Store screenshots to App Store Connect.

Reads   build/appstore-screenshots/final/<lang>/<device>/<n>_<screen>.png

For every language in config.json (mapped to an App Store Connect locale by
"app_store_locales") and every device with an "app_store_display_type", it replaces
the screenshots of that display type in the editable App Store version, in file order.
Devices without a display type and locales the version doesn't have are skipped.
"app_store_sets" puts screenshots of several devices into one display type, in the
listed order: the iPhone Duo has one type for its outer and inner display.

Uses the App Store Connect API with an API key (Users and Access > Integrations):
    ASC_KEY_ID        key ID
    ASC_ISSUER_ID     issuer ID
    ASC_PRIVATE_KEY   contents of the .p8 file, as text or base64 (or ASC_PRIVATE_KEY_PATH: its path)

    upload_screenshots.py --dry-run            # check files and mapping, no key needed
    upload_screenshots.py [--version 1.4] [--devices iphone_6_3 ipad_13]
"""

import argparse
import base64
import hashlib
import json
import os
import struct
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "com.moritzschaub.Back-App-iOS"
# versions whose screenshots can still be changed
EDITABLE_STATES = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}


def png_size(path: Path) -> tuple[int, int]:
    """width and height from the PNG header, without decoding the image"""
    with path.open("rb") as f:
        header = f.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG")
    return struct.unpack(">II", header[16:24])


def collect(config: dict, folder: Path, devices: list[str] | None) -> list[dict]:
    """the uploads: one entry per locale and device with its display type and ordered files"""
    locales = config.get("app_store_locales", {})
    uploads = []
    for lang in config["languages"]:
        locale = locales.get(lang)
        for key, device in config["devices"].items():
            if devices and key not in devices:
                continue
            files = sorted((folder / lang / key).glob("*.png"))
            if not files:
                continue
            display_type = device.get("app_store_display_type")
            problems = []
            if not locale:
                problems.append(f"no App Store Connect locale for '{lang}' in app_store_locales")
            if not display_type:
                in_set = next((name for name, screenshot_set in config.get("app_store_sets", {}).items()
                               if any(entry.startswith(key + "/") for entry in screenshot_set["screenshots"])), None)
                problems.append(f"part of the set {in_set}" if in_set else "no app_store_display_type")
            width, height = device["size"]
            expected = {(width, height), (height, width)}
            for file in files:
                if png_size(file) not in expected:
                    problems.append(f"{file.name} is {png_size(file)}, expected {width} × {height}")
            uploads.append({"lang": lang, "locale": locale, "device": key, "display_type": display_type,
                            "files": files, "problems": problems})
        for key, screenshot_set in config.get("app_store_sets", {}).items():
            entries = [entry.split("/", 1) for entry in screenshot_set["screenshots"]]
            if devices and key not in devices and not any(device in devices for device, _ in entries):
                continue
            files, problems = [], []
            if not locale:
                problems.append(f"no App Store Connect locale for '{lang}' in app_store_locales")
            for device, screen in entries:
                file = folder / lang / device / f"{screen}.png"
                if not file.exists():
                    problems.append(f"{device}/{file.name} is missing")
                    continue
                width, height = config["devices"][device]["size"]
                if png_size(file) not in {(width, height), (height, width)}:
                    problems.append(f"{device}/{file.name} is {png_size(file)}, expected {width} × {height}")
                files.append(file)
            if not files:
                continue
            uploads.append({"lang": lang, "locale": locale, "device": key,
                            "display_type": screenshot_set["display_type"], "files": files, "problems": problems})
    return uploads


class ApiError(SystemExit):
    """a failed App Store Connect request; stops the script unless caught"""

    def __init__(self, message: str, code: int):
        super().__init__(message)
        self.code = code


class UnsupportedDisplayType(Exception):
    pass


class AppStoreConnect:
    """minimal App Store Connect API client with a JSON web token from an API key"""

    def __init__(self, key_id: str, issuer_id: str, private_key: str):
        import jwt  # PyJWT, only needed for real uploads

        now = int(time.time())
        payload = {"iss": issuer_id, "iat": now, "exp": now + 19 * 60, "aud": "appstoreconnect-v1"}
        self.token = jwt.encode(payload, private_key, algorithm="ES256", headers={"kid": key_id, "typ": "JWT"})

    def request(self, method: str, path: str, body: dict | None = None) -> dict:
        url = path if path.startswith("https://") else API + path
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method, headers={
            "Authorization": f"Bearer {self.token}", "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request) as response:
                text = response.read()
        except urllib.error.HTTPError as error:
            raise ApiError(f"{method} {url} failed with {error.code}: {error.read().decode(errors='replace')}",
                           error.code)
        return json.loads(text) if text else {}

    def all(self, path: str) -> list[dict]:
        """GET with pagination"""
        items, url = [], path
        while url:
            page = self.request("GET", url)
            items += page.get("data", [])
            url = page.get("links", {}).get("next")
        return items


def editable_version(asc: AppStoreConnect, app_id: str, version_string: str | None) -> dict:
    versions = asc.all(f"/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=50")

    def state(version):
        attributes = version["attributes"]
        return attributes.get("appVersionState") or attributes.get("appStoreState")

    candidates = [v for v in versions if state(v) in EDITABLE_STATES
                  and (version_string is None or v["attributes"]["versionString"] == version_string)]
    if not candidates:
        listed = ", ".join(f"{v['attributes']['versionString']} ({state(v)})" for v in versions)
        raise SystemExit(f"no editable App Store version{' ' + version_string if version_string else ''}: {listed}")
    return candidates[0]


def replace_screenshots(asc: AppStoreConnect, localization_id: str, display_type: str, files: list[Path]):
    sets = asc.all(f"/appStoreVersionLocalizations/{localization_id}/appScreenshotSets")
    screenshot_set = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == display_type), None)
    if screenshot_set is None:
        try:
            screenshot_set = asc.request("POST", "/appScreenshotSets", {"data": {
                "type": "appScreenshotSets",
                "attributes": {"screenshotDisplayType": display_type},
                "relationships": {"appStoreVersionLocalization": {
                    "data": {"type": "appStoreVersionLocalizations", "id": localization_id}}}}})["data"]
        except ApiError as error:
            if error.code not in (400, 409, 422):
                raise
            # App Store Connect doesn't know the display type (yet)
            raise UnsupportedDisplayType(str(error)) from error
    set_id = screenshot_set["id"]

    for old in asc.all(f"/appScreenshotSets/{set_id}/appScreenshots"):
        asc.request("DELETE", f"/appScreenshots/{old['id']}")

    uploaded_ids = []
    for file in files:
        content = file.read_bytes()
        screenshot = asc.request("POST", "/appScreenshots", {"data": {
            "type": "appScreenshots",
            "attributes": {"fileName": file.name, "fileSize": len(content)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
        # the file goes up in the parts App Store Connect asks for
        for operation in screenshot["attributes"]["uploadOperations"]:
            part = content[operation["offset"]:operation["offset"] + operation["length"]]
            headers = {header["name"]: header["value"] for header in operation.get("requestHeaders", [])}
            request = urllib.request.Request(operation["url"], data=part, method=operation["method"], headers=headers)
            with urllib.request.urlopen(request):
                pass
        asc.request("PATCH", f"/appScreenshots/{screenshot['id']}", {"data": {
            "type": "appScreenshots", "id": screenshot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(content).hexdigest()}}})
        uploaded_ids.append(screenshot["id"])
        print(f"    uploaded {file.name}")

    asc.request("PATCH", f"/appScreenshotSets/{set_id}/relationships/appScreenshots",
                {"data": [{"type": "appScreenshots", "id": screenshot_id} for screenshot_id in uploaded_ids]})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dir", type=Path, default=ROOT / "build" / "appstore-screenshots" / "final")
    parser.add_argument("--config", type=Path, default=HERE / "config.json")
    parser.add_argument("--devices", nargs="*", help="only these device keys from config.json")
    parser.add_argument("--version", help="version string to upload to, default: the editable version")
    parser.add_argument("--dry-run", action="store_true", help="only check the files and the mapping")
    parser.add_argument("--list-sets", action="store_true",
                        help="only list the screenshot sets in App Store Connect with their display types")
    args = parser.parse_args()

    config = json.loads(args.config.read_text())
    uploads = [] if args.list_sets else collect(config, args.dir, args.devices)
    if not uploads and not args.list_sets:
        raise SystemExit(f"no screenshots in {args.dir}")

    ready = [u for u in uploads if not u["problems"]]
    for upload in uploads:
        target = f"{upload['locale'] or '?'} {upload['display_type'] or '?'}"
        status = "skipped: " + "; ".join(upload["problems"]) if upload["problems"] else "ready"
        print(f"{upload['lang']}/{upload['device']}: {len(upload['files'])} screenshots -> {target} ({status})")
    if args.dry_run or not (ready or args.list_sets):
        return

    private_key = os.environ.get("ASC_PRIVATE_KEY")
    if not private_key and os.environ.get("ASC_PRIVATE_KEY_PATH"):
        private_key = Path(os.environ["ASC_PRIVATE_KEY_PATH"]).read_text()
    if private_key and "BEGIN PRIVATE KEY" not in private_key:
        # the GitHub secret may hold the .p8 file base64 encoded
        private_key = base64.b64decode(private_key).decode()
    missing = [name for name, value in (("ASC_KEY_ID", os.environ.get("ASC_KEY_ID")),
                                        ("ASC_ISSUER_ID", os.environ.get("ASC_ISSUER_ID")),
                                        ("ASC_PRIVATE_KEY", private_key)) if not value]
    if missing:
        raise SystemExit("missing " + ", ".join(missing))

    asc = AppStoreConnect(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], private_key)
    apps = asc.all(f"/apps?filter[bundleId]={BUNDLE_ID}")
    if not apps:
        raise SystemExit(f"no app with bundle ID {BUNDLE_ID}")
    version = editable_version(asc, apps[0]["id"], args.version)
    localizations = {l["attributes"]["locale"]: l["id"]
                     for l in asc.all(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")}
    if args.list_sets:
        print(f"screenshot sets of version {version['attributes']['versionString']}")
        for locale, localization_id in sorted(localizations.items()):
            sets = asc.all(f"/appStoreVersionLocalizations/{localization_id}/appScreenshotSets")
            if not sets:
                print(f"  {locale}: no screenshot sets")
            for screenshot_set in sets:
                screenshots = asc.all(f"/appScreenshotSets/{screenshot_set['id']}/appScreenshots")
                sizes = {}
                for screenshot in screenshots:
                    asset = screenshot["attributes"].get("imageAsset") or {}
                    size = f"{asset.get('width')}x{asset.get('height')}"
                    sizes[size] = sizes.get(size, 0) + 1
                print(f"  {locale} {screenshot_set['attributes']['screenshotDisplayType']}: "
                      f"{len(screenshots)} screenshots {sizes}")
        return
    print(f"uploading to version {version['attributes']['versionString']}")

    rejected = []
    for upload in ready:
        localization_id = localizations.get(upload["locale"])
        if localization_id is None:
            print(f"{upload['lang']}/{upload['device']}: skipped, the version has no {upload['locale']} localization")
            continue
        print(f"{upload['lang']}/{upload['device']} -> {upload['locale']} {upload['display_type']}")
        try:
            replace_screenshots(asc, localization_id, upload["display_type"], upload["files"])
        except UnsupportedDisplayType as error:
            print(f"{upload['lang']}/{upload['device']}: skipped, App Store Connect rejected "
                  f"{upload['display_type']}: {error}")
            rejected.append(f"{upload['lang']}/{upload['device']}")
    if rejected:
        # the others are uploaded, but the run should still show the problem
        raise SystemExit("rejected display types for " + ", ".join(rejected))


if __name__ == "__main__":
    sys.exit(main())
