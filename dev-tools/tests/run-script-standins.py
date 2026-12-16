"""Check the engine's script stand-ins for the add-map check in isolated servers.

- off: without opencj_map_script_standins, a map script's call into a missing
  script file still stops the load.
- on: with it, a missing file, a missing local function and functions missing
  from an existing file get stand-ins over two loads in one server process.
  Each map, file and function is logged exactly once, and a real function
  next to the stand-ins keeps working.
- strict: a call from OpenCJ's mod folder keeps its compile error.
- protected: a script cannot switch stand-ins on.

The map-code probe in dev-tools/tests/script-standins is installed in the
fixture home's main folder, outside OpenCJ's mod folder.
"""

import copy
from collections import Counter
import re
import shutil
import uuid

from gsc_fixture import ROOT, create_parser, prepare_fixture, run_prepared_fixture, validate_options

COMPLETION_MARKER = "SCRIPT STANDINS COMPLETE"
STANDINS_ENABLED_LINE = "OPENCJ_SCRIPT_STANDINS on"
STANDIN_LINE = re.compile(r"OPENCJ_SCRIPT_STANDIN map=\S+ file=(\S+) function=(\S+) from=\S+ reason=(\S+)")
MAP_SCRIPTS = ROOT / "dev-tools/tests/script-standins"
DEVELOPER_SETTINGS = {"developer": "1", "developer_script": "1"}
STANDINS_ON = {**DEVELOPER_SETTINGS, "opencj_map_script_standins": "1"}

# Function names are lower case: the engine stores script names canonically.
EXPECTED_STANDINS = Counter(
    {
        ("maps/mp/standin_missing", "frommissingfile", "missing_file"): 1,
        ("maps/mp/standin_missing", "fromlatefile", "missing_file"): 1,
        ("maps/mp/standin_probe", "missinglocal", "missing_function"): 1,
        ("maps/mp/standin_target", "missingfar", "missing_function"): 1,
        ("maps/mp/standin_target", "missinglate", "missing_function"): 1,
    }
)


def run_scenario(options, fixture_name, settings):
    """Returns (passed, console log) for one isolated server run."""
    scenario = copy.copy(options)
    scenario.fixture = ROOT / "dev-tools/tests" / fixture_name
    home = ROOT / "dev-tools/local" / ("script-standins-" + uuid.uuid4().hex[:8])
    source_hashes, _ = prepare_fixture(scenario, home)
    shutil.copytree(MAP_SCRIPTS, home / "main")
    try:
        run_prepared_fixture(scenario, home, options.maps[0], source_hashes, extra_settings=settings)
        passed = True
    except RuntimeError:
        passed = False
    return passed, (home / "console.log").read_text(errors="replace")


def check(failures, condition, message):
    if not condition:
        failures.append(message)
        print("FAIL " + message, flush=True)


def check_switched_off(options, failures):
    passed, log = run_scenario(options, "script-standins.gsc", DEVELOPER_SETTINGS)
    check(failures, not passed, "off: the map loaded although a script it calls is missing")
    check(
        failures,
        "Could not find script 'maps/mp/standin_missing'" in log,
        "off: no 'Could not find script' error for the missing file",
    )
    check(failures, STANDINS_ENABLED_LINE not in log, "off: stand-ins were switched on")


def check_switched_on(options, failures):
    passed, log = run_scenario(options, "script-standins.gsc", STANDINS_ON)
    check(failures, passed, "on: the probe did not pass both loads")
    check(failures, log.count(STANDINS_ENABLED_LINE) == 2, "on: expected stand-ins on for both loads")
    logged = Counter(STANDIN_LINE.findall(log))
    check(
        failures,
        logged == EXPECTED_STANDINS,
        "on: stand-in lines differ; expected %s, got %s" % (dict(EXPECTED_STANDINS), dict(logged)),
    )


def check_opencj_calls_stay_errors(options, failures):
    passed, log = run_scenario(options, "script-standins-strict.gsc", STANDINS_ON)
    check(failures, not passed, "strict: OpenCJ's call to a missing function was stood in")
    check(
        failures,
        re.search(r"unknown function: \(file 'opencj/platformtest\.gsc'", log) is not None,
        "strict: no 'unknown function' error at OpenCJ's call",
    )


def check_scripts_cannot_switch_on(options, failures):
    passed, log = run_scenario(options, "script-standins-protected.gsc", DEVELOPER_SETTINGS)
    check(failures, passed, "protected: a script switched stand-ins on")
    check(failures, STANDINS_ENABLED_LINE not in log, "protected: stand-ins were on")


def main():
    parser = create_parser(
        default_fixture=ROOT / "dev-tools/tests/script-standins.gsc",
        completion_marker=COMPLETION_MARKER,
        default_maps=("mp_killhouse",),
    )
    options = validate_options(parser, parser.parse_args())
    if len(options.maps) != 1:
        parser.error("Select one map")

    failures = []
    check_switched_off(options, failures)
    check_switched_on(options, failures)
    check_opencj_calls_stay_errors(options, failures)
    check_scripts_cannot_switch_on(options, failures)
    print("SCRIPT STANDINS SUITE failures=%d scenarios=4" % len(failures), flush=True)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
