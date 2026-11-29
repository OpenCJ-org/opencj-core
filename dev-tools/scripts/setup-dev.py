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
import dev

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


def validate_assets(game_dir, mod_dir, map_name):
    """Check inputs that Windows game installations commonly lack before building."""
    for folder in (game_dir / "main", game_dir / "zone"):
        if not folder.is_dir():
            raise ValueError(f"Required directory is missing: {folder}")
    if not (mod_dir / "mod.ff").is_file() or not list(mod_dir.glob("*.iwd")):
        raise ValueError("MOD_DIR must contain matching compiled OpenCJ mod.ff and IWD assets.")
    if not (game_dir / "steamclient.so").is_file():
        raise ValueError(
            "GAME_DIR needs the Linux CoD4x steamclient.so and its matching support files. "
            "See docs/setup/development.md."
        )
    stock_maps = list((game_dir / "zone").glob(f"*/{map_name}.ff"))
    custom_map = game_dir / "usermaps" / map_name / f"{map_name}.ff"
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


def setup(args):
    """Prepare dependencies and schema, restoring the previous database running state."""
    check_prerequisites()
    env_path = dev.HERE / ".env"
    if not env_path.exists():
        if not args.game_dir:
            raise ValueError("First setup requires --game-dir; optionally supply --mod-dir.")
        _, game_dir, mod_dir = dev.validate_installation(args)
        validate_assets(game_dir, mod_dir, args.map)
        check_new_target()
        dev.initialize(args)
    else:
        print("Keeping existing .env and server configuration; setup options apply only on first run.")

    configuration = dev.compose_configuration()
    server = configuration["services"]["server"]
    mounts = {mount["target"]: mount["source"] for mount in server["volumes"]}
    validate_assets(Path(mounts["/game"]), Path(mounts["/mod-assets"]), server["environment"]["START_MAP"])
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
    args = parser.parse_args()
    try:
        setup(args)
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"Setup failed: {error}", file=sys.stderr)
        print("Existing configuration and data were preserved; fix the cause and rerun.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
