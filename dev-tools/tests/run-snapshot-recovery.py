#!/usr/bin/env python3
"""Exercise engine protocol, HTTP chunk decoding, rotation and plugin layouts without traffic."""

import hashlib
import json
from pathlib import Path
import re
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[2]
BUILD_TIMEOUT_SECONDS = 120
TEST_TIMEOUT_SECONDS = 30
OPENCJ_END_MARKER = "// End OpenCJ"
MAP_CHANGE_WAIT_MARKER = "// Begin OpenCJ: load a new map only after players have the commands sent before it"
C_TOKENS = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')


def extract_function(source, name):
    """Read a whole production function while ignoring braces in comments and strings."""
    signature = re.search(r"(?m)^[^\n;{}]*\b" + re.escape(name) + r"\s*\([^;{}]*\)\s*\{", source)
    if signature is None:
        raise ValueError("Production function not found: " + name)
    depth = 1
    for token in C_TOKENS.finditer(source, signature.end()):
        if token.group() == "{":
            depth += 1
        elif token.group() == "}":
            depth -= 1
            if depth == 0:
                return source[signature.start() : token.end()]
    raise ValueError("Unclosed production function: " + name)


def prepare_packet_source(home):
    """Include real parser code; fixtures replace only external engine services."""
    source_paths = ("netchan.c", "sv_main.c", "msg.c", "net_reliabletransport.c", "dobj.c")
    sources = {name: (ROOT / "cod4x-server/src" / name).read_text() for name in source_paths}
    fragment_flag = re.search(r"(?m)^#define\s+FRAGMENT_BIT\s+[^\n]+", sources["netchan.c"])
    if fragment_flag is None:
        raise ValueError("Production fragment flag not found")
    extracted = (
        fragment_flag.group() + "\n"
        'static const char *netsrcString[] = {"client", "server"};\n'
        + extract_function(sources["netchan.c"], "Netchan_Process")
        + "\n"
        + extract_function(sources["sv_main.c"], "SV_PacketEvent")
        + "\n"
    )
    (home / "packet-event-under-test.c").write_text(extracted)
    write_map_change_wait_source(home, sources["sv_main.c"])
    hashes = {
        name: hashlib.sha256((ROOT / "cod4x-server/src" / name).read_bytes()).hexdigest()
        for name in source_paths
    }
    hashes.update(prepare_http_source(home))
    return hashes


def prepare_http_source(home):
    """Copy the chunked-response decoder and the HTTP_ limits it reads from httpftp.c."""
    source_path = ROOT / "cod4x-server/src/httpftp.c"
    source = source_path.read_text()
    # An older httpftp.c has no HTTP_ limits; the decoder then compiles without them.
    limits = re.findall(r"(?m)^#define\s+HTTP_MAX_\w+\s+[^\n]+", source)
    decoder = extract_function(source, "HTTP_ProcessChunkedEncoding")
    extracted = "\n".join(limits) + "\n" + decoder + "\n"
    (home / "http-chunked-under-test.c").write_text(extracted)
    return {"httpftp.c": hashlib.sha256(source_path.read_bytes()).hexdigest()}


def extract_marked_block(source, begin_marker):
    """Read an OpenCJ block from its begin marker through the next end marker."""
    start = source.find(begin_marker)
    if start < 0:
        raise ValueError("Production block not found: " + begin_marker)
    end = source.find(OPENCJ_END_MARKER, start)
    if end < 0:
        raise ValueError("Unclosed production block: " + begin_marker)
    return source[start : end + len(OPENCJ_END_MARKER)]


def write_map_change_wait_source(home, server_source):
    """Extract the postponed map change, its helpers and the real SV_Map that uses them."""
    extracted = (
        extract_marked_block(server_source, MAP_CHANGE_WAIT_MARKER)
        + "\n"
        + extract_function(server_source, "SV_Map")
        + "\n"
    )
    (home / "map-change-wait-under-test.c").write_text(extracted)


def isolated_command(home, name, entrypoint, arguments, timeout_seconds):
    """Always remove this invocation's container, including after a subprocess timeout."""
    command = [
        "docker",
        "compose",
        "run",
        "--rm",
        "--no-deps",
        "--name",
        name,
        "--workdir",
        "/workspace/cod4x-server",
        "--entrypoint",
        entrypoint,
        "build",
        *arguments,
    ]
    log_path = home / (name + ".log")
    try:
        with log_path.open("w") as log:
            result = subprocess.run(
                command,
                cwd=ROOT / "dev-tools",
                stdin=subprocess.DEVNULL,
                stdout=log,
                stderr=subprocess.STDOUT,
                timeout=timeout_seconds,
            )
        if result.returncode:
            raise RuntimeError(f"Protocol fixture exited {result.returncode}; see {log_path}")
        return log_path.read_text()
    finally:
        subprocess.run(
            ["docker", "rm", "-f", name],
            capture_output=True,
            timeout=TEST_TIMEOUT_SECONDS,
        )


def main():
    home = ROOT / "dev-tools/local" / ("snapshot-recovery-" + uuid.uuid4().hex[:8])
    home.mkdir(parents=True)
    source_hashes = prepare_packet_source(home)
    relative_home = home.relative_to(ROOT).as_posix()
    flags = [
        "-std=gnu11",
        "-m32",
        "-msse2",
        "-mfpmath=sse",
        "-O0",
        "-g",
        "-fcommon",
        "-fno-pie",
        "-no-pie",
        "-ffunction-sections",
        "-fdata-sections",
        "-DCOD4",
        "-D_GNU_SOURCE",
        "-Isrc",
        "-I.",
        "-I../" + relative_home,
    ]
    counts = {}
    fixtures = {
        "packet-ack-recovery": ["src/msg.c"],
        "map-change-wait": ["src/msg.c"],
        "snapshot-recovery": ["src/msg.c"],
        "reliable-transport": ["src/msg.c", "src/net_reliabletransport.c"],
        "bone-rotation": ["src/dobj.c"],
        "http-chunked": ["src/msg.c"],
    }
    for test_name, production_sources in fixtures.items():
        output = "/workspace/" + relative_home + "/" + test_name
        prefix = "opencj-" + home.name + "-" + test_name
        isolated_command(
            home,
            prefix + "-build",
            "gcc",
            flags
            + production_sources
            + [
                "../dev-tools/tests/" + test_name + ".c",
                "-Wl,--gc-sections",
                "-lm",
                "-o",
                output,
            ],
            BUILD_TIMEOUT_SECONDS,
        )
        log = isolated_command(home, prefix + "-test", output, [], TEST_TIMEOUT_SECONDS)
        (home / (test_name + "-results.txt")).write_text(log)
        counts[test_name] = sum(line.startswith("PASS:") for line in log.splitlines())
        if not counts[test_name] or any(line.startswith("FAIL:") for line in log.splitlines()):
            raise AssertionError("Protocol fixture did not pass: " + test_name)
        print(f"{test_name}: {counts[test_name]} checks passed", flush=True)
    layouts = {}
    for contract in ("engine", "plugin"):
        output = "/workspace/" + relative_home + "/client-layout-" + contract
        prefix = "opencj-" + home.name + "-layout-" + contract
        defines = ["-DPLUGIN_LAYOUT"] if contract == "plugin" else []
        isolated_command(
            home,
            prefix + "-build",
            "gcc",
            flags + defines + ["../dev-tools/tests/plugin-client-layout.c", "-o", output],
            BUILD_TIMEOUT_SECONDS,
        )
        log = isolated_command(home, prefix + "-test", output, [], TEST_TIMEOUT_SECONDS)
        layouts[contract] = [
            line for line in log.splitlines() if line.startswith(("voice ", "client "))
        ]
        if len(layouts[contract]) != 11:
            raise AssertionError("Incomplete client layout: " + contract)
    if layouts["engine"] != layouts["plugin"]:
        raise AssertionError("Plugin client layout differs from the engine:\n" + str(layouts))
    counts["plugin-client-layout"] = len(layouts["engine"])
    print(f"plugin-client-layout: {counts['plugin-client-layout']} checks passed", flush=True)
    for name in ("src/server.h", "src/g_public.h", "plugins/declarations.h"):
        source_hashes[name] = hashlib.sha256((ROOT / "cod4x-server" / name).read_bytes()).hexdigest()
    report = {"checks": counts, "sourceHashes": source_hashes, "layouts": layouts, "liveRestart": False}
    (home / "result.json").write_text(json.dumps(report, indent=2) + "\n")
    print("Evidence: " + str(home), flush=True)


if __name__ == "__main__":
    main()
