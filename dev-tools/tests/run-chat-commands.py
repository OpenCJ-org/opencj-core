"""Run the chat command test inside an isolated CoD4 server.

Builds dev-tools/tests/chat-commands-engine.cpp as a plugin against the selected
checkout's engine source and loads it into a fixture server with two synthetic
clients. The plugin hands chat lines to the engine's client command handler as
the game client sends them, so CodeCallback_PlayerCommand and the production chat
path run. What reaches players, Discord, the relay and the engine's own chat is
recorded in the fixture's script copy. The engine binary must be built from the
same source.
"""

from pathlib import Path
import re
import subprocess
import sys
import uuid

from gsc_fixture import ROOT, parse_options, prepare_fixture, run_prepared_fixture

PLUGIN_NAME = "chat_commands_test"
PLUGIN_SOURCE = Path(__file__).resolve().parent / "chat-commands-engine.cpp"
COMPLETION_MARKER = "CHAT COMMANDS COMPLETE"
CONTAINER_ROOT = "/workspace"

PRIVATE_REPLY = (r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordPrivateReply(")
# Each script file and the side effects observed in it. Every pattern must match,
# so a renamed boundary fails the run instead of silently escaping observation.
OBSERVATION_HOOKS = (
    (
        "opencj/chat.gsc",
        (
            (r"\bsendChatMessage\s*\(", r"openCJ\platformTest::recordChatLine("),
            (
                r"openCJ\\mySQL::mysqlAsyncQueryNosave\s*\(",
                r"openCJ\platformTest::recordRelayWrite(",
            ),
            (r"openCJ\\mySQL::escapeString\s*\(", r"openCJ\platformTest::escapeText("),
            (r"openCJ\\discord::onMessage\s*\(", r"openCJ\platformTest::recordDiscordLine("),
            PRIVATE_REPLY,
        ),
    ),
    ("opencj/commands_base.gsc", (PRIVATE_REPLY,)),
    ("opencj/vote.gsc", (PRIVATE_REPLY,)),
    (
        "opencj/events/playercommand.gsc",
        (
            (
                r"\bself\s+clientCommand\s*\(",
                r"self openCJ\platformTest::recordEngineCommand(",
            ),
        ),
    ),
)


def install_hooks(mod):
    """Replace the observed calls in the isolated script copy only."""
    for relative_path, replacements in OBSERVATION_HOOKS:
        path = mod / relative_path
        source = path.read_text()
        for pattern, replacement in replacements:
            source, count = re.subn(pattern, lambda match: replacement, source)
            if count == 0:
                raise RuntimeError(
                    "Fixture observation boundary was not found in " + relative_path
                    + ": " + pattern
                )
        path.write_text(source)


def build_plugin(home):
    """Compile the test plugin in the build container; exit with its output on failure."""
    plugin_path = home / "plugins" / (PLUGIN_NAME + ".so")
    build = subprocess.run(
        [
            "docker",
            "compose",
            "run",
            "--rm",
            "--no-deps",
            "build",
            "g++",
            "-m32",
            "-std=c++11",
            "-msse2",
            "-mfpmath=sse",
            "-fPIC",
            "-shared",
            "-DCOD4",
            CONTAINER_ROOT + "/" + PLUGIN_SOURCE.relative_to(ROOT).as_posix(),
            "-o",
            CONTAINER_ROOT + "/" + plugin_path.relative_to(ROOT).as_posix(),
        ],
        cwd=ROOT / "dev-tools",
        capture_output=True,
        text=True,
    )
    (home / "build.log").write_text(build.stdout + build.stderr)
    if build.returncode != 0:
        print((build.stdout + build.stderr)[-8000:])
        sys.exit(build.returncode)


def main():
    options = parse_options(
        default_fixture=ROOT / "dev-tools/tests/chat-commands.gsc",
        completion_marker=COMPLETION_MARKER,
    )
    home = ROOT / "dev-tools/local" / ("chat-commands-" + uuid.uuid4().hex[:8])
    # Only the player command callback runs; connection callbacks stay empty.
    source_hashes, _ = prepare_fixture(
        options, home, retained_callbacks=("CodeCallback_PlayerCommand",)
    )
    install_hooks(home / "mods/opencj")
    build_plugin(home)
    run_prepared_fixture(
        options, home, options.maps[0], source_hashes, plugin_names=(PLUGIN_NAME,)
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
