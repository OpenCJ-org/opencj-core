// Shared endpoints, palette models and verified alternating route snapshots.
// No player-provided path, account data or remote execution enters this module.
init()
{
    editor = level.builder;
    editor.templates = [];
    editor.templates[0] = editor.start;
    editor.templates[1] = editor.landing;
    editor.templates[5] = editor.bounce;
    for (shape = 0; shape < 17; shape++)
    {
        if (shape != 0 && shape != 1 && shape != 5)
        {
            editor.templates[shape] = getEnt("builder_shape_" + shape, "targetname");
        }
        editor.templates[shape].shape = shape;
        editor.templates[shape].turns = 0;
        editor.templates[shape] hide();
        editor.templates[shape].origin = (-14336, -14336 + shape * 768, -4096);
    }
    editor.platforms = [];
    editor.bounces = [];
    editor.retries = [];
    editor.activeJump = 0;
    state = spawnStruct();
    state.active = 0;
    state.platforms = [];
    state.bounces = [];
    state.retries = [];
    state.platforms[0] = pieceState(0, 0, editor.startBase);
    state.platforms[1] = pieceState(1, 0, editor.landingBase);
    state.bounces[0] = pieceState(5, 0, editor.bounceBase);
    state.retries[0] = defaultRetry(state.platforms[0]);
    saved = latest("auto");
    if (!isDefined(saved))
    {
        saved = latest("save");
    }
    if (isDefined(saved))
    {
        state = saved.state;
    }
    else
    {
        legacy = openCJ\builder\workshop::latestSave();
        if (isDefined(legacy))
        {
            state.platforms[0].origin += legacy.layout.start;
            state.platforms[1].origin += legacy.layout.landing;
            state.bounces[0].origin += legacy.layout.bounce;
        }
    }
    apply(state);
    editor.dirty = true;
    editor.changedAt = getTime();
    level thread autosave();
}

pieceState(shape, turns, origin)
{
    result = spawnStruct();
    result.shape = shape;
    result.turns = turns;
    result.origin = origin;
    return result;
}

defaultRetry(platform)
{
    corners = openCJ\builder\workshop::paletteCorners(platform.shape);
    first = corners[0];
    x = first[0] + 64;
    if (x > 0)
    {
        x = 0;
    }
    retry = spawnStruct();
    retry.offset = openCJ\builder\workshop::rotatePoint((x, 0, 16), platform.turns);
    retry.angles = (0, platform.turns * 90, 0);
    return retry;
}

copyRetry(retry)
{
    result = spawnStruct();
    result.offset = retry.offset;
    result.angles = retry.angles;
    return result;
}

snapshot()
{
    editor = level.builder;
    state = spawnStruct();
    state.active = editor.activeJump;
    state.platforms = [];
    state.bounces = [];
    state.retries = [];
    for (index = 0; index < editor.platforms.size; index++)
    {
        piece = editor.platforms[index];
        state.platforms[index] = pieceState(piece.shape, piece.turns, piece.origin);
    }
    for (index = 0; index < editor.bounces.size; index++)
    {
        piece = editor.bounces[index];
        state.bounces[index] = pieceState(piece.shape, piece.turns, piece.origin);
        state.retries[index] = copyRetry(editor.retries[index]);
    }
    return state;
}

setPiece(piece, state)
{
    if (!isDefined(piece))
    {
        piece = spawn("script_model", state.origin);
    }
    if (!isDefined(piece.shape) || piece.shape != state.shape)
    {
        piece cloneBrushModelToScriptModel(level.builder.templates[state.shape]);
    }
    piece.shape = state.shape;
    piece.turns = state.turns;
    piece.angles = (0, state.turns * 90, 0);
    piece.origin = state.origin;
    piece show();
    return piece;
}

apply(state)
{
    editor = level.builder;
    for (index = state.platforms.size; index < editor.platforms.size; index++)
    {
        editor.platforms[index] delete();
    }
    for (index = state.bounces.size; index < editor.bounces.size; index++)
    {
        editor.bounces[index] delete();
    }
    platforms = [];
    bounces = [];
    retries = [];
    for (index = 0; index < state.platforms.size; index++)
    {
        existing = undefined;
        if (index < editor.platforms.size)
        {
            existing = editor.platforms[index];
        }
        platforms[index] = setPiece(existing, state.platforms[index]);
        platforms[index].targetname = "builder_route_platform_" + index;
    }
    for (index = 0; index < state.bounces.size; index++)
    {
        existing = undefined;
        if (index < editor.bounces.size)
        {
            existing = editor.bounces[index];
        }
        bounces[index] = setPiece(existing, state.bounces[index]);
        bounces[index].targetname = "builder_route_bounce_" + index;
        retries[index] = copyRetry(state.retries[index]);
    }
    editor.platforms = platforms;
    editor.bounces = bounces;
    editor.retries = retries;
    editor.activeJump = state.active;
    bindJump();
}

bindJump()
{
    editor = level.builder;
    index = editor.activeJump;
    editor.start = editor.platforms[index];
    editor.bounce = editor.bounces[index];
    editor.landing = editor.platforms[index + 1];
    editor.offsets = openCJ\builder\workshop::offsets(
        editor.bounce.origin - editor.bounceBase, editor.landing.origin - editor.landingBase,
        editor.start.origin - editor.startBase);
    editor.retryOrigin = editor.start.origin + editor.retries[index].offset;
    editor.retryAngles = editor.retries[index].angles;
    syncSpawnpoint();
}

syncSpawnpoint()
{
    spawns = getEntArray("mp_dm_spawn", "classname");
    if (spawns.size)
    {
        spawns[0].origin = level.builder.retryOrigin;
        spawns[0].angles = level.builder.retryAngles;
    }
}

refresh(reposition)
{
    self.builderControls.selection = undefined;
    self openCJ\builder\workshop::updateSelectionControls();
    if (isDefined(self.builderControls.camera))
    {
        camera = self.builderControls.camera;
        if (isDefined(reposition) && reposition)
        {
            camera.returnOrigin = level.builder.retryOrigin;
            camera.returnAngles = level.builder.retryAngles;
            camera.ground = level.builder.start;
            camera.groundOrigin = level.builder.start.origin;
        }
        self openCJ\builder\workshop::frameOverview();
    }
}

changed()
{
    level.builder.dirty = true;
    level.builder.changedAt = getTime();
}

autosave()
{
    for (;;)
    {
        wait 0.5;
        editor = level.builder;
        if (editor.dirty && getTime() - editor.changedAt >= 1000)
        {
            if (!save("auto"))
            {
                printf("Builder route autosave failed; previous complete snapshot preserved.\n");
                // Retry quietly, without writing every frame or flooding the log.
                editor.changedAt = getTime() + 29000;
            }
        }
    }
}

validPiece(state, isBounce)
{
    if (state.shape < 0 || state.shape >= 17 || state.turns < 0 || state.turns > 3)
    {
        return false;
    }
    if ((isBounce && state.shape < 5) || (!isBounce && state.shape >= 5))
    {
        return false;
    }
    points = openCJ\builder\workshop::paletteCorners(state.shape);
    for (index = 0; index < points.size; index++)
    {
        point = state.origin + openCJ\builder\workshop::rotatePoint(points[index], state.turns);
        if (point[0] < -12288 || point[0] > 18432 || abs(point[1]) > 12288 ||
            point[2] < -1440 || point[2] > 8192)
        {
            return false;
        }
    }
    return true;
}

navigate(direction)
{
    editor = level.builder;
    target = editor.activeJump - 1;
    if (direction == "next")
    {
        target = editor.activeJump + 1;
    }
    else if (direction != "prev")
    {
        return;
    }
    if (target < 0)
    {
        self openCJ\builder\workshop::builderMessage("Already at the first jump.");
        return;
    }
    if (!save("auto"))
    {
        self openCJ\builder\workshop::builderMessage("Cannot verify the route save. Staying on this jump.");
        return;
    }
    if (target == editor.bounces.size)
    {
        if (target >= 50)
        {
            self openCJ\builder\workshop::builderMessage("This route already contains 50 jumps.");
            return;
        }
        state = snapshot();
        takeoff = state.platforms[target];
        bounceOrigin = takeoff.origin + openCJ\builder\workshop::rotatePoint((992, 0, -448), takeoff.turns);
        landingOrigin = takeoff.origin + openCJ\builder\workshop::rotatePoint((1664, 0, -176), takeoff.turns);
        bounce = pieceState(5, takeoff.turns, bounceOrigin);
        landing = pieceState(1, takeoff.turns, landingOrigin);
        if (!validPiece(bounce, true) || !validPiece(landing, false))
        {
            self openCJ\builder\workshop::builderMessage("New jump leaves the arena. Turn or move the last platform first.");
            return;
        }
        openCJ\builder\workshop::rememberLayout();
        state.platforms[target + 1] = landing;
        state.bounces[target] = bounce;
        state.retries[target] = defaultRetry(takeoff);
        state.active = target;
        apply(state);
        editor.revision++;
    }
    else
    {
        editor.activeJump = target;
        bindJump();
    }
    changed();
    if (!save("auto"))
    {
        self openCJ\builder\workshop::builderMessage("Jump opened, but its latest autosave failed. The previous complete route is preserved.");
    }
    self refresh(true);
}

selectedPiece()
{
    if (level.builder.selectedPiece == "start")
    {
        return level.builder.start;
    }
    if (level.builder.selectedPiece == "landing")
    {
        return level.builder.landing;
    }
    return level.builder.bounce;
}

changeShape(action)
{
    editor = level.builder;
    piece = selectedPiece();
    shape = piece.shape;
    turns = piece.turns;
    if (action == "turn")
    {
        turns = (turns + 1) % 4;
    }
    else
    {
        low = 0;
        high = 4;
        if (editor.selectedPiece == "bounce")
        {
            low = 5;
            high = 16;
        }
        if (action == "next")
        {
            shape++;
            if (shape > high)
            {
                shape = low;
            }
        }
        else if (action == "prev")
        {
            shape--;
            if (shape < low)
            {
                shape = high;
            }
        }
        else
        {
            return;
        }
    }
    state = pieceState(shape, turns, piece.origin);
    if (!validPiece(state, editor.selectedPiece == "bounce"))
    {
        self openCJ\builder\workshop::builderMessage("That shape would leave the editing area.");
        return;
    }
    openCJ\builder\workshop::rememberLayout();
    setPiece(piece, state);
    // A changed shared deck also supplies the retry for the following jump.
    for (index = 0; index < editor.bounces.size; index++)
    {
        if (editor.platforms[index] == piece)
        {
            editor.retries[index] = defaultRetry(state);
        }
    }
    bindJump();
    editor.revision++;
    changed();
    self refresh();
}

markRetry()
{
    editor = level.builder;
    retry = editor.retries[editor.activeJump];
    retry.offset = self.origin - editor.start.origin;
    retry.angles = self getPlayerAngles();
    editor.retryOrigin = self.origin;
    editor.retryAngles = retry.angles;
    syncSpawnpoint();
    changed();
}

number(word)
{
    return openCJ\builder\workshop::parseNumber(word, 5, true);
}

vector(words, offset)
{
    x = number(words[offset]);
    y = number(words[offset + 1]);
    z = number(words[offset + 2]);
    if (!isDefined(x) || !isDefined(y) || !isDefined(z))
    {
        return undefined;
    }
    return (x, y, z);
}

readPiece(line, tag)
{
    if (!isDefined(line))
    {
        return undefined;
    }
    words = strTok(line, " ");
    if (words.size != 6 || words[0] != tag)
    {
        return undefined;
    }
    shape = number(words[1]);
    turns = number(words[2]);
    origin = vector(words, 3);
    if (!isDefined(shape) || !isDefined(turns) || !isDefined(origin))
    {
        return undefined;
    }
    state = pieceState(shape, turns, origin);
    if (!validPiece(state, tag == "B"))
    {
        return undefined;
    }
    return state;
}

readState(file, header)
{
    words = strTok(header, " ");
    if (words.size != 4 || words[0] != "OCJC1")
    {
        return undefined;
    }
    serial = openCJ\builder\workshop::parseNumber(words[1], 9, false);
    active = number(words[2]);
    count = number(words[3]);
    if (!isDefined(serial) || serial < 1 || !isDefined(count) || count < 1 || count > 50 ||
        !isDefined(active) || active < 0 || active >= count)
    {
        return undefined;
    }
    state = spawnStruct();
    state.active = active;
    state.platforms = [];
    state.bounces = [];
    state.retries = [];
    for (index = 0; index <= count; index++)
    {
        platform = readPiece(FS_ReadLine(file), "P");
        if (!isDefined(platform))
        {
            return undefined;
        }
        state.platforms[index] = platform;
    }
    for (index = 0; index < count; index++)
    {
        bounce = readPiece(FS_ReadLine(file), "B");
        line = FS_ReadLine(file);
        if (!isDefined(bounce) || !isDefined(line))
        {
            return undefined;
        }
        words = strTok(line, " ");
        if (words.size != 7 || words[0] != "R")
        {
            return undefined;
        }
        offset = vector(words, 1);
        angles = vector(words, 4);
        if (!isDefined(offset) || !isDefined(angles) || abs(offset[0]) > 1024 ||
            abs(offset[1]) > 1024 || offset[2] < 0 || offset[2] > 64 ||
            abs(angles[0]) > 360 || abs(angles[1]) > 360 || abs(angles[2]) > 360)
        {
            return undefined;
        }
        retry = spawnStruct();
        retry.offset = offset;
        retry.angles = angles;
        state.bounces[index] = bounce;
        state.retries[index] = retry;
    }
    trailer = FS_ReadLine(file);
    extra = FS_ReadLine(file);
    if (!isDefined(trailer) || trailer != "END " + serial || isDefined(extra))
    {
        return undefined;
    }
    saved = spawnStruct();
    saved.serial = serial;
    saved.state = state;
    return saved;
}

read(path)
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
    header = FS_ReadLine(file);
    saved = undefined;
    if (isDefined(header))
    {
        saved = readState(file, header);
    }
    FS_FClose(file);
    if (isDefined(saved))
    {
        saved.path = path;
    }
    return saved;
}

latest(kind)
{
    a = read("builder/course-" + kind + "-a.txt");
    b = read("builder/course-" + kind + "-b.txt");
    if (isDefined(b) && (!isDefined(a) || b.serial > a.serial))
    {
        return b;
    }
    return a;
}

encodePiece(piece, tag)
{
    return tag + " " + piece.shape + " " + piece.turns + " " +
           openCJ\builder\workshop::formatVector(piece.origin);
}

lines(state, serial)
{
    result = [];
    result[0] = "OCJC1 " + serial + " " + state.active + " " + state.bounces.size;
    for (index = 0; index < state.platforms.size; index++)
    {
        result[result.size] = encodePiece(state.platforms[index], "P");
    }
    for (index = 0; index < state.bounces.size; index++)
    {
        result[result.size] = encodePiece(state.bounces[index], "B");
        retry = state.retries[index];
        result[result.size] = "R " + openCJ\builder\workshop::formatVector(retry.offset) + " " +
                             openCJ\builder\workshop::formatVector(retry.angles);
    }
    result[result.size] = "END " + serial;
    return result;
}

save(kind)
{
    old = latest(kind);
    path = "builder/course-" + kind + "-a.txt";
    serial = 1;
    if (isDefined(old))
    {
        if (old.serial >= 999999999)
        {
            return false;
        }
        serial = old.serial + 1;
        if (old.path == path)
        {
            path = "builder/course-" + kind + "-b.txt";
        }
    }
    state = snapshot();
    records = lines(state, serial);
    file = FS_FOpen(path, "write");
    if (!file)
    {
        return false;
    }
    written = true;
    for (index = 0; index < records.size && written; index++)
    {
        written = FS_WriteLine(file, records[index]);
    }
    FS_FClose(file);
    saved = read(path);
    if (!written || !isDefined(saved) || saved.serial != serial ||
        !openCJ\builder\workshop::verifyExport(path, records))
    {
        return false;
    }
    if (kind == "auto")
    {
        level.builder.dirty = false;
    }
    return true;
}

restore()
{
    saved = latest("save");
    if (!isDefined(saved))
    {
        self openCJ\builder\workshop::builderMessage("No manual route snapshot yet. Save creates one; edits autosave separately.");
        return;
    }
    openCJ\builder\workshop::rememberLayout();
    apply(saved.state);
    level.builder.revision++;
    changed();
    self refresh(true);
    self openCJ\builder\workshop::builderMessage("Restored the saved route. Undo reverses this restore.");
}

prefab()
{
    editor = level.builder;
    result = [];
    result[0] = "iwmap 4";
    result[1] = "\"000_Global\" flags active";
    result[2] = "{";
    result[3] = "\"classname\" \"worldspawn\"";
    pieces = [];
    for (index = 0; index < editor.platforms.size; index++)
    {
        pieces[pieces.size] = editor.platforms[index];
    }
    for (index = 0; index < editor.bounces.size; index++)
    {
        pieces[pieces.size] = editor.bounces[index];
    }
    for (index = 0; index < pieces.size; index++)
    {
        piece = pieces[index];
        brush = openCJ\builder\workshop::paletteLines(piece.shape, piece.origin, piece.turns);
        for (line = 0; line < brush.size; line++)
        {
            result[result.size] = brush[line];
        }
    }
    result[result.size] = "}";
    return result;
}
