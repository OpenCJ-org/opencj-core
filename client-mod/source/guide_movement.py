"""Paths for the player guide's lesson renders, from CoD4's per-frame movement rules.

Each air frame follows the engine (cj-movement-mechanics skill, engine-frame.md and
strafing.md): PM_Accelerate with wish speed 190 and acceleration 1, gravity 800
integrated with the frame's average vertical speed, and every velocity component
rounded to a whole unit at the end of the frame. A strafe takes, every frame, the
wish direction on the held side that gives the most speed after rounding. A bounce
projects the velocity along the steep face, keeping its speed, and caps the rise at
the jump line (surfaces.md). An RPG shot adds 64 units/s against the aim.

The paths are what the engine computes for these inputs in free flight; they are
not recordings of a real client and ignore collisions other than the modelled ones.
Units are game units (inches), seconds and degrees; z is up.
"""

import json
import math
from pathlib import Path

GRAVITY_UNITS_S2 = 800
AIR_WISH_SPEED_UNITS_S = 190
STOP_SPEED_UNITS_S = 100
GROUND_FRICTION = 5.5
JUMP_HEIGHT_UNITS = 39
TAKEOFF_SPEED_UNITS_S = math.sqrt(2 * GRAVITY_UNITS_S2 * JUMP_HEIGHT_UNITS)
RPG_PUSH_UNITS_S = 64
# The player hull is 30 units wide (mins -15, maxs 15).
HULL_HALF_WIDTH_UNITS = 15
# Strafe candidates: every 0.05 degrees on the held side, like the 0.05-degree view
# sweep the autostrafe tests compare against (strafing.md).
STRAFE_SWEEP_STEP_DEGREES = 0.05
STRAFE_SWEEP_LIMIT_DEGREES = 120
# Prefer an angle a little beyond the textbook one when several give the same
# rounded speed (strafing.md, "Rounding-aware best angle").
STRAFE_TIE_MARGIN_DEGREES = 0.25
# W+A wishes 45 degrees left of the view, W+D 45 degrees right.
DIAGONAL_KEY_OFFSET_DEGREES = 45
LEFT = 1
RIGHT = -1
FRAME_MS_BY_RATE = {333: 3, 250: 4, 125: 8}
# The FPS wheel's zone table (client-mod/source/fps_wheel_zones.json): one column per
# 360/8192 degrees of view yaw, column 0 at yaw 90, measured with the engine for the
# standard rates at 450 u/s (it matches the engine's best rate from 350 to 600 u/s).
ZONE_TABLE = Path(__file__).resolve().parent / "fps_wheel_zones.json"
ZONE_COLUMNS = 8192
ZONE_NORTH_YAW_DEGREES = 90.0
ZONE_STRIPS = {LEFT: "was_slow", RIGHT: "wds_slow"}


class Sample:
    """One frame's end state: time, origin, velocity and the view yaw, plus the
    command that produced it (frame time and held strafe side) when there was one."""

    def __init__(self, time_s, origin, velocity, view_yaw_degrees, frame_ms=None, side=None):
        self.time_s = time_s
        self.origin = origin
        self.velocity = velocity
        self.view_yaw_degrees = view_yaw_degrees
        self.frame_ms = frame_ms
        self.side = side

    def horizontal_speed(self):
        return math.hypot(self.velocity[0], self.velocity[1])


def snap(value):
    """Sys_SnapVector: round to the nearest whole unit, halves to even like rint."""
    return float(round(value))


def accelerate(velocity_x, velocity_y, wish_yaw_degrees, frame_s):
    """PM_Accelerate in the air: add up to 190 x frame time along the wish direction."""
    wish_x = math.cos(math.radians(wish_yaw_degrees))
    wish_y = math.sin(math.radians(wish_yaw_degrees))
    room = AIR_WISH_SPEED_UNITS_S - (velocity_x * wish_x + velocity_y * wish_y)
    if room <= 0:
        return velocity_x, velocity_y
    step = min(room, frame_s * max(STOP_SPEED_UNITS_S, AIR_WISH_SPEED_UNITS_S))
    return velocity_x + step * wish_x, velocity_y + step * wish_y


def best_strafe_yaw(velocity_x, velocity_y, side, frame_s):
    """The wish yaw on the held side with the most horizontal speed after rounding."""
    heading = math.degrees(math.atan2(velocity_y, velocity_x))
    speed = math.hypot(velocity_x, velocity_y)
    textbook = 90.0
    if speed > 0:
        step = frame_s * AIR_WISH_SPEED_UNITS_S
        textbook = math.degrees(math.acos(max(-1.0, min(1.0, (AIR_WISH_SPEED_UNITS_S - step) / speed))))
    preferred = textbook + STRAFE_TIE_MARGIN_DEGREES
    best_key = None
    best_yaw = heading
    candidate_count = round(STRAFE_SWEEP_LIMIT_DEGREES / STRAFE_SWEEP_STEP_DEGREES)
    for candidate in range(candidate_count + 1):
        offset = candidate * STRAFE_SWEEP_STEP_DEGREES
        yaw = heading + side * offset
        new_x, new_y = accelerate(velocity_x, velocity_y, yaw, frame_s)
        rounded_speed = math.hypot(snap(new_x), snap(new_y))
        key = (rounded_speed, -abs(offset - preferred))
        if best_key is None or key > best_key:
            best_key = key
            best_yaw = yaw
    return best_yaw


def air_frame(origin, velocity, wish_yaw_degrees, frame_ms):
    """One air command: acceleration, gravity, movement, then rounded velocity."""
    frame_s = frame_ms / 1000
    velocity_x = velocity[0]
    velocity_y = velocity[1]
    if wish_yaw_degrees is not None:
        velocity_x, velocity_y = accelerate(velocity_x, velocity_y, wish_yaw_degrees, frame_s)
    end_vertical = velocity[2] - GRAVITY_UNITS_S2 * frame_s
    new_origin = (
        origin[0] + velocity_x * frame_s,
        origin[1] + velocity_y * frame_s,
        origin[2] + (velocity[2] + end_vertical) / 2 * frame_s,
    )
    return new_origin, (snap(velocity_x), snap(velocity_y), snap(end_vertical))


def ground_frame(velocity, frame_ms):
    """One ground command of a bunny hop: friction for the frame before the next jump."""
    frame_s = frame_ms / 1000
    speed = math.hypot(velocity[0], velocity[1])
    if speed < 1:
        return (0.0, 0.0, 0.0)
    drop = max(STOP_SPEED_UNITS_S, speed) * GROUND_FRICTION * frame_s
    scale = max(0.0, speed - drop) / speed
    return (snap(velocity[0] * scale), snap(velocity[1] * scale), 0.0)


def view_yaw_for_wish(wish_yaw_degrees, side):
    """The view yaw that makes W+A (left) or W+D (right) wish along wish_yaw."""
    return wish_yaw_degrees - side * DIAGONAL_KEY_OFFSET_DEGREES


def fly(origin, velocity, frame_ms, side, stop, time_s=0.0, max_time_s=5.0):
    """Air frames until stop(previous, sample) is true; side None holds no keys.

    Returns every sample, starting with the given state. The view yaw is the
    strafing view for a held side, otherwise the direction of motion.
    """
    heading = math.degrees(math.atan2(velocity[1], velocity[0]))
    samples = [Sample(time_s, origin, velocity, heading)]
    while time_s < max_time_s:
        wish_yaw = None
        view_yaw = math.degrees(math.atan2(velocity[1], velocity[0]))
        if side is not None:
            wish_yaw = best_strafe_yaw(velocity[0], velocity[1], side, frame_ms / 1000)
            view_yaw = view_yaw_for_wish(wish_yaw, side)
        origin, velocity = air_frame(origin, velocity, wish_yaw, frame_ms)
        time_s += frame_ms / 1000
        sample = Sample(time_s, origin, velocity, view_yaw, frame_ms, side)
        previous = samples[-1]
        samples.append(sample)
        if stop(previous, sample):
            break
    return samples


def landed_at(height):
    """A stop rule: falling through the given height."""
    def stop(previous, sample):
        return sample.velocity[2] < 0 and sample.origin[2] <= height
    return stop


def standing_jump(frame_ms):
    """A jump straight up from rest at one frame time, back to the takeoff height."""
    return fly((0.0, 0.0, 0.0), (0.0, 0.0, TAKEOFF_SPEED_UNITS_S), frame_ms, None, landed_at(0.0))


def held_strafe(start_speed, frame_ms, side, duration_s):
    """Strafe on one side from an axis-aligned speed for a time, with no gravity effect
    on the measurement (strafing.md's held W+A test: speed after the duration)."""
    origin = (0.0, 0.0, 0.0)
    velocity = (start_speed, 0.0, 0.0)
    frames = round(duration_s * 1000 / frame_ms)
    for _ in range(frames):
        wish_yaw = best_strafe_yaw(velocity[0], velocity[1], side, frame_ms / 1000)
        origin, velocity = air_frame(origin, velocity, wish_yaw, frame_ms)
        velocity = (velocity[0], velocity[1], 0.0)
    return math.hypot(velocity[0], velocity[1])


def bunny_hops(start_speed, heading_degrees, sides, frame_ms):
    """Consecutive strafe jumps on flat ground, one strafe side per jump.

    Each landing has one ground frame of friction before the next jump. Returns one
    list of samples per jump.
    """
    origin = (0.0, 0.0, 0.0)
    heading = math.radians(heading_degrees)
    velocity = (start_speed * math.cos(heading), start_speed * math.sin(heading), 0.0)
    jumps = []
    time_s = 0.0
    for side in sides:
        velocity = (velocity[0], velocity[1], TAKEOFF_SPEED_UNITS_S)
        samples = fly(origin, velocity, frame_ms, side, landed_at(0.0), time_s)
        jumps.append(samples)
        last = samples[-1]
        origin = (last.origin[0], last.origin[1], 0.0)
        velocity = ground_frame(last.velocity, frame_ms)
        time_s = last.time_s + frame_ms / 1000
    return jumps


class FpsZones:
    """The engine-measured best standard frame rate for W+A and W+D by view yaw."""

    def __init__(self, path=ZONE_TABLE):
        strips = json.loads(Path(path).read_text())["strips"]
        self.runs = {side: strips[name] for side, name in ZONE_STRIPS.items()}

    def best_rate(self, side, view_yaw_degrees):
        column = math.floor((ZONE_NORTH_YAW_DEGREES - view_yaw_degrees) / 360 * ZONE_COLUMNS)
        column %= ZONE_COLUMNS
        rate = None
        for start_column, run_rate in self.runs[side]:
            if start_column > column:
                break
            rate = run_rate
        return rate


def strafe_with_fps(origin, velocity, zones, rates, side_at, stop, time_s=0.0,
                    in_order=True, max_time_s=5.0):
    """A strafe whose frame rate follows the FPS wheel's zones, as a player watching it.

    side_at(previous_sample) gives the held side for the next command. Each command
    takes the rate the zones give for the current view; with in_order the rates only
    move forward through the given sequence (333 then 250 then 125, as a technique is
    played), otherwise any of them may follow any other. Returns every sample,
    starting with the given state.
    """
    heading = math.degrees(math.atan2(velocity[1], velocity[0]))
    samples = [Sample(time_s, origin, velocity, heading)]
    rate_index = 0
    first_side = side_at(samples[-1])
    view_yaw = view_yaw_for_wish(best_strafe_yaw(velocity[0], velocity[1], first_side,
                                                 FRAME_MS_BY_RATE[rates[0]] / 1000), first_side)
    while time_s < max_time_s:
        side = side_at(samples[-1])
        zone_rate = zones.best_rate(side, view_yaw)
        if in_order:
            if zone_rate in rates[rate_index + 1:]:
                rate_index = rates.index(zone_rate)
            rate = rates[rate_index]
        else:
            rate = zone_rate if zone_rate in rates else rates[rate_index]
        frame_ms = FRAME_MS_BY_RATE[rate]
        wish_yaw = best_strafe_yaw(velocity[0], velocity[1], side, frame_ms / 1000)
        view_yaw = view_yaw_for_wish(wish_yaw, side)
        origin, velocity = air_frame(origin, velocity, wish_yaw, frame_ms)
        time_s += frame_ms / 1000
        sample = Sample(time_s, origin, velocity, view_yaw, frame_ms, side)
        previous = samples[-1]
        samples.append(sample)
        if stop(previous, sample):
            break
    return samples


def bounce_velocity(velocity, face_normal, contact_height, jump_line_height):
    """PM_ProjectVelocity along a steep face, then the jump-line cap.

    IW3 keeps the horizontal velocity, gives it the vertical speed that lies in the
    face, and scales the result back to the original speed (surfaces.md). It does
    this only when that vertical speed is above the fall speed, which is the
    "falling too fast for the approach" condition: otherwise this returns None.
    """
    normal_length = math.sqrt(sum(component * component for component in face_normal))
    normal = [component / normal_length for component in face_normal]
    in_face_vertical = -(velocity[0] * normal[0] + velocity[1] * normal[1]) / normal[2]
    if -velocity[2] >= in_face_vertical:
        return None
    projected = [velocity[0], velocity[1], in_face_vertical]
    speed = math.sqrt(sum(v * v for v in velocity))
    projected_speed = math.sqrt(sum(p * p for p in projected))
    projected = [p * speed / projected_speed for p in projected]
    room = jump_line_height - contact_height
    if room <= 0:
        return None
    projected[2] = min(projected[2], math.sqrt(2 * GRAVITY_UNITS_S2 * room))
    return tuple(snap(component) for component in projected)


class Face:
    """A steep bounce face: a plane through a point, its unit normal towards the
    player, and the height of its top edge."""

    def __init__(self, point, normal, top_height):
        length = math.sqrt(sum(component * component for component in normal))
        self.point = point
        self.normal = tuple(component / length for component in normal)
        self.top_height = top_height

    def hull_depth(self, origin):
        """How far the hull's bottom corner nearest the face lies in front of it;
        negative when the hull has moved into the face."""
        corner = [origin[0], origin[1], origin[2]]
        for axis in (0, 1):
            if self.normal[axis] != 0:
                corner[axis] -= math.copysign(HULL_HALF_WIDTH_UNITS, self.normal[axis])
        return sum((c - p) * n for c, p, n in zip(corner, self.point, self.normal))


def fly_into_face(origin, velocity, frame_ms, face, time_s=0.0, max_time_s=5.0):
    """Free flight until the hull meets the face; the last sample is the contact."""
    def touches(previous, sample):
        return face.hull_depth(sample.origin) <= 0

    return fly(origin, velocity, frame_ms, None, touches, time_s, max_time_s)


def fly_along_face(origin, velocity, frame_ms, face, stop, time_s=0.0, max_time_s=5.0):
    """Free flight that the face's collision keeps out of the face below its top.

    PM_StepSlideMove clips the velocity against a plane it runs into, so a player
    bounced along a face slides up it until clearing the top edge. Modelled by
    moving the hull back out along the normal and removing the velocity into it.
    """
    heading = math.degrees(math.atan2(velocity[1], velocity[0]))
    samples = [Sample(time_s, origin, velocity, heading)]
    while time_s < max_time_s:
        origin, velocity = air_frame(origin, velocity, None, frame_ms)
        depth = face.hull_depth(origin)
        if depth < 0 and origin[2] < face.top_height:
            origin = tuple(o - depth * n for o, n in zip(origin, face.normal))
            into_face = sum(v * n for v, n in zip(velocity, face.normal))
            if into_face < 0:
                velocity = tuple(snap(v - into_face * n) for v, n in zip(velocity, face.normal))
        time_s += frame_ms / 1000
        sample = Sample(time_s, origin, velocity, heading)
        previous = samples[-1]
        samples.append(sample)
        if stop(previous, sample):
            break
    return samples


def rpg_push(velocity, aim_yaw_degrees, aim_pitch_down_degrees):
    """The stock RPG push: 64 units/s against the aim direction."""
    pitch = math.radians(aim_pitch_down_degrees)
    yaw = math.radians(aim_yaw_degrees)
    aim = (math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), -math.sin(pitch))
    return tuple(v - RPG_PUSH_UNITS_S * a for v, a in zip(velocity, aim))
