-- Tutorial tasks (server-gsc/opencj/tutorialtasks.gsc): which tasks each player has
-- done, so progress continues after a reconnect and on any map. Each task key is
-- stored once in tutorialTasks; a player's row is the player and that small task
-- number. The order of the tasks lives in the game, so new tasks need no migration.
-- Deleting an account deletes its rows.
CREATE TABLE tutorialTasks (
    taskID SMALLINT UNSIGNED NOT NULL AUTO_INCREMENT,
    taskKey VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    PRIMARY KEY (taskID),
    UNIQUE KEY taskKey (taskKey)
) ENGINE=InnoDB;

CREATE TABLE playerTutorialTasks (
    playerID INT NOT NULL,
    taskID SMALLINT UNSIGNED NOT NULL,
    PRIMARY KEY (playerID, taskID),
    KEY taskID (taskID),
    CONSTRAINT FK_playerTutorialTasks_playerInformation FOREIGN KEY (playerID)
        REFERENCES playerInformation (playerID) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT FK_playerTutorialTasks_tutorialTasks FOREIGN KEY (taskID)
        REFERENCES tutorialTasks (taskID) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB;

DELIMITER //

-- Records that a player did a task; a task done before stays done. The task's key
-- gets its number on first use, like setPlayerSetting does for settings.
CREATE PROCEDURE completeTutorialTask(IN _playerID INT, IN _taskKey VARCHAR(32))
BEGIN
    DECLARE _taskID SMALLINT UNSIGNED DEFAULT NULL;
    INSERT IGNORE INTO tutorialTasks (taskKey) VALUES (_taskKey);
    SELECT taskID INTO _taskID FROM tutorialTasks WHERE taskKey = _taskKey;
    IF _taskID IS NOT NULL THEN
        INSERT IGNORE INTO playerTutorialTasks (playerID, taskID) VALUES (_playerID, _taskID);
    END IF;
END//

DELIMITER ;
