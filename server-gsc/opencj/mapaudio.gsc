#include openCJ\util;

// Map music and map sounds are each a player setting, both on by default. The engine
// sends a map's music, ambient track and sounds only to players who have them on;
// OpenCJ's own sounds are not map sounds. !mapaudio switches both at once and is not
// a setting of its own.

onInit()
{
    openCJ\settings::addSettingBool("mapmusic", true,
        "Hear the map's music and background track. Usage: !mapmusic [on/off]", ::_onMapMusicSetting);
    openCJ\settings::addSettingBool("mapsounds", true,
        "Hear the map's sound effects. Usage: !mapsounds [on/off]", ::_onMapSoundsSetting);
    openCJ\commands_base::registerCommand("mapaudio",
        "Switch the map's music and sounds on or off together. Usage: !mapaudio [on/off]",
        ::_onMapAudioCommand, 0, 1);
}

onPlayerDisconnect()
{
    // The next player in this slot starts with map audio on until their settings load.
    self setMapAudio(true, true);
}

_onMapMusicSetting(newValue)
{
    self setMapAudio(newValue, self _settingOn("mapsounds"));
    return true;
}

_onMapSoundsSetting(newValue)
{
    self setMapAudio(self _settingOn("mapmusic"), newValue);
    return true;
}

// A setting not stored yet counts as its default, on.
_settingOn(name)
{
    value = self openCJ\settings::getSetting(name);
    return !isDefined(value) || value;
}

_onMapAudioCommand(arguments)
{
    if (arguments.size == 0)
    {
        // Anything on switches everything off; all off switches everything on.
        turnOn = !self _settingOn("mapmusic") && !self _settingOn("mapsounds");
    }
    else if (isValidBool(arguments[0]))
    {
        turnOn = strToBool(arguments[0]);
    }
    else
    {
        self sendLocalChatMessage("Usage: !mapaudio [on/off]", true);
        return;
    }
    value = "off";
    if (turnOn)
    {
        value = "on";
    }
    self openCJ\settings::setSettingByScript("mapmusic", value);
    self openCJ\settings::setSettingByScript("mapsounds", value);
    self sendLocalChatMessage("Map music and sounds " + value, false);
}
