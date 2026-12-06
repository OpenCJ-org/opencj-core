// Engine test for the client video restart callback (CodeCallback_VidRestart).
// Loaded as a plugin by run-vid-restart.py. The fixture script asks for "vdr"
// commands through the dvar below; the plugin passes them to the engine's own
// client command handler for the first active client, as a real client's
// command would arrive after vid_restart. It does not send network packets.
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
}

// The fixture sets this to the number of "vdr" commands to send in one frame.
static const char *const REQUEST_DVAR_NAME = "opencj_test_vdr_count";
// Bounds a fixture mistake; the fixture asks for at most a handful.
static const int MAXIMUM_COMMANDS_PER_REQUEST = 16;

static client_t *firstActiveClient()
{
    for (int clientNum = 0; clientNum < sv_maxclients->integer; ++clientNum)
    {
        if (svs.clients[clientNum].state == CS_ACTIVE)
        {
            return &svs.clients[clientNum];
        }
    }
    return NULL;
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ video restart test");
    info->pluginVersion.major = 1;
}

extern "C" void OnFrame()
{
    // GSC setDvar makes a string dvar, so read and reset it by name.
    int commandCount = Cvar_VariableIntegerValue(REQUEST_DVAR_NAME);
    if (commandCount <= 0)
    {
        return;
    }

    // Keep the request until the fixture's client is in the game.
    client_t *client = firstActiveClient();
    if (client == NULL)
    {
        return;
    }

    if (commandCount > MAXIMUM_COMMANDS_PER_REQUEST)
    {
        commandCount = MAXIMUM_COMMANDS_PER_REQUEST;
    }
    for (int command = 0; command < commandCount; ++command)
    {
        SV_ExecuteClientCommand(client, "vdr", qtrue, qfalse);
    }
    // Zero tells the fixture that the commands were handed to the engine.
    Cvar_Set(REQUEST_DVAR_NAME, "0");
    Com_Printf(CON_CHANNEL_DONT_FILTER, "VID RESTART PLUGIN: sent %d\n", commandCount);
}
