-- Timed mutes, kept like bans.
--
-- A mute used to be one time on the account (playerInformation.mutedUntil), so a
-- muted player could return unmuted on a new account. A timed mute now also covers
-- the IP address and CoD4x player ID the account last used, and a login from any
-- of the three is muted until the mute ends. Rows are kept after expiry or lifting.
-- docs/reference/permissions.md describes the rules.
CREATE TABLE playerMutes (
    muteID INT UNSIGNED NOT NULL AUTO_INCREMENT,
    mutedPlayerID INT NOT NULL,
    mutedIP VARCHAR(45) CHARACTER SET ascii COLLATE ascii_bin NULL,
    mutedClientID VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NULL,
    expiresAt DATETIME(6) NOT NULL,
    -- NULL for mutes carried over from playerInformation.mutedUntil.
    mutedByPlayerID INT NULL,
    createdAt DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),
    liftedAt DATETIME(6) NULL,
    liftedByPlayerID INT NULL,
    PRIMARY KEY (muteID),
    KEY player_mutes_by_player (mutedPlayerID, liftedAt),
    KEY player_mutes_by_ip (mutedIP),
    KEY player_mutes_by_client (mutedClientID),
    CONSTRAINT player_mute_target FOREIGN KEY (mutedPlayerID)
        REFERENCES playerInformation (playerID),
    CONSTRAINT player_mute_actor FOREIGN KEY (mutedByPlayerID)
        REFERENCES playerInformation (playerID),
    CONSTRAINT player_mute_lifter FOREIGN KEY (liftedByPlayerID)
        REFERENCES playerInformation (playerID)
) ENGINE=InnoDB;

-- Carry running mutes over with the scope they were given: the account only.
-- mutedUntil was written in the server's local time; keep the remaining duration.
INSERT INTO playerMutes (mutedPlayerID, expiresAt)
SELECT playerID, UTC_TIMESTAMP(6) + INTERVAL TIMESTAMPDIFF(SECOND, NOW(), mutedUntil) SECOND
FROM playerInformation
WHERE mutedUntil IS NOT NULL AND mutedUntil > NOW();

-- The column stays for servers that have not been upgraded yet, but is no longer used.
UPDATE playerInformation SET mutedUntil = NULL WHERE mutedUntil IS NOT NULL;

DROP FUNCTION IF EXISTS mutePlayer;
DROP FUNCTION IF EXISTS unmutePlayer;
DROP FUNCTION IF EXISTS activeMuteSeconds;

DELIMITER //

-- Mute an account for 1 minute to 7 days, together with the IP address and CoD4x
-- player ID it last used. Needs the mute permission (bit 3). A new mute replaces
-- the account's running mutes. Returns the new muteID, or a negative code:
--   -1 actor not allowed        -5 target is an uber-admin
--   -2 duration outside 60s-7d  -6 actor and target are the same account
--   -4 target account does not exist
CREATE FUNCTION mutePlayer(_actor INT, _target INT, _durationSeconds INT)
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _uberBit INT DEFAULT 0;
    DECLARE _muteBit INT DEFAULT 3;
    DECLARE _minimumSeconds INT DEFAULT 60;
    DECLARE _maximumSeconds INT DEFAULT 7 * 24 * 60 * 60;
    DECLARE _lockedRows INT;
    DECLARE _targetExists INT DEFAULT 0;
    DECLARE _targetIP VARCHAR(45) DEFAULT NULL;
    DECLARE _targetClientID VARCHAR(32) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF _actor = _target THEN
        RETURN -6;
    END IF;
    IF NOT playerHasPermission(_actor, _muteBit) THEN
        RETURN -1;
    END IF;
    IF _durationSeconds IS NULL OR _durationSeconds < _minimumSeconds OR
       _durationSeconds > _maximumSeconds THEN
        RETURN -2;
    END IF;

    -- Lock both accounts in primary-key order (see setPlayerPermission), so the
    -- target's permissions and mutes cannot change while this mute is decided.
    SELECT COUNT(*) INTO _lockedRows
    FROM playerInformation
    WHERE playerID IN (_actor, _target)
    FOR UPDATE;
    SELECT 1, lastIP, lastClientID INTO _targetExists, _targetIP, _targetClientID
    FROM playerInformation
    WHERE playerID = _target;
    IF _targetExists = 0 THEN
        RETURN -4;
    END IF;
    IF playerHasPermission(_target, _uberBit) AND NOT playerHasPermission(_actor, _uberBit) THEN
        RETURN -5;
    END IF;

    UPDATE playerMutes
    SET liftedAt = UTC_TIMESTAMP(6), liftedByPlayerID = _actor
    WHERE mutedPlayerID = _target AND liftedAt IS NULL AND expiresAt > UTC_TIMESTAMP(6);
    INSERT INTO playerMutes (mutedPlayerID, mutedIP, mutedClientID, expiresAt, mutedByPlayerID)
    VALUES (_target, _targetIP, NULLIF(_targetClientID, ''),
            UTC_TIMESTAMP(6) + INTERVAL _durationSeconds SECOND, _actor);
    RETURN LAST_INSERT_ID();
END//

-- Lift every running mute that reaches _target: mutes of the account itself and
-- mutes of the IP address or CoD4x player ID it last used, so a muted player who
-- returned on another account is unmuted as well. Needs the mute permission.
-- Returns how many mutes were lifted (possibly none), or a negative code:
-- -1 actor not allowed, -4 target account does not exist, -5 target is an uber-admin.
CREATE FUNCTION unmutePlayer(_actor INT, _target INT)
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _uberBit INT DEFAULT 0;
    DECLARE _muteBit INT DEFAULT 3;
    DECLARE _targetExists INT DEFAULT 0;
    DECLARE _targetIP VARCHAR(45) DEFAULT NULL;
    DECLARE _targetClientID VARCHAR(32) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF NOT playerHasPermission(_actor, _muteBit) THEN
        RETURN -1;
    END IF;
    SELECT 1, lastIP, NULLIF(lastClientID, '')
    INTO _targetExists, _targetIP, _targetClientID
    FROM playerInformation
    WHERE playerID = _target
    FOR UPDATE;
    IF _targetExists = 0 THEN
        RETURN -4;
    END IF;
    IF playerHasPermission(_target, _uberBit) AND NOT playerHasPermission(_actor, _uberBit) THEN
        RETURN -5;
    END IF;

    UPDATE playerMutes
    SET liftedAt = UTC_TIMESTAMP(6), liftedByPlayerID = _actor
    WHERE liftedAt IS NULL
      AND expiresAt > UTC_TIMESTAMP(6)
      AND (mutedPlayerID = _target OR mutedIP = _targetIP OR mutedClientID = _targetClientID);
    RETURN ROW_COUNT();
END//

-- Seconds left of the longest running mute that reaches this login: a mute of the
-- account, of the IP address or of the CoD4x player ID. NULL when none does.
CREATE FUNCTION activeMuteSeconds(_playerID INT, _ip VARCHAR(45), _clientID VARCHAR(32))
RETURNS INT READS SQL DATA
BEGIN
    DECLARE _secondsLeft INT DEFAULT NULL;

    SELECT MAX(TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(6), expiresAt)) + 1 INTO _secondsLeft
    FROM playerMutes
    WHERE liftedAt IS NULL
      AND expiresAt > UTC_TIMESTAMP(6)
      AND (mutedPlayerID = _playerID OR mutedIP = _ip OR mutedClientID = NULLIF(_clientID, ''));
    RETURN _secondsLeft;
END//

DELIMITER ;
