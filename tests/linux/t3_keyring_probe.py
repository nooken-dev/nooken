"""Check Secret Service activation on two isolated Linux session buses."""

from contextlib import contextmanager
from pathlib import Path
import os
import shutil
import socket
import subprocess
import tempfile
from time import monotonic


@contextmanager
def session_bus(daemon, env):
    # The address has its own channel so activation logs cannot interfere.
    reader, writer = socket.socketpair()
    with reader, writer:
        reader.settimeout(3)
        fd = writer.fileno()
        with subprocess.Popen(
            [daemon, "--session", "--nofork", "--nopidfile", f"--print-address={fd}"],
            env=env, pass_fds=(fd,), stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        ) as process:
            writer.close()
            try:
                with reader.makefile("rb") as stream:
                    address = stream.readline(4096)
                if not address.startswith(b"unix:") or not address.endswith(b"\n"):
                    raise RuntimeError("Temporary D-Bus did not return a Unix address")
                yield os.fsdecode(address[:-1])
            finally:
                process.terminate()
                try:
                    process.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    process.kill()


def ping(gdbus, address, env):
    command = [
        gdbus, "call", "--address", address, "--timeout", "4",
        "--dest", "org.freedesktop.secrets", "--object-path", "/org/freedesktop/secrets",
        "--method", "org.freedesktop.DBus.Peer.Ping",
    ]
    try:
        result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=5)
    except subprocess.TimeoutExpired:
        return "timed out"
    if result.returncode == 0:
        return "responded"
    if "org.freedesktop.DBus.Error.ServiceUnknown" in result.stderr:
        return "provider missing"
    if "Timeout" in result.stderr or "timed out" in result.stderr:
        return "timed out"
    return "activation failed"


def report_ping(label, gdbus, address, env):
    start = monotonic()
    result = ping(gdbus, address, env)
    print(f"{label}: {result} in {monotonic() - start:.2f}s", flush=True)
    return result


def main():
    daemon = shutil.which("dbus-daemon", path=os.defpath)
    gdbus = shutil.which("gdbus", path=os.defpath)
    if not daemon or not gdbus:
        print("Install dbus-daemon and gdbus to run this probe.")
        return 2
    with tempfile.TemporaryDirectory(prefix="nooked-keyring-") as directory:
        home = Path(directory)
        env = {"HOME": directory, "PATH": os.defpath, "LC_ALL": "C"}
        for key, name in {
            "XDG_CONFIG_HOME": "config", "XDG_DATA_HOME": "data", "XDG_STATE_HOME": "state",
            "XDG_CACHE_HOME": "cache", "XDG_RUNTIME_DIR": "runtime",
        }.items():
            path = home / name
            path.mkdir(mode=0o700)
            env[key] = str(path)
        try:
            with session_bus(daemon, env) as first_bus:
                first = report_ping("Temporary login bus", gdbus, first_bus, env)
                if first == "provider missing":
                    print("SKIP no Secret Service provider installed")
                    return 0
                if first != "responded":
                    return 1
                with session_bus(daemon, env) as second_bus:
                    second = report_ping("Private app bus", gdbus, second_bus, env)
                    return 0 if second == "responded" else 1
        except (OSError, RuntimeError) as error:
            print(f"Could not start the isolated probe: {error}")
            return 2


if __name__ == "__main__":
    raise SystemExit(main())
