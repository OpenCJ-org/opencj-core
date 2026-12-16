"""Check that the cleaned pool maps print nothing at start or when players join,
and only message the player who acts."""

import re
import shutil
import uuid
from pathlib import Path

from gsc_fixture import ROOT
from gsc_fixture import parse_options
from gsc_fixture import prepare_fixture
from gsc_fixture import run_maps
from gsc_fixture import run_prepared_fixture

MAPS = (
    "mp_aphex", "mp_blue2", "mp_christmas", "mp_descent_v2", "mp_to_the_moon",
    "mp_lucid", "mp_palm_v3", "mp_qube", "mp_race",
    "mp_empyreal", "mp_glados", "mp_sunset_v2", "mp_unbelievable",
    "mp_dream", "mp_il_jump", "mp_palm_v2", "mp_pfx_evacuate", "mp_phoenix",
    "mp_rift", "mp_the_extreme_v2",
    "mp_sierra", "mp_legacy", "mp_splinter", "mp_chance", "mp_brony_v2", "mp_12",
    "mp_void_v2", "mp_on_the_sky", "mp_qube_v2", "mp_ruins", "mp_restyled_v3",
    "mp_4_seasons", "mp_mosaic",
    "mp_brony", "mp_descent", "mp_descent_v3", "mp_minecraft", "mp_mody_v2",
    "mp_mody_v4", "mp_spirits", "mp_toxic",
    "mp_eb_explicitbouncers", "mp_eb_xmas", "mp_mario", "mp_miner_r4", "mp_portal",
    "mp_ramp", "mp_sonic", "mp_two",
)

# Maps whose own scripts contain no print call. Their messages, if any, come from
# the shared helper, which is always observed. mp_pfx_evacuate has no override
# and runs the script in its own fastfile.
MAPS_WITHOUT_OWN_PRINTS = (
    "mp_brony_v2", "mp_empyreal", "mp_pfx_evacuate", "mp_rift", "mp_spirits",
    "mp_sonic", "mp_two",
)

# The fixture waits 13 seconds after the simulated join, and some maps answer a
# touch only seconds later, so a run takes longer than the harness default.
COMPLETION_TIMEOUT_SECONDS = 120

# An optional receiver on the same line, then the print call. A call without a
# receiver runs on the level and reaches every player.
PRINT_CALL = re.compile(r"\b(\w+[ \t]+)?iPrintLn(?:Bold)?\s*\(", re.IGNORECASE)

# A call of the earthquake function. It is never called on an entity.
EARTHQUAKE_CALL = re.compile(r"(?<![\w\\:])earthquake\s*\(", re.IGNORECASE)

# A call into another script, such as maps\mp\mp_glados_inter::main(), or an
# #include line.
SCRIPT_REFERENCE = re.compile(r"\bmaps\\mp\\([\w\\]+)\s*(?:::|;)", re.IGNORECASE)


def record_prints(path):
    """Send the prints of one private script copy to the fixture's recorder."""
    text, count = PRINT_CALL.subn(
        lambda match: (match.group(1) or "") + r"ocj\testRecorder::recordPrint(",
        path.read_text(),
    )
    return text, count


def record_earthquakes(text):
    """Send the earthquakes of one map script to the fixture, which records who shakes."""
    return EARTHQUAKE_CALL.sub(lambda match: r"ocj\testRecorder::recordEarthquake(", text)


def find_map_scripts(mod, map_name):
    """Return the map's root script and the map scripts it uses, directly or not.

    Shared helpers (names starting with an underscore) and gametype scripts are
    not the map's own and are not followed. Script paths are case-insensitive in
    the game, so references are matched without case.
    """
    scripts_folder = mod / "maps/mp"
    scripts_by_name = {}
    for path in scripts_folder.rglob("*.gsc"):
        name = path.relative_to(scripts_folder).with_suffix("").as_posix().lower()
        scripts_by_name[name] = path
    root = scripts_by_name.get(map_name.lower())
    if root is None:
        return []
    found = [root]
    pending = [root]
    while pending:
        text = pending.pop().read_text()
        for reference in SCRIPT_REFERENCE.findall(text):
            name = reference.replace("\\", "/").lower()
            if name.startswith("_") or name.startswith("gametypes/"):
                continue
            path = scripts_by_name.get(name)
            if path is not None and path not in found:
                found.append(path)
                pending.append(path)
    return found


RECORDER = """// Test only: map scripts may call ocj scripts, not OpenCJ's own, so this forwards
// what they print or shake to the fixture.
recordPrint(message)
{
    self openCJ\\platformTest::recordPrint(message);
}

recordEarthquake(scale, durationSeconds, source, radius)
{
    openCJ\\platformTest::recordEarthquake(scale, durationSeconds, source, radius);
}
"""


def install_recorder(mod):
    """Install the forwarding helper the rewritten map scripts call."""
    (mod / "ocj/testrecorder.gsc").write_text(RECORDER)
    shutil.copyfile(Path(__file__).with_name("map-field-access.gsc"), mod / "ocj/testaccess.gsc")


def install_observers(mod, map_name):
    install_recorder(mod)
    api = mod / "ocj/map.gsc"
    text = api.read_text()
    if text.count("self shakeScreenForPlayer(") != 1:
        raise RuntimeError("Expected one player shake in the ocj module")
    api.write_text(text.replace("self shakeScreenForPlayer(",
                                r"self openCJ\platformTest::recordPlayerShake("))
    """Record the prints of the map's own scripts and of the shared map helper, and
    the earthquakes of the map's own scripts."""
    map_scripts = find_map_scripts(mod, map_name)
    map_print_count = 0
    for path in map_scripts:
        text, count = record_prints(path)
        path.write_text(record_earthquakes(text))
        map_print_count += count
    if map_name in MAPS_WITHOUT_OWN_PRINTS:
        if map_print_count:
            raise RuntimeError(map_name + " is listed without prints, but its scripts print")
    elif map_print_count == 0:
        raise RuntimeError("No print calls found to observe in the scripts of " + map_name)
    helper = mod / "ocj/map.gsc"
    text, _ = record_prints(helper)
    helper.write_text(text)
    observed = [path.relative_to(mod).as_posix() for path in map_scripts]
    print(map_name + " observes " + (", ".join(observed) or "no map script"), flush=True)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/map-messages.gsc",
        completion_marker="MAP MESSAGES COMPLETE",
        default_maps=MAPS,
    )
    if any(map_name not in MAPS for map_name in options.maps):
        raise SystemExit("Choose maps covered by this fixture: " + ", ".join(MAPS))

    def run_one(map_name):
        home = ROOT / "dev-tools/local" / ("map-messages-" + uuid.uuid4().hex[:8])
        source_hashes, _ = prepare_fixture(options, home)
        install_observers(home / "mods/opencj", map_name)
        run_prepared_fixture(
            options, home, map_name, source_hashes,
            timeout_seconds=COMPLETION_TIMEOUT_SECONDS,
            fail_on_console_spam=True,
        )

    run_maps(options.maps, run_one, options.jobs)


if __name__ == "__main__":
    main()

