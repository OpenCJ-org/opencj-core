// Exercise production input and fast-frame notifications without a game server or scripts.
#include "../../cod4x-server/src/opencj_main.cpp"
#include "../../server-ext/opencj_fps.cpp"
#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <vector>

serverStatic_t svs = {};
static gentity_t playerEntity = {};
static gclient_t playerClient = {};
static std::vector<int> arguments;
static int callbackCount;
static int releasedThreadCount;
static int lastCallbackHook;
static unsigned int lastArgumentCount;
static int checks;

static void check(bool passed, const char *scenario)
{
    ++checks;
    if (!passed)
    {
        std::fprintf(stderr, "ENGINE INPUT FAIL: %s\n", scenario);
        std::exit(1);
    }
}

void Scr_AddBool(bool value)
{
    arguments.push_back(value);
}

void Scr_AddInt(int value)
{
    arguments.push_back(value);
}

short Scr_ExecEntThread(gentity_t *entity, int callbackHook, unsigned int argumentCount)
{
    assert(entity == &playerEntity);
    lastCallbackHook = callbackHook;
    lastArgumentCount = argumentCount;
    ++callbackCount;
    return 7;
}

void Scr_FreeThread(short threadId)
{
    assert(threadId == 7);
    ++releasedThreadCount;
}

static void checkInputChanges()
{
    client_t *client = &svs.clients[0];
    client->gentity = &playerEntity;
    playerEntity.client = &playerClient;
    playerClient.ps.groundEntityNum = ENTITYNUM_NONE;
    opencj_callbacks[OPENCJ_CB_MOVEMENTSTATE] = 41;
    usercmd_t movementCommand = {};
    movementCommand.forwardmove = 127;
    movementCommand.rightmove = -127;
    movementCommand.serverTime = 1000;
    reportMovementInput(client, &movementCommand);
    check(arguments == std::vector<int>({0, 1000, -1, 1}),
          "initial notification pushes ground, time, right and forward in script order");
    check(callbackCount == 1 && releasedThreadCount == 1,
          "notification releases its script thread");
    check(lastCallbackHook == 41 && lastArgumentCount == 4,
          "input notification uses its own callback with four arguments");

    arguments.clear();
    movementCommand.serverTime = 1004;
    reportMovementInput(client, &movementCommand);
    check(arguments.empty() && callbackCount == 1,
          "new command time alone does not repeat unchanged input");
    movementCommand.rightmove = 0;
    reportMovementInput(client, &movementCommand);
    check(arguments == std::vector<int>({0, 1004, 0, 1}),
          "releasing a direction produces a complete input notification");

    arguments.clear();
    playerClient.ps.groundEntityNum = 0;
    reportMovementInput(client, &movementCommand);
    check(arguments == std::vector<int>({1, 1004, 0, 1}), "ground contact change is reported");
    arguments.clear();
    opencj_invalidateMovementInput(0);
    reportMovementInput(client, &movementCommand);
    check(arguments == std::vector<int>({1, 1004, 0, 1}),
          "invalidation forces the next complete input state");

    arguments.clear();
    opencj_callbacks[OPENCJ_CB_MOVEMENTSTATE] = 0;
    movementCommand.forwardmove = 0;
    reportMovementInput(client, &movementCommand);
    check(arguments.empty() && opencj_historyInput[0].forwardDirection == 0,
          "missing callback still records the current input");
    opencj_callbacks[OPENCJ_CB_MOVEMENTSTATE] = 41;
    reportMovementInput(client, &movementCommand);
    check(arguments.empty(), "enabling a callback does not invent an input change");
    opencj_invalidateMovementInput(-1);
    opencj_invalidateMovementInput(MAX_CLIENTS);
    check(opencj_historyInputValid[0], "invalid client indices do not invalidate another client");
    check(callbackCount == releasedThreadCount, "every created callback thread was released");
}

static void runCommandFrames(client_t *client, int frameMs, int frameCount)
{
    for (int frame = 0; frame < frameCount; ++frame)
    {
        playerClient.ps.commandTime += frameMs;
        reportFastFrames(client);
    }
}

// The engine reports fast frames from the command time it simulated. Each new finding
// reaches scripts once, with the 125-run mode and the mix-run verdict.
static void checkFastFrameReports()
{
    client_t *client = &svs.clients[0];
    client->gentity = &playerEntity;
    playerEntity.client = &playerClient;
    opencj_callbacks[OPENCJ_CB_FASTFRAMES] = 42;
    opencj_clearPlayerFPS(0);
    arguments.clear();
    const int callbacksBefore = callbackCount;
    const int steadyFrames = 20;
    const int frameMs125 = 8;
    const int frameMs200 = 5;

    playerClient.ps.commandTime = 50000;
    reportFastFrames(client);
    runCommandFrames(client, frameMs125, steadyFrames);
    check(callbackCount == callbacksBefore, "steady 125 command times call no script");

    runCommandFrames(client, frameMs200, 3);
    check(callbackCount == callbacksBefore + 1, "three 200 FPS frames call scripts once");
    check(lastCallbackHook == 42 && lastArgumentCount == 2,
          "fast frames use their own callback with two arguments");
    check(arguments == std::vector<int>({1, FAST_FRAMES_HAX}),
          "report pushes the mix-run verdict, then the 125-run mode, in script order");

    arguments.clear();
    runCommandFrames(client, frameMs200, 1);
    check(arguments.empty(), "the same finding is not reported every frame");

    opencj_rearmFastFrameReports(0);
    opencj_forgetFrameTime(0);
    runCommandFrames(client, frameMs200, 3);
    check(arguments.empty(), "after leaving play, the first command only sets the start");
    runCommandFrames(client, frameMs200, 1);
    check(arguments == std::vector<int>({0, FAST_FRAMES_HAX}),
          "re-armed reports return; no clean step from a steady cap, so mix stays");

    arguments.clear();
    opencj_callbacks[OPENCJ_CB_FASTFRAMES] = 0;
    opencj_rearmFastFrameReports(0);
    runCommandFrames(client, 1, 3);
    check(arguments.empty(), "a missing script callback is skipped");

    FastFrameReport report;
    const bool rejectsNegativeIndex = !opencj_observeFrameTime(-1, 0, &report);
    const bool rejectsIndexPastLimit = !opencj_observeFrameTime(MAX_CLIENTS, 0, &report);
    check(rejectsNegativeIndex && rejectsIndexPastLimit, "invalid client indices are rejected");
    opencj_forgetFrameTime(MAX_CLIENTS);
    opencj_rearmFastFrameReports(-1);
    check(callbackCount == releasedThreadCount, "every fast-frame callback thread was released");
}

int main()
{
    checkInputChanges();
    checkFastFrameReports();
    std::printf("ENGINE INPUT COMPLETE checks=%d\n", checks);
}
