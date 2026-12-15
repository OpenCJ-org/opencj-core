///
/// FPS determination, shared between libcod and cod4x
///

/**************************************************************************
 * Includes                                                               *
 **************************************************************************/

#include "shared.hpp"
#include "opencj_fps.hpp"

#include <math.h>
#include <stdlib.h>
#include <string.h>

/**************************************************************************
 * Defines                                                                *
 **************************************************************************/

#define NR_SAMPLES_FPS_AVERAGING 20

/**************************************************************************
 * Globals                                                                *
 **************************************************************************/

// For client FPS calculation
static int opencj_clientFrameTimes[MAX_CLIENTS][NR_SAMPLES_FPS_AVERAGING] = {{0}}; // Client frame times storage, per client, with x samples
static int opencj_clientFrameTimesSampleIdx[MAX_CLIENTS] = {0}; // Index in opencj_clientFrameTimes, per client
static int opencj_prevClientFrameTimes[MAX_CLIENTS] = {0};
static int opencj_avgFrameTimeMs[MAX_CLIENTS] = {0};

// Per-frame evidence of brief fast FPS, see opencj_fps_evidence.hpp.
static FrameTimeEvidence opencj_frameTimeEvidence[MAX_CLIENTS];

// Recent frame times against each client's FPS cap, see opencj_fps_stability.hpp.
static FPSStability opencj_fpsStability[MAX_CLIENTS];

/**************************************************************************
 * API functions                                                          *
 **************************************************************************/

bool opencj_updatePlayerFPS(int clientNum, int time, int *pAvgFrameTimeMs)
{
	opencj_clientFrameTimes[clientNum][opencj_clientFrameTimesSampleIdx[clientNum]] = time - opencj_prevClientFrameTimes[clientNum];
	opencj_prevClientFrameTimes[clientNum] = time;
	
    // There are x sample slots, if all are used we restart at begin
	if (++opencj_clientFrameTimesSampleIdx[clientNum] >= NR_SAMPLES_FPS_AVERAGING)
    {
		opencj_clientFrameTimesSampleIdx[clientNum] = 0;
    }

    // Sum frame times so we can use it to calculate the average
	float sumFrameTime = 0;
	for (int i = 0; i < NR_SAMPLES_FPS_AVERAGING; i++)
	{
        sumFrameTime += (float)opencj_clientFrameTimes[clientNum][i];
    }

    // Check if client frame time is different from what we previously reported
    bool hasFPSChanged = false;
	int avgFrameTime = (int)round(sumFrameTime / NR_SAMPLES_FPS_AVERAGING);
	if (opencj_avgFrameTimeMs[clientNum] != avgFrameTime)
	{
        // Client FPS changed, report this to GSC via callback
		opencj_avgFrameTimeMs[clientNum] = avgFrameTime;
        if (pAvgFrameTimeMs)
        {
            *pAvgFrameTimeMs = avgFrameTime;
            hasFPSChanged = true;
        }
	}

    return hasFPSChanged;
}

void opencj_clearPlayerFPS(int clientNum)
{
    memset(opencj_clientFrameTimes[clientNum], 0, sizeof(opencj_clientFrameTimes[clientNum]));
    opencj_clientFrameTimesSampleIdx[clientNum] = 0;
    opencj_prevClientFrameTimes[clientNum] = 0;
    opencj_avgFrameTimeMs[clientNum] = 0;
    FPS_ClearFrameEvidence(opencj_frameTimeEvidence[clientNum]);
}

static bool isValidClientNum(int clientNum)
{
    return clientNum >= 0 && clientNum < MAX_CLIENTS;
}

bool opencj_observeFrameTime(int clientNum, int commandTimeMs, const FrameMovement *movement,
                             int serverSnapshotsPerSecond, FastFrameReport *report)
{
    if (!isValidClientNum(clientNum) || !movement || !report)
    {
        return false;
    }
    return FPS_ObserveCommandTime(opencj_frameTimeEvidence[clientNum], commandTimeMs, *movement,
                                  serverSnapshotsPerSecond, *report);
}

bool opencj_frameNeedsGroundSurface(int clientNum, int commandTimeMs,
                                    const FrameMovement *movement)
{
    if (!isValidClientNum(clientNum) || !movement)
    {
        return false;
    }
    return FPS_NeedsGroundSurface(opencj_frameTimeEvidence[clientNum], commandTimeMs, *movement);
}

void opencj_forgetFrameTime(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        FPS_ForgetPreviousCommand(opencj_frameTimeEvidence[clientNum]);
    }
}

void opencj_rearmFastFrameReports(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        FPS_RearmFastFrameReports(opencj_frameTimeEvidence[clientNum]);
    }
}

void opencj_setFPSStabilityCap(int clientNum, const char *maxFPSText)
{
    if (!isValidClientNum(clientNum))
    {
        return;
    }
    // atoi gives 0 for a missing or malformed value, which means no usable cap.
    int maxFPS = 0;
    if (maxFPSText)
    {
        maxFPS = atoi(maxFPSText);
    }
    FPS_SetStabilityCap(opencj_fpsStability[clientNum], maxFPS);
}

void opencj_observeFPSStability(int clientNum, int commandTimeMs)
{
    if (isValidClientNum(clientNum))
    {
        FPS_ObserveStabilityCommand(opencj_fpsStability[clientNum], commandTimeMs);
    }
}

void opencj_resetFPSStability(int clientNum)
{
    if (isValidClientNum(clientNum))
    {
        FPS_ResetStabilityMeasurement(opencj_fpsStability[clientNum]);
    }
}

int opencj_getFPSStabilityPercent(int clientNum, int nowMs)
{
    if (!isValidClientNum(clientNum))
    {
        return FPS_STABILITY_UNAVAILABLE;
    }
    return FPS_StabilityPercent(opencj_fpsStability[clientNum], nowMs);
}
