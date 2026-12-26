#!/usr/bin/env python3
"""Feed a dedicated WSL loopback camera only while a client is streaming."""

import argparse
import contextlib
import fcntl
import os
from pathlib import Path
import select
import shutil
import signal
import struct
import subprocess
import sys


LABELS = ("Nooken Camera", "Landside Camera", "Puffin Bay Camera")
WIDTH, HEIGHT, FPS = 1280, 720, 30
MAX_FRAME = WIDTH * HEIGHT * 4

# linux/videodev2.h on WSL x86-64. v4l2loopback sends a client-usage
# event on STREAMON/OFF, unlike a browser merely enumerating devices.
VIDIOC_S_FMT = 0xC0D05605
VIDIOC_S_PARM = 0xC0CC5616
VIDIOC_SUBSCRIBE_EVENT = 0x4020565A
VIDIOC_DQEVENT = 0x80885659
USAGE_EVENT = 0x10E00001


def device():
    for node in Path("/sys/class/video4linux").glob("video*"):
        if (node / "name").read_text().strip() in LABELS:
            return Path("/dev") / node.name
    return None


def prepare(fd):
    fmt = bytearray(208)
    # V4L2_BUF_TYPE_VIDEO_OUTPUT, MJPEG, V4L2_FIELD_NONE.
    struct.pack_into("I4xII4sIII", fmt, 0, 2, WIDTH, HEIGHT, b"MJPG", 1, 0, MAX_FRAME)
    fcntl.ioctl(fd, VIDIOC_S_FMT, fmt)
    if struct.unpack_from("II4s", fmt, 8) != (WIDTH, HEIGHT, b"MJPG"):
        raise RuntimeError("Camera has a conflicting output format")
    rate = bytearray(204)
    struct.pack_into("I8xII", rate, 0, 2, 1, FPS)
    fcntl.ioctl(fd, VIDIOC_S_PARM, rate)
    fcntl.ioctl(fd, VIDIOC_SUBSCRIBE_EVENT, struct.pack("I4xI20x", USAGE_EVENT, 1))
    # Start the output side without opening the physical webcam. Overwrite
    # the last frame with the same neutral image when the reader leaves.
    blank = subprocess.check_output([
        "/usr/bin/ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi",
        "-i", f"color=black:s={WIDTH}x{HEIGHT}", "-frames:v", "1", "-f", "mjpeg", "-",
    ])
    os.write(fd, blank)
    return blank


def frames(buffer):
    # The camera already produces JPEGs. Keep each frame intact, including
    # embedded JPEG thumbnails and padding, without a video transcode.
    while buffer:
        end = buffer.find(b"\r\n\r\n")
        if end < 0:
            if len(buffer) > 1024:
                raise ValueError("Invalid camera header")
            return
        header = buffer[:end].lower().split(b"\r\n")
        length = next((int(s.split(b":", 1)[1]) for s in header if s.startswith(b"content-length:")), 0)
        if not 0 < length <= MAX_FRAME:
            raise ValueError("Invalid camera frame length")
        start = end + 4
        if len(buffer) < start + length:
            return
        yield buffer[start:start + length]
        del buffer[:start + length]


@contextlib.contextmanager
def capture(ffmpeg, camera):
    proc = subprocess.Popen([
        ffmpeg, "-hide_banner", "-loglevel", "error", "-f", "dshow",
        "-video_size", f"{WIDTH}x{HEIGHT}", "-framerate", str(FPS),
        "-vcodec", "mjpeg", "-i", "video=" + camera, "-an", "-vcodec", "copy",
        "-f", "mpjpeg", "pipe:1",
    ], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
    try:
        yield proc.stdout.fileno()
    finally:
        with contextlib.suppress(BrokenPipeError):
            proc.stdin.write(b"q\n")
        proc.stdin.close()
        proc.stdout.close()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def serve(fd, parent, ffmpeg, camera):
    blank = prepare(fd)
    poll = select.poll()
    poll.register(fd, select.POLLPRI)
    poll.register(parent, select.POLLIN)
    active = False
    while True:
        with contextlib.ExitStack() as stack:
            source = None
            if active:
                source = stack.enter_context(capture(ffmpeg, camera))
                poll.register(source, select.POLLIN)
                stack.callback(poll.unregister, source)
                stack.callback(os.write, fd, blank)
                pending = bytearray()
            while True:
                events = dict(poll.poll(5000 if active else None))
                if parent in events:
                    return
                if fd in events:
                    event = bytearray(136)
                    fcntl.ioctl(fd, VIDIOC_DQEVENT, event)
                    streaming = bool(struct.unpack_from("I", event, 8)[0])
                    if active != streaming:
                        active = streaming
                        break
                if source in events:
                    chunk = os.read(source, 256 * 1024)
                    if not chunk:
                        print("Camera unavailable. Check Windows camera access, then reopen video.", file=sys.stderr)
                        active = False
                        break
                    pending.extend(chunk)
                    for jpeg in frames(pending):
                        if os.write(fd, jpeg) != len(jpeg):
                            raise OSError("Camera frame truncated")
                if not events:
                    print("Windows camera timed out. Reopen video to retry.", file=sys.stderr)
                    active = False
                    break


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--parent", type=int, required=True)
    parser.add_argument("--camera", required=True)
    opts = parser.parse_args()
    node = device()
    if not node:
        raise RuntimeError("Nooken Camera not found. Check the WSL loopback module.")
    ffmpeg = shutil.which("ffmpeg.exe")
    if not ffmpeg:
        raise RuntimeError("Install FFmpeg on Windows and add it to the WSL path")
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    parent = os.pidfd_open(opts.parent)
    with os.fdopen(os.open(node, os.O_WRONLY | os.O_NOFOLLOW), "wb", buffering=0) as output:
        serve(output.fileno(), parent, ffmpeg, opts.camera)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        sys.exit(f"Nooken Camera: {exc}")
