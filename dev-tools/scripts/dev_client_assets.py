#!/usr/bin/env python3
"""Install a client build (mod.ff and z_opencj.iwd) on the development server and game.

Weapon files are in both outputs and each side reads a different copy (the server
mod.ff, the client the IWD), so always install both files from the same build.

    server  Run on the development host. Replaces mod.ff and z_opencj.iwd in the
            server's MOD_DIR, keeps the previous files in --backup-dir, restarts the
            server (a changed fastfile needs a full restart) and restores its map.
    client  Run on the developer's machine. The game keeps a loaded mod's IWDs open,
            so on Windows an IWD cannot be overwritten while the mod is loaded. Each
            build's IWD is therefore copied in under its own name,
            z_opencj_<first 8 hex digits of its SHA-256>.iwd, next to the open one,
            and older OpenCJ IWDs are deleted as soon as the game no longer holds
            them. mod.ff is not held open and is replaced in place.

A pure server lists its IWDs by name and checksum, and a client downloads any
listed name it lacks. The development server's start script (server.sh)
therefore links MOD_DIR's z_opencj.iwd into the running mod under the same
content-derived name, so server and client agree without a download.

The client part needs only the Python standard library, so it can run from a copy
read over SSH (python - client ...). Production servers keep the plain names.
"""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import time

FASTFILE_NAME = "mod.ff"
SERVER_IWD_NAME = "z_opencj.iwd"
CLIENT_IWD_PATTERN = re.compile(r"z_opencj(_[0-9a-f]{8})?\.iwd")
CLIENT_IWD_DIGEST_CHARACTERS = 8
GAME_PORT = 28960
STATUS_TIMEOUT_SECONDS = 3
SERVER_START_TIMEOUT_SECONDS = 120
MAP_LOAD_TIMEOUT_SECONDS = 120
DOCKER_SOCKET = "/var/run/docker.sock"


def file_digest(path):
    digest = hashlib.sha256()
    with open(path, "rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def client_iwd_name(iwd_path):
    """Name a build's IWD after its contents, so each build gets a file of its own."""
    return "z_opencj_" + file_digest(iwd_path)[:CLIENT_IWD_DIGEST_CHARACTERS] + ".iwd"


def require_build_files(mod_ff, iwd):
    for path in (mod_ff, iwd):
        if not path.is_file():
            raise ValueError(f"Missing build output: {path}")


# Client ------------------------------------------------------------------------


def replace_client_fastfile(mod_ff, mod_folder):
    """Replace mod.ff through a temporary file; keep the previous one as mod.ff.previous."""
    target = mod_folder / FASTFILE_NAME
    temporary = mod_folder / (FASTFILE_NAME + ".next")
    shutil.copyfile(mod_ff, temporary)
    if target.exists():
        shutil.copyfile(target, mod_folder / (FASTFILE_NAME + ".previous"))
    try:
        os.replace(temporary, target)
    except PermissionError as error:
        temporary.unlink()
        raise RuntimeError("The game holds mod.ff open; unload the mod and run this again") from error


def remove_older_client_iwds(mod_folder, current_name):
    """Delete other OpenCJ IWDs; return the ones the game still holds open."""
    still_open = []
    for path in sorted(mod_folder.iterdir()):
        is_opencj_iwd = CLIENT_IWD_PATTERN.fullmatch(path.name) is not None
        if not is_opencj_iwd or path.name == current_name:
            continue
        try:
            path.unlink()
        except PermissionError:
            still_open.append(path.name)
    return still_open


def install_client(mod_ff, iwd, mod_folder):
    """Install one build in the game's mod folder without needing the mod unloaded."""
    require_build_files(mod_ff, iwd)
    if not mod_folder.is_dir():
        raise ValueError(f"Missing client mod folder: {mod_folder}")
    iwd_name = client_iwd_name(iwd)
    target_iwd = mod_folder / iwd_name
    if not target_iwd.exists() or file_digest(target_iwd) != file_digest(iwd):
        temporary = mod_folder / (iwd_name + ".next")
        shutil.copyfile(iwd, temporary)
        os.replace(temporary, target_iwd)
    replace_client_fastfile(mod_ff, mod_folder)
    still_open = remove_older_client_iwds(mod_folder, iwd_name)
    return {"iwd": iwd_name, "stillOpen": still_open}


# Server ------------------------------------------------------------------------


def load_development_module():
    """Import dev.py only for the server part; the client part runs without a checkout."""
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import dev

    return dev


def server_settings(dev):
    """Read MOD_DIR, the published game port and the running server container."""
    service = dev.compose_configuration()["services"]["server"]
    mod_dir = None
    for volume in service.get("volumes", []):
        if volume.get("target") == "/mod-assets":
            mod_dir = Path(volume["source"])
    if mod_dir is None:
        raise RuntimeError("The server service mounts no /mod-assets folder")
    published_port = None
    host_ip = "127.0.0.1"
    for port in service.get("ports", []):
        if int(port.get("target", 0)) == GAME_PORT and port.get("protocol") == "udp":
            published_port = int(port["published"])
            if port.get("host_ip") not in (None, "", "0.0.0.0"):
                host_ip = port["host_ip"]
    if published_port is None:
        raise RuntimeError("The server service publishes no UDP game port")
    # Compose finds compose.yaml from the working directory, as dev.py's own calls do.
    container = subprocess.check_output(
        dev.compose_command("ps", "-q", "server"), cwd=dev.HERE, text=True
    ).strip()
    if not container:
        raise RuntimeError("The development server is not running; start it with dev.py up")
    return mod_dir, (host_ip, published_port), container


def server_map(address):
    """Return the running map from a status query, or None while the server is down."""
    query = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    query.settimeout(STATUS_TIMEOUT_SECONDS)
    try:
        query.sendto(b"\xff\xff\xff\xffgetstatus", address)
        lines = query.recv(65535).decode("latin-1").splitlines()
    except OSError:
        return None
    finally:
        query.close()
    if len(lines) < 2:
        return None
    fields = lines[1].split("\\")
    info = dict(zip(fields[1::2], fields[2::2]))
    return info.get("mapname")


def wait_for_map(address, expected_map, timeout_seconds):
    deadline = time.monotonic() + timeout_seconds
    while time.monotonic() < deadline:
        current_map = server_map(address)
        if current_map is not None and (expected_map is None or current_map == expected_map):
            return current_map
        time.sleep(1)
    return None


def send_console_command(container, command):
    """Type one line into the server console (the container's attached stdin)."""
    connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    connection.settimeout(5)
    try:
        connection.connect(DOCKER_SOCKET)
        request = (
            f"POST /containers/{container}/attach?stream=1&stdin=1 HTTP/1.1\r\n"
            "Host: localhost\r\nConnection: Upgrade\r\nUpgrade: tcp\r\nContent-Length: 0\r\n\r\n"
        )
        connection.sendall(request.encode())
        header = b""
        while b"\r\n\r\n" not in header:
            block = connection.recv(4096)
            if not block:
                raise RuntimeError("Docker closed the console connection")
            header += block
        status_line = header.split(b"\r\n")[0]
        if b" 101 " not in status_line and b" 200 " not in status_line:
            raise RuntimeError("Docker refused the console connection: " + status_line.decode())
        connection.sendall((command + "\n").encode())
        time.sleep(0.5)
    finally:
        connection.close()


def back_up_server_files(mod_dir, backup_dir):
    """Copy the current mod.ff and z_opencj.iwd into a new timestamped backup folder."""
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    target = backup_dir / stamp
    target.mkdir(parents=True)
    for name in (FASTFILE_NAME, SERVER_IWD_NAME):
        source = mod_dir / name
        if source.exists():
            shutil.copy2(source, target / name)
    return target


def write_server_files(mod_dir, mod_ff, iwd, container):
    """Replace both files atomically; a root-owned MOD_DIR is written from the server image."""
    if os.access(mod_dir, os.W_OK):
        for source, name in ((mod_ff, FASTFILE_NAME), (iwd, SERVER_IWD_NAME)):
            temporary = mod_dir / (name + ".next")
            shutil.copyfile(source, temporary)
            os.chmod(temporary, 0o644)
            os.replace(temporary, mod_dir / name)
        return
    image = subprocess.check_output(
        ["docker", "inspect", "--format", "{{.Config.Image}}", container], text=True
    ).strip()
    script = (
        f"cp /n/{FASTFILE_NAME} /m/{FASTFILE_NAME}.next && chmod 644 /m/{FASTFILE_NAME}.next"
        f" && cp /n/{SERVER_IWD_NAME} /m/{SERVER_IWD_NAME}.next && chmod 644 /m/{SERVER_IWD_NAME}.next"
        f" && mv /m/{FASTFILE_NAME}.next /m/{FASTFILE_NAME}"
        f" && mv /m/{SERVER_IWD_NAME}.next /m/{SERVER_IWD_NAME}"
    )
    subprocess.run(
        [
            "docker", "run", "--rm", "--entrypoint", "sh", "-u", "root",
            "-v", f"{mod_dir}:/m",
            "-v", f"{mod_ff.resolve()}:/n/{FASTFILE_NAME}:ro",
            "-v", f"{iwd.resolve()}:/n/{SERVER_IWD_NAME}:ro",
            image, "-c", script,
        ],
        check=True, capture_output=True, timeout=120,
    )


def install_server(mod_ff, iwd, backup_dir):
    """Install one build on the development server, restart it and restore its map."""
    require_build_files(mod_ff, iwd)
    dev = load_development_module()
    mod_dir, address, container = server_settings(dev)
    map_before = server_map(address)
    if map_before is None:
        raise RuntimeError("The development server does not answer status queries")
    backup = back_up_server_files(mod_dir, backup_dir)

    subprocess.run(["docker", "stop", container], check=True, capture_output=True, timeout=60)
    write_server_files(mod_dir, mod_ff, iwd, container)
    subprocess.run(["docker", "start", container], check=True, capture_output=True, timeout=60)

    map_after = wait_for_map(address, None, SERVER_START_TIMEOUT_SECONDS)
    if map_after is None:
        raise RuntimeError("The development server did not start; previous files are in " + str(backup))
    if map_after != map_before:
        send_console_command(container, "map " + map_before)
        map_after = wait_for_map(address, map_before, MAP_LOAD_TIMEOUT_SECONDS)
        if map_after is None:
            raise RuntimeError("The previous map " + map_before + " did not load")
    return {
        "map": map_after,
        "modFf": file_digest(mod_dir / FASTFILE_NAME),
        "iwd": file_digest(mod_dir / SERVER_IWD_NAME),
        "backup": str(backup),
        "clientIwd": client_iwd_name(iwd),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    server_parser = commands.add_parser("server", help="install on the development server")
    client_parser = commands.add_parser("client", help="install in the game's mod folder")
    for command_parser in (server_parser, client_parser):
        command_parser.add_argument("--mod-ff", type=Path, required=True)
        command_parser.add_argument("--iwd", type=Path, required=True)
    server_parser.add_argument("--backup-dir", type=Path, required=True,
                               help="private folder for the replaced files")
    client_parser.add_argument("--mod-folder", type=Path, required=True,
                               help="the game's development mod folder (mods/opencj_dev)")
    options = parser.parse_args()
    try:
        if options.command == "server":
            result = install_server(options.mod_ff, options.iwd, options.backup_dir)
        else:
            result = install_client(options.mod_ff, options.iwd, options.mod_folder)
    except (OSError, RuntimeError, ValueError, subprocess.CalledProcessError) as error:
        print(f"{options.command} install failed: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
