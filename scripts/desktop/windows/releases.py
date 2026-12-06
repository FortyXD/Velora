"""Install versioned upstream Proton releases into the user's Velora library."""
import errno
import hashlib
import json
from pathlib import Path
import re
import shutil
import sys
import tarfile
import tempfile
from urllib.parse import quote
from urllib.request import Request, urlopen

from . import catalog

SOURCES = {"umu": "Open-Wine-Components/umu-proton", "ge": "GloriousEggroll/proton-ge-custom"}


def upstream(source, endpoint):
    if source not in SOURCES:
        raise ValueError("Unknown Proton source.")
    url = f"https://api.github.com/repos/{SOURCES[source]}/releases{endpoint}"
    request = Request(url, headers={"Accept": "application/vnd.github+json", "User-Agent": "Velora-Proton"})
    with urlopen(request, timeout=30) as reply:
        return json.load(reply)


def package(source, release):
    tag = release["tag_name"]
    if release.get("draft") or release.get("prerelease") or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", tag):
        return None
    assets = {asset["name"]: asset for asset in release["assets"]}
    for basename in (tag + "-x86_64", tag):
        filename = basename + ".tar.gz"
        if filename not in assets:
            continue
        asset = assets[filename]
        sha = asset.get("digest") or ""
        if sha.startswith("sha256:") and re.fullmatch(r"[0-9a-f]{64}", sha[7:]):
            sha = sha[7:]
        else:
            sha = ""
        if not sha and basename + ".sha512sum" not in assets:
            continue
        base = f"https://github.com/{SOURCES[source]}/releases/download/{quote(tag)}/"
        return dict(tag=tag, bytes=asset["size"], filename=filename, url=base + filename,
                    sha256=sha, checksum=base + basename + ".sha512sum")
    return None


def available(source, page="1", *, builds=None):
    if not re.fullmatch(r"[1-9][0-9]{0,3}", page):
        raise ValueError("Invalid release page.")
    batch = upstream(source, f"?per_page=30&page={page}")
    if builds is None:
        builds = catalog.proton_builds()
    folder = catalog.builds_directory()
    result = []
    for release in batch:
        if asset := package(source, release):
            path = installed_path(asset["tag"], builds, folder) or folder / asset["filename"].removesuffix(".tar.gz")
            result.append(dict(tag=asset["tag"], bytes=asset["bytes"], path=str(path)))
    return dict(versions=result, page=int(page), nextPage=int(page) + 1 if len(batch) == 30 else None)


def installed_path(tag, builds, folder):
    # umu keeps the upstream architecture suffix; older Velora downloads used the tag.
    names = (tag, tag + "-x86_64")
    for name in names:
        if catalog.is_proton(folder / name):
            return (folder / name).resolve()
    return next((path for path in builds if Path(path).name in names), None)


def register_native_build(build):
    # Native Steam can use the same files as a Flatpak or legacy Velora download.
    # Keep any tool the user already registered under this name.
    for root, client in catalog.steam_roots():
        folder = root / "compatibilitytools.d"
        if client != "steam" or folder == build.parent or not (root / "steamapps").is_dir():
            continue
        folder.mkdir(exist_ok=True)
        try:
            (folder / build.name).symlink_to(build, target_is_directory=True)
        except FileExistsError:
            pass


def install(source, tag, *, builds=None):
    if source not in SOURCES or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", tag):
        raise ValueError("Unknown Proton release.")
    folder = catalog.builds_directory()
    if builds is None:
        builds = catalog.proton_builds()
    if existing := installed_path(tag, builds, folder):
        register_native_build(Path(existing))
        return
    asset = package(source, upstream(source, "/tags/" + quote(tag)))
    if not asset or asset["tag"] != tag:
        raise ValueError("This release has no compatible x86_64 download.")
    target = folder / asset["filename"].removesuffix(".tar.gz")
    expected = asset["sha256"]
    digest = hashlib.sha256()
    if not expected:
        with urlopen(asset["checksum"], timeout=30) as reply:
            fields = reply.read(4096).decode("ascii").strip().split()
        if len(fields) != 2 or not re.fullmatch(r"[0-9a-fA-F]{128}", fields[0]) or fields[1].lstrip("*") != asset["filename"]:
            raise ValueError("Invalid Proton release checksum.")
        expected, digest = fields[0].lower(), hashlib.sha512()
    folder.mkdir(parents=True, exist_ok=True)
    # The caller locks this release. Reclaim its staging files if a previous
    # Settings process was killed while downloading or extracting it.
    prefix = ".download-" + catalog.identity(source, tag) + "-"
    for abandoned in folder.glob(prefix + "*"):
        if abandoned.is_dir() and not abandoned.is_symlink():
            shutil.rmtree(abandoned)
    with tempfile.TemporaryDirectory(prefix=prefix, dir=folder) as temp:
        staging = Path(temp)
        archive = staging / "build.tar.gz"
        received, percent = 0, -1
        with urlopen(asset["url"], timeout=60) as reply, archive.open("wb") as out:
            while chunk := reply.read(1024 * 1024):
                received += len(chunk)
                if received > asset["bytes"]:
                    raise ValueError("Proton download size does not match the release.")
                out.write(chunk)
                digest.update(chunk)
                progress = received * 100 // max(1, asset["bytes"])
                if progress != percent:
                    print(f"{tag} · {progress}%", file=sys.stderr, flush=True)
                    percent = progress
        if received != asset["bytes"] or digest.hexdigest() != expected:
            raise ValueError("Proton download failed verification. Retry the download.")
        print("Extracting Proton…", file=sys.stderr, flush=True)
        unpacked = staging / "unpacked"
        unpacked.mkdir()
        try:
            with tarfile.open(archive, "r:gz") as tar:
                tar.extractall(unpacked, filter="data")
        except (tarfile.TarError, EOFError) as exc:
            raise ValueError(f"Could not extract Proton: {exc}") from exc
        extracted = [p for p in unpacked.iterdir() if p.is_dir() and not p.is_symlink() and catalog.is_proton(p)]
        if len(extracted) != 1:
            raise ValueError("The archive does not contain a Proton build.")
        try:
            extracted[0].rename(target)
        except OSError as error:
            if error.errno not in (errno.EEXIST, errno.ENOTEMPTY) or not catalog.is_proton(target):
                raise
    register_native_build(target)
