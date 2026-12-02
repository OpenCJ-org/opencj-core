-- Old school movement (jump height 64) as a run category and a checkpoint allowance.
--
-- playerRuns.oldschool is written by the game just before it records a finish, from the
-- run's state at that moment: loading a save from before old school was turned on clears
-- it. Leaderboard, record, finish-sound, demo and challenge queries treat it like the
-- other easier modes. Existing runs were all played without old school.
--
-- checkpoints.oldschool lets the section leading to a checkpoint allow old school without
-- marking the run, like checkpoints.elevate does for elevators. Existing checkpoints keep
-- the default, which does not allow it.
ALTER TABLE playerRuns
    ADD COLUMN oldschool TINYINT NOT NULL DEFAULT 0,
    ALGORITHM=INSTANT;

ALTER TABLE checkpoints
    ADD COLUMN oldschool TINYINT NOT NULL DEFAULT 0,
    ALGORITHM=INSTANT;
