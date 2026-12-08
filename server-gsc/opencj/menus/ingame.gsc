onInit()
{
    // Setup names the installed release and the date it was built or upgraded.
    // A development server has neither.
    level.motd_title = getCvar("opencj_release_name");
    if (level.motd_title == "")
    {
        level.motd_title = "Development";
    }
    level.motd_content = "OpenCJ is a work-in-progress open-source CoDJumper mod for CoD4." +
                         " Anyone can contribute via Pull Requests on GitHub (opencj-org). " +
                         "The Beta helps us find crashes and game-breaking bugs. " +
                         "Our website is opencj.net. " +
                         "Join our Discord at discord.opencj.net for updates.";
    level.motd_date = getCvar("opencj_release_date");
}

onPlayerConnected()
{
    prefix = "opencj_ui_ig_motd_";
    self setClientCvar(prefix + "title", level.motd_title);
    self setClientCvar(prefix + "content", level.motd_content);
    self setClientCvar(prefix + "date", level.motd_date);
}
