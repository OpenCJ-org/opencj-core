"""List what maps' scripts are missing, in isolated loads, for the add-map check.

Normally the first missing script file or function stops a map load, so a map
with several problems needs a round of fixing and reloading for each one. This
runner starts each map in an isolated server with opencj_map_script_standins
on. The engine then gives map scripts empty stand-ins for what they miss,
logs each one, and the map keeps loading, so one run lists every missing script
file and function. A second load with developer_script 1 reports the map's
first script runtime error. The same loads list what the mapper API refuses: each
engine call a map file makes that does nothing in map scripts, each reference to
OpenCJ's own scripts, and the server settings the scripts read but cannot see.

Stand-ins are for this check only. Gameplay servers keep them off, so a broken
map still fails there instead of running without the parts it lost.
Calls from OpenCJ's own scripts never get stand-ins.

Check an installed map, or a candidate map folder (a directory named after the
map with its .ff and .iwd files, inside this checkout, for example under
dev-tools/local/add-map/):

    python3 -B dev-tools/tests/run-map-script-check.py mp_jm_offices
    python3 -B dev-tools/tests/run-map-script-check.py --map-folder dev-tools/local/add-map/mp_x/checked/mp_x

The engine (--binary) must include the stand-in switch. Exit status 0 means
every map loaded with nothing missing and no runtime error.
"""

import functools
import json
import os
from pathlib import Path
import re
import subprocess
import uuid
import zlib

from compose_environment import workspace_file
from gsc_fixture import (
    console_spam,
    CONTROL_TIMEOUT_SECONDS,
    ROOT,
    create_parser,
    prepare_fixture,
    server_command,
    validate_options,
    wait_for_fixture,
)

COMPLETION_MARKER = "MAP SCRIPT CHECK COMPLETE"
STANDINS_ENABLED_LINE = "OPENCJ_SCRIPT_STANDINS on"
STANDIN_LINE = re.compile(
    r"OPENCJ_SCRIPT_STANDIN map=(?P<map>\S+) file=(?P<file>\S+) function=(?P<function>\S+)"
    r" from=(?P<caller>\S+) reason=(?P<reason>\S+)"
)
# The mapper API's log lines (one per refused call, file and map load).
API_LINE = re.compile(r"OpenCJ mapper API: (?P<text>.*)$", re.M)
REFUSED_CALL = re.compile(
    r"(?P<file>\S+) calls (?P<kind>function|method) (?P<name>\w+), which does nothing in map scripts: "
    r"(?P<reason>.*)$"
)
REFUSED_REFERENCE = re.compile(r"map script (?P<file>\S+) may not use OpenCJ's script (?P<script>\S+)\.")
SETTING_READ = re.compile(r"^a map script read the setting (?P<name>\S+), which does nothing")
# setDvar of a server setting changes only the map's own copy: expected, listed for information.
SETTING_SET = re.compile(r"^a map script set the setting (?P<name>\S+), which does nothing: it is a server setting")
# Printed for every map: entity keys only the map's own scripts see. Nothing to do.
MISSING_SOUND = re.compile(r"^a map script plays the sound alias (?P<alias>\S+), which the server has not loaded")
# Players' games also load this stock fastfile, which holds most stock sound aliases;
# the server does not, so the engine reports its aliases as candidates too.
PLAYER_SOUND_FASTFILE = "localized_common_mp.ff"
ENTITY_KEY = re.compile(r"^map entity key \S+ is not shared with OpenCJ's scripts$")
ERROR_BANNER = re.compile(r"\*{7} script (?P<kind>compile|runtime) error \*{7}")
ERROR_BLOCK_END = "************************************"
ERROR_BLOCK_MAX_LINES = 12

# Production settings: script runtime errors do not stop the server, so the
# whole map loads and every stand-in is logged.
LISTING_SETTINGS = {
    "developer": "0",
    "developer_script": "0",
    "opencj_map_script_standins": "1",
    "opencj_report_missing_sounds": "1",
}
# Development settings: the first script runtime error stops the server and
# is printed with its file and line.
RUNTIME_ERROR_SETTINGS = {
    "developer": "1",
    "developer_script": "1",
    "opencj_map_script_standins": "1",
}


def parse_options():
    parser = create_parser(
        default_fixture=ROOT / "dev-tools/tests/map-script-check.gsc",
        completion_marker=COMPLETION_MARKER,
        default_maps=(),
    )
    parser.add_argument(
        "--map-folder",
        type=Path,
        action="append",
        default=[],
        help="Candidate map folder named after the map, inside this checkout; repeatable",
    )
    parser.add_argument("--report", type=Path, help="Also write the results as JSON")
    options = validate_options(parser, parser.parse_args())

    options.map_folders = {}
    for folder in options.map_folder:
        # The folder's main fastfile must exist, inside this checkout, which is
        # what the container sees as /workspace.
        try:
            resolved = workspace_file(folder.resolve() / (folder.name + ".ff")).parent
        except ValueError as error:
            parser.error("--map-folder: " + str(error))
        options.map_folders[resolved.name] = resolved
        if resolved.name not in options.maps:
            options.maps.append(resolved.name)
    if not options.maps:
        parser.error("Name at least one map or --map-folder")
    return options


def use_candidate_map_folder(home, map_folder):
    """Show the server only the candidate map instead of the installed maps."""
    usermaps = home / "usermaps"
    usermaps.unlink()
    usermaps.mkdir()
    # Relative, so the link resolves the same way inside the container's
    # /workspace mount of this checkout.
    (usermaps / map_folder.name).symlink_to(os.path.relpath(map_folder, usermaps))


def run_load(options, map_name, settings, run_name):
    """One isolated server load of map_name; returns its console log."""
    home = ROOT / "dev-tools/local" / ("map-script-check-" + run_name + "-" + uuid.uuid4().hex[:8])
    prepare_fixture(options, home)
    if map_name in options.map_folders:
        use_candidate_map_folder(home, options.map_folders[map_name])

    container_name = "opencj-" + home.name
    try:
        subprocess.run(
            server_command(options, home, container_name, map_name, (), settings),
            cwd=ROOT / "dev-tools",
            check=True,
            capture_output=True,
            timeout=CONTROL_TIMEOUT_SECONDS,
        )
        log = wait_for_fixture(container_name, (options.completion_marker,))
    finally:
        result = subprocess.run(
            ["docker", "rm", "-f", container_name],
            capture_output=True,
            text=True,
            timeout=CONTROL_TIMEOUT_SECONDS,
        )
        # A launch that failed may leave no container; anything else matters.
        if result.returncode != 0 and "No such container:" not in result.stderr:
            raise RuntimeError("Isolated server cleanup failed: " + container_name)
    (home / "console.log").write_text(log)
    return log, home


def first_error(log, kind):
    """The first compile or runtime error block in the log, or None."""
    lines = log.splitlines()
    for index, line in enumerate(lines):
        banner = ERROR_BANNER.search(line)
        if banner is None or banner.group("kind") != kind:
            continue
        block = []
        for detail in lines[index + 1 : index + 1 + ERROR_BLOCK_MAX_LINES]:
            if ERROR_BLOCK_END in detail:
                break
            block.append(detail.replace("^1", "").rstrip())
        return "\n".join(block).strip()
    return None


def missing_items(log):
    items = []
    for match in STANDIN_LINE.finditer(log):
        items.append(
            {
                "file": match.group("file"),
                "function": match.group("function"),
                "reason": match.group("reason"),
                "calledFrom": match.group("caller"),
            }
        )
    return items


@functools.lru_cache(maxsize=1)
def player_sound_fastfiles():
    """The decompressed stock fastfiles with players' sound aliases, or None if not found."""
    settings = (ROOT / "dev-tools/.env").read_text() if (ROOT / "dev-tools/.env").is_file() else ""
    game_dir = re.search(r"^GAME_DIR='([^']*)'", settings, re.M)
    if game_dir is None:
        return None
    files = sorted(Path(game_dir.group(1), "zone").glob("*/" + PLAYER_SOUND_FASTFILE))
    if not files:
        return None
    # A CoD4 fastfile is a 12-byte header followed by one zlib stream.
    return b"".join(zlib.decompress(file.read_bytes()[12:]) for file in files)


def players_have_sound(alias):
    data = player_sound_fastfiles()
    return data is not None and (b"\x00" + alias.encode() + b"\x00") in data


def mapper_api_items(log):
    """What the mapper API refused in this load, grouped for the map record."""
    refused = {}
    references = []
    settings = set()
    settings_set = set()
    sounds = set()
    other = []
    for match in API_LINE.finditer(log):
        line = match.group("text").strip()
        call = REFUSED_CALL.match(line)
        reference = REFUSED_REFERENCE.search(line)
        setting = SETTING_READ.match(line)
        setting_set = SETTING_SET.match(line)
        sound = MISSING_SOUND.match(line)
        if call is not None:
            key = (call.group("kind"), call.group("name"), call.group("reason"))
            refused.setdefault(key, set()).add(call.group("file"))
        elif reference is not None:
            references.append({"file": reference.group("file"), "script": reference.group("script")})
        elif setting is not None:
            settings.add(setting.group("name"))
        elif setting_set is not None:
            settings_set.add(setting_set.group("name"))
        elif sound is not None:
            if not players_have_sound(sound.group("alias")):
                sounds.add(line)
        elif ENTITY_KEY.match(line) is None:
            other.append(line)
    calls = [
        {"kind": kind, "name": name, "reason": reason, "files": sorted(files)}
        for (kind, name, reason), files in sorted(refused.items())
    ]
    return calls, references, sorted(settings), sorted(settings_set), sorted(sounds), other


def check_map(options, map_name):
    listing_log, listing_home = run_load(options, map_name, LISTING_SETTINGS, "list")
    if STANDINS_ENABLED_LINE not in listing_log:
        raise RuntimeError(
            "The engine did not switch stand-ins on; build it from a cod4x-server with "
            "opencj_map_script_standins. Log: " + str(listing_home / "console.log")
        )
    runtime_log, runtime_home = run_load(options, map_name, RUNTIME_ERROR_SETTINGS, "runtime")

    result = {
        "map": map_name,
        "loaded": re.search(re.escape(COMPLETION_MARKER) + r"\s+failures=0", listing_log) is not None,
        "missing": missing_items(listing_log),
        "compileError": first_error(listing_log, "compile"),
        "runtimeError": first_error(runtime_log, "runtime"),
        "logs": [
            str((listing_home / "console.log").relative_to(ROOT)),
            str((runtime_home / "console.log").relative_to(ROOT)),
        ],
    }
    (result["refusedCalls"], result["refusedReferences"], result["settingsRead"], result["settingsSet"],
     result["missingSounds"], result["otherApiLines"]) = mapper_api_items(listing_log)
    result["consoleSpam"] = ["%dx %s" % (count, text) for count, text in console_spam(listing_log)]
    # Settings the scripts read or set for themselves are listed but not counted.
    result["clean"] = (
        result["loaded"]
        and not result["missing"]
        and not result["refusedCalls"]
        and not result["refusedReferences"]
        and not result["otherApiLines"]
        and not result["missingSounds"]
        and not result["consoleSpam"]
        and result["compileError"] is None
        and result["runtimeError"] is None
    )
    return result


def print_result(result):
    print(result["map"] + ": " + ("clean" if result["clean"] else "needs attention"), flush=True)
    if not result["loaded"]:
        print("  did not finish loading", flush=True)
    for item in result["missing"]:
        print(
            "  missing %s: %s::%s (called from %s)"
            % (item["reason"].replace("missing_", ""), item["file"], item["function"], item["calledFrom"]),
            flush=True,
        )
    for reference in result["refusedReferences"]:
        print("  calls OpenCJ's own script (refused): %s uses %s" % (reference["file"], reference["script"]),
              flush=True)
    for call in result["refusedCalls"]:
        print("  does nothing in map scripts: %s %s in %s: %s"
              % (call["kind"], call["name"], ", ".join(call["files"]), call["reason"]), flush=True)
    for line in result["otherApiLines"]:
        print("  mapper API: " + line, flush=True)
    for line in result["missingSounds"]:
        print("  missing sound: " + line, flush=True)
    for line in result["consoleSpam"]:
        print("  console spam: " + line, flush=True)
    if result["settingsRead"]:
        print("  settings read that map scripts cannot see: " + ", ".join(result["settingsRead"]), flush=True)
    if result["settingsSet"]:
        print("  server settings the scripts set for themselves only: " + ", ".join(result["settingsSet"]), flush=True)
    for label in ("compileError", "runtimeError"):
        if result[label] is not None:
            print("  first " + label.replace("Error", " error") + ":", flush=True)
            for line in result[label].splitlines():
                print("    " + line, flush=True)
    print("  logs: " + ", ".join(result["logs"]), flush=True)


def main():
    options = parse_options()
    results = []
    for map_name in options.maps:
        result = check_map(options, map_name)
        print_result(result)
        results.append(result)
    if options.report is not None:
        options.report.write_text(json.dumps(results, indent=2) + "\n")
    return 0 if all(result["clean"] for result in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
