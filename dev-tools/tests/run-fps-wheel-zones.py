"""Measure the FPS wheel strip's zones with the engine and compare or write the zone table.

Builds dev-tools/tests/fps-wheel-zones-engine.cpp as a plugin, runs it in a throwaway server
(the tutorial AutoFPS test runner's isolation: no published ports, database or players) and
reads which frame rate gains most at every strip column. By default it fails when the result
differs from client-mod/source/fps_wheel_zones.json, the table build_fps_wheel.py draws;
--write replaces that table instead. Output stays in ignored dev-tools/local/.
"""

import argparse
import importlib.util
import json
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ZONE_TABLE = ROOT / "client-mod/source/fps_wheel_zones.json"
LOG_PREFIX = "FPSWHEEL ZONES"
# Measuring 16 strips of 8192 columns takes a few minutes.
MAX_WAIT_SECONDS = 1200


def load_runner():
    """The tutorial test runner, whose isolated-server helpers this measurement reuses."""
    path = ROOT / "dev-tools/tests/run-tutorial-autofps.py"
    spec = importlib.util.spec_from_file_location("run_tutorial_autofps", path)
    module = importlib.util.module_from_spec(spec)
    sys.path.insert(0, str(path.parent))
    spec.loader.exec_module(module)
    module.MAX_WAIT_SECONDS = MAX_WAIT_SECONDS
    return module


def parse_runs(log):
    """Zone runs per strip name, from the plugin's RUN lines: {name: [[column, rate], ...]}."""
    strips = {}
    for line in log.splitlines():
        if LOG_PREFIX + " RUN " not in line:
            continue
        mode, rate_set, speed_range, column, rate = line.split(LOG_PREFIX + " RUN ")[1].split()
        name = f"{mode}{rate_set}_{speed_range}"
        strips.setdefault(name, []).append([int(column), int(rate)])
    return strips


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", help="Engine inside this checkout (host or /workspace/... path)")
    parser.add_argument("--write", action="store_true", help="Replace the committed zone table")
    options = parser.parse_args()

    runner = load_runner()
    suite = runner.Suite(
        "dev-tools/tests/fps-wheel-zones-engine.cpp",
        "fps_wheel_zones",
        LOG_PREFIX,
        "mp_killhouse",
    )
    binary = runner.engine_path(parser, options.binary)
    home = ROOT / "dev-tools/local" / f"fps-wheel-zones-{uuid.uuid4().hex[:8]}"
    home.mkdir(parents=True)
    plugin_path = runner.build_plugin(home, suite)
    runner.prepare_home(home, plugin_path, suite)
    log = runner.run_server(home, suite.default_map, binary, suite)
    (home / "console.log").write_text(log)
    print("Log: " + str(home / "console.log"))

    if LOG_PREFIX + " COMPLETE failures=0" not in log:
        print(LOG_PREFIX + " FAIL: the measurement did not finish")
        sys.exit(1)
    measured = parse_runs(log)
    if options.write:
        ZONE_TABLE.write_text(json.dumps({"strips": measured}, indent=1, sort_keys=True) + "\n")
        print(f"{LOG_PREFIX} wrote {len(measured)} strips to {ZONE_TABLE.relative_to(ROOT)}")
        return
    committed = json.loads(ZONE_TABLE.read_text())["strips"]
    differing = sorted(name for name in set(measured) | set(committed)
                       if measured.get(name) != committed.get(name))
    if differing:
        print(f"{LOG_PREFIX} FAIL: the engine's zones differ from the table for {differing}")
        sys.exit(1)
    print(f"{LOG_PREFIX} PASS: {len(measured)} strips match the engine")


if __name__ == "__main__":
    main()
