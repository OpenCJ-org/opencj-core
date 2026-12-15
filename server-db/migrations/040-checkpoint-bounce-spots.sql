-- Bounce spots: where the jump that lands on a checkpoint should bounce. The
-- checkpoint editor places them (!cp bounce) and players see a floating icon at
-- each spot while that checkpoint is next. Guidance only: nothing checks that a
-- run used the bounce, so no run, record or ranking depends on this column.
--
-- Each area row of a checkpoint carries the checkpoint's spots, like
-- allowDoubleRPG. The text is "x,y,z;nx,ny,nz" per spot (a point on the bounce
-- face and the face's normal), spots joined by "|", at most four. The face itself
-- follows from the map's geometry at that point. Existing areas get NULL: no spots.
ALTER TABLE checkpointAreas
    ADD COLUMN bounceSpots VARCHAR(512) CHARACTER SET ascii COLLATE ascii_bin NULL,
    ALGORITHM=INSTANT;
