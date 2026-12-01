-- Chat rows exist so other servers can relay them, and are kept for 14 days so
-- recent chat can still be reviewed. sentAt records when a row was written. Rows
-- from before this migration count as written now: their real time was never stored.
ALTER TABLE messages
    ADD COLUMN sentAt TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ADD KEY messages_by_time (sentAt);

DROP FUNCTION IF EXISTS pruneChatMessages;

DELIMITER //

-- Delete chat rows older than the retention period; returns how many were deleted.
-- Each call removes one bounded batch so it never holds locks for long. Game
-- servers call it at every map start, which clears a backlog over several calls.
CREATE FUNCTION pruneChatMessages()
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _retentionDays INT DEFAULT 14;
    DECLARE _batchRows INT DEFAULT 5000;

    DELETE FROM messages
    WHERE sentAt < NOW() - INTERVAL _retentionDays DAY
    ORDER BY sentAt
    LIMIT _batchRows;

    RETURN ROW_COUNT();
END//

DELIMITER ;
