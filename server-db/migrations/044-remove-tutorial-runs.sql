-- Tutorial runs are gone: until 2026-12-17 the assists made them, and only the
-- maintainer and testers played them. Assisted runs are TAS runs now, and the new
-- tutorial mode only guides players in normal runs. A tutorial run was marked in
-- playerRuns.tutorial only when it finished; unfinished ones are known by save flag
-- 512.
--
-- The history keys (021) keep a run's checkpoint statistics and saves from going
-- with it, so those are deleted first. Its label and demo publication go with the
-- run (ON DELETE CASCADE), and a challenge award loses its link to the run
-- (SET NULL). Tutorial runs never recorded demos; a demo would make the run's
-- delete fail, and this migration with it (demoRuns has no ON DELETE rule).
CREATE TEMPORARY TABLE removedTutorialRuns (PRIMARY KEY (runID))
SELECT r.runID
FROM playerRuns r
WHERE r.tutorial = 1
    OR EXISTS (
        SELECT 1
        FROM playerSaves s
        WHERE s.runID = r.runID
            AND (s.flags & 512) <> 0
    );

DELETE FROM checkpointStatistics
WHERE runID IN (SELECT runID FROM removedTutorialRuns);

DELETE FROM playerSaves
WHERE runID IN (SELECT runID FROM removedTutorialRuns);

DELETE FROM playerRuns
WHERE runID IN (SELECT runID FROM removedTutorialRuns);

DROP TEMPORARY TABLE removedTutorialRuns;

ALTER TABLE playerRuns
    DROP COLUMN tutorial;
