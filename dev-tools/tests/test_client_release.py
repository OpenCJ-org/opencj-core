"""Client release export layout and the build comparison's IWD and dump checks."""

import io
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
import client_release


def tar_bytes(files):
    """A tar archive like `git archive` writes, with folders and files."""
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode='w') as archive:
        for name, content in files.items():
            member = tarfile.TarInfo(name)
            if content is None:
                member.type = tarfile.DIRTYPE
                archive.addfile(member)
                continue
            member.size = len(content)
            archive.addfile(member, io.BytesIO(content))
    return buffer.getvalue()


SOURCE_FILES = {
    'client-mod/': None,
    'client-mod/cod4/': None,
    'client-mod/cod4/mod.csv': b'menufile,ui_mp/hud.menu\n',
    'client-mod/cod4/ui_mp/hud.menu': b'{ }\n',
    'client-mod/source/build_client_assets_windows.py': b'# helper\n',
    'client-mod/source/flag_atlas.hlsl': b'// flags\n',
    'client-mod/source/menu_video.hlsl': b'// video\n',
    'client-mod/assets/main-menu/video/manifest.json': b'{}\n',
}


class ExportTests(unittest.TestCase):
    """The archive must have exactly the folder layout the Windows helper expects."""

    def export(self, files):
        archived = subprocess.CompletedProcess([], 0, stdout=tar_bytes(files))
        output = io.BytesIO()
        with patch.object(client_release.subprocess, 'run', return_value=archived):
            client_release.export_build_inputs('abc1234', output)
        output.seek(0)
        with tarfile.open(fileobj=output) as archive:
            return {member.name: (archive.extractfile(member).read() if member.isfile() else None)
                    for member in archive}

    def test_stage_and_renamed_sources(self):
        exported = self.export(SOURCE_FILES)
        self.assertEqual(exported['stage/mod.csv'], b'menufile,ui_mp/hud.menu\n')
        self.assertEqual(exported['stage/ui_mp/hud.menu'], b'{ }\n')
        self.assertEqual(exported['source/opencj_flag_atlas.hlsl'], b'// flags\n')
        self.assertEqual(exported['source/opencj_menu_video.hlsl'], b'// video\n')
        self.assertEqual(exported['source/opencj_menu_video_manifest.json'], b'{}\n')
        self.assertEqual(exported['source/build_client_assets_windows.py'], b'# helper\n')
        outside = [name for name in exported if not name.startswith(('stage/', 'source/'))]
        self.assertEqual(outside, [], 'Nothing may land outside stage/ and source/')

    def test_missing_build_input_is_an_error(self):
        files = dict(SOURCE_FILES)
        del files['client-mod/source/menu_video.hlsl']
        with self.assertRaises(RuntimeError) as refusal:
            self.export(files)
        self.assertIn('source/opencj_menu_video.hlsl', str(refusal.exception))


class ComparisonTests(unittest.TestCase):
    """IWDs are compared by entry contents, and dumped trees by file contents."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name)

    def write_iwd(self, name, entries, date_time):
        path = self.folder / name
        with zipfile.ZipFile(path, 'w') as archive:
            for entry_name, content in entries.items():
                archive.writestr(zipfile.ZipInfo(entry_name, date_time=date_time), content)
        return path

    def test_rebuilt_iwd_with_new_timestamps_has_the_same_contents(self):
        entries = {'weapons/mp/rpg_mp': b'WEAPONFILE', 'licenses/NOTICE': b'text'}
        live = self.write_iwd('live.iwd', entries, (2026, 12, 1, 0, 0, 0))
        rebuilt = self.write_iwd('new.iwd', entries, (2026, 12, 11, 0, 0, 0))
        with patch('builtins.print'):
            self.assertTrue(client_release.compare_iwds(live, rebuilt))

    def test_changed_and_removed_entries_are_listed(self):
        live = self.write_iwd('live.iwd', {'weapons/mp/rpg_mp': b'old', 'licenses/NOTICE': b'text'},
                              (2026, 12, 1, 0, 0, 0))
        new = self.write_iwd('new.iwd', {'weapons/mp/rpg_mp': b'new'}, (2026, 12, 1, 0, 0, 0))
        with patch('builtins.print') as output:
            self.assertFalse(client_release.compare_iwds(live, new))
        printed = [call.args[0] for call in output.call_args_list]
        self.assertIn('  removed  licenses/NOTICE', printed)
        self.assertIn('  changed  weapons/mp/rpg_mp', printed)

    def test_relative_unlinker_path_still_runs_from_the_dump_folder(self):
        with tempfile.TemporaryDirectory() as folder:
            fastfile = Path(folder) / 'mod.ff'
            fastfile.write_bytes(b'fixture')
            finished = subprocess.CompletedProcess([], 0, stdout='', stderr='')
            with patch.object(client_release.subprocess, 'run', return_value=finished) as run:
                client_release.unlink(Path('tools/Unlinker'), fastfile, Path(folder) / 'dump')
        executable = Path(run.call_args.args[0][0])
        self.assertTrue(executable.is_absolute())
        self.assertEqual(executable, Path('tools/Unlinker').resolve())

    def test_dump_differences_by_content(self):
        old_root = self.folder / 'old'
        new_root = self.folder / 'new'
        for root in (old_root, new_root):
            (root / 'ui_mp').mkdir(parents=True)
            (root / 'ui_mp' / 'same.menu').write_text('{ }')
        (old_root / 'ui_mp' / 'hud.menu').write_text('{ a }')
        (new_root / 'ui_mp' / 'hud.menu').write_text('{ b }')
        (old_root / 'ui_mp' / 'gone.menu').write_text('{ }')
        (new_root / 'ui_mp' / 'jump stats.menu').write_text('{ }')
        removed, added, changed = client_release.differing_files(old_root, new_root)
        self.assertEqual(removed, ['ui_mp/gone.menu'])
        self.assertEqual(added, ['ui_mp/jump stats.menu'])
        self.assertEqual(changed, ['ui_mp/hud.menu'])

    def test_compiled_menu_commands_come_from_the_catalogue(self):
        commands = client_release.compiled_menu_commands(Path('/dump'))
        self.assertTrue(commands, 'The compiled-menus group must list commands')
        for arguments in commands:
            self.assertIn('/dump', arguments, 'Every check reads the new dump')
            self.assertNotIn('UNLINKED_MENU_ROOT', arguments)
            self.assertNotIn('FRAME_MANIFEST', arguments)


if __name__ == '__main__':
    unittest.main()
