"""Reject menu pictures whose material the client refuses to draw in a menu.

A menu draws a material with its technique set's "unlit" technique. When that
technique is fogged (world and effect materials, such as a 3D waypoint icon's
"effect" set, whose unlit technique is vertcol_simple_fog_dtex), the client draws
nothing and prints every frame:

    R_AddCmdDrawStretchPic: NOT DRAWING WITH MATERIAL "<name>", because it has a
    fogable technique.

That console spam alone makes a menu stutter. Menu pictures need a material on a
2D or fog-free technique set (techniqueSet "2d", as the waypoint icons' "_obj"
materials use).

Reads Unlinker output: every `background "<material>"` in the dumped menus, the
material's techniqueSet from materials/<name>.json and its unlit technique from
techsets/<set>.techset. Materials the dump does not hold (stock ones from other
fastfiles) are counted and skipped.
"""

import argparse
import json
from pathlib import Path
import re
import sys

BACKGROUND = re.compile(r'^\s*background\s+"([^"]+)"')
# A fogged technique has "fog" as a word in its name; "nofog" ones are fog-free.
FOGGED = re.compile(r"(?:^|_)fog(?:_|$)")


def unlit_technique(techset_text):
    """The technique a techset lists for "unlit" (labels sharing one technique are
    listed together before it), or None."""
    labels = []
    for raw in techset_text.splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith('"') and line.endswith(":"):
            labels.append(line[1:-2])
            continue
        technique = line.rstrip(";").strip()
        if "unlit" in labels:
            return technique
        labels = []
    return None


def check_dump(dump_root):
    """Return (pictures checked, materials not in the dump, problems)."""
    root = Path(dump_root)
    problems = []
    checked = 0
    missing = set()
    for path in sorted(root.rglob("*.menu")):
        for line_number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
            match = BACKGROUND.match(line)
            if not match:
                continue
            material = match.group(1)
            material_file = root / "materials" / f"{material}.json"
            if not material_file.exists():
                missing.add(material)
                continue
            checked += 1
            techset = json.loads(material_file.read_text()).get("techniqueSet", "")
            techset_file = root / "techsets" / f"{techset}.techset"
            technique = unlit_technique(techset_file.read_text()) if techset_file.exists() else None
            where = f"{path.relative_to(root)}:{line_number}"
            if technique is None:
                problems.append(f"{where}: {material} uses techset {techset!r} with no unlit technique in the dump")
            elif FOGGED.search(technique):
                problems.append(f"{where}: {material} uses techset {techset!r}, whose unlit technique {technique} "
                                "is fogged; the client draws nothing and warns every frame. Use a 2d material")
    return checked, missing, problems


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("dump_root", type=Path, help="Unlinker output folder (menus, materials and techsets)")
    options = parser.parse_args()
    checked, missing, problems = check_dump(options.dump_root)
    for problem in problems:
        print(problem)
    if checked == 0:
        print("No menu pictures with dumped materials were found; dump materials and techsets too")
        return 1
    if problems:
        print(f"{len(problems)} of {checked} menu pictures cannot be drawn in a menu.")
        return 1
    print(f"Checked {checked} menu pictures; all use menu-drawable materials "
          f"({len(missing)} materials from other fastfiles not checked).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
