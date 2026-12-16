"""Run the userinfo-drop test inside an isolated CoD4 server.

Builds dev-tools/tests/userinfo-drop-engine.cpp as a plugin against the selected
checkout's engine source and loads it into a fixture server with two synthetic
clients. The plugin sends "userinfo" commands through the engine's client command
handler as a game client does, so the engine's drop and the game's userinfo
callback run. The fixture's script copy records each callback instead of running
the player name, FPS and AFK handlers. The engine binary must be built from the
same source.
"""

from pathlib import Path
import re
import subprocess
import sys
import uuid

from gsc_fixture import ROOT, parse_options, prepare_fixture, run_prepared_fixture

PLUGIN_NAME = "userinfo_drop_test"
PLUGIN_SOURCE = Path(__file__).resolve().parent / "userinfo-drop-engine.cpp"
COMPLETION_MARKER = "USERINFO COMPLETE"
CONTAINER_ROOT = "/workspace"
USERINFO_EVENT = "opencj/events/userinfochanged.gsc"


def record_userinfo_callbacks(mod):
    """Make the production userinfo event only record who it ran for."""
    path = mod / USERINFO_EVENT
    source, count = re.subn(
        r"(?ms)^main\s*\(\s*\)\s*\{.*?^\}",
        lambda match: "main()\n{\n    self openCJ\\platformTest::recordUserinfoCallback();\n}",
        path.read_text(),
    )
    if count != 1:
        raise RuntimeError("The userinfo event entry point was not found in " + USERINFO_EVENT)
    path.write_text(source)


def build_plugin(home):
    """Compile the test plugin in the build container; exit with its output on failure."""
    plugin_path = home / "plugins" / (PLUGIN_NAME + ".so")
    build = subprocess.run(
        [
            "docker",
            "compose",
            "run",
            "--rm",
            "--no-deps",
            "build",
            "g++",
            "-m32",
            "-std=c++11",
            "-msse2",
            "-mfpmath=sse",
            "-fPIC",
            "-shared",
            "-DCOD4",
            CONTAINER_ROOT + "/" + PLUGIN_SOURCE.relative_to(ROOT).as_posix(),
            "-o",
            CONTAINER_ROOT + "/" + plugin_path.relative_to(ROOT).as_posix(),
        ],
        cwd=ROOT / "dev-tools",
        capture_output=True,
        text=True,
    )
    (home / "build.log").write_text(build.stdout + build.stderr)
    if build.returncode != 0:
        print((build.stdout + build.stderr)[-8000:])
        sys.exit(build.returncode)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/userinfo-drop.gsc",
        completion_marker=COMPLETION_MARKER,
    )
    home = ROOT / "dev-tools/local" / ("userinfo-drop-" + uuid.uuid4().hex[:8])
    # Only the userinfo callback runs; connection callbacks stay empty.
    source_hashes, _ = prepare_fixture(
        options, home, retained_callbacks=("CodeCallback_UserInfoChanged",)
    )
    record_userinfo_callbacks(home / "mods/opencj")
    build_plugin(home)
    run_prepared_fixture(
        options, home, options.maps[0], source_hashes, plugin_names=(PLUGIN_NAME,)
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
