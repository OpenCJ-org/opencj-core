# Player guide

The player guide is one menu, `opencj_guide`, that pages through three sets of
pages. `server-gsc/opencj/guide.gsc` owns the pages and the order in which they
appear.

| Pages | Shown | Also opened by |
| --- | --- | --- |
| Lessons: the basics of CodJumper, the [tutorial](../gameplay/tutorial-mode.md) | To a new player who does not know CodJumper, before "Your helpers" | `!tutorial`, the tutorial menu |
| Overview: what OpenCJ offers and where to find it | Once, to a new account | `!overview` (`!welcome`) |
| Release note of the release the server runs | Once per release, to accounts that existed before it | `!changes` (`!changelog`) |

Status: CoD4.

## First spawn

On the first spawn of a connection the pending steps run one after another, each
waiting until its menu is closed:

0. Lessons or an overview that the end-of-map vote or a disconnect cut short
   (below): they open again on the page where they stopped, the lessons before
   anything else and followed by "Your helpers" in tutorial mode.
1. The "Are you familiar with CodJumper?" question
   ([tutorial mode](../gameplay/tutorial-mode.md#first-connect-introduction)).
   Closing the popup with Escape asks again on the next connection, and the
   steps below wait until then, so a new player gets the lessons first.
2. For a player who answered "No": tutorial mode, the lessons, then
   ["Your helpers"](../gameplay/tutorial-mode.md#your-helpers). However the lessons
   end (their last page, Skip the rest, X or Escape), "Your helpers" follows in
   tutorial mode.
3. The overview, while the `showoverview` setting is on. New accounts get it on;
   closing the overview switches it off. When it follows the lessons, a banner above
   its first page says that the lessons are done and the overview comes next.
4. The release note, while the `seenrelease` setting differs from the server's
   release. Closing the note stores the release. New accounts store the current
   release, so they never get the note of the release they started on. Accounts
   without a stored value count as having seen `beta-0.1.0`, the release before
   the guide, so they get the next release's note.

After these steps, for a player who took the lessons in tutorial mode, the
[task tracker](../gameplay/tutorial-mode.md#tasks) is pointed out once: a sound, a
message in the middle of the screen and in the chat, and a highlight behind the
tracker for 8 seconds.

A step whose menu does not report that it opened within 5 seconds is skipped and
stays pending for a later connection. Once the end-of-map vote has started, no
further step opens.

### Cut short

The end-of-map vote closes an open guide before the vote menu opens, and a guide
that opens during the vote closes again at once. A closed-by-vote step does not
count as seen: the overview stays pending and the release note is shown again.
The lessons and the overview store their page in the `guideresume` setting
(`lessons:4`, `overview:2`) on every page turn, because a disconnect sends no
close; the next spawn, also on the next map, opens them on that page. Finishing or
closing them with X or Escape clears it. Later spawns of the same connection start nothing, except
after `!tutorialintro on`. `!tutorial`, `!overview`, `!changes` and the tutorial
menu's buttons replace a step that still runs: the player asks from the chat or
another menu, so its menu is not on screen (still opening, or closed without
reporting it), and the step would otherwise wait for it until the player leaves.

The tutorial menu (Tutorial button of the Escape menu) shows the lessons and "Your
helpers" again, and each task's lesson opens the lessons on that page; `!tutorial`
shows the lessons.

## Menu

The menu sends `begin` when it opens, `back`, `next` and `skip` from its buttons
and `close` whenever it closes. The server ignores any other response, buttons
before `begin` and after `close`, and `skip` outside the lessons. After `next` on
the last page the server closes the menu. The last page's button reads "Explain
my helpers" for the lessons in tutorial mode and "Done" otherwise, "Start playing" for
the overview and "Close" for a release note.

The server publishes the page as client dvars: the title, "Lesson 2 of 16" or
"Page 1 of 3" (in white at the top right), the share of pages seen for the
progress bar under the title, fourteen text lines that it has already wrapped,
the name of the page's picture, whether Back and Skip the rest show, and the
Next button's text. Skip the rest sits at the left of the footer, apart from
Back and Next at the right.

Pages are short, a few sentences each; the lessons have seventeen, the basics first (saving, bounces, the RPG, sprint, strafing), then FPS switching and strafe switching, and last FPS keys, learning from others and what comes next in tutorial mode. Names of features
and modes are coloured cyan, word by word, so a name that wraps keeps its colour.
Only changed values are sent. Page text therefore changes without a client build;
pictures, labels and animations need one.

A page with a picture has a 260-unit text column, wrapped at 60 characters, beside
a 300 by 169 picture box; a page without one uses the full 572-unit width, wrapped
at 118 characters. Both widths keep more than 10% to spare at text scale 0.22 in
every font the resolutions select.

### Pictures

| Page | Picture |
| --- | --- |
| What CodJumper is | A short route in an isometric view: a bounce, an RPG jump for height (after a short run, so the explosion is clear of the checkpoint marker) and a distance jump down onto a bounce that carries the player up to the finish, each starting where the last landed; the menu stands the game's checkpoint waypoint icon on the landings and the finish |
| Save and load | Key boxes for `openscriptmenu cj save` and `openscriptmenu cj load`: each shows the player's keys for exactly that command, and clicking one binds the next key pressed |
| Earlier saves | None (full width); earlier saves are loaded with Use and Fire, which the text names without assuming keys |
| Sprint | One key box: the stock `+breath_sprint` key (Sprint/Hold breath) when bound, else the `+sprint` key. Both press the same sprint button while the key is down (`+breath_sprint` also holds breath). A press starts a sprint that runs on without holding until the next press or until the player stops running forward; OpenCJ only keeps it from running out (stock ends it after about 4 s). Checked against the stock client's command handlers and the engine's own movement code, 2026-12-16 |
| Strafe jumping, Turn at the right speed | A beginner's 125 FPS strafe from above: the end of the prestrafe (grey) on a platform, then a W+A strafe off its edge to a bounce ahead, the jump running to the left |
| Your FPS changes the jump | The same standing jump from the front at its peak at 333, 250 and 125 FPS (46.4, 41.6 and 41.3 units); its peak bars and a scale every 10 units lie on a plane behind, each where the line of sight through that height at the soldiers meets it, so the feet rest on the bars |
| Switching FPS in a jump | The grid from straight above: a tiled floor with the two grid lines through a soldier, a ring of the zones where 125, 333 and 250 gain the most while W+A turns the view left (the FPS wheel's measured zones at 350-450 u/s: 250 0-3 degrees past a line, 125 to 26, 333 to 73, 250 to the next line, repeating every quarter turn), the soldier's view into a 333 zone and an arrow for the turn |
| Switching strafes | One recorded jump from above, forward up, from standing still (the prestrafe in grey on a platform) to a bounce, with AutoFPS 333, 250 in each strafe: W+A, then W+D from a white marker where the path's turn reverses (the recordings hold no keys). Its air path is drawn shrunk to a fixed reach |
| Classic, standard and hax; overview FPS records | The classic, standard and hax badges |
| Bounces, When a bounce works | Right after the course page, since every picture after it has a bounce. A side view: a fall onto a 3:1 face low down, the ride up the face to its top edge, then a W+A strafe that wins back horizontal speed; the jump peaks 72 units above the takeoff and lands at 318 u/s |
| Switching weapons | Two key boxes, before the RPG lessons: Pistol (`openscriptmenu cj pistol`) and RPG (`openscriptmenu cj rpg`), which `weapons.gsc` turns into a switch to that weapon |
| RPG jumps, Timing the shot | A side view: the takeoff at the platform's front edge as a ghost looking straight down (the spine bent so the RPG points at the floor), the stock RPG-7 explosion on metal, small, where the rocket hits the edge, and a running jump, pushed by a shot aimed 85 degrees down on its first air frame, landing on a ledge 60 units up |
| Your FPS keys | Key boxes for both ways ([tutorial mode](../gameplay/tutorial-mode.md#lessons)), before Switching strafes: two binds (recommended, in green) with `toggle com_maxfps 125 333` and `toggle com_maxfps 250 333`, or one key for each of `com_maxfps 125`, `250` and `333` |
| Learn from others, Tutorial mode | None (full width) |
| Overview | The logo; a checkpoint marker (runs); the ele, any%, halfbeat, old school and TAS badges (run marks); all ten challenge rank icons; vote key boxes that show the CodJumper `openscriptmenu cjvote cjvoteyes`/`cjvoteno` keys, else the stock `vote yes`/`vote no` keys, as the vote panel does |
| Demos | A drawn copy of the demo playback controls: demo types, direction, speed and checkpoint arrows |
| Clips | The steps from `!record` to watching the clip under Clips, drawn as numbered boxes |
| Settings and help | None (full width) |

The save and load lesson does not assume anyone's keys: players bind save and
load in many ways, so the boxes show only binds of those exact commands, and the
text tells players with their own keys to keep them. Double-tapping melee and
use also save and load (`buttonpress.gsc`).

The seven lesson renders show the main-menu film's soldier, Desert Eagle, stock
run and jump poses and night sky, and the stock RPG-7 for the RPG lesson, on the
film's platforms. Bounces are thin tilted slabs with a 3:1 face, as CJ maps build
them. The top views (strafe and techniques) look straight down through a 70 mm
lens and use two stock map textures: dark diamond-plate platforms with the
film's cyan edge light, and light concrete bounces with the film's amber trim on
their top edge, labelled "Platform" and "Bounce" in those colours. Their
bounce faces rise at 55 degrees, still too steep to stand on, so the face shows
from above; straight down, a 3:1 face showed only its edge and read as a wall.
The side views keep 3:1 faces, in the same concrete.

The strafe pictures are recordings, `client-mod/assets/guide/techniques.json`:
positions from client demos' movement archive, recorded with tutorial autostrafe
and AutoFPS (125 only for the beginner's jump), from standing still to the bounce.
The frame rate is told by the archive's sample spacing (16 ms at 125, 12 ms
otherwise) and the fall speed's growth (8 u/s per 12 ms at 333, 9 at 250). The
recorded 125 strafes stopped gaining just past a map axis; the held 333, 250, 125
jump's samples marked `engine` continue its strafe with autostrafe at 125 in the
engine until the path heads 90 degrees from the first running direction, and the
beginner's jump is drawn only up to where its recorded strafe stops. From above the
fall does not show, so the technique jump is drawn shrunk to a fixed reach. The held
333, 250, 125 jump stays in the file but is no longer drawn.

The other paths, landings and peaks come from `client-mod/source/guide_movement.py`,
which applies the engine's per-frame rules (air acceleration with wish speed 190,
gravity 800, velocity rounded each frame, IW3's bounce projection and jump-line
cap, the 64 u/s RPG push) at 333 FPS; the `guide-movement-unit` tests check it
against the engine measurements in the `cj-movement-mechanics` skill. After a
bounce the face's collision is modelled as PM_StepSlideMove clips it: the hull is
kept out of the face and the velocity into it removed, so the player rides up the
face to its top edge. Other collisions are not modelled. Earlier moments are drawn
as ghosts: translucent pale-cyan silhouettes without the soldier's textures.

`client-mod/source/render_guide_pictures.py` renders them in Blender from the
film's private inputs ([material inputs](../../../client-mod/assets/main-menu/video/material-inputs.md);
the RPG's are prepared the same way with `--weapon-model weapon_rpg7_lod0.glb`
from an export of OpenCJ's `mod.ff`; the explosion textures with
`client-mod/source/prepare_guide_explosion.py <game main folder> <folder>`), at 1600
by 900. It also writes where named
points appear in the menu's picture box, which the menu's labels use.
`client-mod/source/build_guide_pictures.py --renders <folder>` stores them as
1024 by 512 uncompressed RGBA textures with mipmaps (2.8 MB each; DXT1 blocks
showed on thin paths and text) and writes review copies and a hash manifest
to `client-mod/assets/guide`. The game assets keep their own terms
([notice](../../../client-mod/licenses/guide-game-assets.txt)).

## Release notes in game

The server image contains the note of its own release (`docs/releases/<VERSION>.md`),
and the launcher (on the development stack `dev-tools/scripts/server.sh`) links it to `release-notes.md` in the server's mod folder (`fs_homepath/fs_game`, where script file reads start), where
the game reads it when a map loads. A server without that file has no release
notes: no popup, and `!changes` says so.

The note must have the header the website requires (`# ` title, `Version:`,
`Released:`), and the version may only contain letters, digits, `.`, `-` and `_`
(at most 32 characters); otherwise the game ignores the note. Paragraphs are
joined and wrapped, `## ` headings show in cyan and `- ` items keep their dash with
their following lines indented. Quotes become apostrophes, semicolons commas and
`%` "percent"; backslashes, `^` and backticks are dropped, because each line
travels as a client dvar. Pages hold 14 whole lines.

The note is shown once per version change, not per commit: a server upgraded to a
newer commit of the same release shows nothing new.

## Tests

The `player-guide` group (`dev-tools/tests/run-guide.py`, fixture
`dev-tools/tests/guide.gsc`) checks release note reading and cleaning, every lesson
and overview page fitting the menu, the menu's responses, a new account's
settings and the first-spawn order with its stored results, on a test client
whose settings are session-only. It does not show that a real client draws the
menu and its pictures, or sends the responses.
