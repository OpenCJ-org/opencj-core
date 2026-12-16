#include openCJ\util;

// Admin unlock: an account that holds permissions can use them only after its
// admin code was entered on this server, in this connection or (see "Keeping an
// unlock across a reconnect") shortly before it. The login token alone is not enough:
// it is stored in the player's game files and sent to every server that runs the
// mod, so it can be copied. Read docs/reference/permissions.md before changing
// who may do what here. Explicit development allowlisting is the only CoD4
// exception; it unlocks held permissions for a verified account/installation pair.
//
// A code is issued by an unlocked uber-admin with !admin setup <player>, or by the
// database owner. It is random and belongs to one account on one game installation
// (CoD4x player ID). The database stores a salted hash and counts wrong attempts.
// The code never passes through chat: the code window sends it as a command of
// its own. No chat or console command takes a code, because a console command
// typed without its slash is sent as chat.

onInit()
{
    if(getCodVersion() != 4)
    {
        return;
    }
    level.adminUnlockMenu = "opencj_admin";
    precacheMenu(level.adminUnlockMenu);
    command = openCJ\commands_base::registerCommand(
        "admin",
        "Unlock your admin permissions. Usage: !admin (opens the code window), " +
        "!admin lock (lock them again, also for your next reconnect). " +
        "Uber-admins: !admin setup <player> issues a code, !admin revoke <player> removes " +
        "a player's codes.",
        ::onAdminCommand, 0, undefined);
    // An argument could be a code typed into chat by mistake; never log arguments.
    command.redactArgs = true;
}

// ---------------------------------------------------------------------------
// Limits
// ---------------------------------------------------------------------------

codeLength()
{
    return 8; // Matches randomAdminCode() in migration 033.
}

// How long the field's text may follow the code window's announcement. The client
// sends both together, so the wait only needs to be short. It matters after an
// empty field, when nothing follows and the player's next command is unrelated.
codeWaitMs()
{
    return 1000;
}

// How long after disconnecting a code unlock still applies when the same account
// reconnects from the same game installation and address. Long enough for an
// evening's reconnects and crashes, short enough that a shared computer does not
// stay unlocked for days on a server that runs for weeks.
reconnectUnlockSeconds()
{
    hoursAllowed = 12;
    secondsPerHour = 3600;
    return hoursAllowed * secondsPerHour;
}

// ---------------------------------------------------------------------------
// Permissions held and permissions in effect
// ---------------------------------------------------------------------------

// Called at login, and again after every map change, with the permissions stored
// for the account. They take effect at once only when there are none to protect,
// when this same connection unlocked them before a map change, or when the same
// account, installation and address unlocked them before a recent reconnect.
onAccountPermissionsLoaded(storedMask)
{
    self.adminStoredPermissions = storedMask;
    self.adminUnlocked = false;
    self _cancelReconnectCheck();
    if(getCodVersion() != 4)
    {
        // Only CoD4 has the code window and the player ID a code belongs to.
        self openCJ\permissions::setPermissions(storedMask);
        return;
    }

    // Both checks run first and always: each discards a remembered unlock that does
    // not match this connection, and reading the account's reconnect record consumes
    // it, so it cannot outlive the connection that took over.
    unlockSurvived = self _unlockSurvivedMapChange();
    unlockedBeforeReconnect = self _unlockSurvivedReconnect();
    if(storedMask == 0)
    {
        self _forgetUnlock();
        self openCJ\permissions::setPermissions(0);
        return;
    }
    if(self _developmentUnlock())
    {
        return;
    }
    if(unlockSurvived)
    {
        self.adminUnlocked = true;
        self openCJ\permissions::setPermissions(storedMask);
        return;
    }
    self openCJ\permissions::setPermissions(0);
    if(unlockedBeforeReconnect)
    {
        self thread _confirmReconnectUnlock(storedMask);
        return;
    }
    self sendLocalChatMessage("Your admin permissions are locked. Type !admin to unlock them.");
}

// This opt-in belongs to the development launcher and private server config.
// Match the complete account/installation pair; a copied account token alone
// must never unlock permissions. Do not remember this as a code unlock: each
// login/map must recheck the environment and allowlist independently.
_developmentUnlock()
{
    if(getCvar("opencj_environment") != "development")
    {
        return false;
    }
    accountID = self openCJ\login::getPlayerID();
    installationID = self getPlayerID();
    if(!isDefined(accountID) || int(accountID) <= 0 || !isDefined(installationID) ||
       installationID == "" || installationID == "0")
    {
        return false;
    }
    identity = accountID + ":" + installationID;
    allowedIdentities = strTok(getCvar("opencj_dev_admins"), " ");
    for(i = 0; i < allowedIdentities.size; i++)
    {
        if(allowedIdentities[i] == identity)
        {
            self.adminUnlocked = true;
            self openCJ\permissions::setPermissions(self.adminStoredPermissions);
            self sendLocalChatMessage("Your existing admin permissions are unlocked on this development server.");
            return true;
        }
    }
    return false;
}

// Called when another admin changed this online player's stored permissions.
onPermissionsChanged(storedMask)
{
    self.adminStoredPermissions = storedMask;
    if(getCodVersion() != 4 || storedMask == 0 || self isUnlocked())
    {
        self openCJ\permissions::setPermissions(storedMask);
        return;
    }
    self openCJ\permissions::setPermissions(0);
    self sendLocalChatMessage(
        "Your permissions stay locked until you enter an admin code with !admin. " +
        "An uber-admin issues the code.");
}

// The permissions the account holds, unlocked or not. Use this to decide how
// others may treat the player (for example, who may kick them); self.permissions
// decides what the player may do.
storedPermissions()
{
    if(isDefined(self.adminStoredPermissions))
    {
        return self.adminStoredPermissions;
    }
    return self.permissions;
}

isUnlocked()
{
    return isDefined(self.adminUnlocked) && self.adminUnlocked;
}

isLocked()
{
    holdsPermissions = isDefined(self.adminStoredPermissions) && self.adminStoredPermissions != 0;
    return holdsPermissions && !self isUnlocked();
}

// ---------------------------------------------------------------------------
// Keeping an unlock across map changes
// ---------------------------------------------------------------------------

// A map change restarts every script but keeps players connected. The unlock is
// remembered in a server dvar per client slot, together with who unlocked. It is
// honoured only for the same account from the same installation and address, so
// another player who later gets the slot never inherits it.
_unlockDvar()
{
    return "opencj_admin_unlock_" + self getEntityNumber();
}

_connectionIdentity()
{
    accountPlayerID = self openCJ\login::getPlayerID();
    // The CoD4x player ID of this game installation, not the account's playerID.
    installationID = self getPlayerID();
    return accountPlayerID + ":" + installationID + ":" + self getIp();
}

_unlockSurvivedMapChange()
{
    rememberedIdentity = getCvar(self _unlockDvar());
    if(rememberedIdentity == "")
    {
        return false;
    }
    if(rememberedIdentity == self _connectionIdentity())
    {
        return true;
    }
    self _forgetUnlock();
    return false;
}

// Remember a code unlock for this connection, so it survives map changes.
_rememberUnlock()
{
    setCvar(self _unlockDvar(), self _connectionIdentity());
}

// Whether this connection unlocked with a code (not by the development list, which
// is never remembered) and still matches the connection that did.
_hasRememberedUnlock()
{
    rememberedIdentity = getCvar(self _unlockDvar());
    return rememberedIdentity != "" && rememberedIdentity == self _connectionIdentity();
}

_forgetUnlock()
{
    setCvar(self _unlockDvar(), "");
}

// ---------------------------------------------------------------------------
// Keeping an unlock across a reconnect
// ---------------------------------------------------------------------------

// When a player who unlocked with a code disconnects, the unlock is remembered for
// reconnectUnlockSeconds() in a server dvar per account: the disconnect time and
// the connection identity (account, installation, address). A reconnect from the
// same identity within that time is unlocked without the code, once the database
// confirms the account still has a usable code for that installation. A copied login token
// gives an attacker neither the installation nor the address, so the code still
// protects against it. A server restart clears all dvars, and nothing is shared
// with other servers. Reading the record always consumes it: it is used at most
// once, and a later disconnect writes a new one. Revoking codes and !admin lock
// clear it. At most one dvar exists per account that unlocked on this server.
_reconnectDvar(accountPlayerID)
{
    return "opencj_admin_reconnect_" + accountPlayerID;
}

// Called at login (and after map changes). Returns true when this connection
// matches the account's remembered unlock and it is recent enough.
_unlockSurvivedReconnect()
{
    accountPlayerID = self openCJ\login::getPlayerID();
    if(!isDefined(accountPlayerID) || int(accountPlayerID) <= 0)
    {
        return false;
    }
    reconnectDvar = _reconnectDvar(accountPlayerID);
    record = getCvar(reconnectDvar);
    if(record == "")
    {
        return false;
    }
    setCvar(reconnectDvar, "");

    // "<disconnect time in getRealTime() seconds> <connection identity>"
    recordParts = strTok(record, " ");
    if(recordParts.size != 2)
    {
        return false;
    }
    disconnectSeconds = int(recordParts[0]);
    rememberedIdentity = recordParts[1];
    secondsSinceDisconnect = getRealTime() - disconnectSeconds;
    // A clock that went backwards gives a negative age; do not trust that record.
    if(secondsSinceDisconnect < 0 || secondsSinceDisconnect > reconnectUnlockSeconds())
    {
        return false;
    }
    return rememberedIdentity == self _connectionIdentity();
}

// Unlock a reconnect that matched its record, but only while the account still has
// a code for this installation that is not locked out. Codes may have been revoked
// on another server that shares the database, which cannot clear this server's
// record. Permissions stay locked until the database answers.
_confirmReconnectUnlock(storedMask)
{
    self endon("disconnect");
    checkNumber = self.adminReconnectCheck;
    accountPlayerID = self openCJ\login::getPlayerID();
    installationID = openCJ\mySQL::escapeString(self getPlayerID());
    codeState = self _readCodeState(accountPlayerID, installationID);
    // A newer login, !admin lock or a revoke cancels the check; a code unlock or a
    // permission change while waiting makes it obsolete.
    checkIsCurrent = self.adminReconnectCheck == checkNumber;
    if(!checkIsCurrent || self isUnlocked() || self storedPermissions() != storedMask)
    {
        return;
    }
    codeIsUsable = isDefined(codeState) && codeState.exists && codeState.lockSeconds == 0;
    if(!codeIsUsable)
    {
        self sendLocalChatMessage("Your admin permissions are locked. Type !admin to unlock them.");
        return;
    }
    self.adminUnlocked = true;
    self _rememberUnlock();
    self openCJ\permissions::setPermissions(storedMask);
    printf("Admin unlock: player " + accountPlayerID + " unlocked again after a reconnect\n");
    self sendLocalChatMessage("Your admin permissions are unlocked again: you entered your " +
                              "code on this server recently. Type !admin lock to lock them.");
}

// Make a running _confirmReconnectUnlock ignore its answer.
_cancelReconnectCheck()
{
    if(!isDefined(self.adminReconnectCheck))
    {
        self.adminReconnectCheck = 0;
    }
    self.adminReconnectCheck++;
}

// Clear an account's reconnect record, for example after its codes were revoked.
forgetReconnectUnlock(accountPlayerID)
{
    setCvar(_reconnectDvar(accountPlayerID), "");
}

onPlayerDisconnect()
{
    if(getCodVersion() != 4)
    {
        return;
    }
    if(self isUnlocked() && self _hasRememberedUnlock())
    {
        accountPlayerID = self openCJ\login::getPlayerID();
        setCvar(_reconnectDvar(accountPlayerID),
                getRealTime() + " " + self _connectionIdentity());
    }
    self _forgetUnlock();
}

// ---------------------------------------------------------------------------
// Commands
// ---------------------------------------------------------------------------

// !admin opens the code window, !admin lock locks the caller again, !admin setup
// <player> issues a code and !admin revoke <player> removes a player's codes.
// Anything else may be a code typed into chat, which is refused without being
// shown or logged.
onAdminCommand(commandArguments)
{
    if(commandArguments.size == 0)
    {
        self openCodeWindow();
        return;
    }
    if(toLower(commandArguments[0]) == "lock")
    {
        if(commandArguments.size != 1)
        {
            self sendLocalChatMessage("Usage: !admin lock", true);
            return;
        }
        self _lockOwnPermissions();
        return;
    }
    if(toLower(commandArguments[0]) == "setup")
    {
        if(commandArguments.size != 2)
        {
            self sendLocalChatMessage("Usage: !admin setup <player>", true);
            return;
        }
        self thread _issueCode(commandArguments[1]);
        return;
    }
    if(toLower(commandArguments[0]) == "revoke")
    {
        if(commandArguments.size != 2)
        {
            self sendLocalChatMessage("Usage: !admin revoke <player>", true);
            return;
        }
        self thread _revokeCodes(commandArguments[1]);
        return;
    }
    self sendLocalChatMessage(
        "Never type an admin code in chat. Type !admin alone and enter the code in the window.",
        true);
}

openCodeWindow()
{
    if(!self openCJ\login::isLoggedIn())
    {
        self sendLocalChatMessage("Your account is still loading; try again shortly.", true);
        return;
    }
    if(self isUnlocked())
    {
        self sendLocalChatMessage("Your admin permissions are already unlocked.");
        return;
    }
    if(!self isLocked())
    {
        self sendLocalChatMessage("This account has no admin permissions.", true);
        return;
    }
    self setClientCvar("ocj_admin_status", "Enter the admin code an uber-admin gave you.");
    self closeMenu();
    self closeInGameMenu();
    self openMenu(level.adminUnlockMenu);
}

// !admin lock: give up this connection's unlock and the remembered reconnect unlock,
// for example before leaving a shared computer. The code stays valid.
_lockOwnPermissions()
{
    accountPlayerID = self openCJ\login::getPlayerID();
    if(isDefined(accountPlayerID) && int(accountPlayerID) > 0)
    {
        forgetReconnectUnlock(accountPlayerID);
    }
    self _cancelReconnectCheck();
    if(!self isUnlocked())
    {
        self sendLocalChatMessage("Your admin permissions are not unlocked.");
        return;
    }
    self.adminUnlocked = false;
    self _forgetUnlock();
    self openCJ\permissions::setPermissions(0);
    printf("Admin unlock: player " + accountPlayerID + " locked their permissions\n");
    self sendLocalChatMessage("Your admin permissions are locked. Type !admin to unlock " +
                              "them with your code.");
}

// Issue a new code for an online player. The database decides and generates; the
// code is shown to the issuing uber-admin only, who passes it on privately.
_issueCode(targetText)
{
    self endon("disconnect");
    if(!self openCJ\permissions::isUberAdmin())
    {
        self sendLocalChatMessage("Only an unlocked uber-admin can issue admin codes.", true);
        return;
    }
    target = self openCJ\moderation::resolveTarget(targetText);
    if(!isDefined(target))
    {
        return;
    }
    if(!isDefined(target.player))
    {
        self sendLocalChatMessage(
            "The player must be online, so the code matches their game installation.", true);
        return;
    }
    if(!self openCJ\moderation::beginRequest())
    {
        return;
    }
    actorPlayerID = self openCJ\login::getPlayerID();
    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "SELECT issueAdminCodeByAdmin(" + actorPlayerID + ", " + target.playerID + ")",
        "admin:" + target.playerID);
    self openCJ\moderation::endRequest();
    if(!hasResult(rows))
    {
        self sendLocalChatMessage("Could not issue a code; try again later.", true);
        return;
    }

    issuedCode = rows[0][0];
    if(!isCodeFormat(issuedCode))
    {
        self sendLocalChatMessage(_issueFailureText(int(issuedCode)), true);
        return;
    }
    printf("Admin unlock: player " + actorPlayerID + " issued a code for player " +
           target.playerID + "\n");
    self sendLocalChatMessage(
        "Admin code for " + target.displayName + ": ^3" + issuedCode + "^7. Give it to them " +
        "privately. It works only on their current game installation and replaces their " +
        "previous code for it.");
    // Look the target up again: they may have left while the database answered.
    onlineTarget = getPlayerByPlayerID(target.playerID);
    if(isDefined(onlineTarget) && onlineTarget != self)
    {
        onlineTarget sendLocalChatMessage(
            self.name + "^7 issued an admin code for you. Ask them for it privately, then " +
            "type !admin.");
    }
    self openCJ\moderation::reportAction("issued an admin code for", target.displayName, "", "");
}

// Remove every admin code of a player, online or not, for example when a code
// leaked or an admin left. Their permissions stay stored but cannot be unlocked
// until an uber-admin issues a new code; an online target is locked again at once.
_revokeCodes(targetText)
{
    self endon("disconnect");
    if(!self openCJ\permissions::isUberAdmin())
    {
        self sendLocalChatMessage("Only an unlocked uber-admin can revoke admin codes.", true);
        return;
    }
    target = self openCJ\moderation::resolveTarget(targetText);
    if(!isDefined(target) || !self openCJ\moderation::canModerate(target))
    {
        return;
    }
    if(!self openCJ\moderation::beginRequest())
    {
        return;
    }
    actorPlayerID = self openCJ\login::getPlayerID();
    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "SELECT revokeAdminCodesByAdmin(" + actorPlayerID + ", " + target.playerID + ")",
        "admin:" + target.playerID);
    self openCJ\moderation::endRequest();
    if(!hasResult(rows))
    {
        self sendLocalChatMessage("Could not revoke the codes; try again later.", true);
        return;
    }

    revokedCodeCount = int(rows[0][0]);
    if(revokedCodeCount < 0)
    {
        self sendLocalChatMessage(_revokeFailureText(revokedCodeCount), true);
        return;
    }
    printf("Admin unlock: player " + actorPlayerID + " revoked the codes of player " +
           target.playerID + "\n");
    // An offline target must not be unlocked by a reconnect either.
    forgetReconnectUnlock(target.playerID);
    // Look the target up again: they may have left while the database answered.
    onlineTarget = getPlayerByPlayerID(target.playerID);
    if(isDefined(onlineTarget))
    {
        onlineTarget _lockAgain();
    }
    if(revokedCodeCount == 0)
    {
        self sendLocalChatMessage(target.displayName + "^7 had no admin codes.");
        return;
    }
    self sendLocalChatMessage(
        "Revoked the admin codes of " + target.displayName + "^7. Their permissions stay " +
        "locked until a new code is issued with !admin setup.");
    self openCJ\moderation::reportAction("revoked the admin codes of", target.displayName, "", "");
}

// Take an online player's unlock away after their codes were revoked.
_lockAgain()
{
    wasUnlocked = self isUnlocked();
    self.adminUnlocked = false;
    self _cancelReconnectCheck();
    self _forgetUnlock();
    if(!wasUnlocked)
    {
        return;
    }
    self openCJ\permissions::setPermissions(0);
    self sendLocalChatMessage(
        "An uber-admin revoked your admin code. Your permissions are locked.", true);
}

// Translate revokeAdminCodesByAdmin's negative result codes (revokeAdminCodes, migration 033).
_revokeFailureText(resultCode)
{
    actorNotUber = -1;
    targetMissing = -4;
    targetIsActor = -6;

    if(resultCode == actorNotUber)
    {
        return "Only an uber-admin can revoke admin codes.";
    }
    if(resultCode == targetMissing)
    {
        return "No account has that playerID.";
    }
    if(resultCode == targetIsActor)
    {
        return "You cannot do that to yourself.";
    }
    return "Could not revoke the codes (code " + resultCode + ").";
}

// Translate issueAdminCodeByAdmin's negative result codes (issueAdminCode, migration 033).
_issueFailureText(resultCode)
{
    actorNotUber = -1;
    targetMissing = -4;
    targetHoldsNothing = -9;
    installationUnknown = -10;

    if(resultCode == actorNotUber)
    {
        return "Only an uber-admin can issue admin codes.";
    }
    if(resultCode == targetMissing)
    {
        return "No account has that playerID.";
    }
    if(resultCode == targetHoldsNothing)
    {
        return "That player holds no permissions. Grant them first with !permissions grant.";
    }
    if(resultCode == installationUnknown)
    {
        return "That player's game installation is not known yet; they must log in first.";
    }
    return "Could not issue a code (code " + resultCode + ").";
}

// ---------------------------------------------------------------------------
// Entering a code
// ---------------------------------------------------------------------------

// Called for every client command before it is treated as anything else. Returns
// true when the command was the text of the code window's field, which must not be
// handled, logged or forwarded as a command.
onPlayerCommand(args)
{
    if(getCodVersion() != 4)
    {
        return false;
    }
    command = args[0];
    isMenuResponse = command == "mr";

    // The code window announces the code with a menu response, then sends the
    // field's text as a command of its own (see opencj_admin.menu). The response
    // itself is an ordinary menu response and continues to its normal handling.
    if(isMenuResponse && isDefined(args[3]) && args[3] == "admin_code_follows")
    {
        self.adminCodeExpectedUntilMs = getTime() + codeWaitMs();
        return false;
    }
    if(!isDefined(self.adminCodeExpectedUntilMs))
    {
        return false;
    }
    textIsDue = getTime() <= self.adminCodeExpectedUntilMs;
    self.adminCodeExpectedUntilMs = undefined;
    // An empty field sends nothing. A menu response is never the field's text, and
    // neither is a command that arrives after the wait.
    if(!textIsDue || isMenuResponse)
    {
        return false;
    }

    // Whatever follows the announcement is what the player typed in the field. It
    // is never run as a command and always counts as an attempt, also when it
    // cannot be a code: every entry must get the same answer, and "say ..." typed
    // there must not become chat.
    enteredText = command;
    for(i = 1; i < args.size; i++)
    {
        enteredText += " " + args[i];
    }
    self thread _submitCode(enteredText);
    return true;
}

// Codes use characters that are hard to confuse and start with a digit, so the
// client can never mistake one for a console command or dvar name.
isCodeFormat(text)
{
    firstCharacters = "23456789";
    allowedCharacters = "abcdefghjkmnpqrstuvwxyz23456789";
    if(!isDefined(text) || text.size != codeLength() || !isSubStr(firstCharacters, text[0]))
    {
        return false;
    }
    for(i = 1; i < text.size; i++)
    {
        if(!isSubStr(allowedCharacters, text[i]))
        {
            return false;
        }
    }
    return true;
}

// Whether showing these words to other players could reveal an admin code: the
// sender holds permissions and one word is shaped like a code. Words end at anything
// that is not a letter or digit, so "code:7abc2def." is caught as well.
wouldRevealCode(words, firstWordIndex)
{
    if(getCodVersion() != 4)
    {
        return false;
    }
    heldPermissions = self storedPermissions();
    if(!isDefined(heldPermissions) || heldPermissions == 0)
    {
        return false;
    }
    wordCharacters = "abcdefghijklmnopqrstuvwxyz0123456789";
    for(i = firstWordIndex; i < words.size; i++)
    {
        text = toLower(words[i]);
        word = "";
        for(j = 0; j < text.size; j++)
        {
            if(isSubStr(wordCharacters, text[j]))
            {
                word += text[j];
                continue;
            }
            if(isCodeFormat(word))
            {
                return true;
            }
            word = "";
        }
        if(isCodeFormat(word))
        {
            return true;
        }
    }
    return false;
}

// The stored hash of a code: the same formula as issueAdminCode in migration 033.
codeHash(salt, code)
{
    return toLower(sha256(salt + ":" + code));
}

// Check the text entered in the code window with the database and unlock on
// success. Any text that is not the code counts as a wrong attempt, whatever it
// looks like; the window says what a code looks like. One check per player at a
// time, so a repeated submission cannot race the first one's result.
_submitCode(code)
{
    self endon("disconnect");
    // The window's field is cleared whatever the outcome.
    self setClientCvar("ui_ocj_admin_code", "");
    if(!self openCJ\login::isLoggedIn())
    {
        self _reportOutcome("Your account is still loading; try again shortly.", true);
        return;
    }
    if(self isUnlocked())
    {
        self _reportOutcome("Your admin permissions are already unlocked.", false);
        return;
    }
    if(!self isLocked())
    {
        self _reportOutcome("This account has no admin permissions.", true);
        return;
    }
    if(isDefined(self.adminUnlockBusy) && self.adminUnlockBusy)
    {
        return;
    }

    self.adminUnlockBusy = true;
    isUnlockedNow = self _checkCode(code);
    self.adminUnlockBusy = false;
    if(!isUnlockedNow)
    {
        return;
    }

    self.adminUnlocked = true;
    self _rememberUnlock();
    self openCJ\permissions::setPermissions(self.adminStoredPermissions);
    printf("Admin unlock: player " + self openCJ\login::getPlayerID() + " unlocked\n");
    self _reportOutcome("Admin permissions unlocked: " +
                        openCJ\permissions::describeMask(self.adminStoredPermissions) + ".",
                        false);
    self closeMenu();
    self closeInGameMenu();
}

// Ask the database whether the code is right. Returns true only for a confirmed
// match; every other outcome is reported to the player here.
_checkCode(code)
{
    accountPlayerID = self openCJ\login::getPlayerID();
    installationID = openCJ\mySQL::escapeString(self getPlayerID());

    codeState = self _readCodeState(accountPlayerID, installationID);
    if(!isDefined(codeState))
    {
        self _reportOutcome("Could not check the code; try again later.", true);
        return false;
    }
    if(!codeState.exists)
    {
        self _reportNoCode(accountPlayerID);
        return false;
    }
    if(codeState.lockSeconds > 0)
    {
        self _reportLockout(codeState.lockSeconds);
        return false;
    }

    rows = self openCJ\mySQL::mysqlAsyncWrite(
        "SELECT tryAdminUnlock(" + accountPlayerID + ", '" + installationID + "', '" +
        codeHash(codeState.salt, code) + "')",
        "admin:" + accountPlayerID);
    if(!hasResult(rows))
    {
        self _reportOutcome("Could not check the code; try again later.", true);
        return false;
    }

    // tryAdminUnlock's results.
    codeMatched = 1;
    codeWrong = 0;
    noCodeIssued = -1;
    unlockResult = int(rows[0][0]);
    if(unlockResult == codeMatched)
    {
        return true;
    }
    if(unlockResult == noCodeIssued)
    {
        self _reportNoCode(accountPlayerID);
        return false;
    }
    printf("Admin unlock: wrong or refused code for player " + accountPlayerID + "\n");
    // A wrong code may have started a lockout; say how long it lasts.
    codeState = self _readCodeState(accountPlayerID, installationID);
    if(isDefined(codeState) && codeState.exists && codeState.lockSeconds > 0)
    {
        self _reportLockout(codeState.lockSeconds);
        return false;
    }
    if(unlockResult == codeWrong)
    {
        self _reportOutcome("Wrong admin code.", true);
        return false;
    }
    self _reportOutcome("Too many wrong codes. Try again later.", true);
    return false;
}

// The salt and remaining lockout of this account's code for this installation.
// Returns undefined when the database did not answer.
_readCodeState(accountPlayerID, escapedInstallationID)
{
    rows = self openCJ\mySQL::mysqlAsyncRead(
        "SELECT salt," +
        " IF(lockedUntil > UTC_TIMESTAMP()," +
        " TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), lockedUntil) + 1, 0)" +
        " FROM adminCodes" +
        " WHERE playerID = " + accountPlayerID +
        " AND clientID = '" + escapedInstallationID + "'");
    if(!isDefined(rows))
    {
        return undefined;
    }
    codeState = spawnStruct();
    codeState.exists = rows.size > 0;
    if(codeState.exists)
    {
        codeState.salt = rows[0][0];
        codeState.lockSeconds = int(rows[0][1]);
    }
    return codeState;
}

_reportNoCode(accountPlayerID)
{
    printf("Admin unlock: no code for player " + accountPlayerID + " on this installation\n");
    self _reportOutcome(
        "No admin code exists for this account on this game installation. Ask an " +
        "uber-admin to run !admin setup for you.", true);
}

_reportLockout(lockSeconds)
{
    self _reportOutcome("Too many wrong codes. Try again in " +
                        openCJ\moderation::formatDuration(lockSeconds) + ".", true);
}

// Show an outcome in the code window and in the player's own chat.
_reportOutcome(text, isError)
{
    self setClientCvar("ocj_admin_status", text);
    self sendLocalChatMessage(text, isError);
}
