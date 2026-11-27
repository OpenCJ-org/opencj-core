/* Build separately against both public contracts to compare their actual 32-bit layouts. */
#include <stddef.h>
#include <stdio.h>
#ifdef PLUGIN_LAYOUT
#include "plugins/pinc.h"
#else
#include "src/server.h"
#endif

int main(void)
{
#ifdef PLUGIN_LAYOUT
    printf("voice size %u\n", (unsigned)sizeof(voices_t));
    printf("voice payload %u\n", (unsigned)offsetof(voices_t, data));
    printf("voice length %u\n", (unsigned)offsetof(voices_t, dataLen));
    printf("client voice array %u\n", (unsigned)offsetof(client_t, voicedata));
#else
    printf("voice size %u\n", (unsigned)sizeof(struct VoicePacket_t));
    printf("voice payload %u\n", (unsigned)offsetof(struct VoicePacket_t, data));
    printf("voice length %u\n", (unsigned)offsetof(struct VoicePacket_t, dataSize));
    printf("client voice array %u\n", (unsigned)offsetof(client_t, voicePackets));
#endif
    printf("client size %u\n", (unsigned)sizeof(client_t));
    printf("client voice count %u\n", (unsigned)offsetof(client_t, voicePacketCount));
    printf("client mute list %u\n", (unsigned)offsetof(client_t, muteList));
    printf("client send voice %u\n", (unsigned)offsetof(client_t, sendVoice));
    printf("client stats %u\n", (unsigned)offsetof(client_t, stats));
    printf("client language %u\n", (unsigned)offsetof(client_t, localization));
    printf("client lock %u\n", (unsigned)offsetof(client_t, lockedout));
    return 0;
}
