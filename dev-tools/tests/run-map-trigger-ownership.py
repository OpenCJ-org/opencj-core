"""Check per-player map actions and shared machinery with two isolated clients."""

import re
import uuid

from gsc_fixture import ROOT
from gsc_fixture import parse_options
from gsc_fixture import prepare_fixture
from gsc_fixture import run_prepared_fixture

MAPS = (
    "mp_qube_v3", "mp_rift", "mp_race", "mp_palm_v3", "mp_empyreal",
    "mp_lucid", "mp_beast_v2", "mp_phoenix", "mp_sunset_v2",
)


def install_observers(mod):
    """Observe hint delivery and provide deterministic movement inputs in owned copies."""
    path = mod / "maps/mp/_opencj_map_players.gsc"
    text, count = re.subn(
        r"\biPrintLnBold\s*\(",
        lambda match: r"openCJ\platformTest::recordHint(",
        path.read_text(),
        flags=re.IGNORECASE,
    )
    if count != 2:
        raise RuntimeError("Expected hint and teleport-message observation boundaries")
    path.write_text(text)
    path = mod / "maps/mp/mp_rift.gsc"
    text = path.read_text()
    inputs = {
        "moveLeftButtonPressed": "leftInput",
        "moveRightButtonPressed": "noInput",
        "forwardButtonPressed": "noInput",
        "backButtonPressed": "noInput",
    }
    for method, observer in inputs.items():
        text, count = re.subn(
            r"\b" + method + r"\(\)",
            lambda match: "openCJ\\platformTest::" + observer + "()",
            text,
        )
        if count == 0:
            raise RuntimeError("Missing Rift input boundary: " + method)
    path.write_text(text)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/map-trigger-ownership.gsc",
        completion_marker="MAP OWNERSHIP COMPLETE",
        default_maps=MAPS,
    )
    if any(map_name not in MAPS for map_name in options.maps):
        raise SystemExit("Choose a non-GLaDOS map from this cleanup batch.")
    for map_name in options.maps:
        home = ROOT / "dev-tools/local" / ("map-ownership-" + uuid.uuid4().hex[:8])
        source_hashes, _ = prepare_fixture(options, home)
        install_observers(home / "mods/opencj")
        run_prepared_fixture(options, home, map_name, source_hashes)


if __name__ == "__main__":
    main()
