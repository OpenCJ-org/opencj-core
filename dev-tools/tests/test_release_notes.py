"""The version in VERSION has its release note, as the release notes rule requires."""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
# A note starts with its title, then these two lines (docs/releases/README.md).
HEADER_LINES = 3


class CurrentReleaseNote(unittest.TestCase):
    """Reads the real VERSION and docs/releases; proves the files agree, not what they say."""

    def setUp(self):
        self.version = (ROOT / 'VERSION').read_text(encoding='utf-8').strip()
        self.note = ROOT / 'docs/releases' / (self.version + '.md')

    def test_note_exists_for_current_version(self):
        self.assertTrue(self.note.is_file(), 'missing release note for ' + self.version)

    def test_note_header_names_this_version_and_a_date(self):
        header = self.note.read_text(encoding='utf-8').splitlines()[:HEADER_LINES]

        self.assertIn('Version: ' + self.version, header, "the note's Version line must equal VERSION")
        released = [line for line in header if line.startswith('Released: ')]
        self.assertEqual(len(released), 1, 'the note needs one Released line: ' + repr(header))
        self.assertRegex(released[0], r'^Released: [0-9]{4}-[0-9]{2}-[0-9]{2}$')


if __name__ == '__main__':
    unittest.main()
