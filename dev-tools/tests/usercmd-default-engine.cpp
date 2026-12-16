// Engine test for how the first movement command of a packet is decoded
// (SV_UserMove and SV_SetUsercmdDefaultButtons in cod4x-server/src/sv_client.c).
// Loaded as a plugin by run-usercmd-default.py; the fixture script adds one client.
//
// The client sends the first command of a packet as a change from a default
// command built from the last snapshot it received; fields it did not change are
// filled in from the server's default. The default's button bits (sprint, crouch,
// ...) must come from the snapshot the client acknowledged, or a held button is
// read as released (or the reverse) right after the server's state changed. The
// weapon and view angles keep the stock default from the server's current state.
// Each check makes the acknowledged snapshot and the current state disagree,
// passes a real movement packet to SV_UserMove and reads back what was executed.
//
// Not covered: the real client's own encoder and network timing (checked in
// game with a diagnostic log).
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
    void Plugin_Printf(const char *format, ...);
    extern int bg_lastParsedWeaponIndex;
}

// Default-command button bits and the state flags they come from
// (MSG_SetDefaultUserCmd); chosen here from the protocol, not the engine.
static const int SPRINT_BUTTON = 0x2;
static const int CROUCH_BUTTON = 0x200;
static const int CHECKED_BUTTONS = SPRINT_BUTTON | CROUCH_BUTTON;
static const int SPRINTING_FLAG = 0x8000;
static const int CROUCHING_ENTITY_FLAG = 0x4;
// The default carries button bits only for a player state with this flag.
static const int PLAYER_STATE_FLAG = 0x4;
static const int FULL_FORWARD_MOVE = 127;
// The forward key in the move field's 4-bit key mask.
static const int FORWARD_MOVE_BIT = 1;
// 90 and 45 degrees as 16-bit angles (65536 units per turn).
static const int ANGLE_90_DEGREES = 16384;
static const float CURRENT_YAW_DEGREES = 90.0f;
static const float ACKNOWLEDGED_YAW_DEGREES = 45.0f;
// Sequence numbers: the client acknowledges a recent snapshot the server keeps.
static const int OUTGOING_SEQUENCE = 1000;
static const int RECENT_ACKNOWLEDGEMENT_AGE = 2;
static const int NOT_CHECKED = -1;

enum PacketShape
{
    UNCHANGED_COMMAND,
    MOVING_FORWARD_COMMAND,
    TWO_UNCHANGED_COMMANDS,
};

struct Scenario
{
    const char *description;
    PacketShape shape;
    bool deltaPacket;
    int acknowledgementAge;
    int acknowledgedPmFlags;
    int acknowledgedEntityFlags;
    int currentPmFlags;
    int currentEntityFlags;
    bool differentWeapons;
    bool differentYaw;
    int expectedButtons;
    int expectedForward;
};

static int checkCount;
static int failureCount;
static bool hasRun;
static int nextCommandTime;

static client_t *firstActiveClient()
{
    for (int clientNum = 0; clientNum < sv_maxclients->integer; ++clientNum)
    {
        if (svs.clients[clientNum].state == CS_ACTIVE && svs.clients[clientNum].gentity)
        {
            return &svs.clients[clientNum];
        }
    }
    return NULL;
}

// The client's key for this packet, as the client computes it from what it acknowledges.
static int packetKey(client_t *client)
{
    int reliableIndex = client->reliableAcknowledge & (MAX_RELIABLE_COMMANDS - 1);
    int key = sv.checksumFeed;
    key ^= client->messageAcknowledge;
    key ^= Com_HashKey(client->reliableCommands[reliableIndex].command, 32);
    return key;
}

static void writeKeyedBit(msg_t *message, int value, int key)
{
    MSG_WriteBits(message, (value ^ key) & 1, 1);
}

// A command dated absolutely and sent as unchanged from the default.
static void writeUnchangedFirstCommand(msg_t *message, int key, int commandTime)
{
    MSG_WriteBit0(message);
    MSG_WriteLong(message, commandTime);
    writeKeyedBit(message, 0, key);
}

// A command with only the forward key changed: the stock client's small change,
// whose buttons other than fire come from the default.
static void writeMovingForwardFirstCommand(msg_t *message, int key, int commandTime)
{
    MSG_WriteBit0(message);
    MSG_WriteLong(message, commandTime);
    writeKeyedBit(message, 1, key);
    writeKeyedBit(message, 0, key);
    int commandKey = key ^ commandTime;
    // Fire released, both view angles unchanged.
    writeKeyedBit(message, 0, commandKey);
    MSG_WriteBit0(message);
    MSG_WriteBit0(message);
    // Move keys changed to forward only.
    MSG_WriteBit1(message);
    MSG_WriteBits(message, (FORWARD_MOVE_BIT ^ commandKey) & 0xf, 4);
}

// A following command one millisecond later, unchanged from the one before it.
static void writeUnchangedNextCommand(msg_t *message, int key)
{
    MSG_WriteBit1(message);
    MSG_WriteByte(message, 1);
    writeKeyedBit(message, 0, key);
}

static int writePacket(msg_t *message, int key, PacketShape shape)
{
    int commandTime = nextCommandTime;
    int commandCount = shape == TWO_UNCHANGED_COMMANDS ? 2 : 1;
    nextCommandTime += commandCount;
    MSG_WriteByte(message, commandCount);
    if (shape == MOVING_FORWARD_COMMAND)
    {
        writeMovingForwardFirstCommand(message, key, commandTime);
    }
    else
    {
        writeUnchangedFirstCommand(message, key, commandTime);
    }
    if (shape == TWO_UNCHANGED_COMMANDS)
    {
        writeUnchangedNextCommand(message, key);
    }
    // The client's predicted origin and its time.
    MSG_WriteLong(message, 0);
    MSG_WriteLong(message, 0);
    MSG_WriteLong(message, 0);
    MSG_WriteLong(message, commandTime);
    return commandTime + commandCount - 1;
}

static void check(bool passed, const char *description, const char *detail)
{
    ++checkCount;
    if (!passed)
    {
        ++failureCount;
    }
    Plugin_Printf("USERCMD DEFAULT CHECK %d: %s (%s)\n", int(passed), description, detail);
}

static void prepareStates(client_t *client, const Scenario &scenario, clientSnapshot_t *acknowledgedFrame)
{
    playerState_t *currentState = &client->gentity->client->ps;
    acknowledgedFrame->ps = *currentState;
    acknowledgedFrame->ps.otherFlags |= PLAYER_STATE_FLAG;
    acknowledgedFrame->ps.pm_flags = scenario.acknowledgedPmFlags;
    acknowledgedFrame->ps.eFlags = scenario.acknowledgedEntityFlags;
    currentState->otherFlags |= PLAYER_STATE_FLAG;
    currentState->pm_flags = scenario.currentPmFlags;
    currentState->eFlags = scenario.currentEntityFlags;
    if (scenario.differentWeapons)
    {
        // The player owns weapons 1 and 2; the server switched from 1 to 2.
        currentState->weapons[0] |= (1u << 1) | (1u << 2);
        currentState->weapon = 2;
        acknowledgedFrame->ps.weapon = 1;
    }
    if (scenario.differentYaw)
    {
        currentState->viewangles[1] = CURRENT_YAW_DEGREES;
        currentState->delta_angles[1] = 0.0f;
        acknowledgedFrame->ps.viewangles[1] = ACKNOWLEDGED_YAW_DEGREES;
        acknowledgedFrame->ps.delta_angles[1] = 0.0f;
    }
}

static void runScenario(client_t *client, const Scenario &scenario)
{
    if (scenario.differentWeapons && bg_lastParsedWeaponIndex < 2)
    {
        check(false, scenario.description, "the fixture has fewer than two weapons");
        return;
    }
    playerState_t *currentState = &client->gentity->client->ps;
    int acknowledgedSequence = OUTGOING_SEQUENCE - scenario.acknowledgementAge;
    clientSnapshot_t *acknowledgedFrame = &client->frames[acknowledgedSequence & PACKET_MASK];
    playerState_t savedCurrent = *currentState;
    playerState_t savedAcknowledged = acknowledgedFrame->ps;

    prepareStates(client, scenario, acknowledgedFrame);
    client->netchan.outgoingSequence = OUTGOING_SEQUENCE;
    client->messageAcknowledge = acknowledgedSequence;

    byte buffer[256];
    msg_t message;
    MSG_Init(&message, buffer, sizeof(buffer));
    int lastCommandTime = writePacket(&message, packetKey(client), scenario.shape);
    MSG_BeginReading(&message);
    SV_UserMove(client, &message, scenario.deltaPacket ? qtrue : qfalse);

    usercmd_t executed = client->lastUsercmd;
    int buttons = executed.buttons & CHECKED_BUTTONS;
    bool passed = executed.serverTime == lastCommandTime && buttons == scenario.expectedButtons;
    if (scenario.expectedForward != NOT_CHECKED)
    {
        passed = passed && executed.forwardmove == scenario.expectedForward;
    }
    if (scenario.differentWeapons)
    {
        passed = passed && executed.weapon == 2;
    }
    if (scenario.differentYaw)
    {
        passed = passed && executed.angles[1] == ANGLE_90_DEGREES;
    }
    char detail[160];
    snprintf(detail, sizeof(detail), "executed %d, buttons 0x%x expected 0x%x, forward %d, weapon %d, yaw %d",
             int(executed.serverTime == lastCommandTime), buttons, scenario.expectedButtons,
             executed.forwardmove, executed.weapon, executed.angles[1]);
    check(passed, scenario.description, detail);

    *currentState = savedCurrent;
    acknowledgedFrame->ps = savedAcknowledged;
}

static const Scenario SCENARIOS[] = {
    {"server stopped the sprint, client still sees it: a held sprint arrives held",
     UNCHANGED_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, SPRINTING_FLAG, 0, 0, 0, false, false,
     SPRINT_BUTTON, NOT_CHECKED},
    {"server started a sprint the client has not seen: no sprint button arrives",
     UNCHANGED_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, 0, 0, SPRINTING_FLAG, 0, false, false,
     0, NOT_CHECKED},
    {"server stood the player up, client still sees a crouch: a held crouch arrives held",
     UNCHANGED_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, 0, CROUCHING_ENTITY_FLAG, 0, 0, false, false,
     CROUCH_BUTTON, NOT_CHECKED},
    {"running forward with a held sprint after the server stopped it: the sprint arrives held",
     MOVING_FORWARD_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, SPRINTING_FLAG, 0, 0, 0, false, false,
     SPRINT_BUTTON, FULL_FORWARD_MOVE},
    {"two commands in one packet: the second keeps the held sprint of the first",
     TWO_UNCHANGED_COMMANDS, true, RECENT_ACKNOWLEDGEMENT_AGE, SPRINTING_FLAG, 0, 0, 0, false, false,
     SPRINT_BUTTON, NOT_CHECKED},
    {"no-delta packet (the client has no snapshot for what it acknowledges): stock current state",
     UNCHANGED_COMMAND, false, RECENT_ACKNOWLEDGEMENT_AGE, SPRINTING_FLAG, 0, 0, 0, false, false,
     0, NOT_CHECKED},
    {"acknowledged snapshot no longer stored: stock current state",
     UNCHANGED_COMMAND, true, PACKET_BACKUP, SPRINTING_FLAG, 0, 0, 0, false, false,
     0, NOT_CHECKED},
    {"server changed the weapon: an unchanged weapon is still the server's current one",
     UNCHANGED_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, 0, 0, 0, 0, true, false,
     0, NOT_CHECKED},
    {"view turned since the snapshot: an unchanged view angle still comes from the current state",
     UNCHANGED_COMMAND, true, RECENT_ACKNOWLEDGEMENT_AGE, 0, 0, 0, 0, false, true,
     0, NOT_CHECKED},
};

static void runChecks(client_t *client)
{
    int savedOutgoing = client->netchan.outgoingSequence;
    int savedAcknowledge = client->messageAcknowledge;
    int savedPure = client->pureAuthentic;
    // The fixture server is not pure-checked; skip that early return for the synthetic client.
    client->pureAuthentic = 1;
    int lastTime = client->lastUsercmd.serverTime;
    nextCommandTime = (svs.time > lastTime ? svs.time : lastTime) + 1;

    for (const Scenario &scenario : SCENARIOS)
    {
        runScenario(client, scenario);
    }

    client->netchan.outgoingSequence = savedOutgoing;
    client->messageAcknowledge = savedAcknowledge;
    client->pureAuthentic = savedPure;
    Plugin_Printf("USERCMD DEFAULT COMPLETE failures=%d checks=%d\n", failureCount, checkCount);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ movement command default test");
    info->pluginVersion.major = 1;
}

// Wait for the fixture script's client, then run the checks once.
extern "C" void OnFrame()
{
    if (hasRun)
    {
        return;
    }
    client_t *client = firstActiveClient();
    if (!client)
    {
        return;
    }
    hasRun = true;
    runChecks(client);
}
