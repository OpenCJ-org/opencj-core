#!/usr/bin/env python3
"""OpenCJ development environment; Python standard library only."""

import argparse
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "setup"))
import server_browser

MIN_UNPRIVILEGED_PORT = 1024
MAX_PORT = 65535
CREDENTIAL_BYTES = 24
COMPONENTS = ("server-ext", "server-gsc", "server-db", "client-mod", "discord-integration")


def prepare_engine(root):
    """Initialize only a missing CoD4 submodule; preserve existing local work."""
    engine = root / "cod4x-server"
    if (engine / ".git").exists():
        checkout = subprocess.check_output(
            ["git", "-C", str(engine), "rev-parse", "--show-toplevel"], text=True
        ).strip()
        if Path(checkout).resolve() != engine.resolve():
            raise ValueError("The CoD4 engine must be its own submodule checkout.")
        print("Keeping the existing CoD4 engine checkout and local changes.")
        return
    if engine.exists() and any(engine.iterdir()):
        raise ValueError("The CoD4 engine directory is not empty and has no Git checkout.")
    run("git", "-C", str(root), "submodule", "update", "--init", "--", "cod4x-server")


def docker_executable():
    if shutil.which("docker") or sys.platform != "win32":
        return "docker"
    for base in (
        Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/DockerDesktop",
        Path(os.environ.get("ProgramFiles", "C:/Program Files")) / "Docker/Docker",
    ):
        executable = base / "resources/bin/docker.exe"
        if executable.is_file():
            return str(executable)
    return "docker"


def run(*args):
    subprocess.run(args, cwd=HERE, check=True)


def compose_command(*args):
    if not (HERE / ".env").is_file():
        raise ValueError("Run init first.")
    return [docker_executable(), "compose", "--env-file", str(HERE / ".env"), *args]


def compose(*args):
    run(*compose_command(*args))


def compose_configuration():
    """Read resolved settings without printing credentials."""
    output = subprocess.check_output(
        compose_command("config", "--format", "json"), cwd=HERE, text=True
    )
    return json.loads(output)


def start_database():
    compose("up", "-d", "--wait", "--wait-timeout", "330", "db")


def check_database():
    # The SQL transport uses POSIX pipes; run it inside Linux on both host platforms.
    compose("run", "--rm", "--no-deps", "-T", "database-tools", "--check")


def start_server(*, restart=False):
    start_database()
    check_database()
    if restart:
        compose("up", "-d", "--wait", "--force-recreate", "server")
    else:
        compose("up", "-d", "--wait", "server")


def build_engine():
    compose("stop", "server")
    compose("build", "build", "server", "database-tools")
    compose("run", "--rm", "--no-deps", "-T", "build")


def dotenv(value):
    """Quote one Compose value; refuse characters that would change its structure."""
    value = str(value)
    if any(char in value for char in "\r\n'"):
        raise ValueError("Paths must not contain newlines or single quotes.")
    return "'" + value + "'"


def validate_installation(args):
    """Resolve the source and asset paths, rejecting invalid setup inputs before writes."""
    root = HERE.parent
    game_dir = Path(args.game_dir).expanduser().resolve()
    mod_dir = (
        Path(args.mod_dir).expanduser().resolve() if args.mod_dir else game_dir / "mods" / "opencj"
    )
    for folder in (game_dir / "main", game_dir / "zone"):
        if not folder.is_dir():
            raise ValueError(f"Required directory is missing: {folder}")
    if not re.fullmatch(r"[a-z0-9_]+", args.map):
        raise ValueError("Map names may contain lowercase letters, numbers and underscores.")
    if not MIN_UNPRIVILEGED_PORT <= args.port <= MAX_PORT:
        raise ValueError("Port must be between 1024 and 65535.")
    ipaddress.IPv4Address(args.bind_ip)
    for path in (root, game_dir, mod_dir):
        dotenv(path)
    if not (root / ".gitmodules").is_file():
        raise ValueError("Expected the complete opencj-core checkout, including .gitmodules.")
    for name in COMPONENTS:
        if not (root / name).is_dir():
            raise ValueError(f"Missing core component: {name}. Restore the complete checkout.")
    return root, game_dir, mod_dir


def development_identity():
    project = os.environ.get("COMPOSE_PROJECT_NAME", "opencj-dev")
    volume = os.environ.get("DATABASE_VOLUME", project + "_database")
    if not re.fullmatch(r"[a-z0-9][a-z0-9_-]*", project):
        raise ValueError("Invalid COMPOSE_PROJECT_NAME.")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]+", volume):
        raise ValueError("Invalid DATABASE_VOLUME.")
    return project, volume


def initialize(args):
    """Validate the checkout and create private configuration for a new installation."""
    if HERE.name != "dev-tools":
        raise ValueError("Run this helper from the dev-tools directory inside opencj-core.")
    if (HERE / ".env").exists():
        raise ValueError(
            "Already initialized. Edit .env and local/runtime/mods/opencj/opencj-dev.cfg to adjust settings; existing configuration was preserved."
        )
    root, game_dir, mod_dir = validate_installation(args)
    project, volume = development_identity()
    browser_host = server_browser.resolve_host(getattr(args, "server_address", None), args.bind_ip)
    browser_address = server_browser.join_address(browser_host, args.port)
    country = server_browser.validate_country(getattr(args, "server_country", ""))
    server_id = project
    if len(server_id) > 32:
        # Compose names may exceed the database ID limit; retain a readable prefix
        # and distinguish projects whose names differ beyond that prefix.
        suffix = hashlib.sha256(project.encode()).hexdigest()[:8]
        server_id = project[:23] + "-" + suffix
    supplied_maps = getattr(args, "usermaps_dir", None)
    if supplied_maps:
        usermaps_dir = Path(supplied_maps).expanduser().resolve()
        if not usermaps_dir.is_dir():
            raise ValueError("The selected usermaps directory does not exist.")
    elif (game_dir / "usermaps").is_dir():
        usermaps_dir = game_dir / "usermaps"
    else:
        usermaps_dir = HERE / "local/usermaps"
    dotenv(usermaps_dir)
    # Validate paths and options before initialization can fetch engine files.
    prepare_engine(root)
    runtime_dir = HERE / "local" / "runtime"
    runtime_dir.mkdir(parents=True, exist_ok=True)
    (runtime_dir / "plugins").mkdir(exist_ok=True)
    (runtime_dir / "mods" / "opencj").mkdir(parents=True, exist_ok=True)
    (HERE / "local" / "sockets").mkdir(exist_ok=True)
    if usermaps_dir == HERE / "local/usermaps":
        usermaps_dir.mkdir(exist_ok=True)
    database_password = secrets.token_hex(CREDENTIAL_BYTES)
    # Both configurations must use the same fresh gameplay database credential.
    settings = {
        "SOURCE_ROOT": root.as_posix(),
        "GAME_DIR": game_dir.as_posix(),
        "MOD_DIR": mod_dir.as_posix(),
        "USERMAPS_DIR": usermaps_dir.as_posix(),
        "USERMAPS_GID": usermaps_dir.stat().st_gid if sys.platform != "win32" else 0,
        "DEV_UID": os.getuid() if sys.platform != "win32" else 0,
        "DEV_GID": os.getgid() if sys.platform != "win32" else 0,
        "GAME_GID": game_dir.stat().st_gid if sys.platform != "win32" else 0,
        "DB_PASSWORD": database_password,
        "DB_ROOT_PASSWORD": secrets.token_hex(CREDENTIAL_BYTES),
        "SERVER_PORT": args.port,
        "BIND_IP": args.bind_ip,
        "START_MAP": args.map,
        "COMPOSE_PROJECT_NAME": project,
        "DATABASE_VOLUME": volume,
    }
    if sys.platform == "win32":
        settings["COMPOSE_PATH_SEPARATOR"] = "|"
        settings["COMPOSE_FILE"] = "compose.yaml|compose.windows.yaml"
    config = runtime_dir / "mods" / "opencj" / "opencj-dev.cfg"
    if config.exists():
        raise ValueError(f"Existing server configuration preserved: {config}")
    # Game scripts append the CoD version (4) to this database base name.
    config.write_text(
        'set sv_hostname "OpenCJ Development"\n'
        f'set opencj_server_id "{server_id}"\n'
        f'set opencj_server_address "{browser_address}"\n'
        f'set opencj_server_location "{country}"\n'
        'set sv_punkbuster "0"\nset sv_allowDownload "1"\n'
        'set db_host "db"\nset db_port "3306"\nset db_user "opencj"\n'
        f'set db_pass "{database_password}"\nset db_base "openCJ_cod"\n',
        encoding="utf-8",
    )
    config.chmod(0o600)
    env_file = HERE / ".env"
    env_file.write_text(
        "".join(f"{key}={dotenv(value)}\n" for key, value in settings.items()), encoding="utf-8"
    )
    env_file.chmod(0o600)
    print(
        "Initialized. Run python scripts/setup-dev.py to prepare the database and build tools."
    )


def add_initialization_arguments(parser, *, required=True):
    parser.add_argument(
        "--game-dir", required=required, help="Existing CoD4 directory containing main/ and zone/"
    )
    parser.add_argument(
        "--mod-dir", help="Compiled assets directory; defaults to GAME_DIR/mods/opencj"
    )
    parser.add_argument(
        "--usermaps-dir", help="Player's existing usermaps directory, mounted read-only"
    )
    parser.add_argument(
        "--server-address",
        help="Advertised DNS name or IPv4 address; defaults to the bind IP or default-route address",
    )
    parser.add_argument("--server-country", default="", help="Optional country flag code, such as NL")
    parser.add_argument("--map", default="mp_killhouse")
    parser.add_argument("--port", default=28961, type=int)
    parser.add_argument(
        "--bind-ip",
        default="127.0.0.1",
        help="Host IP to publish; use a LAN/VPN IP for remote play",
    )


def main():
    """Dispatch the selected development command and report actionable failures."""
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    init_parser = commands.add_parser(
        "init", help="Initialize the CoD4 submodule and create local configuration"
    )
    add_initialization_arguments(init_parser)
    for command in ("build", "up", "down", "logs", "restart", "check", "status", "db-shell"):
        commands.add_parser(command)
    args = parser.parse_args()
    try:
        if args.command == "init":
            initialize(args)
        elif args.command == "build":
            build_engine()
        elif args.command == "up":
            start_server()
        elif args.command == "restart":
            start_server(restart=True)
        elif args.command == "down":
            compose("down")
        elif args.command == "status":
            compose("ps", "--all")
        elif args.command == "logs":
            compose("logs", "-f", "server")
        elif args.command == "db-shell":
            compose(
                "exec",
                "db",
                "sh",
                "-c",
                'MYSQL_PWD="$MYSQL_PASSWORD" exec mysql -u opencj openCJ_cod4',
            )
        else:
            compose("config", "--quiet")
            compose("ps")
            compose(
                "exec",
                "db",
                "sh",
                "-c",
                'MYSQL_PWD="$MYSQL_PASSWORD" mysql -u opencj openCJ_cod4 -e "SHOW TABLES; SHOW FUNCTION STATUS WHERE Db = DATABASE();"',
            )
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
