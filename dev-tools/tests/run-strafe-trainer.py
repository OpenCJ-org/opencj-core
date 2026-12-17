"""Check the strafe trainer's good-angle range against the engine's own movement.

Builds dev-tools/tests/strafe-trainer-engine.cpp as a plugin and runs it in a throwaway server
(the tutorial AutoFPS test runner's isolation: no published ports, database or players). The
plugin compares the trainer's range, measured through a real movement command, with an
independent sweep of held wish angles through full Pmove, and checks that the trainer leaves
movement unchanged. Output stays in ignored dev-tools/local/.
"""

import argparse
import importlib.util
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOG_PREFIX = "STRAFE TRAINER"
# The sweep runs about 400 cells of 300 held angles; a few minutes at most.
MAX_WAIT_SECONDS = 900


def load_runner():
    """The tutorial test runner, whose isolated-server helpers this test reuses."""
    path = ROOT / "dev-tools/tests/run-tutorial-autofps.py"
    spec = importlib.util.spec_from_file_location("run_tutorial_autofps", path)
    module = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(path.parent))
    spec.loader.exec_module(module)
    module.MAX_WAIT_SECONDS = MAX_WAIT_SECONDS
    return module


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", help="Engine inside this checkout (host or /workspace/... path)")
    options = parser.parse_args()

    runner = load_runner()
    suite = runner.Suite(
        "dev-tools/tests/strafe-trainer-engine.cpp",
        "strafe_trainer",
        LOG_PREFIX,
        "mp_killhouse",
    )
    binary = runner.engine_path(parser, options.binary)
    log = runner.run_suite(suite, suite.default_map, binary, "strafe-trainer")
    if LOG_PREFIX + " COMPLETE failures=0" not in log:
        print(LOG_PREFIX + " FAIL: see the log above")
        sys.exit(1)
    print(LOG_PREFIX + " PASS")


if __name__ == "__main__":
    main()
