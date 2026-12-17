#include openCJ\util;

// 'Cheating' in this context can be many things:
// - noclip
// - speedmode
// - teleport
// - a paused run
// - blocking a moving plat

// Protects every entity with this name: getEnt stops the script when several share it.
addProtectedMovingPlatform(name)
{
    platforms = getEntArray(name, "targetname");
    for (i = 0; i < platforms.size; i++)
    {
        if (!isDefined(level.movingPlats))
        {
            level.movingPlats = [];
        }
        level.movingPlats[level.movingPlats.size] = platforms[i];
    }
}

onPlayerConnected()
{
    self.cheating = false;
}

onRunCreated()
{
    self.cheating = false;
}

isCheating()
{
    return self.cheating;
}

setCheating(isCheating)
{
    // A run may not count again while noclip still moves the player; noclip
    // ends first (disableNoclip), then a clean load can clear the mark.
    if (!isCheating && self openCJ\noclip::hasNoclip())
    {
        return;
    }
    if (self.cheating != isCheating)
    {
        self.cheating = isCheating;
        if (self.cheating)
        {
            self openCJ\playerRuns::pauseRun();
        }
        else
        {
            self openCJ\playerRuns::resumeRun();
        }
    }
}

// Other form of cheating: blocking moving platforms
whileAlive()
{
    if (!isDefined(level.movingPlats))
    {
        return;
    }
    for (i = 0; i < level.movingPlats.size; i++)
    {
        if (self isTouching(level.movingPlats[i]))
        {
            self openCJ\noclip::disableNoclip();
            self suicide();
            self iprintln("^1Please do not block moving platforms");
        }
    }
}
