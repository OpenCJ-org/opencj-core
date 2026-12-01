-- The game installations (CoD4x player IDs) each account has logged in from.
--
-- A login token can be copied by any server that runs the mod. An account that
-- suddenly logs in from an installation it never used is the visible sign of that,
-- so the game records installations and notes a new one in the server log.
-- Nothing is blocked by this table.
CREATE TABLE playerInstallations (
    playerID INT NOT NULL,
    clientID VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    firstSeenAt DATETIME NOT NULL,
    lastSeenAt DATETIME NOT NULL,
    PRIMARY KEY (playerID, clientID),
    CONSTRAINT player_installation_player FOREIGN KEY (playerID)
        REFERENCES playerInformation (playerID) ON DELETE CASCADE
) ENGINE=InnoDB;

-- Installations already in use are known, so their next login is not reported.
INSERT INTO playerInstallations (playerID, clientID, firstSeenAt, lastSeenAt)
SELECT playerID, lastClientID, UTC_TIMESTAMP(), UTC_TIMESTAMP()
FROM playerInformation
WHERE lastClientID IS NOT NULL AND lastClientID <> '';

DROP FUNCTION IF EXISTS recordPlayerInstallation;

DELIMITER //

-- Record a login of _playerID from the installation _clientID. Returns:
--    0 the account used this installation before (or no installation was given)
--    1 this is the first installation recorded for the account
--    2 the account already had another installation and this one is new
--   -4 the account does not exist
CREATE FUNCTION recordPlayerInstallation(_playerID INT, _clientID VARCHAR(32))
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _accountExists INT DEFAULT 0;
    DECLARE _isKnown INT DEFAULT 0;
    DECLARE _otherInstallations INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF _clientID IS NULL OR _clientID = '' THEN
        RETURN 0;
    END IF;
    -- Lock the account, so two logins of it at once cannot both count as the first.
    SELECT 1 INTO _accountExists
    FROM playerInformation
    WHERE playerID = _playerID
    FOR UPDATE;
    IF _accountExists = 0 THEN
        RETURN -4;
    END IF;

    SELECT COUNT(*) INTO _isKnown
    FROM playerInstallations
    WHERE playerID = _playerID AND clientID = _clientID;
    IF _isKnown > 0 THEN
        UPDATE playerInstallations
        SET lastSeenAt = UTC_TIMESTAMP()
        WHERE playerID = _playerID AND clientID = _clientID;
        RETURN 0;
    END IF;

    SELECT COUNT(*) INTO _otherInstallations
    FROM playerInstallations
    WHERE playerID = _playerID;
    INSERT INTO playerInstallations (playerID, clientID, firstSeenAt, lastSeenAt)
    VALUES (_playerID, _clientID, UTC_TIMESTAMP(), UTC_TIMESTAMP());
    IF _otherInstallations = 0 THEN
        RETURN 1;
    END IF;
    RETURN 2;
END//

DELIMITER ;
