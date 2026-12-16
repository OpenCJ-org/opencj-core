-- Limits for the gameplay database account.
--
-- issueAdminCode and revokeAdminCodes accept a NULL actor, meaning the database
-- owner at the SQL console. runtime_access.py now keeps those two
-- for the owner (setup and the console still call issueAdminCode(NULL, id)); the
-- game calls the two functions below, which refuse a NULL actor. A non-NULL
-- actor is still only a number the caller passes: these limits make the game
-- account's rights smaller, they do not prove who is acting.
--
-- liftPlayerBan skipped both permission checks when _permanent was NULL. Its
-- UPDATE then matched no row, so nothing was ever lifted; it now refuses NULL.
--
-- Only routines change; no table or stored row does, so this can be undone by
-- restoring migration 029's liftPlayerBan and dropping the two new functions.
DROP FUNCTION IF EXISTS liftPlayerBan;
DROP FUNCTION IF EXISTS issueAdminCodeByAdmin;
DROP FUNCTION IF EXISTS revokeAdminCodesByAdmin;

DELIMITER //

-- Lift an account's active temporary (_permanent = FALSE, tempban permission) or
-- permanent (_permanent = TRUE, uber-admins only) bans. Returns how many bans were
-- lifted, or a negative code: -1 actor not allowed or _permanent NULL, -4 target
-- account does not exist, -8 no active ban of that kind.
CREATE FUNCTION liftPlayerBan(_actor INT, _target INT, _permanent BOOLEAN)
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _uberBit INT DEFAULT 0;
    DECLARE _tempBanBit INT DEFAULT 8;
    DECLARE _targetExists INT DEFAULT 0;
    DECLARE _liftedCount INT;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    -- NULL would make both permission checks below unknown, and so skipped.
    IF _permanent IS NULL THEN
        RETURN -1;
    END IF;
    IF _permanent AND NOT playerHasPermission(_actor, _uberBit) THEN
        RETURN -1;
    END IF;
    IF NOT _permanent AND NOT playerHasPermission(_actor, _tempBanBit) THEN
        RETURN -1;
    END IF;
    SELECT 1 INTO _targetExists
    FROM playerInformation
    WHERE playerID = _target
    FOR UPDATE;
    IF _targetExists = 0 THEN
        RETURN -4;
    END IF;

    UPDATE playerBans
    SET liftedAt = UTC_TIMESTAMP(6), liftedByPlayerID = _actor
    WHERE bannedPlayerID = _target
      AND liftedAt IS NULL
      AND ((_permanent AND expiresAt IS NULL) OR
           (NOT _permanent AND expiresAt > UTC_TIMESTAMP(6)));
    SET _liftedCount = ROW_COUNT();
    IF _liftedCount = 0 THEN
        RETURN -8;
    END IF;
    RETURN _liftedCount;
END//

-- issueAdminCode for an uber-admin in the game: the same result, but a NULL
-- actor is refused with '-1' instead of acting as the database owner.
CREATE FUNCTION issueAdminCodeByAdmin(_actor INT, _target INT)
RETURNS VARCHAR(8) CHARSET ascii MODIFIES SQL DATA
BEGIN
    IF _actor IS NULL THEN
        RETURN '-1';
    END IF;
    RETURN issueAdminCode(_actor, _target);
END//

-- revokeAdminCodes for an uber-admin in the game: the same result, but a NULL
-- actor is refused with -1 instead of acting as the database owner.
CREATE FUNCTION revokeAdminCodesByAdmin(_actor INT, _target INT)
RETURNS INT MODIFIES SQL DATA
BEGIN
    IF _actor IS NULL THEN
        RETURN -1;
    END IF;
    RETURN revokeAdminCodes(_actor, _target);
END//

DELIMITER ;
