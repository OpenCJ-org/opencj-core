"""Check that every module registering a player setting starts after the settings reset.

events/init.gsc calls settings::onInit() more than once, and each call replaces
level.settings with an empty list. A setting registered by a module that starts
before the last call disappears, and the first read of it at a player's spawn is
a script runtime error that drops the player (seen with !bouncehints).

This reads the source: it finds each openCJ\\<module>::onInit() call in
events/init.gsc and the module's own onInit() body. It catches settings that
onInit registers directly, not ones registered through a helper it calls.
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
SCRIPT_ROOT = ROOT / "server-gsc/opencj"
INIT_SCRIPT = SCRIPT_ROOT / "events/init.gsc"
INIT_CALL = re.compile(r"^\s*openCJ\\([\w\\]+)::onInit\s*\(", re.M | re.I)
SETTING_REGISTRATION = re.compile(r"\bopenCJ\\settings::addSetting(?:Bool|Int|Float|String)\s*\(", re.I)
LINE_COMMENT = re.compile(r"//[^\n]*")


def module_path(module_name):
    """openCJ\\huds\\infiniteHuds -> server-gsc/opencj/huds/infinitehuds.gsc"""
    return SCRIPT_ROOT / (module_name.replace("\\", "/").lower() + ".gsc")


def on_init_body(source):
    """The text of the module's top-level onInit() function, or empty when it has none."""
    match = re.search(r"^onInit\s*\(\s*\)\s*\n\{\n(.*?)^\}", source, re.M | re.S)
    if match is None:
        return ""
    return LINE_COMMENT.sub("", match.group(1))


def late_settings(init_source):
    """Modules that register a setting in onInit but start before the last settings reset."""
    calls = [(match.start(), match.group(1)) for match in INIT_CALL.finditer(init_source)]
    reset_positions = [position for position, name in calls if name.lower() == "settings"]
    if not reset_positions:
        raise SystemExit("events/init.gsc does not call settings::onInit()")
    last_reset = reset_positions[-1]
    problems = []
    for position, name in calls:
        if position >= last_reset or name.lower() == "settings":
            continue
        path = module_path(name)
        if not path.is_file():
            raise SystemExit(f"Cannot find the script of openCJ\\{name}: {path.relative_to(ROOT)}")
        if SETTING_REGISTRATION.search(on_init_body(path.read_text())):
            problems.append(name)
    return problems


def main():
    problems = late_settings(INIT_SCRIPT.read_text())
    if problems:
        for name in problems:
            print(f"FAIL: openCJ\\{name}::onInit() registers a setting before the last "
                  "settings::onInit() in events/init.gsc, which discards it")
        sys.exit(1)
    print("Settings init order checked: no setting is registered before the last settings reset")


if __name__ == "__main__":
    main()
