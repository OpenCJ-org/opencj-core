#!/usr/bin/env python3
"""Generate the OpenCJ mapper documentation and the generated parts of the API table.

Sources:
- server-ext/opencj_map_api_table.hpp: what map scripts may call (the engine compiles
  the same file, so the page and the engine cannot disagree).
- server-gsc/ocj/map.gsc: the ocj functions and the /// comments above them.
- dev-tools/tests/mapper-api-examples/*.gsc: example map scripts the tests load.
- docs/mappers/mapper-api.template.md: the hand-written overview.
- OpenCJ's own scripts: the events map scripts may not send, and the dvars OpenCJ's
  scripts may read. Both lists are written into marked sections of the table.

Outputs:
- docs/mappers/mapper-api.md
- the two generated sections of server-ext/opencj_map_api_table.hpp

Usage:
    python3 -B dev-tools/scripts/build_mapper_docs.py          write the outputs
    python3 -B dev-tools/scripts/build_mapper_docs.py --check  fail when they are stale
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLE = ROOT / "server-ext/opencj_map_api_table.hpp"
API_MODULE = ROOT / "server-gsc/ocj/map.gsc"
EXAMPLES = ROOT / "dev-tools/tests/mapper-api-examples"
TEMPLATE = ROOT / "docs/mappers/mapper-api.template.md"
PAGE = ROOT / "docs/mappers/mapper-api.md"

# OpenCJ's own scripts. Their events are reserved for OpenCJ.
OPENCJ_SCRIPT_ROOTS = (
    ROOT / "server-gsc/opencj",
    ROOT / "server-gsc/maps/mp/gametypes",
    ROOT / "server-gsc/ocj",
)
# Test scripts run as OpenCJ code too, so the dvars they read must be readable.
OPENCJ_TEST_SCRIPT_ROOTS = (ROOT / "dev-tools/tests",)

EVENTS_BEGIN = "// BEGIN GENERATED OPENCJ EVENTS"
EVENTS_END = "// END GENERATED OPENCJ EVENTS"
DVARS_BEGIN = "// BEGIN GENERATED OPENCJ READABLE DVARS"
DVARS_END = "// END GENERATED OPENCJ READABLE DVARS"

# Safety net: OpenCJ's scripts must never read these; the natives that need them read
# them directly. The check fails if a script starts reading one.
SECRET_DVARS = ("rcon_password", "g_password", "sv_privatepassword", "sv_authtoken")
SECRET_DVAR_PREFIX = "db_"
OPENCJ_DVAR_PREFIX = "opencj_"

QUOTED = r'"((?:[^"\\]|\\.)*)"'
ENTRY = re.compile(
    r"OCJ_MAP_(FUNCTION|METHOD)\(" + QUOTED + r",\s*(OCJ_\w+),\s*" + QUOTED + r",\s*" + QUOTED + r"\)"
)
SINGLE_ARGUMENT_ENTRIES = {
    "readable": re.compile(r"OCJ_MAP_READABLE_DVAR\(" + QUOTED + r"\)"),
    "server": re.compile(r"OCJ_MAP_SERVER_DVAR\(" + QUOTED + r"\)"),
    "movement": re.compile(r"OCJ_MAP_MOVEMENT_DVAR\(" + QUOTED + r"\)"),
    "client": re.compile(r"OCJ_MAP_CLIENT_DVAR\(" + QUOTED + r"\)"),
    "compat": re.compile(r"OCJ_MAP_COMPAT_SCRIPT\(" + QUOTED + r"\)"),
}
WEAPON = re.compile(r"OCJ_MAP_WEAPON\(" + QUOTED + r",\s*" + QUOTED + r"\)")
EVENT_USE = re.compile(r'\b(?:waittill|endon|notify)\s*\(\s*"([^"]+)"', re.IGNORECASE)
DVAR_READ = re.compile(r'\bget[cd]var(?:int|float)?\s*\(\s*"([^"]+)"', re.IGNORECASE)
FUNCTION_DEFINITION = re.compile(r"^([A-Za-z_]\w*)\s*\(([^)]*)\)\s*$")
POLICY_TEXT = {
    "OCJ_ALLOW": "yes",
    "OCJ_WRAP": "with limits",
}


def strip_gsc_comments(text):
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def opencj_scripts(roots):
    for root in roots:
        for path in sorted(root.rglob("*")):
            if path.suffix.lower() in (".gsc", ".gsx") and "mapper-api-examples" not in path.parts:
                yield path


def collect_opencj_events():
    events = set()
    for path in opencj_scripts(OPENCJ_SCRIPT_ROOTS):
        for name in EVENT_USE.findall(strip_gsc_comments(path.read_text(errors="replace"))):
            events.add(name.lower())
    return sorted(events)


def collect_opencj_dvar_reads():
    reads = set()
    secrets = []
    for path in opencj_scripts(OPENCJ_SCRIPT_ROOTS + OPENCJ_TEST_SCRIPT_ROOTS):
        for name in DVAR_READ.findall(strip_gsc_comments(path.read_text(errors="replace"))):
            key = name.lower()
            if key in SECRET_DVARS or key.startswith(SECRET_DVAR_PREFIX):
                secrets.append("%s reads %s" % (path.relative_to(ROOT), name))
            elif not key.startswith(OPENCJ_DVAR_PREFIX):
                reads.add(key)
    return sorted(reads), secrets


def replace_section(text, begin, end, lines):
    start = text.index(begin) + len(begin)
    finish = text.index(end)
    body = "".join("\n" + line for line in lines)
    return text[:start] + body + "\n" + text[finish:]


def generated_table(table_text):
    events = collect_opencj_events()
    dvars, secrets = collect_opencj_dvar_reads()
    if secrets:
        raise SystemExit("OpenCJ scripts read secret settings; let a native read them instead:\n  "
                         + "\n  ".join(secrets))
    text = replace_section(table_text, EVENTS_BEGIN, EVENTS_END,
                           ['OCJ_MAP_RESERVED_EVENT("%s")' % name for name in events])
    return replace_section(text, DVARS_BEGIN, DVARS_END,
                           ['OCJ_CORE_READABLE_DVAR("%s")' % name for name in dvars])


def parse_table(table_text):
    entries = []
    for kind, name, policy, category, description in ENTRY.findall(table_text):
        entries.append({
            "kind": kind.lower(),
            "name": name,
            "policy": policy,
            "category": category,
            "description": description.replace('\\"', '"'),
        })
    lists = {key: pattern.findall(table_text) for key, pattern in SINGLE_ARGUMENT_ENTRIES.items()}
    lists["weapons"] = WEAPON.findall(table_text)
    return entries, lists


def parse_doc_comments(module_text):
    """The documented functions of the ocj module, in file order."""
    functions = []
    comment = []
    for line in module_text.splitlines():
        stripped = line.strip()
        if stripped.startswith("///"):
            comment.append(stripped[3:])
            continue
        definition = FUNCTION_DEFINITION.match(stripped)
        if definition and comment and not any(text.strip().startswith("@module") for text in comment):
            functions.append(parse_function_doc(definition.group(1), definition.group(2), comment))
        if not stripped.startswith("///"):
            comment = [] if stripped else comment
    return functions


def parse_function_doc(name, parameters, comment):
    doc = {"name": name, "parameters": parameters.strip(), "summary": "", "call": "",
           "params": [], "options": [], "returns": "", "example": []}
    in_example = False
    for raw in comment:
        text = raw[1:] if raw.startswith(" ") else raw
        if in_example and not text.startswith("@"):
            doc["example"].append(text[4:] if text.startswith("    ") else text)
            continue
        in_example = False
        tag, _, rest = text.partition(" ")
        if tag == "@summary":
            doc["summary"] = rest
        elif tag == "@call":
            doc["call"] = rest
        elif tag == "@param":
            parameter, _, meaning = rest.partition(" ")
            doc["params"].append((parameter, meaning))
        elif tag == "@option":
            option, _, meaning = rest.partition(" ")
            doc["options"].append((option, meaning))
        elif tag == "@returns":
            doc["returns"] = rest
        elif tag == "@example":
            in_example = True
    return doc


def heading_anchor(heading):
    """The link target GitHub gives a heading."""
    text = re.sub(r"[^\w\- ]", "", heading.lower())
    return text.replace(" ", "-")


def render_ocj_summary(docs):
    lines = ["| Call | What it does |", "| --- | --- |"]
    for doc in docs:
        caller = doc["call"] + " " if doc["call"] else ""
        heading = "%s%s(%s)" % (caller, doc["name"], doc["parameters"])
        first_sentence = re.split(r"(?<=\.)\s", doc["summary"], maxsplit=1)[0]
        lines.append("| [`%s`](#%s) | %s |" % (heading, heading_anchor(heading), first_sentence))
    return lines


def render_function(doc):
    caller = doc["call"] + " " if doc["call"] else ""
    lines = ["### %s%s(%s)" % (caller, doc["name"], doc["parameters"]), "", doc["summary"], ""]
    if doc["params"]:
        lines += ["| Parameter | Meaning |", "| --- | --- |"]
        lines += ["| `%s` | %s |" % (parameter, meaning) for parameter, meaning in doc["params"]]
        lines.append("")
    if doc["options"]:
        lines += ["| Option | Default and meaning |", "| --- | --- |"]
        lines += ["| `%s` | %s |" % (option, meaning) for option, meaning in doc["options"]]
        lines.append("")
    if doc["returns"]:
        lines += ["Returns " + doc["returns"][0].lower() + doc["returns"][1:], ""]
    if doc["example"]:
        lines += ["```c"] + doc["example"] + ["```", ""]
    return lines


def render_examples():
    lines = []
    for path in sorted(EXAMPLES.glob("*.gsc")):
        text = path.read_text()
        header = []
        body = []
        for line in text.splitlines():
            if not body and line.startswith("//"):
                header.append(line[2:].strip())
            else:
                body.append(line)
        title = header[0].replace("Title:", "").strip() if header else path.stem
        lines += ["### " + title, ""]
        if len(header) > 1:
            lines += [" ".join(header[1:]), ""]
        lines += ["```c"] + body + ["```", ""]
    return lines


def render_engine_functions(entries):
    lines = []
    categories = []
    for entry in entries:
        if entry["policy"] in POLICY_TEXT and entry["category"] not in categories:
            categories.append(entry["category"])
    for category in categories:
        lines += ["### " + category.capitalize(), "", "| Call | Allowed | What it does |", "| --- | --- | --- |"]
        for entry in entries:
            if entry["category"] != category or entry["policy"] not in POLICY_TEXT:
                continue
            call = entry["name"] + "()" if entry["kind"] == "function" else "<entity> " + entry["name"] + "()"
            lines.append("| `%s` | %s | %s |" % (call, POLICY_TEXT[entry["policy"]], entry["description"]))
        lines.append("")
    return lines


def render_not_allowed(entries):
    refused = ("OCJ_REFUSE", "OCJ_REFUSE_EMPTY_STRING", "OCJ_REFUSE_ZERO")
    lines = []
    categories = []
    for entry in entries:
        if entry["policy"] in refused and entry["category"] not in categories:
            categories.append(entry["category"])
    for category in categories:
        calls = []
        for entry in entries:
            if entry["category"] != category or entry["policy"] not in refused:
                continue
            call = entry["name"] + "()" if entry["kind"] == "function" else "<entity> " + entry["name"] + "()"
            calls.append("`%s`" % call)
        lines.append("- **%s:** %s" % (category.capitalize(), ", ".join(calls)))
    return lines


def render_dvar_rules(lists):
    def names(values):
        return ", ".join("`%s`" % value for value in values)

    return [
        "- `setDvar` stores the value in your map's own store (at most 64 names, 64",
        "  characters per name and 256 per value). `getDvar` reads it back. Nothing",
        "  else on the server changes, except:",
        "  - these server settings, which `setDvar` really changes: " + names(lists["server"]) + ";",
        "  - these map movement settings, which OpenCJ applies to each player with its",
        "    own modes: " + names(lists["movement"]) + ".",
        "- `getDvar`, `getDvarInt` and `getDvarFloat` read your map's own store first,",
        "  then only these server settings: " + names(lists["readable"]) + ". Anything",
        '  else reads as `""` or `0`.',
        "- `setClientDvar` and `setClientDvars` change only these visual settings in",
        "  players' games (`*` matches any ending): " + names(lists["client"]) + ".",
        "  `setClientDvars` does nothing if any of its names is not listed.",
    ]


def render_page(table_text):
    entries, lists = parse_table(table_text)
    template = TEMPLATE.read_text()
    docs = parse_doc_comments(API_MODULE.read_text())
    replacements = {
        "{{EXAMPLES}}": render_examples(),
        "{{OCJ_SUMMARY}}": render_ocj_summary(docs),
        "{{OCJ_FUNCTIONS}}": sum((render_function(doc) for doc in docs), []),
        "{{ENGINE_FUNCTIONS}}": render_engine_functions(entries),
        "{{DVAR_RULES}}": render_dvar_rules(lists),
        "{{MAP_WEAPONS}}": ["- `%s`: `%s`" % (map_name, weapon) for map_name, weapon in lists["weapons"]],
        "{{NOT_ALLOWED}}": render_not_allowed(entries),
    }
    page = template
    for placeholder, lines in replacements.items():
        page = page.replace(placeholder, "\n".join(lines).rstrip("\n"))
    return page.rstrip("\n") + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--check", action="store_true", help="fail when the outputs are stale")
    options = parser.parse_args()

    table_text = TABLE.read_text()
    new_table = generated_table(table_text)
    new_page = render_page(new_table)
    stale = []
    if new_table != table_text:
        stale.append(TABLE.relative_to(ROOT))
    if not PAGE.exists() or PAGE.read_text() != new_page:
        stale.append(PAGE.relative_to(ROOT))
    if options.check:
        if stale:
            print("Out of date; run python3 -B dev-tools/scripts/build_mapper_docs.py:")
            for path in stale:
                print("  " + str(path))
            return 1
        print("Mapper documentation and API table are current.")
        return 0
    TABLE.write_text(new_table)
    PAGE.parent.mkdir(parents=True, exist_ok=True)
    PAGE.write_text(new_page)
    for path in stale:
        print("Updated " + str(path))
    return 0


if __name__ == "__main__":
    sys.exit(main())
