-- Tutorial runs are gone: until 2026-12-17 the assists made them, and only the
-- maintainer and testers played them. Assisted runs are TAS runs now, and the new
-- tutorial mode only guides players in normal runs. A tutorial run was marked in
-- playerRuns.tutorial only when it finished; unfinished ones are known by save flag
-- 512. Deleting a run also deletes its saves, checkpoint statistics and label
-- (ON DELETE CASCADE). Tutorial runs never recorded demos or earned challenges.
DELETE r
FROM playerRuns r
WHERE r.tutorial = 1
    OR EXISTS (
        SELECT 1
        FROM playerSaves s
        WHERE s.runID = r.runID
            AND (s.flags & 512) <> 0
    );

ALTER TABLE playerRuns
    DROP COLUMN tutorial;
