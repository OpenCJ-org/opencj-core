// OpenCJ's jump builder on mp_ocj_builder: a continuous route with shared endpoints,
// edited by one workshop owner. It saves layouts to files and opens a menu, which map
// scripts may not do, so it runs here instead of in the map's own script (which the
// tracked override maps/mp/mp_ocj_builder.gsc replaces). openCJ\jumpBuilder starts it
// and decides who may edit.
start()
{
    if (!isOpenCJWorkshop())
    {
        return;
    }
    precacheMenu("ocj_builder_keys");
    start = getEntArray("builder_start", "targetname");
    bounce = getEntArray("builder_bounce", "targetname");
    landing = getEntArray("builder_landing", "targetname");
    if (start.size != 1 || bounce.size != 1 || landing.size != 1)
    {
        printf("Builder requires one authored brush for each jump piece.\n");
        return;
    }
    level.builder = spawnStruct();
    level.builder.start = start[0];
    level.builder.bounce = bounce[0];
    level.builder.landing = landing[0];
    level.builder.startBase = start[0].origin;
    level.builder.bounceBase = bounce[0].origin;
    level.builder.landingBase = landing[0].origin;
    level.builder.seatNumber = 0;
    level.builder.revision = 0;
    level.builder.offsets = offsets((0, 0, 0), (0, 0, 0));
    openCJ\builder\route::init();
    if (isOpenCJWorkshop())
    {
        level.openCJBuilderCommand = ::openCJCommand;
        level.openCJBuilderLeave = ::endSession;
        level thread recoverPublicFalls();
    }
    printf("Builder arena ready.\n");
}

isOpenCJWorkshop()
{
    return getCvar("mapname") == "mp_ocj_builder" && getCvar("g_gametype") == "cj";
}

offsets(bounce, landing, start)
{
    layout = spawnStruct();
    layout.bounce = bounce;
    layout.landing = landing;
    layout.start = (0, 0, 0);
    if (isDefined(start))
    {
        layout.start = start;
    }
    return layout;
}

// Each brush has its own editing bounds. Crossing another piece along X is
// allowed: turned jumps and temporary intermediate layouts need independent movement.
validLayout(layout)
{
    editor = level.builder;
    start = openCJ\builder\route::pieceState(editor.start.shape, editor.start.turns, editor.startBase + layout.start);
    bounce = openCJ\builder\route::pieceState(editor.bounce.shape, editor.bounce.turns, editor.bounceBase + layout.bounce);
    landing = openCJ\builder\route::pieceState(editor.landing.shape, editor.landing.turns, editor.landingBase + layout.landing);
    return openCJ\builder\route::validPiece(start, false) &&
           openCJ\builder\route::validPiece(bounce, true) &&
           openCJ\builder\route::validPiece(landing, false);
}

mayEdit()
{
    if (!isDefined(self) || !isPlayer(self) || !isDefined(level.builder))
    {
        return false;
    }
    if (!isOpenCJWorkshop() || !isDefined(level.openCJBuilderCanEdit))
    {
        return false;
    }
    return self [[level.openCJBuilderCanEdit]]();
}

// Viewers share the geometry. Only ordinary fallen players are moved, with their
// existing loadout intact; the host excludes demos, noclip and other travel modes.
recoverPublicFalls()
{
    for (;;)
    {
        wait 0.2;
        if (!isDefined(level.openCJBuilderCanRecover))
        {
            continue;
        }
        players = getEntArray("player", "classname");
        for (index = 0; index < players.size; index++)
        {
            player = players[index];
            if (isDefined(level.builder.owner) && level.builder.owner == player)
            {
                continue;
            }
            if (player.origin[2] < -1472 && player [[level.openCJBuilderCanRecover]]())
            {
                player returnToPoint(level.builder.retryOrigin, level.builder.retryAngles);
            }
        }
    }
}

isOwner()
{
    if (!isDefined(self) || !isPlayer(self) || !isDefined(level.builder))
    {
        return false;
    }
    return isDefined(level.builder.owner) && level.builder.owner == self && self mayEdit();
}

beginSession()
{
    if (!self mayEdit() || isDefined(level.builder.owner))
    {
        return false;
    }
    editor = level.builder;
    editor.owner = self;
    editor.seatNumber++;
    editor.history = [];
    editor.selectedPiece = "bounce";
    editor.stepIndex = 2;
    editor.stepSizes = strTok("1 8 32 128 256", " ");
    openCJ\builder\route::bindJump();
    self builderMessage("Arrows move the selected piece along the camera view. Page Up/Down always change height.");
    self createEditorControls();
    self thread toolbarResponses();
    return true;
}

endSession(disconnecting)
{
    if (isDefined(level.builder) && isDefined(level.builder.owner) && level.builder.owner == self)
    {
        openCJ\builder\route::save("auto");
        self.builderCommandQueue = undefined;
        self stopOverview(!isDefined(disconnecting) || !disconnecting);
        // CoD4x frees a disconnecting player's native HUDs before invoking GSC.
        // The departed client also cannot receive a menu close or dvar update.
        if (isDefined(disconnecting) && disconnecting)
        {
            self.builderControls = undefined;
        }
        else
        {
            self clearEditorControls();
        }
        level.builder.owner = undefined;
        self notify("builder_session_closed");
    }
}

// The compact panel follows CPC alignment. Both headings and the legend
// use a finite vocabulary so repeated geometry edits cannot fill the string table.
createEditorControls()
{
    self.builderControls = spawnStruct();
    self updateSelectionControls();
}

builderMessage(message)
{
    // Use the host's private chat channel without depending on OpenCJ script
    // includes: this map also runs under its isolated builder gametype.
    text = "";
    for (index = 0; index < message.size && index < 360; index++)
    {
        character = getSubStr(message, index, index + 1);
        if (character != "\"" && character != "\\" && character != "\n" && character != "\r")
        {
            text += character;
        }
    }
    self SV_GameSendServerCommand("h \"^3[builder]^7 " + text + "\"", true);
}



updateSelectionControls()
{
    editor = level.builder;
    piece = "Bounce";
    if (editor.selectedPiece == "start")
    {
        piece = "Takeoff";
    }
    if (editor.selectedPiece == "landing")
    {
        piece = "Landing";
    }
    selected = openCJ\builder\route::selectedPiece();
    shapeLabel = paletteLabel(selected.shape);
    selection = piece + " " + editor.stepSizes[editor.stepIndex] + " " + selected.shape + " " + editor.activeJump + " " + editor.bounces.size;
    if (isDefined(self.builderControls.selection) && self.builderControls.selection == selection)
    {
        return;
    }
    self.builderControls.selection = selection;
    self setClientCvar("ocj_builder_selection", "Edit: " + piece);
    self setClientCvar("ocj_builder_step", editor.stepSizes[editor.stepIndex]);
    self setClientCvar("ocj_builder_piece", editor.selectedPiece);
    self setClientCvar("ocj_builder_shape", shapeLabel);
    self setClientCvar("ocj_builder_jump", "Jump " + (editor.activeJump + 1) + " / " + editor.bounces.size);
}

clearEditorControls()
{
    if (!isDefined(self.builderControls))
    {
        return;
    }
    if (isDefined(self.builderControls.openedPalette))
    {
        self closeMenu("ocj_builder_keys");
    }
    self setClientCvar("ocj_builder_selection", "");
    self setClientCvar("ocj_builder_step", "");
    self.builderControls = undefined;
}

openPalette()
{
    if (!isDefined(self.builderControls.camera))
    {
        if ((isDefined(self.noclip) && self.noclip) || self.sessionState != "playing")
        {
            self builderMessage("Return to ordinary play before opening the overview.");
            return;
        }
        camera = spawnStruct();
        camera.view = "side";
        camera.focus = "all";
        camera.zoom = 2;
        camera.returnOrigin = self.origin;
        camera.returnAngles = self getPlayerAngles();
        camera.returnWeapon = self getCurrentWeapon();
        ground = self getGroundEntity();
        if (isDefined(ground) && (ground == level.builder.start || ground == level.builder.bounce || ground == level.builder.landing))
        {
            camera.ground = ground;
            camera.groundOrigin = ground.origin;
        }
        camera.anchor = spawn("script_origin", self.origin);
        self.builderControls.camera = camera;
        self linkTo(camera.anchor, "", (0, 0, 0), (0, 0, 0));
        self disableWeapons();
        self frameOverview();
    }
    if (isDefined(self.builderControls.openedPalette))
    {
        return;
    }
    self.builderControls.openedPalette = getTime();
    if (self useButtonPressed())
    {
        self.builderControls.useConsumed = true;
    }
    self openMenu("ocj_builder_keys");
}

closeOverview()
{
    if (isDefined(self.builderControls.camera))
    {
        openCJ\builder\route::save("auto");
        self stopOverview(true);
        self.builderControls.openedPalette = undefined;
        self closeMenu("ocj_builder_keys");
    }
}

stopOverview(restore)
{
    if (!isDefined(self.builderControls) || !isDefined(self.builderControls.camera))
    {
        return;
    }
    camera = self.builderControls.camera;
    self.builderControls.camera = undefined;
    if (restore && self.sessionState == "playing" && isAlive(self))
    {
        self unlink();
        point = camera.returnOrigin;
        if (isDefined(camera.ground))
        {
            point += camera.ground.origin - camera.groundOrigin;
        }
        self returnToPoint(point, camera.returnAngles);
        self enableWeapons();
        if (camera.returnWeapon != "none" && camera.returnWeapon != "")
        {
            self switchToWeapon(camera.returnWeapon);
        }
    }
    if (isDefined(camera.anchor))
    {
        camera.anchor delete();
    }
}

changeView(action, value)
{
    camera = self.builderControls.camera;
    if (action == "view" && isSubStr(" side top jump ", " " + value + " "))
    {
        camera.view = value;
    }
    else if (action == "focus" && isSubStr(" all start bounce landing ", " " + value + " "))
    {
        camera.focus = value;
        if (value != "all")
        {
            level.builder.selectedPiece = value;
            self updateSelectionControls();
        }
    }
    else if (action == "zoom" && value == "in" && camera.zoom > 0)
    {
        camera.zoom--;
    }
    else if (action == "zoom" && value == "out" && camera.zoom < 8)
    {
        camera.zoom++;
    }
    else
    {
        return;
    }
    self frameOverview();
}

clampCoordinate(value, minimum, maximum)
{
    if (value < minimum)
    {
        return minimum;
    }
    if (value > maximum)
    {
        return maximum;
    }
    return value;
}

frameOverview()
{
    camera = self.builderControls.camera;
    editor = level.builder;
    start = editor.start.origin;
    bounce = editor.bounce.origin;
    landing = editor.landing.origin;
    // Include all three brush extents, even when the bounce is far off the
    // start-to-landing line. Keep the shot fixed as the editor nudges a piece.
    target = start;
    radius = 780;
    if (camera.focus == "all")
    {
        pieces = [];
        pieces[0] = start;
        pieces[1] = bounce;
        pieces[2] = landing;
        lo = [];
        hi = [];
        for (axis = 0; axis < 3; axis++)
        {
            lo[axis] = start[axis];
            hi[axis] = start[axis];
            for (piece = 1; piece < pieces.size; piece++)
            {
                position = pieces[piece];
                if (position[axis] < lo[axis])
                {
                    lo[axis] = position[axis];
                }
                if (position[axis] > hi[axis])
                {
                    hi[axis] = position[axis];
                }
            }
        }
        lowCorner = (lo[0] - 512, lo[1] - 256, lo[2] - 180);
        highCorner = (hi[0] + 192, hi[1] + 256, hi[2] + 32);
        target = vectorScale(lowCorner + highCorner, 0.5);
        radius = distance(lowCorner, highCorner) * 0.79;
    }
    else if (camera.focus == "bounce")
    {
        target = bounce;
        radius = 420;
    }
    else if (camera.focus == "landing")
    {
        target = landing;
        radius = 500;
    }
    scales = strTok("40 65 100 150 225 325 450 650 900", " ");
    radius *= int(scales[camera.zoom]) * 0.01;
    direction = (0, 0.95, 0.32);
    if (camera.view == "top")
    {
        direction = (0, 0.08, 1);
    }
    // Keep +X on the right in Side view, so takeoff/bounce/landing do not
    // reverse order when a piece crosses the centerline.
    direction = (direction[0], 0 - direction[1], direction[2]);
    eye = target + vectorScale(direction, radius);
    if (camera.view == "jump")
    {
        // Stand on the takeoff at player eye height; this view is deliberately
        // fixed rather than zooming the observer off the starting platform.
        eye = jumpEye();
        target = vectorScale(bounce + landing, 0.5);
        if (camera.focus == "bounce")
        {
            target = bounce;
        }
        if (camera.focus == "landing")
        {
            target = landing;
        }
    }
    self setClientCvar("ocj_builder_view", camera.view);
    eye = (clampCoordinate(eye[0], -16256, 20352), clampCoordinate(eye[1], -16256, 16256),
           clampCoordinate(eye[2], -8064, 16256));
    // Clamp the eye in the observation room; never replace a close view with
    // a distant fallback. Repeated zoom at either limit remains stationary.
    camera.anchor.origin = eye - (0, 0, 60);
    camera.eye = eye;
    camera.angles = vectorToAngles(target - eye);
    self setPlayerAngles(camera.angles);
    self updatePieceTargets();
}

dot(left, right)
{
    return left[0] * right[0] + left[1] * right[1] + left[2] * right[2];
}

// Publish perspective ratios, not pixels: the client applies its own FOV without
// changing the player's FOV, binds or developer setting. Only the owner sees them.
updatePieceTargets()
{
    if (!isDefined(self.builderControls.camera))
    {
        return;
    }
    camera = self.builderControls.camera;
    names = strTok("start bounce landing", " ");
    for (index = 0; index < names.size; index++)
    {
        name = names[index];
        piece = level.builder.start;
        if (name == "bounce")
        {
            piece = level.builder.bounce;
        }
        else if (name == "landing")
        {
            piece = level.builder.landing;
        }
        points = pieceCorners(name);
        forward = anglesToForward(camera.angles);
        right = anglesToRight(camera.angles);
        up = anglesToUp(camera.angles);
        left = 99999;
        top = 99999;
        rightEdge = -99999;
        bottom = -99999;
        visible = true;
        for (corner = 0; corner < points.size; corner++)
        {
            relative = piece.origin + points[corner] - camera.eye;
            depth = dot(relative, forward);
            if (depth <= 8)
            {
                // A piece crossing the eye plane has no finite screen box.
                visible = false;
                break;
            }
            x = dot(relative, right) / depth;
            y = 0 - dot(relative, up) / depth;
            if (x < left)
            {
                left = x;
            }
            if (x > rightEdge)
            {
                rightEdge = x;
            }
            if (y < top)
            {
                top = y;
            }
            if (y > bottom)
            {
                bottom = y;
            }
        }
        prefix = "ocj_builder_pick_" + name;
        self setClientCvar(prefix + "_visible", visible);
        if (visible)
        {
            self setClientCvar(prefix + "_left", left);
            self setClientCvar(prefix + "_top", top);
            self setClientCvar(prefix + "_right", rightEdge);
            self setClientCvar(prefix + "_bottom", bottom);
        }
    }
}

// Local vertices of the three authored solids, including the wedge's six corners.
pieceCorners(name)
{
    piece = level.builder.start;
    if (name == "bounce")
    {
        piece = level.builder.bounce;
    }
    else if (name == "landing")
    {
        piece = level.builder.landing;
    }
    points = paletteCorners(piece.shape);
    for (index = 0; index < points.size; index++)
    {
        points[index] = rotatePoint(points[index], piece.turns);
    }
    return points;
}

rotatePoint(point, turns)
{
    for (index = 0; index < turns; index++)
    {
        point = (0 - point[1], point[0], point[2]);
    }
    return point;
}

jumpEye()
{
    piece = level.builder.start;
    local = rotatePoint(level.builder.bounce.origin - piece.origin, (4 - piece.turns) % 4);
    points = paletteCorners(piece.shape);
    first = points[0];
    halfX = abs(first[0]) - 8;
    halfY = abs(first[1]) - 8;
    if (abs(local[0]) + abs(local[1]) < 1)
    {
        local = (1, 0, 0);
    }
    scale = 99999;
    if (abs(local[0]) > 0.001)
    {
        scale = halfX / abs(local[0]);
    }
    if (abs(local[1]) > 0.001 && halfY / abs(local[1]) < scale)
    {
        scale = halfY / abs(local[1]);
    }
    edge = (local[0] * scale, local[1] * scale, 60);
    return piece.origin + rotatePoint(edge, piece.turns);
}

// Sample the owner's existing Use binding without changing the bind. A tap or
// moving attempt stays ordinary gameplay. Escape cannot rearm a held button.
updateUseShortcut()
{
    hud = self.builderControls;
    if (!self useButtonPressed())
    {
        hud.useStartedMs = undefined;
        hud.useConsumed = false;
        return;
    }
    if (isDefined(hud.useConsumed) && hud.useConsumed)
    {
        return;
    }
    if (!self onTakeoff() || lengthSquared(self getVelocity()) >= 4)
    {
        hud.useStartedMs = undefined;
        return;
    }
    nowMs = getTime();
    if (!isDefined(hud.useStartedMs))
    {
        hud.useStartedMs = nowMs;
        return;
    }
    if (nowMs - hud.useStartedMs >= 700)
    {
        self openPalette();
    }
}

monitorSession()
{
    self endon("disconnect");
    self endon("builder_session_closed");
    while (self isOwner())
    {
        if (self.sessionState == "playing")
        {
            if (!isDefined(self.builderControls.camera))
            {
                self updateUseShortcut();
            }
            if (!isDefined(self.builderControls.camera) && self.origin[2] < -1472)
            {
                self retryPosition();
            }
        }
        wait 0.1;
    }
    self endSession();
}

returnToPoint(origin, angles)
{
    self setOrigin(origin);
    self setPlayerAngles(angles);
    self setVelocity((0, 0, 0));
}

retryPosition()
{
    self returnToPoint(level.builder.retryOrigin, level.builder.retryAngles);
}

onTakeoff()
{
    piece = level.builder.start;
    relative = rotatePoint(self.origin - piece.origin, (4 - piece.turns) % 4);
    points = paletteCorners(piece.shape);
    first = points[0];
    return self isOnGround() && abs(relative[0]) <= abs(first[0]) - 16 &&
           abs(relative[1]) <= abs(first[1]) - 16 && abs(relative[2]) <= 3;
}

encodeAxes(layout)
{
    b = layout.bounce;
    l = layout.landing;
    return int(b[0]) + " " + int(b[1]) + " " + int(b[2]) + " " +
           int(l[0]) + " " + int(l[1]) + " " + int(l[2]);
}

reportLayout(label)
{
    self builderMessage(label + " r" + level.builder.revision + " | bounce " +
                  formatVector(level.builder.offsets.bounce) + " | landing " +
                  formatVector(level.builder.offsets.landing));
}

formatVector(position)
{
    return int(position[0]) + " " + int(position[1]) + " " + int(position[2]);
}

// Assigning a brush entity's origin sets a stationary trajectory and relinks
// its collision immediately. Both validated changes run in one script frame.
placePieces(layout)
{
    editor = level.builder;
    if (isDefined(editor.retryOrigin))
    {
        editor.retryOrigin += layout.start - editor.offsets.start;
    }
    editor.start.origin = editor.startBase + layout.start;
    editor.bounce.origin = editor.bounceBase + layout.bounce;
    editor.landing.origin = editor.landingBase + layout.landing;
    editor.offsets = layout;
    openCJ\builder\route::syncSpawnpoint();
}

rememberLayout()
{
    history = level.builder.history;
    capacity = 16;
    if (history.size == capacity)
    {
        for (index = 1; index < capacity; index++)
        {
            history[index - 1] = history[index];
        }
        history[capacity - 1] = undefined;
    }
    history[history.size] = openCJ\builder\route::snapshot();
    level.builder.history = history;
}

applyLayout(target, remember, label)
{
    if (!self isOwner() || self.sessionState != "playing")
    {
        return false;
    }
    if (!validLayout(target))
    {
        self builderMessage("That piece has reached the editing area boundary.");
        return false;
    }
    current = level.builder.offsets;
    if (target.start == current.start && target.bounce == current.bounce && target.landing == current.landing)
    {
        self builderMessage("Jump already has these offsets.");
        return false;
    }
    if (remember)
    {
        rememberLayout();
    }
    placePieces(target);
    openCJ\builder\route::changed();
    self updatePieceTargets();
    level.builder.revision++;
    if (label != "Edited")
    {
        self reportLayout(label);
    }
    return true;
}

undo()
{
    history = level.builder.history;
    if (!history.size)
    {
        self builderMessage("No earlier edit in this session.");
        return;
    }
    last = history.size - 1;
    changedJump = history[last].active != level.builder.activeJump;
    openCJ\builder\route::apply(history[last]);
    history[last] = undefined;
    level.builder.history = history;
    level.builder.revision++;
    openCJ\builder\route::changed();
    self openCJ\builder\route::refresh(changedJump);
}

// Limit textual digits before int() so overflowing input cannot wrap into range.
parseNumber(word, digitLimit, allowSign)
{
    if (!isDefined(word) || !word.size)
    {
        return undefined;
    }
    first = 0;
    if (allowSign && (word[0] == "-" || word[0] == "+"))
    {
        first = 1;
    }
    digits = word.size - first;
    if (digits < 1 || digits > digitLimit)
    {
        return undefined;
    }
    for (index = first; index < word.size; index++)
    {
        if (!isSubStr("0123456789", word[index]))
        {
            return undefined;
        }
    }
    return int(word);
}

parseTriple(words, first, maximum)
{
    values = [];
    for (index = 0; index < 3; index++)
    {
        value = parseNumber(words[first + index], 4, true);
        if (!isDefined(value) || abs(value) > maximum)
        {
            return undefined;
        }
        values[index] = value;
    }
    return (values[0], values[1], values[2]);
}

parseSix(line, tag, maximum)
{
    fields = strTok(line, " ");
    if (fields.size != 7 || fields[0] != tag)
    {
        return undefined;
    }
    bounce = parseTriple(fields, 1, maximum);
    landing = parseTriple(fields, 4, maximum);
    if (!isDefined(bounce) || !isDefined(landing))
    {
        return undefined;
    }
    return offsets(bounce, landing);
}

// The callback passes either individual chat words or a quoted whole chat line.
// Normalize both before deciding whether the player requested an editor action.
playerCommand(args)
{
    if (!args.size)
    {
        return;
    }
    verb = toLower(args[0]);
    if (verb == "mr" || verb == "score")
    {
        self clientCommand();
        return;
    }
    if (!self mayEdit() || self.sessionState != "playing")
    {
        return;
    }
    start = 0;
    if (verb == "say" || verb == "say_team")
    {
        start = 1;
    }
    else if (verb != "builder")
    {
        return;
    }
    // Limit reliable messages from a held bind.
    now = getTime();
    if (!isDefined(self.builderWindowMs) || now - self.builderWindowMs >= 1000)
    {
        self.builderWindowMs = now;
        self.builderCommandCount = 0;
    }
    self.builderCommandCount++;
    if (self.builderCommandCount > 12)
    {
        return;
    }
    line = "";
    for (index = start; index < args.size; index++)
    {
        if (line.size + args[index].size + 1 > 272)
        {
            self builderMessage("Builder command is too long.");
            return;
        }
        if (line.size)
        {
            line += " ";
        }
        line += args[index];
    }
    words = strTok(line, " ");
    if (!words.size)
    {
        return;
    }
    name = toLower(words[0]);
    if (start == 1)
    {
        if (name[0] != "!" && name[0] != "/")
        {
            return;
        }
        name = getSubStr(name, 1);
    }
    if (name == "builder")
    {
        words[0] = name;
        self queueEditorCommand(words);
    }
}

// The normal OpenCJ dispatcher already validated its command budget and unpacked
// chat or direct-console arguments. Never trust a client-supplied identity here.
openCJCommand(verb, arguments)
{
    if (!isOpenCJWorkshop() || !isDefined(level.builder))
    {
        return;
    }
    if (verb == "status")
    {
        if (isDefined(level.builder.owner))
        {
            if (level.builder.owner == self && self isOwner())
            {
                self reportLayout("Your jump");
            }
            else
            {
                self builderMessage("Builder editor: " + level.builder.owner.name);
            }
        }
        else
        {
            self builderMessage("Builder editor seat is available.");
        }
        return;
    }
    if (!self mayEdit())
    {
        return;
    }
    words = [];
    words[0] = verb;
    for (index = 0; index < arguments.size; index++)
    {
        words[words.size] = arguments[index];
    }
    self queueEditorCommand(words);
}

// The engine can deliver chat and menu events during network input. Only accept
// input here. Change brushes, controls and player state together on a simulation frame.
queueEditorCommand(words)
{
    if (!self mayEdit() || self.sessionState != "playing")
    {
        return;
    }
    if (!isDefined(self.builderCommandQueue))
    {
        self.builderCommandQueue = spawnStruct();
        self.builderCommandQueue.items = [];
        self.builderCommandQueue.seat = level.builder.seatNumber;
        self thread drainEditorCommands(self.builderCommandQueue);
    }
    queue = self.builderCommandQueue;
    if (queue.items.size < 16)
    {
        queue.items[queue.items.size] = words;
    }
}

drainEditorCommands(queue)
{
    self endon("disconnect");
    wait 0.05;
    if (!isDefined(self.builderCommandQueue) || self.builderCommandQueue != queue)
    {
        return;
    }
    if (queue.seat != level.builder.seatNumber)
    {
        self.builderCommandQueue = undefined;
        return;
    }
    for (index = 0; index < queue.items.size; index++)
    {
        if (!isDefined(self.builderCommandQueue) || !self mayEdit() || self.sessionState != "playing")
        {
            break;
        }
        self runEditorCommand(queue.items[index]);
    }
    self.builderCommandQueue = undefined;
}

toolbarResponses()
{
    self endon("disconnect");
    self endon("builder_session_closed");
    for (;;)
    {
        self waittill("menuresponse", menu, response);
        if (menu == "ocj_builder_keys" && self isOwner() && isDefined(self.builderControls.camera))
        {
            // The menu has no text fields. Accept only the workshop toolbar vocabulary.
            fields = strTok(response, "_");
            if (fields.size < 2 || fields.size > 3 || fields[0] != "workshop")
            {
                continue;
            }
            words = [];
            words[0] = "builder";
            for (index = 1; index < fields.size; index++)
            {
                words[words.size] = fields[index];
            }
            if (words.size >= 2 && words.size <= 3 &&
                isSubStr(" nudge arrow select step view focus zoom route shape undo retry save load export help play ", " " + words[1] + " "))
            {
                self queueEditorCommand(words);
            }
        }
    }
}

runEditorCommand(words)
{
    if (words[0] != "builder" || !self mayEdit())
    {
        return;
    }
    if (!self isOwner())
    {
        if (words.size == 2 && (toLower(words[1]) == "leave" || toLower(words[1]) == "play"))
        {
            return;
        }
        if (isDefined(level.builder.owner))
        {
            self builderMessage("Builder is in use by " + level.builder.owner.name + ".");
            return;
        }
        if (!self beginSession())
        {
            return;
        }
        self thread monitorSession();
    }
    self builderCommand(words);
}

builderCommand(words)
{
    if (words.size == 1)
    {
        self openPalette();
        return;
    }
    action = toLower(words[1]);
    if (action == "view" || action == "focus" || action == "zoom")
    {
        if (words.size == 3 && isDefined(self.builderControls.camera))
        {
            self changeView(action, toLower(words[2]));
        }
        return;
    }
    if ((action == "route" || action == "shape") && words.size == 3)
    {
        if (action == "route")
        {
            self openCJ\builder\route::navigate(toLower(words[2]));
        }
        else
        {
            self openCJ\builder\route::changeShape(toLower(words[2]));
        }
        return;
    }
    if (action == "arrow")
    {
        if (words.size == 3 && isDefined(self.builderControls.camera))
        {
            self moveInView(toLower(words[2]));
        }
        return;
    }
    if (action == "select" || action == "step")
    {
        self chooseControl(action, words);
        return;
    }
    if (action == "nudge" || action == "start" || action == "takeoff" || action == "bounce" || action == "landing")
    {
        self movePiece(action, words);
        return;
    }
    if (action == "preset" && words.size == 3 && toLower(words[2]) == "turn")
    {
        // Original offset catch. Playtesting determines its technique and difficulty.
        turningCatch = offsets((192, 0, -400), (896, 480, 80));
        self applyLayout(turningCatch, true, "Turn preset");
        return;
    }
    if (words.size != 2)
    {
        self builderMessage("Use /builder help for editor commands.");
        return;
    }
    switch (action)
    {
        case "keys":
            self openPalette();
            return;
        case "help":
            self builderMessage("Arrows follow the view: Side adjusts distance/height; Top adjusts distance/sideways.");
            self builderMessage("Page Up/Down always adjust height. The step stops at 1 and 256 units.");
            self builderMessage("Edits autosave. Previous/Next saves and switches jumps; Next adds a jump at the end.");
            self builderMessage("Landings are shared with the next takeoff. Shape arrows change the selected brush; Turn rotates 90 degrees.");
            self builderMessage("Save keeps a manual route snapshot; Restore reopens it. Export writes the entire route as a .map.");
            self builderMessage("Hold Use on takeoff or !builder keys opens controls. !builder help repeats this help.");
            return;
        case "leave":
            self endSession();
            self builderMessage("Builder controls released.");
            return;
        case "status":
            self reportLayout("Jump");
            return;
        case "mark":
            if (!self onTakeoff())
            {
                self builderMessage("Stand on the takeoff deck before marking a retry.");
                return;
            }
            self openCJ\builder\route::markRetry();
            self builderMessage("Retry position and view added to this jump's autosave.");
            return;
        case "play":
            self closeOverview();
            return;
        case "retry":
            self closeOverview();
            self retryPosition();
            return;
        case "undo":
            self undo();
            return;
        case "reset":
            self applyLayout(offsets((0, 0, 0), (0, 0, 0)), true, "Reset");
            return;
        case "export":
            self exportLayout();
            return;
        case "save":
            self saveLayout();
            return;
        case "load":
            self loadLayout();
            return;
    }
    self builderMessage("Unknown editor action. Use /builder help.");
}

chooseControl(action, words)
{
    if (words.size != 3)
    {
        self builderMessage("Use !builder select start|bounce|landing|next or !builder step 1|8|32|128|256|next|prev.");
        return;
    }
    value = toLower(words[2]);
    editor = level.builder;
    if (action == "select")
    {
        if (value == "next")
        {
            value = "start";
            if (editor.selectedPiece == "start")
            {
                value = "bounce";
            }
            if (editor.selectedPiece == "bounce")
            {
                value = "landing";
            }
        }
        if (value != "start" && value != "bounce" && value != "landing")
        {
            self builderMessage("Select takeoff (start), bounce or landing.");
            return;
        }
        editor.selectedPiece = value;
    }
    else
    {
        stepIndex = findStep(value);
        if (!isDefined(stepIndex))
        {
            self builderMessage("Step sizes: 1, 8, 32, 128 or 256 units.");
            return;
        }
        editor.stepIndex = stepIndex;
    }
    self updateSelectionControls();
}

findStep(value)
{
    editor = level.builder;
    count = editor.stepSizes.size;
    if (value == "next")
    {
        return clampCoordinate(editor.stepIndex + 1, 0, count - 1);
    }
    if (value == "prev")
    {
        return clampCoordinate(editor.stepIndex - 1, 0, count - 1);
    }
    for (index = 0; index < count; index++)
    {
        if (value == editor.stepSizes[index])
        {
            return index;
        }
    }
    return undefined;
}

moveInView(direction)
{
    camera = self.builderControls.camera;
    movement = "back";
    if (direction == "right")
    {
        movement = "forward";
    }
    else if (direction == "up" || direction == "down")
    {
        movement = direction;
        if (camera.view == "top")
        {
            movement = "left";
            if (direction == "down")
            {
                movement = "right";
            }
        }
    }
    else if (direction != "left")
    {
        return;
    }
    if (camera.view == "jump" && (direction == "left" || direction == "right"))
    {
        right = anglesToRight(camera.angles);
        if (direction == "left")
        {
            right = vectorScale(right, -1);
        }
        movement = "right";
        if (right[1] > 0)
        {
            movement = "left";
        }
        if (abs(right[0]) > abs(right[1]))
        {
            movement = "back";
            if (right[0] > 0)
            {
                movement = "forward";
            }
        }
    }
    self movePiece("nudge", strTok("builder nudge " + movement, " "));
}

directionOffset(direction, units)
{
    switch (direction)
    {
        case "forward":
        case "farther":
        case "further":
            return (units, 0, 0);
        case "back":
        case "backward":
        case "closer":
            return (0 - units, 0, 0);
        case "left":
            return (0, units, 0);
        case "right":
            return (0, 0 - units, 0);
        case "up":
        case "higher":
            return (0, 0, units);
        case "down":
        case "lower":
            return (0, 0, 0 - units);
    }
    return undefined;
}

movePiece(piece, words)
{
    if (piece == "nudge")
    {
        piece = level.builder.selectedPiece;
    }
    delta = undefined;
    if (words.size == 5)
    {
        delta = parseTriple(words, 2, 512);
    }
    else if (words.size == 3 || words.size == 4)
    {
        units = int(level.builder.stepSizes[level.builder.stepIndex]);
        if (words.size == 4)
        {
            units = parseNumber(words[3], 3, false);
        }
        if (isDefined(units) && units > 0 && units <= 512)
        {
            delta = directionOffset(toLower(words[2]), units);
        }
    }
    if (!isDefined(delta))
    {
        self builderMessage("Use !builder " + piece + " forward|back|left|right|up|down [1-512].");
        return;
    }
    current = level.builder.offsets;
    target = offsets(current.bounce, current.landing, current.start);
    if (piece == "start" || piece == "takeoff")
    {
        target.start += delta;
    }
    else if (piece == "bounce")
    {
        target.bounce += delta;
    }
    else
    {
        target.landing += delta;
    }
    self applyLayout(target, true, "Edited");
}

// A complete saved layout contains exactly three LF-terminated records.
readRecord(path)
{
    if (!FS_TestFile(path))
    {
        return undefined;
    }
    file = FS_FOpen(path, "read");
    if (!file)
    {
        return undefined;
    }
    record = spawnStruct();
    record.header = FS_ReadLine(file);
    record.body = FS_ReadLine(file);
    record.trailer = FS_ReadLine(file);
    extra = FS_ReadLine(file);
    FS_FClose(file);
    if (!isDefined(record.header) || !isDefined(record.body) || !isDefined(record.trailer))
    {
        return undefined;
    }
    if (isDefined(extra))
    {
        return undefined;
    }
    return record;
}

readSaved(path)
{
    record = readRecord(path);
    if (!isDefined(record))
    {
        return undefined;
    }
    header = strTok(record.header, " ");
    if (header.size != 2 || (header[0] != "OCJL1" && header[0] != "OCJL2"))
    {
        return undefined;
    }
    serial = parseNumber(header[1], 9, false);
    if (!isDefined(serial) || serial < 1 || record.trailer != "END " + serial)
    {
        return undefined;
    }
    layout = undefined;
    if (header[0] == "OCJL1")
    {
        layout = parseSix(record.body, "STATE", 9999);
    }
    else
    {
        fields = strTok(record.body, " ");
        if (fields.size == 10 && fields[0] == "STATE")
        {
            bounce = parseTriple(fields, 1, 9999);
            landing = parseTriple(fields, 4, 9999);
            start = parseTriple(fields, 7, 9999);
            if (isDefined(bounce) && isDefined(landing) && isDefined(start))
            {
                layout = offsets(bounce, landing, start);
            }
        }
    }
    if (!isDefined(layout) || !validLayout(layout))
    {
        return undefined;
    }
    saved = spawnStruct();
    saved.serial = serial;
    saved.layout = layout;
    saved.path = path;
    return saved;
}

latestSave()
{
    a = readSaved("builder/layout-a.txt");
    b = readSaved("builder/layout-b.txt");
    if (isDefined(b) && (!isDefined(a) || b.serial > a.serial))
    {
        return b;
    }
    return a;
}

// The previously valid slot survives a short write, failed close or stopped server.
saveLayout()
{
    if (openCJ\builder\route::save("save"))
    {
        self builderMessage("Route snapshot saved on this server. Restore reopens it; autosave continues separately.");
    }
    else
    {
        self builderMessage("Could not verify the manual route snapshot. Previous complete save is preserved.");
    }
}

loadLayout()
{
    self openCJ\builder\route::restore();
}

encodeLayout(layout)
{
    return encodeAxes(layout) + " " + formatVector(layout.start);
}

// Generated prefabLines shares the author's brush definition with the compiled
// arena. Export is private server storage: no player text becomes a filename.
exportLayout()
{
    editor = level.builder;
    signature = editor.revision;
    if (isDefined(editor.lastExportLayout) && editor.lastExportLayout == signature)
    {
        self builderMessage("Already exported this layout: route-" + editor.lastExportId + ".map");
        return;
    }
    if (isDefined(editor.lastExportMs) && getTime() - editor.lastExportMs < 3000)
    {
        self builderMessage("Please wait a moment before exporting another layout.");
        return;
    }
    editor.lastExportMs = getTime();
    // Bound disk growth without ever deleting or overwriting an accepted export.
    exportId = 1;
    while (exportId <= 256 && FS_TestFile("builder/exports/route-" + exportId + ".map"))
    {
        exportId++;
    }
    if (exportId > 256)
    {
        self builderMessage("Export storage is full. Ask the operator to archive the 256 files.");
        return;
    }
    path = "builder/exports/route-" + exportId + ".map";
    lines = openCJ\builder\route::prefab();
    file = FS_FOpen(path, "write");
    if (!file)
    {
        self builderMessage("Export failed: server could not create the file.");
        return;
    }
    written = true;
    for (index = 0; index < lines.size && written; index++)
    {
        written = FS_WriteLine(file, lines[index]);
    }
    FS_FClose(file);
    if (!written || !verifyExport(path, lines))
    {
        self builderMessage("Export could not be verified. Previous exports are preserved.");
        return;
    }
    editor.lastExportLayout = signature;
    editor.lastExportId = exportId;
    self builderMessage("Exported builder/exports/route-" + exportId + ".map on the server.");
}

verifyExport(path, lines)
{
    file = FS_FOpen(path, "read");
    if (!file)
    {
        return false;
    }
    matches = true;
    for (index = 0; index < lines.size; index++)
    {
        line = FS_ReadLine(file);
        if (!isDefined(line) || line != lines[index])
        {
            matches = false;
            break;
        }
    }
    extra = FS_ReadLine(file);
    FS_FClose(file);
    return matches && !isDefined(extra);
}

prefabPlane(first, second, third, material)
{
    return "( " + formatVector(first) + " ) ( " + formatVector(second) + " ) ( " +
           formatVector(third) + " ) " + material +
           " 128 128 0 0 0 0 lightmap_gray 16384 16384 0 0 0 0";
}

prefabLines(layout)
{
    lines = [];
    lines[lines.size] = "iwmap 4";
    lines[lines.size] = "\"000_Global\" flags active";
    lines[lines.size] = "{";
    lines[lines.size] = "\"classname\" \"worldspawn\"";
    lines[lines.size] = "{";
    lines[lines.size] = prefabPlane(
        (-1024, -256, 704) + layout.start, (0, -256, 704) + layout.start, (0, 256, 704) + layout.start, "case512grey");
    lines[lines.size] = prefabPlane(
        (-1024, -256, 768) + layout.start, (-1024, 256, 768) + layout.start, (0, 256, 768) + layout.start, "ch_woodpaint_white01");
    lines[lines.size] = prefabPlane(
        (-1024, -256, 704) + layout.start, (0, -256, 768) + layout.start, (0, -256, 704) + layout.start, "case512grey");
    lines[lines.size] = prefabPlane(
        (0, -256, 704) + layout.start, (0, -256, 768) + layout.start, (0, 256, 768) + layout.start, "case512grey");
    lines[lines.size] = prefabPlane(
        (0, 256, 704) + layout.start, (0, 256, 768) + layout.start, (-1024, 256, 768) + layout.start, "case512grey");
    lines[lines.size] = prefabPlane(
        (-1024, 256, 704) + layout.start, (-1024, 256, 768) + layout.start, (-1024, -256, 768) + layout.start, "case512grey");
    lines[lines.size] = "}";
    lines[lines.size] = "{";
    lines[lines.size] = prefabPlane(
        (432, -96, 176) + layout.bounce, (528, -96, 176) + layout.bounce, (528, 96, 176) + layout.bounce, "case512grey");
    lines[lines.size] = prefabPlane(
        (432, -96, 176) + layout.bounce, (432, 96, 176) + layout.bounce, (528, 96, 464) + layout.bounce, "case512orange");
    lines[lines.size] = prefabPlane(
        (432, -96, 176) + layout.bounce, (528, -96, 464) + layout.bounce, (528, -96, 176) + layout.bounce, "case512grey");
    lines[lines.size] = prefabPlane(
        (528, -96, 176) + layout.bounce, (528, -96, 464) + layout.bounce, (528, 96, 464) + layout.bounce, "case512grey");
    lines[lines.size] = prefabPlane(
        (528, 96, 176) + layout.bounce, (528, 96, 464) + layout.bounce, (432, 96, 176) + layout.bounce, "case512grey");
    lines[lines.size] = "}";
    lines[lines.size] = "{";
    lines[lines.size] = prefabPlane(
        (960, -128, 528) + layout.landing, (1344, -128, 528) + layout.landing, (1344, 128, 528) + layout.landing, "case512grey");
    lines[lines.size] = prefabPlane(
        (960, -128, 592) + layout.landing, (960, 128, 592) + layout.landing, (1344, 128, 592) + layout.landing, "case512green");
    lines[lines.size] = prefabPlane(
        (960, -128, 528) + layout.landing, (1344, -128, 592) + layout.landing, (1344, -128, 528) + layout.landing, "case512grey");
    lines[lines.size] = prefabPlane(
        (1344, -128, 528) + layout.landing, (1344, -128, 592) + layout.landing, (1344, 128, 592) + layout.landing, "case512grey");
    lines[lines.size] = prefabPlane(
        (1344, 128, 528) + layout.landing, (1344, 128, 592) + layout.landing, (960, 128, 592) + layout.landing, "case512grey");
    lines[lines.size] = prefabPlane(
        (960, 128, 528) + layout.landing, (960, 128, 592) + layout.landing, (960, -128, 592) + layout.landing, "case512grey");
    lines[lines.size] = "}";
    lines[lines.size] = "}";
    return lines;
}

paletteLabel(shape)
{
    switch (shape)
    {
        case 0:
            return "Run-up deck";
        case 1:
            return "Standard deck";
        case 2:
            return "Small deck";
        case 3:
            return "Square deck";
        case 4:
            return "Wide deck";
        case 5:
            return "Original ramp";
        case 6:
            return "Low ramp";
        case 7:
            return "Standard ramp";
        case 8:
            return "Wide ramp";
        case 9:
            return "Tall ramp";
        case 10:
            return "Tiny ramp";
        case 11:
            return "Long ramp";
        case 12:
            return "Backed ramp";
        case 13:
            return "Left corner";
        case 14:
            return "Right corner";
        case 15:
            return "Channel";
        case 16:
            return "Wall bounce";
    }
    return "Unknown";
}

paletteCorners(shape)
{
    points = [];
    switch (shape)
    {
        case 0:
            points[points.size] = (-512, -256, -64);
            points[points.size] = (-512, -256, 0);
            points[points.size] = (-512, 256, -64);
            points[points.size] = (-512, 256, 0);
            points[points.size] = (512, -256, -64);
            points[points.size] = (512, -256, 0);
            points[points.size] = (512, 256, -64);
            points[points.size] = (512, 256, 0);
            break;
        case 1:
            points[points.size] = (-192, -128, -64);
            points[points.size] = (-192, -128, 0);
            points[points.size] = (-192, 128, -64);
            points[points.size] = (-192, 128, 0);
            points[points.size] = (192, -128, -64);
            points[points.size] = (192, -128, 0);
            points[points.size] = (192, 128, -64);
            points[points.size] = (192, 128, 0);
            break;
        case 2:
            points[points.size] = (-64, -64, -32);
            points[points.size] = (-64, -64, 0);
            points[points.size] = (-64, 64, -32);
            points[points.size] = (-64, 64, 0);
            points[points.size] = (64, -64, -32);
            points[points.size] = (64, -64, 0);
            points[points.size] = (64, 64, -32);
            points[points.size] = (64, 64, 0);
            break;
        case 3:
            points[points.size] = (-128, -128, -32);
            points[points.size] = (-128, -128, 0);
            points[points.size] = (-128, 128, -32);
            points[points.size] = (-128, 128, 0);
            points[points.size] = (128, -128, -32);
            points[points.size] = (128, -128, 0);
            points[points.size] = (128, 128, -32);
            points[points.size] = (128, 128, 0);
            break;
        case 4:
            points[points.size] = (-256, -256, -64);
            points[points.size] = (-256, -256, 0);
            points[points.size] = (-256, 256, -64);
            points[points.size] = (-256, 256, 0);
            points[points.size] = (256, -256, -64);
            points[points.size] = (256, -256, 0);
            points[points.size] = (256, 256, -64);
            points[points.size] = (256, 256, 0);
            break;
        case 5:
            points[points.size] = (-48, -96, -144);
            points[points.size] = (-48, 96, -144);
            points[points.size] = (48, -96, -144);
            points[points.size] = (48, -96, 144);
            points[points.size] = (48, 96, -144);
            points[points.size] = (48, 96, 144);
            break;
        case 6:
            points[points.size] = (-16, -64, -50);
            points[points.size] = (-16, 64, -50);
            points[points.size] = (16, -64, -50);
            points[points.size] = (16, -64, 50);
            points[points.size] = (16, 64, -50);
            points[points.size] = (16, 64, 50);
            break;
        case 7:
            points[points.size] = (-32, -128, -100);
            points[points.size] = (-32, 128, -100);
            points[points.size] = (32, -128, -100);
            points[points.size] = (32, -128, 100);
            points[points.size] = (32, 128, -100);
            points[points.size] = (32, 128, 100);
            break;
        case 8:
            points[points.size] = (-32, -256, -100);
            points[points.size] = (-32, 256, -100);
            points[points.size] = (32, -256, -100);
            points[points.size] = (32, -256, 100);
            points[points.size] = (32, 256, -100);
            points[points.size] = (32, 256, 100);
            break;
        case 9:
            points[points.size] = (-48, -128, -150);
            points[points.size] = (-48, 128, -150);
            points[points.size] = (48, -128, -150);
            points[points.size] = (48, -128, 150);
            points[points.size] = (48, 128, -150);
            points[points.size] = (48, 128, 150);
            break;
        case 10:
            points[points.size] = (-16, -16, -50);
            points[points.size] = (-16, 16, -50);
            points[points.size] = (16, -16, -50);
            points[points.size] = (16, -16, 50);
            points[points.size] = (16, 16, -50);
            points[points.size] = (16, 16, 50);
            break;
        case 11:
            points[points.size] = (-16, -448, -50);
            points[points.size] = (-16, 448, -50);
            points[points.size] = (16, -448, -50);
            points[points.size] = (16, -448, 50);
            points[points.size] = (16, 448, -50);
            points[points.size] = (16, 448, 50);
            break;
        case 12:
            points[points.size] = (-32, -128, -100);
            points[points.size] = (-32, 128, -100);
            points[points.size] = (32, -128, -100);
            points[points.size] = (32, -128, 100);
            points[points.size] = (32, -128, 132);
            points[points.size] = (32, 128, -100);
            points[points.size] = (32, 128, 100);
            points[points.size] = (32, 128, 132);
            points[points.size] = (40, -128, -100);
            points[points.size] = (40, -128, 132);
            points[points.size] = (40, 128, -100);
            points[points.size] = (40, 128, 132);
            break;
        case 13:
            points[points.size] = (-32, -128, -100);
            points[points.size] = (-32, 128, -100);
            points[points.size] = (-32, 128, 132);
            points[points.size] = (-32, 136, -100);
            points[points.size] = (-32, 136, 132);
            points[points.size] = (32, -128, -100);
            points[points.size] = (32, -128, 100);
            points[points.size] = (32, -128, 132);
            points[points.size] = (32, 128, -100);
            points[points.size] = (32, 128, 100);
            points[points.size] = (32, 128, 132);
            points[points.size] = (40, -128, -100);
            points[points.size] = (40, -128, 132);
            points[points.size] = (40, 128, -100);
            points[points.size] = (40, 128, 132);
            points[points.size] = (40, 136, -100);
            points[points.size] = (40, 136, 132);
            break;
        case 14:
            points[points.size] = (-32, -136, -100);
            points[points.size] = (-32, -136, 132);
            points[points.size] = (-32, -128, -100);
            points[points.size] = (-32, -128, 132);
            points[points.size] = (-32, 128, -100);
            points[points.size] = (32, -128, -100);
            points[points.size] = (32, -128, 100);
            points[points.size] = (32, -128, 132);
            points[points.size] = (32, 128, -100);
            points[points.size] = (32, 128, 100);
            points[points.size] = (32, 128, 132);
            points[points.size] = (40, -136, -100);
            points[points.size] = (40, -136, 132);
            points[points.size] = (40, -128, -100);
            points[points.size] = (40, -128, 132);
            points[points.size] = (40, 128, -100);
            points[points.size] = (40, 128, 132);
            break;
        case 15:
            points[points.size] = (-32, -136, -100);
            points[points.size] = (-32, -136, 132);
            points[points.size] = (-32, -128, -100);
            points[points.size] = (-32, -128, 132);
            points[points.size] = (-32, 128, -100);
            points[points.size] = (-32, 128, 132);
            points[points.size] = (-32, 136, -100);
            points[points.size] = (-32, 136, 132);
            points[points.size] = (32, -128, -100);
            points[points.size] = (32, -128, 100);
            points[points.size] = (32, -128, 132);
            points[points.size] = (32, 128, -100);
            points[points.size] = (32, 128, 100);
            points[points.size] = (32, 128, 132);
            points[points.size] = (40, -136, -100);
            points[points.size] = (40, -136, 132);
            points[points.size] = (40, -128, -100);
            points[points.size] = (40, -128, 132);
            points[points.size] = (40, 128, -100);
            points[points.size] = (40, 128, 132);
            points[points.size] = (40, 136, -100);
            points[points.size] = (40, 136, 132);
            break;
        case 16:
            points[points.size] = (-16, -448, -50);
            points[points.size] = (-16, 448, -50);
            points[points.size] = (16, -448, -50);
            points[points.size] = (16, -448, 50);
            points[points.size] = (16, -448, 462);
            points[points.size] = (16, 448, -50);
            points[points.size] = (16, 448, 50);
            points[points.size] = (16, 448, 462);
            points[points.size] = (24, -448, -50);
            points[points.size] = (24, -448, 462);
            points[points.size] = (24, 448, -50);
            points[points.size] = (24, 448, 462);
            break;
    }
    return points;
}

paletteLines(shape, origin, turns)
{
    lines = [];
    switch (shape)
    {
        case 0:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-512, -256, -64), turns) + origin, rotatePoint((512, -256, -64), turns) + origin, rotatePoint((512, 256, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-512, -256, 0), turns) + origin, rotatePoint((-512, 256, 0), turns) + origin, rotatePoint((512, 256, 0), turns) + origin, "ch_woodpaint_white01");
            lines[lines.size] = prefabPlane(
                rotatePoint((-512, -256, -64), turns) + origin, rotatePoint((512, -256, 0), turns) + origin, rotatePoint((512, -256, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((512, -256, -64), turns) + origin, rotatePoint((512, -256, 0), turns) + origin, rotatePoint((512, 256, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((512, 256, -64), turns) + origin, rotatePoint((512, 256, 0), turns) + origin, rotatePoint((-512, 256, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-512, 256, -64), turns) + origin, rotatePoint((-512, 256, 0), turns) + origin, rotatePoint((-512, -256, 0), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 1:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-192, -128, -64), turns) + origin, rotatePoint((192, -128, -64), turns) + origin, rotatePoint((192, 128, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-192, -128, 0), turns) + origin, rotatePoint((-192, 128, 0), turns) + origin, rotatePoint((192, 128, 0), turns) + origin, "case512green");
            lines[lines.size] = prefabPlane(
                rotatePoint((-192, -128, -64), turns) + origin, rotatePoint((192, -128, 0), turns) + origin, rotatePoint((192, -128, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((192, -128, -64), turns) + origin, rotatePoint((192, -128, 0), turns) + origin, rotatePoint((192, 128, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((192, 128, -64), turns) + origin, rotatePoint((192, 128, 0), turns) + origin, rotatePoint((-192, 128, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-192, 128, -64), turns) + origin, rotatePoint((-192, 128, 0), turns) + origin, rotatePoint((-192, -128, 0), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 2:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-64, -64, -32), turns) + origin, rotatePoint((64, -64, -32), turns) + origin, rotatePoint((64, 64, -32), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-64, -64, 0), turns) + origin, rotatePoint((-64, 64, 0), turns) + origin, rotatePoint((64, 64, 0), turns) + origin, "ch_woodpaint_white01");
            lines[lines.size] = prefabPlane(
                rotatePoint((-64, -64, -32), turns) + origin, rotatePoint((64, -64, 0), turns) + origin, rotatePoint((64, -64, -32), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((64, -64, -32), turns) + origin, rotatePoint((64, -64, 0), turns) + origin, rotatePoint((64, 64, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((64, 64, -32), turns) + origin, rotatePoint((64, 64, 0), turns) + origin, rotatePoint((-64, 64, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-64, 64, -32), turns) + origin, rotatePoint((-64, 64, 0), turns) + origin, rotatePoint((-64, -64, 0), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 3:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-128, -128, -32), turns) + origin, rotatePoint((128, -128, -32), turns) + origin, rotatePoint((128, 128, -32), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-128, -128, 0), turns) + origin, rotatePoint((-128, 128, 0), turns) + origin, rotatePoint((128, 128, 0), turns) + origin, "ch_woodpaint_white01");
            lines[lines.size] = prefabPlane(
                rotatePoint((-128, -128, -32), turns) + origin, rotatePoint((128, -128, 0), turns) + origin, rotatePoint((128, -128, -32), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((128, -128, -32), turns) + origin, rotatePoint((128, -128, 0), turns) + origin, rotatePoint((128, 128, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((128, 128, -32), turns) + origin, rotatePoint((128, 128, 0), turns) + origin, rotatePoint((-128, 128, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-128, 128, -32), turns) + origin, rotatePoint((-128, 128, 0), turns) + origin, rotatePoint((-128, -128, 0), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 4:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-256, -256, -64), turns) + origin, rotatePoint((256, -256, -64), turns) + origin, rotatePoint((256, 256, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-256, -256, 0), turns) + origin, rotatePoint((-256, 256, 0), turns) + origin, rotatePoint((256, 256, 0), turns) + origin, "ch_woodpaint_white01");
            lines[lines.size] = prefabPlane(
                rotatePoint((-256, -256, -64), turns) + origin, rotatePoint((256, -256, 0), turns) + origin, rotatePoint((256, -256, -64), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((256, -256, -64), turns) + origin, rotatePoint((256, -256, 0), turns) + origin, rotatePoint((256, 256, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((256, 256, -64), turns) + origin, rotatePoint((256, 256, 0), turns) + origin, rotatePoint((-256, 256, 0), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-256, 256, -64), turns) + origin, rotatePoint((-256, 256, 0), turns) + origin, rotatePoint((-256, -256, 0), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 5:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -96, -144), turns) + origin, rotatePoint((48, -96, -144), turns) + origin, rotatePoint((48, 96, -144), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -96, -144), turns) + origin, rotatePoint((-48, 96, -144), turns) + origin, rotatePoint((48, 96, 144), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -96, -144), turns) + origin, rotatePoint((48, -96, 144), turns) + origin, rotatePoint((48, -96, -144), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((48, -96, -144), turns) + origin, rotatePoint((48, -96, 144), turns) + origin, rotatePoint((48, 96, 144), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((48, 96, -144), turns) + origin, rotatePoint((48, 96, 144), turns) + origin, rotatePoint((-48, 96, -144), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 6:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -64, -50), turns) + origin, rotatePoint((16, -64, -50), turns) + origin, rotatePoint((16, 64, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -64, -50), turns) + origin, rotatePoint((-16, 64, -50), turns) + origin, rotatePoint((16, 64, 50), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -64, -50), turns) + origin, rotatePoint((16, -64, 50), turns) + origin, rotatePoint((16, -64, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -64, -50), turns) + origin, rotatePoint((16, -64, 50), turns) + origin, rotatePoint((16, 64, 50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, 64, -50), turns) + origin, rotatePoint((16, 64, 50), turns) + origin, rotatePoint((-16, 64, -50), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 7:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 8:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -256, -100), turns) + origin, rotatePoint((32, -256, -100), turns) + origin, rotatePoint((32, 256, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -256, -100), turns) + origin, rotatePoint((-32, 256, -100), turns) + origin, rotatePoint((32, 256, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -256, -100), turns) + origin, rotatePoint((32, -256, 100), turns) + origin, rotatePoint((32, -256, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -256, -100), turns) + origin, rotatePoint((32, -256, 100), turns) + origin, rotatePoint((32, 256, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 256, -100), turns) + origin, rotatePoint((32, 256, 100), turns) + origin, rotatePoint((-32, 256, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 9:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -128, -150), turns) + origin, rotatePoint((48, -128, -150), turns) + origin, rotatePoint((48, 128, -150), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -128, -150), turns) + origin, rotatePoint((-48, 128, -150), turns) + origin, rotatePoint((48, 128, 150), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-48, -128, -150), turns) + origin, rotatePoint((48, -128, 150), turns) + origin, rotatePoint((48, -128, -150), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((48, -128, -150), turns) + origin, rotatePoint((48, -128, 150), turns) + origin, rotatePoint((48, 128, 150), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((48, 128, -150), turns) + origin, rotatePoint((48, 128, 150), turns) + origin, rotatePoint((-48, 128, -150), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 10:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -16, -50), turns) + origin, rotatePoint((16, -16, -50), turns) + origin, rotatePoint((16, 16, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -16, -50), turns) + origin, rotatePoint((-16, 16, -50), turns) + origin, rotatePoint((16, 16, 50), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -16, -50), turns) + origin, rotatePoint((16, -16, 50), turns) + origin, rotatePoint((16, -16, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -16, -50), turns) + origin, rotatePoint((16, -16, 50), turns) + origin, rotatePoint((16, 16, 50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, 16, -50), turns) + origin, rotatePoint((16, 16, 50), turns) + origin, rotatePoint((-16, 16, -50), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 11:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((16, -448, -50), turns) + origin, rotatePoint((16, 448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((-16, 448, -50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((16, -448, 50), turns) + origin, rotatePoint((16, -448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -448, -50), turns) + origin, rotatePoint((16, -448, 50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, 448, -50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, rotatePoint((-16, 448, -50), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 12:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 13:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 136, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, 132), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 136, -100), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 136, -100), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, rotatePoint((-32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 14:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, -100), turns) + origin, rotatePoint((40, -136, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, 132), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, -100), turns) + origin, rotatePoint((40, -136, 132), turns) + origin, rotatePoint((40, -136, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -136, -100), turns) + origin, rotatePoint((40, -136, 132), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, rotatePoint((-32, -136, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 15:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((32, -128, 100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 100), turns) + origin, rotatePoint((-32, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((32, 128, -100), turns) + origin, rotatePoint((32, 128, 132), turns) + origin, rotatePoint((32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 136, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, 132), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((40, 128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 128, -100), turns) + origin, rotatePoint((40, 128, 132), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, 136, -100), turns) + origin, rotatePoint((40, 136, 132), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, 136, -100), turns) + origin, rotatePoint((-32, 136, 132), turns) + origin, rotatePoint((-32, 128, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, -100), turns) + origin, rotatePoint((40, -136, -100), turns) + origin, rotatePoint((40, -128, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, 132), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -136, -100), turns) + origin, rotatePoint((40, -136, 132), turns) + origin, rotatePoint((40, -136, -100), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -136, -100), turns) + origin, rotatePoint((40, -136, 132), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((40, -128, -100), turns) + origin, rotatePoint((40, -128, 132), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-32, -128, -100), turns) + origin, rotatePoint((-32, -128, 132), turns) + origin, rotatePoint((-32, -136, 132), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
        case 16:
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((16, -448, -50), turns) + origin, rotatePoint((16, 448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((-16, 448, -50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, "case512orange");
            lines[lines.size] = prefabPlane(
                rotatePoint((-16, -448, -50), turns) + origin, rotatePoint((16, -448, 50), turns) + origin, rotatePoint((16, -448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -448, -50), turns) + origin, rotatePoint((16, -448, 50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, 448, -50), turns) + origin, rotatePoint((16, 448, 50), turns) + origin, rotatePoint((-16, 448, -50), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            lines[lines.size] = "{";
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -448, -50), turns) + origin, rotatePoint((24, -448, -50), turns) + origin, rotatePoint((24, 448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -448, 462), turns) + origin, rotatePoint((16, 448, 462), turns) + origin, rotatePoint((24, 448, 462), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, -448, -50), turns) + origin, rotatePoint((24, -448, 462), turns) + origin, rotatePoint((24, -448, -50), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((24, -448, -50), turns) + origin, rotatePoint((24, -448, 462), turns) + origin, rotatePoint((24, 448, 462), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((24, 448, -50), turns) + origin, rotatePoint((24, 448, 462), turns) + origin, rotatePoint((16, 448, 462), turns) + origin, "case512grey");
            lines[lines.size] = prefabPlane(
                rotatePoint((16, 448, -50), turns) + origin, rotatePoint((16, 448, 462), turns) + origin, rotatePoint((16, -448, 462), turns) + origin, "case512grey");
            lines[lines.size] = "}";
            break;
    }
    return lines;
}
