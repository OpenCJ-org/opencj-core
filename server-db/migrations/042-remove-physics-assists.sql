-- The RPG boost, bounce boost and easier bounce assists are removed: they changed
-- movement physics, and assisted runs are now TAS runs, whose records must stay
-- comparable. The game no longer reads these settings. Deleting the settings rows
-- also deletes every player's stored value (ON DELETE CASCADE).
DELETE FROM settings
WHERE settingName IN ('rpgboost', 'bounceboost', 'easierbounce');
