#ifndef _OPENCJ_FPS_HPP_
#define _OPENCJ_FPS_HPP_

#include "opencj_fps_evidence.hpp"

bool opencj_updatePlayerFPS(int, int, int *);
void opencj_clearPlayerFPS(int);

// Observe the command time after the engine simulated one movement command of a
// playing client. Returns true and fills the report when the frames prove more
// than was already reported; see opencj_fps_evidence.hpp.
bool opencj_observeFrameTime(int clientNum, int commandTimeMs, FastFrameReport *report);
// The client stopped playing; the next command only sets the starting time.
void opencj_forgetFrameTime(int clientNum);
// Report the same evidence again after a load, run start or resume set the FPS mode.
void opencj_rearmFastFrameReports(int clientNum);

#endif // _OPENCJ_FPS_HPP_
