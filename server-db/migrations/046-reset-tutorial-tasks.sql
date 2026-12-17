-- Lets a player start the tutorial tasks over (the tutorial menu's "Start tasks
-- over"): forgets every task the player did or skipped.
DELIMITER //

CREATE PROCEDURE resetTutorialTasks(IN _playerID INT)
BEGIN
    DELETE FROM playerTutorialTasks WHERE playerID = _playerID;
END//

DELIMITER ;
