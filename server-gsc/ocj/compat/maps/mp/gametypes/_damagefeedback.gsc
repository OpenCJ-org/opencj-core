// Stand-in for stock maps\mp\gametypes\_damagefeedback, for old map scripts. The
// stock hit marker needs a picture loaded at game start, which OpenCJ does not load;
// the hit sound stays.

updateDamageFeedback(hitBodyArmor)
{
    if (isPlayer(self))
    {
        self playLocalSound("MP_hit_alert");
    }
}
