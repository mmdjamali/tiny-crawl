#!/usr/bin/env python3
"""
Builds a macOS app of Tiny Crawl:  build/TinyCrawl-macOS.zip

    python3 tools/build_mac.py

How it works (this is the official LÖVE way to ship a game):
  1. zip the game's files into "game.love"
  2. download the official LÖVE 11.5 macOS app (cached in build/cache)
  3. copy the app, renamed to "Tiny Crawl.app", with game.love inside
     Contents/Resources and a customized Info.plist

The app is copied entry-by-entry from the official zip, so the symlinks
and file permissions a Mac app needs are kept exactly as they were.
"""
import io
import os
import plistlib
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
CACHE = os.path.join(BUILD, "cache")

LOVE_URL = "https://github.com/love2d/love/releases/download/11.5/love-11.5-macos.zip"
APP_NAME = "Tiny Crawl"
BUNDLE_ID = "com.tinycrawl.game"
VERSION = "1.0"

GAME_FILES = ["main.lua", "conf.lua", "src", "assets"]


def make_love():
    """Zip the game into game.love (in memory)."""
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for item in GAME_FILES:
            path = os.path.join(ROOT, item)
            if os.path.isfile(path):
                z.write(path, item)
                continue
            for folder, _, files in os.walk(path):
                for f in sorted(files):
                    full = os.path.join(folder, f)
                    z.write(full, os.path.relpath(full, ROOT))
    return buf.getvalue()


def get_love_mac():
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, "love-11.5-macos.zip")
    if not os.path.exists(path):
        print("downloading LÖVE for macOS...")
        urllib.request.urlretrieve(LOVE_URL, path)
    return path


def patch_plist(data):
    plist = plistlib.loads(data)
    plist["CFBundleIdentifier"] = BUNDLE_ID
    plist["CFBundleName"] = APP_NAME
    plist["CFBundleDisplayName"] = APP_NAME
    plist["CFBundleShortVersionString"] = VERSION
    plist["CFBundleVersion"] = VERSION
    # Without this, macOS would think our app opens all .love files.
    plist.pop("UTExportedTypeDeclarations", None)
    plist.pop("CFBundleDocumentTypes", None)
    return plistlib.dumps(plist)


def main():
    love_data = make_love()
    src_zip = get_love_mac()
    out_path = os.path.join(BUILD, "TinyCrawl-macOS.zip")
    app = APP_NAME + ".app/"

    with zipfile.ZipFile(src_zip) as src, zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as out:
        for info in src.infolist():
            if not info.filename.startswith("love.app/"):
                continue
            data = src.read(info)
            new = zipfile.ZipInfo(app + info.filename[len("love.app/"):], info.date_time)
            new.external_attr = info.external_attr      # keeps symlinks + permissions
            new.create_system = info.create_system
            new.compress_type = zipfile.ZIP_DEFLATED
            if info.filename == "love.app/Contents/Info.plist":
                data = patch_plist(data)
            out.writestr(new, data)

        game = zipfile.ZipInfo(app + "Contents/Resources/game.love")
        game.external_attr = 0o644 << 16
        game.create_system = 3
        out.writestr(game, love_data, zipfile.ZIP_STORED)

    print(f"game.love: {len(love_data) // 1024} KB")
    print(f"built: {out_path} ({os.path.getsize(out_path) // 1024} KB)")


if __name__ == "__main__":
    main()
