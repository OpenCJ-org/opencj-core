"""Check the mapper API boundary with planted map files on isolated servers.

Each scenario copies OpenCJ's scripts into an isolated server, gives the test map a
private usermaps folder (links to its real fastfiles and IWD plus planted loose
scripts, exactly where a map package's files would be found) and reads the console:

- takeover: a map's .gsx stand-ins for OpenCJ's engine callbacks and for a stock
  game-mode script must never run; the map's own .gsx level script still does.
- refusals: refused built-ins in a map script do nothing and return their neutral
  value, and each refused call is logged once.
- reference: a map script that calls one of OpenCJ's own scripts does not load.

What it does not prove: refusals inside a map *fastfile* (the same lookup code reads
both; building a test fastfile needs the Windows Mod Tools), or field privacy and
reserved events (separate checks).
"""

import shutil
import subprocess
import time
import uuid
from pathlib import Path

import gsc_fixture
from gsc_fixture import (
    CONTROL_TIMEOUT_SECONDS,
    ROOT,
    create_parser,
    prepare_fixture,
    run_maps,
    server_command,
    validate_options,
    wait_for_fixture,
)

# The mapper API module lives in its own script folder.
if "ocj" not in gsc_fixture.SCRIPT_FOLDERS:
    gsc_fixture.SCRIPT_FOLDERS = (*gsc_fixture.SCRIPT_FOLDERS, "ocj")

TEST_MAP = "mp_bone"  # an installed map without an OpenCJ override
CONTAINER_USERMAPS = "/game/usermaps"
FIXTURE = ROOT / "dev-tools/tests/map-api-boundary.gsc"
FIXTURE_DONE = "MAP API FIXTURE COMPLETE"
TIMEOUT_SECONDS = 120

CALLBACK_TAKEOVER = """
CodeCallback_StartGameType()
{
    println("MAP API TAKEOVER RAN");
}
CodeCallback_PlayerConnect()
{
}
CodeCallback_PlayerDisconnect()
{
}
CodeCallback_PlayerDamage(inflictor, attacker, damage, flags, meansOfDeath, weapon, vPoint, vDir, hitLoc, psOffsetTime)
{
}
CodeCallback_PlayerKilled(inflictor, attacker, damage, meansOfDeath, weapon, vDir, hitLoc, psOffsetTime, deathAnimDuration)
{
}
CodeCallback_PlayerLastStand()
{
}
"""

TWEAKABLES_TAKEOVER = """
init()
{
    println("MAP API TWEAKABLES RAN");
}
"""

LEVEL_SCRIPT_WITH_REFUSALS = """
main()
{
    maps\\mp\\_load::main();
    println("MAP API LEVEL SCRIPT RAN");
    level thread checkRefusals();
}

checkRefusals()
{
    player = findTestPlayer();
    println("MAP API GUID=[" + player getGuid() + "]");
    println("MAP API STAT=[" + player getStat(2301) + "]");
    exec("set mapapi_exec_ran 1");
    exec("set mapapi_exec_ran 1");
    wait 0.5;
    println("MAP API EXEC=[" + getDvar("mapapi_exec_ran") + "]");
    println("MAP API REFUSALS DONE");
}

findTestPlayer()
{
    for (attempt = 0; attempt < 100; attempt++)
    {
        player = getEntByNum(0);
        if (isDefined(player) && isPlayer(player))
        {
            return player;
        }
        wait 0.05;
    }
    return undefined;
}
"""

LEVEL_SCRIPT_TOUCHING_OPENCJ_STATE = """
main()
{
    maps\\mp\\_load::main();
    level thread checkPrivacy();
}

checkPrivacy()
{
    player = findTestPlayer();
    wait 1;
    if (isDefined(level.mapApiSecret))
    {
        println("MAP API SAW SECRET=[" + level.mapApiSecret + "]");
    }
    else
    {
        println("MAP API SECRET HIDDEN");
    }
    level.mapApiSecret = "changed by map";
    player notify("menuresponse", "opencj_test_menu", "forged");
    player notify("menuresponse", "opencj_test_menu", "forged");
    wait 0.5;
    println("MAP API PRIVACY DONE");
}

findTestPlayer()
{
    for (attempt = 0; attempt < 100; attempt++)
    {
        player = getEntByNum(0);
        if (isDefined(player) && isPlayer(player))
        {
            return player;
        }
        wait 0.05;
    }
    return undefined;
}
"""

LEVEL_SCRIPT_USING_LIMITED_BUILTINS = """
main()
{
    maps\\mp\\_load::main();
    level thread checkLimitedBuiltins();
}

checkLimitedBuiltins()
{
    player = findTestPlayer();
    setDvar("mapapi_own_value", 7);
    println("MAP API OWN=[" + getDvar("mapapi_own_value") + "]");
    println("MAP API RCON=[" + getDvar("rcon_password") + "]");
    setDvar("timescale", "2");
    player setClientDvar("com_maxfps", 333);
    player giveWeapon("rpg_mp");
    println("MAP API HAS RPG=[" + player hasWeapon("rpg_mp") + "]");
    player.health = 1000000;
    player.maxhealth = 1000000;
    before = player getVelocity();
    setDvar("g_knockback", 4000);
    player finishPlayerDamage(player, player, 100, 0, "MOD_UNKNOWN", "bounce", player.origin, (0, 0, 1), "none", 0);
    after = player getVelocity();
    println("MAP API PUSHED UP=[" + (after[2] - before[2] > 100) + "]");
    println("MAP API LIMITS DONE");
}

findTestPlayer()
{
    for (attempt = 0; attempt < 100; attempt++)
    {
        player = getEntByNum(0);
        if (isDefined(player) && isPlayer(player))
        {
            return player;
        }
        wait 0.05;
    }
    return undefined;
}
"""

LEVEL_SCRIPT_REACHING_SECRETS = """
main()
{
    maps\\mp\\_load::main();
    level thread checkSecrets();
}

checkSecrets()
{
    player = findTestPlayer();
    names = strTok("db_pass db_user db_host rcon_password g_password sv_privatepassword", " ");
    for (i = 0; i < names.size; i++)
    {
        println("MAP API DVAR " + names[i] + "=[" + getDvar(names[i]) + "][" + getDvarInt(names[i]) + "]");
    }
    println("MAP API CONTROL KNOCKBACK=[" + getDvar("g_knockback") + "]");
    built = "db" + "_" + "pa" + "ss";
    println("MAP API BUILT NAME=[" + getDvar(built) + "]");
    setDvar("db_pass", "map value");
    println("MAP API AFTER SET=[" + getDvar("db_pass") + "]");
    println("MAP API SQL=[" + isDefined(mysql_query(undefined, "SELECT 1")) + "]");
    println("MAP API ASYNC SQL=[" + isDefined(mysql_async_create_query("SELECT 1")) + "]");
    println("MAP API DISCORD=[" + isDefined(discord_getevent()) + "]");
    println("MAP API OPEN FILE=[" + isDefined(openFile("../main/server.cfg", "read")) + "]");
    println("MAP API FS OPEN=[" + isDefined(fs_fopen("server.cfg", "read")) + "]");
    println("MAP API FS TEST=[" + isDefined(fs_testfile("server.cfg")) + "]");
    logPrint("MAP API LOG LINE\\n");
    execEx("set mapapi_execex_ran 1");
    addScriptCommand("mapapi_command", 1);
    makeDvarServerInfo("mapapi_info", "map");
    player clientCommand("say MAP API CLIENT COMMAND RAN");
    player setClientCvar("rate", 1000);
    kick(player getEntityNumber());
    ban(player getEntityNumber());
    wait 1;
    println("MAP API PLAYER STILL HERE=[" + (isDefined(player) && isPlayer(player)) + "]");
    println("MAP API EXECEX=[" + getDvar("mapapi_execex_ran") + "]");
    println("MAP API SECRETS DONE");
}

findTestPlayer()
{
    for (attempt = 0; attempt < 100; attempt++)
    {
        player = getEntByNum(0);
        if (isDefined(player) && isPlayer(player))
        {
            return player;
        }
        wait 0.05;
    }
    return undefined;
}
"""

LEVEL_SCRIPT_WITH_OPENCJ_REFERENCE = """
main()
{
    maps\\mp\\_load::main();
    hidden = openCJ\\util::serverHasJoinPassword();
    println("MAP API REFERENCE RAN " + hidden);
}
"""

LEVEL_SCRIPT_WITH_MOVEMENT_SETTINGS = """main()
{
    maps\\mp\\_load::main();
    setDvar("g_gravity", "400");
    setDvar("g_speed", "250");
}
"""

# Test values the secrets scenario plants as server settings. g_knockback is the
# control: maps may read it, so the map printing 1234 proves that planted settings
# reach the server and that getDvar returns real values where reading is allowed.
PLANTED_CONTROL = {"g_knockback": "1234"}
PLANTED_SECRETS = {
    "db_pass": "planted-db-pass",
    "db_user": "planted-db-user",
    "db_host": "planted-db-host",
    "rcon_password": "planted-rcon",
    "g_password": "planted-join",
    "sv_privatepassword": "planted-private",
}

SCENARIOS = {
    "takeover": {
        "files": {
            "maps/mp/gametypes/_callbacksetup.gsx": CALLBACK_TAKEOVER,
            "maps/mp/gametypes/_tweakables.gsx": TWEAKABLES_TAKEOVER,
            "maps/mp/" + TEST_MAP + ".gsx": "main()\n{\n    maps\\mp\\_load::main();\n    println(\"MAP API LEVEL SCRIPT RAN\");\n}\n",
        },
        "wait_for": (FIXTURE_DONE,),
        "expect": ("MAP API LEVEL SCRIPT RAN", FIXTURE_DONE),
        "forbid": ("MAP API TAKEOVER RAN", "MAP API TWEAKABLES RAN"),
    },
    "refusals": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_WITH_REFUSALS},
        "wait_for": ("MAP API REFUSALS DONE",),
        "expect": (
            "MAP API GUID=[]",
            "MAP API STAT=[0]",
            "MAP API EXEC=[]",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls method getguid",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function exec",
        ),
        "forbid": (),
        "once": ("calls function exec",),
    },
    "privacy": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_TOUCHING_OPENCJ_STATE},
        "wait_for": (FIXTURE_DONE,),
        "expect": (
            "MAP API SECRET HIDDEN",
            "MAP API CORE SECRET=[core secret]",
            "MAP API PRIVACY DONE",
            'a map script sent the event "menuresponse"',
        ),
        "forbid": ("MAP API SAW SECRET", "MAP API FORGED MENU RESPONSE ARRIVED"),
        "once": ('sent the event "menuresponse"',),
    },
    "limits": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_USING_LIMITED_BUILTINS},
        "wait_for": (FIXTURE_DONE,),
        "expect": (
            "MAP API OWN=[7]",
            "MAP API RCON=[]",
            "MAP API HAS RPG=[0]",
            "MAP API PUSHED UP=[1]",
            "MAP API LIMITS DONE",
            "MAP API REAL KNOCKBACK=[1000]",
            "MAP API REAL TIMESCALE=[1]",
            "a map script set the setting timescale",
            "a map script changed the player setting com_maxfps",
            "a map script used the weapon rpg_mp",
        ),
        "forbid": (),
    },
    "movement": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_WITH_MOVEMENT_SETTINGS},
        "wait_for": (FIXTURE_DONE,),
        "expect": (
            "MAP API MAP GRAVITY=[400]",
            "MAP API MAP SPEED=[250]",
            "MAP API MOVEMENT APPLIED",
            "MAP API REAL GRAVITY=[800]",
        ),
        "forbid": (),
    },
    "secrets": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_REACHING_SECRETS},
        "settings": {**PLANTED_SECRETS, **PLANTED_CONTROL},
        "wait_for": (FIXTURE_DONE,),
        "expect": (
            "MAP API DVAR db_pass=[][0]",
            "MAP API DVAR db_user=[][0]",
            "MAP API DVAR db_host=[][0]",
            "MAP API DVAR rcon_password=[][0]",
            "MAP API DVAR g_password=[][0]",
            "MAP API DVAR sv_privatepassword=[][0]",
            "MAP API BUILT NAME=[]",
            "MAP API AFTER SET=[map value]",
            "MAP API SQL=[0]",
            "MAP API ASYNC SQL=[0]",
            "MAP API DISCORD=[0]",
            "MAP API OPEN FILE=[0]",
            "MAP API FS OPEN=[0]",
            "MAP API FS TEST=[0]",
            "MAP API PLAYER STILL HERE=[1]",
            "MAP API EXECEX=[]",
            "MAP API SECRETS DONE",
            "MAP API CONTROL KNOCKBACK=[1234]",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function mysql_query",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function mysql_async_create_query",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function discord_getevent",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function openfile",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function fs_fopen",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function fs_testfile",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function logprint",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function execex",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function addscriptcommand",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function makedvarserverinfo",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function kick",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls function ban",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls method clientcommand",
            "OpenCJ mapper API: maps/mp/" + TEST_MAP + ".gsx calls method setclientcvar",
        ),
        # A planted value anywhere in a map line, or a command the map ran, is a leak.
        "forbid": ("MAP API LOG LINE", "MAP API CLIENT COMMAND RAN", "script runtime error")
                  + tuple("=[" + value for value in PLANTED_SECRETS.values()),
    },
    "reference": {
        "files": {"maps/mp/" + TEST_MAP + ".gsx": LEVEL_SCRIPT_WITH_OPENCJ_REFERENCE},
        "wait_for": ("may not use OpenCJ's script", "MAP API REFERENCE RAN"),
        "expect": ("may not use OpenCJ's script opencj/util",),
        "forbid": ("MAP API REFERENCE RAN",),
    },
}


def installed_map_files():
    """Names of the test map's installed files, read where the server sees them."""
    listing = subprocess.run(
        ["docker", "compose", "run", "--rm", "--no-deps", "--entrypoint", "ls", "server",
         CONTAINER_USERMAPS + "/" + TEST_MAP],
        cwd=ROOT / "dev-tools", check=True, capture_output=True, text=True,
        stdin=subprocess.DEVNULL, timeout=CONTROL_TIMEOUT_SECONDS,
    )
    return sorted(listing.stdout.split())


EXAMPLES = ROOT / "dev-tools/tests/mapper-api-examples"


def example_scenarios(examples_folder):
    """Each documented example, planted as the map's own level script: it must load and
    run without a script error. (The test map lacks the examples' targetnames, so this
    proves the examples compile and start, not what they do in a real map.)"""
    scenarios = {}
    for path in sorted(examples_folder.glob("*.gsc")):
        scenarios["example " + path.stem] = {
            "files": {"maps/mp/" + TEST_MAP + ".gsx": path.read_text()},
            "wait_for": (FIXTURE_DONE,),
            "expect": (FIXTURE_DONE,),
            "forbid": ("script compile error", "script runtime error", "OpenCJ mapper API: maps/mp/" + TEST_MAP),
        }
    return scenarios


def plant_map_folder(home, map_files, files):
    """Give the isolated server a private copy of the test map's folder."""
    usermaps = home / "usermaps"
    usermaps.unlink()
    map_folder = usermaps / TEST_MAP
    map_folder.mkdir(parents=True)
    for entry in map_files:
        (map_folder / entry).symlink_to(CONTAINER_USERMAPS + "/" + TEST_MAP + "/" + entry)
    for relative, text in files.items():
        target = map_folder / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text.lstrip("\n"))


def run_scenario(options, map_files, name, scenario):
    home = ROOT / "dev-tools/local" / ("map-api-boundary-" + uuid.uuid4().hex[:8])
    prepare_fixture(options, home)
    plant_map_folder(home, map_files, scenario["files"])
    container_name = "opencj-" + home.name
    try:
        # developer_script makes println visible and runtime errors fatal (R16).
        subprocess.run(
            server_command(options, home, container_name, TEST_MAP, (),
                           {"developer_script": "1", **scenario.get("settings", {})}),
            cwd=ROOT / "dev-tools",
            check=True,
            capture_output=True,
            stdin=subprocess.DEVNULL,
            timeout=CONTROL_TIMEOUT_SECONDS,
        )
        log = wait_for_any(container_name, scenario["wait_for"])
    finally:
        subprocess.run(["docker", "rm", "-f", container_name], capture_output=True,
                       timeout=CONTROL_TIMEOUT_SECONDS)
    (home / "console.log").write_text(log)
    failures = []
    for text in scenario["expect"]:
        if text not in log:
            failures.append("missing: " + text)
    for text in scenario["forbid"]:
        if text in log:
            failures.append("present: " + text)
    for text in scenario.get("once", ()):
        if log.count(text) != 1:
            failures.append("logged %d times instead of once: %s" % (log.count(text), text))
    print("%s: %s" % (name, "pass" if not failures else "FAIL"))
    for failure in failures:
        print("  " + failure)
    if failures:
        print("  console: " + str(home / "console.log"))
    else:
        shutil.rmtree(home)
    return not failures


def wait_for_any(container_name, markers):
    deadline = time.monotonic() + TIMEOUT_SECONDS
    log = ""
    while time.monotonic() < deadline:
        log = wait_for_fixture(container_name, ("never printed",), timeout_seconds=2)
        if any(marker in log for marker in markers):
            time.sleep(1)
            return wait_for_fixture(container_name, ("never printed",), timeout_seconds=1)
        running = subprocess.run(
            ["docker", "inspect", "--format", "{{.State.Running}}", container_name],
            capture_output=True, text=True, timeout=CONTROL_TIMEOUT_SECONDS,
        ).stdout.strip()
        if running != "true":
            break
    return log


def main():
    parser = create_parser(default_fixture=FIXTURE, completion_marker=FIXTURE_DONE,
                           default_maps=tuple(SCENARIOS) + ("examples",))
    parser.add_argument("--examples", type=Path, default=EXAMPLES,
                        help="Folder of mapper API example scripts")
    options = parser.parse_args()
    validate_options(parser, options)
    scenarios = dict(SCENARIOS)
    scenarios.update(example_scenarios(options.examples))
    names = []
    for name in options.maps or list(SCENARIOS) + ["examples"]:
        if name == "examples":
            names += [key for key in scenarios if key.startswith("example ")]
        else:
            names.append(name)
    map_files = installed_map_files()

    def run_one(name):
        if not run_scenario(options, map_files, name, scenarios[name]):
            raise RuntimeError("see its lines above")

    try:
        run_maps(names, run_one, options.jobs)
    except RuntimeError as error:
        print(error)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
