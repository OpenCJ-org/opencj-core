#include openCJ\util;

main()
{
    self endon("disconnect");
    level endon("game_ended");
    self.isFullyConnected = true;
    // Client dvars survive reconnects. Clear the CPC menu only after begin,
    // when reliable client commands can be delivered.
    self setClientCvar("opencj_cpc_properties", "");
    self setClientCvar("opencj_cpc_panel_height", 0);
    self thread openCJ\clientInit::onConnected();
    // Wait for the client UI acknowledgement before sending background menu
    // state. Split the remaining startup work into steps, each sent only once
    // the client has acknowledged the earlier ones, so its reliable commands
    // cannot overflow while it is still creating its cgame.
    self openCJ\clientInit::waitUntilFinished();
    self openCJ\clientInit::waitForReliableCommandRoom();
    self openCJ\scoreboard::onPlayerConnected();

    self openCJ\login::onPlayerConnected();
    self openCJ\challenges::onPlayerConnected();
    self openCJ\shop::onPlayerConnected();
    self openCJ\country::onPlayerConnected();
    self openCJ\huds\infiniteHuds::onPlayerConnected();
    self openCJ\graphics::onPlayerConnected();
    wait 0.05;
    self openCJ\clientInit::waitForReliableCommandRoom();
    self thread openCJ\camera::onPlayerConnected();
    self openCJ\menus\endMapVote::onPlayerConnected();
    self openCJ\menus\board_base::onPlayerConnected();
    self openCJ\menus\quickMessages::onPlayerConnected();
    self openCJ\huds\hudStatistics::onPlayerConnected();
    self openCJ\huds\hudSpectatorList::onPlayerConnected();
    self openCJ\halfBeat::onPlayerConnected();
    self openCJ\oldSchool::onPlayerConnected();
    self openCJ\jumpStats::onPlayerConnected();
    self openCJ\assists::onPlayerConnected();
    self openCJ\guide::onPlayerConnected();
    self openCJ\cheating::onPlayerConnected();
    wait 0.05;
    self openCJ\clientInit::waitForReliableCommandRoom();
    self openCJ\menus\mapList::onPlayerConnected();
    self openCJ\serverList::onPlayerConnected();
    self openCJ\menus\helper::onPlayerConnected();
    self openCJ\menus\commands::onPlayerConnected();
    self openCJ\menus\ingame::onPlayerConnected();

    self openCJ\events\spawnSpectator::main();
}