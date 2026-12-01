// Check how the engine's fast-frame findings change a run's FPS mode in the real VM.
// The findings themselves are covered by the native fps-fast-frames.cpp test.
main()
{
    level.fastFrameChecks = 0;
    level.fastFrameFailures = 0;
    verifyEngineModeCodes();
    verify125Runs();
    verifyMixRuns();
    verifyHaxRuns();
    verifyTutorialRuns();
    printf("FPS FAST FRAMES COMPLETE failures=" + level.fastFrameFailures +
           " checks=" + level.fastFrameChecks + "\n");
}

verifyEngineModeCodes()
{
    // FastFrameMode values from server-ext/opencj_fps_evidence.hpp.
    check(!isDefined(openCJ\events\fpsChange::fastFramesModeName(0)), "code 0 proves nothing");
    check(openCJ\events\fpsChange::fastFramesModeName(1) == "mix", "code 1 is mix");
    check(openCJ\events\fpsChange::fastFramesModeName(2) == "hax", "code 2 is hax");
}

verify125Runs()
{
    check(newMode("125", "hax", false) == "hax", "brief hax makes a 125 run hax");
    check(newMode("125", "mix", false) == "mix", "250/333 frames make a 125 run mix");
    check(newMode("125", "hax", true) == "hax", "a clean step makes a 125 run hax");
    check(!isDefined(newMode("125", undefined, false)), "no finding keeps a 125 run");
}

verifyMixRuns()
{
    check(newMode("mix", "hax", true) == "hax", "frames a 250/333 cap cannot explain make mix hax");
    check(!isDefined(newMode("mix", "hax", false)),
          "142/167/200 frames that could be a weak PC leave a mix run");
    check(!isDefined(newMode("mix", "mix", false)), "250/333 frames leave a mix run");
}

verifyHaxRuns()
{
    check(!isDefined(newMode("hax", "hax", true)), "a hax run has nothing left to prove");
}

verifyTutorialRuns()
{
    isTutorialRun = true;
    check(!isDefined(openCJ\fps::getFPSModeForFastFrames("125", "hax", true, isTutorialRun)),
          "tutorial runs are excluded from fast-frame detection");
}

newMode(currentFPSMode, modeFor125Run, haxForMixRun)
{
    isTutorialRun = false;
    return openCJ\fps::getFPSModeForFastFrames(currentFPSMode, modeFor125Run, haxForMixRun,
                                               isTutorialRun);
}

check(passed, description)
{
    level.fastFrameChecks++;
    if (!isDefined(passed) || !passed)
    {
        level.fastFrameFailures++;
    }
    printf("FPS FAST FRAMES " + description + ": " + passed + "\n");
}
