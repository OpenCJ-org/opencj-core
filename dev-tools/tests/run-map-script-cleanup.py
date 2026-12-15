"""Exercise the map overrides with isolated native-engine clients."""

from gsc_fixture import ROOT, parse_options, run_fixture

MAPS = (
    "mp_qube_v3", "mp_rift", "mp_race", "mp_palm_v3", "mp_empyreal",
    "mp_glados", "mp_lucid", "mp_beast_v2", "mp_phoenix", "mp_sunset_v2",
    "mp_christmas", "mp_aphex",
)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/map-script-cleanup.gsc",
        completion_marker="MAP CLEANUP COMPLETE",
        default_maps=MAPS,
    )
    if any(name not in MAPS for name in options.maps):
        raise SystemExit("Select one or more maps covered by this fixture.")
    for map_name in options.maps:
        run_fixture(options, map_name)


if __name__ == "__main__":
    main()
