// Engine test for a client that is dropped because its userinfo is too long.
// Loaded as a plugin by run-userinfo-drop.py. The fixture script names a client
// and the kind of userinfo through the dvars below; the plugin hands a
// "userinfo" client command to the engine's own client command handler, as a
// game client sends it. The plugin frame runs after SV_Frame, so the command
// arrives outside the game frame, as a client packet does. It does not send
// network packets.
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <stdio.h>
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
}

static const char *const CLIENT_DVAR_NAME = "opencj_test_userinfo_client";
static const char *const KIND_DVAR_NAME = "opencj_test_userinfo_kind";
static const char *const STATE_DVAR_NAME = "opencj_test_userinfo_state";
static const int NO_REQUEST = -1;
// A real client's reliable command holds at most MAX_STRING_CHARS - 1
// characters, so the longest userinfo it can send fills the rest of that line.
// The engine adds the client's address as "\ip\<address>", which then no
// longer fits in MAX_INFO_STRING and drops the client.
static const char *const COMMAND_PREFIX = "userinfo \"";
static const char *const LONG_USERINFO_START = "\\name\\victim\\padding\\";

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ userinfo drop test");
    info->pluginVersion.major = 1;
}

// The whole client command for one kind of userinfo: "short" is ordinary, "long"
// is as long as a real client's command allows.
static void BuildCommand(const char *kind, char *commandLine, size_t commandSize)
{
    if (strcmp(kind, "long") != 0)
    {
        snprintf(commandLine, commandSize, "%s\\name\\victim\\cl_voice\\0\"", COMMAND_PREFIX);
        return;
    }
    size_t used = (size_t)snprintf(commandLine, commandSize, "%s%s", COMMAND_PREFIX, LONG_USERINFO_START);
    size_t closingQuoteAndEnd = 2;
    while (used + closingQuoteAndEnd < commandSize)
    {
        commandLine[used] = 'x';
        used++;
    }
    commandLine[used] = '"';
    commandLine[used + 1] = '\0';
}

extern "C" void OnFrame()
{
    // GSC setDvar makes string dvars, so read and reset them by name.
    char clientText[16];
    Cvar_VariableStringBuffer(CLIENT_DVAR_NAME, clientText, sizeof(clientText));
    int clientNum = NO_REQUEST;
    if (clientText[0] == '\0' || sscanf(clientText, "%d", &clientNum) != 1 || clientNum == NO_REQUEST)
    {
        return;
    }
    if (clientNum < 0 || clientNum >= sv_maxclients->integer)
    {
        Com_Printf(CON_CHANNEL_DONT_FILTER, "USERINFO PLUGIN: invalid client %d\n", clientNum);
        Cvar_Set(CLIENT_DVAR_NAME, "-1");
        return;
    }
    client_t *client = &svs.clients[clientNum];
    if (client->state != CS_ACTIVE)
    {
        return;
    }
    char kind[16];
    Cvar_VariableStringBuffer(KIND_DVAR_NAME, kind, sizeof(kind));
    char commandLine[MAX_STRING_CHARS];
    BuildCommand(kind, commandLine, sizeof(commandLine));
    SV_ExecuteClientCommand(client, commandLine, qtrue, qfalse);
    // The client's connection state after the command (clientState_t), for the fixture.
    char stateText[16];
    snprintf(stateText, sizeof(stateText), "%d", (int)client->state);
    Cvar_Set(STATE_DVAR_NAME, stateText);
    // -1 tells the fixture that the command was handed to the engine.
    Cvar_Set(CLIENT_DVAR_NAME, "-1");
}
