#!/usr/bin/env python3
"""Prepare a manual OpenCJ development installation on Windows or Linux."""

import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import dev
import development_download
import development_host

VOLUME_OWNER_LABEL = "io.opencj.development-source"


def check_prerequisites():
    """Fail before setup writes if the host cannot run the Linux development stack."""
    if sys.platform not in ("linux", "win32"):
        raise ValueError("Development setup supports Windows and Linux.")
    for executable in ("git", "docker"):
        if not shutil.which(executable):
            raise ValueError(f"Install {executable} and make it available on PATH first.")
    version = subprocess.check_output(
        ["docker", "compose", "version", "--short"], text=True, timeout=30
    ).strip()
    match = re.match(r"v?(\d+)\.(\d+)", version)
    if not match or tuple(map(int, match.groups())) < (2, 20):
        raise ValueError("Docker Compose 2.20 or later is required.")
    server_platform = subprocess.check_output(
        ["docker", "info", "--format", "{{.OSType}}/{{.Architecture}}"], text=True, timeout=30
    ).strip()
    if server_platform not in ("linux/x86_64", "linux/amd64"):
        raise ValueError("Use an x86_64 Linux Docker engine; select Linux containers in Docker Desktop.")


def check_new_target():
    """Do not attach a fresh configuration to another installation's resources."""
    project, volume = dev.development_identity()
    containers = subprocess.check_output(
        ["docker", "ps", "--all", "--quiet", "--filter",
         "label=com.docker.compose.project=" + project], text=True,
    ).strip()
    volumes = subprocess.check_output(
        ["docker", "volume", "ls", "--format", "{{.Name}}",
         "--filter", "name=^" + re.escape(volume) + "$"], text=True,
    ).strip()
    if containers or volumes:
        raise ValueError(
            "That development project or volume already exists. Restore its original .env "
            "or choose a new COMPOSE_PROJECT_NAME and DATABASE_VOLUME."
        )


def validate_assets(game_dir, mod_dir, map_name, usermaps_dir=None):
    """Check inputs that Windows game installations commonly lack before building."""
    for folder in (game_dir / "main", game_dir / "zone"):
        if not folder.is_dir():
            raise ValueError(f"Required directory is missing: {folder}")
    if not (mod_dir / "mod.ff").is_file() or not list(mod_dir.glob("*.iwd")):
        raise ValueError("MOD_DIR must contain matching compiled OpenCJ mod.ff and IWD assets.")
    stock_maps = list((game_dir / "zone").glob(f"*/{map_name}.ff"))
    maps = usermaps_dir if usermaps_dir is not None else game_dir / "usermaps"
    custom_map = maps / map_name / f"{map_name}.ff"
    if not stock_maps and not custom_map.is_file():
        raise ValueError(f"Starting map {map_name} is missing from GAME_DIR.")


def prepare_volume(configuration):
    """Create an owned volume; never bootstrap someone else's existing volume."""
    volume_name = configuration["volumes"]["database"]["name"]
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]+", volume_name):
        raise ValueError("Invalid database volume name.")
    source_root = configuration["services"]["build"]["volumes"][0]["source"]
    owner = configuration["name"] + ":" + source_root
    existing = subprocess.check_output(
        ["docker", "volume", "ls", "--format", "{{.Name}}",
         "--filter", "name=^" + re.escape(volume_name) + "$"],
        text=True,
    ).splitlines()
    if not existing:
        dev.run(
            "docker", "volume", "create", "--label",
            VOLUME_OWNER_LABEL + "=" + owner, volume_name,
        )
        return True
    metadata = json.loads(subprocess.check_output(
        ["docker", "volume", "inspect", volume_name], text=True
    ))[0]
    return (metadata.get("Labels") or {}).get(VOLUME_OWNER_LABEL) == owner


def collect_inputs(args):
    """Save nonsecret choices so a prerequisite reboot or interrupted download can resume."""
    if (dev.HERE / ".env").exists():
        return args
    plan_path = dev.HERE / "local/development-setup.json"
    saved = json.loads(plan_path.read_text()) if plan_path.exists() else {}
    if args.game_dir and args.download_game:
        raise ValueError("Choose --game-dir or --download-game, not both.")
    if saved:
        if not getattr(args, "server_country", ""):
            args.server_country = saved.get("server_country", "")
        if not getattr(args, "server_address", None):
            args.server_address = saved.get("server_address")
        if not args.game_dir and not args.download_game:
            args.game_dir = saved.get("game_dir")
            args.download_game = saved.get("download_game", False)
        if not args.mod_dir:
            args.mod_dir = saved.get("mod_dir")
        if not getattr(args, "usermaps_dir", None):
            args.usermaps_dir = saved.get("usermaps_dir")
    if not args.game_dir and not args.download_game:
        if not sys.stdin.isatty():
            raise ValueError("Run setup in a terminal for the Steam login, or supply --game-dir and --mod-dir.")
        answer = input("Download CoD4 using SteamCMD? [Y/n]: ").strip().lower()
        if answer in ("", "y", "yes"):
            args.download_game = True
        elif answer in ("n", "no"):
            args.game_dir = input("Existing CoD4 game directory: ").strip().strip('"')
        else:
            raise ValueError("Answer yes or no.")
    if args.game_dir:
        game = Path(args.game_dir).expanduser().resolve()
        for folder in ("main", "zone"):
            if not (game / folder).is_dir():
                raise ValueError("Game directory must contain main/ and zone/.")
        args.game_dir = str(game)
        candidate = game / "mods/opencj"
        if not args.mod_dir and (candidate / "mod.ff").is_file():
            args.mod_dir = str(candidate)
    if not args.mod_dir:
        if not sys.stdin.isatty():
            raise ValueError("Supply --mod-dir with the compiled OpenCJ mod.ff and IWD files.")
        args.mod_dir = input("Compiled OpenCJ mod directory (mod.ff and IWD files): ").strip().strip('"')
    mod = Path(args.mod_dir).expanduser().resolve()
    if not (mod / "mod.ff").is_file() or not list(mod.glob("*.iwd")):
        raise ValueError("The OpenCJ mod directory needs mod.ff and an IWD file.")
    args.mod_dir = str(mod)
    if not getattr(args, "usermaps_dir", None):
        game_root = Path(args.game_dir) if args.game_dir else None
        if game_root is None and mod.parent.name.lower() == "mods":
            game_root = mod.parent.parent
        candidate = game_root / "usermaps" if game_root else None
        if candidate is not None and candidate.is_dir():
            args.usermaps_dir = str(candidate)
        elif sys.stdin.isatty():
            args.usermaps_dir = input(
                "Existing CoD4 usermaps directory (Enter for an empty development map folder): "
            ).strip().strip('"') or None
        else:
            args.usermaps_dir = None
    if args.usermaps_dir:
        maps = Path(args.usermaps_dir).expanduser().resolve()
        if not maps.is_dir():
            raise ValueError("The selected usermaps directory does not exist.")
        args.usermaps_dir = str(maps)
    plan_path.parent.mkdir(parents=True, exist_ok=True)
    plan_path.write_text(json.dumps({
        "game_dir": args.game_dir, "mod_dir": args.mod_dir, "download_game": args.download_game,
        "usermaps_dir": args.usermaps_dir, "server_address": getattr(args, "server_address", None),
        "server_country": getattr(args, "server_country", ""),
    }, indent=2) + "\n")
    plan_path.chmod(0o600)
    return args


def setup(args):
    """Prepare dependencies and schema, restoring the previous database running state."""
    check_prerequisites()
    env_path = dev.HERE / ".env"
    if not env_path.exists():
        check_new_target()
        supplied_game = Path(args.game_dir).resolve() if args.game_dir else None
        prepared_game = development_download.acquire_game(supplied_game)
        args.game_dir = str(prepared_game)
        _, game_dir, mod_dir = dev.validate_installation(args)
        maps = Path(args.usermaps_dir) if getattr(args, "usermaps_dir", None) else None
        validate_assets(game_dir, mod_dir, args.map, maps)
        dev.initialize(args)
    else:
        print("Keeping existing .env and server configuration; setup options apply only on first run.")

    configuration = dev.compose_configuration()
    server = configuration["services"]["server"]
    mounts = {mount["target"]: mount["source"] for mount in server["volumes"]}
    maps = Path(mounts["/game/usermaps"]) if "/game/usermaps" in mounts else None
    validate_assets(
        Path(mounts["/game"]), Path(mounts["/mod-assets"]),
        server["environment"]["START_MAP"], maps,
    )
    owned_volume = prepare_volume(configuration)
    # Build images without stopping an existing development session.
    dev.compose("build", "build", "server", "database-tools")
    binary = dev.HERE.parent / "cod4x-server" / "bin" / "cod4x18_dedrun"
    if not binary.is_file():
        dev.compose("run", "--rm", "--no-deps", "-T", "build")

    running = subprocess.check_output(
        dev.compose_command("ps", "--status", "running", "--quiet", "db"),
        cwd=dev.HERE, text=True,
    ).strip()
    try:
        dev.start_database()
        mode = "--initialize-if-empty" if owned_volume else "--check"
        dev.compose("run", "--rm", "--no-deps", "-T", "database-tools", mode)
    finally:
        if not running:
            dev.compose("stop", "db")
    print("Development setup ready. No OpenCJ host services or automatic startup were installed.")
    print("From dev-tools: python dev.py up | down | restart | build | status | logs")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    dev.add_initialization_arguments(parser, required=False)
    parser.add_argument("--download-game", action="store_true", help="Obtain game files through interactive SteamCMD")
    args = parser.parse_args()
    try:
        args = collect_inputs(args)
        development_host.ensure_docker(dev.HERE / "local/downloads")
        setup(args)
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        print(f"Setup failed: {error}", file=sys.stderr)
        print("Existing configuration and data were preserved; fix the cause and rerun.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
