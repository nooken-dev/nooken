#!/usr/bin/env python3
"""Install and supervise the Nooken Linux player."""

from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import pwd
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zipfile import BadZipFile, ZipFile


REPO = "https://api.github.com/repos/nooken-dev/nooken"
ASSETS = {"client": "puffin-bay-source.zip", "github": "puffin-bay-linux-x86_64.zip"}
HOME = Path.home()
_PREVIOUS_PREFIX = "puffin".upper() + "_"
ROOT = Path(os.environ.get("NOOKEN_PLAYER_HOME",
                          os.environ.get(_PREVIOUS_PREFIX + "PLAYER_HOME", HOME / ".local/opt/puffin-bay/player"))).resolve()
SOURCE = Path(__file__).resolve().parents[2]
LAUNCH_SOURCE = Path(os.environ.get("NOOKEN_LAUNCH_SOURCE", os.environ.get(_PREVIOUS_PREFIX + "LAUNCH_SOURCE", SOURCE)))
RESTART = 75


class UpdateError(Exception):
    pass


def revision(value):
    if not re.fullmatch(r"[a-f0-9]{40}", value):
        raise UpdateError("Invalid Nooken commit.")
    return value


def report(state, **fields):
    print(json.dumps({"state": state, **fields}), flush=True)


def github_token():
    token_file = HOME / ".config/puffin-bay/github-token"
    if token_file.exists():
        if token_file.stat().st_mode & 0o077:
            raise UpdateError("Limit access to the Nooken GitHub token file to your account.")
        return token_file.read_text().strip()
    for name in ("gh", "gh.exe") if os.environ.get("WSL_DISTRO_NAME") else ("gh",):
        gh = shutil.which(name)
        if gh:
            result = subprocess.run([gh, "auth", "token", "--hostname", "github.com"],
                                    capture_output=True, text=True, timeout=10)
            if result.returncode == 0:
                return result.stdout.strip()
    return ""  # Public releases also work without a GitHub account.


class AssetRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        url = urlsplit(newurl)
        if url.scheme != "https" or url.hostname not in (
                "release-assets.githubusercontent.com", "objects.githubusercontent.com"):
            raise UpdateError("GitHub redirected the download to an unexpected address.")
        # The signed asset URL carries its own authorization.
        return Request(newurl, headers={"User-Agent": "Nooken player"})


def github(path, token, accept="application/vnd.github+json"):
    request = Request(REPO + path, headers={
        "Accept": accept,
        "User-Agent": "Nooken player", "X-GitHub-Api-Version": "2022-11-28",
    })
    if token:
        request.add_header("Authorization", "Bearer " + token)
    return build_opener(AssetRedirect()).open(request, timeout=25)


def github_json(path, token):
    with github(path, token) as response:
        return json.load(response)


def latest(current, token):
    head = revision(github_json("/commits/main", token)["sha"])
    if head != current:
        comparison = github_json(f"/compare/{current}...{head}?per_page=1", token)
        if comparison["status"] != "ahead":
            raise UpdateError("GitHub main does not contain the running commit.")
    return head


def download(method, commit, token, output):
    try:
        release = github_json(f"/releases/tags/dev-{commit}", token)
    except HTTPError as error:
        if error.code != 404:
            raise
        release = {"assets": []}
    asset = next((item for item in release["assets"] if item["name"] == ASSETS[method]
                  and item["state"] == "uploaded"), None)
    if asset is None:
        if method == "github":
            raise UpdateError(f"The GitHub build for {commit[:7]}/dev is unavailable. Try again or build on this device.")
        raise UpdateError(f"GitHub Actions has yet to publish the source ZIP for {commit[:7]}/dev.")
    digest = asset.get("digest") or ""
    if not re.fullmatch(r"sha256:[a-f0-9]{64}", digest):
        raise UpdateError("GitHub has not published a SHA-256 checksum for this ZIP.")
    checksum = hashlib.sha256()
    size = 0
    deadline = time.monotonic() + 900
    with github(f"/releases/assets/{int(asset['id'])}", token, "application/octet-stream") as data:
        with output.open("wb") as archive:
            while chunk := data.read(256 * 1024):
                size += len(chunk)
                if size > asset["size"] or time.monotonic() > deadline:
                    raise UpdateError("The ZIP download did not complete as expected.")
                checksum.update(chunk)
                archive.write(chunk)
    if size != asset["size"] or "sha256:" + checksum.hexdigest() != digest:
        raise UpdateError("The downloaded ZIP failed its SHA-256 check.")


def unpack(archive, folder, commit):
    with ZipFile(archive) as bundle:
        names = set()
        for entry in bundle.infolist():
            name = PurePosixPath(entry.filename)
            mode = entry.external_attr >> 16
            if (not name.parts or name.is_absolute() or ".." in name.parts
                    or "\\" in entry.filename or stat.S_ISLNK(mode) or name in names):
                raise UpdateError("The update ZIP contains an invalid path.")
            names.add(name)
        # ZipFile.extract assigns fresh timestamps. Sort each executable
        # (godot and godot-run) ahead of its own capability markers.
        for entry in sorted(bundle.infolist(), key=lambda item: item.filename):
            path = Path(bundle.extract(entry, folder))
            if not entry.is_dir() and (entry.external_attr >> 16) & 0o111:
                path.chmod(0o700)
    if (folder / ".revision").read_text().strip() != commit:
        raise UpdateError("The ZIP contains a different commit from the selected update.")


@contextmanager
def lock(name):
    with (ROOT / name).open("a") as guard:
        try:
            fcntl.flock(guard, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise UpdateError("Another Nooken player operation is in progress.") from None
        yield


def installed(commit):
    path = ROOT / "releases" / revision(commit)
    stamp = path / ".revision"
    if not stamp.is_file() or stamp.read_text().strip() != commit:
        raise UpdateError("The installed Nooken revision could not be found.")
    return path


def selected(name):
    pointer = ROOT / name
    if not pointer.is_symlink():
        return None
    return installed(Path(os.readlink(pointer)).name)


def set_selected(name, release):
    with tempfile.TemporaryDirectory(dir=ROOT) as work:
        pointer = Path(work) / name
        pointer.symlink_to(release.relative_to(ROOT))
        pointer.replace(ROOT / name)


def runtime_env(release):
    env = os.environ.copy()
    for name in ("NOOKEN_PLAYER_PREPARED", "NOOKEN_PLAYER_READY", "NOOKEN_UPDATE_SCRIPT",
                 "NOOKEN_COMPOSITOR_BUILD", "GH_TOKEN", "GITHUB_TOKEN"):
        env.pop(name, None)
    env.update(NOOKEN_PLAYER_BUILD=str(release / "build"),
               NOOKEN_BUILD_REVISION=(release / ".revision").read_text().strip())
    return env


def release_launcher(release):
    current = release / "scripts/launch/linux.sh"
    return current if current.is_file() else release / "linux/run.sh"


def launcher_env(launcher, env):
    # A rollback can boot a release whose launcher still expects the old prefix.
    if "NOOKEN_PLAYER_BUILD" in launcher.read_text(encoding="utf-8"):
        return env
    return {**env, **{_PREVIOUS_PREFIX + key.removeprefix("NOOKEN_"): value
                     for key, value in env.items() if key.startswith("NOOKEN_")}}


def run_logged(release, mode, env, log, seconds):
    launcher = release_launcher(release)
    with log.open("ab") as output:
        # Own the whole subprocess group so a failed import or build cannot
        # keep writing into a release after its staging folder is discarded.
        process = subprocess.Popen(["/bin/bash", launcher, mode],
                                   env=launcher_env(launcher, env), stdout=output, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        try:
            result = process.wait(timeout=seconds)
        except BaseException:
            stop(process)
            raise
    if result:
        raise UpdateError(f"Nooken {mode.removeprefix('--')} failed. See {log}.")


def stop(process):
    if process.poll() is not None:
        return
    os.killpg(process.pid, signal.SIGTERM)
    try:
        process.wait(timeout=8)
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()


def build(release, log):
    # Reuse the editor for imports and the optional release template for play.
    # copytree's default copy2 preserves the capability markers' relative ages.
    current = selected("current")
    if current:
        engine = current / "build/engine"
        if engine.is_dir() and not (release / "build/engine").exists():
            shutil.copytree(engine, release / "build/engine")
    env = runtime_env(release)
    env.setdefault("CARGO_TARGET_DIR", str(ROOT / "cargo"))
    run_logged(release, "--prepare", env, log, 2400)


def validate(release, log):
    env = runtime_env(release)
    env["NOOKEN_PLAYER_PREPARED"] = "1"
    # Smoke tests boot the actual main scene with isolated data and app
    # directories. Nothing inherits the player's save or live MCP inbox.
    with tempfile.TemporaryDirectory(dir=ROOT) as work:
        work = Path(work)
        for name in ("DATA", "CONFIG", "STATE"):
            env[f"XDG_{name}_HOME"] = str(work / name.lower())
        env.pop("NOOKEN_GAME_CONFIG_SOURCE", None)
        env.pop("NOOKEN_GAME_CONFIG", None)
        patch = work / "smoke.toml"
        patch.write_text("[game.session]\nagent_tools_enabled = false\ntutorial_enabled = false\n")
        env["NOOKEN_GAME_CONFIG"] = str(patch)
        run_logged(release, "--update-smoke", env, log, 150)


def publish(staged, commit):
    release = ROOT / "releases" / commit
    staged.rename(release)
    return release


def stage(method, current, commit):
    with lock("install.lock"):
        token = github_token()
        if current and (commit == current or latest(current, token) != commit):
            raise UpdateError("GitHub main has changed. Check for updates again.")
        log = ROOT / "update.log"
        log.write_text(f"Preparing {commit} ({method})\n")
        with tempfile.TemporaryDirectory(prefix=".update-", dir=ROOT) as work:
            work = Path(work)
            archive, candidate = work / "update.zip", work / "release"
            candidate.mkdir()
            report("downloading")
            download(method, commit, token, archive)
            unpack(archive, candidate, commit)
            if method == "client":
                report("building")
                build(candidate, log)
            report("validating")
            validate(candidate, log)
            dest = ROOT / "releases" / commit
            # A revision already verified by this installer is immutable.
            release = installed(commit) if dest.exists() else publish(candidate, commit)
            set_selected("pending", release)
        report("ready", revision=commit)


def seed():
    # The web installer validates the tagged tarball before writing its revision.
    # A developer checkout always uses committed files, even if it has local edits.
    from_archive = not (SOURCE / ".git").exists()
    if from_archive:
        commit = revision((SOURCE / ".revision").read_text().strip())
    else:
        commit = revision(subprocess.check_output(
            ["git", "-C", SOURCE, "rev-parse", "HEAD"], text=True).strip())
    inputs = ("game", "platform/bridge", "platform/linux", "platform/window-manager", "plugins",
              "scripts/launch", "scripts/stage-extras.sh", "tests/game/update_smoke.gd")
    log = ROOT / "update.log"
    with lock("install.lock"), tempfile.TemporaryDirectory(prefix=".setup-", dir=ROOT) as work:
        if (ROOT / "releases" / commit).exists():
            return installed(commit)
        work = Path(work)
        archive = work / "source.tar"
        candidate = work / "release"
        candidate.mkdir()
        if from_archive:
            for name in inputs:
                source = SOURCE / name
                target = candidate / name
                target.parent.mkdir(parents=True, exist_ok=True)
                if source.is_dir():
                    shutil.copytree(source, target)
                else:
                    shutil.copy2(source, target)
        else:
            subprocess.run(["git", "-C", SOURCE, "archive", "-o", archive, commit, *inputs], check=True)
            subprocess.run(["tar", "-xf", archive, "-C", candidate], check=True)
        (candidate / ".revision").write_text(commit + "\n")
        log.write_text(f"Preparing initial installation of {commit}\n")
        build(candidate, log)
        validate(candidate, log)
        return publish(candidate, commit)


def register_windows_link(program, distro, user):
    # Windows invokes the Linux launcher directly. Keep the URI a single argument
    # after --exec and out of both PowerShell and the Linux shell.
    if not all(re.fullmatch(r"[\w.-]+", part) for part in (distro, user)):
        return
    if not re.fullmatch(r"/[\w./-]+", str(program)):
        return
    reg = shutil.which("reg.exe")
    if not reg:
        return
    key = r"HKCU\Software\Classes\nooken"

    def registry(*args):
        return subprocess.run([reg, *args], capture_output=True, timeout=5).returncode

    if registry("query", key) != 1:
        return  # Preserve an existing association.
    # WSL treats quotes around a space-free distribution name literally.
    command = (rf'"%SystemRoot%\System32\wsl.exe" --distribution {distro} --user {user} '
               f'--exec {program} --plugin-link "%1"')
    if not registry("add", key + r"\shell\open\command", "/ve", "/t", "REG_EXPAND_SZ", "/d", command, "/f"):
        registry("add", key, "/ve", "/d", "URL:Nooken", "/f")
        registry("add", key, "/v", "URL Protocol", "/d", "", "/f")


def install_plugin_handler(release):
    launcher = release / "platform/linux/desktop/start-player"
    if not launcher.is_file():
        return
    program = HOME / ".local/bin/nooken"
    program.parent.mkdir(parents=True, exist_ok=True)
    if not program.exists() and not program.is_symlink():
        shutil.copyfile(launcher, program)
        program.chmod(0o755)
    if not program.is_file() or program.read_bytes() != launcher.read_bytes():
        return  # Leave personal launchers and their associations alone.
    apps = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "applications"
    apps.mkdir(parents=True, exist_ok=True)
    entry = apps / "nooken-plugin.desktop"
    quoted = ''.join('\\' + char if char in '\\"$`' else char for char in str(program))
    command = quoted.replace('\\', '\\\\').replace('%', '%%')
    content = ('[Desktop Entry]\nType=Application\nName=Nooken\nNoDisplay=true\n'
               f'Exec="{command}" --plugin-link %u\nMimeType=x-scheme-handler/nooken;\n')
    if not entry.is_file() or entry.read_text() != content:
        entry.write_text(content)
        if shutil.which("update-desktop-database"):
            subprocess.run(["update-desktop-database", apps], check=False)
    distro = os.environ.get("WSL_DISTRO_NAME")
    if distro and ROOT == Path.home() / ".local/opt/puffin-bay/player" and HOME == Path.home():
        register_windows_link(program, distro, pwd.getpwuid(os.getuid()).pw_name)


def request_plugin(arguments):
    if len(arguments) == 3 and arguments[:2] == ["plugin", "install"]:
        slug = arguments[2]
    elif len(arguments) == 2 and arguments[0] == "--plugin-link" and arguments[1].startswith("nooken://install/"):
        slug = arguments[1].removeprefix("nooken://install/")
    else:
        raise UpdateError("Use nooken plugin install <catalog-slug>.")
    if not re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,199}", slug):
        raise UpdateError("Invalid plugin identifier.")
    folder = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share") / "GameOS/Puffin Bay"
    folder.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder) as work:
        request = Path(work) / "plugin-install.request"
        request.touch(mode=0o600)
        request.write_text("nooken://install/" + slug)
        request.replace(folder / request.name)
    print("Review the plugin in Nooken.")
    try:
        with lock("player.lock"):
            pass
    except UpdateError:
        return 0  # The running player picks up the request.
    return launch([])


def install_agent_links(release):
    # All these links follow one installation pointer, including during a rollback.
    # Existing personal skills and command files remain in place.
    previous_mcp = Path("linux/mcp")
    mcp = Path("platform/linux/mcp")
    if not (release / mcp).is_dir():
        mcp = previous_mcp
    previous_skill = Path("skills/puffin-bay")
    nooken_skill = Path("skills/nooken")
    skill = nooken_skill if (release / mcp / nooken_skill).is_dir() else previous_skill
    config = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
    roots = {HOME / ".agents/skills", HOME / ".codex/skills", HOME / ".claude/skills",
             HOME / ".config/opencode/skills", config / "opencode/skills"}
    for name in ("CODEX_HOME", "CLAUDE_CONFIG_DIR"):
        if os.environ.get(name):
            roots.add(Path(os.environ[name]) / "skills")
    links = [(folder / "nooken", skill) for folder in sorted(roots)]
    for folder in sorted(roots):
        legacy_link = folder / previous_skill.name
        if legacy_link.is_symlink() and Path(os.readlink(legacy_link)) in {
            ROOT / "current" / mcp / previous_skill, ROOT / "current" / previous_mcp / previous_skill,
            ROOT / "current" / mcp / nooken_skill,
        }:
            links.append((legacy_link, skill))
    links.extend((HOME / ".local/bin" / command, Path("launch.sh"))
                 for command in ("nooken-mcp", "landside-mcp", "puffin-bay-mcp"))
    for dest, relative in links:
        if not (release / mcp / relative).exists():
            raise UpdateError(f"The release is missing {mcp / relative}.")
    for dest, relative in links:
        dest.parent.mkdir(parents=True, exist_ok=True)
        target = ROOT / "current" / mcp / relative
        try:
            dest.symlink_to(target)
        except FileExistsError:
            existing = Path(os.readlink(dest)) if dest.is_symlink() else None
            if existing == target:
                continue
            known = {ROOT / "current" / previous_mcp / relative}
            if relative in (previous_skill, nooken_skill):
                known.update(ROOT / "current" / directory / candidate
                             for directory in (mcp, previous_mcp) for candidate in (previous_skill, nooken_skill))
            if existing in known:
                with tempfile.TemporaryDirectory(dir=dest.parent) as work:
                    replacement = Path(work) / dest.name
                    replacement.symlink_to(target)
                    replacement.replace(dest)
            else:
                print(f"Kept existing agent files at {dest}", file=sys.stderr)


def launch_one(release, arguments, activate, recovered=False):
    commit = release.name
    print(f"Nooken {commit[:7]}/dev", flush=True)
    env = runtime_env(release)
    try:
        install_plugin_handler(release)
    except (OSError, subprocess.TimeoutExpired) as error:
        print(f"Couldn’t register Nooken links: {error}", file=sys.stderr)
    update_script = release / "scripts/launch/player.py"
    if not update_script.is_file():
        update_script = Path(__file__).resolve()
    env.update(NOOKEN_PLAYER_PREPARED="1", NOOKEN_UPDATE_SCRIPT=str(update_script),
               NOOKEN_SOURCE_PROJECT=os.environ.get("NOOKEN_SOURCE_PROJECT", str(LAUNCH_SOURCE)))
    if not env.get("NOOKEN_GAME_CONFIG"):
        for path in ("game/game.local.toml", "island/game.local.toml"):
            local = LAUNCH_SOURCE / path
            if local.is_file():
                env["NOOKEN_GAME_CONFIG"] = str(local)
                break
    if recovered:
        env["NOOKEN_UPDATE_RECOVERED"] = "1"
    with tempfile.TemporaryDirectory(prefix=".boot-", dir=ROOT) as work:
        ready = Path(work) / "ready"
        if activate:
            env["NOOKEN_PLAYER_READY"] = str(ready)
        launcher = release_launcher(release)
        process = subprocess.Popen(["/bin/bash", launcher, *arguments],
                                   env=launcher_env(launcher, env), start_new_session=True)
        try:
            if activate:
                deadline = time.monotonic() + 120
                while not ready.is_file():
                    if process.poll() is not None or time.monotonic() > deadline:
                        return 1, False
                    time.sleep(.15)
                # Allow a first rendered interval before replacing the installed player.
                time.sleep(1)
                if process.poll() is not None or ready.read_text() != commit:
                    return 1, False
                install_agent_links(release)
                set_selected("current", release)
                if selected("pending") == release:
                    (ROOT / "pending").unlink(missing_ok=True)
            return process.wait(), True
        finally:
            stop(process)


def launch(arguments):
    with lock("player.lock"):
        current = selected("current")
        if not current:
            pending = selected("pending")
            if not pending:
                current = seed()
                install_agent_links(current)
                set_selected("current", current)
        if arguments == ["--prepare"]:
            return 0
        recovered = False
        while True:
            pending = selected("pending")
            if pending and pending != current:
                try:
                    status, healthy = launch_one(pending, arguments, True)
                except (UpdateError, OSError) as error:
                    print(f"Couldn’t activate the update: {error}", file=sys.stderr)
                    status, healthy = 1, False
                if healthy:
                    current = pending
                else:
                    if selected("pending") == pending:
                        (ROOT / "pending").unlink(missing_ok=True)
                    if not current:
                        raise UpdateError("The first installed revision did not start. See the player log.")
                    print("The update did not start. Opening the installed revision.", file=sys.stderr)
                    recovered = True
                    continue
            else:
                install_agent_links(current)
                status, _ = launch_one(current, arguments, False, recovered)
                recovered = False
            if status != RESTART or not selected("pending"):
                return status


def main(args):
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise UpdateError("The development updater requires x86-64 Linux.")
    os.umask(0o077)
    (ROOT / "releases").mkdir(parents=True, exist_ok=True)
    if args and args[0] == "launch":
        # Terminating the supervisor also closes the process group it launched.
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))
        if args[1:2] in (["plugin"], ["--plugin-link"]):
            return request_plugin(args[1:])
        return launch(args[1:])
    if len(args) == 2 and args[0] == "check":
        current = revision(args[1])
        head = latest(current, github_token())
        report("current" if head == current else "available", revision=head)
        return 0
    if len(args) == 3 and args[0] in ASSETS:
        stage(args[0], revision(args[1]), revision(args[2]))
        return 0
    if len(args) == 3 and args[0] == "bootstrap" and args[1] in ASSETS and not selected("current"):
        stage(args[1], "", revision(args[2]))
        return 0
    raise UpdateError("Unknown Nooken player action.")


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (UpdateError, HTTPError, URLError, OSError, subprocess.SubprocessError,
            BadZipFile, ValueError, KeyError) as error:
        if isinstance(error, HTTPError):
            message = f"GitHub returned HTTP {error.code}. Check your GitHub access and try again."
        elif isinstance(error, (URLError, TimeoutError)):
            message = "Could not reach GitHub. Check the connection and try again."
        elif isinstance(error, UpdateError):
            message = str(error)
        else:
            message = f"The update could not finish ({type(error).__name__}). Check the player log."
        if sys.argv[1:2] == ["launch"]:
            print(message, file=sys.stderr)
        else:
            report("error", message=message)
        sys.exit(1)
