#!/usr/bin/python3
"""Draw WebGL 1 and 2 in sandboxed Chrome and check the private Wayland frames."""

import argparse
import ctypes as c
import os
from pathlib import Path
import subprocess
import tempfile
import time

from test_browser import chrome_command
from test_wayland import bind


PAGE = """<!doctype html><meta http-equiv="Content-Security-Policy"
  content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'">
<title>WebGL startup</title>
<style>body{display:flex;margin:0}canvas{width:50vw;height:100vh}</style>
<canvas width="64" height="64"></canvas><canvas width="64" height="64"></canvas>
<script>
window.onerror = message => document.title = "FAIL " + message;
const renderers = new Set();
function setup(canvas, version) {
  const gl = canvas.getContext(version, {
    antialias:false, failIfMajorPerformanceCaveat:location.hash === "#hardware"
  });
  if (!gl) throw Error(version + " unavailable");
  const info = gl.getExtension("WEBGL_debug_renderer_info");
  renderers.add(info ? gl.getParameter(info.UNMASKED_RENDERER_WEBGL) : "unknown");
  const program = gl.createProgram();
  function attach(type, source) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
    gl.attachShader(program, shader);
  }
  attach(gl.VERTEX_SHADER, "attribute vec2 p; void main(){gl_Position=vec4(p,0.,1.);}");
  attach(gl.FRAGMENT_SHADER, "precision mediump float; uniform vec4 color; void main(){gl_FragColor=color;}");
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 3,-1, -1,3]), gl.STATIC_DRAW);
  const pos = gl.getAttribLocation(program, "p");
  gl.vertexAttribPointer(pos, 2, gl.FLOAT, false, 0, 0);
  gl.enableVertexAttribArray(pos);
  const color = gl.getUniformLocation(program, "color");
  const pixel = new Uint8Array(4);
  return phase => {
    gl.uniform4f(color, phase, 1-phase, 1, 1);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.readPixels(32, 32, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
    if (gl.getError() || pixel[0] !== 255*phase || pixel[1] !== 255*(1-phase) || pixel[2] !== 255)
      throw Error(version + " wrong pixel " + pixel);
  };
}
const [left, right] = document.querySelectorAll("canvas");
const draw1 = setup(left, "webgl"), draw2 = setup(right, "webgl2");
function animate(ms) {
  const phase = Math.floor(ms/150)%2;
  draw1(phase);
  draw2(1-phase);
  if (!document.title.startsWith("OK ")) document.title = "OK " + [...renderers].join(" / ");
  requestAnimationFrame(animate);
}
requestAnimationFrame(animate);
</script>"""


def check_frames(lib, display, proc):
    w, h, serial = c.c_int(), c.c_int(), c.c_ulonglong()
    refs = tuple(map(c.byref, (w, h, serial)))
    cyan, pink = bytes.fromhex("00ffffff"), bytes.fromhex("ff00ffff")
    phases = []
    deadline = time.monotonic() + 25
    while time.monotonic() < deadline:
        if lib.pb_poll(display) < 0 or proc.poll() is not None:
            raise AssertionError("Chrome closed early")
        title = lib.pb_title(display).decode(errors="replace")
        assert not title.startswith("FAIL "), title
        prev = serial.value
        frame = lib.pb_frame(display, *refs)
        if frame and serial.value != prev and title.startswith("OK "):
            # Require both shaders to reach the game's RGBA image and change
            # together twice. A title update or a static canvas cannot pass.
            row = frame + 4 * w.value * (h.value * 2 // 3)
            pair = tuple(c.string_at(row + 4 * (w.value * n // 4), 4) for n in (1, 3))
            if pair in ((cyan, pink), (pink, cyan)) and (not phases or pair != phases[-1]):
                phases.append(pair)
                if len(phases) == 3:
                    return title[3:].removesuffix(" - Google Chrome")
        time.sleep(.005)
    raise AssertionError(f"Missing animated WebGL frames ({len(phases)} phases). {title}")


def exercise(lib, folder, args):
    page = folder / "webgl.html"
    page.write_text(PAGE)
    display = lib.pb_create(1000, 720)
    assert display
    lib.pb_focus(display, 1)
    env = dict(os.environ, WAYLAND_DISPLAY=lib.pb_socket(display).decode(),
               HOME=str(folder), XDG_CONFIG_HOME=str(folder / "config"),
               XDG_DATA_HOME=str(folder / "data"), XDG_CACHE_HOME=str(folder / "cache"))
    url = page.as_uri() + ("#hardware" if args.require_hardware else "")
    command = chrome_command(env, folder / "profile", url, *args.flags, executable=args.chrome)
    proc = None
    try:
        proc = subprocess.Popen(command, env=env, cwd=folder)
        return check_frames(lib, display, proc)
    finally:
        if proc and proc.poll() is None:
            lib.pb_close(display)
            end = time.monotonic() + 5
            while proc.poll() is None and time.monotonic() < end:
                lib.pb_poll(display)
                time.sleep(.01)
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=5)
        lib.pb_destroy(display)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-hardware", action="store_true")
    parser.add_argument("--chrome", default="google-chrome-stable", help="Chrome executable")
    parser.add_argument("library", type=Path)
    parser.add_argument("flags", nargs=argparse.REMAINDER, help="Extra Chrome switches")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="nooked-webgl-") as tmp:
        renderer = exercise(bind(args.library), Path(tmp), args)
    software = ("swiftshader", "llvmpipe", "lavapipe", "softpipe", "software", "basic render")
    mode = "software" if any(s in renderer.lower() for s in software) else "hardware"
    if "unknown" in renderer.lower():
        mode = "unknown"
    assert not args.require_hardware or mode == "hardware", renderer
    print(f"PASS WebGL 1 + 2 animated Wayland pixels ({mode}) {renderer}")
