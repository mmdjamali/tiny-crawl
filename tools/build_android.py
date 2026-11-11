#!/usr/bin/env python3
"""
Builds Android versions of Tiny Crawl.

    python3 tools/build_android.py

Always makes:
    build/TinyCrawl.love         the game as one file. Quick test: install
                                 "LÖVE for Android" on your phone and open
                                 this file with it.
If Java is available, also makes:
    build/TinyCrawl-android.apk  a real installable app (test-signed)

How the .apk is made (no Android SDK needed):
  1. start from LÖVE's official "embed" APK, which is built to carry a game
  2. unpack it with apktool, put game.love in its assets folder
  3. rename the app (package id, name, icon)
  4. repack it, then align + sign it with uber-apk-signer

Tools it expects in build/cache (downloaded once):
    jre/<java folder>/bin/java   Java 17 runtime (or any `java` on PATH)
    tools/apktool.jar
    tools/uber-apk-signer.jar
    love-android/love-embed.apk
"""
import glob
import os
import re
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_mac import make_love  # noqa: E402  (same .love packing as the Mac build)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
CACHE = os.path.join(BUILD, "cache")
WORK = os.path.join(BUILD, "android")

APP_NAME = "Tiny Crawl"
PACKAGE = "com.tinycrawl.game"
VERSION_NAME = "1.0"

ICON_SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}


def find_java():
    for path in glob.glob(os.path.join(CACHE, "jre", "*", "bin", "java")):
        return path
    return shutil.which("java")


def run(cmd):
    print("  $", " ".join(os.path.basename(c) if i == 0 else c for i, c in enumerate(cmd)))
    subprocess.run(cmd, check=True)


def make_icon(size):
    """The hero sprite, scaled up with sharp pixels, on a dark tile."""
    from PIL import Image, ImageDraw
    sheet = Image.open(os.path.join(ROOT, "assets", "dungeon.png")).convert("RGBA")
    hero = sheet.crop((0, 8 * 16, 16, 9 * 16))          # tile 96 = column 0, row 8
    icon = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(icon).rounded_rectangle((0, 0, size - 1, size - 1), radius=size // 5, fill=(43, 28, 40, 255))
    scale = max(1, int(size * 0.7) // 16)
    big = hero.resize((16 * scale, 16 * scale), Image.NEAREST)
    icon.paste(big, ((size - big.width) // 2, (size - big.height) // 2), big)
    return icon


def build_apk(java, love_path):
    apktool = os.path.join(CACHE, "tools", "apktool.jar")
    signer = os.path.join(CACHE, "tools", "uber-apk-signer.jar")
    base = os.path.join(CACHE, "love-android", "love-embed.apk")
    for f in (apktool, signer, base):
        if not os.path.exists(f):
            sys.exit(f"missing: {f}")

    app = os.path.join(WORK, "app")
    shutil.rmtree(WORK, ignore_errors=True)
    os.makedirs(WORK)

    print("unpacking LÖVE embed APK...")
    # -s keeps the compiled code as-is (we only touch resources/manifest)
    run([java, "-jar", apktool, "d", "-f", "-s", base, "-o", app])

    # 1) the game itself
    os.makedirs(os.path.join(app, "assets"), exist_ok=True)
    shutil.copy(love_path, os.path.join(app, "assets", "game.love"))

    # 2) a unique package id, so it installs next to other LÖVE games
    yml_path = os.path.join(app, "apktool.yml")
    yml = open(yml_path).read()
    yml = re.sub(r"renameManifestPackage:.*", f"renameManifestPackage: {PACKAGE}", yml)
    yml = re.sub(r"versionName:.*", f"versionName: {VERSION_NAME}", yml)
    open(yml_path, "w").write(yml)

    # permissions/providers with LÖVE's name would clash with the LÖVE app
    manifest_path = os.path.join(app, "AndroidManifest.xml")
    manifest = open(manifest_path).read()
    manifest = manifest.replace("org.love2d.android.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
                                f"{PACKAGE}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION")
    manifest = manifest.replace('android:authorities="org.love2d.android.', f'android:authorities="{PACKAGE}.')
    # 3) the name under the icon
    manifest = re.sub(r'(<application[^>]*android:label=")[^"]*"', rf'\g<1>{APP_NAME}"', manifest)
    manifest = re.sub(r'(<activity[^>]*android:label=")[^"]*"', rf'\g<1>{APP_NAME}"', manifest)
    open(manifest_path, "w").write(manifest)
    strings_path = os.path.join(app, "res", "values", "strings.xml")
    if os.path.exists(strings_path):
        s = open(strings_path).read()
        s = re.sub(r'(<string name="app_name">)[^<]*(</string>)', rf"\g<1>{APP_NAME}\g<2>", s)
        open(strings_path, "w").write(s)

    # 4) the icon
    try:
        for density, size in ICON_SIZES.items():
            for path in glob.glob(os.path.join(app, "res", f"drawable-{density}*", "love.png")):
                make_icon(size).save(path)
    except ImportError:
        print("  (Pillow not installed: keeping LÖVE's icon)")

    print("repacking...")
    unsigned = os.path.join(WORK, "unsigned.apk")
    run([java, "-jar", apktool, "b", app, "-o", unsigned])

    print("aligning + signing (test key)...")
    run([java, "-jar", signer, "-a", unsigned, "-o", WORK, "--allowResign"])
    signed = glob.glob(os.path.join(WORK, "*Signed.apk"))[0]
    out = os.path.join(BUILD, "TinyCrawl-android.apk")
    shutil.move(signed, out)
    print(f"built: {out} ({os.path.getsize(out) // 1024} KB)")


def main():
    os.makedirs(BUILD, exist_ok=True)
    love_path = os.path.join(BUILD, "TinyCrawl.love")
    with open(love_path, "wb") as f:
        f.write(make_love())
    print(f"built: {love_path}")

    java = find_java()
    if not java:
        print("\nNo Java found, so no .apk this time.")
        print("Put a Java 17 runtime in build/cache/jre/ (or install one) and run again.")
        return
    build_apk(java, love_path)


if __name__ == "__main__":
    main()
