#include openCJ\util;

onInit()
{
    // These values are saved player preferences; preserve their existing meanings.
    level.fpsHudModeOff = 0;
    level.fpsHudModeOpenCJ = 1;
    level.fpsHudModeStandard = 2;
    underlyingCmd = openCJ\settings::addSettingInt(
        "fpshud", level.fpsHudModeOff, level.fpsHudModeStandard, level.fpsHudModeOpenCJ,
        "FPS overlay: 0 off, 1 OpenCJ, 2 standard (cg_drawfps). Usage: !fpshud [0-2]",
        ::_onFPSHudSetting);
    openCJ\huds\infiniteHuds::initInfiniteHud("fps");
}

onPlayerConnect()
{
    self.fpsHudName = "fps";
    //                                     name             x        y    alignX         alignY    hAlign        vAlign
    self openCJ\huds\base::initInfiniteHUD(self.fpsHudName, -5,     0,    "right",    "top",    "right",    "top",
    //    foreground    font        hideInMenu   color            glowColor                        glowAlpha  fontScale  archived alpha
        undefined,    "default",    true,        (1.0, 1.0, 1.0), ((20/255), (33/255), (125/255)), 0.1,       1.4,       false,   0);
}

onFPSChanged(newFPS)
{
    // Optional commands can be discarded under queue pressure, but the HUD text is cached.
    // Reliable configstring commands retain the latest value and coalesce unsent changes.
    newFPSText = "" + newFPS;
    if (self.sessionState == "playing")
    {
        specsAndSelf = self getSpectatorList(true);
        for(i = 0; i < specsAndSelf.size; i++)
        {
            viewer = specsAndSelf[i];
            viewer.hud[viewer.fpsHudName] openCJ\huds\infiniteHuds::setInfiniteHudText(
                newFPSText, viewer, true);
        }
    }
    // Early callbacks arrive before the first spawn has made this a player entity.
    else if ((self.spectatorClient == -1) && (self.classname == "player"))
    {
        self.hud[self.fpsHudName] openCJ\huds\infiniteHuds::setInfiniteHudText(newFPSText, self, true);
    }
}

onSpectatorClientChanged(newClient)
{
    if(isDefined(newClient))
    {
        currentFPSText = "" + newClient openCJ\fps::getCurrentFPS();
    }
    else //free spec
    {
        currentFPSText = "" + self openCJ\fps::getCurrentFPS();
    }
    self.hud[self.fpsHudName] openCJ\huds\infiniteHuds::setInfiniteHudText(currentFPSText, self, true);
}

onSpawnPlayer()
{
    currentFPSText = "" + self openCJ\fps::getCurrentFPS();
    self.hud[self.fpsHudName] openCJ\huds\infiniteHuds::setInfiniteHudText(currentFPSText, self, true);
}

_onFPSHudSetting(displayMode)
{
    shouldEnable = (displayMode == level.fpsHudModeOpenCJ);
    self setClientCvar("cg_drawfps", int(displayMode == level.fpsHudModeStandard));

    if(shouldEnable)
    {
        currentFPSText = "" + self openCJ\fps::getCurrentFPS();
        self.hud[self.fpsHudName] openCJ\huds\infiniteHuds::setInfiniteHudText(
            currentFPSText, self, true);
        self openCJ\huds\base::enableHUD(self.fpsHudName);
    }
    else
    {
        self openCJ\huds\base::disableHUD(self.fpsHudName);
    }
}
