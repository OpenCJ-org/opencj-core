"""Run the client video restart test inside an isolated CoD4 server.

Builds dev-tools/tests/vid-restart-engine.cpp as a plugin against the selected
checkout's engine source and loads it into a fixture server with one synthetic
client. The plugin hands "vdr" commands to the engine's client command handler,
so the production callback and scripts run as after a real vid_restart. The
engine binary must be built from the same source.
"""

import subprocess
import sys
import uuid

from gsc_fixture import ROOT, parse_options, prepare_fixture, run_prepared_fixture

PLUGIN_NAME = "vid_restart_test"
TEST_SOURCE = "dev-tools/tests/vid-restart-engine.cpp"
COMPLETION_MARKER = "VID RESTART COMPLETE"
CONTAINER_ROOT = "/workspace"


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
            CONTAINER_ROOT + "/" + TEST_SOURCE,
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
        default_fixture=ROOT / "dev-tools/tests/vid-restart.gsc",
        completion_marker=COMPLETION_MARKER,
    )
    home = ROOT / "dev-tools/local" / ("vid-restart-" + uuid.uuid4().hex[:8])
    # Only the callback under test runs; connection callbacks stay empty.
    source_hashes, _ = prepare_fixture(
        options, home, retained_callbacks=("CodeCallback_VidRestart",)
    )
    build_plugin(home)
    run_prepared_fixture(
        options, home, options.maps[0], source_hashes, plugin_names=(PLUGIN_NAME,)
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
