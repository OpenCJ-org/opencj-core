#include openCJ\util;

main()
{
    level.playerCount = 0;

    openCJ\mySQL::onInit();
    openCJ\discord::onInit();
    openCJ\settings::onInit();
    openCJ\maps::onInit();
    openCJ\timeLimit::onInit();
    openCJ\mapID::onInit();
    openCJ\mapPlays::onInit();
    openCJ\checkpoints::onInit();
    openCJ\checkpointPointers::onInit();
    openCJ\savePosition::onInit();
    openCJ\commands_base::onInit();
    openCJ\jumpBuilder::onInit(getCvar("mapname"));
    openCJ\moderation::onInit();
    openCJ\adminUnlock::onInit();
    openCJ\commands::onInit();
    openCJ\scoreboard::onInit();
    openCJ\challenges::onInit();
    openCJ\settings::onInit();
    openCJ\shellShock::onInit();
    openCJ\spawnpoints::onInit();
    openCJ\playerModels::onInit();
    openCJ\weapons::onInit();
    // The shop registers skin loadouts, so it must follow the weapon registry reset.
    openCJ\shop::onInit();
    openCJ\cvars::onInit();
    openCJ\menus::onInit();
    openCJ\mapCleanup::onInit();
    openCJ\speedMode::onInit();
    openCJ\noclip::onInit();
    openCJ\historySave::onInit();
    openCJ\demos::onInit();
    openCJ\clips::onInit();
    openCJ\clipMarkers::onInit(); // Needs the clip storage state from clips::onInit.
    openCJ\bounceHints::onInit(); // Registers a setting: after the second settings::onInit.
    openCJ\mapAudio::onInit(); // Registers settings: after the second settings::onInit.
    openCJ\chat::onInit();
    openCJ\elevate::onInit();
    openCJ\showRecords::onInit();
    openCJ\mapPatches::onInit();
    openCJ\statistics::onInit();
    openCJ\loadingScreen::onInit();
    openCJ\huds\infiniteHuds::onInit();
    openCJ\huds\hudFps::onInit();
    openCJ\huds\hudFpsHistory::onInit();
    openCJ\huds\hudStatistics::onInit();
    openCJ\huds\hudOnScreenKeyboard::onInit();
    openCJ\huds\hudProgressBar::onInit();
    openCJ\huds\hudRunInfo::onInit();
    openCJ\huds\hudSpeedometer::onInit();
    openCJ\huds\hudFpsWheel::onInit();
    openCJ\huds\hudStrafeTrainer::onInit();
    openCJ\huds\hudPosition::onInit();
    openCJ\huds\hudSpectatorList::onInit();
    openCJ\fps::onInit();
    openCJ\vote::onInit();
    openCJ\graphics::onInit();
    openCJ\notifications::onInit();
    openCJ\camera::onInit();
    openCJ\playerNames::onInit();
    openCJ\playerCollision::onInit();
    openCJ\menus\endMapVote::onInit();
    openCJ\menus\leaderBoard::onInit(); // To be safe, this one should always be called later than checkpoints::onInit
    openCJ\menus\runsBoard::onInit(); // ^ this one too.
    openCJ\menus\ingame::onInit();
    openCJ\menus\quickMessages::onInit();
    openCJ\menus\commands::onInit();
    openCJ\menus\mapList::onInit(); // Must be after maps::onInit
    openCJ\serverList::onInit();
    openCJ\tas::onInit();
    openCJ\assists::onInit();
    openCJ\oldSchool::onInit();
    openCJ\jumpStats::onInit();
    openCJ\tutorial::onInit();
    openCJ\guide::onInit();
    openCJ\tutorialHelpers::onInit();
    openCJ\tutorialTasks::onInit();
    openCJ\playerRuns::onInit();
    openCJ\halfBeat::onInit();
    openCJ\AFK::onInit();
    openCJ\measurements::onInit();

    openCJ\platformDetect::onInit(); //debug file
    openCJ\checkpointCreation::onInit();

    thread _everyFrame();
}

_everyFrame()
{
    while(true)
    {
        openCJ\events\onFrame::main();
        wait 0.05;
    }
}
