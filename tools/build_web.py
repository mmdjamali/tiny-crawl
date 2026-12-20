#!/usr/bin/env python3
"""
Builds a version of Tiny Crawl that runs in a web browser.

    python3 tools/build_web.py

Makes:
    build/web/                a web page with the game. Put this folder on any
                              website (GitHub Pages, Netlify...)
    build/TinyCrawl-web.zip   the same, zipped for itch.io ("HTML" project)

How it works: love.js is LÖVE compiled for browsers. We take its player files
and put our game next to them as "game.data". We use its "compatibility"
version: no threads, so it works on every website without special settings.

Opening index.html from your disk doesn't work: browsers only load the game
from a website.
"""
import hashlib
import io
import json
import os
import shutil
import tarfile
import urllib.request
import zipfile

from build_mac import BUILD, CACHE, make_love

URL = "https://registry.npmjs.org/love.js/-/love.js-11.4.1.tgz"
SHA256 = "9eb2db1f789254faed8e5cf7eeeded46a7e56ecbc931c88be809526c448d25fb"
OUT = os.path.join(BUILD, "web")
MEMORY = 64 * 1024 * 1024       # to start with; it grows when needed

PAGE = """<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<title>Tiny Crawl</title>
<style>
  html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
  body { display: flex; align-items: center; justify-content: center; }
  /* as big as fits, always 16:9 */
  canvas { width: min(100vw, 177.78vh); height: min(56.25vw, 100vh); outline: none; touch-action: none; }
  #status { position: fixed; color: #ffd980; font: 16px monospace; text-align: center; padding: 1em;
    pointer-events: none; }      /* it sits on top of the game: let taps through */
</style>
</head>
<body>
<canvas id="canvas" tabindex="0"></canvas>
<div id="status">Loading...</div>
<script>
  var canvas = document.getElementById("canvas"), label = document.getElementById("status");
  canvas.addEventListener("contextmenu", function (e) { e.preventDefault(); });
  canvas.addEventListener("webglcontextlost", function (e) {
    e.preventDefault();
    label.textContent = "The graphics stopped. Please reload the page.";
  });
  window.addEventListener("load", function () { canvas.focus(); });
  window.addEventListener("pointerdown", function () { canvas.focus(); });
  // keep saves safe (it only stores what changed)
  function save() { if (Module.saveNow) Module.saveNow(); }
  setInterval(save, 5000);
  document.addEventListener("visibilitychange", function () { if (document.hidden) save(); });
  // keys the game uses shouldn't scroll the page or jump to the address bar
  window.addEventListener("keydown", function (e) {
    if (["Space", "Tab", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"].indexOf(e.code) > -1) e.preventDefault();
  });
  window.addEventListener("error", function () { label.textContent = "Something went wrong. Please reload the page."; });
  // Browsers can draw on full-color canvases but don't list it as a feature, so
  // LÖVE would use 16 shades per color and the lights would show hard rings.
  var gl = window.WebGLRenderingContext && WebGLRenderingContext.prototype;
  if (gl) {
    var list = gl.getSupportedExtensions;
    gl.getSupportedExtensions = function () { return (list.call(this) || []).concat("OES_rgb8_rgba8"); };
  }
  var Module = {
    arguments: ["./game.love"],
    INITIAL_MEMORY: MEMORY_BYTES,
    canvas: canvas,
    printErr: console.error.bind(console),
    setStatus: function (text) { label.textContent = text ? "Loading..." : ""; },
    remainingDependencies: 0,
    monitorRunDependencies: function (left) {
      this.remainingDependencies = left;
      this.setStatus(left ? "Loading..." : "");
    }
  };
</script>
<script src="game.js"></script>
<script src="love.js" onload="Love(Module)"></script>
</body>
</html>
""".replace("MEMORY_BYTES", str(MEMORY))


def get_player():
    """love.js's files, as {name: bytes}."""
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, "love.js-11.4.1.tgz")
    if not os.path.exists(path):
        print("downloading love.js...")
        urllib.request.urlretrieve(URL, path)
    with open(path, "rb") as f:
        data = f.read()
    if hashlib.sha256(data).hexdigest() != SHA256:
        raise SystemExit(f"{path} is damaged or isn't the right file. Delete it and try again.")
    names = {"game.js": "src/game.js", "love.js": "src/compat/love.js", "love.wasm": "src/compat/love.wasm",
             "LICENSE-lovejs.txt": "LICENSE"}
    with tarfile.open(fileobj=io.BytesIO(data)) as tar:
        return {name: tar.extractfile("package/" + inside).read() for name, inside in names.items()}


def main():
    files = get_player()
    game = make_love()
    info = {
        "package_uuid": hashlib.sha256(game).hexdigest(),      # new game, new id: browsers drop their old copy
        "remote_package_size": len(game),
        "files": [{"filename": "/game.love", "crunched": 0, "start": 0, "end": len(game), "audio": False}],
    }
    loader = files["game.js"].decode()
    loader = loader.replace("{{{create_file_paths}}}", "").replace("{{{metadata}}}", json.dumps(info))
    assert "{{" not in loader, "love.js changed its loader"
    files["game.js"] = loader.encode()
    # love.js only stores saves while the page closes, and browsers often cut
    # that short. This lets our page store them while you play (see PAGE).
    player, hook = files["love.js"].decode(), 'window.addEventListener("beforeunload",'
    assert player.count(hook) == 1, "love.js changed how it saves"
    files["love.js"] = player.replace(hook, 'Module["saveNow"]=function(){FS.syncfs(false,function(){})};' + hook).encode()
    files["game.data"] = game
    files["index.html"] = PAGE.encode()

    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    out_zip = os.path.join(BUILD, "TinyCrawl-web.zip")
    with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in sorted(files.items()):
            with open(os.path.join(OUT, name), "wb") as f:
                f.write(data)
            z.writestr(name, data)
    print(f"built: {OUT}")
    print(f"built: {out_zip} ({os.path.getsize(out_zip) // 1024} KB)")


if __name__ == "__main__":
    main()
