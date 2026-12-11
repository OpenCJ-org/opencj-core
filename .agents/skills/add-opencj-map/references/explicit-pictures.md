# Review and hide explicit pictures

Community maps sometimes decorate walls or loading screens with pictures that do
not belong on an all-ages server. OpenCJ hides those pictures behind a question
mark without changing the map's own files, so the map still matches copies on
other servers.

## What to hide

Hide a picture when it shows:

- **nudity or sexual content**: nudity, lingerie or swimwear pin-ups and other
  sexualised poses, sexual cartoons, pornography or porn-site branding, sexual
  anatomy text;
- **realistic gore**: real or photo-realistic injuries and bodies;
- **hate or abuse jokes**: pictures that mock a group of people, and jokes about
  abuse;
- **obscene gestures**;
- **offensive text**: slurs, hate speech or threats in visible text, also
  inside a joke or meme;
- **drug promotion**;
- **mocking a real person**: photos or edits of real people used as a joke;
- **crude or suggestive**: toilet humour, mooning, suggestive poses or outfits,
  crude names in visible text;
- **political or terror parody**: jokes built on politicians, dictators or terrorists.

These are the `reason` values in `dev-tools/setup/hidden-map-pictures.json`.
The user's rule is that everything in these categories is hidden unless it is
listed under [exemptions](#exemptions).

Keep:

- scary or horror-themed art that is clearly fake;
- offensive words that appear only in a texture's file name. Players never see
  file names, and overriding the picture would copy that name into our files;
- stock Call of Duty 4 art, which every player already has;
- mild swear words and insults in text that are not slurs, such as credits
  walls, joke signs and rants, and the other reviewed exemptions below. Ask the
  user about stronger language instead of deciding alone.

## Review a map

1. Draw contact sheets of every picture in the checked map folder:

   ```sh
   python3 -B dev-tools/scripts/map-pictures.py sheet <map folder> \
       --output-dir dev-tools/local/add-map/<map>/pictures
   ```

   Each distinct picture appears once, numbered. `index.json` maps each number
   to the picture's checksum and the file names that ship it. A tile that reads
   "cannot decode" still needs a look: open it another way before deciding.
2. Look at every sheet, including the loading screen (`loadscreen_<map>`).
   Small tiles matter. Classify each picture by the lists above.
3. Add each picture to hide to `dev-tools/setup/hidden-map-pictures.json`
   with its checksum, its reason and the map name. When the checksum is already
   listed, add the map to that entry instead.
4. Record new exemptions below with a short reason, written so it can be published:
   describe the content in general terms and never spell out slurs.
5. Keep the sheets private. They stay under `dev-tools/local/`.

## Build and install

```sh
python3 -B dev-tools/scripts/map-pictures.py hide <map folder> \
    --output-dir dev-tools/local/add-map/<map>/override
```

The command writes `zzz_replaced_images.iwd` when the map has listed pictures,
and nothing otherwise. It refuses a map folder that lacks a picture listed for
that map: the folder then holds another version of the map, which needs its own
review. Copy the file into the checked map folder before installation, so
`opencj maps add` installs it with the map. Installing a new version of a map
replaces the whole folder, so rebuild the file for that version.

Build once and install the same file on every server. The build is
reproducible, but a different Pillow version can produce different bytes, and
players would then download the file again on each server.

For a map that is already installed, build the file from the installed folder,
then reinstall the folder with the file added, as in
[install and pool](install-and-pool.md). Running servers pick it up at the next
map change. A player who already has the map downloads only the new file.

## Exemptions

Reviewed with the user on 2026-12-11. Keep these pictures unless the user
decides otherwise.

| Map | Picture | Why it stays |
| --- | --- | --- |
| mp_12, mp_edge, mp_edge_v2 | Credits wall | Mapper credits whose title contains a mild swear word. |
| mp_4gf_jump | Text sign | A joke sign with a mild swear word. |
| mp_rainbow | Loading screen | A joke slogan with mild swear words. |
| mp_impossible, mp_needs_skills | Text pictures | Mild insults ("bastards") are allowed. |
| mp_needs_skill, mp_needs_skills | "ICUP" logo | A mild spelled-out toilet pun. |
| mp_eb_fear, mp_eb_fear_v2 | Blood decals, corpses and faces | Horror-game theme. Scary, but clearly fake. |
| mp_pizzahut | Two harmless pictures | Their file names contain a slur; the pictures show nothing offensive. Overriding them would put that word into our own files. |
| mp_cjmc24_myber, mp_cyber, mp_marble_v2 | Damaged character face | Stock Call of Duty 4 campaign art. |
| mp_planets_v2 | Alien creature textures | Science-fiction horror with fake blood. |
| mp_4_seasons, mp_dependence, mp_empyreal, mp_go_home_v1, mp_go_home_v2, mp_monster, mp_needs_skills, mp_vintage | Plain textures and screenshots | Crude or offensive words only in their file names. |
