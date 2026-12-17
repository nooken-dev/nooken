"""Read one game-authorized island copy. This helper has no MCP endpoint."""

import base64
import json
import math
import os
import re
import resource
import stat
import subprocess
import sys
import tempfile
import time


BIN = "/usr/bin"
MAX_TEXT = 8 * 1024 * 1024
MAX_OUTPUT = 2 * 1024 * 1024
MAX_IMAGE = 600 * 1024
PAGE = 12000
VIDEO_FORMATS = "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,ogg,mpeg,mpegts,asf,flv,mxf"


class ReaderError(Exception):
    pass


def open_copy(root, asset, filename, kind):
    # Follow no links, including at intermediate directories. The original
    # name is a single leaf from the island index, never a tool argument.
    if (not os.path.isabs(root) or not re.fullmatch("[a-f0-9]{32}", asset)
            or filename in ("", ".", "..") or any(c in filename for c in "/\\\0")):
        raise ReaderError("Invalid island copy.")
    flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
    directory = os.open(root, flags | os.O_DIRECTORY)
    try:
        for part in ("Objects", asset, "content"):
            child = os.open(part, flags | os.O_DIRECTORY, dir_fd=directory)
            os.close(directory)
            directory = child
        file = os.fdopen(os.open(filename, flags, dir_fd=directory), "rb")
    finally:
        os.close(directory)
    info = os.fstat(file.fileno())
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        file.close()
        raise ReaderError("Choose a regular island copy.")
    limit = {"text": MAX_TEXT, "image": 64 << 20, "pdf": 64 << 20, "video": 8 << 30}[kind]
    if info.st_size > limit:
        file.close()
        raise ReaderError(f"This {kind} file exceeds the meeting reader limit of {limit >> 20} MiB.")
    return file


def run(file, deadline, executable, *args):
    # Keep a seekable descriptor for videos. No command shell, user paths,
    # original filenames, or inherited application credentials in the decoder.
    file.seek(0)
    with tempfile.TemporaryFile() as output:
        try:
            process = subprocess.run([os.path.join(BIN, executable), *args],
                                     stdin=file, stdout=output, stderr=subprocess.DEVNULL,
                                     cwd="/", env={"LANG": "C.UTF-8", "HOME": "/nonexistent"},
                                     timeout=max(.01, deadline - time.monotonic()))
        except FileNotFoundError:
            package = "ffmpeg" if executable.startswith("ff") else "poppler-utils"
            raise ReaderError(f"Install {package} on the Linux island to read this file.")
        if os.fstat(output.fileno()).st_size >= MAX_OUTPUT:
            raise ReaderError("This page or frame exceeds the reader limit.")
        if process.returncode:
            raise ReaderError("Could not decode this page or frame. Check the format and whether the file is protected.")
        output.seek(0)
        return output.read(MAX_OUTPUT)


def text_chunk(data, offset):
    text = data.decode("utf-8-sig")
    if "\x00" in text:
        raise ReaderError("This file does not contain plain UTF-8 text.")
    if offset > len(text):
        raise ReaderError("Offset exceeds the length of this text.")
    result = {"text": text[offset:offset+PAGE], "offset": offset, "characters": len(text)}
    if offset + PAGE < len(text):
        result["next_offset"] = offset + PAGE
    return result


def image(data):
    if not data.startswith(b"\xff\xd8") or not data.endswith(b"\xff\xd9"):
        raise ReaderError("Frame unavailable. Try an earlier timestamp or another page.")
    if len(data) > MAX_IMAGE:
        raise ReaderError("This frame exceeds the meeting image limit.")
    return {"image": {"type": "image", "mimeType": "image/jpeg",
                      "data": base64.b64encode(data).decode("ascii")}}


def read(file, kind, view, page, offset, seconds):
    deadline = time.monotonic() + 3
    if kind == "text":
        return text_chunk(file.read(MAX_TEXT), offset)
    if kind == "pdf":
        info = run(file, deadline, "pdfinfo", "-")
        pages = re.search(rb"^Pages:\s+([0-9]+)", info, re.MULTILINE)
        if not pages:
            raise ReaderError("Could not determine the PDF page count.")
        total = int(pages.group(1))
        if not 1 <= page <= total:
            raise ReaderError(f"Choose a PDF page from 1 to {total}.")
        args = ("-f", str(page), "-l", str(page))
        if view == "text":
            data = run(file, deadline, "pdftotext", *args, "-enc", "UTF-8", "-nopgbrk", "-", "-")
            result = text_chunk(data, offset)
            if not data.strip():
                result["hint"] = "No embedded text on this page. Use view=image to inspect the scan."
        else:
            result = image(run(file, deadline, "pdftoppm", *args, "-scale-to", "1440", "-singlefile",
                               "-jpeg", "-jpegopt", "quality=78", "-"))
        return dict(result, page=page, pages=total)

    # Only single-file media demuxers and the existing descriptor are allowed.
    # In particular, never follow playlist references, paths or network URLs.
    formats = VIDEO_FORMATS if kind == "video" else "png_pipe,jpeg_pipe,webp_pipe,gif,bmp_pipe,tiff_pipe"
    args = ["-loglevel", "error", "-protocol_whitelist", "fd", "-format_whitelist", formats, "-fd", "0"]
    result = {}
    if kind == "video":
        duration = run(file, deadline, "ffprobe", *args, "-show_entries", "format=duration",
                       "-of", "csv=p=0", "fd:").strip()
        if duration and duration != b"N/A" and math.isfinite(float(duration)):
            result["duration_seconds"] = float(duration)
            if seconds >= float(duration):
                raise ReaderError(f"Choose a timestamp below {float(duration):g} seconds.")
        if seconds:
            args.extend(["-ss", str(seconds)])
        result["seconds"] = seconds
    data = run(file, deadline, "ffmpeg", "-nostdin", "-threads", "2", "-filter_threads", "1",
               *args, "-i", "fd:", "-map", "0:v:0", "-frames:v", "1", "-an", "-sn", "-dn",
               "-vf", r"scale=min(1024\,iw):min(1024\,ih):force_original_aspect_ratio=decrease",
               "-threads", "2", "-q:v", "5", "-c:v", "mjpeg", "-f", "image2pipe", "pipe:1")
    return {**result, **image(data)}


def main():
    resource.setrlimit(resource.RLIMIT_CPU, (4, 4))
    resource.setrlimit(resource.RLIMIT_AS, (1024 << 20, 1024 << 20))
    resource.setrlimit(resource.RLIMIT_FSIZE, (MAX_OUTPUT, MAX_OUTPUT))
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    try:
        root, asset, filename, kind, *options = json.loads(base64.b64decode(sys.argv[1], validate=True))
        with open_copy(root, asset, filename, kind) as file:
            return read(file, kind, *options)
    except ReaderError as exc:
        return {"error": str(exc)}
    except UnicodeDecodeError:
        return {"error": "Choose a UTF-8 text file."}
    except subprocess.TimeoutExpired:
        return {"error": "The meeting reader timed out. Try a smaller file."}
    except (OSError, ValueError, KeyError, MemoryError):
        return {"error": "Could not read this island copy."}


if __name__ == "__main__":
    print(json.dumps(main()))
