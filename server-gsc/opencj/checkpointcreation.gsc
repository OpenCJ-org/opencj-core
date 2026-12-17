#include openCJ\util;

// Grounded planar checkpoint routes, with alternatives and shared openings.
// A draft is private to the account/map/route. Publishing is a separate action.
onInit()
{
    if (getCodVersion() != 4)
    {
        return;
    }
    checkpointCommand = openCJ\commands_base::registerCommand(
        "cp", commandHelp("cp"), ::command, 0, undefined, "cpedit");
    openCJ\commands_base::addAlias(checkpointCommand, "checkpoint");
    openCJ\commands_base::registerCommand(
        "cpc", commandHelp("cpc"), ::creationCommand, 0, undefined, "cpedit");
}

isEditing()
{
    return isDefined(self.cpc) && !isDefined(level.openCJBuilderCanEdit);
}

// Editing needs the cpedit permission; account IDs do not grant access.
hasEditorAccess()
{
    return !isDefined(level.openCJBuilderCanEdit) && self openCJ\login::isLoggedIn() &&
           self openCJ\permissions::hasPermission("cpedit");
}

commandHelp(commandName)
{
    if (commandName == "cpc")
    {
        return "Manage checkpoint drafts. Usage: !cpc open <route> [#RRGGBB] | list | " +
               "save | close | check | dryrun | finalize | reset <route> | discard <route> | " +
               "rename <old> <new> | split <routes> | merge <routes>. " +
               "check lists problems and changes nothing: the open draft, or without one " +
               "every published route. dryrun plays the draft route unscored. " +
               "Checkpoint actions use !cp.";
    }
    return "Edit checkpoints. Usage: !cp select <number|next|prev|previous|last> | detect | " +
           "confirm | new | edit [number|last] | alternative | area [next|prev|previous] | " +
           "replace | delete [area|areas] | undo | discard | corner | height [units] | " +
           "finish | allow <ele|os|rpg> | bounce [last|clear] | link [name] | unlink | " +
           "ground | allowsave | teleport <number> | insert | postsert | presert. " +
           "Drafts: !cpc open <route>.";
}

// Command names are explicit: an unknown action can never become a route name.
commandNamespace(action)
{
    creationActions = strTok(
        "open list reset rename split merge save close test check dryrun finalize publish", " ");
    checkpointActions = strTok(
        "detect corner confirm alternative area undo finish allow bounce link unlink ground " +
        "allowsave height select edit new discard postsert presert insert replace delete teleport " +
        "deletearea previous prev next", " ");
    if (isInArray(action, creationActions))
    {
        return "cpc";
    }
    if (isInArray(action, checkpointActions))
    {
        return "cp";
    }
    return "";
}

commandSyntax(action, commandName)
{
    if (action == "discard" && isDefined(commandName) && commandName == "cpc")
    {
        return "!cpc discard <route>";
    }
    switch (action)
    {
    case "open":
        return "!cpc open <route> [#RRGGBB]";
    case "reset":
        return "!cpc reset <route>";
    case "rename":
        return "!cpc rename <old> <new>";
    case "split":
    case "merge":
        return "!cpc " + action + " <route1> <route2> [more routes]";
    case "select":
        return "!cp select <number|next|prev|previous|last>";
    case "edit":
        return "!cp edit [number|last]";
    case "height":
        return "!cp height [units]";
    case "area":
        return "!cp area [next|prev|previous]";
    case "delete":
        return "!cp delete [area|areas]";
    case "allow":
        return "!cp allow <ele|os|rpg>";
    case "bounce":
        return "!cp bounce [last|clear]";
    case "teleport":
        return "!cp teleport <number>";
    case "link":
        return "!cp link [name]";
    }
    return "!" + commandNamespace(action) + " " + action;
}

// Both registered commands retain the same access and operation lock. Validate
// arity here so excess arguments produce useful help instead of silent truncation.
editorCommandAction(commandArguments, commandName)
{
    if (isDefined(level.openCJBuilderCanEdit))
    {
        self sendLocalChatMessage("CPC is disabled on this jump workshop. Use !builder to edit the jump.", true);
        return undefined;
    }
    if (self openCJ\checkpointOperation::isBusy())
    {
        self sendLocalChatMessage("Checkpoint database work is still running; try again shortly.");
        return undefined;
    }
    if (!self hasEditorAccess())
    {
        self sendLocalChatMessage("Checkpoint editing requires the cpedit permission", true);
        return undefined;
    }
    if (commandArguments.size == 0 || toLower(commandArguments[0]) == "help")
    {
        self sendLocalChatMessage(commandHelp(commandName));
        return undefined;
    }
    action = toLower(commandArguments[0]);
    expectedNamespace = commandNamespace(action);
    // Discard is both a checkpoint action (!cp discard) and, with a route name,
    // the draft action that removes a whole draft (!cpc discard <route>).
    if (action == "discard" && commandName == "cpc")
    {
        expectedNamespace = "cpc";
    }
    if (expectedNamespace == "")
    {
        self sendLocalChatMessage("Unknown !" + commandName + " action. Use !" + commandName +
                                 " help; open a draft with !cpc open <route>.", true);
        return undefined;
    }
    if (expectedNamespace != commandName)
    {
        self sendLocalChatMessage("Use " + commandSyntax(action) + ".", true);
        return undefined;
    }
    minimumArguments = 1;
    maximumArguments = 1;
    if (action == "open")
    {
        minimumArguments = 2;
        maximumArguments = 3;
    }
    else if (action == "select" || action == "reset" ||
             (action == "discard" && commandName == "cpc"))
    {
        minimumArguments = 2;
        maximumArguments = 2;
    }
    else if (action == "rename")
    {
        minimumArguments = 3;
        maximumArguments = 3;
    }
    else if (action == "allow" || action == "teleport")
    {
        minimumArguments = 2;
        maximumArguments = 2;
    }
    else if (action == "split" || action == "merge")
    {
        minimumArguments = 3;
        maximumArguments = 17; // One action and up to 16 network route names.
    }
    else if (action == "edit" || action == "delete" || action == "height" || action == "area" ||
             action == "bounce" || action == "link")
    {
        maximumArguments = 2;
    }
    if (commandArguments.size < minimumArguments || commandArguments.size > maximumArguments)
    {
        self sendLocalChatMessage("Use " + commandSyntax(action, commandName) + ".", true);
        return undefined;
    }
    return action;
}

// !cpc owns the route draft's lifecycle and shared-section operations.
creationCommand(commandArguments)
{
    action = self editorCommandAction(commandArguments, "cpc");
    if (!isDefined(action))
    {
        return;
    }
    if (action == "open")
    {
        routeArguments = subArray(commandArguments, 1);
        routeArguments[0] = toLower(routeArguments[0]);
        self openRequestedRoute(routeArguments);
        return;
    }
    if (action == "list")
    {
        self thread openCJ\checkpointList::show();
        return;
    }
    if (action == "reset")
    {
        self thread openCJ\checkpointReset::reset(toLower(commandArguments[1]));
        return;
    }
    if (action == "discard")
    {
        self openCJ\checkpointDiscard::discard(toLower(commandArguments[1]));
        return;
    }
    // The old !cpc test meant the walk-through; it now has two clearer names.
    if (action == "test")
    {
        self sendLocalChatMessage("Use !cpc check to find problems, or !cpc dryrun to try " +
                                 "the draft route.");
        return;
    }
    if (action == "check" && !self isEditing())
    {
        self thread openCJ\checkpointRouteCheck::reportRoutes();
        return;
    }
    if (!self isEditing())
    {
        self sendLocalChatMessage("Open a draft first with !cpc open <route>.");
        return;
    }
    if (action == "rename")
    {
        self thread openCJ\checkpointNetwork::rename(toLower(commandArguments[1]),
                                                     toLower(commandArguments[2]));
        return;
    }
    if (action == "split" || action == "merge")
    {
        if (isDefined(self.cpc.insertAfter))
        {
            self sendLocalChatMessage("Confirm or discard the insertion first.");
            return;
        }
        for (i = 1; i < commandArguments.size; i++)
        {
            commandArguments[i] = toLower(commandArguments[i]);
        }
        if (action == "split")
        {
            self openCJ\checkpointNetwork::split(commandArguments);
        }
        else
        {
            self openCJ\checkpointNetwork::merge(commandArguments);
        }
        return;
    }
    self _action(action);
}

// !cp changes checkpoints within the open draft; it never opens or closes one.
command(commandArguments)
{
    action = self editorCommandAction(commandArguments, "cp");
    if (!isDefined(action))
    {
        return;
    }
    if (!self isEditing())
    {
        self sendLocalChatMessage("Open a draft first with !cpc open <route>.");
        return;
    }
    if (isDefined(self.cpc.insertAfter) && (action == "edit" || action == "select"))
    {
        self sendLocalChatMessage("Confirm or discard the insertion first.");
        return;
    }
    if (action == "edit" || action == "select")
    {
        self selectCommand(commandArguments, action);
        return;
    }
    if (action == "delete" && commandArguments.size == 2)
    {
        areaScope = toLower(commandArguments[1]);
        if (areaScope == "area")
        {
            action = "deletearea";
        }
        else if (areaScope == "areas")
        {
            action = "deleteareas";
        }
        else
        {
            self sendLocalChatMessage("Use !cp delete area, !cp delete areas, or !cp delete for the whole checkpoint.");
            return;
        }
    }
    if (action == "height" && commandArguments.size == 2)
    {
        if (!isValidFloat(commandArguments[1]))
        {
            self sendLocalChatMessage("Use !cp height to toggle editing, or !cp height <units>");
            return;
        }
        self.cpc.heightRequestValue = float(commandArguments[1]);
        action = "heightset";
    }
    areaDirection = undefined;
    if (action == "area" && commandArguments.size == 2)
    {
        areaDirection = toLower(commandArguments[1]);
        if (areaDirection != "next" && areaDirection != "prev" && areaDirection != "previous")
        {
            self sendLocalChatMessage("Use " + commandSyntax(action) + ".", true);
            return;
        }
    }
    if (action == "allow")
    {
        action = allowanceAction(toLower(commandArguments[1]));
        if (!isDefined(action))
        {
            self sendLocalChatMessage("Use " + commandSyntax("allow") + ".", true);
            return;
        }
    }
    if (action == "bounce")
    {
        action = bounceAction(commandArguments);
        if (!isDefined(action))
        {
            self sendLocalChatMessage("Use " + commandSyntax("bounce") + ".", true);
            return;
        }
    }
    if (action == "teleport")
    {
        self teleportCommand(commandArguments[1]);
        return;
    }
    if (action == "link" && commandArguments.size == 2)
    {
        // Read by linkTrigger and cleared after this action, so a refused action
        // never leaves the name behind for a later bare !cp link.
        self.cpc.linkRequestName = commandArguments[1];
    }
    if (action == "prev")
    {
        action = "previous";
    }
    self _action(action, areaDirection);
    if (isDefined(self.cpc))
    {
        self.cpc.linkRequestName = undefined;
    }
}

// The editor action for !cp bounce [last|clear]; undefined for an unknown word.
// Bounce spots belong to the checkpoint the bounce leads to, like allowances.
bounceAction(commandArguments)
{
    if (commandArguments.size == 1)
    {
        return "bounce";
    }
    switch (toLower(commandArguments[1]))
    {
    case "last":
        return "bouncelast";
    case "clear":
        return "bounceclear";
    }
    return undefined;
}

// The editor action that toggles the named allowance; undefined for an unknown name.
// Allowances have no keypad keys, so a stray key press cannot change one.
allowanceAction(allowanceName)
{
    switch (allowanceName)
    {
    case "ele":
        return "ele";
    case "os":
    case "oldschool":
        return "oldschool";
    case "rpg":
    case "doublerpg":
        return "double";
    }
    return undefined;
}

// !cp teleport <number>: go to a confirmed checkpoint to inspect it, and select it where
// the editor allows a selection change. The move happens in the next game frame.
teleportCommand(numberText)
{
    if (!isValidInt(numberText))
    {
        self sendLocalChatMessage("Use " + commandSyntax("teleport") + ".", true);
        return;
    }
    checkpointNumber = int(numberText);
    if (checkpointNumber < 1 || checkpointNumber > self.cpc.rows.size)
    {
        self sendLocalChatMessage("Choose a confirmed checkpoint, 1-" + self.cpc.rows.size + ".",
                                  true);
        return;
    }
    checkpoint = self getConfirmed(checkpointNumber - 1);
    if (!isDefined(checkpoint))
    {
        self sendLocalChatMessage("Checkpoint " + checkpointNumber + " cannot be read.", true);
        return;
    }
    points = openCJ\checkpointMoving::points(checkpoint);
    if (openCJ\checkpointArea::validate(points) != "")
    {
        self sendLocalChatMessage("Checkpoint " + checkpointNumber + " has no usable area.", true);
        return;
    }
    // A client command runs between game frames, where moving the player is unsafe;
    // processTravelRequests applies this from the editor's game-frame update (R15) and
    // keeps the view angles the player has then.
    self.cpc.restoreOrigin = standingOrigin(checkpoint, points);
    self.cpc.restoreAngles = undefined;
    self sendLocalChatMessage("Teleporting to checkpoint " + checkpointNumber);

    canSelect = !self.cpc.testing && !isDefined(self.cpc.insertAfter) &&
                !openCJ\checkpointNetwork::pendingEdit(self.cpc);
    if (canSelect)
    {
        selectArguments = [];
        selectArguments[0] = "select";
        selectArguments[1] = "" + checkpointNumber;
        self selectRequestedCheckpoint(selectArguments);
    }
}

// Keep spatial Edit, explicit selection and directional selection on one path.
selectCommand(commandArguments, action)
{
    if (self.cpc.testing)
    {
        self sendLocalChatMessage("Leave the dry run with !cpc dryrun before editing.");
        return;
    }
    if (action == "edit" && commandArguments.size == 1)
    {
        checkpointIndex = self checkpointAt(self.cpc.rows, self.origin, self isOnGround());
        if (checkpointIndex < 0)
        {
            message = "No checkpoint in the current draft at your position.";
            if (checkpointIndex == -2)
            {
                message = "Multiple checkpoints overlap here; use !cp edit <number> to select one.";
            }
            self sendLocalChatMessage(message);
            return;
        }
        if (openCJ\checkpointNetwork::pendingEdit(self.cpc))
        {
            if (checkpointIndex != self.cpc.selected)
            {
                self sendLocalChatMessage(
                    "Confirm/apply your current selection first, or Undo/Discard it before editing another checkpoint.");
            }
            return;
        }
        commandArguments[1] = "" + (checkpointIndex + 1);
    }
    selector = toLower(commandArguments[1]);
    if (!isValidInt(selector) && selector != "last" && selector != "next" &&
        selector != "prev" && selector != "previous")
    {
        self sendLocalChatMessage("Use " + commandSyntax(action) + ".", true);
        return;
    }
    commandArguments[1] = selector;
    self selectRequestedCheckpoint(commandArguments);
}

// Detection warns without selecting, overwriting or blocking intentional edits.
// Only this player's draft and public gameplay checkpoints are inspected.
detectedCheckpointWarning(points)
{
    for (i = 0; i < self.cpc.rows.size; i++)
    {
        // Editing/appending alternatives to this logical checkpoint is allowed.
        if (i == self.cpc.selected)
        {
            continue;
        }
        checkpoint = _decode(self.cpc.rows[i]);
        if (!isDefined(checkpoint))
        {
            continue;
        }
        overlapsDraft =
            openCJ\checkpointNetwork::areaOverlap(self.cpc.draft, checkpoint, checkpoint.points);
        for (j = 0; !overlapsDraft && j < checkpoint.alternatives.size; j++)
        {
            overlapsDraft = openCJ\checkpointNetwork::areaOverlap(self.cpc.draft, checkpoint,
                                                                  checkpoint.alternatives[j]);
        }
        if (overlapsDraft)
        {
            return "Checkpoint #" + (i + 1) + " already exists here in " + self.cpc.route +
                   ". Use !cp edit " + (i + 1) + " to edit it.";
        }
    }
    if (isDefined(level.checkpoints_checkpoints))
    {
        for (i = 0; i < level.checkpoints_checkpoints.size; i++)
        {
            checkpoint = level.checkpoints_checkpoints[i];
            if (!isDefined(checkpoint.area) ||
               !openCJ\checkpointNetwork::areaOverlap(self.cpc.draft, checkpoint, checkpoint.area))
            {
                continue;
            }
            routeLabel = "";
            if (isDefined(checkpoint.routeInfo))
            {
                routeLabel = " (" + checkpoint.routeInfo.name + ")";
            }
            return "Published checkpoint #" + checkpoint.id + routeLabel + " already exists here.";
        }
    }
    return "";
}

// Alternatives belong to one checkpoint; distinct overlapping checkpoints are ambiguous.
checkpointAt(rows, origin, grounded)
{
    matchingIndex = -1;
    for (i = 0; i < rows.size; i++)
    {
        checkpoint = _decode(rows[i]);
        if (!isDefined(checkpoint) || !self contains(checkpoint, origin, grounded))
        {
            continue;
        }
        if (matchingIndex >= 0)
        {
            return -2;
        }
        matchingIndex = i;
    }
    return matchingIndex;
}

_validName(routeName)
{
    maxRouteNameLength = 20;
    if (routeName.size < 1 || routeName.size > maxRouteNameLength)
    {
        return false;
    }
    for (i = 0; i < routeName.size; i++)
    {
        if (!isSubStr("abcdefghijklmnopqrstuvwxyz0123456789_+", routeName[i]))
        {
            return false;
        }
    }
    return true;
}

defaultRouteColor(routeName)
{
    switch (toLower(routeName))
    {
    case "easy":
        return "#00ff00";
    case "inter":
        return "#ffff00";
    case "inter+":
        return "#ff8800";
    case "hard":
        return "#ff7777";
    case "hard+":
        return "#aa0000";
    case "adv":
    case "advanced":
        return "#aa55ff";
    case "adv+":
    case "advanced+":
        return "#ff77cc";
    }
    return "#00ccff";
}

routeRGB(routeHex)
{
    if (routeHex.size != 7 || routeHex[0] != "#")
    {
        return undefined;
    }
    routeHex = toLower(routeHex);
    digits = "0123456789abcdef";
    channels = [];
    maxColorChannel = 255.0;
    for (i = 0; i < 3; i++)
    {
        value = 0;
        for (j = 0; j < 2; j++)
        {
            for (n = 0; n < 16 && digits[n] != routeHex[1 + i * 2 + j]; n++)
            {
            }
            if (n == 16)
            {
                return undefined;
            }
            value = value * 16 + n;
        }
        channels[i] = value / maxColorChannel;
    }
    return (channels[0], channels[1], channels[2]);
}

_empty()
{
    checkpoint = spawnStruct();
    checkpoint.points = [];
    checkpoint.alternatives = [];
    checkpoint.finish = false;
    checkpoint.double = false;
    checkpoint.onGround = true;
    checkpoint.allowSave = true;
    checkpoint.allowEle = false;
    checkpoint.allowOldSchool = false;
    checkpoint.heightAbove = 0;
    checkpoint.bounceSpots = [];
    return checkpoint;
}

// Keep older compact encodings when newer properties have their default values.
_encode(checkpoint)
{
    encodedCheckpoint = int(checkpoint.finish) + ":" + int(checkpoint.double) + ":p" +
                        openCJ\checkpointArea::encode(checkpoint.points);
    for (i = 0; i < checkpoint.alternatives.size; i++)
    {
        encodedCheckpoint += "|p" + openCJ\checkpointArea::encode(checkpoint.alternatives[i]);
    }
    // Bounce spots follow the areas as "b" entries; rows without spots are unchanged.
    if (isDefined(checkpoint.bounceSpots))
    {
        for (i = 0; i < checkpoint.bounceSpots.size; i++)
        {
            encodedCheckpoint +=
                "|b" + openCJ\checkpointBounce::encodeSpot(checkpoint.bounceSpots[i]);
        }
    }
    // Old school is the newest field, so it also writes the platform and height before it.
    if (checkpoint.heightAbove > 0 || checkpoint.allowOldSchool)
    {
        platformReference = "-";
        if (openCJ\checkpointMoving::hasEntityLink(checkpoint))
        {
            platformReference = checkpoint.platformRef;
        }
        encodedCheckpoint += ":" + int(checkpoint.onGround) + ":" + int(checkpoint.allowSave) +
                             ":" + int(checkpoint.allowEle) + ":" + platformReference + ":" +
                             floatToPreciseString(checkpoint.heightAbove);
        if (checkpoint.allowOldSchool)
        {
            encodedCheckpoint += ":1";
        }
        return encodedCheckpoint;
    }
    if (openCJ\checkpointMoving::hasEntityLink(checkpoint))
    {
        encodedCheckpoint += ":" + int(checkpoint.onGround) + ":" + int(checkpoint.allowSave) +
                             ":" + int(checkpoint.allowEle) + ":" + checkpoint.platformRef;
    }
    else if (checkpoint.allowEle)
    {
        encodedCheckpoint +=
            ":" + int(checkpoint.onGround) + ":" + int(checkpoint.allowSave) + ":1";
    }
    else if (!checkpoint.allowSave)
    {
        encodedCheckpoint += ":" + int(checkpoint.onGround) + ":0";
    }
    else if (!checkpoint.onGround)
    {
        encodedCheckpoint += ":0";
    }
    return encodedCheckpoint;
}

// Read the supported checkpoint encodings, rejecting invalid flags, geometry and references.
_decode(row)
{
    fields = strTok(row, ":");
    if ((fields.size < 3 || fields.size > 9) || (fields[0] != "0" && fields[0] != "1") ||
       (fields[1] != "0" && fields[1] != "1"))
    {
        return undefined;
    }
    if (fields[2][0] != "p")
    {
        return undefined;
    }
    checkpoint = _empty();
    checkpoint.finish = int(fields[0]);
    checkpoint.double = int(fields[1]);
    if (fields.size >= 4)
    {
        if (fields[3] != "0" && fields[3] != "1")
        {
            return undefined;
        }
        checkpoint.onGround = int(fields[3]);
    }
    if (fields.size >= 5)
    {
        if (fields[4] != "0" && fields[4] != "1")
        {
            return undefined;
        }
        checkpoint.allowSave = int(fields[4]);
    }
    if (fields.size >= 6)
    {
        if (fields[5] != "0" && fields[5] != "1")
        {
            return undefined;
        }
        checkpoint.allowEle = int(fields[5]);
    }
    if (fields.size >= 8)
    {
        if (!isValidFloat(fields[7]))
        {
            return undefined;
        }
        checkpoint.heightAbove = float(fields[7]);
        if (!openCJ\checkpointHeight::valid(checkpoint.heightAbove))
        {
            return undefined;
        }
    }
    if (fields.size == 9)
    {
        if (fields[8] != "0" && fields[8] != "1")
        {
            return undefined;
        }
        checkpoint.allowOldSchool = int(fields[8]);
    }
    if (fields.size == 7 || (fields.size >= 8 && fields[6] != "-"))
    {
        // One kind prefix plus at most 100 targetname characters, matching the writer.
        maxPlatformReferenceLength = 101;
        if (fields[6].size < 2 || fields[6].size > maxPlatformReferenceLength ||
           (fields[6][0] != "b" && fields[6][0] != "n"))
        {
            return undefined;
        }
        checkpoint.platformRef = fields[6];
    }
    encodedEntries = strTok(fields[2], "|");
    encodedAreas = [];
    for (i = 0; i < encodedEntries.size; i++)
    {
        if (encodedEntries[i][0] != "b")
        {
            encodedAreas[encodedAreas.size] = encodedEntries[i];
            continue;
        }
        if (checkpoint.bounceSpots.size >= openCJ\checkpointBounce::maxSpots())
        {
            return undefined;
        }
        spot = openCJ\checkpointBounce::decodeSpot(getSubStr(encodedEntries[i], 1));
        if (!isDefined(spot))
        {
            return undefined;
        }
        checkpoint.bounceSpots[checkpoint.bounceSpots.size] = spot;
    }
    maxAreasPerCheckpoint = 8;
    if (encodedAreas.size > maxAreasPerCheckpoint)
    {
        return undefined;
    }
    if (openCJ\checkpointMoving::hasEntityLink(checkpoint) && encodedAreas.size != 1)
    {
        return undefined;
    }
    checkpoint.points = openCJ\checkpointArea::decode(getSubStr(encodedAreas[0], 1));
    if (!isDefined(checkpoint.points))
    {
        return undefined;
    }
    for (i = 1; i < encodedAreas.size; i++)
    {
        if (encodedAreas[i][0] != "p")
        {
            return undefined;
        }
        points = openCJ\checkpointArea::decode(getSubStr(encodedAreas[i], 1));
        if (!isDefined(points) || openCJ\checkpointArea::validate(points) != "")
        {
            return undefined;
        }
        checkpoint.alternatives[checkpoint.alternatives.size] = points;
    }
    return checkpoint;
}

// The active area and its alternatives share requirements and one progress step.
contains(checkpoint, origin, grounded)
{
    if (openCJ\checkpointMoving::isMoving(checkpoint))
    {
        if (!isDefined(self) || !isPlayer(self))
        {
            return false;
        }
        return self openCJ\checkpointMoving::touches(checkpoint, grounded, self getGroundEntity());
    }
    if (openCJ\checkpointArea::touchesPlayer(checkpoint.points, origin, grounded,
                                            checkpoint.onGround, checkpoint.heightAbove))
    {
        return true;
    }
    for (i = 0; i < checkpoint.alternatives.size; i++)
    {
        if (openCJ\checkpointArea::touchesPlayer(checkpoint.alternatives[i], origin, grounded,
                                                checkpoint.onGround, checkpoint.heightAbove))
        {
            return true;
        }
    }
    return false;
}

_addAlternative()
{
    selected = self.cpc.selected;
    checkpoint = self.cpc.draft;
    if (selected == self.cpc.rows.size && checkpoint.points.size == 0 &&
       checkpoint.alternatives.size == 0 && self.cpc.rows.size > 0)
    {
        selected--;
        checkpoint = _decode(self.cpc.rows[selected]);
    }
    if (openCJ\checkpointMoving::isMoving(checkpoint))
    {
        self.cpc.status = "This checkpoint already covers the whole moving platform";
        return false;
    }
    if (openCJ\checkpointMoving::isTriggerLink(checkpoint))
    {
        self.cpc.status = "This checkpoint is linked to a trigger; !cp unlink before adding areas";
        return false;
    }
    // Validate before reopening a confirmed area. A rejected add must never
    // turn the following Detect into an edit of the previous platform.
    maxAreasPerCheckpoint = 8;
    if (openCJ\checkpointArea::validate(checkpoint.points) != "" ||
       checkpoint.alternatives.size >= maxAreasPerCheckpoint - 1)
    {
        self.cpc.alternativeBlocked = true;
        self.cpc.status =
            "Cannot add area: confirm a valid selection first; maximum 8 areas. Use Undo or New";
        return false;
    }
    self.cpc.alternativeBlocked = undefined;
    self.cpc.selected = selected;
    self.cpc.draft = checkpoint;
    checkpoint.alternatives[checkpoint.alternatives.size] = checkpoint.points;
    checkpoint.points = [];
    self.cpc.status =
        "Adding area " + (checkpoint.alternatives.size + 1) + " to checkpoint " + (selected + 1);
    return true;
}

// Restore a private draft, prepare editor UI and suspend normal run scoring.
_start(routeName, routeHex)
{
    // Network/recovery paths can open a draft directly, outside the chat command.
    if (isDefined(level.openCJBuilderCanEdit))
    {
        return;
    }
    self openCJ\mapBoost::cancel();
    routeName = self openCJ\checkpointNetwork::resolve(routeName);
    if (!isDefined(routeName))
    {
        self sendLocalChatMessage(
            "Network draft files exist but cannot be read; preserved for recovery.", true);
        return;
    }
    self openCJ\historySave::cancelPendingPage();
    self notify("cpc_started");
    // Drafts may link triggers, and a dry run learns which triggers move players.
    openCJ\checkpointTrigger::listenToAllTriggers();
    self.cpc = spawnStruct();
    // Spectators following this editor; refreshed before every redraw.
    self.cpc.viewers = [];
    self.cpc.route = routeName;
    self.cpc.rows = [];
    self.cpc.draft = _empty();
    self.cpc.selected = 0;
    self.cpc.revision = 0;
    self.cpc.history = [];
    self.cpc.testing = false;
    self.cpc.status = "";
    self.cpc.path = "checkpoints/drafts/" + self openCJ\login::getPlayerID() + "_" +
                    getCvar("mapname") + "_" + routeName;
    if (!self restoreDraftSnapshots(routeName))
    {
        return;
    }
    if (!isDefined(routeHex))
    {
        routeHex = self.cpc.routeHex;
    }
    if (!isDefined(routeHex) && isDefined(level.checkpointRoutes) &&
       isDefined(level.checkpointRoutes[routeName]))
    {
        routeHex = level.checkpointRoutes[routeName].hex;
    }
    if (!isDefined(routeHex))
    {
        routeHex = defaultRouteColor(routeName);
    }
    if (isDefined(self.cpc.sharedRoute) && !isDefined(self.cpc.sharedHex))
    {
        self.cpc.sharedHex = defaultRouteColor(self.cpc.sharedRoute);
    }
    self.cpc.routeHex = routeHex;
    self.cpc.routeColor = routeRGB(routeHex);
    self openCJ\checkpointNetwork::opened();
    self createEditorHuds();
    self initializeTravelHistory();
    self openCJ\buttonPress::resetButtons();
    if (self openCJ\playerRuns::hasRunID())
    {
        self openCJ\playerRuns::stopRun(false);
    }
    self openCJ\huds\hudRunInfo::onRunStopped();
    self openCJ\huds\hudSpeedometer::_hideSpeedometer();
    self openCJ\huds\hudProgressBar::onRunStopped();
    self openCJ\jumpStats::clearPanel();
    // The mod's existing client-command menu applies these without a local cfg.
    // Allowances have no keys (accidental presses changed them); the unbinds remove the
    // keys earlier versions bound, which would otherwise stay in the player's config.
    self execClientCmd(
        "bind KP_INS say !cp detect; bind KP_5 say !cp detect; " +
        "bind KP_ENTER say !cp confirm; bind KP_PLUS say !cp corner; bind KP_MINUS say !cp undo; " +
        "unbind KP_UPARROW; unbind KP_END; bind KP_PGUP say !cp finish; " +
        "bind KP_DOWNARROW say !cp ground; bind KP_PGDN say !cp allowsave; " +
        "bind KP_LEFTARROW say !cp select prev; bind KP_RIGHTARROW say !cp select next; " +
        "bind KP_DEL say !cp discard; bind KP_HOME say !cp height; bind KP_SLASH say !cp " +
        "alternative; bind KP_STAR say !cp area");
    self thread _selectionLoop();
    self thread _loop();
}

// Restore the newest complete snapshot; never replace files that failed validation.
restoreDraftSnapshots(routeName)
{
    snapshotA = _read(self.cpc.path + ".a", routeName);
    snapshotB = _read(self.cpc.path + ".b", routeName);
    if (!isDefined(snapshotA) && !isDefined(snapshotB) &&
       (FS_TestFile(self.cpc.path + ".a") || FS_TestFile(self.cpc.path + ".b")))
    {
        self iprintln(
            "Draft files exist but neither is valid. They have been preserved for recovery");
        self.cpc = undefined;
        return false;
    }
    latestSnapshot = snapshotA;
    if (isDefined(snapshotB) && (!isDefined(snapshotA) || snapshotB.revision > snapshotA.revision))
    {
        latestSnapshot = snapshotB;
    }
    if (isDefined(latestSnapshot))
    {
        self.cpc.sharedRoute = latestSnapshot.sharedRoute;
        self.cpc.sharedHex = latestSnapshot.sharedHex;
        self.cpc.sharedCount = latestSnapshot.sharedCount;
        self.cpc.rows = latestSnapshot.rows;
        self.cpc.draft = latestSnapshot.draft;
        self.cpc.selected = latestSnapshot.selected;
        self.cpc.insertAfter = latestSnapshot.insertAfter;
        self.cpc.editExisting = latestSnapshot.editExisting;
        self.cpc.revision = latestSnapshot.revision;
        self sendLocalChatMessage("Restored " + routeName + " draft (" + latestSnapshot.rows.size +
                                  " confirmed checkpoints)");
        self.cpc.savedPosition = latestSnapshot.savedPosition;
        self.cpc.restoreOrigin = restoreOrigin(latestSnapshot);
        if (isDefined(latestSnapshot.savedPosition))
        {
            self.cpc.restoreOrigin = latestSnapshot.savedPosition.origin;
            self.cpc.restoreAngles = latestSnapshot.savedPosition.angles;
        }
    }
    if (isDefined(latestSnapshot))
    {
        self.cpc.routeHex = latestSnapshot.routeHex;
        self prepareRestoredSelection();
    }
    return true;
}

// Reopening preserves pending edits, but the previous session's undo stack is
// gone. Seed one undo to the confirmed selection so the recovery warning offers
// a real choice without silently applying or discarding the recovered work.
prepareRestoredSelection()
{
    if (!self hasPendingSelectionChanges())
    {
        return;
    }
    self _remember();
    undoSnapshot = self.cpc.history[self.cpc.history.size - 1];
    undoSnapshot.insertAfter = undefined;
    undoSnapshot.editExisting = undefined;
    if (isDefined(self.cpc.insertAfter))
    {
        undoSnapshot.selected = int(max(0, self.cpc.insertAfter));
    }
    if (undoSnapshot.selected < self.cpc.rows.size)
    {
        undoSnapshot.draft = self.cpc.rows[undoSnapshot.selected];
    }
    else
    {
        undoSnapshot.draft = _encode(_empty());
    }
    self.cpc.status = "Restored unconfirmed edits from a previous session; Num Enter applies, Num - undoes";
    self sendLocalChatMessage("Checkpoint " + (self.cpc.selected + 1) + ": " + self.cpc.status, true);
}

// Use three server HUD slots; the properties column belongs to the client menu.
createEditorHuds()
{
    self.cpc.huds = [];
    panelNames = strTok("checkpoint actions route", " ");
    for (i = 0; i < panelNames.size; i++)
    {
        panelName = panelNames[i];
        self.cpc.huds[panelName] = newClientHudElem(self);
        self.cpc.huds[panelName].lastText = "";
        configureHud(self.cpc.huds[panelName]);
    }
    // Two compact columns: headers share the top row, body starts below them.
    self.cpc.huds["checkpoint"].x = 282;
    self.cpc.huds["checkpoint"].font = "objective";
    self.cpc.huds["checkpoint"].color = (0.75, 0.85, 1);
    self.cpc.huds["actions"].y = 30;
    self.cpc.huds["route"].fontScale = 1.4;
    self.cpc.huds["route"].color = self.cpc.routeColor;
    self setClientCvar("developer", 1);
}

// Resume manual editor travel history without overwriting its saved position on entry.
initializeTravelHistory()
{
    self.cpc.positions = [];
    if (isDefined(self.cpcTravelPositions))
    {
        self.cpc.positions = self.cpcTravelPositions;
    }
    self.cpc.travelIndex = 0;
    // Entering the editor must not replace a manual save with the spawn position.
    if (!isDefined(self.cpc.restoreOrigin) && self.cpc.positions.size == 0)
    {
        savedPosition = spawnStruct();
        savedPosition.origin = self.origin;
        savedPosition.angles = self getPlayerAngles();
        self rememberPosition(savedPosition);
    }
}

restoreOrigin(draft)
{
    checkpoint = draft.draft;
    points = openCJ\checkpointMoving::points(checkpoint);
    if (openCJ\checkpointArea::validate(points) != "" && draft.draft.alternatives.size > 0)
    {
        points = draft.draft.alternatives[draft.draft.alternatives.size - 1];
    }
    if (openCJ\checkpointArea::validate(points) != "" && draft.rows.size > 0)
    {
        checkpointIndex = draft.selected;
        if (checkpointIndex >= draft.rows.size)
        {
            checkpointIndex = draft.rows.size - 1;
        }
        checkpoint = _decode(draft.rows[checkpointIndex]);
        points = openCJ\checkpointMoving::points(checkpoint);
    }
    if (openCJ\checkpointArea::validate(points) != "")
    {
        return undefined;
    }
    return standingOrigin(checkpoint, points);
}

// Where a player can stand on one of a checkpoint's areas: its center, on the surface.
standingOrigin(checkpoint, points)
{
    // _center adds 12 for labels; leave two units above the capsule support height.
    extraHeight = openCJ\checkpointHeight::above(checkpoint);
    if (extraHeight > 0)
    {
        extraHeight += 4;
    } // Resume above a curved surface, not inside its base plane.
    return _center(points) +
           (0, 0, openCJ\checkpointArea::supportOffset(points) - 10 + extraHeight);
}

configureHud(hudElement)
{
    // The current pool is already close to its 31-element snapshot limit.
    hudElement.archived = true;
    hudElement.x = 124;
    hudElement.y = 6;
    hudElement.font = "default";
    hudElement.sort = 1;
    hudElement.alignX = "left";
    hudElement.alignY = "top";
    hudElement.horzAlign = "left";
    hudElement.vertAlign = "top";
    hudElement.fontScale = 1.4;
    hudElement.foreground = true;
    hudElement.hideWhenInMenu = true;
    hudElement.alpha = 1;
}

// Spectating suspends the editor without closing its draft or selection.
// During a database operation self.cpc may be another draft; _loop suspends afterwards.
onSpawnSpectator()
{
    if (!self isEditing() || isDefined(self.cpc.suspended) ||
        self openCJ\checkpointOperation::isBusy())
    {
        return;
    }
    self.cpc.suspended = true;
    self.cpc.restoreOrigin = undefined;
    self.cpc.restoreAngles = undefined;
    self openCJ\buttonPress::resetButtons();
    keys = getArrayKeys(self.cpc.huds);
    for (i = 0; i < keys.size; i++)
    {
        self.cpc.huds[keys[i]].alpha = 0;
    }
    self setClientCvar("opencj_cpc_properties", "");
    self setClientCvar("opencj_cpc_panel_height", 0);
    self _stopEditorViewers();
    self saveEditorDraft();
}

onSpawnPlayer()
{
    // A player who starts playing no longer follows an editor.
    self stopViewingEditor();
    // During a database operation self.cpc may be another draft; _loop resumes afterwards.
    if (!self isEditing() || self openCJ\checkpointOperation::isBusy())
    {
        return;
    }
    self _resume();
}

// Show the suspended editor again for a player who is playing.
_resume()
{
    if (!self isEditing())
    {
        return;
    }
    self.cpc.suspended = undefined;
    // Normal spawning must not replay a pending draft-restoration teleport.
    self.cpc.restoreOrigin = undefined;
    self.cpc.restoreAngles = undefined;
    keys = getArrayKeys(self.cpc.huds);
    for (i = 0; i < keys.size; i++)
    {
        self.cpc.huds[keys[i]].alpha = 1;
    }
    self.cpc.propertiesText = undefined;
    self.cpc.panelHeight = undefined;
    self openCJ\huds\hudRunInfo::onRunStopped();
    self openCJ\huds\hudStatistics::onRunStopped();
    self openCJ\huds\hudSpeedometer::_hideSpeedometer();
    self openCJ\showRecords::onRunStopped();
}

// Keep scoring disabled while editing and refresh previews at a bounded rate.
_loop()
{
    self endon("disconnect");
    self endon("cpc_stopped");
    redrawIntervalMs = 500;
    updateIntervalSeconds = 0.05;
    nextDraw = 0;
    while (self isEditing())
    {
        // Publishers may point self.cpc at another draft while they wait for SQL.
        if (self openCJ\checkpointOperation::isBusy())
        {
            wait updateIntervalSeconds;
            continue;
        }
        if (self.sessionState != "playing")
        {
            self onSpawnSpectator();
            nextDraw = 0;
            wait updateIntervalSeconds;
            continue;
        }
        // The player spawned while a database operation held the editor.
        if (isDefined(self.cpc.suspended))
        {
            self _resume();
        }
        // Starting/loading a run must not resume scoring while editing.
        if (self openCJ\playerRuns::hasRunID())
        {
            self openCJ\playerRuns::stopRun(false);
        }
        if (!self isEditing())
        {
            return;
        }
        if (self.cpc.testing)
        {
            self _testStep();
        }
        if (getTime() >= nextDraw)
        {
            nextDraw = getTime() + redrawIntervalMs;
            self openCJ\checkpointNetwork::trackSharedLanding(self.origin, self isOnGround());
            self.cpc.drawCommands = 0;
            self.cpc.viewers = self _syncEditorViewers();
            self _draw();
        }
        wait updateIntervalSeconds;
    }
}

// Retain bounded undo snapshots without sharing the mutable row array.
_remember()
{
    undoSnapshot = spawnStruct();
    undoSnapshot.rows = [];
    for (i = 0; i < self.cpc.rows.size; i++)
    {
        undoSnapshot.rows[i] = self.cpc.rows[i];
    }
    undoSnapshot.draft = _encode(self.cpc.draft);
    undoSnapshot.selected = self.cpc.selected;
    undoSnapshot.insertAfter = self.cpc.insertAfter;
    undoSnapshot.editExisting = self.cpc.editExisting;
    maxUndoSnapshots = 32;
    if (self.cpc.history.size == maxUndoSnapshots)
    {
        for (i = 1; i < maxUndoSnapshots; i++)
        {
            self.cpc.history[i - 1] = self.cpc.history[i];
        }
        self.cpc.history[maxUndoSnapshots - 1] = undefined;
    }
    self.cpc.history[self.cpc.history.size] = undoSnapshot;
}

// Apply one input to the editor or selected checkpoint, then save recoverable changes.
_action(action, areaDirection)
{
    if (self handleEditorAction(action))
    {
        return;
    }
    // When the panel shows the last checkpoint, property keys edit that checkpoint.
    if ((action == "finish" || action == "double" || action == "ele" || action == "oldschool" ||
        action == "ground" || action == "allowsave" || action == "height" ||
        action == "heightset" || action == "bounce" || action == "bouncelast" ||
        action == "bounceclear" || action == "link" || action == "unlink") &&
       !isDefined(self.cpc.insertAfter) && self.cpc.selected == self.cpc.rows.size &&
       self.cpc.rows.size > 0 && self.cpc.draft.points.size == 0 &&
       self.cpc.draft.alternatives.size == 0)
    {
        self _action("previous");
    }
    if (isDefined(self.cpc.heightTarget))
    {
        if (action == "corner")
        {
            action = "heightup";
        }
        else if (action == "undo")
        {
            action = "heightdown";
        }
    }
    if (action == "undo")
    {
        self restoreUndoSnapshot();
        return;
    }
    if (action == "discard")
    {
        self _discard();
        return;
    }
    if (!self prepareSelectionEdit(action))
    {
        return;
    }
    self _remember();
    switch (action)
    {
    case "height":
    case "heightup":
    case "heightdown":
    case "heightset":
        self openCJ\checkpointHeight::edit(action);
        break;
    case "alternative":
        self _addAlternative();
        break;
    case "area":
        self cycleAlternative(areaDirection);
        break;
    case "detect":
        self detectCheckpoint();
        break;
    case "corner":
        self addDetectedCorner();
        break;
    case "confirm":
        if (!self confirmSelection())
        {
            return;
        }
        break;
    case "ele":
        self.cpc.draft.allowEle = !self.cpc.draft.allowEle;
        break;
    case "oldschool":
        self.cpc.draft.allowOldSchool = !self.cpc.draft.allowOldSchool;
        break;
    case "bounce":
        self openCJ\checkpointBounce::addAimedSpot();
        break;
    case "bouncelast":
        self openCJ\checkpointBounce::addLastSpot();
        break;
    case "bounceclear":
        self openCJ\checkpointBounce::clearSpots();
        break;
    case "link":
        self linkTrigger();
        break;
    case "unlink":
        self unlinkEntity();
        break;
    case "allowsave":
        self.cpc.draft.allowSave = !self.cpc.draft.allowSave;
        break;
    case "ground":
        self.cpc.draft.onGround = !self.cpc.draft.onGround;
        break;
    case "finish":
        self.cpc.draft.finish = !self.cpc.draft.finish;
        break;
    case "double":
        self.cpc.draft.double = !self.cpc.draft.double;
        break;
    case "new":
        self.cpc.editExisting = undefined;
        self.cpc.selected = self.cpc.rows.size;
        self.cpc.draft = _empty();
        self.cpc.heightTarget = undefined;
        break;
    case "previous":
    case "next":
        if (self.cpc.rows.size > 0)
        {
            self.cpc.selected = self requestedCheckpointIndex(action);
            self.cpc.draft = _decode(self.cpc.rows[self.cpc.selected]);
            self.cpc.editExisting = undefined;
            self.cpc.heightTarget = undefined;
            self.cpc.status = "Selected checkpoint " + (self.cpc.selected + 1) + "; Detect starts next";
        }
        break;
    case "replace":
    case "deleteareas":
        self.cpc.editExisting = true;
        // Keep the original confirmed row until Apply succeeds. Its index,
        // requirements, incoming link and outgoing link remain unchanged.
        self.cpc.draft.platformRef = undefined;
        self.cpc.draft.points = [];
        self.cpc.draft.alternatives = [];
        self.cpc.overlap = undefined;
        self.cpc.status = "Detect replacement, then Apply; checkpoint position and links are kept";
        break;
    case "deletearea":
        // Area cycling rotates the active geometry into points. Remove only
        // that geometry, promoting an alternative when one is available.
        self.cpc.draft = removeSelectedArea(self.cpc.draft);
        self.cpc.overlap = undefined;
        self.cpc.status = "Area removed from selection; Apply to keep, or detect its replacement";
        break;
    case "delete":
        if (self.cpc.selected < self.cpc.rows.size)
        {
            for (i = self.cpc.selected + 1; i < self.cpc.rows.size; i++)
            {
                self.cpc.rows[i - 1] = self.cpc.rows[i];
            }
            self.cpc.rows[self.cpc.rows.size - 1] = undefined;
            self selectAfterDeletion(self.cpc.selected);
        }
        else
        {
            self.cpc.draft = _empty();
        }
        self.cpc.status = "Removed from draft; Undo restores it";
        break;
    default:
        self.cpc.status = "Unknown action; use !help cp";
        return;
    }
    self saveEditorDraft();
}

// Save the current draft before opening another route and report which draft remains unpublished.
openRequestedRoute(commandArguments)
{
    routeName = commandArguments[0];
    if (!_validName(routeName) || self.sessionState != "playing" ||
       self openCJ\demos::isPlayingDemo())
    {
        self iprintln("Spawn first; route names use 1-20 letters, digits, underscores or +");
        return;
    }
    routeHex = undefined;
    if (commandArguments.size == 2)
    {
        routeHex = toLower(commandArguments[1]);
    }
    if (isDefined(routeHex) && !isDefined(routeRGB(routeHex)))
    {
        self iprintln("Use a six-digit color, for example !cpc open easy #ffffff");
        return;
    }
    previous = undefined;
    wasNetwork = false;
    if (self isEditing())
    {
        previous = self.cpc.route;
        wasNetwork = isDefined(self.cpc.network);
        if (!self stop(true))
        {
            return;
        }
    }
    self _start(routeName, routeHex);
    if (wasNetwork && self isEditing())
    {
        self sendLocalChatMessage(
            "Network draft saved. Complete all routes, then !cpc finalize to make them playable.");
    }
    else if (isDefined(previous) && previous != routeName && self isEditing())
    {
        self sendLocalChatMessage("Opened " + routeName + ". " + previous +
                                  " draft saved; use !cpc open " + previous +
                                  " then !cpc finalize to make that draft playable.");
    }
}

// Confirmed checkpoints cycle; the empty append slot lies after the last one.
requestedCheckpointIndex(selector)
{
    checkpointCount = self.cpc.rows.size;
    if (selector == "last" || checkpointCount == 0)
    {
        return checkpointCount - 1;
    }
    if (selector == "next" || selector == "previous" || selector == "prev")
    {
        step = 1;
        if (selector != "next")
        {
            step = -1;
        }
        if (self.cpc.selected >= checkpointCount)
        {
            if (step > 0)
            {
                return 0;
            }
            return checkpointCount - 1;
        }
        return (self.cpc.selected + checkpointCount + step) % checkpointCount;
    }
    return int(selector) - 1;
}

// Selection keeps an undo snapshot and saves the reopened checkpoint for recovery.
selectRequestedCheckpoint(commandArguments)
{
    checkpointIndex = self requestedCheckpointIndex(commandArguments[1]);
    if (checkpointIndex < 0 || checkpointIndex >= self.cpc.rows.size)
    {
        message = "This draft has no confirmed checkpoints.";
        if (self.cpc.rows.size > 0)
        {
            message = "Checkpoint " + commandArguments[1] +
                      " does not exist in this draft. Choose 1-" + self.cpc.rows.size + ".";
        }
        self sendLocalChatMessage(message, true);
        return;
    }
    self _remember();
    self.cpc.alternativeBlocked = undefined;
    self.cpc.overlap = undefined;
    explicitEdit = toLower(commandArguments[0]) == "edit";
    if (!explicitEdit || self.cpc.selected != checkpointIndex)
    {
        self.cpc.draft = _decode(self.cpc.rows[checkpointIndex]);
    }
    self.cpc.selected = checkpointIndex;
    self.cpc.editExisting = explicitEdit;
    self.cpc.heightTarget = undefined;
    self.cpc.status = "Selected checkpoint " + (checkpointIndex + 1) + "; Detect starts next";
    if (explicitEdit)
    {
        self.cpc.status = "Editing checkpoint " + (checkpointIndex + 1) + "; Detect replaces its selected area";
    }
    self saveEditorDraft();
}

// Handle editor-wide commands and reject edits while testing or inserting.
// Return true when this input is complete; false lets checkpoint editing continue.
handleEditorAction(action)
{
    if (isDefined(self.cpc.insertAfter) &&
       (action == "new" || action == "previous" || action == "next" || action == "delete" ||
        action == "alternative" || action == "finalize" || action == "publish" ||
        action == "dryrun"))
    {
        self.cpc.status = "Confirm or discard the insertion first";
        return true;
    }
    if (action == "insert" || action == "postsert" || action == "presert")
    {
        self beginInsertion(action == "presert");
        return true;
    }
    if (action == "close")
    {
        self stop();
        return true;
    }
    if (action == "save")
    {
        self saveEditorDraft();
        return true;
    }
    if (action == "finalize" || action == "publish")
    {
        // finalize takes the editor's operation lock, so a repeated request does nothing.
        self thread doNextFrame(::finalize);
        return true;
    }
    if (action == "check")
    {
        self thread openCJ\checkpointRouteCheck::reportDraft();
        return true;
    }
    if (action == "dryrun")
    {
        self.cpc.testing = !self.cpc.testing;
        self.cpc.testNext = 0;
        self.cpc.status = "Dry run follows the confirmed checkpoints; !cpc dryrun returns to editing";
        return true;
    }
    if (self.cpc.testing)
    {
        self.cpc.status = "Use !cpc dryrun to leave the dry run before editing";
        return true;
    }
    return false;
}

// Rotate the active area in either direction without changing its checkpoint,
// requirements or confirmed row. Default to forward for existing Num * bindings.
cycleAlternative(direction)
{
    checkpoint = self.cpc.draft;
    if (checkpoint.alternatives.size == 0 || openCJ\checkpointArea::validate(checkpoint.points) != "")
    {
        return;
    }
    rotateCheckpointArea(checkpoint, direction);
    self.cpc.status = "Selected another area of this checkpoint";
}

// Rotate only geometry; detection also uses this on a decoded confirmed row
// so browsing alternatives never becomes permission to overwrite a checkpoint.
rotateCheckpointArea(checkpoint, direction)
{
    points = checkpoint.points;
    lastAlternative = checkpoint.alternatives.size - 1;
    if (isDefined(direction) && (direction == "previous" || direction == "prev"))
    {
        checkpoint.points = checkpoint.alternatives[lastAlternative];
        for (i = lastAlternative; i > 0; i--)
        {
            checkpoint.alternatives[i] = checkpoint.alternatives[i - 1];
        }
        checkpoint.alternatives[0] = points;
    }
    else
    {
        checkpoint.points = checkpoint.alternatives[0];
        for (i = 1; i < checkpoint.alternatives.size; i++)
        {
            checkpoint.alternatives[i - 1] = checkpoint.alternatives[i];
        }
        checkpoint.alternatives[lastAlternative] = points;
    }
}

// A clean confirmed selection is for browsing. Explicit Edit, pending changes,
// height editing and insertions keep Detect on the current checkpoint instead.
detectionStartsNewCheckpoint()
{
    if (self.cpc.selected >= self.cpc.rows.size || isDefined(self.cpc.insertAfter) ||
        isDefined(self.cpc.heightTarget) || (isDefined(self.cpc.editExisting) && self.cpc.editExisting))
    {
        return false;
    }
    return self selectionMatchesConfirmed();
}

// Alternative cycling is browsing, so compare every rotation of the saved areas.
selectionMatchesConfirmed()
{
    if (self.cpc.selected >= self.cpc.rows.size)
    {
        return false;
    }
    confirmed = _decode(self.cpc.rows[self.cpc.selected]);
    for (areaIndex = 0; areaIndex <= confirmed.alternatives.size; areaIndex++)
    {
        if (openCJ\checkpointNetwork::sameCheckpoint(self.cpc.draft, confirmed))
        {
            return true;
        }
        if (confirmed.alternatives.size > 0)
        {
            rotateCheckpointArea(confirmed, "next");
        }
    }
    return false;
}

// Explicit Edit alone is intent, not an unapplied change. Empty new slots may
// still hold property edits, and unfinished insertions always remain pending.
hasPendingSelectionChanges()
{
    if (isDefined(self.cpc.insertAfter))
    {
        return true;
    }
    if (self.cpc.selected < self.cpc.rows.size)
    {
        return !self selectionMatchesConfirmed();
    }
    return !openCJ\checkpointNetwork::sameCheckpoint(self.cpc.draft, _empty());
}

// Button callbacks preserve their double-tap travel actions. A single press is
// eligible only after that key's full window, using the aim from the press.
queueSelectionInput(action, doubleTapWindowMs)
{
    if (!self isEditing() || self.cpc.testing || self.sessionState != "playing" ||
        isDefined(self.cpc.suspended) || self openCJ\checkpointOperation::isBusy())
    {
        return;
    }
    if (!isDefined(self.cpc.selectionInputs))
    {
        self.cpc.selectionInputs = [];
    }
    // Two keys can each have an expired press awaiting the next 50 ms update
    // and a new press. Reject extra requests rather than accumulating work.
    maxPendingSelections = 4;
    if (self.cpc.selectionInputs.size >= maxPendingSelections)
    {
        self.cpc.status = "Selection input busy; release the key and try again";
        return;
    }
    request = spawnStruct();
    request.action = action;
    request.deadlineMs = getTime() + doubleTapWindowMs;
    request.eyePosition = self getEyePos();
    request.aimAngles = self getPlayerAngles();
    self.cpc.selectionInputs[self.cpc.selectionInputs.size] = request;
}

// Use selects immediately while editing; a dry run behaves like normal play.
selectsOnUse()
{
    return self isEditing() && !self.cpc.testing;
}

// A deliberate travel/save gesture takes priority over all pending selections.
cancelSelectionInputs()
{
    if (self isEditing())
    {
        self.cpc.selectionInputs = [];
    }
}

// Outline drawing yields independently. Resolve gestures even while busy or
// testing so an expired input is consumed rather than replayed after unlocking.
_selectionLoop()
{
    self endon("disconnect");
    self endon("cpc_stopped");
    inputIntervalSeconds = 0.05;
    while (self isEditing())
    {
        self processSelectionInputs();
        wait inputIntervalSeconds;
    }
}

processSelectionInputs()
{
    if (!isDefined(self.cpc.selectionInputs))
    {
        return;
    }
    pendingInputs = self.cpc.selectionInputs;
    self.cpc.selectionInputs = [];
    for (i = 0; i < pendingInputs.size; i++)
    {
        request = pendingInputs[i];
        // Frag still accepts a second press exactly at its window boundary.
        if (getTime() <= request.deadlineMs)
        {
            self.cpc.selectionInputs[self.cpc.selectionInputs.size] = request;
        }
        else
        {
            self selectAimedCheckpoint(request.action, request.eyePosition, request.aimAngles);
        }
    }
}

// Resolve the crosshair before changing the draft. A miss or unsupported face
// must not reopen the previous checkpoint or leave an empty alternative behind.
selectAimedCheckpoint(action, eyePosition, aimAngles)
{
    if (!self isEditing() || !self hasEditorAccess() ||
        self openCJ\checkpointOperation::isBusy())
    {
        return;
    }
    if (self.sessionState != "playing" || isDefined(self.cpc.suspended) || self.cpc.testing)
    {
        return;
    }
    if (self handleEditorAction(action) || !self prepareSelectionEdit(action))
    {
        return;
    }
    detected = openCJ\checkpointPlatform::traceAimedLanding(eyePosition, aimAngles, self);
    if (!isDefined(detected))
    {
        self.cpc.status = "Aim at a platform top; detection failed, selection unchanged";
        return;
    }
    if (action == "detect" && self selectExistingAimedCheckpoint(detected))
    {
        return;
    }
    detected = openCJ\checkpointPlatform::detectAimedGeometry(detected);
    if (!isDefined(detected))
    {
        self.cpc.status = "Could not detect the platform boundary; selection unchanged";
        return;
    }
    addingAlternative = action == "alternative";
    if (isDefined(detected.platformRef) &&
        (addingAlternative || (!self detectionStartsNewCheckpoint() && self.cpc.draft.alternatives.size > 0)))
    {
        self.cpc.status = "Create a separate checkpoint for a whole moving platform";
        return;
    }
    self _remember();
    // Num / may already have opened an empty alternative. Fill it directly.
    if (addingAlternative &&
        !(self.cpc.draft.points.size == 0 && self.cpc.draft.alternatives.size > 0))
    {
        if (!self _addAlternative())
        {
            return;
        }
    }
    self selectDetectedGeometry(detected.points, detected.platformRef);
    self saveEditorDraft();
}

// Crosshair selection may navigate only a clean selection. Explicit Edit and clearing
// geometry are replacement intent; ordinary pending edits must not be discarded.
// Return true when an existing hit was handled, including an ambiguity/conflict.
selectExistingAimedCheckpoint(detected)
{
    replacing = isDefined(self.cpc.editExisting) && self.cpc.editExisting;
    if (replacing || isDefined(self.cpc.heightTarget))
    {
        return false;
    }
    match = undefined;
    for (checkpointIndex = 0; checkpointIndex < self.cpc.rows.size; checkpointIndex++)
    {
        checkpoint = _decode(self.cpc.rows[checkpointIndex]);
        for (areaIndex = 0; areaIndex <= checkpoint.alternatives.size; areaIndex++)
        {
            if (aimedAreaMatches(checkpoint, detected))
            {
                if (isDefined(match))
                {
                    self.cpc.status = "Aim overlaps multiple checkpoint areas; select a checkpoint/area explicitly";
                    return true;
                }
                match = spawnStruct();
                match.checkpointIndex = checkpointIndex;
                match.areaIndex = areaIndex;
            }
            if (checkpoint.alternatives.size > 0)
            {
                rotateCheckpointArea(checkpoint, "next");
            }
        }
    }
    if (!isDefined(match))
    {
        return false;
    }
    if (self hasPendingSelectionChanges())
    {
        self.cpc.status = "Aim hits an existing checkpoint; confirm or undo pending changes before selecting it";
        return true;
    }
    self _remember();
    self.cpc.selected = match.checkpointIndex;
    self.cpc.draft = _decode(self.cpc.rows[match.checkpointIndex]);
    for (areaIndex = 0; areaIndex < match.areaIndex; areaIndex++)
    {
        rotateCheckpointArea(self.cpc.draft, "next");
    }
    self.cpc.editExisting = undefined;
    self.cpc.heightTarget = undefined;
    self.cpc.overlap = undefined;
    self.cpc.alternativeBlocked = undefined;
    self.cpc.status = "Selected checkpoint " + (match.checkpointIndex + 1) +
                      ", area " + (match.areaIndex + 1) + "; !cp edit " + (match.checkpointIndex + 1) + " to replace it";
    self saveEditorDraft();
    return true;
}

// Match the actual collision hit, not the detected platform's bounding box.
// Static areas keep their contact-plane tolerance; moving areas use stable IDs.
aimedAreaMatches(checkpoint, detected)
{
    // A trigger-linked checkpoint is found by its landing area, like a plain one.
    checkpointMoving = openCJ\checkpointMoving::isMoving(checkpoint);
    if (checkpointMoving || isDefined(detected.platformRef))
    {
        return checkpointMoving && isDefined(detected.platformRef) &&
               checkpoint.platformRef == detected.platformRef;
    }
    return openCJ\checkpointArea::contains(checkpoint.points, detected.hitPosition, true);
}

// Select detected geometry and warn about existing checkpoints without publishing it.
detectCheckpoint()
{
    groundEntity = self getGroundEntity();
    if (self isOnGround() && isDefined(groundEntity))
    {
        platformReference = openCJ\checkpointMoving::reference(groundEntity);
        if (!isDefined(platformReference))
        {
            self.cpc.status = "Cannot identify this platform persistently; selection unchanged";
            return;
        }
        if (self.cpc.draft.alternatives.size && !self detectionStartsNewCheckpoint())
        {
            self.cpc.status = "Create a separate checkpoint for a whole moving platform";
            return;
        }
        detected = _empty();
        detected.platformRef = platformReference;
        self selectDetectedGeometry(openCJ\checkpointMoving::points(detected), platformReference);
        return;
    }
    points = self openCJ\checkpointPlatform::getRectangularPlatformOrgs();
    if (isDefined(points))
    {
        self selectDetectedGeometry(points, undefined);
    }
    else
    {
        self.cpc.status = "Detection failed; selection unchanged";
    }
}

// Move into a fresh append slot only after successful detection. An explicit
// edit or pending change instead replaces its active area and keeps properties.
selectDetectedGeometry(points, platformReference)
{
    if (self detectionStartsNewCheckpoint())
    {
        self beginAppendSlot();
    }
    self.cpc.draft.platformRef = platformReference;
    self.cpc.draft.points = points;
    self.cpc.status = "Platform detected";
    if (isDefined(platformReference))
    {
        self.cpc.status = "Moving platform selected: the whole platform counts";
        self.cpc.overlap = undefined;
    }
    else
    {
        self autoLinkTrigger();
    }
    self openCJ\checkpointNetwork::selectDetectedShared();
    self openCJ\checkpointNetwork::checkOverlap();
    if (!isDefined(self.cpc.overlap))
    {
        warning = self detectedCheckpointWarning(points);
        if (warning != "")
        {
            self.cpc.status = warning;
            self.cpc.lastPanelStatus = warning;
            self sendLocalChatMessage(warning, true);
        }
    }
}

// Start an empty new checkpoint after the confirmed ones.
beginAppendSlot()
{
    self.cpc.selected = self.cpc.rows.size;
    self.cpc.draft = _empty();
    self.cpc.editExisting = undefined;
    self.cpc.heightTarget = undefined;
}

// Trace the aimed corner and keep the pending polygon in perimeter order.
addDetectedCorner()
{
    maxCornerTraceUnits = 1000;
    eyePosition = self getEyePos();
    traceEnd =
        eyePosition + vectorScale(anglesToForward(self getPlayerAngles()), maxCornerTraceUnits);
    trace = bulletTrace(eyePosition, traceEnd, false, self);
    if (trace["fraction"] == 1)
    {
        return;
    }
    // A corner on a script brush or model selects the whole platform, as Detect does
    // when you aim at or stand on one, because its area moves with the platform.
    if (isDefined(trace["entity"]) && !isPlayer(trace["entity"]))
    {
        self selectCornerPlatform(trace["entity"]);
        return;
    }
    self addCorner(trace["position"]);
}

selectCornerPlatform(platform)
{
    platformReference = openCJ\checkpointMoving::reference(platform);
    if (!isDefined(platformReference))
    {
        self.cpc.status = "Cannot identify this platform persistently; selection unchanged";
        return;
    }
    if (!self detectionStartsNewCheckpoint() && self.cpc.draft.alternatives.size > 0)
    {
        self.cpc.status = "Create a separate checkpoint for a whole moving platform";
        return;
    }
    detected = _empty();
    detected.platformRef = platformReference;
    self selectDetectedGeometry(openCJ\checkpointMoving::points(detected), platformReference);
}

// Add one corner to the pending area. Selecting a confirmed checkpoint is browsing.
// Like Detect, a corner then starts the next checkpoint instead of reshaping the
// confirmed one; !cp edit or a pending change still edits the selection.
addCorner(position)
{
    if (self detectionStartsNewCheckpoint())
    {
        self beginAppendSlot();
    }
    if (openCJ\checkpointMoving::isMoving(self.cpc.draft))
    {
        return;
    }
    maxCornersPerArea = 8;
    if (self.cpc.draft.points.size >= maxCornersPerArea)
    {
        return;
    }
    self.cpc.draft.points[self.cpc.draft.points.size] = position;
    self.cpc.draft.points = openCJ\checkpointArea::orderCorners(self.cpc.draft.points);
    self.cpc.status = "Corner added (" + self.cpc.draft.points.size + "/8)";
    if (openCJ\checkpointArea::validate(self.cpc.draft.points) == "")
    {
        self autoLinkTrigger();
    }
}

// Link a new landing area to a trigger that moves players and covers it: the map
// moves players out of such a trigger before they can land on the area. An area
// unlinked with !cp unlink stays unlinked while it is edited.
autoLinkTrigger()
{
    draft = self.cpc.draft;
    if (openCJ\checkpointMoving::hasEntityLink(draft) || draft.alternatives.size > 0 ||
        isDefined(draft.linkDeclined))
    {
        return;
    }
    trigger = openCJ\checkpointTrigger::findTriggerOver(draft.points, draft.heightAbove, true);
    if (!isDefined(trigger) || !self applyTriggerLink(trigger))
    {
        return;
    }
    self.cpc.status = "Area is in trigger " + openCJ\checkpointTrigger::nameOf(trigger) +
                      ": linked, !cp unlink undoes it";
}

// !cp link [name]: link the selected checkpoint to the trigger that covers its area,
// preferring triggers that move players, or to the named trigger or platform.
linkTrigger()
{
    requestedName = self.cpc.linkRequestName;
    self.cpc.linkRequestName = undefined;
    draft = self.cpc.draft;
    if (draft.alternatives.size > 0)
    {
        self.cpc.status = "Delete the alternative areas before linking";
        return;
    }
    if (isDefined(requestedName))
    {
        self linkNamedEntity(requestedName);
        return;
    }
    if (openCJ\checkpointMoving::isMoving(draft))
    {
        self.cpc.status = "A whole moving platform cannot also be linked to a trigger";
        return;
    }
    if (openCJ\checkpointArea::validate(draft.points) != "")
    {
        self.cpc.status = "Detect a landing area first, then !cp link";
        return;
    }
    trigger = openCJ\checkpointTrigger::findTriggerOver(draft.points, draft.heightAbove, false);
    if (!isDefined(trigger))
    {
        self.cpc.status = "No touch or use trigger covers this area";
        return;
    }
    if (!self applyTriggerLink(trigger))
    {
        self.cpc.status = "Cannot identify this trigger persistently";
        return;
    }
    draft.linkDeclined = undefined;
    self.cpc.status = "Linked to trigger " + openCJ\checkpointTrigger::nameOf(trigger) +
                      "; Confirm applies it";
}

// Link to the entity the mapper names: its targetname, or else its class. Several
// entities with that name are told apart by which one covers the selected area.
linkNamedEntity(entityName)
{
    draft = self.cpc.draft;
    candidates = namedLinkCandidates(entityName);
    if (candidates.size == 0)
    {
        self.cpc.status = "No trigger or platform is named " + entityName;
        return;
    }
    hasArea = openCJ\checkpointArea::validate(draft.points) == "";
    entity = undefined;
    if (hasArea)
    {
        entity = openCJ\checkpointTrigger::nearestCovering(candidates, draft.points,
                                                          draft.heightAbove);
    }
    coversArea = isDefined(entity);
    if (!isDefined(entity) && candidates.size == 1)
    {
        entity = candidates[0];
    }
    if (!isDefined(entity))
    {
        self.cpc.status = candidates.size + " entities are named " + entityName +
                          " and none covers this area";
        return;
    }
    reference = openCJ\checkpointMoving::reference(entity);
    if (!isDefined(reference))
    {
        self.cpc.status = entityName + " cannot be identified persistently; a model needs " +
                          "a unique targetname";
        return;
    }
    if (!openCJ\checkpointTrigger::isLinkableTrigger(entity))
    {
        // A platform link makes the whole platform the checkpoint, as Detect does.
        draft.platformRef = reference;
        draft.points = openCJ\checkpointMoving::points(draft);
        draft.linkDeclined = undefined;
        self.cpc.status = "Linked to platform " + entityName +
                          ": the whole platform counts; Confirm applies it";
        return;
    }
    if (!hasArea || openCJ\checkpointMoving::isMoving(draft))
    {
        self.cpc.status = "Select a landing area first; a trigger link keeps it";
        return;
    }
    draft.platformRef = reference;
    draft.linkDeclined = undefined;
    openCJ\checkpointTrigger::ensureListener(entity);
    self.cpc.status = "Linked to trigger " + entityName + "; Confirm applies it";
    if (!coversArea)
    {
        self.cpc.status = "Linked to trigger " + entityName +
                          ", which does not cover this area; Confirm applies it";
    }
}

// Triggers and script brushes or models that !cp link <name> can mean: those with
// that targetname, or else of that class.
namedLinkCandidates(entityName)
{
    entities = getEntArray(entityName, "targetname");
    if (entities.size == 0)
    {
        entities = getEntArray(entityName, "classname");
    }
    candidates = [];
    for (i = 0; i < entities.size; i++)
    {
        entity = entities[i];
        isPlatform = entity.classname == "script_brushmodel" || entity.classname == "script_model";
        if (isPlatform || openCJ\checkpointTrigger::isLinkableTrigger(entity))
        {
            candidates[candidates.size] = entity;
        }
    }
    return candidates;
}

// Returns false when the trigger has no stable reference to store.
applyTriggerLink(trigger)
{
    reference = openCJ\checkpointMoving::reference(trigger);
    if (!isDefined(reference))
    {
        return false;
    }
    self.cpc.draft.platformRef = reference;
    openCJ\checkpointTrigger::ensureListener(trigger);
    return true;
}

// !cp unlink: keep the area and drop its trigger, or turn a whole moving platform
// into a plain area where the platform is now.
unlinkEntity()
{
    draft = self.cpc.draft;
    if (!openCJ\checkpointMoving::hasEntityLink(draft))
    {
        self.cpc.status = "This checkpoint is not linked to a trigger or platform";
        return;
    }
    wasTriggerLink = openCJ\checkpointMoving::isTriggerLink(draft);
    draft.platformRef = undefined;
    draft.linkDeclined = true;
    self.cpc.status = "Unlinked: the platform's outline is now a plain area; Confirm applies it";
    if (wasTriggerLink)
    {
        self.cpc.status = "Unlinked: the area counts when you touch it; Confirm applies it";
    }
}

// Validate the selection before replacing a confirmed row or completing an insertion.
confirmSelection()
{
    // Repair click-order crossings in drafts saved before automatic ordering.
    self.cpc.draft.points = openCJ\checkpointArea::orderCorners(self.cpc.draft.points);
    flattenedCheckpoint = _decode(_encode(self.cpc.draft));
    if (openCJ\checkpointHeight::flatten(flattenedCheckpoint))
    {
        collision = self openCJ\checkpointHeight::conflict(flattenedCheckpoint);
        if (collision != "")
        {
            self.cpc.status = "Cannot flatten: overlaps " + collision;
            return false;
        }
        self.cpc.draft = flattenedCheckpoint;
    }
    if (self.cpc.draft.heightAbove > 0)
    {
        collision = self openCJ\checkpointHeight::conflict(self.cpc.draft);
        if (collision != "")
        {
            self.cpc.status = "Cannot confirm: overlaps " + collision;
            return false;
        }
    }
    self openCJ\checkpointNetwork::checkOverlap();
    if (isDefined(self.cpc.overlap))
    {
        self.cpc.status = "Overlapping section: merge the routes here; split where they separate";
        return false;
    }
    validationError = openCJ\checkpointMoving::valid(self.cpc.draft);
    if (validationError != "")
    {
        self.cpc.status = validationError;
        return false;
    }
    maxCheckpointsPerRoute = 256;
    if (self.cpc.selected >= maxCheckpointsPerRoute)
    {
        self.cpc.status = "Maximum 256 checkpoints per route";
        return false;
    }
    if (isDefined(self.cpc.insertAfter))
    {
        self confirmInsertion();
        return true;
    }
    self.cpc.rows[self.cpc.selected] = _encode(self.cpc.draft);
    self.cpc.editExisting = undefined;
    self.cpc.status = "Confirmed checkpoint " + (self.cpc.selected + 1) + "; Detect starts next; !cp edit " +
                      (self.cpc.selected + 1) + " edits this area";
    self.cpc.heightTarget = undefined;
    return true;
}

// Restore the complete previous selection, including an unfinished insertion.
restoreUndoSnapshot()
{
    self.cpc.alternativeBlocked = undefined;
    self.cpc.overlap = undefined;
    if (self.cpc.history.size == 0)
    {
        return;
    }
    undoIndex = self.cpc.history.size - 1;
    snapshot = self.cpc.history[undoIndex];
    self.cpc.rows = snapshot.rows;
    self.cpc.draft = _decode(snapshot.draft);
    self.cpc.selected = snapshot.selected;
    self.cpc.insertAfter = snapshot.insertAfter;
    self.cpc.editExisting = snapshot.editExisting;
    self.cpc.heightTarget = undefined;
    self.cpc.history[undoIndex] = undefined;
    self.cpc.status = "Undone";
    self saveEditorDraft();
}

// Protect a legacy shared opening and reject edits that have no valid target.
prepareSelectionEdit(action)
{
    if (isDefined(self.cpc.sharedCount) && action != "new" && action != "previous" &&
       action != "next" && action != "area")
    {
        targetIndex = self.cpc.selected;
        if ((action == "detect" || action == "corner") && self detectionStartsNewCheckpoint())
        {
            targetIndex = self.cpc.rows.size;
        }
        if (action == "alternative" && targetIndex == self.cpc.rows.size &&
           self.cpc.draft.points.size == 0)
        {
            targetIndex--;
        }
        if (targetIndex < self.cpc.sharedCount)
        {
            self.cpc.status = "Shared opening is read-only in a branch; use !cp new to continue";
            return false;
        }
    }
    if (action == "new" || action == "previous" || action == "next")
    {
        self.cpc.alternativeBlocked = undefined;
        self.cpc.overlap = undefined;
    }
    if (isDefined(self.cpc.alternativeBlocked))
    {
        return false;
    }
    if (action == "replace" && self.cpc.selected >= self.cpc.rows.size)
    {
        self.cpc.status = "Select an existing checkpoint with !cp edit <number> first";
        return false;
    }
    return true;
}

// Keep pending insertion geometry outside rows until Confirm succeeds.
beginInsertion(before)
{
    if(!isDefined(before))
    {
        before = false;
    }
    if(self.cpc.testing || isDefined(self.cpc.insertAfter) ||
       self.cpc.selected >= self.cpc.rows.size)
    {
        self.cpc.status = "Select a checkpoint with !cp edit first";
        return false;
    }
    if(openCJ\checkpointNetwork::pendingEdit(self.cpc))
    {
        self.cpc.status = "Apply or undo changes to the selected checkpoint first";
        return false;
    }
    maxCheckpointsPerRoute = 256;
    if(self.cpc.rows.size >= maxCheckpointsPerRoute)
    {
        self.cpc.status = "Maximum 256 checkpoints per route";
        return false;
    }
    index = self.cpc.selected + 1 - int(before);
    if(isDefined(self.cpc.sharedCount) && index < self.cpc.sharedCount)
    {
        self.cpc.status = "Edit the shared opening draft to insert there";
        return false;
    }
    if(!before && self.cpc.draft.finish)
    {
        self.cpc.status = "Select a checkpoint before the finish to insert after it";
        return false;
    }
    self _remember();
    self.cpc.insertAfter = index - 1;
    self.cpc.editExisting = undefined;
    self.cpc.selected = self.cpc.rows.size;
    self.cpc.draft = _empty();
    self.cpc.heightTarget = undefined;
    self.cpc.overlap = undefined;
    self.cpc.alternativeBlocked = undefined;
    self.cpc.status =
        "Insert checkpoint " + (index + 1) + ": detect the missing landing, then confirm";
    self saveEditorDraft();
    return true;
}

confirmInsertion()
{
    index = self.cpc.insertAfter + 1;
    for(i = self.cpc.rows.size; i > index; i--)
    {
        self.cpc.rows[i] = self.cpc.rows[i - 1];
    }
    self.cpc.rows[index] = _encode(self.cpc.draft);
    self.cpc.selected = index;
    self.cpc.editExisting = undefined;
    self.cpc.insertAfter = undefined;
    self.cpc.heightTarget = undefined;
    self.cpc.status =
        "Inserted checkpoint " + (index + 1) + "; following checkpoints shifted forward";
}

// Physical order in the draft also determines the incoming/outgoing links.
nextPreviewIndex(draft)
{
    if(isDefined(draft.insertAfter))
    {
        return draft.insertAfter + 1;
    }
    return draft.selected + 1;
}

// Geometry-only edit: callers retain the selected row and confirm explicitly.
removeSelectedArea(checkpoint)
{
    checkpoint.points = [];
    if (checkpoint.alternatives.size > 0)
    {
        checkpoint.points = checkpoint.alternatives[0];
        for (i = 1; i < checkpoint.alternatives.size; i++)
        {
            checkpoint.alternatives[i - 1] = checkpoint.alternatives[i];
        }
        checkpoint.alternatives[checkpoint.alternatives.size - 1] = undefined;
    }
    return checkpoint;
}

// Keep the predecessor selected. The first remaining row is the fallback when
// deleting checkpoint 1; deleting the only row leaves an empty append slot.
selectAfterDeletion(deletedIndex)
{
    self.cpc.selected = int(max(0, deletedIndex - 1));
    self.cpc.editExisting = undefined;
    self.cpc.draft = _empty();
    if (self.cpc.rows.size > 0)
    {
        self.cpc.draft = _decode(self.cpc.rows[self.cpc.selected]);
    }
    self.cpc.heightTarget = undefined;
    self.cpc.overlap = undefined;
    self.cpc.alternativeBlocked = undefined;
}

// Delete the selected existing checkpoint; otherwise discard the pending new
// checkpoint, or the last confirmed checkpoint when in the empty append slot.
_discard()
{
    if (isDefined(self.cpc.insertAfter))
    {
        self _remember();
        self.cpc.selected = self.cpc.insertAfter;
        if (self.cpc.selected < 0)
        {
            self.cpc.selected = 0;
        }
        self.cpc.insertAfter = undefined;
        self.cpc.draft = _decode(self.cpc.rows[self.cpc.selected]);
        self.cpc.heightTarget = undefined;
        self.cpc.overlap = undefined;
        self.cpc.status = "Insertion discarded; existing checkpoints unchanged";
        self saveEditorDraft();
        return;
    }
    if (self.cpc.selected < self.cpc.rows.size)
    {
        // Reuse Delete so selection, sequential links, shared protection and
        // Undo all behave identically to the explicit command.
        self _action("delete");
        return;
    }
    self.cpc.overlap = undefined;
    pending = self.cpc.selected == self.cpc.rows.size &&
              (self.cpc.draft.points.size > 0 || self.cpc.draft.alternatives.size > 0);
    if (!pending && (self.cpc.rows.size == 0 || (isDefined(self.cpc.sharedCount) &&
                                                self.cpc.rows.size <= self.cpc.sharedCount)))
    {
        self.cpc.status = "No branch checkpoint to discard; shared opening is protected";
        return;
    }
    self _remember();
    self.cpc.alternativeBlocked = undefined;
    if (pending)
    {
        self.cpc.selected = self.cpc.rows.size;
        self.cpc.draft = _empty();
        self.cpc.status = "Discarded unconfirmed checkpoint; [Num -] Undo";
    }
    else
    {
        number = self.cpc.rows.size;
        self.cpc.rows[number - 1] = undefined;
        self selectAfterDeletion(number - 1);
        self.cpc.status = "Discarded checkpoint " + number + "; [Num -] Undo";
    }
    self saveEditorDraft();
}

// Alternate snapshots and advance the revision only after every line was written.
// The editor's own save. A draft without confirmed checkpoints or pending geometry
// is not kept on the server: its files are removed instead, so opening a route
// and leaving without building anything leaves nothing behind. This runs after
// every edit, so a map change also finds an empty draft already removed.
saveEditorDraft()
{
    if (!self isUnusedEmptyDraft())
    {
        return self _save();
    }
    removeDraftFile(self.cpc.path + ".a");
    removeDraftFile(self.cpc.path + ".b");
    if (FS_TestFile(self.cpc.path + ".a") || FS_TestFile(self.cpc.path + ".b"))
    {
        self.cpc.status = "Could not remove the empty draft's files";
        return false;
    }
    return true;
}

// Empty: no confirmed checkpoints and no unconfirmed geometry. Only this account's
// own route file qualifies; network sections and drafts another draft depends on
// are kept, with the same rule as !cpc discard.
isUnusedEmptyDraft()
{
    if (self.cpc.rows.size > 0 || self.cpc.draft.points.size > 0 ||
        self.cpc.draft.alternatives.size > 0)
    {
        return false;
    }
    // Without an account there is no draft path to compare; keep the normal save.
    if (!isDefined(self openCJ\login::getPlayerID()))
    {
        return false;
    }
    if (isDefined(self.cpc.network) || isDefined(self.cpc.sharedRoute) ||
        self.cpc.path != self openCJ\checkpointNetwork::basePath() + self.cpc.route)
    {
        return false;
    }
    return self openCJ\checkpointDiscard::sharedDraftRefusal(self.cpc.route) == "";
}

removeDraftFile(snapshotPath)
{
    if (FS_TestFile(snapshotPath))
    {
        FS_Remove(snapshotPath);
    }
}

_save()
{
    revision = self.cpc.revision + 1;
    suffix = ".a";
    if (revision % 2)
    {
        suffix = ".b";
    }
    fileHandle = FS_FOpen(self.cpc.path + suffix, "write");
    if (!fileHandle)
    {
        self.cpc.status = "SAVE FAILED - draft remains in memory; retry !cpc save";
        return false;
    }
    routeHex = self.cpc.routeHex;
    if (!isDefined(routeHex))
    {
        routeHex = defaultRouteColor(self.cpc.route);
    }
    if (isDefined(self.cpc.sharedRoute) && !isDefined(self.cpc.sharedHex))
    {
        self.cpc.sharedHex = defaultRouteColor(self.cpc.sharedRoute);
    }
    header = "CPC4 " + getCvar("mapname") + " " + self.cpc.route + " " + revision + " " +
             self.cpc.rows.size + " " + self.cpc.selected + " " + routeHex;
    if (isDefined(self.cpc.sharedRoute))
    {
        header = "CPC6 " + getCvar("mapname") + " " + self.cpc.route + " " + revision + " " +
                 self.cpc.rows.size + " " + self.cpc.selected + " " + routeHex + " " +
                 self.cpc.sharedRoute + " " + self.cpc.sharedCount + " " + self.cpc.sharedHex;
    }
    writeSucceeded = FS_WriteLine(fileHandle, header);
    for (i = 0; i < self.cpc.rows.size; i++)
    {
        if (!FS_WriteLine(fileHandle, self.cpc.rows[i]))
        {
            writeSucceeded = false;
        }
    }
    if (!FS_WriteLine(fileHandle, _encode(self.cpc.draft)))
    {
        writeSucceeded = false;
    }
    if (isDefined(self.cpc.insertAfter) &&
       !FS_WriteLine(fileHandle, "INSERT " + self.cpc.insertAfter))
    {
        writeSucceeded = false;
    }
    if (isDefined(self.cpc.editExisting) && self.cpc.editExisting &&
        self.cpc.selected < self.cpc.rows.size && !FS_WriteLine(fileHandle, "EDIT 1"))
    {
        writeSucceeded = false;
    }
    if (isDefined(self.cpc.savedPosition))
    {
        savedPose = [];
        savedPose[0] = self.cpc.savedPosition.origin;
        savedPose[1] = self.cpc.savedPosition.angles;
        if (!FS_WriteLine(fileHandle, "TRAVEL " + openCJ\checkpointArea::encode(savedPose)))
        {
            writeSucceeded = false;
        }
    }
    if (!FS_WriteLine(fileHandle, "END " + revision))
    {
        writeSucceeded = false;
    }
    FS_FClose(fileHandle);
    if (writeSucceeded)
    {
        self.cpc.revision = revision;
    }
    else
    {
        self.cpc.status = "SAVE FAILED - previous complete draft retained; retry !cpc save";
    }
    return writeSucceeded;
}

_read(path, routeName)
{
    fileHandle = FS_FOpen(path, "read");
    if (!fileHandle)
    {
        return undefined;
    }
    draft = _readFile(fileHandle, routeName);
    FS_FClose(fileHandle);
    return draft;
}

// Accept only complete compatible draft files for this map and route.
_readFile(fileHandle, routeName)
{
    line = FS_ReadLine(fileHandle);
    if (!isDefined(line))
    {
        return undefined;
    }
    header = strTok(line, " ");
    hasSharedColor = header.size == 10 && header[0] == "CPC6";
    hasSharedOpening = (header.size == 9 && header[0] == "CPC5") || hasSharedColor;
    hasRouteColor = (header.size == 7 && header[0] == "CPC4") || hasSharedOpening;
    isUncoloredDraft = header.size == 6 && (header[0] == "CPC2" || header[0] == "CPC3");
    if ((!hasRouteColor && !isUncoloredDraft) || header[1] != getCvar("mapname") ||
       header[2] != routeName)
    {
        return undefined;
    }
    if (hasRouteColor && !isDefined(routeRGB(header[6])))
    {
        return undefined;
    }
    for (i = 3; i < 6; i++)
    {
        if (!isValidInt(header[i]))
        {
            return undefined;
        }
    }
    revision = int(header[3]);
    confirmedCount = int(header[4]);
    selectedIndex = int(header[5]);
    maxCheckpointsPerRoute = 256;
    if (revision < 0 || confirmedCount < 0 || confirmedCount > maxCheckpointsPerRoute ||
       selectedIndex < 0 || selectedIndex > confirmedCount)
    {
        return undefined;
    }
    draft = spawnStruct();
    if (hasRouteColor)
    {
        draft.routeHex = header[6];
    }
    if (hasSharedOpening)
    {
        if (!_validName(header[7]) || header[7] == routeName || !isValidInt(header[8]) ||
           int(header[8]) < 1 || int(header[8]) > confirmedCount)
        {
            return undefined;
        }
        draft.sharedRoute = header[7];
        draft.sharedCount = int(header[8]);
        draft.sharedHex = defaultRouteColor(draft.sharedRoute);
        if (hasSharedColor)
        {
            if (!isDefined(routeRGB(header[9])))
            {
                return undefined;
            }
            draft.sharedHex = header[9];
        }
    }
    draft.revision = revision;
    draft.selected = selectedIndex;
    draft.rows = [];
    for (i = 0; i <= confirmedCount; i++)
    {
        encodedCheckpoint = FS_ReadLine(fileHandle);
        if (!isDefined(encodedCheckpoint))
        {
            return undefined;
        }
        checkpoint = _decode(encodedCheckpoint);
        if (!isDefined(checkpoint))
        {
            return undefined;
        }
        if (i < confirmedCount)
        {
            if (!openCJ\checkpointMoving::isMoving(checkpoint) &&
               openCJ\checkpointArea::validate(checkpoint.points) != "")
            {
                return undefined;
            }
            draft.rows[i] = encodedCheckpoint;
        }
        else
        {
            draft.draft = checkpoint;
        }
    }
    trailer = FS_ReadLine(fileHandle);
    if (isDefined(trailer) && getSubStr(trailer, 0, 7) == "INSERT ")
    {
        insertionIndexText = getSubStr(trailer, 7);
        if (!isValidInt(insertionIndexText) || int(insertionIndexText) < -1 ||
           int(insertionIndexText) >= confirmedCount || draft.selected != confirmedCount)
        {
            return undefined;
        }
        draft.insertAfter = int(insertionIndexText);
        trailer = FS_ReadLine(fileHandle);
    }
    if (isDefined(trailer) && trailer == "EDIT 1")
    {
        if (draft.selected >= confirmedCount || isDefined(draft.insertAfter))
        {
            return undefined;
        }
        draft.editExisting = true;
        trailer = FS_ReadLine(fileHandle);
    }
    if (isDefined(trailer) && getSubStr(trailer, 0, 7) == "TRAVEL ")
    {
        savedPose = openCJ\checkpointArea::decode(getSubStr(trailer, 7));
        if (!isDefined(savedPose) || savedPose.size != 2)
        {
            return undefined;
        }
        draft.savedPosition = spawnStruct();
        draft.savedPosition.origin = savedPose[0];
        draft.savedPosition.angles = savedPose[1];
        trailer = FS_ReadLine(fileHandle);
    }
    if (!isDefined(trailer) || trailer != "END " + draft.revision)
    {
        return undefined;
    }
    return draft;
}

stop(quiet)
{
    if (!self isEditing())
    {
        return true;
    }
    keepsFiles = !self isUnusedEmptyDraft();
    if (!self saveEditorDraft())
    {
        self iprintln(self.cpc.status);
        return false;
    }
    self _close();
    if (!isDefined(quiet) || !quiet)
    {
        message = "Checkpoint draft saved. Reset your run before normal play";
        if (!keepsFiles)
        {
            message = "Draft had no checkpoints and was not kept. Reset your run before normal play";
        }
        self iprintln(message);
    }
    return true;
}

// Stop editor work before releasing its HUDs; retain session travel history.
_close()
{
    self notify("cpc_stopped");
    self _stopEditorViewers();
    self setClientCvar("developer", 0);
    self setClientCvar("opencj_cpc_properties", "");
    // Release only the HUDs owned by this editor.
    keys = getArrayKeys(self.cpc.huds);
    for (i = 0; i < keys.size; i++)
    {
        if (isDefined(self.cpc.huds[keys[i]]))
        {
            self.cpc.huds[keys[i]] destroy();
        }
    }
    self.cpcTravelPositions = self.cpc.positions;
    self.cpc = undefined;
    self openCJ\huds\hudProgressBar::onRunStopped();
}

// Save and publish the draft before returning the player to a fresh gameplay run.
// The editor stays locked while publication waits for the database.
finalize()
{
    // An endon in a helper ends only that helper and returns to its caller, so the
    // operation's own frame ends it on disconnect. checkpointOperation::onDisconnect
    // has already restored the draft and released the transaction.
    self endon("disconnect");
    if (!self isEditing() || !self openCJ\checkpointOperation::begin())
    {
        return;
    }
    self _finalizeDraft();
    self openCJ\checkpointOperation::end();
}

_finalizeDraft()
{
    if (!self _save() || !self openCJ\checkpointPublish::publish())
    {
        self sendLocalChatMessage(self.cpc.status, true);
        // The panel repeats any new status in chat; this one was just sent.
        self.cpc.lastPanelStatus = self.cpc.status;
        return;
    }
    routeName = self.cpc.route;
    if (isDefined(self.cpc.publishedLabel))
    {
        routeName = self.cpc.publishedLabel;
    }
    if (!self openCJ\checkpointPublish::activate())
    {
        self.cpc.status = "Published, but gameplay refresh failed. Draft retained; retry !cpc finalize.";
        self sendLocalChatMessage(self.cpc.status, true);
        return;
    }
    // Run creation rejects active editors. Close this completed edit before requesting it;
    // normal scoring still waits for the new run ID and the gameplay spawn callback.
    self _close();
    self openCJ\playerRuns::stopRun(true);
    self openCJ\huds\hudProgressBar::onSpawnPlayer();
    self openCJ\checkpointPointers::showCheckpointPointers();
    self openCJ\bounceHints::showBounceHints();
    self sendLocalChatMessage("Checkpoints for " + routeName + " finalized and ready to play.");
}

onDisconnect()
{
    // Followers must be reset while this editor's entity still exists.
    self _stopEditorViewers();
    // Restore the editor's own draft before saving it.
    self openCJ\checkpointOperation::onDisconnect();
    if (self isEditing())
    {
        self saveEditorDraft();
    }
}

// Spectators following an editor see its world outlines, labels and property panel.
// Debug shapes only render with the client's developer cvar on, so a follower gets
// it while watching and loses it again when they stop.
onSpectatorClientChanged(newClient)
{
    if (!isDefined(self.cpcViewedEditor))
    {
        return;
    }
    if (!isDefined(newClient) || newClient != self.cpcViewedEditor)
    {
        self stopViewingEditor();
    }
    // Following an editor starts on that editor's next redraw (at most 0.5 s).
}

// Return the editor's current followers, setting up any that just started watching.
_syncEditorViewers()
{
    viewers = self getSpectatorList(false);
    for (i = 0; i < viewers.size; i++)
    {
        if (!isDefined(viewers[i].cpcViewedEditor) || viewers[i].cpcViewedEditor != self)
        {
            viewers[i] _startViewingEditor(self);
        }
    }
    return viewers;
}

_startViewingEditor(editor)
{
    self.cpcViewedEditor = editor;
    self setClientCvar("developer", 1);
    propertiesText = "";
    if (isDefined(editor.cpc.propertiesText))
    {
        propertiesText = editor.cpc.propertiesText;
    }
    panelHeight = 0;
    if (isDefined(editor.cpc.panelHeight))
    {
        panelHeight = editor.cpc.panelHeight;
    }
    self setClientCvar("opencj_cpc_properties", propertiesText);
    self setClientCvar("opencj_cpc_panel_height", panelHeight);
}

// Hide a follower's editor view. Debug shapes disappear with developer off; a
// suspended editor keeps it on for their own editor.
stopViewingEditor()
{
    if (!isDefined(self.cpcViewedEditor))
    {
        return;
    }
    self.cpcViewedEditor = undefined;
    if (!self isEditing())
    {
        self setClientCvar("developer", 0);
    }
    self setClientCvar("opencj_cpc_properties", "");
    self setClientCvar("opencj_cpc_panel_height", 0);
}

_stopEditorViewers()
{
    players = getEntArray("player", "classname");
    for (i = 0; i < players.size; i++)
    {
        if (isDefined(players[i].cpcViewedEditor) && players[i].cpcViewedEditor == self)
        {
            players[i] stopViewingEditor();
        }
    }
}

// Followers found at the last redraw; an editor state restored from a draft has none yet.
_editorViewers()
{
    if (!isDefined(self.cpc.viewers))
    {
        return [];
    }
    return self.cpc.viewers;
}

// Send a value of the editor's property panel to the editor and its followers.
_setPanelCvar(name, value)
{
    self setClientCvar(name, value);
    viewers = self _editorViewers();
    for (i = 0; i < viewers.size; i++)
    {
        viewer = viewers[i];
        if (isDefined(viewer) && isDefined(viewer.cpcViewedEditor) && viewer.cpcViewedEditor == self)
        {
            viewer setClientCvar(name, value);
        }
    }
}

isTesting()
{
    return self isEditing() && self.cpc.testing;
}

// A dry run counts checkpoints as a run does: a linked trigger when it fires.
testReaches(checkpoint)
{
    if (openCJ\checkpointMoving::isTriggerLink(checkpoint))
    {
        return self openCJ\checkpointTrigger::firedForCheckpoint(checkpoint);
    }
    return self contains(checkpoint, self.origin, self isOnGround());
}

// Dry run: the map moved the player out of the given triggers. A trigger that
// covers the next checkpoint's area skips it in a real run unless it is linked.
onTestMapMove(movers)
{
    nextCheckpointIndex = self.cpc.testNext;
    if (nextCheckpointIndex >= self.cpc.rows.size)
    {
        return;
    }
    checkpoint = _decode(self.cpc.rows[nextCheckpointIndex]);
    if (!isDefined(checkpoint) || openCJ\checkpointMoving::hasEntityLink(checkpoint))
    {
        return;
    }
    areas = [];
    areas[0] = checkpoint.points;
    for (i = 0; i < checkpoint.alternatives.size; i++)
    {
        areas[areas.size] = checkpoint.alternatives[i];
    }
    for (moverIndex = 0; moverIndex < movers.size; moverIndex++)
    {
        for (areaIndex = 0; areaIndex < areas.size; areaIndex++)
        {
            if (!openCJ\checkpointTrigger::coversArea(movers[moverIndex], areas[areaIndex],
                                                     checkpoint.heightAbove))
            {
                continue;
            }
            checkpointNumber = nextCheckpointIndex + 1;
            self.cpc.status = "DRY RUN: trigger " +
                              openCJ\checkpointTrigger::nameOf(movers[moverIndex]) +
                              " moves you off #" + checkpointNumber + ". Fix: !cpc dryrun, !cp select " +
                              checkpointNumber + ", !cp link";
            self iprintln(self.cpc.status);
            return;
        }
    }
}

// Check confirmed checkpoints in order while allowing any remaining finish area.
_testStep()
{
    self openCJ\checkpointTrigger::beginContactCheck("test");
    nextCheckpointIndex = self.cpc.testNext;
    if (nextCheckpointIndex >= self.cpc.rows.size)
    {
        return;
    }
    checkpoint = _decode(self.cpc.rows[nextCheckpointIndex]);
    if (checkpoint.finish)
    {
        for (i = nextCheckpointIndex; i < self.cpc.rows.size; i++)
        {
            finishCheckpoint = _decode(self.cpc.rows[i]);
            if (finishCheckpoint.finish &&
               self testReaches(finishCheckpoint))
            {
                self.cpc.testNext = self.cpc.rows.size;
                self.cpc.status = "DRY RUN: FINISH " + (i + 1);
                self iprintln(self.cpc.status);
                return;
            }
        }
        return;
    }
    if (self testReaches(checkpoint))
    {
        self.cpc.testNext++;
        self.cpc.status = "DRY RUN: passed " + (nextCheckpointIndex + 1) + " / " + self.cpc.rows.size;
        if (checkpoint.finish)
        {
            self.cpc.status += " - FINISH";
        }
        self iprintln(self.cpc.status);
    }
    else
    {
        for (i = nextCheckpointIndex + 1; i < self.cpc.rows.size; i++)
        {
            laterCheckpoint = _decode(self.cpc.rows[i]);
            if (self contains(laterCheckpoint, self.origin, self isOnGround()))
            {
                self.cpc.status = "DRY RUN: out of order - expected " + (nextCheckpointIndex + 1) +
                                  ", entered " + (i + 1);
                break;
            }
        }
    }
}

// Offer finalization after a confirmed finish, including when it stays selected.
readyToFinalize(draft)
{
    if (isDefined(draft.insertAfter))
    {
        return false;
    }
    if (draft.rows.size == 0 || openCJ\checkpointNetwork::pendingEdit(draft))
    {
        return false;
    }
    last = _decode(draft.rows[draft.rows.size - 1]);
    return isDefined(last) && last.finish;
}

// Capture the selection before drawing; line batches may yield later in the preview.
previewSelection()
{
    preview = spawnStruct();
    // Drawing yields between batches. Keep geometry independent of live area
    // deletion, cycling and replacement until this complete preview finishes.
    preview.checkpoint = _decode(_encode(self.cpc.draft));
    preview.checkpointNumber = self.cpc.selected + 1;
    preview.inserting = isDefined(self.cpc.insertAfter);
    if (preview.inserting)
    {
        preview.checkpointNumber = self.cpc.insertAfter + 2;
    }
    preview.followingShared = !self.cpc.testing && self openCJ\checkpointNetwork::followingShared();
    preview.showRouteSummary =
        !self.cpc.testing && !preview.followingShared &&
        self.cpc.selected == self.cpc.rows.size && readyToFinalize(self.cpc);
    if (preview.showRouteSummary)
    {
        preview.checkpointNumber = self.cpc.rows.size;
        preview.checkpoint = _decode(self.cpc.rows[preview.checkpointNumber - 1]);
    }
    if (self.cpc.testing && self.cpc.testNext < self.cpc.rows.size)
    {
        preview.checkpoint = _decode(self.cpc.rows[self.cpc.testNext]);
        preview.checkpointNumber = self.cpc.testNext + 1;
    }
    preview.validationError = openCJ\checkpointMoving::valid(preview.checkpoint);
    preview.displayColor = self.cpc.routeColor;
    preview.displayRoute = self.cpc.route;
    if (isDefined(self.cpc.displayRoutes))
    {
        preview.displayRoute = self.cpc.displayRoutes;
    }
    if (isDefined(self.cpc.sharedCount) && preview.checkpointNumber <= self.cpc.sharedCount)
    {
        preview.displayColor = routeRGB(self.cpc.sharedHex);
        preview.displayRoute = self.cpc.sharedRoute + " (shared)";
    }
    preview.emptySelection =
        self.cpc.draft.points.size == 0 && self.cpc.draft.alternatives.size == 0;
    return preview;
}

// Update text first, then draw the selected checkpoint and its neighboring links.
_draw()
{
    preview = self previewSelection();
    self.cpc.huds["route"].color = preview.displayColor;
    self.cpc.huds["route"] _setPanelText(getSubStr(preview.displayRoute, 0, 16) + " (" +
                                   self.cpc.rows.size + ")");
    self drawCheckpointProperties(preview);
    self drawCheckpointActions(preview);
    self drawSelectionNeighborhood(preview);
}

// Show properties for the selected checkpoint or the last confirmed checkpoint in an empty slot.
drawCheckpointProperties(preview)
{
    propertyCheckpoint = preview.checkpoint;
    heading = "Selected checkpoint";
    if (!preview.inserting && !self.cpc.testing && !preview.followingShared &&
       preview.emptySelection && self.cpc.selected == self.cpc.rows.size && self.cpc.rows.size > 0)
    {
        propertyCheckpoint = _decode(self.cpc.rows[self.cpc.rows.size - 1]);
        heading = "Last checkpoint";
    }
    else if (self.cpc.selected < self.cpc.rows.size)
    {
        heading = "Checkpoint #" + preview.checkpointNumber;
    }
    if (preview.inserting)
    {
        heading = "Insert checkpoint " + preview.checkpointNumber;
    }
    if (openCJ\checkpointMoving::isMoving(propertyCheckpoint))
    {
        heading = "Moving platform";
    }
    self.cpc.huds["checkpoint"] _setPanelText(heading);
    panelText = self propertyPanelText(propertyCheckpoint);
    self.cpc.propertyLineCount = textLineCount(panelText);
    if (!isDefined(self.cpc.propertiesText) || self.cpc.propertiesText != panelText)
    {
        self _setPanelCvar("opencj_cpc_properties", panelText);
        self.cpc.propertiesText = panelText;
    }
}

// Property text follows the same checkpoint that the heading identifies.
propertyPanelText(propertyCheckpoint)
{
    finish = "No";
    ground = "Yes";
    if (propertyCheckpoint.finish)
    {
        finish = "Yes";
    }
    if (!propertyCheckpoint.onGround)
    {
        ground = "No";
    }
    panelText = "Finish: " + finish + " [Num 9]";
    panelText += "\nOn ground: " + ground + " [Num 2]";
    saving = "Yes";
    if (!propertyCheckpoint.allowSave)
    {
        saving = "No";
    }
    panelText += "\nAllow save: " + saving + " [Num 3]";
    elevator = "No";
    if (propertyCheckpoint.allowEle)
    {
        elevator = "Yes";
    }
    // Allowances apply to the jump that lands on this checkpoint, not to the jump after it.
    panelText += "\nAllow ele to here: " + elevator + " [!cp allow ele]";
    oldSchool = "No";
    if (propertyCheckpoint.allowOldSchool)
    {
        oldSchool = "Yes";
    }
    panelText += "\nAllow old school to here: " + oldSchool + " [!cp allow os]";
    doubleRPG = "No";
    if (propertyCheckpoint.double)
    {
        doubleRPG = "Yes";
    }
    panelText += "\nAllow double RPG to here: " + doubleRPG + " [!cp allow rpg]";
    bounceSpotCount = 0;
    if (isDefined(propertyCheckpoint.bounceSpots))
    {
        bounceSpotCount = propertyCheckpoint.bounceSpots.size;
    }
    panelText += "\nBounce spots to here: " + bounceSpotCount + " [!cp bounce]";
    linkText = linkedEntityPanelText(propertyCheckpoint);
    if (linkText != "")
    {
        panelText += "\n" + linkText;
    }
    if (isDefined(self.cpc.heightTarget))
    {
        panelText = "Extra height: +" + openCJ\checkpointHeight::above(propertyCheckpoint) +
                    " units\nStep: 4 units\nBottom: fixed\nOn ground: " + ground;
    }
    return panelText;
}

// The linked trigger or platform, as the map names it. The panel's frame fits the
// longest allowance line, 44 characters, so a long name is cut to stay inside it.
linkedEntityPanelText(checkpoint)
{
    if (!openCJ\checkpointMoving::hasEntityLink(checkpoint))
    {
        return "";
    }
    label = "Linked platform: ";
    if (openCJ\checkpointMoving::isTriggerLink(checkpoint))
    {
        label = "Linked trigger: ";
    }
    suffix = " [!cp unlink]";
    maximumLineCharacters = 44;
    maximumNameCharacters = maximumLineCharacters - label.size - suffix.size;
    name = openCJ\checkpointMoving::entityName(checkpoint.platformRef);
    if (name.size > maximumNameCharacters)
    {
        name = getSubStr(name, 0, maximumNameCharacters);
    }
    return label + name + suffix;
}

textLineCount(text)
{
    lineCount = 1;
    for (characterIndex = 0; characterIndex < text.size; characterIndex++)
    {
        if (text[characterIndex] == "\n")
        {
            lineCount++;
        }
    }
    return lineCount;
}

// Choose commands for the current insertion, replacement, shared-route or testing state.
actionPanelText(preview)
{
    discardLabel = "^1Discard new:^7 Num Del";
    if (self.cpc.selected < self.cpc.rows.size)
    {
        discardLabel = "^1Delete selected:^7 Num Del";
    }
    else if (!preview.inserting && (preview.emptySelection || preview.showRouteSummary))
    {
        discardLabel = "^1Delete last:^7 Num Del";
    }
    if (self.cpc.testing)
    {
        panelText = "Follow the outline\nExit dry run: !cpc dryrun";
    }
    else if (preview.inserting)
    {
        panelText = "Before checkpoint " + (self.cpc.insertAfter + 2) + "\n^2Detect:^7 Use / Num 0";
        if (self.cpc.insertAfter + 1 == self.cpc.rows.size)
        {
            panelText = "After checkpoint " + (self.cpc.insertAfter + 1) + "\n^2Detect:^7 Use / Num 0";
        }
        if (!preview.emptySelection)
        {
            panelText += "\n^2Confirm insert:^7 Num Enter";
        }
        panelText += "\n" + discardLabel;
    }
    else if (preview.followingShared)
    {
        panelText = "Follow shared landings\n^2Detect:^7 Use / Num 0\n^5Split:^7 !cpc split <routes>";
        if (preview.checkpoint.finish)
        {
            panelText += "\n^2Finalize:^7 !cpc finalize";
        }
    }
    else if (preview.emptySelection && self.cpc.selected < self.cpc.rows.size)
    {
        panelText = "^2Detect replacement:^7 Use / Num 0\n^3Undo:^7 Num -";
    }
    else if (preview.emptySelection || preview.showRouteSummary)
    {
        panelText = "^2Detect:^7 Use / Num 0";
        if (self.cpc.rows.size > 0)
        {
            panelText += "\n^3Edit:^7 Num 4\n" + discardLabel + "\n^5Alternative:^7 Frag / Num /";
        }
        if (preview.showRouteSummary)
        {
            panelText += "\n^2Finalize:^7 !cpc finalize";
        }
    }
    else if (self.cpc.draft.points.size == 0)
    {
        panelText = "^2Detect alternative:^7 Use / Num 0\n" + discardLabel;
    }
    else if (preview.validationError != "")
    {
        panelText = "^2Corner:^7 Num +\n^3Undo:^7 Num -\n^2Detect:^7 Use / Num 0\n" + discardLabel;
    }
    else
    {
        // A confirmed selection has nothing to apply until it is changed.
        confirmLine = "^2Confirm:^7 Num Enter\n";
        if (self.cpc.selected < self.cpc.rows.size)
        {
            confirmLine = "";
            if (openCJ\checkpointNetwork::pendingEdit(self.cpc))
            {
                confirmLine = "^3Apply:^7 Num Enter\n";
            }
        }
        detectLabel = "Detect";
        if (self detectionStartsNewCheckpoint())
        {
            detectLabel = "Detect next";
        }
        panelText = confirmLine + "^2" + detectLabel + ":^7 Use / Num 0\n" + discardLabel;
        if (!preview.inserting)
        {
            panelText += "\n^5Alternative:^7 Frag / Num /";
        }
        if (self.cpc.selected < self.cpc.rows.size)
        {
            if (readyToFinalize(self.cpc))
            {
                panelText += "\n^2Finalize:^7 !cpc finalize";
            }
            else
            {
                panelText += "\n^3Edit:^7 !cp edit " + (self.cpc.selected + 1);
            }
        }
        if (preview.checkpoint.alternatives.size > 0)
        {
            panelText += "\n^5Cycle area:^7 Num *\n^1Remove area:^7 !cp delete area";
        }
    }
    if (isDefined(self.cpc.heightTarget))
    {
        panelText =
            "^2Raise top:^7 Num +\n^3Lower top:^7 Num -\n^5Done editing height:^7 Num 7\n^2Apply:^7 Num Enter";
    }
    else if (!preview.emptySelection)
    {
        panelText += "\n^5Height:^7 Num 7";
    }
    return panelText;
}

// Resize the panel to the current command list and send each new status once.
drawCheckpointActions(preview)
{
    panelText = self actionPanelText(preview);
    self.cpc.huds["actions"] _setPanelText(panelText);
    // Fit the current action list; do not reserve empty rows in shorter states.
    lineCount = textLineCount(panelText);
    // Five rows keep all seven property lines inside the panel background. A property
    // line is a little shorter than a row, so each further line takes one more row.
    standardPropertyLineCount = 7;
    minimumLineCount = 5;
    if (isDefined(self.cpc.propertyLineCount) &&
        self.cpc.propertyLineCount > standardPropertyLineCount)
    {
        minimumLineCount += self.cpc.propertyLineCount - standardPropertyLineCount;
    }
    if (lineCount < minimumLineCount)
    {
        lineCount = minimumLineCount;
    }
    panelHeight = 36 + lineCount * 17;
    if (!isDefined(self.cpc.panelHeight) || self.cpc.panelHeight != panelHeight)
    {
        self _setPanelCvar("opencj_cpc_panel_height", panelHeight);
        self.cpc.panelHeight = panelHeight;
    }
    if (self.cpc.status != "" &&
       (!isDefined(self.cpc.lastPanelStatus) || self.cpc.lastPanelStatus != self.cpc.status))
    {
        self sendLocalChatMessage(self.cpc.status);
    }
    self.cpc.lastPanelStatus = self.cpc.status;
}

// Confirm keeps the checkpoint selected. Draw it gray while it matches its
// confirmed version, so it is not mistaken for unconfirmed geometry, which is
// green: a new area, an insertion or an unapplied edit. Invalid areas are orange.
// A dry run shows the route as players will see it, in the route color.
selectionOutlineColor(preview)
{
    if (preview.validationError != "")
    {
        return "1 0.3 0.1 1";
    }
    if (self.cpc.testing)
    {
        return _vec(preview.displayColor) + " 1";
    }
    if (preview.inserting || openCJ\checkpointNetwork::pendingEdit(self.cpc))
    {
        return "0 1 0 1";
    }
    return "0.8 0.8 0.8 1";
}

// Resolve neighboring rows before line drawing yields to other editor commands.
drawSelectionNeighborhood(preview)
{
    outlineColor = self selectionOutlineColor(preview);
    if (self.cpc.testing && self.cpc.testNext >= self.cpc.rows.size)
    {
        return;
    }
    // Resolve the whole neighborhood before drawing: sending line batches can
    // yield, allowing another editor command to change the current selection.
    nextCheckpoint = undefined;
    previousCheckpoint = undefined;
    nextIndex = nextPreviewIndex(self.cpc);
    if (!self.cpc.testing && nextIndex < self.cpc.rows.size)
    {
        nextCheckpoint = _decode(self.cpc.rows[nextIndex]);
    }
    noSelection = !self.cpc.testing && !preview.inserting && preview.emptySelection &&
                  self.cpc.selected == self.cpc.rows.size;
    previousIndex = preview.checkpointNumber - 2;
    if (noSelection && preview.showRouteSummary)
    {
        previousIndex = -1;
    }
    while (previousIndex >= 0 && previousIndex < self.cpc.rows.size)
    {
        previousCheckpoint = _decode(self.cpc.rows[previousIndex]);
        if (!previousCheckpoint.finish)
        {
            break;
        }
        previousCheckpoint = undefined;
        previousIndex--;
    }
    self _outlineGroup(preview.checkpoint, outlineColor);
    self openCJ\checkpointBounce::drawSpots(preview.checkpoint);
    if (isDefined(nextCheckpoint))
    {
        label = "Next #" + (nextIndex + 1 + int(preview.inserting));
        if (nextCheckpoint.finish)
        {
            label += " FINISH";
        }
        self _previewGroup(nextCheckpoint, label, "0.2 0.6 1 1");
        self openCJ\checkpointBounce::drawSpots(nextCheckpoint);
        if (preview.checkpoint.points.size > 0)
        {
            self openCJ\checkpointBounce::drawJump(
                _center(openCJ\checkpointMoving::points(preview.checkpoint)), nextCheckpoint,
                "0.2 0.6 1 1");
        }
    }
    if (isDefined(previousCheckpoint))
    {
        if (noSelection)
        {
            self _outlineGroup(previousCheckpoint, "0.55 0.55 0.55 1");
        }
        else
        {
            self _previewGroup(previousCheckpoint, "Previous #" + (previousIndex + 1),
                               "0.55 0.55 0.55 1");
        }
        if (preview.checkpoint.points.size > 0)
        {
            self openCJ\checkpointBounce::drawJump(
                _center(openCJ\checkpointMoving::points(previousCheckpoint)), preview.checkpoint,
                "1 0.8 0 1");
        }
        else if (preview.inserting && isDefined(nextCheckpoint))
        {
            self _line(_center(openCJ\checkpointMoving::points(previousCheckpoint)),
                       _center(openCJ\checkpointMoving::points(nextCheckpoint)), "0.2 0.6 1 1");
        }
    }
    self openCJ\checkpointNetwork::drawConnections(preview.checkpoint);
    if (isDefined(self.cpc.overlap))
    {
        self _outlineGroup(self.cpc.overlap, "1 0.2 0 1");
    }
}

// Both neighbors use the same full-volume representation as the selection.
_previewGroup(checkpoint, label, color)
{
    self _outlineGroup(checkpoint, color);
    self _drawCommand("M t " + _vec(_center(openCJ\checkpointMoving::points(checkpoint))) + ";" +
                      color + ";0.8;400;" + label);
    for(i = 0; i < checkpoint.alternatives.size; i++)
    {
        self _drawCommand("M t " + _vec(_center(checkpoint.alternatives[i])) + ";" + color +
                          ";0.8;400;" + label);
    }
}

_outlineGroup(checkpoint, color)
{
    self _outline(openCJ\checkpointMoving::points(checkpoint), color,
                  openCJ\checkpointHeight::above(checkpoint));
    for (i = 0; i < checkpoint.alternatives.size; i++)
    {
        self _outline(checkpoint.alternatives[i], "1 0.2 1 1",
                      openCJ\checkpointHeight::above(checkpoint));
        if (checkpoint.points.size > 0)
        {
            self _line(_center(checkpoint.points), _center(checkpoint.alternatives[i]),
                       "1 0.2 1 1");
        }
    }
}

_center(points)
{
    center = (0, 0, 0);
    for (i = 0; i < points.size; i++)
    {
        center += points[i];
    }
    if (!points.size)
    {
        return (0, 0, 0);
    }
    return vectorScale(center, 1.0 / points.size) + (0, 0, 12);
}

_vec(coordinates)
{
    return coordinates[0] + " " + coordinates[1] + " " + coordinates[2];
}

boundedHudText(text)
{
    // Client HUD text formatting at 0x438230 silently rejects >255 characters.
    // Leave room for engine string control bytes; bound each panel block independently.
    maxPanelCharacters = 240;
    return getSubStr(text, 0, maxPanelCharacters);
}

_setPanelText(text)
{
    text = boundedHudText(text);
    if (text != self.lastText)
    {
        self setText(text);
        self.lastText = text;
    }
}

_line(startPoint, endPoint, color)
{
    // Durations count rendered frames; allow a larger group time to refresh.
    self _drawCommand("M l " + _vec(startPoint) + ";" + _vec(endPoint) + ";" + color + ";1;400");
}

_drawCommand(command)
{
    // At 64 unacknowledged commands CoD4x drops unsent disposable commands.
    // Yield small batches so snapshots can send them and receive acknowledgments.
    maxDrawCommandsPerBatch = 12;
    if (self.cpc.drawCommands >= maxDrawCommandsPerBatch)
    {
        wait 0.05;
        self.cpc.drawCommands = 0;
    }
    self SV_GameSendServerCommand(command, false);
    // Followers receive the same shapes; each client has its own command budget.
    viewers = self _editorViewers();
    for (i = 0; i < viewers.size; i++)
    {
        viewer = viewers[i];
        if (isDefined(viewer) && isDefined(viewer.cpcViewedEditor) && viewer.cpcViewedEditor == self)
        {
            viewer SV_GameSendServerCommand(command, false);
        }
    }
    self.cpc.drawCommands++;
}

// Invalid drafts still show their edges, but have no support plane for height labels.
_outline(points, color, above)
{
    if (!isDefined(above))
    {
        above = 0;
    }

    hasValidPlane = openCJ\checkpointArea::validate(points) == "";
    supportOffset = 0;
    if (hasValidPlane)
    {
        supportOffset = openCJ\checkpointArea::supportOffset(points);
    }

    height = 6 + above + supportOffset;
    if (hasValidPlane && (above > 0 || isDefined(self.cpc.heightTarget)))
    {
        center = _center(points) - (0, 0, 12);
        upperLabel = center + (0, 0, 4 + supportOffset + above);
        baseLabel = center - (0, 0, 2);
        self _drawCommand("M t " + _vec(upperLabel) + ";0 1 1 1;0.6;400;Upper +" + above);
        self _drawCommand("M t " + _vec(baseLabel) + ";1 0.7 0 1;0.6;400;Base");
    }

    for (i = 0; i < points.size; i++)
    {
        edgeStart = points[i] - (0, 0, 2);
        edgeEnd = points[(i + 1) % points.size] - (0, 0, 2);
        self _line(edgeStart, edgeEnd, color);
        self _line(edgeStart + (0, 0, height), edgeEnd + (0, 0, height), color);
        self _line(edgeStart, edgeStart + (0, 0, height), color);
        self _drawCommand("M t " + _vec(edgeStart + (0, 0, 10)) + ";1 1 1 1;0.6;400;" + (i + 1));
    }
}

getConfirmed(index)
{
    return _decode(self.cpc.rows[index]);
}

// Editor travel saves deliberately do not carry run IDs or checkpoint progress.
processTravelRequests()
{
    if (self openCJ\checkpointOperation::isBusy())
    {
        return;
    }
    // Teleporting inside the client-command callback can re-enter movement/VM code.
    // Match normal play: consume travel commands from the scheduled game update.
    if (isDefined(self.cpc.restoreOrigin))
    {
        savedPosition = spawnStruct();
        savedPosition.origin = self.cpc.restoreOrigin;
        savedPosition.angles = self getPlayerAngles();
        if (isDefined(self.cpc.restoreAngles))
        {
            savedPosition.angles = self.cpc.restoreAngles;
        }
        self.cpc.restoreAngles = undefined;
        self.cpc.restoreOrigin = undefined;
        self openCJ\mapBoost::cancel();
        self setoriginandangles(savedPosition.origin, savedPosition.angles);
        self setVelocity((0, 0, 0));
        self rememberPosition(savedPosition);
    }
    if (isDefined(self.eventQueue["save"]))
    {
        self savePosition();
    }
    if (isDefined(self.eventQueue["load"]))
    {
        self loadPosition(self.eventQueue["load"]);
    }
    self.eventQueue = [];
}

savePosition()
{
    if (self.sessionState != "playing" || !self isOnGround())
    {
        self iprintln("Land before saving an editor position");
        return;
    }
    savedPosition = spawnStruct();
    savedPosition.origin = self.origin;
    savedPosition.angles = self getPlayerAngles();
    self rememberPosition(savedPosition);
    self.cpc.savedPosition = savedPosition;
    if (self saveEditorDraft())
    {
        self openCJ\savePosition::printSaveSuccess();
    }
    else
    {
        self iprintln(
            "Position saved for this session, but draft write failed; use !cpc save to retry");
    }
}

// Bound session-only travel history; no run state or database writes.
rememberPosition(savedPosition)
{
    maxTravelPositions = 256;
    lastHistoryIndex = self.cpc.positions.size;
    if (lastHistoryIndex >= maxTravelPositions)
    {
        lastHistoryIndex = maxTravelPositions - 1;
    }
    for (i = lastHistoryIndex; i > 0; i--)
    {
        self.cpc.positions[i] = self.cpc.positions[i - 1];
    }
    self.cpc.positions[0] = savedPosition;
    self.cpc.travelIndex = 0;
}

loadPosition(backwardsAmount)
{
    // During a database operation self.cpc may be another draft without positions.
    if (self openCJ\checkpointOperation::isBusy())
    {
        return false;
    }
    if (!isDefined(self.cpc.travelIndex) || backwardsAmount == 0)
    {
        self.cpc.travelIndex = 0;
    }
    positionIndex = self.cpc.travelIndex + backwardsAmount;
    if (positionIndex < 0)
    {
        positionIndex = 0;
    }
    savedPosition = self.cpc.positions[positionIndex];
    if (!isDefined(savedPosition))
    {
        savedPosition =
            self openCJ\savePosition::getSavedPosition(positionIndex - self.cpc.positions.size);
    }
    if (!isDefined(savedPosition))
    {
        self iprintln("No editor position saved in this slot");
        return false;
    }
    self.cpc.travelIndex = positionIndex;
    self openCJ\mapBoost::cancel();
    self setoriginandangles(savedPosition.origin, savedPosition.angles);
    self setVelocity((0, 0, 0));
    self openCJ\savePosition::printLoadSuccess();
    return true;
}
