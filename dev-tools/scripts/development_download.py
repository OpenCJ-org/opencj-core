"""Run SteamCMD and dependency acquisition without exposing host credentials to it."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys

import dev

OWNER_LABEL = "io.opencj.development-assets"
DOWNLOAD_TIMEOUT_SECONDS = 2 * 60 * 60 + 120
SUPPORT_FILES = (
    "steamclient.so", "steam_api.so", "main/jcod4x_00.iwd",
    "main/xbase_00.iwd", "zone/cod4x_patchv2.ff",
)


def inspect_owned_volume(name, owner):
    names = subprocess.check_output(
        ["docker", "volume", "ls", "--format", "{{.Name}}",
         "--filter", "name=^" + re.escape(name) + "$"], text=True,
    ).splitlines()
    if not names:
        dev.run("docker", "volume", "create", "--label", OWNER_LABEL + "=" + owner, name)
        return
    metadata = json.loads(subprocess.check_output(["docker", "volume", "inspect", name], text=True))[0]
    if (metadata.get("Labels") or {}).get(OWNER_LABEL) != owner:
        raise ValueError("Steam staging volume belongs to another installation; preserved.")


def helper_command(image, volume, output, container, owner, source, *, bootstrap_only=False):
    """Mount only the downloader's source and output, never the checkout, Docker socket or .env."""
    uid = os.getuid() if sys.platform != "win32" else 1000
    gid = os.getgid() if sys.platform != "win32" else 1000
    command = [
        "docker", "run", "--rm", "--log-driver", "none", "--name", container,
        "--label", OWNER_LABEL + "=" + owner, "--user", f"{uid}:{gid}",
        "--cap-drop", "ALL", "--security-opt", "no-new-privileges:true",
        "--read-only", "--pids-limit", "128", "--memory", "1g",
        "--tmpfs", "/tmp:rw,nosuid,nodev,size=256m,mode=1777",
        "--mount", "type=volume,source=" + volume + ",target=/work",
        "--mount", "type=bind,source=" + str(output) + ",target=/assets",
        "--workdir", "/helper", "--entrypoint", "python3",
    ]
    for name in ("development_assets.py", "assets.py", "steam-sources.json"):
        command.extend([
            "--mount", "type=bind,source=" + str(dev.HERE / "setup" / name)
            + ",target=/helper/" + name + ",readonly",
        ])
    if source is not None:
        game_gid = source.stat().st_gid if sys.platform != "win32" else 0
        command.extend([
            "--group-add", str(game_gid),
            "--mount", "type=bind,source=" + str(source) + ",target=/source,readonly",
        ])
    elif not bootstrap_only:
        command.append("-it")
    command.extend([image, "/helper/development_assets.py"])
    if source is not None:
        command.extend(["--source", "/source"])
    if bootstrap_only:
        command.append("--bootstrap-only")
    return command


def acquire_game(source=None, *, bootstrap_only=False):
    """Reuse complete server assets, otherwise build a separate managed game directory."""
    if source is not None and not bootstrap_only:
        if all((source / name).is_file() for name in SUPPORT_FILES):
            return source
    if source is None and not bootstrap_only and not sys.stdin.isatty():
        raise ValueError("Steam login requires an interactive terminal; rerun setup there.")
    for path in (dev.HERE, source):
        if path is not None and "," in str(path):
            raise ValueError("Docker download bind paths must not contain commas.")
    output = dev.HERE / "local/assets"
    target = output / "game"
    if target.exists() and not bootstrap_only:
        if not (target / ".opencj-development-assets").is_file():
            raise ValueError("Existing game output is not owned by setup; preserved.")
        return target
    project, _ = dev.development_identity()
    owner = project + ":" + dev.HERE.parent.as_posix()
    volume = project + "_steam"
    container = project + "-steam-download"
    image = project + "-asset-tools"
    active = subprocess.check_output(
        ["docker", "ps", "--all", "--quiet", "--filter", "name=^/" + container + "$"],
        text=True,
    ).strip()
    if active:
        raise ValueError("A Steam download already exists for this checkout; finish it before retrying.")
    output.mkdir(parents=True, exist_ok=True)
    dev.run("docker", "build", "-t", image, str(dev.HERE))
    inspect_owned_volume(volume, owner)
    uid = os.getuid() if sys.platform != "win32" else 1000
    gid = os.getgid() if sys.platform != "win32" else 1000
    volume_mount = "type=volume,source=" + volume + ",target=/work"
    dev.run(
        "docker", "run", "--rm", "--user", "0", "--mount", volume_mount,
        "--entrypoint", "sh", image, "-c", f"chown {uid}:{gid} /work && chmod 700 /work",
    )
    succeeded = False
    try:
        subprocess.run(
            helper_command(image, volume, output, container, owner, source,
                           bootstrap_only=bootstrap_only),
            check=True, timeout=DOWNLOAD_TIMEOUT_SECONDS,
        )
        succeeded = True
    finally:
        remaining = subprocess.check_output(
            ["docker", "ps", "--all", "--quiet", "--filter", "name=^/" + container + "$",
             "--filter", "label=" + OWNER_LABEL + "=" + owner], text=True,
        ).split()
        for identifier in remaining:
            dev.run("docker", "rm", "-f", identifier)
        # Docker may kill the Python helper before its finally block runs. Remove login/cache
        # files again from the owned staging volume, while retaining incomplete game downloads.
        dev.run(
            "docker", "run", "--rm", "--user", "0", "--mount", volume_mount,
            "--entrypoint", "python3", image, "-c",
            "import shutil; shutil.rmtree('/work/home', ignore_errors=True)",
        )
        if succeeded:
            dev.run("docker", "volume", "rm", volume)
    return target
