"""Shared discovery must reject missing skills, copied aliases and stale imports."""

import importlib.util
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location(
    'agent_skills', Path(__file__).resolve().parents[1] / 'scripts/agent_skills.py'
)
skills = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(skills)


class SharedSkillsTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.source = self.root / '.agents/skills/example'
        self.source.mkdir(parents=True)
        (self.source / 'SKILL.md').write_text(
            '---\nname: example\ndescription: Use for a synthetic task.\n---\n\nRead current policy.\n'
        )
        self.alias = self.root / '.claude/skills/example'
        self.alias.parent.mkdir(parents=True)
        self.alias.symlink_to('../../.agents/skills/example', target_is_directory=True)

    def test_catalogue_reuses_canonical_metadata(self):
        catalogue = skills.skill_catalogue(self.root)
        self.assertEqual(catalogue[0]['name'], 'example')
        self.assertEqual(catalogue[0]['source'], '.agents/skills/example/SKILL.md')
        self.assertEqual(catalogue[0]['description'], 'Use for a synthetic task.')

    def test_missing_claude_entry_is_rejected(self):
        self.alias.unlink()
        with self.assertRaisesRegex(ValueError, 'same nonempty skill set'):
            skills.skill_catalogue(self.root)

    def test_copied_entry_cannot_silently_fork_the_workflow(self):
        self.alias.unlink()
        self.alias.mkdir()
        (self.alias / 'SKILL.md').write_bytes((self.source / 'SKILL.md').read_bytes())
        with self.assertRaisesRegex(ValueError, 'must link'):
            skills.skill_catalogue(self.root)

    def test_renamed_metadata_is_rejected(self):
        (self.source / 'SKILL.md').write_text('---\nname: stale\ndescription: Example\n---\n')
        with self.assertRaisesRegex(ValueError, 'match its directory'):
            skills.skill_catalogue(self.root)

    def test_missing_claude_import_is_rejected(self):
        (self.root / 'CLAUDE.md').write_text('@missing-policy.md\n')
        with self.assertRaisesRegex(ValueError, 'Invalid instruction import'):
            skills.check_instruction_imports(self.root)

    def test_actual_repository_discovery(self):
        self.assertGreater(len(skills.skill_catalogue(skills.ROOT)), 0)
        skills.check_instruction_imports(skills.ROOT)


if __name__ == '__main__':
    unittest.main()
