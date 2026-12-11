#include openCJ\util;

onInit()
{
    speedControls = " Hold Crouch for 10% speed or Sprint for 8x; Crouch takes priority. Aim does not change speed.";
    openCJ\commands_base::registerCommand("noclip",
        "Enables/disables noclip." + speedControls + " Usage: !noclip [speed]", ::_onCmdNoclip, 0, 1);
    openCJ\commands_base::registerCommand("ufo",
        "Enables/disables noclip with higher speed." + speedControls + " Usage: !ufo [speed]", ::_onCmdUfo, 0, 1);
}

onPlayerConnect()
{
    self.noclip = false;
    self.noclip_speed = 20;
}

onRunCreated()
{
    self disableNoclip();
}

onRunRestored()
{
    self disableNoclip();
}

_onCmdUfo(args)
{
    if (args.size == 0)
    {
        args = [];
        if (!self openCJ\noclip::hasNoClip())
        {
            args[0] = "40";
        }
        _onCmdNoclip(args);
    }
    else
    {
        _onCmdNoclip(args);
    }
}

_onCmdNoclip(args)
{
    _configureNoclip(args);
}

_configureNoclip(args)
{
    if (self.sessionState != "playing")
    {
        return;
    }

    if(self openCJ\demos::isPlayingDemo())
    {
        self sendLocalChatMessage("Cannot enable noclip/ufo during demo playback", true);
        return;
    }
    wasEverEnabled = self hasNoclip();
    wasEnabled = self hasNoclip();
    shouldEnable = false;
    speed = undefined;
    if (args.size > 0)
    {
        speed = int(args[0]);
        if(speed > 120)
        {
            speed = 120;
        }
        else if(speed < 10)
        {
            speed = 10;
        }
    }
    if((args.size == 0) || !isValidInt(args[0]) || (isDefined(speed) && (speed == self.noclip_speed)))
    {
        shouldEnable = !wasEnabled;
    }
    else if (isDefined(speed))
    {
        self.noclip_speed = speed;
        shouldEnable = true;
    }

    if (shouldEnable && !wasEnabled)
    {
        self enableNoclip();
        self sendLocalChatMessage("Noclip on");
    }
    else if (!shouldEnable && wasEnabled)
    {
        self disableNoclip();
        self sendLocalChatMessage("Noclip off");
    }
}

// False until noclip was first enabled for this player (test clients skip the connect step).
hasNoclip()
{
    return isDefined(self.noclip) && self.noclip;
}

disableNoclip()
{
    if(!self hasNoclip())
    {
        return;
    }

    if(isDefined(self.noclip_linkto))
    {
        self.noclip_linkto delete();
    }

    self.noclip = false;
    self unlink();
}

enableNoclip()
{
    self openCJ\mapBoost::cancel();
    if(isDefined(self.noclip_linkto))
    {
        self.noclip_linkto delete();
    }
    if(self hasNoclip())
    {
        return;
    }

    self.noclip = true;
    self openCJ\cheating::setCheating(true);
    self.noclip_linkto = spawn("script_origin", self.origin);
    self.noclip_linkto thread deleteOnEvent("disconnect", self);
    self linkto(self.noclip_linkto);
}

// The player is linked to the noclip anchor, which pulls them back to it every
// frame, so a teleport has to move the anchor rather than the player.
moveNoclipAnchor(origin)
{
    self.noclip_linkto.origin = origin;
}

whileAlive()
{
    if(!self hasNoclip())
    {
        return;
    }
    dir = (0, 0, 0);
    if(self rightButtonPressed())
    {
        dir += anglesToRight(self getPlayerAngles());
    }
    if(self leftButtonPressed())
    {
        dir -= anglesToRight(self getPlayerAngles());
    }
    if(self forwardButtonPressed())
    {
        dir += anglesToForward(self getPlayerAngles());
    }
    if(self backButtonPressed())
    {
        dir -= anglesToForward(self getPlayerAngles());
    }
    if(self leanRightButtonPressed())
    {
        dir += (0, 0, 1);
    }
    if(self leanLeftButtonPressed())
    {
        dir -= (0, 0, 1);
    }
    scale = self.noclip_speed;
    // These methods read current input while linked; precision wins if both are held.
    if(self isCrouching())
    {
        precisionMultiplier = 0.1;
        scale *= precisionMultiplier;
    }
    else if(self sprintButtonPressed())
    {
        travelMultiplier = 8;
        scale *= travelMultiplier;
    }
    self.noclip_linkto.origin += vectorScale(dir, scale);
}
