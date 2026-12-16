// Stand-in for stock maps\mp\gametypes\_hud_message, for old map scripts: banners
// become one bold message for the player.

notifyMessage(notifyData)
{
    if (!isDefined(notifyData))
    {
        return;
    }
    text = "";
    if (isDefined(notifyData.titleText))
    {
        text = notifyData.titleText;
    }
    if (isDefined(notifyData.notifyText))
    {
        if (text != "")
        {
            text = text + " - ";
        }
        text = text + notifyData.notifyText;
    }
    if (text != "")
    {
        self iPrintLnBold(text);
    }
}

oldNotifyMessage(titleText, notifyText, iconName, glowColor, sound, duration)
{
    notifyData = spawnStruct();
    notifyData.titleText = titleText;
    notifyData.notifyText = notifyText;
    self notifyMessage(notifyData);
}
