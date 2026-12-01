// Engine test for the limit on how far ahead of server time a movement command
// may be dated (SV_IsUsercmdTimeAcceptable in cod4x-server/src/sv_client.c).
// Loaded as a plugin by run-usercmd-time.py; the fixture script adds one client.
// It calls the time check directly and does not send a movement packet.
#include "/workspace/cod4x-server/plugins/plugin_declarations.h"
#include <string.h>

extern "C"
{
#include "/workspace/cod4x-server/src/server.h"
    void Plugin_Printf(const char *format, ...);
}

// The agreed limit; chosen here independently of the engine's constant.
static const int ACCEPTED_LEAD_MS = 5000;
// Enough refused commands to show that they do not each write a log line.
static const int REPEATED_REFUSALS = 200;

static int checkCount;
static int failureCount;
static bool hasRun;

static void check(bool passed, const char *description)
{
    ++checkCount;
    if (!passed)
    {
        ++failureCount;
    }
    Plugin_Printf("USERCMD TIME CHECK %d: %s\n", int(passed), description);
}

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

static void runChecks(client_t *client)
{
    check(SV_IsUsercmdTimeAcceptable(client, svs.time) == qtrue,
          "a command dated at server time is accepted");
    check(SV_IsUsercmdTimeAcceptable(client, svs.time + ACCEPTED_LEAD_MS) == qtrue,
          "a command dated exactly the limit ahead is accepted");
    check(SV_IsUsercmdTimeAcceptable(client, svs.time - 60000) == qtrue,
          "an old command time is left to the engine's own old-command check");

    int refusedCount = 0;
    for (int attempt = 0; attempt < REPEATED_REFUSALS; ++attempt)
    {
        if (SV_IsUsercmdTimeAcceptable(client, svs.time + ACCEPTED_LEAD_MS + 1) == qfalse)
        {
            ++refusedCount;
        }
    }
    check(refusedCount == REPEATED_REFUSALS,
          "a command dated one millisecond beyond the limit is refused every time");
    Plugin_Printf("USERCMD TIME COMPLETE failures=%d checks=%d\n", failureCount, checkCount);
}

extern "C" int OnInit()
{
    return 0;
}

extern "C" void OnInfoRequest(pluginInfo_t *info)
{
    memset(info, 0, sizeof(*info));
    info->handlerVersion.major = PLUGIN_HANDLER_VERSION_MAJOR;
    strcpy(info->fullName, "OpenCJ movement command time test");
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
