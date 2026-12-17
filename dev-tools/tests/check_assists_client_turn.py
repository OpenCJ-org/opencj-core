"""Replay the autostrafe assist's client turning console commands on a modelled client console.

Reads the command strings from server-gsc/opencj/assists.gsc and runs them the
way the client command menu does (vstr of a dvar the server set). The model
covers only the console commands those strings use; it does not run the game.
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "server-gsc/opencj/assists.gsc"
COMMAND_NAMES = {
    "opencj_turn_idle": "_clientTurnIdleCommand",
    "opencj_turn_stop": "_clientTurnStopCommand",
    "opencj_turn_start": "_clientTurnStartCommand",
}
STRING_LITERAL = re.compile(r'"((?:\\.|[^"\\])*)"')
OWN = {"m_yaw": "0.022", "cl_yawspeed": "140"}


def read_command(source, function_name):
    """Join the string literals the GSC function returns: `return "..." + "...";`."""
    start = source.index("return", source.index("\n" + function_name + "()\n{"))
    end = start
    in_string = False
    while True:
        character = source[end]
        if character == '"' and source[end - 1] != "\\":
            in_string = not in_string
        elif character == ";" and not in_string:
            break
        end += 1
    return "".join(STRING_LITERAL.findall(source[start:end]))


class Client:
    """A client console with dvars, archive flags, userinfo and the +left key."""

    def __init__(self, archived_values=None):
        self.dvars = dict(OWN)
        self.archived = set(OWN)
        if archived_values:
            self.dvars.update(archived_values)
            self.archived.update(archived_values)
        self.userinfo = set()
        self.held = set()

    def server_set(self, name, value):
        # A server "v" command keeps the flags of an existing dvar.
        self.dvars[name] = value

    def run(self, text):
        pending = [part.strip() for part in text.split(";") if part.strip()]
        while pending:
            arguments = pending.pop(0).split()
            operation = arguments[0]
            if operation == "vstr":
                value = self.dvars.get(arguments[1], "")
                pending[:0] = [part.strip() for part in value.split(";") if part.strip()]
            elif operation == "setfromdvar":
                if arguments[2] in self.dvars:
                    self.dvars[arguments[1]] = self.dvars[arguments[2]]
            elif operation in ("set", "seta", "setu"):
                self.dvars[arguments[1]] = arguments[2]
                if operation == "seta":
                    self.archived.add(arguments[1])
                if operation == "setu":
                    self.userinfo.add(arguments[1])
            elif operation.startswith("+"):
                self.held.add(operation[1:])
            elif operation.startswith("-"):
                self.held.discard(operation[1:])
            else:
                raise AssertionError("Unexpected console command: " + " ".join(arguments))

    def connect(self, commands):
        for name, value in commands.items():
            self.server_set(name, value)
        self.run("vstr opencj_turn_restore")

    def own_values(self):
        return {name: self.dvars[name] for name in OWN}

    def report(self):
        return self.dvars.get("opencj_turn", "")


def check(passed, label):
    print(("PASS: " if passed else "FAIL: ") + label)
    return passed


def main():
    source = SOURCE.read_text()
    commands = {name: read_command(source, function) for name, function in COMMAND_NAMES.items()}
    results = []

    client = Client()
    client.connect(commands)
    results.append(check(client.own_values() == OWN and not client.held,
                         "connecting without earlier turning changes nothing"))

    for _ in range(2):
        client.run("vstr opencj_turn_start")
        client.server_set("cl_yawspeed", "-57.3")
    results.append(check(client.dvars["m_yaw"] == "0" and client.held == {"left"} and
                         client.report() == "2" and "opencj_turn" in client.userinfo,
                         "start turns the mouse's yaw off, holds +left and reports 2"))
    results.append(check({"opencj_turn_saved_m_yaw", "opencj_turn_saved_cl_yawspeed",
                          "opencj_turn_restore"} <= client.archived,
                         "the saved values and the restore survive a restarted game"))

    for _ in range(2):
        client.run("vstr opencj_turn_restore")
    results.append(check(client.own_values() == OWN and not client.held and
                         client.report() == "1",
                         "a repeated start and stop give the player's own values back"))

    # The game closes in the air: only archived dvars come back.
    client.run("vstr opencj_turn_start")
    client.server_set("cl_yawspeed", "-57.3")
    saved = {name: client.dvars[name] for name in client.archived}
    restarted = Client(saved)
    results.append(check(restarted.dvars["m_yaw"] == "0", "a game closed in the air keeps m_yaw 0"))
    restarted.connect(commands)
    results.append(check(restarted.own_values() == OWN and not restarted.held,
                         "the next connection gives the player's own values back"))
    restarted.connect(commands)
    restarted.dvars["m_yaw"] = "0.03"  # the player changes the setting later
    restarted.connect(commands)
    results.append(check(restarted.dvars["m_yaw"] == "0.03",
                         "later connections leave the player's settings alone"))

    failures = results.count(False)
    print(f"ASSISTS CLIENT TURN COMPLETE failures={failures} checks={len(results)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
