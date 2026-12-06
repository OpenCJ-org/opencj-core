#include openCJ\util;

onInit()
{
    openCJ\menus\hudSettings::onInit();
    level.menu["ingame"] = "openCJ_ingame";
    level.menu["clientcmd"] = "openCJ_clientcmd";
    precacheMenu(level.menu["ingame"]);
    precacheMenu(level.menu["clientcmd"]);
    if(getCodVersion() == 2)
    {
        level.menu["login"] = "opencj_fps_userinfo";
        precacheMenu(level.menu["login"]);
    }
    else
    {
        precacheMenu("opencj_client_init");
        level.menu["fpsuserinfo"] = "opencj_fps_userinfo";
        precacheMenu(level.menu["fpsuserinfo"]);
    }
}

openLoginmenu()
{
    self openMenu(level.menu["login"]);
    self closeMenu();
}

onPlayerLogin()
{
    self setScriptMainMenu(level.menu["ingame"]);
}

// Set the menu that Esc opens. The client keeps it in its client game module,
// which a vid_restart reloads, so remember it to send again.
setScriptMainMenu(menuName)
{
    self.scriptMainMenu = menuName;
    self setClientCvar("g_scriptMainMenu", menuName);
}

restoreScriptMainMenu()
{
    if(isDefined(self.scriptMainMenu))
    {
        self setClientCvar("g_scriptMainMenu", self.scriptMainMenu);
    }
}

openFPSUserinfoMenu()
{
    // Registration/restoration is immediate; the menu closes itself.
    self openMenu(level.menu["fpsuserinfo"]);
}
