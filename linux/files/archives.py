"""Select and verify Puffin Bay's private Files runtime from Ubuntu main."""

from concurrent.futures import ThreadPoolExecutor
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

MIRROR = "https://archive.ubuntu.com/ubuntu"
KEYRING = "/usr/share/keyrings/ubuntu-archive-keyring.gpg"
SUITES = ("resolute", "resolute-updates", "resolute-security")
# Only the libraries and data needed in addition to the Noble game image.
# LocalSearch provides schemas. We never register its indexer or other services.
PACKAGES = """
adwaita-icon-theme gnome-desktop3-data gsettings-desktop-schemas
libadwaita-1-0 libblkid1 libc6 libcairo-gobject2 libcairo-script-interpreter2
libcairo2 libdbusmenu-glib4 libdee-1.0-4 libepoxy0 libexiv2-28 libexiv2-data
libfontconfig1 libfreetype6 libgcc-s1 libgdk-pixbuf-2.0-0 libgdk-pixbuf2.0-common
libgexiv2-2 libglib2.0-0t64 libglib2.0-data libglycin-2-0 libglycin-gtk4-2-0
libgnome-autoar-0-0 libgnome-desktop-4-2t64 libgraphene-1.0-0 libgstreamer-gl1.0-0
libgstreamer-plugins-base1.0-0 libgstreamer-plugins-extra1.0-0 libgstreamer1.0-0
libgtk-4-1 libgtk-4-common libharfbuzz-subset0 libharfbuzz0b libicu78
libjson-glib-1.0-0 libmount1 libnautilus-extension4 liborc-0.4-0t64
libpango-1.0-0 libpangocairo-1.0-0 libpangoft2-1.0-0 libpixman-1-0 libpng16-16t64
libportal-gtk4-1 libportal1 libstdc++6 libtinysparql-3.0-0
libunity-protocol-private0 libunity9 libvulkan1 libwayland-client0
libwayland-cursor0 libwayland-egl1 libxkbcommon0 libxkbregistry0 libxml2-16
localsearch nautilus nautilus-data
""".split()


def metadata(root):
    # APT_CONFIG is read before apt.conf.d. Redirect the entire configuration
    # tree to omit host hooks, credentials, extra sources and preferences.
    for name in ("etc/apt.conf.d", "etc/sources.list.d", "etc/preferences.d", "etc/auth.conf.d",
                 "etc/trusted.gpg.d", "state/lists/partial", "cache/archives/partial", "log"):
        (root / name).mkdir(parents=True)
    (root / "status").touch()
    config = root / "apt.conf"
    config.write_text(f"""
Dir::Etc "{root}/etc";
Dir::State "{root}/state";
Dir::State::status "{root}/status";
Dir::Cache "{root}/cache";
Dir::Log "{root}/log";
Acquire::Languages "none";
Acquire::Retries "3";
Acquire::https::Timeout "25";
APT::Get::Always-Include-Phased-Updates "true";
""")
    (root / "etc/sources.list").write_text("".join(
        f"deb [arch=amd64 signed-by={KEYRING}] {MIRROR} {suite} main\n" for suite in SUITES))
    env = dict(os.environ, APT_CONFIG=str(config), LC_ALL="C")
    subprocess.run(["apt-get", "update", "--error-on=any"], env=env, check=True)
    return subprocess.check_output(["apt-cache", "--no-all-versions", "show", *PACKAGES],
                                   env=env, text=True)


def resolve():
    with tempfile.TemporaryDirectory(prefix="puffin-apt-", dir="/tmp") as tmp:
        raw = metadata(Path(tmp))
    records = {}
    for block in raw.strip().split("\n\n"):
        fields = dict(line.split(": ", 1) for line in block.splitlines()
                      if ": " in line and not line[0].isspace())
        name, path, sha = fields["Package"], fields["Filename"], fields["SHA256"]
        if (name in records or fields["Architecture"] not in ("amd64", "all")
                or not re.fullmatch(r"pool/main/[a-z0-9+.-]+/[a-z0-9+.-]+/[a-zA-Z0-9_.+~-]+\.deb", path)
                or ".." in path.split("/") or Path(path).name.split("_")[0] != name
                or not re.fullmatch("[0-9a-f]{64}", sha)):
            raise ValueError(f"Unexpected Ubuntu package record for {name}.")
        records[name] = f"{sha}  {path}\n"
    if set(records) != set(PACKAGES):
        raise ValueError("The signed index does not contain the full Files runtime.")
    Path(".puffin-sha256").write_text("".join(records[name] for name in sorted(records)))


def fetch():
    cache = os.environ.get("PUFFIN_FILES_ARCHIVES")
    archives = Path("archives")
    archives.mkdir()

    def acquire(line):
        sha, path = line.split()
        target = archives / Path(path).name
        if cache:
            # Verify a private copy so a concurrent cache change cannot affect extraction.
            shutil.copyfile(Path(cache) / target.name, target)
        else:
            subprocess.run(["curl", "-q", "--fail", "--silent", "--show-error", "--location",
                            "--proto", "=https", "--proto-redir", "=https", "--retry", "3",
                            "--connect-timeout", "15", "--max-time", "180", "-o", target,
                            f"{MIRROR}/{path}"], check=True)
        with target.open("rb") as stream:
            if hashlib.file_digest(stream, "sha256").hexdigest() != sha:
                raise ValueError(f"SHA256 mismatch for {target.name}.")

    lines = Path(".puffin-sha256").read_text().splitlines()
    print(f"Verifying {len(lines)} Ubuntu archives…", flush=True)
    with ThreadPoolExecutor(max_workers=6) as pool:
        list(pool.map(acquire, lines))


if __name__ == "__main__":
    try:
        {"resolve": resolve, "fetch": fetch}[sys.argv[1]]()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Could not prepare GNOME Files. {error}")
