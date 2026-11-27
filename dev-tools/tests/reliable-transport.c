/* Exercise the production reliable-fragment receiver using in-memory messages only. */
#include "qcommon.h"
#include "msg.h"
#include "sys_net.h"
#include "net_reliabletransport.h"
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum
{
    FragmentSlots = 32,
    InitialAcknowledgement = 100,
    LastSentSequence = 110,
    InitialReceiveSequence = 200,
    Unacknowledged = -1,
    RegressionTimeoutSeconds = 2
};

static netreliablemsg_t channel;
static fragment_t sentFragments[FragmentSlots];
static fragment_t receivedFragments[FragmentSlots];
static int errors;
static int failures;

void QDECL Com_Printf(conChannel_t outputChannel, const char *format, ...)
{
}

void QDECL Com_PrintError(conChannel_t outputChannel, const char *format, ...)
{
    errors++;
}

void QDECL Com_Error(int code, const char *format, ...)
{
    exit(3);
}

qboolean Assert_MyHandler(const char *expression, const char *file, int line,
                          const char *functionName, const char *format, ...)
{
    fprintf(stderr, "Assertion: %s at %s:%d\n", expression, file, line);
    exit(4);
}

static void check(const char *name, int passed)
{
    printf("%s: %s\n", passed ? "PASS" : "FAIL", name);
    failures += !passed;
}

static void resetChannel(void)
{
    memset(&channel, 0, sizeof(channel));
    memset(sentFragments, 0, sizeof(sentFragments));
    memset(receivedFragments, 0, sizeof(receivedFragments));
    channel.txwindow.fragments = sentFragments;
    channel.txwindow.bufferlen = FragmentSlots;
    channel.txwindow.windowsize = FragmentSlots;
    channel.txwindow.acknowledge = InitialAcknowledgement;
    channel.txwindow.sequence = LastSentSequence;
    channel.rxwindow.fragments = receivedFragments;
    channel.rxwindow.bufferlen = FragmentSlots;
    channel.rxwindow.windowsize = FragmentSlots;
    channel.rxwindow.sequence = InitialReceiveSequence;
    for (int index = 0; index < FragmentSlots; index++)
    {
        sentFragments[index].ack = Unacknowledged;
        receivedFragments[index].ack = Unacknowledged;
    }
    errors = 0;
}

// The packet event already consumed the transport marker and qport at this boundary.
static void deliverRange(int offset, int length, int truncateLength)
{
    byte bytes[64];
    msg_t message;
    MSG_Init(&message, bytes, sizeof(bytes));
    MSG_WriteLong(&message, -1); // An acknowledgement-only fragment.
    MSG_WriteLong(&message, InitialAcknowledgement);
    MSG_WriteByte(&message, 0);
    MSG_WriteByte(&message, 1);
    MSG_WriteShort(&message, offset);
    if (!truncateLength)
    {
        MSG_WriteShort(&message, length);
        MSG_WriteShort(&message, FragmentSlots);
        MSG_WriteShort(&message, 0);
    }
    MSG_BeginReading(&message);
    ReliableMessagesReceiveNextFragment(&channel, &message);
}

static int acknowledgementsUnchanged(void)
{
    for (int index = 0; index < FragmentSlots; index++)
    {
        if (sentFragments[index].ack != Unacknowledged)
        {
            return 0;
        }
    }
    return channel.txwindow.acknowledge == InitialAcknowledgement;
}

static void verifyRejectedRange(const char *name, int offset, int length, int truncateLength)
{
    resetChannel();
    deliverRange(offset, length, truncateLength);
    check(name, errors == 1 && acknowledgementsUnchanged());
}

static void stopTimedOutRegression(int signalNumber)
{
    const char message[] = "FAIL: reliable-fragment receiver exceeded its deadline\n";
    write(STDERR_FILENO, message, sizeof(message) - 1);
    _exit(124);
}

int main(void)
{
    // The old signed-length bug can loop for billions of iterations. Bound this
    // offline regression even when someone runs its executable without the launcher.
    setvbuf(stdout, NULL, _IOLBF, 0);
    // Compose runs the fixture as PID 1, which needs an explicit signal handler.
    if (signal(SIGALRM, stopTimedOutRegression) == SIG_ERR)
    {
        perror("Cannot set the reliable-fragment fixture deadline");
        return 1;
    }
    alarm(RegressionTimeoutSeconds);
    resetChannel();
    deliverRange(3, 2, 0);
    check("ordinary selective range acknowledges its two fragments",
          errors == 0 && sentFragments[103 % FragmentSlots].ack == 103 &&
          sentFragments[104 % FragmentSlots].ack == 104 &&
          sentFragments[102 % FragmentSlots].ack == Unacknowledged &&
          sentFragments[105 % FragmentSlots].ack == Unacknowledged);

    resetChannel();
    deliverRange(FragmentSlots - 1, 1, 0);
    check("range ending at the window boundary is accepted",
          errors == 0 && sentFragments[131 % FragmentSlots].ack == 131);

    resetChannel();
    deliverRange(0, 0, 0);
    check("empty selective range leaves acknowledgements unchanged",
          errors == 0 && acknowledgementsUnchanged());

    verifyRejectedRange("range past the window is rejected", FragmentSlots, 1, 0);
    verifyRejectedRange("range longer than the window is rejected", 0, FragmentSlots + 1, 0);
    verifyRejectedRange("negative wire length cannot wrap the range bound", 1, -1, 0);
    verifyRejectedRange("truncated selective length is rejected", 1, 0, 1);
    alarm(0);
    return failures != 0;
}
