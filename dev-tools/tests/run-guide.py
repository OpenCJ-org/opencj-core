"""Run the player guide GSC fixture (dev-tools/tests/guide.gsc) in an isolated server."""

from gsc_fixture import ROOT, parse_options, run_fixture


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/guide.gsc",
        completion_marker="GUIDE COMPLETE",
    )
    for map_name in options.maps:
        run_fixture(options, map_name)


if __name__ == "__main__":
    main()
