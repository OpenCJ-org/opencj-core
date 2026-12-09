-- The speedometer setting now shows only current speed; max speed has its own
-- "maxspeed" setting. A player who stored a speedometer choice keeps it for
-- both numbers. Players without a stored value get the new default: both off.
INSERT IGNORE INTO settings (settingName)
VALUES ('maxspeed');

INSERT IGNORE INTO playerSettings (playerID, settingID, `value`)
SELECT speedometer.playerID, maxSpeed.settingID, speedometer.`value`
FROM playerSettings speedometer
JOIN settings speedometerSetting
    ON speedometerSetting.settingID = speedometer.settingID
    AND speedometerSetting.settingName = 'speedometer'
JOIN settings maxSpeed
    ON maxSpeed.settingName = 'maxspeed';
