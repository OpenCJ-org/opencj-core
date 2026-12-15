"""Check that the cleaned pool maps print nothing at start and only message the player who acts."""

import re
import uuid

from gsc_fixture import ROOT
from gsc_fixture import parse_options
from gsc_fixture import prepare_fixture
from gsc_fixture import run_prepared_fixture

MAPS = ("mp_aphex", "mp_blue2", "mp_christmas", "mp_descent_v2", "mp_to_the_moon")

# An optional receiver on the same line, then the print call. A call without a
# receiver runs on the level and reaches every player.
PRINT_CALL = re.compile(r"\b(\w+[ \t]+)?iPrintLn(?:Bold)?\s*\(", re.IGNORECASE)


def record_prints(path):
    """Send the prints of one private script copy to the fixture's recorder."""
    text, count = PRINT_CALL.subn(
        lambda match: (match.group(1) or "") + r"openCJ\platformTest::recordPrint(",
        path.read_text(),
    )
    return text, count


def install_observers(mod, map_name):
    for relative_path in ("maps/mp/" + map_name + ".gsc", "maps/mp/_opencj_map_players.gsc"):
        path = mod / relative_path
        text, count = record_prints(path)
        if count == 0 and relative_path.endswith(map_name + ".gsc"):
            raise RuntimeError("No print calls found to observe in " + relative_path)
        path.write_text(text)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/map-messages.gsc",
        completion_marker="MAP MESSAGES COMPLETE",
        default_maps=MAPS,
    )
    if any(map_name not in MAPS for map_name in options.maps):
        raise SystemExit("Choose maps covered by this fixture: " + ", ".join(MAPS))
    for map_name in options.maps:
        home = ROOT / "dev-tools/local" / ("map-messages-" + uuid.uuid4().hex[:8])
        source_hashes, _ = prepare_fixture(options, home)
        install_observers(home / "mods/opencj", map_name)
        run_prepared_fixture(options, home, map_name, source_hashes)


if __name__ == "__main__":
    main()
