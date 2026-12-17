#include openCJ\util;

// Current and max speed are separate numbers with separate settings; both start off.
onInit()
{
    underlyingCmd = openCJ\settings::addSettingBool("speedometer", false,
        "Show your current speed: green while it rises, red while it holds or drops",
        ::_onCommandSpeedometer);
    openCJ\commands_base::addAlias(underlyingCmd, "speedo");
    openCJ\settings::addSettingBool("maxspeed", false,
        "Show your highest speed since you last spawned, saved or loaded",
        ::_onCommandMaxSpeed);
}

// Current speed is green while it rises and red while it holds or drops,
// so max speed uses gold to stay distinct from both.
_speedometerColor(role)
{
    switch (role)
    {
        case "gaining":
            return (0.3, 1.0, 0.3);
        case "notGaining":
            return (1.0, 0.3, 0.3);
        default:
            return (1.0, 0.8, 0.2); // "max"
    }
}

// showSpeedometer is the current speed number; the setting kept its old name.
// Tutorial mode shows it whatever the setting says.
_onCommandSpeedometer(newVal)
{
    if (self openCJ\tutorial::showsHelper(newVal))
    {
        self.showSpeedometer = true;
    }
    else
    {
        self.showSpeedometer = false;
        self _hideSpeedHudForViewers("curr");
    }
}

// Applies the stored setting again, after tutorial mode changed.
applySetting()
{
    self _onCommandSpeedometer(self openCJ\settings::getSetting("speedometer"));
}

_onCommandMaxSpeed(newVal)
{
    if (newVal)
    {
        self.showMaxSpeed = true;
    }
    else
    {
        self.showMaxSpeed = false;
        self _hideSpeedHudForViewers("max");
    }
}

// The HUD is not archived, so current spectators need hiding explicitly.
_hideSpeedHudForViewers(name)
{
    spectatorsAndSelf = getSpectatorList(true); // true -> include self
    for (i = 0; i < spectatorsAndSelf.size; i++)
    {
        spectatorsAndSelf[i].hudSpeed[name].alpha = 0;
    }
}

// A spectator only sees a speed number while following a player who shows it;
// that player's per-frame update then shows and fills it.
onSpectatorClientChanged(newClient)
{
    if(!isDefined(newClient) || !newClient.showSpeedometer)
    {
        self.hudSpeed["curr"].alpha = 0;
    }
    if(!isDefined(newClient) || !newClient.showMaxSpeed)
    {
        self.hudSpeed["max"].alpha = 0;
    }
}

onPlayerConnect()
{
    self.showSpeedometer = false;
    self.showMaxSpeed = false;
    self _resetSpeed();
    if(isDefined(self.hudSpeed))
    {
        return;
    }
    self.hudSpeed = [];
    self _initSpeedHud("curr", _speedometerColor("notGaining"), -80);
    self _initSpeedHud("max", _speedometerColor("max"), -60); // Has to be above progress bar and time limit
}

onSpawnPlayer()
{
    self _resetSpeed();
}

onSpawnSpectator()
{
    self _hideSpeedometer();
}

onLoadPosition()
{
    self _resetSpeed();
}

onSavePosition()
{
    self _resetSpeed();
}

_resetSpeed()
{
    self.maxSpeed = 0.0;
    self.currSpeed = 0.0;
}

_hideSpeedometer()
{
    self.hudSpeed["curr"].alpha = 0;
    self.hudSpeed["max"].alpha = 0;
}

whileAlive()
{
    // The tour of the screen shows a sample speed meanwhile.
    if (self openCJ\tutorialTour::isTouring())
    {
        return;
    }
    // Turning a setting off and changing spectated players already hid its number.
    if (!self.showSpeedometer && !self.showMaxSpeed)
    {
        return;
    }

    previousSpeed = self.currSpeed;
    self.currSpeed = self _calc2DSpeed();
    if (self.currSpeed > self.maxSpeed)
    {
        self.maxSpeed = self.currSpeed;
    }

    // Compare unrounded speeds: a good air strafe can gain less than one
    // unit per server frame, which whole numbers would show as no gain.
    if (self.currSpeed > previousSpeed)
    {
        currSpeedColor = _speedometerColor("gaining");
    }
    else
    {
        currSpeedColor = _speedometerColor("notGaining");
    }

    // Set the colour every frame so a spectator who just started following
    // gets it too, like the values.
    spectatorsAndSelf = getSpectatorList(true); //  true -> include self
    for (i = 0; i < spectatorsAndSelf.size; i++)
    {
        player = spectatorsAndSelf[i];

        if (self.showSpeedometer)
        {
            player.hudSpeed["curr"] setValue(int(self.currSpeed));
            player.hudSpeed["curr"].color = currSpeedColor;
            player.hudSpeed["curr"].alpha = 1;
        }
        if (self.showMaxSpeed)
        {
            player.hudSpeed["max"] setValue(int(self.maxSpeed));
            player.hudSpeed["max"].alpha = 1;
        }
    }
}

// Horizontal speed in units per second, unrounded.
_calc2DSpeed()
{
    vel = self getVelocity();
    speed2d = sqrt((vel[0] * vel[0]) + (vel[1] * vel[1]));
    return speed2d;
}

_initSpeedHud(name, colors, yOffset)
{
    if (!isDefined(self.hudSpeed[name]))
    {
        self.hudSpeed[name] = newClientHudElem(self);
        self.hudSpeed[name].alpha = 0;
        self.hudSpeed[name].foreground = true;
        self.hudSpeed[name].alignx = "center";
        self.hudSpeed[name].aligny = "bottom";
        self.hudSpeed[name].x = 0;
        self.hudSpeed[name].y = yOffset;
        self.hudSpeed[name].horzalign = "center";
        self.hudSpeed[name].vertalign = "bottom";
        self.hudSpeed[name].color = colors;
        self.hudSpeed[name].fontscale = 1.8;
        self.hudSpeed[name].archived = false;
        self.hudSpeed[name].hideWhenInMenu = true;
    }
}
