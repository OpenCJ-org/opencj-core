# Install, fast downloads and map pool

## Choose the servers

Ask which gameplay servers the map should be installed on. List the instances
you can identify from the operator notes, such as main, acceptance, map test or
development, and never assume. If a development server is known, offer to
install and test there first.

The servers on one host normally share one map folder, so installing for one
installs for all of them on that host. Each server normally has its own
database, which holds its pool, checkpoints and records. Confirm both facts in
the operator notes for the hosts involved.

## Install

- **Current release installations.** Run
  `sudo opencj maps add <checked map folder>`
  (implemented in `dev-tools/setup/maps.py`). It validates the layout again,
  stages the folder next to the live map folder and swaps it in atomically,
  setting `0644` and `0755` permissions. A `https://` URL also works with
  `--sha256`, but only when the archive layout is one the command accepts.
  Prefer the folder you checked. Running servers load the map at their next map
  change; adding a new map needs no restart.
- **Older or development installations without that command.** Use the map
  location from the operator notes. Copy the folder under a temporary name in
  the same parent directory, set the same ownership and permissions as the
  existing maps, then rename it into place. Never overwrite an existing folder
  without the user's agreement. Move a replaced folder aside instead of
  deleting it.
- Install the map's `zzz_replaced_images.iwd`, when it has one, as part of the
  folder (see [explicit pictures](explicit-pictures.md)). A reinstall replaces
  the whole folder, so add the file again whenever you reinstall a map.
- Verify the SHA-256 of every installed file.
- Copy the map to the user's Windows client map folder (in the operator notes)
  for the final in-game check.

## Fast downloads

Current servers serve every map through automatic, signed HTTP downloads while
players join (`docs/setup/server.md#maps-and-map-downloads`). Nothing is
configured per map.

- Confirm that the files are readable through the shared asset folder.
- Confirm that `sudo opencj maps list` shows the expected size.
- When the map is first played, a client without the map should download it.
  The user's final check can confirm this.

An installation still on its old download settings is upgraded with
`sudo opencj configure <server>`, which restarts that server. Do that only when
the user asks.

## Map pool

Ask for each selected server. Use a direct database update, in one transaction
per target database. Resolve database access from the operator notes and
`docs/operations/database.md`, and never print credentials. Change the pool only
when the map is installed on the servers using that database, the load test
passed and the user agreed. Checkpoints are not required unless the user says so.

```sql
START TRANSACTION;
SELECT getMapID('mp_example');            -- creates the mapids row if missing
UPDATE mapids SET releaseDate = '2013-04-24' WHERE mapname = 'mp_example';
INSERT IGNORE INTO mappers (name) VALUES ('ExampleMapper');
INSERT IGNORE INTO mapMappers (mapID, mapperID)
SELECT m.mapID, a.mapperID
FROM mapids m JOIN mappers a ON a.name = 'ExampleMapper'
WHERE m.mapname = 'mp_example';
UPDATE mapids SET inRotation = 1 WHERE mapname = 'mp_example';
COMMIT;
```

- Repeat the mapper statements for each mapper. Use the existing row's exact
  name when one already matches. Skip the release date when it is unknown.
- Values come from the confirmed details. Quote them as SQL string literals and
  double any `'`.
- Check the result afterwards:

  ```sql
  SELECT m.mapname, m.releaseDate, m.inRotation, a.name
  FROM mapids m
  LEFT JOIN mapMappers mm ON mm.mapID = m.mapID
  LEFT JOIN mappers a ON a.mapperID = mm.mapperID
  WHERE m.mapname = 'mp_example';
  ```

- Servers using that database load the new pool at their next map. A website
  reading that database lists the map once it is in the pool.

## Restarts

Installing a map or changing the pool needs no restart. A changed client mod
(preview) or a replaced loading fastfile does: follow
`docs/operations/client-assets.md` and the operator's restart rules. Capture the
active map and restore it afterward. Check connected players and apply the
connected-player restriction only on rented servers; development servers may
restart without that check.

## Rollback

- **Pool.** Run `UPDATE mapids SET inRotation = 0 WHERE mapname = '<map>';` on
  each affected database. Never delete a `mapids` row: checkpoints, runs and
  demos reference it.
- **Files.** Move the map folder outside the map directory instead of deleting
  it, and record where it went.
- **Client preview.** Redeploy the previous client-mod files from the private
  backup, following the same restart rules.
