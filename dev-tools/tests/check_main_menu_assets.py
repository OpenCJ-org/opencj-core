"""Reject malformed runtime expressions in the linked OpenCJ front end.

Reads Unlinker output. This detects unbalanced expression tokens emitted by the
legacy linker and models selector timing and the shader bound across separate
clock reads. Inspect the compiled shader separately to verify that bound. It does
not execute the complete native UI or establish visual behavior.
"""

import argparse
import ast
import json
from pathlib import Path
import re
import struct

from check_demo_menu import blocks

FRONTEND_MENUS = ("main", "main_text", "opencj_main_quit", "opencj_community")
QUOTED_STRING = re.compile(r'"(?:\\.|[^"\\])*"')
EXPRESSION_LINE = re.compile(r"^\s*(?:visible\s+when|exp\s+forecolor\s+A)\s+?(.*?);\s*$")


def check_expression(expression, location):
    """Parentheses inside quoted dvar names or labels are ordinary text."""
    tokens = QUOTED_STRING.sub('""', expression)
    depth = 0
    for token in tokens:
        if token == "(":
            depth += 1
        elif token == ")":
            depth -= 1
            if depth < 0:
                raise ValueError(f"{location}: closing parenthesis has no opening")
    if depth:
        raise ValueError(f"{location}: {depth} unclosed parentheses")


def check_frontend(dump_root):
    menu_root = dump_root / "ui_mp"
    checked = 0
    for name in FRONTEND_MENUS:
        path = menu_root / f"{name}.menu"
        source = path.read_text()
        item_count = len(re.findall(r"\bitemDef\b", source))
        if item_count > 256:
            raise ValueError(f"{path}: {item_count} items exceeds the menu limit")
        for line_number, line in enumerate(source.splitlines(), start=1):
            # Unlinker can place the opening parenthesis directly after "when".
            normalized = re.sub(r"\bwhen\(", "when (", line)
            expression = EXPRESSION_LINE.fullmatch(normalized)
            if expression:
                check_expression(expression.group(1), f"{path}:{line_number}")
                checked += 1
    if not checked:
        raise ValueError("No linked front-end expressions were found")
    return checked


def check_page_windows(dump_root, manifest_path):
    """Check linked page gates cover one real-time cycle without casts or gaps."""
    manifest = json.loads(manifest_path.read_text())
    cycle_ms = round(manifest["frame_count"] * 1000 / manifest["fps"])
    source = (dump_root / "ui_mp/main_text.menu").read_text()
    windows = {}
    for item in blocks(source, "itemDef"):
        name = re.search(r'\bname\s+"video_page_(\d+)"', item)
        if not name:
            continue
        page = int(name.group(1))
        if page in windows:
            raise ValueError(f"Duplicate playback page {page}")
        condition = re.search(r"\bvisible\s+when\s*(.*?);", item)
        if condition is None:
            raise ValueError(f"Page {page}: no linked visibility expression")
        text = condition.group(1)
        if re.search(r"\b(?:int|float)\s*\(", text):
            raise ValueError(f"Page {page}: clock gate must not use a runtime cast")
        start = re.search(r"milliseconds\(\)\s*%\s*(\d+)[\s)]*>=\s*(\d+)", text)
        end = re.search(r"milliseconds\(\)\s*%\s*(\d+)[\s)]*<\s*(\d+)", text)
        if start is None or end is None:
            raise ValueError(f"Page {page}: expected explicit millisecond bounds")
        if int(start.group(1)) != cycle_ms or int(end.group(1)) != cycle_ms:
            raise ValueError(f"Page {page}: clock period differs from frame manifest")
        windows[page] = (int(start.group(2)), int(end.group(2)))
    if sorted(windows) != list(range(manifest["motion_page_count"])):
        raise ValueError("Linked playback pages differ from frame manifest")
    previous_end = 0
    for page in sorted(windows):
        first, last = windows[page]
        if first != previous_end or last <= first:
            raise ValueError(f"Page {page}: playback windows overlap or leave a gap")
        previous_end = last
    if previous_end != cycle_ms:
        raise ValueError("Playback windows do not cover the complete loop")
    return len(windows), cycle_ms


def check_native_layers(dump_root, manifest_path):
    """Verify native pixel geometry and the actual linked 8-bit shader selectors."""
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("content_size") != [2560, 1440]:
        raise ValueError("Menu background is not authored at native 1440p resolution")
    source = (dump_root / "ui_mp/main_text.menu").read_text()
    items = {}
    for item in blocks(source, "itemDef"):
        name = re.search(r'\bname\s+"([^"\n]+)"', item)
        if name:
            items[name.group(1)] = item
    still_frame = manifest["still_frame"]
    still_page = next(page for page in manifest["pages"]
                      if page["first_frame"] <= still_frame < page["end_frame"])
    expected = [(f"video_sky_{index}", tile, None) for index, tile in enumerate(manifest["sky"])]
    expected.extend((f"video_page_{index}", page, None) for index, page in enumerate(manifest["pages"]))
    expected.append(("video_still", still_page, still_frame - still_page["first_frame"] + 1))
    number = r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?"
    for name, layout, selector in expected:
        item = items.get(name)
        material = re.search(r'\bbackground\s+"([^"\n]+)"', item or "")
        if material is None or material.group(1) != layout["material"]:
            raise ValueError(f"{name}: expected material is absent")
        rect = re.search(r"\brect\s+" + r"\s+".join([f"({number})"] * 4), item)
        if rect is None:
            raise ValueError(f"{name}: linked rectangle is absent")
        x, y, width, height = (float(value) for value in rect.groups())
        pixels_per_ui_unit = 1440 / 480
        canvas_left_ui = (640 - 2560 / pixels_per_ui_unit) / 2
        actual = [(x - canvas_left_ui) * pixels_per_ui_unit, y * pixels_per_ui_unit,
                  (x - canvas_left_ui + width) * pixels_per_ui_unit, (y + height) * pixels_per_ui_unit]
        if any(abs(value - pixel) > 0.02 for value, pixel in zip(actual, layout["bounds"])):
            raise ValueError(f"{name}: linked geometry resizes or shifts native pixels")
        color = re.search(r"\bforecolor\s+" + r"\s+".join([f"({number})"] * 4), item)
        if color is None and not name.startswith("video_sky_"):
            raise ValueError(f"{name}: linked selector color is absent")
        # Unlinker omits the ordinary all-white default.
        channels = color.groups() if color else (1, 1, 1, 1)
        color_bytes = [int(max(0, min(1, float(value))) * 255) for value in channels]
        if name.startswith("video_sky_"):
            required = [255, 255, 255]
        else:
            frame_count = layout["end_frame"] - layout["first_frame"]
            column_count = color_bytes[2] % 8 + 1
            populated_count = color_bytes[2] // 8 + 1
            if column_count != layout["columns"] or populated_count != frame_count:
                raise ValueError(f"{name}: vertex byte loses column or populated-frame count")
            required = [layout["cell_size"][0] // 8, layout["cell_size"][1] // 8, color_bytes[2]]
        if color_bytes[:3] != required:
            raise ValueError(f"{name}: native vertex RGB does not carry the planned cell layout")
        if selector is not None and color_bytes[3] != selector:
            raise ValueError("Paused image does not select the chosen jump-off frame")
    return len(expected), still_frame


def native_float(value):
    return struct.unpack("<f", struct.pack("<f", value))[0]


def evaluate_selector(node, elapsed_ms):
    """Evaluate the linked numeric subset with IW3 integer/float arithmetic."""
    if isinstance(node, ast.Constant) and type(node.value) in (int, float):
        return native_float(node.value) if isinstance(node.value, float) else node.value
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and not node.keywords:
        name = node.func.id
        if name == "milliseconds" and not node.args:
            return elapsed_ms
        if name in ("min", "max") and len(node.args) == 2:
            left = evaluate_selector(node.args[0], elapsed_ms)
            right = evaluate_selector(node.args[1], elapsed_ms)
            return min(left, right) if name == "min" else max(left, right)
    if isinstance(node, ast.BinOp):
        left = evaluate_selector(node.left, elapsed_ms)
        right = evaluate_selector(node.right, elapsed_ms)
        floating = isinstance(left, float) or isinstance(right, float)
        if isinstance(node.op, ast.Add):
            value = left + right
        elif isinstance(node.op, ast.Sub):
            value = left - right
        elif isinstance(node.op, ast.Mult):
            value = left * right
        elif isinstance(node.op, ast.Div):
            value = left / right
            if not floating:
                value = int(value)
        elif isinstance(node.op, ast.Mod) and not floating:
            value = left % right
        else:
            raise ValueError("Unsupported selector arithmetic in linked menu")
        return native_float(value) if floating else value
    raise ValueError("Unsupported selector expression in linked menu")


def check_selector_boundaries(dump_root, manifest_path):
    """Require every visible page to sample a real frame even after a later clock read."""
    manifest = json.loads(manifest_path.read_text())
    frame_count = manifest["frame_count"]
    cycle_ms = round(frame_count * 1000 / manifest["fps"])
    source = (dump_root / "ui_mp/main_text.menu").read_text()
    expressions = {}
    for item in blocks(source, "itemDef"):
        name = re.search(r'\bname\s+"video_page_(\d+)"', item)
        if name is None:
            continue
        alpha = re.search(r"\bexp\s+forecolor\s+A\s+(.*?);", item)
        if alpha is None:
            raise ValueError("Playback page has no linked frame selector")
        expressions[int(name.group(1))] = ast.parse(alpha.group(1).strip(), mode="eval").body
    checked = 0
    # These are synthetic delays between visibility and alpha evaluation, including
    # loop wrap. They test bounds; they do not measure a client's render duration.
    clock_skews_ms = (0, 1, 16, 50)
    for visible_ms in range(cycle_ms):
        expected_frame = visible_ms * frame_count // cycle_ms
        for page_index, page in enumerate(manifest["pages"]):
            if page["first_frame"] <= expected_frame < page["end_frame"]:
                break
        else:
            raise ValueError("Manifest does not cover the expected frame")
        for skew_ms in clock_skews_ms:
            alpha = evaluate_selector(expressions[page_index], visible_ms + skew_ms)
            color_byte = int(native_float(native_float(max(0, min(1, alpha))) * 255))
            # check_native_layers verified the linked populated count. Model the
            # shader's bounds, independently of the continuous UI clock expression.
            last_slot = page["end_frame"] - page["first_frame"] - 1
            selected_slot = max(0, min(last_slot, color_byte - 1))
            selected_frame = page["first_frame"] + selected_slot
            clock_frame = (visible_ms + skew_ms) % cycle_ms * frame_count // cycle_ms
            expected_frame = min(page["end_frame"] - 1, max(page["first_frame"], clock_frame))
            if selected_frame != expected_frame:
                raise ValueError(
                    f"Page {page_index} at {visible_ms} ms with {skew_ms} ms clock skew"
                    f" selects frame {selected_frame}, expected {expected_frame}"
                )
            checked += 1
    return checked


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unlinked_root", type=Path)
    parser.add_argument(
        "--manifest", type=Path,
        default=Path(__file__).resolve().parents[2] / "client-mod/assets/main-menu/video/manifest.json",
    )
    options = parser.parse_args()
    checked = check_frontend(options.unlinked_root)
    print(f"Checked {checked} linked front-end expressions; parentheses and item limits pass.")
    pages, cycle_ms = check_page_windows(options.unlinked_root, options.manifest)
    print(f"Checked {pages} page windows covering {cycle_ms} ms without gaps or overlap.")
    layers, still_frame = check_native_layers(options.unlinked_root, options.manifest)
    print(f"Checked {layers} native-resolution layers and paused jump-off frame {still_frame}.")
    selectors = check_selector_boundaries(options.unlinked_root, options.manifest)
    print(f"Checked {selectors} linked frame selectors with steady and advancing clocks.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
