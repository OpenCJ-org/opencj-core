"""Run the movement-command time limit test inside an isolated CoD4 server.

Builds dev-tools/tests/usercmd-time-engine.cpp as a plugin against the selected
checkout's engine source and loads it into a fixture server with one synthetic
client. The engine binary must be built from that same source. Besides the
plugin's own checks, this runner counts the engine's log lines: many refused
commands from one client may write only one.
"""

import subprocess
import sys
import uuid

from gsc_fixture import ROOT, parse_options, prepare_fixture, run_prepared_fixture

PLUGIN_NAME = "usercmd_time_test"
TEST_SOURCE = "dev-tools/tests/usercmd-time-engine.cpp"
COMPLETION_MARKER = "USERCMD TIME COMPLETE"
REFUSAL_LOG_TEXT = "Dropping movement commands from client"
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
        default_fixture=ROOT / "dev-tools/tests/usercmd-time.gsc",
        completion_marker=COMPLETION_MARKER,
    )
    home = ROOT / "dev-tools/local" / ("usercmd-time-" + uuid.uuid4().hex[:8])
    # No engine callback is retained: the test needs a connected client only.
    source_hashes, _ = prepare_fixture(options, home, retained_callbacks=())
    build_plugin(home)
    run_prepared_fixture(
        options, home, options.maps[0], source_hashes, plugin_names=(PLUGIN_NAME,)
    )

    refusal_log_lines = (home / "console.log").read_text().count(REFUSAL_LOG_TEXT)
    print(f"Refused-command log lines: {refusal_log_lines} (expected 1)")
    if refusal_log_lines != 1:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
