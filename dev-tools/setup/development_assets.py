#!/usr/bin/env python3
"""Acquire development game/support files inside a disposable Linux container."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time

from assets import download_archive
from assets import extract_archive
from assets import sha256_file

APP_ID = "7940"
DOWNLOAD_TIMEOUT_SECONDS = 7200
DOWNLOAD_MAX_BYTES = 16 * 1024 ** 3
FREE_RESERVE_BYTES = 2 * 1024 ** 3
SUPPORT_PREFIX = "cod4x_server-linux_21.2/cod4x-linux-server"
SUPPORT_FILES = (
    "steam_api.so", "steamclient.so", "main/jcod4x_00.iwd",
    "main/xbase_00.iwd", "zone/cod4x_patchv2.ff",
)


def dependency_archive(work, name, dependency):
    cache = work / "cache"
    cache.mkdir(exist_ok=True)
    archive = cache / (name + ".archive")
    if not archive.exists() or sha256_file(archive) != dependency["sha256"]:
        partial = cache / (name + ".partial")
        partial.unlink(missing_ok=True)
        download_archive(dependency["url"], partial, dependency["sha256"])
        os.replace(partial, archive)
    return archive


def validate_stock(directory):
    for name in ("main", "zone"):
        if not (directory / name).is_dir():
            raise ValueError(f"Missing game directory: {name}")
    if not list((directory / "main").glob("*.iwd")):
        raise ValueError("Game files require main/*.iwd.")
    for name in ("common_mp", "localized_common_mp", "mp_killhouse"):
        if not list((directory / "zone").glob(f"*/{name}.ff")):
            raise ValueError("Game files are missing " + name + ".ff.")


def validate_steam_download(download):
    manifest_path = download / "steamapps" / ("appmanifest_" + APP_ID + ".acf")
    if not manifest_path.is_file():
        raise RuntimeError("Steam did not install CoD4. Check account ownership and rerun setup.")
    manifest = manifest_path.read_text()
    if not re.search(r'"appid"\s+"' + APP_ID + r'"', manifest):
        raise RuntimeError("Steam returned a different application.")
    if not re.search(r'"StateFlags"\s+"4"', manifest):
        raise RuntimeError("Steam reports an incomplete download; rerun setup to resume it.")
    validate_stock(download)
    for index in range(14):
        if not (download / "main" / f"iw_{index:02}.iwd").is_file():
            raise RuntimeError("Steam download is missing a stock IWD.")


def directory_bytes(directory):
    total = 0
    for path in directory.rglob("*"):
        try:
            if path.is_file():
                total += path.stat().st_size
        except FileNotFoundError:
            continue
    return total


def run_steamcmd(work, archive, *, bootstrap_only=False):
    """Steam owns the terminal; no password or Steam Guard value enters our arguments/logs."""
    home = work / "home"
    if home.exists():
        shutil.rmtree(home)
    home.mkdir(mode=0o700)
    extract_archive(archive, home)
    for name in ("steamcmd.sh", "linux32/steamcmd", "linux32/steamerrorreporter"):
        (home / name).chmod(0o700)
    download = work / "download"
    download.mkdir(exist_ok=True)
    command = ["bash", str(home / "steamcmd.sh")]
    if bootstrap_only:
        command.append("+quit")
    else:
        print("Sign in with a Steam account owning Call of Duty 4 (2007).", flush=True)
        print("Enter your password and Steam Guard code only when SteamCMD asks.", flush=True)
        username = input("Steam account name: ").strip()
        if not re.fullmatch(r"[A-Za-z0-9_]{1,64}", username):
            raise ValueError("Invalid Steam account name.")
        command.extend([
            "+@sSteamCmdForcePlatformType", "windows",
            "+force_install_dir", str(download), "+login", username,
            "+app_set_config", APP_ID, "language", "english",
            "+app_update", APP_ID, "validate", "+quit",
        ])
    environment = os.environ.copy()
    environment["HOME"] = str(home)
    process = None
    try:
        process = subprocess.Popen(command, cwd=home, env=environment)
        deadline = time.monotonic() + DOWNLOAD_TIMEOUT_SECONDS
        while process.poll() is None:
            if time.monotonic() >= deadline:
                raise RuntimeError("SteamCMD exceeded two hours; rerun setup to resume.")
            if directory_bytes(work) > DOWNLOAD_MAX_BYTES:
                raise RuntimeError("SteamCMD exceeded its 16 GiB staging limit.")
            if shutil.disk_usage(work).free < FREE_RESERVE_BYTES:
                raise RuntimeError("Keep at least 2 GiB free for the Steam download.")
            time.sleep(2)
        if process.returncode:
            raise RuntimeError("SteamCMD failed; rerun setup to resume the download.")
        if not bootstrap_only:
            validate_steam_download(download)
    finally:
        if process is not None and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        shutil.rmtree(home)
    return download


def copy_public_file(source, target):
    if source.is_symlink():
        raise ValueError("Asset links are not accepted: " + str(source))
    if shutil.disk_usage(target.parent).free < source.stat().st_size + FREE_RESERVE_BYTES:
        raise RuntimeError("Insufficient space to prepare game files.")
    shutil.copyfile(source, target)
    target.chmod(0o644)


def publish_game(source, target, support, dependencies):
    """Publish only game assets and notices, excluding Steam login/cache and executables."""
    validate_stock(source)
    stage = target.parent / ("." + target.name + "-candidate")
    if stage.exists():
        if not (stage / ".opencj-development-candidate").is_file():
            raise RuntimeError("Existing staging directory is not owned by setup; preserved.")
        shutil.rmtree(stage)
    stage.mkdir()
    (stage / ".opencj-development-candidate").write_text("1\n")
    folders = (source / "main", source / "zone")
    for folder in folders:
        for path in folder.rglob("*"):
            if path.is_file() and path.suffix.lower() in (".iwd", ".ff", ".arena"):
                if path.is_symlink() or not path.resolve().is_relative_to(source.resolve()):
                    raise ValueError("Game asset escapes its input directory.")
                destination = stage / path.relative_to(source)
                destination.parent.mkdir(parents=True, exist_ok=True)
                copy_public_file(path, destination)
    for name in SUPPORT_FILES:
        destination = stage / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        copy_public_file(support / SUPPORT_PREFIX / name, destination)
    notices = stage / "licenses"
    notices.mkdir(exist_ok=True)
    copy_public_file(support / SUPPORT_PREFIX / "readme.txt", notices / "cod4x-support-readme.txt")
    (notices / "asset-sources.json").write_text(json.dumps(dependencies, indent=2) + "\n")
    (stage / "usermaps").mkdir(exist_ok=True)
    (stage / ".opencj-development-assets").write_text("1\n")
    (stage / ".opencj-development-candidate").unlink()
    os.replace(stage, target)


def prepare(work, target, source=None, *, bootstrap_only=False):
    work.mkdir(parents=True, exist_ok=True)
    if target.exists():
        if not (target / ".opencj-development-assets").is_file():
            raise RuntimeError("Existing asset directory is not owned by this setup; preserved.")
        validate_stock(target)
        for name in SUPPORT_FILES:
            if not (target / name).is_file():
                raise RuntimeError("Installed support files are incomplete; preserved for inspection.")
        return
    dependencies = json.loads(Path(__file__).with_name("steam-sources.json").read_text())
    if source is None:
        steam = dependency_archive(work, "steamcmd", dependencies["steamcmd"])
        source = run_steamcmd(work, steam, bootstrap_only=bootstrap_only)
        if bootstrap_only:
            print("SteamCMD bootstrap verified; account login was not exercised.")
            return
    support_archive = dependency_archive(work, "cod4x-support", dependencies["cod4x-support"])
    support = work / "support"
    if support.exists():
        shutil.rmtree(support)
    support.mkdir()
    extract_archive(support_archive, support)
    publish_game(source, target, support, dependencies)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--work", type=Path, default=Path("/work"))
    parser.add_argument("--target", type=Path, default=Path("/assets/game"))
    parser.add_argument("--bootstrap-only", action="store_true")
    args = parser.parse_args()
    prepare(args.work, args.target, args.source, bootstrap_only=args.bootstrap_only)


if __name__ == "__main__":
    main()
