#include openCJ\util;

main()
{
    if(isDefined(level.openCJBuilderCanEdit))
    {
        // Practice has no run-created spawn. The normal spawn request owns its
        // equipment wait, so a later spectator request can still cancel it.
        if(self.isFirstSpawn)
        {
            self thread openCJ\events\spawnPlayer::main();
        }
    }
    else
    {
        self openCJ\shop::loadEquipment();
        self openCJ\playerRuns::onPlayerLogin();
    }
    self openCJ\country::onPlayerLogin();
    self openCJ\menus::onPlayerLogin();
    self openCJ\chat::onPlayerLogin();
    self openCJ\playerNames::onPlayerLogin();
    self openCJ\vote::onPlayerLogin();
    self openCJ\discord::onPlayerLogin();
    self openCJ\AFK::onPlayerLogin();
}