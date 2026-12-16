/* Exercise the real SV_Map and its wait for players to confirm earlier commands. */
#include "qcommon.h"
#include "server.h"
#include "qcommon_io.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
// Player slots and reliable command numbers for the scenarios; only their order matters.
enum
{
    MaxClientsForTest = 4,
    PlayerSlot = 0,
    SecondPlayerSlot = 1,
    BotSlot = 2,
    ConnectingSlot = 3,
    ConfirmedCommand = 430,
    // The loading screen text update, sent in the frame that requested the map change.
    UpdateCommand = 431,
    // Sent while the map change waits; it does not have to be confirmed first.
    LaterCommand = 432,
    // The same as the engine's MAP_CHANGE_ACKNOWLEDGE_WAIT_MSEC.
    LongestWaitMsec = 1000,
    StartMsec = 50000
};

static cvar_t serverRunning;
static cvar_t maximumClients;
static cvar_t fastFiles;
static cvar_t gameDirectory;
cvar_t *com_sv_running = &serverRunning;
cvar_t *sv_maxclients = &maximumClients;
cvar_t *useFastFile = &fastFiles;
cvar_t *fs_gameDirVar = &gameDirectory;
serverStatic_t svs;
static unsigned int nowMsec;
static char loadedMap[MAX_QPATH];
static int loadCount;
static int failures;

void QDECL Com_Printf(conChannel_t channel, const char *format, ...)
{
}
void QDECL Com_PrintWarning(conChannel_t channel, const char *format, ...)
{
}
void QDECL Com_PrintError(conChannel_t channel, const char *format, ...)
{
}
void QDECL Com_DPrintf(conChannel_t channel, const char *format, ...)
{
}
int QDECL Com_sprintf(char *destination, int size, const char *format, ...)
{
    va_list arguments;
    int length;
    va_start(arguments, format);
    length = vsnprintf(destination, size, format, arguments);
    va_end(arguments);
    return length;
}
void Q_strncpyz(char *destination, const char *source, int destinationSize)
{
    snprintf(destination, destinationSize, "%s", source);
}
char *Q_strlwr(char *text)
{
    for(char *character = text; *character; character++)
    {
        if(*character >= 'A' && *character <= 'Z')
        {
            *character += 'a' - 'A';
        }
    }
    return text;
}
char *__cdecl FS_GetMapBaseName(const char *mapname)
{
    return (char *)mapname;
}
int FS_ReadFile(const char *path, void **buffer)
{
    return -1;
}
// Every map, and its loading fastfile, exists.
qboolean __cdecl DB_FileExists(const char *filename, int mode)
{
    return qtrue;
}
unsigned int Sys_Milliseconds(void)
{
    return nowMsec;
}
static void SV_LoadLevel(const char *levelname)
{
    snprintf(loadedMap, sizeof(loadedMap), "%s", levelname);
    loadCount++;
}
#include "map-change-wait-under-test.c"

static void check(const char *name, int passed)
{
    printf("%s: %s\n", passed ? "PASS" : "FAIL", name);
    failures += !passed;
}
static void resetServer(void)
{
    memset(&svs, 0, sizeof(svs));
    serverRunning.boolean = qtrue;
    maximumClients.integer = MaxClientsForTest;
    fastFiles.boolean = qtrue;
    nowMsec = StartMsec;
    loadedMap[0] = '\0';
    loadCount = 0;
    SV_CancelPostponedMapChange();
}
// A player in the game who has confirmed every command up to confirmedCommand.
static void addPlayer(int slot, int newestCommand, int confirmedCommand)
{
    client_t *client = &svs.clients[slot];
    client->state = CS_ACTIVE;
    client->netchan.remoteAddress.type = NA_IP;
    client->reliableSequence = newestCommand;
    client->reliableAcknowledge = confirmedCommand;
}
// Server frames until the given time; returns whether the map loaded by then.
static int runFramesUntil(unsigned int untilMsec)
{
    while(nowMsec < untilMsec && !loadCount)
    {
        nowMsec += 1;
        SV_StartPostponedMapChange();
    }
    return loadCount;
}

static void verifyConfirmedPlayersLoadAtOnce(void)
{
    resetServer();
    addPlayer(PlayerSlot, ConfirmedCommand, ConfirmedCommand);
    check("map loads at once when players confirmed every command",
          SV_Map("mp_next") && loadCount == 1 && !strcmp(loadedMap, "mp_next"));
}

static void verifyMapWaitsForConfirmation(void)
{
    resetServer();
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    check("map change is accepted", SV_Map("mp_next"));
    check("map does not load before the player confirms the update", loadCount == 0);
    runFramesUntil(StartMsec + 100);
    check("map waits while the update is unconfirmed", loadCount == 0);
    svs.clients[PlayerSlot].reliableSequence = LaterCommand;
    svs.clients[PlayerSlot].reliableAcknowledge = UpdateCommand;
    runFramesUntil(StartMsec + 101);
    check("map loads in the frame after the confirmation", loadCount == 1 && !strcmp(loadedMap, "mp_next"));
    runFramesUntil(StartMsec + 200);
    check("map loads only once", loadCount == 1);
}

// SV_SpawnServer sends the early map change command only to players for whom
// SV_PlayerHasCommandsBeforeMapChange holds; this checks that decision, not the send.
static void verifyWaitIsBounded(void)
{
    resetServer();
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    addPlayer(SecondPlayerSlot, UpdateCommand, UpdateCommand);
    SV_Map("mp_next");
    runFramesUntil(StartMsec + LongestWaitMsec - 1);
    check("a silent player holds the map change until the limit", loadCount == 0);
    runFramesUntil(StartMsec + LongestWaitMsec + 1);
    check("a silent player cannot hold the map change past the limit", loadCount == 1);
    check("the silent player gets no early map change command",
          !SV_PlayerHasCommandsBeforeMapChange(PlayerSlot, &svs.clients[PlayerSlot]));
    check("a player who confirmed still gets the early map change command",
          SV_PlayerHasCommandsBeforeMapChange(SecondPlayerSlot, &svs.clients[SecondPlayerSlot]));
}

static void verifyOnlyPlayersInGameCount(void)
{
    resetServer();
    addPlayer(PlayerSlot, ConfirmedCommand, ConfirmedCommand);
    addPlayer(BotSlot, UpdateCommand, ConfirmedCommand);
    svs.clients[BotSlot].netchan.remoteAddress.type = NA_BOT;
    addPlayer(ConnectingSlot, UpdateCommand, ConfirmedCommand);
    svs.clients[ConnectingSlot].state = CS_CONNECTED;
    SV_Map("mp_next");
    check("bots and connecting players do not hold the map change", loadCount == 1);
}

static void verifyEveryPlayerMustConfirm(void)
{
    resetServer();
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    addPlayer(SecondPlayerSlot, UpdateCommand, ConfirmedCommand);
    SV_Map("mp_next");
    svs.clients[PlayerSlot].reliableAcknowledge = UpdateCommand;
    runFramesUntil(StartMsec + 50);
    check("one confirmed player is not enough", loadCount == 0);
    svs.clients[SecondPlayerSlot].reliableAcknowledge = UpdateCommand;
    runFramesUntil(StartMsec + 51);
    check("map loads when the last player confirms", loadCount == 1);
}

static void verifyLaterRequestReplaces(void)
{
    resetServer();
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    SV_Map("mp_first");
    SV_Map("mp_second");
    svs.clients[PlayerSlot].reliableAcknowledge = UpdateCommand;
    runFramesUntil(StartMsec + 10);
    check("a later map change replaces a waiting one", loadCount == 1 && !strcmp(loadedMap, "mp_second"));
}

static void verifyRestartCancels(void)
{
    resetServer();
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    SV_Map("mp_next");
    SV_CancelPostponedMapChange();
    runFramesUntil(StartMsec + LongestWaitMsec + 10);
    check("a cancelled map change never loads", loadCount == 0);
}

static void verifyStartupLoadsAtOnce(void)
{
    resetServer();
    serverRunning.boolean = qfalse;
    addPlayer(PlayerSlot, UpdateCommand, ConfirmedCommand);
    SV_Map("mp_first_map");
    check("the first map loads at once when the server is not running yet", loadCount == 1);
}

int main(void)
{
    verifyConfirmedPlayersLoadAtOnce();
    verifyMapWaitsForConfirmation();
    verifyWaitIsBounded();
    verifyOnlyPlayersInGameCount();
    verifyEveryPlayerMustConfirm();
    verifyLaterRequestReplaces();
    verifyRestartCancels();
    verifyStartupLoadsAtOnce();
    return failures ? 1 : 0;
}
