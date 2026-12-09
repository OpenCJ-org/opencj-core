// Engine test for chat that looks like a command. Loaded as a plugin by
// run-chat-commands.py. The fixture script names a client, a chat verb (say or
// say_team) and the typed text through the dvars below; the plugin hands the line
// to the engine's own client command handler as the game client's chat field
// sends it: the verb, then the text as one quoted argument behind a chat marker
// character. The handler splits that argument into words before the script's
// CodeCallback_PlayerCommand runs. The plugin frame runs after SV_Frame, so the
// command arrives outside the game frame, as a client packet does. It does not
// send network packets.
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <stdio.h>
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
}

// The client number to send for; -1 when there is nothing to send.
static const char *const CLIENT_DVAR_NAME = "opencj_test_chat_client";
static const char *const VERB_DVAR_NAME = "opencj_test_chat_verb";
static const char *const TEXT_DVAR_NAME = "opencj_test_chat_text";
// The client prefixes typed chat with a character from 20 to 22; the engine's
// command handler recognizes that range (sv_client.c, SV_ExecuteClientCommand).
static const char CHAT_MARKER = 21;
static const int NO_REQUEST = -1;

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ chat command test");
    info->pluginVersion.major = 1;
}

extern "C" void OnFrame()
{
    // GSC setDvar makes string dvars, so read and reset them by name.
    char clientText[16];
    Cvar_VariableStringBuffer(CLIENT_DVAR_NAME, clientText, sizeof(clientText));
    if (clientText[0] == '\0')
    {
        return;
    }
    int clientNum = NO_REQUEST;
    if (sscanf(clientText, "%d", &clientNum) != 1 || clientNum == NO_REQUEST)
    {
        return;
    }
    if (clientNum < 0 || clientNum >= sv_maxclients->integer)
    {
        Com_Printf(CON_CHANNEL_DONT_FILTER, "CHAT COMMAND PLUGIN: invalid client %d\n", clientNum);
        Cvar_Set(CLIENT_DVAR_NAME, "-1");
        return;
    }
    client_t *client = &svs.clients[clientNum];
    // Keep the request until the fixture's client is in the game.
    if (client->state != CS_ACTIVE)
    {
        return;
    }

    char verb[16];
    char typedText[256];
    Cvar_VariableStringBuffer(VERB_DVAR_NAME, verb, sizeof(verb));
    Cvar_VariableStringBuffer(TEXT_DVAR_NAME, typedText, sizeof(typedText));
    char commandLine[300];
    snprintf(commandLine, sizeof(commandLine), "%s \"%c%s\"", verb, CHAT_MARKER, typedText);
    SV_ExecuteClientCommand(client, commandLine, qtrue, qfalse);

    // -1 tells the fixture that the line was handed to the engine.
    Cvar_Set(CLIENT_DVAR_NAME, "-1");
}
