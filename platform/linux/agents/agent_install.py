#!/usr/bin/env python3
"""Install the agent selected by the player using pinned upstream Linux releases."""
import argparse
from dataclasses import dataclass
import fcntl
import hashlib
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zipfile import ZipFile


@dataclass(frozen=True)
class Package:
    folder: str
    url: str
    sha256: str
    executable: str
    strip: int = 0


PACKAGES = {
    "node": Package(
        "node-26.15.0", "https://nodejs.org/dist/v26.15.0/node-v26.15.0-linux-x64.tar.xz",
        "8cca2e7a67e8e7d21ba7929638b18c5ad1c77a3229c1105b687dd1522b7c3fc6", "bin/node", 1,
    ),
    "codex": Package(
        "codex-0.177.4", "https://registry.npmjs.org/@openai/codex/-/codex-0.177.4-linux-x64.tgz",
        "59e1a39c26fefa79dc757aaaa0bdcb5416d68b0cb27f0f810b63f653c3709182", "bin/codex", 3,
    ),
    "claude": Package(
        "claude-2.1.353", "https://registry.npmjs.org/@anthropic-ai/claude-code-linux-x64/-/claude-code-linux-x64-2.1.353.tgz",
        "5f988c55cc8cd6f5bfaa8158ab31c46cfacb715d1123f068c1eccfb7c79e7e87", "claude", 1,
    ),
    "opencode": Package(
        "opencode-2.5.1", "https://github.com/anomalyco/opencode/releases/download/v2.5.1/opencode-linux-x64.tar.gz",
        "44fb9fb3de611c98ea42a1f5b5fc016952044f69afafd392b86f867b64291def", "opencode",
    ),
    "gemini": Package(
        "gemini-0.74.1", "https://github.com/google-gemini/gemini-cli/releases/download/v0.74.1/gemini-cli-bundle.zip",
        "7d3c358a993cb526c96e18d50cbea5428f192f927dd349d5af9fde592ff3771b", "gemini",
    ),
    "copilot": Package(
        "copilot-1.0.129", "https://github.com/github/copilot-cli/releases/download/v1.0.129/copilot-linux-x64.tar.gz",
        "b505a3226876543e5f24a20fe00916b80ece8d349a78e7ab6d37dcb368bddf87", "copilot",
    ),
    "cursor": Package(
        "cursor-2026.12.15-99da7c2", "https://downloads.cursor.com/lab/2026.12.15-99da7c2/linux/x64/agent-cli-package.tar.gz",
        "af67770ce88e20bd9271acf9f72f2b734aa8a1b4d2d3b557691358ced1c46343", "cursor-agent", 1,
    ),
}
PROVIDERS = tuple(key for key in PACKAGES if key != "node")


class InstallError(Exception):
    pass


class HTTPSOnly(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith("https://"):
            raise InstallError("The download redirected away from HTTPS.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def location(home, key):
    package = PACKAGES[key]
    return home / ".local/opt/puffin" / package.folder / package.executable


def find_agent(home, key):
    target = location(home, key)
    command = target.name
    search = os.environ.get("PATH", os.defpath) + os.pathsep + str(home / ".local/bin")
    if os.environ.get("WSL_DISTRO_NAME"):
        search = os.pathsep.join(part for part in search.split(os.pathsep) if not part.startswith("/mnt/"))
    return shutil.which(command, path=search) or (str(target) if target.is_file() and os.access(target, os.X_OK) else None)


def download(package, path):
    request = Request(package.url, headers={"User-Agent": "Puffin Bay"})
    digest = hashlib.sha256()
    deadline = time.monotonic() + 240
    with build_opener(HTTPSOnly).open(request, timeout=20) as response, path.open("xb") as out:
        while block := response.read(512 * 1024):
            if time.monotonic() > deadline:
                raise InstallError("The download timed out. Check your connection and try again.")
            digest.update(block)
            out.write(block)
    if digest.hexdigest() != package.sha256:
        raise InstallError("The download did not match the published release. Try again later.")


def publish_package(home, key, work, report):
    package = PACKAGES[key]
    binary = location(home, key)
    target = home / ".local/opt/puffin" / package.folder
    stamp = target / ".sha"
    if stamp.is_file() and stamp.read_text().strip() == package.sha256 and os.access(binary, os.X_OK):
        return binary
    if target.exists() or target.is_symlink():
        raise InstallError("There is an incomplete agent installation in your local Puffin folder.")
    if key == "gemini":
        node = publish_package(home, "node", work, report)
    stage = work / package.folder
    stage.mkdir()
    archive = work / Path(package.url).name
    report("downloading")
    download(package, archive)
    report("installing")
    if archive.suffix == ".zip":
        with ZipFile(archive) as bundle:
            bundle.extractall(stage)
    else:
        subprocess.run(
            ["/usr/bin/tar", "--no-same-owner", "--no-same-permissions", f"--strip-components={package.strip}",
             "-xf", archive, "-C", stage], check=True, timeout=90, stderr=subprocess.DEVNULL,
        )
    candidate = stage / package.executable
    if key == "gemini":
        # Gemini's release bundle includes the CLI's JavaScript dependencies.
        if not (stage / "gemini.js").is_file():
            raise InstallError("The Gemini release is missing its launcher.")
        candidate.write_text("#!/bin/bash\nexec " + shlex.quote(str(node))
                             + ' "$(dirname -- "$(realpath -- "$0")")/gemini.js" "$@"\n')
        candidate.chmod(0o700)
    if not candidate.is_file() or not os.access(candidate, os.X_OK):
        raise InstallError("The release is missing its Linux executable.")
    check = subprocess.run(
        [candidate, "--version"], cwd=work, check=False, timeout=25,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    if check.returncode != 0:
        raise InstallError("This agent could not start on your Linux system.")
    (stage / ".sha").write_text(package.sha256 + "\n")
    stage.rename(target)
    return binary


def install_agents(keys, home, report):
    if sys.platform != "linux" or platform.machine() != "x86_64" or os.geteuid() == 0:
        raise InstallError("Installation requires a regular user on 64-bit x86 Linux.")
    root = home / ".local/opt/puffin"
    local_bin = home / ".local/bin"
    root.mkdir(parents=True, exist_ok=True)
    local_bin.mkdir(parents=True, exist_ok=True)
    with (root / ".agent-install.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise InstallError("Another agent is installing. Wait a moment and try again.") from error
        with tempfile.TemporaryDirectory(prefix=".agent-install-", dir=root) as folder:
            for key in keys:
                if key != "node" and find_agent(home, key):
                    continue
                binary = publish_package(home, key, Path(folder), report)
                binaries = [binary] if key != "node" else [binary.with_name(name) for name in ("node", "npm", "npx")]
                for executable in binaries:
                    link = local_bin / executable.name
                    try:
                        link.symlink_to(executable)
                    except FileExistsError:
                        # The tutorial can also use the managed executable directly.
                        pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("agent", nargs="?", choices=PROVIDERS)
    args = parser.parse_args()
    os.umask(0o077)
    try:
        install_agents([args.agent] if args.agent else ["node", "codex", "opencode"], Path.home(),
                       lambda phase: print(phase, flush=True))
    except InstallError as error:
        print(str(error), file=sys.stderr)
        return 1
    except (OSError, subprocess.SubprocessError, ValueError) as error:
        print(f"Agent installation failed: {error}", file=sys.stderr)
        return 1
    print("installed", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
