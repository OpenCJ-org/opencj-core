-- Tutorial mode is now five assist settings instead of the single "tutorial"
-- setting, which the game no longer reads. A player who had tutorial mode on
-- keeps it: every assist gets that player's stored value, then the old rows
-- are removed. Players without a stored value keep the defaults (all off).
INSERT IGNORE INTO settings (settingName)
VALUES ('autofps'), ('autostrafe'), ('rpgboost'), ('bounceboost'), ('easierbounce');

INSERT IGNORE INTO playerSettings (playerID, settingID, `value`)
SELECT oldSetting.playerID, assist.settingID, oldSetting.`value`
FROM playerSettings oldSetting
JOIN settings tutorial
    ON tutorial.settingID = oldSetting.settingID
    AND tutorial.settingName = 'tutorial'
JOIN settings assist
    ON assist.settingName IN ('autofps', 'autostrafe', 'rpgboost', 'bounceboost', 'easierbounce');

DELETE oldSetting
FROM playerSettings oldSetting
JOIN settings tutorial
    ON tutorial.settingID = oldSetting.settingID
    AND tutorial.settingName = 'tutorial';
