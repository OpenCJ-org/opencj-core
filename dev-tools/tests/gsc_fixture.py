"""Run a GSC fixture in an isolated server with no gameplay database callbacks."""

import argparse
import concurrent.futures
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import time
import uuid

from compose_environment import workspace_file, workspace_path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT_FOLDERS = ("opencj", "maps", "ocj")
SCRIPT_ERRORS = (
    "script compile error",
    "script runtime error",
    "MAX_PRECACHE_ENTRIES exceeded",
    "Reliable command is too long",
    "MSG_WriteString: MAX_STRING_CHARS",
    "EXE_SERVERCOMMANDOVERFLOW",
)
COMPLETION_TIMEOUT_SECONDS = 45
# Each map runs in its own container with its own port, so several can run at once.
DEFAULT_MAP_JOBS = 4
CONTROL_TIMEOUT_SECONDS = 30


def create_parser(
    *,
    default_fixture=None,
    completion_marker="DEMO VIEWING COMPLETE",
    default_maps=("mp_killhouse",)
):
    """Build shared engine, source and fixture options for isolated runners."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("maps", nargs="*", default=list(default_maps))
    parser.add_argument(
        "--binary", "--engine", default="/workspace/cod4x-server/bin/cod4x18_dedrun"
    )
    parser.add_argument(
        "--fixture",
        type=Path,
        default=default_fixture or ROOT / "dev-tools/tests/demo-viewing-24.gsc",
    )
    parser.add_argument(
        "--scripts",
        type=Path,
        default=ROOT / "server-gsc",
        help="Exact deployed-script artifact to exercise",
    )
    parser.add_argument("--completion-marker", default=completion_marker)
    parser.add_argument(
        "--jobs",
        type=int,
        default=DEFAULT_MAP_JOBS,
        help="Maps to run at once in runners that check several maps",
    )
    parser.add_argument(
        "--baseline",
        action="store_true",
        help="Use the current HEAD's tracked GSC scripts in the isolated copy",
    )
    return parser


def validate_options(parser, options):
    """Reject invalid inputs before creating a fixture home or container."""
    binary_input = options.binary
    if binary_input.startswith("/workspace/"):
        binary_input = ROOT / binary_input.removeprefix("/workspace/")
    try:
        options.engine = workspace_file(binary_input)
        options.binary = workspace_path(options.engine)
    except ValueError as error:
        parser.error(str(error))
    options.fixture = options.fixture.resolve()
    options.scripts = options.scripts.resolve()
    if not options.fixture.is_file() or options.fixture.suffix.lower() != ".gsc":
        parser.error("--fixture must be an existing GSC file")
    for folder in SCRIPT_FOLDERS:
        if not (options.scripts / folder).is_dir():
            parser.error("--scripts must contain opencj and maps directories")
    if not options.completion_marker.strip() or "\n" in options.completion_marker:
        parser.error("--completion-marker must be one nonempty line")
    for map_name in options.maps:
        if not re.fullmatch(r"[A-Za-z0-9_-]+", map_name):
            parser.error(
                "Map names must contain only letters, numbers, underscores or hyphens"
            )
    return options


def parse_options(
    *,
    default_fixture=None,
    completion_marker="DEMO VIEWING COMPLETE",
    default_maps=("mp_killhouse",)
):
    parser = create_parser(
        default_fixture=default_fixture,
        completion_marker=completion_marker,
        default_maps=default_maps,
    )
    return validate_options(parser, parser.parse_args())


def script_hashes(mod):
    return {
        path.relative_to(mod).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for folder in SCRIPT_FOLDERS
        for path in (mod / folder).rglob("*.gsc")
    }


def copy_scripts(options, mod):
    """Copy the selected release; an explicit baseline replaces only its GSC sources."""
    for folder in SCRIPT_FOLDERS:
        # Observation hooks edit only these owned copies; releases may be read-only.
        shutil.copytree(
            options.scripts / folder, mod / folder, copy_function=shutil.copyfile
        )
    if not options.baseline:
        return
    for folder in SCRIPT_FOLDERS:
        for path in (mod / folder).rglob("*.gsc"):
            path.unlink()
    tracked = subprocess.check_output(
        [
            "git",
            "ls-tree",
            "-r",
            "--name-only",
            "HEAD",
        ]
        + ["server-gsc/" + folder for folder in SCRIPT_FOLDERS],
        cwd=ROOT,
        text=True,
    ).splitlines()
    for source_name in tracked:
        source_path = Path(source_name)
        if source_path.suffix.lower() != ".gsc":
            continue
        target = mod / source_path.relative_to("server-gsc")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(
            subprocess.check_output(["git", "show", "HEAD:" + source_name], cwd=ROOT)
        )


def install_observation_hooks(mod, fixture_name):
    """Observe selected side effects only in the isolated script copy."""
    hooks = {
        "checkpoint-commands.gsc": (
            "opencj/checkpointcreation.gsc",
            (
                (r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),
                (
                    r"\bself\s+openRequestedRoute\s*\(",
                    r"self openCJ\platformTest::recordOpenRoute(",
                ),
            ),
        ),
        "checkpoint-publication.gsc": (
            "opencj/checkpointmigration.gsc",
            (
                (
                    r"\bFS_TestFile\s*\(",
                    r"openCJ\platformTest::migrationBackupExists(",
                ),
            ),
        ),
        "checkpoint-replacement.gsc": (
            "opencj/checkpointcreation.gsc",
            (
                (
                    r"\bsendLocalChatMessage\s*\(",
                    r"openCJ\platformTest::recordSelectionMessage(",
                ),
            ),
        ),
        "checkpoint-list.gsc": (
            "opencj/checkpointlist.gsc",
            (
                (
                    r"\bsendLocalChatMessage\s*\(",
                    r"openCJ\platformTest::recordRouteMessage(",
                ),
            ),
        ),
        "demo-viewing-24.gsc": (
            "opencj/demos.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordDemoCvar(",
                ),
                (
                    r"\bself\s+openMenu\s*\(",
                    r"self openCJ\platformTest::recordDemoMenuOpen(",
                ),
                (
                    r"\bself\s+closeInGameMenu\s*\(",
                    r"self openCJ\platformTest::recordDemoMenuClose(",
                ),
            ),
        ),
        "boards.gsc": (
            "opencj/menus/leaderboard.gsc",
            (
                (
                    r"openCJ\\mySQL::mysqlAsyncMenuQuery\s*\(",
                    r"openCJ\platformTest::boardQuery(",
                ),
                (
                    r"openCJ\\demos::playRun\s*\(",
                    r"openCJ\platformTest::recordDemoSelection(",
                ),
                (
                    r"openCJ\\mySQL::mysqlAsyncRead\s*\(",
                    r"openCJ\platformTest::routeQuery(",
                ),
                (
                    r"openCJ\\mySQL::escapeString\s*\(",
                    r"openCJ\platformTest::escapeWithoutConnection(",
                ),
            ),
        ),
        "admin-unlock.gsc": (
            "opencj/adminunlock.gsc",
            (
                (
                    r"openCJ\\mySQL::mysqlAsyncRead\s*\(",
                    r"openCJ\platformTest::codeStateRead(",
                ),
                (
                    r"openCJ\\mySQL::mysqlAsyncWrite\s*\(",
                    r"openCJ\platformTest::adminWrite(",
                ),
                (
                    r"openCJ\\mySQL::escapeString\s*\(",
                    r"openCJ\platformTest::escapeText(",
                ),
                (
                    r"\bself\s+getPlayerID\s*\(",
                    r"self openCJ\platformTest::installationID(",
                ),
                (r"\bself\s+getIp\s*\(", r"self openCJ\platformTest::address("),
            ),
        ),
        "voting.gsc": (
            "opencj/vote.gsc",
            (
                (r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordVoteReply("),
            ),
        ),
        "end-map-vote.gsc": (
            "opencj/menus/endmapvote.gsc",
            (
                (r"\bopenMenu\s*\(", r"openCJ\platformTest::recordOpenMenu("),
                (r"\bfreezeControls\s*\(", r"openCJ\platformTest::recordFreeze("),
            ),
        ),
        "settings-at-login.gsc": (
            "opencj/settings.gsc",
            ((r"openCJ\\events\\playerLogin::main\s*\(", r"openCJ\platformTest::recordLogin("),),
        ),
        "join-menu-data.gsc": (
            "opencj/menus/maplist.gsc",
            ((r"\bsetClientCvar\s*\(", r"openCJ\platformTest::recordClientCvar("),),
        ),
        "chat-limits.gsc": (
            "opencj/chat.gsc",
            (
                (r"\bsendChatMessage\s*\(", r"openCJ\platformTest::recordChatLine("),
                (
                    r"openCJ\\mySQL::mysqlAsyncQueryNosave\s*\(",
                    r"openCJ\platformTest::recordChatWrite(",
                ),
                (
                    r"openCJ\\mySQL::mysqlAsyncQuery\s*\(",
                    r"openCJ\platformTest::relayQuery(",
                ),
                (
                    r"openCJ\\mySQL::mysqlAsyncWrite\s*\(",
                    r"openCJ\platformTest::muteWrite(",
                ),
                (
                    r"openCJ\\mySQL::mysqlAsyncBackground\s*\(",
                    r"openCJ\platformTest::recordBackground(",
                ),
                (
                    r"openCJ\\mySQL::escapeString\s*\(",
                    r"openCJ\platformTest::escapeText(",
                ),
            ),
        ),
        "cpc-spectators.gsc": (
            "opencj/checkpointcreation.gsc",
            (
                (r"\bsetClientCvar\s*\(", r"openCJ\platformTest::recordClientCvar("),
                (
                    r"\bSV_GameSendServerCommand\s*\(",
                    r"openCJ\platformTest::recordServerCommand(",
                ),
            ),
        ),
        "server-list.gsc": (
            "opencj/serverlist.gsc",
            (
                (
                    r"\bself\s+thread\s+setALotOfCvars\s*\(",
                    r"self openCJ\platformTest::recordClientValues(",
                ),
                (
                    r"\bself\s+execClientCmd\s*\(",
                    r"self openCJ\platformTest::recordClientCommand(",
                ),
            ),
        ),
        "map-menu.gsc": (
            "opencj/menus/maplist.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordMapCvar(",
                ),
            ),
        ),
        "graphics-menu.gsc": (
            "opencj/graphics.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordGraphicsCvar(",
                ),
            ),
        ),
        "vid-restart.gsc": (
            "opencj/menus.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordClientCvar(",
                ),
            ),
        ),
        "client-startup.gsc": (
            "opencj/camera.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordCameraSetting(",
                ),
            ),
        ),
        "save-position.gsc": (
            "opencj/saveposition.gsc",
            (
                (
                    r"openCJ\\historySave::saveToDatabase\s*\(",
                    r"openCJ\platformTest::recordPersistence(",
                ),
                (
                    r"openCJ\\demoRecording::onSaved\s*\(",
                    r"openCJ\platformTest::recordDemoSave(",
                ),
            ),
        ),
        "hud-display.gsc": (
            "opencj/huds/hudfps.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordClientCvar(",
                ),
            ),
        ),
        "checkpoint-contact.gsc": (
            "opencj/checkpoints.gsc",
            (
                (
                    r"\bself\s+recordCheckpointContact\s*\(",
                    r"self openCJ\platformTest::recordCheckpointContact(",
                ),
            ),
        ),
        "fps-wheel.gsc": (
            "opencj/huds/hudfpswheel.gsc",
            (
                (
                    r"\bself\s+setClientCvar\s*\(",
                    r"self openCJ\platformTest::recordClientCvar(",
                ),
                (
                    r"\bself\s+moveLeftButtonPressed\s*\(",
                    r"self openCJ\platformTest::fixtureMoveLeftPressed(",
                ),
                (
                    r"\bself\s+moveRightButtonPressed\s*\(",
                    r"self openCJ\platformTest::fixtureMoveRightPressed(",
                ),
                (
                    r"\bself\s+forwardButtonPressed\s*\(",
                    r"self openCJ\platformTest::fixtureForwardPressed(",
                ),
                (
                    r"\bself\s+jumpButtonPressed\s*\(",
                    r"self openCJ\platformTest::fixtureJumpPressed(",
                ),
                (
                    r"\bself\s+getVelocity\s*\(",
                    r"self openCJ\platformTest::fixtureVelocity(",
                ),
                (
                    r"\bself\s+getUserInfo\s*\(",
                    r"self openCJ\platformTest::fixtureUserInfo(",
                ),
            ),
        ),
        "hud-settings.gsc": (
            "opencj/checkpointpointers.gsc",
            (
                (r"\bsetWaypoint\s*\(", r"openCJ\platformTest::waypoint("),
                (r"\bsetShader\s*\(", r"openCJ\platformTest::recordShader("),
                (
                    r"openCJ\\checkpointMoving::center\s*\(",
                    r"openCJ\platformTest::recordMovingCenter(",
                ),
            ),
        ),
        # Count client turning's console commands; each opens the command menu.
        # Record the !assists replies.
        "assists-tas.gsc": (
            "opencj/assists.gsc",
            (
                (
                    r"\bself\s+execClientCmd\s*\(",
                    r"self openCJ\platformTest::recordClientTurnCommand(",
                ),
                (r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),
            ),
        ),
    }
    if fixture_name not in hooks:
        return
    targets = [hooks[fixture_name]]
    if fixture_name == "checkpoint-commands.gsc":
        targets.append(
            (
                "opencj/commands_base.gsc",
                ((r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),),
            )
        )
        targets.append(
            (
                "opencj/checkpointdiscard.gsc",
                ((r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),),
            )
        )
        targets.append(
            (
                "opencj/checkpointroutecheck.gsc",
                ((r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),),
            )
        )
    if fixture_name == "assists-tas.gsc":
        # The dispatcher's usage and unknown-command replies.
        targets.append(
            (
                "opencj/commands_base.gsc",
                ((r"\bsendLocalChatMessage\s*\(", r"openCJ\platformTest::recordCommandMessage("),),
            )
        )
    if fixture_name == "boards.gsc":
        targets.append(
            (
                "opencj/menus/runsboard.gsc",
                ((r"openCJ\\mySQL::mysqlAsyncMenuQuery\s*\(", r"openCJ\platformTest::boardQuery("),),
            )
        )
    if fixture_name == "hud-display.gsc":
        targets.append(
            (
                "opencj/huds/infinitehuds.gsc",
                (
                    (
                        r"\bSV_GameSendServerCommand\s*\(",
                        r"openCJ\platformTest::recordServerCommand(",
                    ),
                ),
            )
        )
    if fixture_name == "demo-viewing-24.gsc":
        # Demo playback sets the Esc menu through the shared menu helper.
        targets.append(
            (
                "opencj/menus.gsc",
                (
                    (
                        r"\bself\s+setClientCvar\s*\(",
                        r"self openCJ\platformTest::recordDemoCvar(",
                    ),
                ),
            )
        )
    if fixture_name == "vid-restart.gsc":
        # The restart sends the Esc menu and settings owned by these files.
        for relative_path in ("opencj/graphics.gsc", "opencj/camera.gsc"):
            targets.append(
                (
                    relative_path,
                    (
                        (
                            r"\bself\s+setClientCvar\s*\(",
                            r"self openCJ\platformTest::recordClientCvar(",
                        ),
                    ),
                )
            )
    if fixture_name == "join-menu-data.gsc":
        # The end-of-map vote also sends its menu's client cvars.
        targets.append(
            (
                "opencj/menus/endmapvote.gsc",
                (
                    (
                        r"\bsetClientCvar\s*\(",
                        r"openCJ\platformTest::recordClientCvar(",
                    ),
                ),
            )
        )
    if fixture_name == "admin-unlock.gsc":
        # The unlock fixture also watches what chat would send.
        targets.append(hooks["chat-limits.gsc"])
    if fixture_name in ("chat-limits.gsc", "admin-unlock.gsc"):
        targets.append(
            (
                "opencj/events/playercommand.gsc",
                (
                    (
                        r"\bself\s+clientCommand\s*\(",
                        r"self openCJ\platformTest::recordEngineCommand(",
                    ),
                ),
            )
        )
    for relative_path, replacements in targets:
        path = mod / relative_path
        source = path.read_text()
        for pattern, replacement in replacements:
            source, count = re.subn(pattern, lambda match: replacement, source)
            if count == 0:
                raise RuntimeError("Fixture observation boundary was not found: " + pattern)
        path.write_text(source)


def isolate_callbacks(mod, retained_callbacks):
    """Keep only the callbacks explicitly exercised by this isolated fixture."""
    callback = mod / "maps/mp/gametypes/_callbacksetup.gsc"
    source = callback.read_text()
    # Public callback names/signatures are the boundary under test. The expression
    # accepts ordinary whitespace changes and leaves unrelated helper functions intact.
    pattern = re.compile(r"(?ms)^(CodeCallback_\w+)\s*(\([^)]*\))[ \t]*(?://[^\n]*)?\s*\{.*?^\}")
    declared_callbacks = re.findall(r"(?m)^CodeCallback_\w+\s*\(", source)

    def empty_callback(match):
        if match.group(1) in retained_callbacks:
            return match.group(0)
        return match.group(1) + match.group(2) + "\n{\n}"

    source, count = pattern.subn(empty_callback, source)
    if count == 0 or count != len(declared_callbacks):
        raise RuntimeError("Could not isolate every engine callback in the selected script release")
    callback.write_text(source)
    game = mod / "maps/mp/gametypes/cj.gsc"
    source, count = re.subn(
        r"(?m)^main\s*\(\s*\)\s*\{",
        lambda match: match.group(0) + "\n    thread openCJ\\platformTest::main();",
        game.read_text(),
    )
    if count != 1:
        raise RuntimeError("Expected one gametype entry point for the fixture")
    game.write_text(source)
    # The emptied StartGameType callback cannot initialize the production database
    # or frame loop. The fixture explicitly initializes the components it exercises.


def prepare_fixture(options, home, *, retained_callbacks=("CodeCallback_FragButton",)):
    mod = home / "mods/opencj"
    mod.mkdir(parents=True)
    copy_scripts(options, mod)
    original_hashes = script_hashes(mod)
    for asset in ("mod.ff", "z_opencj.iwd"):
        (mod / asset).symlink_to("/mod-assets/" + asset)
    (home / "usermaps").symlink_to("/game/usermaps")
    (home / "steamclient.so").symlink_to("/game/steamclient.so")
    (home / "plugins").mkdir()
    shutil.copyfile(options.fixture, mod / "opencj/platformtest.gsc")
    if options.fixture.name == "demo-timelines.gsc":
        # Timeline scenarios also exercise location selection through this companion fixture.
        shutil.copyfile(
            ROOT / "dev-tools/tests/demo-selection.gsc",
            mod / "opencj/demoselectiontest.gsc",
        )
    install_observation_hooks(mod, options.fixture.name)
    if options.fixture.name == "checkpoint-shot.gsc":
        # Exercise real Use/Frag double-tap classification and accidental firing,
        # while connect, login and gameplay/database callbacks remain isolated.
        retained_callbacks = (
            "CodeCallback_UseButton", "CodeCallback_FragButton",
            "CodeCallback_AttackButton", "CodeCallback_MeleeButton",
        )
    isolate_callbacks(mod, retained_callbacks)
    return original_hashes, script_hashes(mod)


def server_command(
    options, home, container_name, map_name, plugin_names, extra_settings=None,
    config_files=()
):
    container_home = "/workspace/" + home.relative_to(ROOT).as_posix()
    command = [
        "docker",
        "compose",
        "run",
        "-d",
        "--no-deps",
        "--name",
        container_name,
        "--workdir",
        container_home,
        "server",
        options.binary,
    ]
    settings = {
        "fs_basepath": "/game",
        "fs_homepath": container_home,
        "fs_game": "mods/opencj",
        "dedicated": "2",
        "net_port": "28965",  # Container-only port; it is never published on the host.
        "sv_maxclients": "2",
        "sv_authorizemode": "0",
        "com_hunkMegs": "1024",
        "developer": "1",
        "g_gametype": "cj",
        "opencj_isolated_demo_test": "1",
    }
    if extra_settings:
        settings.update(extra_settings)
    for setting, value in settings.items():
        command.extend(["+set", setting, value])
    for config_file in config_files:
        command.extend(["+exec", config_file])
    for plugin_name in plugin_names:
        command.extend(["+loadplugin", plugin_name])
    command.extend(["+map", map_name])
    return command


def wait_for_fixture(
    container_name, completion_markers, timeout_seconds=COMPLETION_TIMEOUT_SECONDS
):
    """Bound the wait and retain the engine's own error when the container exits."""
    deadline = time.monotonic() + timeout_seconds
    log = ""
    while time.monotonic() < deadline:
        time.sleep(1)
        result = subprocess.run(
            ["docker", "logs", container_name], capture_output=True, text=True,
            timeout=CONTROL_TIMEOUT_SECONDS,
        )
        log = result.stdout + result.stderr
        if all(marker in log for marker in completion_markers) or any(
            error in log for error in SCRIPT_ERRORS
        ):
            break
        running = subprocess.check_output(
            ["docker", "inspect", "--format", "{{.State.Running}}", container_name],
            text=True, timeout=CONTROL_TIMEOUT_SECONDS,
        ).strip()
        if running != "true":
            break
    return log


def has_libcod_mapping(container_name):
    """Check the actual engine process, so a plugin cannot silently satisfy missing native APIs."""
    result = subprocess.run(
        [
            "docker",
            "exec",
            container_name,
            "sh",
            "-c",
            "grep -il libcod /proc/[0-9]*/maps 2>/dev/null || true",
        ],
        capture_output=True,
        text=True,
        timeout=CONTROL_TIMEOUT_SECONDS,
    )
    if result.returncode:
        raise RuntimeError("Could not inspect the isolated server's loaded libraries")
    return bool(result.stdout.strip())


# Server settings a fixture needs beyond the defaults in server_command.
FIXTURE_SETTINGS = {
    # Three voters let one ballot change sides without deciding a map vote.
    "voting.gsc": {"sv_maxclients": "3"},
}


def run_fixture(options, map_name):
    tag = "demo-viewing-24-" + uuid.uuid4().hex[:8]
    home = ROOT / "dev-tools/local" / tag
    source_hashes, _ = prepare_fixture(options, home)
    return run_prepared_fixture(
        options,
        home,
        map_name,
        source_hashes,
        extra_settings=FIXTURE_SETTINGS.get(options.fixture.name),
    )


def run_prepared_fixture(
    options,
    home,
    map_name,
    source_hashes,
    *,
    plugin_names=(),
    extra_completion_markers=(),
    timeout_seconds=COMPLETION_TIMEOUT_SECONDS,
    extra_settings=None,
    config_files=(),
    fail_on_console_spam=False
):
    """Run an already prepared private copy and retain its actual source hashes.

    With fail_on_console_spam, a line the server repeats CONSOLE_SPAM_MINIMUM times or
    more fails the run (see console_spam).
    """
    fixture_hashes = script_hashes(home / "mods/opencj")
    container_name = "opencj-" + home.name
    completion_markers = (options.completion_marker, *extra_completion_markers)
    report = None
    try:
        subprocess.run(
            server_command(
                options, home, container_name, map_name, plugin_names, extra_settings,
                config_files
            ),
            cwd=ROOT / "dev-tools",
            check=True,
            capture_output=True,
            timeout=CONTROL_TIMEOUT_SECONDS,
        )
        log = wait_for_fixture(container_name, completion_markers, timeout_seconds)
        (home / "console.log").write_text(log)
        passed = all(
            re.search(re.escape(marker) + r"\s+failures=0(?:\s|$)", log)
            for marker in completion_markers
        ) and not any(error in log for error in SCRIPT_ERRORS)
        libcod_loaded = None
        spam = console_spam(log, known=KNOWN_MAP_CONSOLE_REPEATS.get(map_name, ())) if fail_on_console_spam else []
        for count, text in spam:
            print("console spam: %dx %s" % (count, text), flush=True)
        passed = passed and not spam
        if passed:
            libcod_loaded = has_libcod_mapping(container_name)
            passed = not libcod_loaded
        prefix = options.completion_marker.split(" COMPLETE")[0]
        summary = [
            line
            for line in log.splitlines()
            if prefix in line or re.search(r"\bCOMPLETE(?:\s|$)", line)
        ]
        report = {
            "baseline": options.baseline,
            "map": map_name,
            "engineSha256": hashlib.sha256(options.engine.read_bytes()).hexdigest(),
            "libcodLoaded": libcod_loaded,
            "sourceHashes": source_hashes,
            "fixtureHashes": fixture_hashes,
            "passed": passed,
            "containerRemoved": False,
            "summary": summary,
        }
        (home / "result.json").write_text(json.dumps(report, indent=2) + "\n")
        print(
            map_name + "\n" + "\n".join(summary) + "\nEvidence: " + str(home),
            flush=True,
        )
        for error in SCRIPT_ERRORS:
            if error in log:
                position = log.index(error)
                print(log[position : position + 1400], flush=True)
        if not passed:
            raise RuntimeError(
                "GSC fixture failed or timed out; see " + str(home / "console.log")
            )
        return report
    finally:
        removed = False
        try:
            result = subprocess.run(
                ["docker", "rm", "-f", container_name],
                capture_output=True,
                text=True,
                timeout=CONTROL_TIMEOUT_SECONDS,
            )
            # A failed launch may leave no container. Other removal failures matter.
            removed = result.returncode == 0 or "No such container:" in result.stderr
            if not removed:
                raise RuntimeError("Isolated engine cleanup failed: " + container_name)
        finally:
            if report is not None:
                report["containerRemoved"] = removed
                if not removed:
                    report["passed"] = False
                (home / "result.json").write_text(json.dumps(report, indent=2) + "\n")


# A console line repeated this often during one isolated run is spam: on a real server
# it fills the log and usually hides an error that repeats every frame.
CONSOLE_SPAM_MINIMUM = 20
# What every isolated server prints repeatedly whatever the map does.
CONSOLE_NOISE = (
    "master heartbeat",
    "masterserver",
    "NET_TCPOpenConnection",
    "SV packet",
    "Server is registered",
    "getstatus",
    "getinfo",
)
CONSOLE_COLOUR = re.compile(r"\x1b\[[0-9;]*m|\^[0-9]")


# Repeats a map's own files cause while it loads, which no script override can remove.
# Each needs its reason; anything else that repeats fails the map runners.
KNOWN_MAP_CONSOLE_REPEATS = {
    # The map file places 54 lego gun pickups; no mod ships the weapon, so each one
    # reports the missing weapon file once per map load.
    "mp_ramp": ("Could not load weapon file 'weapons/mp/lego_gun_mp'",),
}


def console_spam(log, minimum=CONSOLE_SPAM_MINIMUM, known=()):
    """Lines the server printed at least minimum times, most repeated first.

    Lines containing any text in known are left out.
    """
    counts = {}
    for line in log.splitlines():
        text = CONSOLE_COLOUR.sub("", line).strip().lstrip("]").strip()
        if not text or any(noise in text for noise in CONSOLE_NOISE + tuple(known)):
            continue
        counts[text] = counts.get(text, 0) + 1
    repeated = [(count, text) for text, count in counts.items() if count >= minimum]
    return sorted(repeated, reverse=True)


def run_maps(map_names, run_one, jobs):
    """Call run_one(map_name) for every map, up to jobs at a time.

    Every map runs even when an earlier one fails, so one run shows all failures.
    Raises afterwards, naming the failed maps and their errors.
    """
    failures = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        runs = {pool.submit(run_one, map_name): map_name for map_name in map_names}
        for run in concurrent.futures.as_completed(runs):
            try:
                run.result()
            except Exception as error:  # Reported below with every other failed map.
                failures[runs[run]] = error
    if failures:
        summary = "\n".join("  %s: %s" % (name, failures[name]) for name in map_names if name in failures)
        raise RuntimeError("%d of %d maps failed:\n%s" % (len(failures), len(map_names), summary))


def main():
    options = parse_options()
    for map_name in options.maps:
        run_fixture(options, map_name)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
