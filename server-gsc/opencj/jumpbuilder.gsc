#include openCJ\util;

// Only this authored map offers a shared editor. Core owns account authorization
// and run eligibility even when an older map package provides no callbacks.
onInit(mapName)
{
    if (getCodVersion() != 4 || getCvar("g_gametype") != "cj" || toLower(mapName) != "mp_ocj_builder")
    {
        return;
    }
    level.openCJBuilderCanEdit = ::canEdit;
    level.openCJBuilderCanRecover = ::canRecover;
    level.openCJBuilderAccessChanged = ::onAccessChanged;

    openCJ\commands_base::registerCommand("builder",
        "See who is editing, or claim and edit the practice jump with unlocked cpedit. Usage: !builder [status|leave|action]",
        ::builderCommand, 0);
    command = openCJ\commands_base::registerCommand("ai",
        "Ask the jump editor to adjust the current practice jump. Usage: !ai <change>",
        ::aiCommand, 1, undefined, "cpedit");
    command.redactArgs = true;
}

isPlayingWorkshop()
{
    if (!isDefined(self) || !isPlayer(self) || self.sessionState != "playing")
    {
        return false;
    }
    if (!self isPlayerReady() || openCJ\events\onMapEnded::hasMapEnded())
    {
        return false;
    }
    return !self openCJ\demos::isPlayingDemo();
}

canEdit()
{
    if (!self isPlayingWorkshop() || !self openCJ\adminUnlock::isUnlocked())
    {
        return false;
    }
    return self openCJ\permissions::hasPermission("cpedit");
}

canRecover()
{
    if (!self isPlayingWorkshop())
    {
        return false;
    }
    return !self openCJ\noclip::hasNoclip();
}

showEntryHint()
{
    if (!isDefined(level.openCJBuilderCanEdit) || isDefined(self.builderEntryHintShown))
    {
        return;
    }
    if (self canEdit())
    {
        self.builderEntryHintShown = true;
        self sendLocalChatMessage("Type !builder to edit this practice jump. Use !builder status to see who is editing.");
    }
}

leave(disconnecting)
{
    if (isDefined(level.openCJBuilderCanEdit) && isDefined(level.openCJBuilderLeave))
    {
        self [[level.openCJBuilderLeave]](disconnecting);
    }
}

onAccessChanged()
{
    if (!self openCJ\permissions::hasPermission("cpedit"))
    {
        self leave();
        return;
    }
    self showEntryHint();
}

// Console and chat enter the same registry after the normal readiness, vote,
// command-budget and input checks. Never pass a private workshop verb to the engine.
onConsoleCommand(arguments)
{
    if (!isDefined(level.openCJBuilderCanEdit))
    {
        return false;
    }
    verb = arguments[0];
    isCheckpointCommand = verb == "checkpoint" || verb == "cpc" || verb == "cp";
    if (verb != "builder" && verb != "ai" && !isCheckpointCommand)
    {
        return false;
    }
    chat = [];
    chat[0] = "say";
    chat[1] = "!" + verb;
    for (index = 1; index < arguments.size; index++)
    {
        chat[chat.size] = arguments[index];
    }
    self openCJ\commands_base::onPlayerCommand(chat);
    return true;
}

builderCommand(arguments)
{
    if (arguments.size == 1 && toLower(arguments[0]) == "status")
    {
        self dispatch("status", arguments);
        return;
    }
    self dispatch("builder", arguments);
}

aiCommand(arguments)
{
    self dispatch("ai", arguments);
}

// Status is read-only. Map code rechecks canEdit before every mutation or
// delayed reply so a code revocation also cancels already submitted edits.
dispatch(verb, arguments)
{
    if (!isDefined(level.openCJBuilderCanEdit) || !isDefined(level.openCJBuilderCommand))
    {
        self sendLocalChatMessage("This map package does not provide the jump editor.", true);
        return;
    }
    if (verb != "status" && !self canEdit())
    {
        self sendLocalChatMessage("Jump editing requires playing with unlocked cpedit. Use !builder status to see who is editing.", true);
        return;
    }
    self [[level.openCJBuilderCommand]](verb, arguments);
}
