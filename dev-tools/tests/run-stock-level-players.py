"""Check the stock level.players list through real engine connects and disconnects on mp_toxic.

The engine's connect and disconnect callbacks and OpenCJ's own handlers stay in place.
Only the handlers' calls into other components are removed in the fixture's script copy:
those need the database-backed start-up, which an isolated server does not run.
"""

import re
import uuid

from gsc_fixture import ROOT, parse_options, prepare_fixture, run_prepared_fixture

FIXTURE_MAP = "mp_toxic"
# Tracked cleanup scripts for the fixture map, removed from the fixture copy.
ORIGINAL_MAP_SCRIPTS = ("maps/mp/mp_toxic.gsc", "maps/mp/toxic_inter.gsc")
LIFECYCLE_CALLBACKS = ("CodeCallback_PlayerConnect", "CodeCallback_PlayerDisconnect")
LIFECYCLE_HANDLERS = ("opencj/events/playerconnect.gsc", "opencj/events/playerdisconnect.gsc")
# Script built-ins that order the lifecycle; every other call reaches another component.
LIFECYCLE_BUILTINS = {"notify", "waittill", "endon"}
CALL_STATEMENT = re.compile(
    r"^\s*(?:(?:self|level)\s+)?(?:thread\s+)?(?:(?P<file>[\w\\]+)::)?(?P<name>\w+)\s*\(.*\)\s*;"
    r"\s*(?://.*)?$"
)
FUNCTION_DEFINITION = re.compile(r"(?m)^(\w+)\s*\([^)]*\)")
# Map start lowers the Inter platform, then raising it, 60 idle seconds and lowering it again.
COMPLETION_TIMEOUT_SECONDS = 150


def keep_only_lifecycle(handler):
    """Drop calls into other components; keep notifies, waits and the handler's own functions."""
    source = handler.read_text()
    own_functions = set(FUNCTION_DEFINITION.findall(source))
    kept_lines = []
    removed_calls = 0
    for line in source.splitlines(keepends=True):
        call = CALL_STATEMENT.match(line)
        is_own_call = call is not None and call.group("file") is None and (
            call.group("name") in own_functions or call.group("name") in LIFECYCLE_BUILTINS
        )
        if call is not None and not is_own_call:
            removed_calls += 1
            continue
        kept_lines.append(line)
    handler.write_text("".join(kept_lines))
    return removed_calls


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/stock-level-players.gsc",
        completion_marker="STOCK PLAYERS COMPLETE",
        default_maps=(FIXTURE_MAP,),
    )
    if options.maps != [FIXTURE_MAP]:
        raise SystemExit("This fixture requires mp_toxic and its Inter platform script.")
    home = ROOT / "dev-tools/local" / ("stock-level-players-" + uuid.uuid4().hex[:8])
    source_hashes, _ = prepare_fixture(options, home, retained_callbacks=LIFECYCLE_CALLBACKS)
    for handler in LIFECYCLE_HANDLERS:
        removed_calls = keep_only_lifecycle(home / "mods/opencj" / handler)
        print(handler + ": removed " + str(removed_calls) + " calls into other components")
    # The fixture proves that an unreviewed map looping over level.players works, so it
    # runs mp_toxic's own scripts rather than the tracked cleanup in server-gsc.
    for override in ORIGINAL_MAP_SCRIPTS:
        (home / "mods/opencj" / override).unlink(missing_ok=True)
    run_prepared_fixture(
        options,
        home,
        FIXTURE_MAP,
        source_hashes,
        timeout_seconds=COMPLETION_TIMEOUT_SECONDS,
        # Four slots let a kicked client's slot stay unused while another joins.
        # developer (set by the shared harness) already stops the server on a script
        # runtime error. developer_script is left off: it also enables stock asserts, and
        # mp_toxic runs maps\mp\_load::main() twice, which only that assert rejects.
        extra_settings={"sv_maxclients": "4"},
    )


if __name__ == "__main__":
    main()
