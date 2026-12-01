-- Store login tokens as hashes.
--
-- A login token is four numbers kept in the player's game files. Until now the
-- database stored them as they are, so a database dump or backup contained working
-- logins for every account. Only a SHA-256 hash is kept from here on; the tokens
-- are random 128-bit values, so the hash cannot be reversed or guessed.
--
-- The game keeps calling getPlayerID and createNewAccount with the four numbers;
-- both now hash them. This cannot be undone: restoring the old columns needs a
-- backup made before this migration.
ALTER TABLE playerLogin
    ADD COLUMN tokenHash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL;

UPDATE playerLogin
SET tokenHash = SHA2(CONCAT_WS(':', uid1, uid2, uid3, uid4), 256);

ALTER TABLE playerLogin
    MODIFY COLUMN tokenHash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    ADD UNIQUE KEY login_token_hash (tokenHash),
    DROP INDEX uid1_uid2_uid3_uid4,
    DROP COLUMN uid1,
    DROP COLUMN uid2,
    DROP COLUMN uid3,
    DROP COLUMN uid4;

DROP FUNCTION IF EXISTS loginTokenHash;
DROP FUNCTION IF EXISTS getPlayerID;
DROP FUNCTION IF EXISTS createNewAccount;

DELIMITER //

-- The stored form of a login token. The update above uses the same expression.
CREATE FUNCTION loginTokenHash(_uid1 INT, _uid2 INT, _uid3 INT, _uid4 INT)
RETURNS CHAR(64) CHARSET ascii DETERMINISTIC NO SQL
BEGIN
    RETURN SHA2(CONCAT_WS(':', _uid1, _uid2, _uid3, _uid4), 256);
END//

-- The account a login token belongs to, or NULL.
CREATE FUNCTION getPlayerID(_uid1 INT, _uid2 INT, _uid3 INT, _uid4 INT)
RETURNS INT READS SQL DATA
BEGIN
    DECLARE _playerID INT DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT playerID INTO _playerID
    FROM playerLogin
    WHERE tokenHash = loginTokenHash(_uid1, _uid2, _uid3, _uid4);
    RETURN _playerID;
END//

-- Create an account for a new login token and return its playerID. Returns NULL,
-- leaving no account behind, when the token is already in use.
CREATE FUNCTION createNewAccount(_uid1 INT, _uid2 INT, _uid3 INT, _uid4 INT,
                                 _playerName CHAR(64))
RETURNS INT MODIFIES SQL DATA
BEGIN
    DECLARE _playerID INT UNSIGNED DEFAULT NULL;
    DECLARE _insertedLogins INT UNSIGNED DEFAULT NULL;

    -- Forget an earlier insert's ID, so a failed insert below cannot be mistaken
    -- for a new account.
    SELECT LAST_INSERT_ID(NULL) INTO _playerID;
    INSERT INTO playerInformation (playerName) VALUES (_playerName);
    SELECT LAST_INSERT_ID() INTO _playerID;
    IF _playerID = 0 THEN
        RETURN NULL;
    END IF;

    INSERT IGNORE INTO playerLogin (playerID, tokenHash)
    VALUES (_playerID, loginTokenHash(_uid1, _uid2, _uid3, _uid4));
    SELECT ROW_COUNT() INTO _insertedLogins;
    IF _insertedLogins = 0 THEN
        DELETE FROM playerInformation WHERE playerID = _playerID;
        RETURN NULL;
    END IF;
    RETURN _playerID;
END//

DELIMITER ;
