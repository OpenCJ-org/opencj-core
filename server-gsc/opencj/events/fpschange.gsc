#include openCJ\util;

onPmoveFPSChange(newFrameTime)
{
    self endon("disconnect");
    self notify("fpschange");
    self endon("fpschange");

    wait 0.2;
    newFPS = int(1000 / newFrameTime);

    self openCJ\fps::onFPSChange(newFPS);
}

// The engine saw a few frames faster than the run's FPS category allows.
// It reports each finding once until the run's FPS mode is set again.
onFastFrames(modeFor125RunCode, haxForMixRun)
{
    self openCJ\fps::onFastFrames(fastFramesModeName(modeFor125RunCode), haxForMixRun);
}

// Decode FastFrameMode from server-ext/opencj_fps_evidence.hpp.
fastFramesModeName(modeCode)
{
    switch (modeCode)
    {
        case 1: return "mix";
        case 2: return "hax";
        default: return undefined;
    }
}

onUserInfoChanged()
{
    newFPS = self getUserInfo("com_maxfps");

    if(isDefined(newFPS))
    {
        self openCJ\fps::onFPSChange(int(newFPS));
    }
    else
    {
        self openCJ\fps::onFPSChange(undefined);
    }
}