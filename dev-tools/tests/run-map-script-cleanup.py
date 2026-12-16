"""Exercise the map overrides with isolated native-engine clients."""

import shutil
import uuid
from pathlib import Path

from gsc_fixture import FIXTURE_SETTINGS, ROOT, parse_options, prepare_fixture, run_maps, run_prepared_fixture

MAPS = (
    "mp_qube_v3", "mp_rift", "mp_race", "mp_palm_v3", "mp_empyreal",
    "mp_glados", "mp_lucid", "mp_beast_v2", "mp_phoenix", "mp_sunset_v2",
    "mp_christmas", "mp_aphex",
    "mp_qube", "mp_breeze_v2", "mp_skypia_v1", "mp_spectrum",
    "mp_cyber", "mp_swift", "mp_unbelievable",
    "mp_dream", "mp_il_jump", "mp_palm_v2", "mp_the_extreme_v2",
    "mp_sierra", "mp_legacy", "mp_splinter", "mp_marble_v2", "mp_chance", "mp_brony_v2", "mp_12",
    "mp_void_v2", "mp_on_the_sky", "mp_qube_v2", "mp_ruins", "mp_restyled_v3", "mp_4_seasons",
    "mp_mosaic",
    "mp_brony", "mp_descent", "mp_descent_v3", "mp_minecraft", "mp_mody_v2", "mp_mody_v4",
    "mp_spirits", "mp_toxic",
    "mp_eb_explicitbouncers", "mp_eb_xmas", "mp_mario", "mp_miner_r4", "mp_portal",
    "mp_ramp", "mp_sonic", "mp_two",
)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/map-script-cleanup.gsc",
        completion_marker="MAP CLEANUP COMPLETE",
        default_maps=MAPS,
    )
    if any(name not in MAPS for name in options.maps):
        raise SystemExit("Select one or more maps covered by this fixture.")

    def run_one(map_name):
        home = ROOT / "dev-tools/local" / ("demo-viewing-24-" + uuid.uuid4().hex[:8])
        source_hashes, _ = prepare_fixture(options, home)
        # The fixture reads the overrides' own fields through this test-only helper.
        shutil.copyfile(Path(__file__).with_name("map-field-access.gsc"), home / "mods/opencj/ocj/testaccess.gsc")
        run_prepared_fixture(options, home, map_name, source_hashes,
                             extra_settings=FIXTURE_SETTINGS.get(options.fixture.name),
                             fail_on_console_spam=True)

    run_maps(options.maps, run_one, options.jobs)


if __name__ == "__main__":
    main()
