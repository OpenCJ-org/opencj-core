#ifndef _OPENCJ_FPS_HPP_
#define _OPENCJ_FPS_HPP_

#include "opencj_fps_evidence.hpp"
#include "opencj_fps_stability.hpp"

bool opencj_updatePlayerFPS(int, int, int *);
void opencj_clearPlayerFPS(int);

// Observe the command time after the engine simulated one movement command of a
// playing client, and how the player moved in it. serverSnapshotsPerSecond is sv_fps.
// Returns true and fills the report when the frames prove more than was already
// reported; see opencj_fps_evidence.hpp.
bool opencj_observeFrameTime(int clientNum, int commandTimeMs, const FrameMovement *movement,
                             int serverSnapshotsPerSecond, FastFrameReport *report);
// Whether the engine must find out if the player stands on slick ground before
// observing this command time: only when that decides whether the frame counts.
bool opencj_frameNeedsGroundSurface(int clientNum, int commandTimeMs,
                                    const FrameMovement *movement);
// The client stopped playing; the next command only sets the starting time.
void opencj_forgetFrameTime(int clientNum);
// Report the same evidence again after a load, run start or resume set the FPS mode.
void opencj_rearmFastFrameReports(int clientNum);

// FPS stability for the scoreboard, see opencj_fps_stability.hpp.
// Apply the client's com_maxfps text from its userinfo; NULL or empty means none.
void opencj_setFPSStabilityCap(int clientNum, const char *maxFPSText);
// Measure one movement command, whether the client plays or spectates.
void opencj_observeFPSStability(int clientNum, int commandTimeMs);
// A new client took the slot: forget the earlier client's frames.
void opencj_resetFPSStability(int clientNum);
// Whole percent of the recent time that ran on time, or FPS_STABILITY_UNAVAILABLE.
int opencj_getFPSStabilityPercent(int clientNum, int nowMs);

#endif // _OPENCJ_FPS_HPP_
