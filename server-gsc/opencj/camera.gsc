// Personal camera controls. Camera position never changes run state or input.
onInit()
{
    if(getCodVersion() != 4)
    {
        return;
    }
    settingCommand = openCJ\settings::addSettingBool(
        "thirdperson", false,
        "Toggle third-person for playing and watching. Usage: !thirdperson [on/off]",
        ::_onThirdPerson);
    openCJ\commands_base::addAlias(settingCommand, "3p");
    // Reset on each connection; ignore older saved enablement without deleting it.
    level.settings["thirdperson"].sessionOnly = true;
    minimumDistanceUnits = 40;
    maximumDistanceUnits = 300;
    defaultDistanceUnits = 120;
    settingCommand = openCJ\settings::addSettingInt(
        "thirdpersondistance", minimumDistanceUnits, maximumDistanceUnits, defaultDistanceUnits,
        "Camera distance in game units. Usage: !thirdpersondistance <40-300>", ::_onDistance);
    openCJ\commands_base::addAlias(settingCommand, "3pdist");
    maximumOrbitDegrees = 359;
    settingCommand = openCJ\settings::addSettingInt(
        "thirdpersonangle", 0, maximumOrbitDegrees, 0,
        "Camera orbit angle: 0 behind, 180 in front. Usage: !thirdpersonangle <0-359>", ::_onAngle);
    openCJ\commands_base::addAlias(settingCommand, "3pangle");
    // A client vid_restart resets these cheat-protected camera dvars.
    openCJ\settings::restoreAfterVidRestart("thirdperson");
    openCJ\settings::restoreAfterVidRestart("thirdpersondistance");
    openCJ\settings::restoreAfterVidRestart("thirdpersonangle");
}

onPlayerConnected()
{
    self endon("disconnect");
    level endon("game_ended");
    if(getCodVersion() != 4)
    {
        return;
    }
    // Re-send current values after reliable startup acknowledgement. Login's
    // setting callbacks still apply any preferences loaded after this point.
    self openCJ\clientInit::waitUntilFinished();
    self apply();
}

apply()
{
    self _onDistance(self openCJ\settings::getSetting("thirdpersondistance"));
    self _onAngle(self openCJ\settings::getSetting("thirdpersonangle"));
    self _onThirdPerson(self openCJ\settings::getSetting("thirdperson"));
}

_onThirdPerson(value)
{
    self setClientCvar("cg_thirdPerson", int(value));
}

_onDistance(value)
{
    self setClientCvar("cg_thirdPersonRange", value);
}

_onAngle(value)
{
    self setClientCvar("cg_thirdPersonAngle", value);
}
