// Test helper loaded by run-tutorial-mode.py: lets a test client report an open
// chat the way a real game client does.
//
// While chat, the console or a menu has its keyboard, the stock client sets
// button bit 0x100000 in every movement command it sends (code-derived from
// CL_CreateCmd). A test client's movement commands take their buttons from the
// engine's bot table (SV_BotUserMove), so setting the bit there makes the
// engine receive it through its normal movement-command path, the same way
// isChatOrMenuOpen() reads it for real players. Nothing is sent to any client.
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
#include "/workspace/cod4x-server/src/scr_vm.h"
#include "/workspace/cod4x-server/src/sv_bots.h"
    void Plugin_ScrAddMethod(char *name, void (*function)(scr_entref_t object));
    int Plugin_Scr_GetNumParam(void);
    int Plugin_Scr_GetInt(unsigned int parameterIndex);
    void Plugin_Scr_Error(const char *message);
    void Plugin_Scr_ObjectError(const char *message);
}

static const int KEYS_CAPTURED_BUTTON = 0x100000;

// GSC: <test client> setTestClientChatOpen(<open>)
// From the next server frame on, the test client's movement commands say that
// its chat is open (non-zero) or closed (0).
static void setTestClientChatOpen(scr_entref_t object)
{
    if (Plugin_Scr_GetNumParam() != 1)
    {
        Plugin_Scr_Error("Usage: <test client> setTestClientChatOpen(<open>)");
        return;
    }
    client_t *client = VM_GetClientForEntRef(object);
    if (client == NULL || client->netchan.remoteAddress.type != NA_BOT)
    {
        Plugin_Scr_ObjectError("not a test client");
        return;
    }
    int clientNum = client - svs.clients;
    bool chatOpen = Plugin_Scr_GetInt(0) != 0;
    if (chatOpen)
    {
        g_botai[clientNum].buttons |= KEYS_CAPTURED_BUTTON;
    }
    else
    {
        g_botai[clientNum].buttons &= ~KEYS_CAPTURED_BUTTON;
    }
}

extern "C" int OnInit()
{
    Plugin_ScrAddMethod(const_cast<char *>("setTestClientChatOpen"), setTestClientChatOpen);
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ test client chat state");
    info->pluginVersion.major = 1;
}
