# Netcode and movement: snaps, rate, maxpackets, sv_fps and lag

Changing server timing (`sv_fps`, laggy servers) is **not an allowed
mechanic**. This page explains how these settings change CJ movement, from:

- the CoD4X server source (`SV_UserMove`, `ClientThink_real`, `Pmove`,
  snapshot schedule);
- the stock client: `CL_SetCGameTime` (0x45C440) and `CL_AdjustTimeDelta`
  (0x45C0E0) disassembled from `iw3mp.exe` 1.7 (the CoD4X client keeps them),
  the CoD4X client source for frame pacing and packets, and the stock 1.7
  server's `snaps`/`rate` parsing (also in `iw3mp.exe`);
- recorded per-command times of a real player on OpenCJ;
- a timing simulator built from that code, which reproduces the recorded
  command times, with its output run through the engine's `Pmove`.

## 1. The only way timing reaches movement

Movement runs once per **client command**, using that command's duration:
its `serverTime` minus the previous command's. No movement code reads the
server's frame clock. So `sv_fps`, `snaps`, `rate` and `cl_maxpackets`
matter only by changing the times stamped on commands. The server runs each
command as it arrives and limits it (`serverTime` within `level.time + 200`
/ `- 1000`, a command not later than the last is dropped, more than 66 ms
runs as 66 ms pieces).

## 2. The client clock nudge

The client's frame time is `1000 / com_maxfps` (integer ms) and does not
jitter on a fast PC. Each command is stamped with `cl.serverTime =
realtime + serverTimeDelta`. On **every new snapshot** the client steers
`serverTimeDelta` towards one snapshot interval plus 5 ms behind the newest
snapshot: by **1 ms** each time (2 ms back after extrapolating; larger jumps
only after a timing jump of over 100 ms).

So once per snapshot, one command gets a frame time 1 ms longer or shorter
than the player's FPS: 2 or 4 ms commands at 333, 3 or 5 at 250, 7 or 9 at
125. These are hax frame times with their own gravity rounding
([fps-height-landing](fps-height-landing.md)). Recorded on OpenCJ at 125 FPS:
84.3% 8 ms, 7.9% 7 ms, 7.95% 9 ms, each odd frame isolated and 40-59 ms
after the previous one (simulator: 84.7 / 7.5 / 7.5%).

**The number of nudges per second is the snapshot rate.** That is the link
between snaps, rate, sv_fps and movement.

## 3. What the nudges do to jumps

A nudged command during the rise changes the peak: usually lower, sometimes
slightly higher. With about 20 snapshots a second, a 333 jump (370 ms rise)
contains several, so few jumps reach the full height. Ledges at the top of
an FPS's range (46 units at 333, 41.5 at 250, 41.25 at 125) are pass or
fail on that last fraction of a unit.

Measured: 300 standing jumps per setting, engine `Pmove`, command times
from the simulator.

| Setting (333 FPS) | Odd frames | Mean peak | Jumps reaching 46.4 / 46.2 / 46.0 |
| --- | --- | --- | --- |
| Clean 3 ms (no nudges) | 0% | 46.43 | 300 / 300 / 300 |
| Remote, `sv_fps` 20 (OpenCJ, normal servers) | 4.4% | 45.94 | 1 / 12 / 109 |
| Remote, `sv_fps` 30 | 3.0% | 46.09 | 2 / 64 / 228 |
| Remote, `sv_fps` 10 | 2.0% | 46.21 | 10 / 163 / 300 |
| Remote, `sv_fps` 19 | 4.7% | 45.91 | 0 / 8 / 79 |
| Stock server, `snaps` 30 | 5.3% | 45.84 | 0 / 9 / 60 |
| Stock server, `snaps` 10 | 2.0% | 46.21 | 8 / 152 / 300 |
| Stock server, `snaps` 5 | 1.1% | 46.31 | 34 / 275 / 300 |
| Stock server, `snaps` 2 | 0.5% | 46.38 | 147 / 295 / 299 |
| Stock server, `snaps` 1 | 0.6% | 46.34 | 198 / 244 / 287 |
| Stock server, `rate` 5000 | 0.9% | 46.32 | 115 / 265 / 300 |
| LAN or listen server, `sv_fps` 1000 | 0% | 46.43 | 300 / 300 / 300 |
| LAN, `sv_fps` 125 | 25% | 43.80 | none |
| LAN, `sv_fps` 250 | 50% | 41.47 | none |

| Setting | 250 FPS: mean, reaching 41.6 / 41.5 | 125 FPS: mean, reaching 41.25 / 41.0 |
| --- | --- | --- |
| Clean | 41.63, 300 / 300 | 41.27, 300 / 300 |
| Remote, `sv_fps` 20 | 41.60, 168 / 263 | 40.81, 2 / 29 |
| Remote, `sv_fps` 10 | 41.62, 245 / 287 | 41.03, 12 / 196 |
| Stock, `snaps` 1 | 41.63, 297 / 298 | 41.26, 293 / 298 |
| Stock, `snaps` 30 | 41.58, 151 / 246 | 40.57, 0 / 1 |
| LAN, `sv_fps` 125, 250 or 1000 | 41.63, 300 / 300 | 41.27, 300 / 300 |

The best single jumps with nudges went slightly above clean (333: up to
46.68, 250: 41.83, 125: 41.51), so a lucky nudge can also make a jump that a
clean jump misses. Nudges cost a little distance too: an ideal sprint long
jump at 333 averaged 228/264 units (axis / 30 degrees) with `sv_fps` 20
nudges against 232/269 clean.

## 4. The settings

**`snaps`** (client). On a stock 1.7 server it is clamped to 1-30 and gives a
snapshot every `1000 / snaps` ms (at most every server frame): fewer
snapshots, fewer nudges, more full-height jumps (table above). CoD4X
ignores it: every client gets one snapshot per 50 ms.

**`rate`** (client). On a stock server (1000-90000, 5000 if unset, 99999 on
LAN) a snapshot waits until the previous one has been sent at that rate, so
a low rate with large snapshots lowers the snapshot rate, with the same
effect as low `snaps`. CoD4X ignores it (`sv_maxRate`, 100000).

**`sv_fps`** (server). A snapshot can only be sent on a server frame:

- Remote clients: on the first frame at least 50 ms (or `1000 / snaps`)
  after the last, so `sv_fps` 10 halves the snapshots (100 ms) and halves
  the nudges; 19 (52.6 ms), 20 (50 ms) and 250 (52 ms) keep about 20 a
  second; 25
  and 30 give 80 and 66.7 ms.
- LAN and loopback (listen servers): a snapshot every server frame. When the
  server frame time divides the client's frame time, every snapshot's
  interval equals the client frame and the clock never needs a nudge:
  `sv_fps` 1000 does this for every FPS, 125 and 250 for 125 and 250 FPS
  players. When they do not divide, the client is nudged almost every frame
  (333 FPS on 250: half the frames 2 or 4 ms).

**`cl_maxpackets`** (client, 15-125, default 30; LAN sends every frame) sets
packets per second. A packet holds the commands since `cl_packetdup` + 1
packets ago, but at most the newest 32. Every command still runs with its
own time, so it normally changes nothing. Movement changes when more than 32
**new** commands wait per packet (`com_maxfps / cl_maxpackets > 32`): the
older ones are never sent and the server merges the gap into one long
command. 1000 FPS at 15 packets gives a 33-36 ms command 15 times a second
(standing jump 35.0 instead of 31.3, long jump 169/148); 1000 at 30 loses
one per packet (4% 2 ms commands); 500 at 15 gives 3% 4 ms commands. 333
FPS and below never lose commands this way.

**`cl_packetdup`** (0-5): resends earlier commands so a lost packet's
commands still arrive. With 0, packet loss merges the lost stretch into one
long command (10% upstream loss: 24-80 ms commands at 100 packets, up to
300 ms at 15). At 333 that lowered landing speed of a long jump from about
250 to 199 u/s.

## 5. Lag and hitches

A stalled client frame, a server stall or a lost stretch of packets makes a
long command. A long command has no rounding (smooth air acceleration at
every heading, the reference gain in [strafing](strafing.md)), but it runs
the stretch with 800 gravity, lowers jumps and mostly breaks bounce contact
(server-frame-sized commands of 33-100 ms bounced in 0-34 of 64 contact
phases against about 60). In the simulation, server stalls up to 300 ms
produced commands up to 35 ms (123 ms at `sv_fps` 10); stock `snaps 1`
produced rare 13-21 ms commands.

## 6. On OpenCJ

CoD4X ignores `snaps` and `rate` and OpenCJ runs `sv_fps` 20, so every
remote player gets about 20 nudges a second; nobody can lower that. Players
only control their FPS, `cl_maxpackets`, `cl_packetdup` and their
connection. The server sees every command's time, so odd frame times are
visible to it (the fast-frame FPS rules in [opencj-systems](opencj-systems.md)
tolerate isolated nudged frames).

## 7. Turning a player's view from the server

A view change the server makes (`delta_angles`) reaches the client only with
a snapshot, so at `sv_fps` 20 it moves in 50 ms steps, and the client keeps
playing the old view for half a ping plus up to a snapshot. For a smooth,
server-chosen turn, let the client turn: hold `+left` from the console (it
stays held until `-left`), set `m_yaw 0` so the mouse cannot fight it, and set
`cl_yawspeed` from the server (stock client: archived float without limits;
negative turns right; both are ordinary archived dvars the client accepts from
the server and the console). The client acts on a `v` command only when its
clock reaches the next snapshot time (cgame runs server commands as it moves
to a snapshot), so a new `cl_yawspeed` takes effect every server frame (50 ms
at `sv_fps` 20) at a fixed phase in the client's command clock, however early
it arrived: in demos `mismatch` and `mismatch2` (2026-12-04) every change of
rate fell within the same few milliseconds of the 50 ms cycle. Sending each
rate with its own snapshot (`SV_SendClientSnapshotNow`) only makes it reach
the client sooner, so it can make an earlier snapshot time. A controller that
assumes a rate takes effect a fixed delay after it is sent overshoots side
switches by 25-30 degrees and turns back; plan one rate per snapshot time
instead, learning the phase and the lead a rate needs, and keep each step
small enough (time constant two snapshot intervals) that a rate one snapshot
late still stops short of the target. The view can only turn as evenly as the
target it follows: the fastest rounded wish direction (the steering choice)
moves from command to command, so its turn rate changes by tens of degrees
per second between snapshots, while the textbook angle
`acos((wishspeed - step) / speed)` from the velocity changes smoothly (engine
test, held strafe: its turn rate changes by 2 degrees per second from one
snapshot to the next at 333 FPS and 9 at 125, the choice's by 36 and 234). Its own turn rate is not the velocity's: rounding at 333 FPS turns
the velocity far slower than `step * sin(angle) / (speed * frametime)`, so
measure the turn instead. A frame-rate change alters that turn at once (at
250 FPS rounding can turn the velocity several times slower than at 333), so
a rate averaged over 150 ms lags every FPS change and the view runs ahead;
re-measure from the last few commands after a frame-time change, and let a
view that is ahead slow down rather than stop, since a stop and restart reads
as a jerk.
A side switch should swing like a hand on a mouse (turn rate and its change
both limited): with rates that
change only at snapshot times, plan the swing in whole slots, the rate
growing by a fixed step per slot and slowing down in time to arrive, with
part of a slot in reserve for a late rate. Easing into the target with a
time constant leaves a long tail; a player's 60 degree switch takes about
150 ms, peaking at 550-710 degrees per second (demo).
A client-turned view should follow the textbook angle plus a margin as large
as the error it leaves uncorrected (just inside the angle the client predicts
no gain; the server still accelerates along the fastest direction when the
view's is not among them),
leave differences under half a degree alone and correct small ones slowly,
so a rate landing a snapshot early or late does not swing the turn. With the mouse's yaw off the view change between two
commands is exactly the turn rate (to 0.0055 degrees, the angle resolution),
so the server can tell which sent rate a command shows and learn the delay
(tutorial autostrafe, [opencj-systems](opencj-systems.md)). Match the observed
rate to the sent rates by value, in the order sent, and allow a rate only from
shortly before it can be due: assuming each rate shows at its expected time
loses track under jitter, after which the learned delay drifts (to 15 ms for a
true 110 ms in simulation) and the view swings wide. A key switch still
reaches the server half a ping late, so a reaction to it starts about a ping
after the player pressed the key.

## Not established

The reported advantage of `sv_fps` 19 was not reproduced: in these tests it
behaves like 20 (slightly worse). A real client playing on servers with
other settings was not measured directly; the client clock rule comes from
the decoded client and the simulator was validated only against `sv_fps` 20
recordings. Whether `+left` from the console and a script menu opened in the air
behave in the real client as decoded has not been checked in game yet.
