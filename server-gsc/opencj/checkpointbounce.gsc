#include openCJ\util;

// Bounce spots: where the jump that lands on a checkpoint should bounce. Route
// editors place them on the landing checkpoint (!cp bounce) and players see a
// floating icon there while that checkpoint is next (bounceHints.gsc). A spot
// is a point on a bounce face and the face's normal; the face itself follows
// from the map's geometry at that point, so it is not stored. Guidance only
// for now: nothing checks that a run used the bounce.
//
// Text form "x,y,z;nx,ny,nz", written like checkpoint area corners so a float
// survives the round trip exactly. Drafts keep one "b" area entry per spot
// after the checkpoint's areas; checkpointAreas.bounceSpots joins spots with "|".

maxSpots()
{
    // A route split shows the spots of every next checkpoint; keep the icons few.
    return 4;
}

newSpot(origin, normal)
{
    spot = spawnStruct();
    spot.origin = origin;
    spot.normal = normal;
    return spot;
}

// Bounce faces are steeper than walkable ground (normal z 0.7) and not so steep
// that the engine's step-down ignores them (normal z 0.3), as in opencj_bounce.cpp.
isBounceNormal(normal)
{
    minimumNormalZ = 0.3;
    walkableNormalZ = 0.7;
    unitLengthTolerance = 0.01;
    if (abs(length(normal) - 1) > unitLengthTolerance)
    {
        return false;
    }
    return normal[2] >= minimumNormalZ && normal[2] < walkableNormalZ;
}

encodeSpot(spot)
{
    points = [];
    points[0] = spot.origin;
    points[1] = spot.normal;
    return openCJ\checkpointArea::encode(points);
}

// Undefined for text that is not a valid spot.
decodeSpot(text)
{
    points = openCJ\checkpointArea::decode(text);
    if (!isDefined(points) || points.size != 2 || !isBounceNormal(points[1]))
    {
        return undefined;
    }
    return newSpot(points[0], points[1]);
}

// The database column's text: undefined (NULL) for a checkpoint without spots.
encodeSpots(spots)
{
    if (!isDefined(spots) || spots.size == 0)
    {
        return undefined;
    }
    text = "";
    for (i = 0; i < spots.size; i++)
    {
        if (i > 0)
        {
            text += "|";
        }
        text += encodeSpot(spots[i]);
    }
    return text;
}

// The spots of a database column; an empty list for NULL, undefined when invalid.
decodeSpots(text)
{
    spots = [];
    if (!isDefined(text) || text == "")
    {
        return spots;
    }
    spotTexts = strTok(text, "|");
    if (spotTexts.size > maxSpots())
    {
        return undefined;
    }
    for (i = 0; i < spotTexts.size; i++)
    {
        spot = decodeSpot(spotTexts[i]);
        if (!isDefined(spot))
        {
            return undefined;
        }
        spots[i] = spot;
    }
    return spots;
}

// Spots compare in order, exactly: both sides come from the same text form.
sameSpots(firstSpots, secondSpots)
{
    if (!isDefined(firstSpots))
    {
        firstSpots = [];
    }
    if (!isDefined(secondSpots))
    {
        secondSpots = [];
    }
    if (firstSpots.size != secondSpots.size)
    {
        return false;
    }
    for (i = 0; i < firstSpots.size; i++)
    {
        if (encodeSpot(firstSpots[i]) != encodeSpot(secondSpots[i]))
        {
            return false;
        }
    }
    return true;
}

/**************************************************************************
 * Checkpoint editor actions on self.cpc.draft (run through _action, which *
 * keeps an undo snapshot and saves the draft afterwards).                 *
 **************************************************************************/

// !cp bounce: the bounce face under the crosshair.
addAimedSpot()
{
    maximumTraceUnits = 100000;
    eyePosition = self getEyePos();
    traceEnd = eyePosition + vectorScale(anglesToForward(self getPlayerAngles()), maximumTraceUnits);
    hit = bulletTrace(eyePosition, traceEnd, false, self);
    if (hit["fraction"] == 1)
    {
        self.cpc.status = "Aim at the bounce face, then !cp bounce";
        return;
    }
    if (isDefined(hit["entity"]))
    {
        self.cpc.status = "Bounce spots on moving parts are not supported; aim at the map itself";
        return;
    }
    if (!isBounceNormal(hit["normal"]))
    {
        self.cpc.status = "Not a bounce face: aim at a slope steeper than walkable ground";
        return;
    }
    self _addSpot(hit["position"], hit["normal"]);
}

// !cp bounce last: the face of the editor's own latest real bounce.
addLastSpot()
{
    lastBounce = self getLastBounce();
    if (!isDefined(lastBounce))
    {
        self.cpc.status = "Bounce first; !cp bounce last uses your latest real bounce";
        return;
    }
    origin = lastBounce[0];
    normal = lastBounce[1];
    if (!isBounceNormal(normal))
    {
        self.cpc.status = "Your latest bounce was not on a bounce face; aim and use !cp bounce";
        return;
    }
    // The feet rested on the face when the bounce ended the jump: find the face
    // point below them along its normal. Keep the feet position if the trace misses.
    searchUnits = 48;
    startLiftUnits = 2;
    sameFaceDot = 0.99;
    position = origin;
    hit = bulletTrace(origin + vectorScale(normal, startLiftUnits),
                      origin - vectorScale(normal, searchUnits), false, self);
    if (hit["fraction"] < 1 && vectorDot(hit["normal"], normal) >= sameFaceDot)
    {
        position = faceMiddle(hit["position"], normal);
    }
    self _addSpot(position, normal);
}

// The middle of the bounce face around a point on it: the middle of its extent
// along the face's contour and up the slope, found with short traces onto the
// face. Coplanar faces that join without a gap count as one face. The point
// itself when the middle is not on the face (an L-shaped face, for example).
faceMiddle(facePoint, normal)
{
    alongContour = vectorNormalize((normal[1], 0 - normal[0], 0));
    upSlope = vectorNormalize((0 - normal[0] * normal[2], 0 - normal[1] * normal[2],
                               normal[0] * normal[0] + normal[1] * normal[1]));
    contourForward = _faceExtent(facePoint, normal, alongContour);
    contourBack = _faceExtent(facePoint, normal, vectorScale(alongContour, -1));
    slopeUp = _faceExtent(facePoint, normal, upSlope);
    slopeDown = _faceExtent(facePoint, normal, vectorScale(upSlope, -1));
    middle = facePoint + vectorScale(alongContour, (contourForward - contourBack) / 2) +
             vectorScale(upSlope, (slopeUp - slopeDown) / 2);
    if (!_isOnFace(middle, normal, facePoint))
    {
        return facePoint;
    }
    return middle;
}

// How far the face continues from facePoint in a direction within it: doubling
// steps until a probe leaves the face, then halving the last step. Ends at
// maxFaceExtentUnits, so a huge face costs at most about 20 traces per direction.
_faceExtent(facePoint, normal, direction)
{
    firstStepUnits = 4;
    maxFaceExtentUnits = 1024;
    precisionUnits = 1;
    onFaceUnits = 0;
    probeUnits = firstStepUnits;
    while (probeUnits <= maxFaceExtentUnits &&
           _isOnFace(facePoint + vectorScale(direction, probeUnits), normal, facePoint))
    {
        onFaceUnits = probeUnits;
        probeUnits *= 2;
    }
    if (probeUnits > maxFaceExtentUnits)
    {
        return onFaceUnits;
    }
    offFaceUnits = probeUnits;
    while (offFaceUnits - onFaceUnits > precisionUnits)
    {
        middleUnits = (onFaceUnits + offFaceUnits) / 2;
        if (_isOnFace(facePoint + vectorScale(direction, middleUnits), normal, facePoint))
        {
            onFaceUnits = middleUnits;
        }
        else
        {
            offFaceUnits = middleUnits;
        }
    }
    return onFaceUnits;
}

// A short trace into the face at probe finds the same plane as facePoint's.
_isOnFace(probe, normal, facePoint)
{
    probeDepthUnits = 4;
    planeToleranceUnits = 0.5;
    sameFaceDot = 0.999;
    hit = bulletTrace(probe + vectorScale(normal, probeDepthUnits),
                      probe - vectorScale(normal, probeDepthUnits), false, undefined);
    if (hit["fraction"] == 1 || isDefined(hit["entity"]) ||
        vectorDot(hit["normal"], normal) < sameFaceDot)
    {
        return false;
    }
    return abs(vectorDot(hit["position"] - facePoint, normal)) <= planeToleranceUnits;
}

// !cp bounce clear
clearSpots()
{
    if (self.cpc.draft.bounceSpots.size == 0)
    {
        self.cpc.status = "This checkpoint has no bounce spots";
        return;
    }
    self.cpc.draft.bounceSpots = [];
    self.cpc.status = "Bounce spots removed; Apply to keep";
}

_addSpot(position, normal)
{
    draft = self.cpc.draft;
    if (draft.points.size == 0 && draft.alternatives.size == 0)
    {
        self.cpc.status = "Select the checkpoint this bounce leads to first";
        return;
    }
    if (draft.bounceSpots.size >= maxSpots())
    {
        self.cpc.status = "At most " + maxSpots() + " bounce spots; !cp bounce clear removes them";
        return;
    }
    // Store the text form's values, so the draft and its saved row compare equal.
    spot = decodeSpot(encodeSpot(newSpot(position, normal)));
    if (!isDefined(spot))
    {
        self.cpc.status = "That spot is outside the map; bounce spot not added";
        return;
    }
    // Two bounces on one face snap to the same middle: report it, do not repeat it.
    sameSpotUnits = 16;
    for (i = 0; i < draft.bounceSpots.size; i++)
    {
        if (distance(draft.bounceSpots[i].origin, spot.origin) < sameSpotUnits)
        {
            self.cpc.status = "That bounce face already has a spot on this checkpoint";
            return;
        }
    }
    draft.bounceSpots[draft.bounceSpots.size] = spot;
    self.cpc.status = "Bounce spot " + draft.bounceSpots.size + " of " + maxSpots() +
                      " added; Apply to keep";
}

/**************************************************************************
 * Editor drawing (developer lines, like the checkpoint outlines)          *
 **************************************************************************/

// The line of the jump into a checkpoint: straight to it, or through each of its
// bounce spots (drawSpots links each spot on to the checkpoint).
drawJump(fromPoint, toCheckpoint, color)
{
    if (!isDefined(toCheckpoint.bounceSpots) || toCheckpoint.bounceSpots.size == 0)
    {
        toPoint = openCJ\checkpointCreation::_center(openCJ\checkpointMoving::points(toCheckpoint));
        self openCJ\checkpointCreation::_line(fromPoint, toPoint, color);
        return;
    }
    for (i = 0; i < toCheckpoint.bounceSpots.size; i++)
    {
        spot = toCheckpoint.bounceSpots[i];
        self openCJ\checkpointCreation::_line(fromPoint, spot.origin + spot.normal, color);
    }
}

// A cross on the face and a stick out of it at each spot, linked to the area
// the bounce leads to.
drawSpots(checkpoint)
{
    if (!isDefined(checkpoint.bounceSpots) || checkpoint.bounceSpots.size == 0)
    {
        return;
    }
    color = "1 0.5 0 1";
    crossHalfUnits = 8;
    stickUnits = 16;
    liftUnits = 1;
    target = undefined;
    points = openCJ\checkpointMoving::points(checkpoint);
    if (points.size > 0)
    {
        target = openCJ\checkpointCreation::_center(points);
    }
    for (i = 0; i < checkpoint.bounceSpots.size; i++)
    {
        spot = checkpoint.bounceSpots[i];
        normal = spot.normal;
        center = spot.origin + vectorScale(normal, liftUnits);
        // Along the face's contour, and up the slope within the face.
        alongContour = vectorNormalize((normal[1], 0 - normal[0], 0));
        upSlope = vectorNormalize((0 - normal[0] * normal[2], 0 - normal[1] * normal[2],
                                   normal[0] * normal[0] + normal[1] * normal[1]));
        self openCJ\checkpointCreation::_line(center - vectorScale(alongContour, crossHalfUnits),
                                              center + vectorScale(alongContour, crossHalfUnits), color);
        self openCJ\checkpointCreation::_line(center - vectorScale(upSlope, crossHalfUnits),
                                              center + vectorScale(upSlope, crossHalfUnits), color);
        self openCJ\checkpointCreation::_line(center, center + vectorScale(normal, stickUnits), color);
        if (isDefined(target))
        {
            self openCJ\checkpointCreation::_line(center, target, color);
        }
    }
}
