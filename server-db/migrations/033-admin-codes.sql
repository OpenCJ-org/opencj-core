-- Admin codes: a second secret for accounts that hold permissions.
--
-- The login token is stored in the player's game files and sent to every server
-- that runs the mod, so it can be copied. Permissions therefore take effect only
-- after the account's admin code was entered in that connection (see
-- server-gsc/opencj/adminunlock.gsc and docs/reference/permissions.md).
--
-- A code is random, issued by an uber-admin or the database owner, and belongs to
-- one account on one game installation: playerInformation.lastClientID, the CoD4x
-- player ID the account last logged in with. Only a salted hash is stored.
CREATE TABLE adminCodes (
    playerID INT NOT NULL,
    clientID VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    salt CHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    -- SHA2(CONCAT(salt, ':', code), 256); the game computes the same value.
    codeHash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    -- Wrong codes since the last correct one; every third one starts a lockout.
    failedAttempts INT UNSIGNED NOT NULL DEFAULT 0,
    lockedUntil DATETIME NULL DEFAULT NULL,
    -- NULL when the database owner issued the code.
    issuedByPlayerID INT NULL,
    issuedAt DATETIME NOT NULL,
    lastUnlockAt DATETIME NULL DEFAULT NULL,
    PRIMARY KEY (playerID, clientID),
    CONSTRAINT admin_code_player FOREIGN KEY (playerID)
        REFERENCES playerInformation (playerID) ON DELETE CASCADE
) ENGINE=InnoDB;

DROP FUNCTION IF EXISTS randomAdminCode;
DROP FUNCTION IF EXISTS issueAdminCode;
DROP FUNCTION IF EXISTS tryAdminUnlock;
DROP FUNCTION IF EXISTS revokeAdminCodes;

DELIMITER //

-- Eight random characters. The first is a digit, so a game client never mistakes
-- a code for a console command or dvar name when it sends one. 0, 1, i, l and o
-- are left out because they are easily confused when a code is read out or retyped.
CREATE FUNCTION randomAdminCode()
RETURNS CHAR(8) CHARSET ascii NO SQL
BEGIN
    DECLARE _firstCharacters CHAR(8) DEFAULT '23456789';
    DECLARE _characters CHAR(31) DEFAULT 'abcdefghjkmnpqrstuvwxyz23456789';
    DECLARE _codeLength INT DEFAULT 8;
    -- Bytes at or above this value are drawn again, so every character is equally likely.
    DECLARE _unbiasedByteLimit INT DEFAULT 248;
    DECLARE _code VARCHAR(8) CHARSET ascii DEFAULT '';
    DECLARE _randomByte INT;

    SET _code = SUBSTRING(_firstCharacters, 1 + ORD(RANDOM_BYTES(1)) % 8, 1);
    WHILE CHAR_LENGTH(_code) < _codeLength DO
        SET _randomByte = ORD(RANDOM_BYTES(1));
        IF _randomByte < _unbiasedByteLimit THEN
            SET _code = CONCAT(_code, SUBSTRING(_characters, 1 + _randomByte % 31, 1));
        END IF;
    END WHILE;
    RETURN _code;
END//

-- Issue a new admin code for _target's last used game installation and return it.
-- It replaces that installation's previous code and clears its lockout.
-- _actor must be an uber-admin (bit 0); NULL means the database owner at the SQL
-- console. Returns the code, or a negative result as text:
--   -1 actor is not an uber-admin     -9  target holds no permissions
--   -4 target account does not exist  -10 target has no known game installation
CREATE FUNCTION issueAdminCode(_actor INT, _target INT)
RETURNS VARCHAR(8) CHARSET ascii MODIFIES SQL DATA
BEGIN
    DECLARE _uberBit INT DEFAULT 0;
    DECLARE _targetExists INT DEFAULT 0;
    DECLARE _targetPermissions INT UNSIGNED DEFAULT 0;
    DECLARE _targetClientID VARCHAR(32) CHARSET ascii DEFAULT NULL;
    DECLARE _salt CHAR(32) CHARSET ascii;
    DECLARE _code CHAR(8) CHARSET ascii;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF _actor IS NOT NULL AND NOT playerHasPermission(_actor, _uberBit) THEN
        RETURN '-1';
    END IF;
    SELECT 1, permissions, lastClientID
    INTO _targetExists, _targetPermissions, _targetClientID
    FROM playerInformation
    WHERE playerID = _target
    FOR UPDATE;
    IF _targetExists = 0 THEN
        RETURN '-4';
    END IF;
    IF _targetPermissions = 0 THEN
        RETURN '-9';
    END IF;
    IF _targetClientID IS NULL OR _targetClientID = '' THEN
        RETURN '-10';
    END IF;

    SET _salt = LOWER(HEX(RANDOM_BYTES(16)));
    SET _code = randomAdminCode();
    INSERT INTO adminCodes (playerID, clientID, salt, codeHash, issuedByPlayerID, issuedAt)
    VALUES (_target, _targetClientID, _salt, SHA2(CONCAT(_salt, ':', _code), 256), _actor,
            UTC_TIMESTAMP())
    ON DUPLICATE KEY UPDATE
        salt = VALUES(salt),
        codeHash = VALUES(codeHash),
        failedAttempts = 0,
        lockedUntil = NULL,
        issuedByPlayerID = VALUES(issuedByPlayerID),
        issuedAt = VALUES(issuedAt);
    RETURN _code;
END//

-- Delete every admin code of _target, for all its game installations, so its
-- permissions cannot be unlocked until a new code is issued. _actor must be an
-- uber-admin (bit 0); NULL means the database owner at the SQL console. Returns
-- how many codes were deleted, or a negative code: -1 actor is not an uber-admin,
-- -4 target account does not exist, -6 actor and target are the same account.
CREATE FUNCTION revokeAdminCodes(_actor INT, _target INT)
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _uberBit INT DEFAULT 0;
    DECLARE _targetExists INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF _actor IS NOT NULL AND _actor = _target THEN
        RETURN -6;
    END IF;
    IF _actor IS NOT NULL AND NOT playerHasPermission(_actor, _uberBit) THEN
        RETURN -1;
    END IF;
    SELECT 1 INTO _targetExists
    FROM playerInformation
    WHERE playerID = _target
    FOR UPDATE;
    IF _targetExists = 0 THEN
        RETURN -4;
    END IF;

    DELETE FROM adminCodes WHERE playerID = _target;
    RETURN ROW_COUNT();
END//

-- Compare an entered code's hash with the one stored for this account and game
-- installation. Returns:
--    1 the code is right; wrong attempts are forgotten
--    0 the code is wrong
--   -1 no code was issued for this account on this installation
--   -2 locked out; the attempt was not looked at
-- Every third wrong code in a row starts a lockout: 2 minutes, then 4, 8 and so
-- on, doubling up to one day. A correct code ends the series.
CREATE FUNCTION tryAdminUnlock(_playerID INT, _clientID VARCHAR(32), _codeHash CHAR(64))
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _attemptsPerLockout INT DEFAULT 3;
    DECLARE _firstLockoutMinutes INT DEFAULT 2;
    DECLARE _longestLockoutMinutes INT DEFAULT 24 * 60;
    DECLARE _codeExists INT DEFAULT 0;
    DECLARE _storedHash CHAR(64) CHARSET ascii DEFAULT NULL;
    DECLARE _failedAttempts INT UNSIGNED DEFAULT 0;
    DECLARE _lockedUntil DATETIME DEFAULT NULL;
    DECLARE _lockoutNumber INT;
    DECLARE _lockoutMinutes INT;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT 1, codeHash, failedAttempts, lockedUntil
    INTO _codeExists, _storedHash, _failedAttempts, _lockedUntil
    FROM adminCodes
    WHERE playerID = _playerID AND clientID = _clientID
    FOR UPDATE;
    IF _codeExists = 0 THEN
        RETURN -1;
    END IF;
    IF _lockedUntil IS NOT NULL AND _lockedUntil > UTC_TIMESTAMP() THEN
        RETURN -2;
    END IF;

    IF _storedHash = LOWER(_codeHash) THEN
        UPDATE adminCodes
        SET failedAttempts = 0, lockedUntil = NULL, lastUnlockAt = UTC_TIMESTAMP()
        WHERE playerID = _playerID AND clientID = _clientID;
        RETURN 1;
    END IF;

    SET _failedAttempts = _failedAttempts + 1;
    SET _lockedUntil = NULL;
    IF _failedAttempts % _attemptsPerLockout = 0 THEN
        SET _lockoutNumber = _failedAttempts DIV _attemptsPerLockout;
        -- Cap the exponent as well as the result, so the doubling cannot overflow.
        SET _lockoutMinutes = LEAST(_longestLockoutMinutes,
                                    _firstLockoutMinutes * POW(2, LEAST(_lockoutNumber - 1, 20)));
        SET _lockedUntil = UTC_TIMESTAMP() + INTERVAL _lockoutMinutes MINUTE;
    END IF;
    UPDATE adminCodes
    SET failedAttempts = _failedAttempts, lockedUntil = _lockedUntil
    WHERE playerID = _playerID AND clientID = _clientID;
    RETURN 0;
END//

DELIMITER ;
