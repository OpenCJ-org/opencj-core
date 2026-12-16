"""The guide renders' movement model against engine measurements.

Expected values are the engine's own Pmove measurements recorded in the
cj-movement-mechanics skill (fps-height-landing.md and strafing.md), not values
computed with this model. This shows the model reproduces those cases; it does not
replay a real client or test collisions.
"""

import importlib.util
from pathlib import Path
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / "client-mod/source/guide_movement.py"
SPEC = importlib.util.spec_from_file_location("guide_movement", SCRIPT)
movement = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(movement)


class StandingJumpTest(unittest.TestCase):
    def test_peak_height_matches_the_engine_per_frame_time(self):
        measured_peaks = {3: 46.43, 4: 41.63, 8: 41.27}
        for frame_ms, measured_peak in measured_peaks.items():
            with self.subTest(frame_ms=frame_ms):
                samples = movement.standing_jump(frame_ms)
                peak = max(sample.origin[2] for sample in samples)
                self.assertAlmostEqual(peak, measured_peak, delta=0.01)

    def test_air_time_matches_the_engine_within_one_frame(self):
        measured_air_ms = {3: 747, 4: 668, 8: 672}
        for frame_ms, measured_ms in measured_air_ms.items():
            with self.subTest(frame_ms=frame_ms):
                samples = movement.standing_jump(frame_ms)
                self.assertLessEqual(abs(samples[-1].time_s * 1000 - measured_ms), frame_ms)


class StrafeTest(unittest.TestCase):
    def test_held_strafe_from_an_axis_reaches_the_measured_speed(self):
        # Held W+A from 320 u/s along an axis for 1 s, best angle every command.
        measured_speeds = {3: 463, 4: 406, 8: 428}
        for frame_ms, measured_speed in measured_speeds.items():
            with self.subTest(frame_ms=frame_ms):
                speed = movement.held_strafe(320, frame_ms, movement.LEFT, 1.0)
                self.assertAlmostEqual(speed, measured_speed, delta=2)

    def test_a_strafe_turns_towards_the_held_side(self):
        left = movement.bunny_hops(285, 0, [movement.LEFT], 3)[0]
        right = movement.bunny_hops(285, 0, [movement.RIGHT], 3)[0]
        self.assertGreater(left[-1].origin[1], 0)
        self.assertLess(right[-1].origin[1], 0)

    def test_the_view_leads_the_wish_by_the_diagonal_key(self):
        self.assertEqual(movement.view_yaw_for_wish(60, movement.LEFT), 15)
        self.assertEqual(movement.view_yaw_for_wish(60, movement.RIGHT), 105)


class BounceTest(unittest.TestCase):
    # A 3:1 face rising along +x: normal z about 0.32, inside the bounce band.
    FACE_NORMAL = (-3.0, 0.0, 1.0)

    def test_a_head_on_bounce_keeps_its_speed_up_to_the_cap(self):
        velocity = (300.0, 0.0, -200.0)
        result = movement.bounce_velocity(velocity, self.FACE_NORMAL, 0.0, 1000.0)
        speed_before = (300.0 ** 2 + 200.0 ** 2) ** 0.5
        speed_after = sum(component ** 2 for component in result) ** 0.5
        self.assertAlmostEqual(speed_after, speed_before, delta=1.5)
        self.assertGreater(result[2], 0)

    def test_the_rise_is_capped_at_the_jump_line(self):
        velocity = (400.0, 0.0, -300.0)
        result = movement.bounce_velocity(velocity, self.FACE_NORMAL, 0.0, 39.0)
        self.assertLessEqual(result[2], (2 * 800 * 39) ** 0.5 + 0.5)

    def test_a_fall_too_steep_for_the_approach_does_not_bounce(self):
        # Measured: falling 805 u/s at 300 u/s into a 68.8 degree face did not bounce.
        steep_normal = (-2.57, 0.0, 1.0)
        self.assertIsNone(movement.bounce_velocity((300.0, 0.0, -805.0), steep_normal, 0.0, 1000.0))
        self.assertIsNotNone(movement.bounce_velocity((300.0, 0.0, -511.0), steep_normal, 0.0, 1000.0))


class FaceSlideTest(unittest.TestCase):
    def test_a_bounced_player_rides_up_the_face_and_leaves_at_its_top(self):
        # A 3:1 face, 110 units tall, whose plane meets the falling hull 10 units above
        # its bottom edge, 120 units below the takeoff.
        takeoff = (330.0, 0.0, movement.TAKEOFF_SPEED_UNITS_S)
        fall = movement.fly((0.0, 0.0, 0.0), takeoff, 3, None, movement.landed_at(-120.0))
        hull_front = fall[-1].origin[0] + movement.HULL_HALF_WIDTH_UNITS
        face = movement.Face((hull_front - 10 / 3, 0.0, -130.0), (-3.0, 0.0, 1.0), -20.0)
        approach = movement.fly_into_face((0.0, 0.0, 0.0), takeoff, 3, face)
        contact = approach[-1]
        velocity = movement.bounce_velocity(contact.velocity, face.normal, contact.origin[2],
                                            movement.JUMP_HEIGHT_UNITS)
        rebound = movement.fly_along_face(contact.origin, velocity, 3, face,
                                          movement.landed_at(-1000.0), contact.time_s, 2.0)
        # The contact frame itself ends a little inside the face, as the frame that
        # reaches a plane does; every later frame below the top stays out of it.
        on_face = [sample for sample in rebound[1:] if sample.origin[2] < face.top_height]
        self.assertGreater(len(on_face), 10)
        for sample in on_face:
            self.assertGreaterEqual(face.hull_depth(sample.origin), -0.001)
        leaving = next(sample for sample in rebound if sample.origin[2] >= face.top_height)
        self.assertGreater(leaving.velocity[2], 0)
        self.assertLess(leaving.velocity[2], velocity[2])


class RpgPushTest(unittest.TestCase):
    def test_looking_down_pushes_up_by_the_measured_amount(self):
        # 64 u/s against the aim; at pitch 85 the upward part is 63.8.
        pushed = movement.rpg_push((0.0, 0.0, 0.0), 0, 85)
        self.assertAlmostEqual(pushed[2], 63.8, delta=0.05)


if __name__ == "__main__":
    unittest.main()
