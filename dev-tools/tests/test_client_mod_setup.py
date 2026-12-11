"""Client mod installation, full restarts and the offered-mod check in `opencj status`."""

import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'setup'))
import client_mod
import install
import manage
import service_control
import status

# A console reply in the shape CoD4x prints for a dvar query, colour codes included.
FASTFILE_NAMES_REPLY = (']sv_referencedFFNames\n"sv_referencedFFNames" is: "code_post_gfx_mp common_mp '
                        'mods/opencj/mod usermaps/mp_test usermaps/mp_test_load^7" default: "" info: "Names"\n')
FASTFILE_SIZES_REPLY = (']sv_referencedFFCheckSums\n"sv_referencedFFCheckSums" is: "89196 13517381 2240923 '
                        '24512544 279^7" default: "" info: "Checksums"\n')


def write_iwd(path, entries):
    with zipfile.ZipFile(path, 'w') as archive:
        for name, content in entries.items():
            archive.writestr(name, content)


class OfferedFastfileTests(unittest.TestCase):
    """The size a server offers is read from the position of the OpenCJ mod in its fastfile list."""

    def test_reads_the_mod_size_at_its_list_position(self):
        names = client_mod.console_dvar(FASTFILE_NAMES_REPLY, client_mod.FASTFILE_NAMES_DVAR)
        sizes = client_mod.console_dvar(FASTFILE_SIZES_REPLY, client_mod.FASTFILE_SIZES_DVAR)
        self.assertEqual(client_mod.offered_fastfile_bytes(names, sizes), 2240923)

    def test_refuses_lists_that_cannot_be_matched(self):
        cases = {
            'different lengths': ('common_mp mods/opencj/mod', '1 2 3'),
            'mod not offered': ('common_mp usermaps/mp_test', '1 2'),
            'size not a number': ('common_mp mods/opencj/mod', '1 abc'),
        }
        for label, (names, sizes) in cases.items():
            with self.subTest(label), self.assertRaises(RuntimeError):
                client_mod.offered_fastfile_bytes(names, sizes)

    def test_missing_dvar_is_an_error_not_an_empty_value(self):
        with self.assertRaises(RuntimeError):
            client_mod.console_dvar('Unknown command "sv_referencedFFNames"\n', client_mod.FASTFILE_NAMES_DVAR)


class HostFixture(unittest.TestCase):
    """A host plan with two installations that share one mod folder holding a live pair."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.host = Path(temporary.name) / 'host'
        self.mod_dir = Path(temporary.name) / 'assets' / 'mod'
        self.mod_dir.mkdir(parents=True)
        (self.mod_dir / 'mod.ff').write_bytes(b'old fastfile')
        write_iwd(self.mod_dir / 'z_opencj.iwd', {'images/old.iwi': b'old'})
        self.names = ['main-de', 'acceptance']
        for name in self.names:
            (self.host / name).mkdir(parents=True)
            (self.host / name / 'installation.json').write_text(json.dumps({'mod_dir': str(self.mod_dir)}))
        (self.host / 'host-setup.json').write_text(json.dumps({'completed': self.names}))
        self.build = Path(temporary.name) / 'build'
        self.build.mkdir()
        (self.build / 'mod.ff').write_bytes(b'new fastfile!')
        write_iwd(self.build / 'z_opencj.iwd', {'images/new.iwi': b'new'})


class ClientModInstallTests(HostFixture):
    """Both files are replaced together, the previous pair is kept, and unrestarted servers are reported."""

    def run_install(self, *, running, restart_error=None, offered_bytes=None):
        restarted = []

        def restart_instance(host, name, *, assume_yes):
            if restart_error is not None:
                raise restart_error
            restarted.append(name)

        expected_bytes = len(b'new fastfile!') if offered_bytes is None else offered_bytes
        with patch.object(client_mod.install, 'load_installation', lambda instance: {}), \
                patch.object(client_mod.install, 'server_is_running', lambda instance, settings: instance.name in running), \
                patch.object(client_mod.install, 'compose', lambda *arguments, **options: 'container'), \
                patch.object(client_mod, 'advertised_mod_bytes', lambda container: expected_bytes), \
                patch.object(manage, 'restart_instance', restart_instance), \
                patch('builtins.print'):
            result = client_mod.install_client_mod(self.host, self.build / 'mod.ff', self.build / 'z_opencj.iwd',
                                                   assume_yes=False)
        return result, restarted

    def backups(self):
        return sorted(self.mod_dir.parent.glob(client_mod.BACKUP_PREFIX + '*'))

    def test_installs_both_files_keeps_the_previous_pair_and_restarts_running_servers(self):
        result, restarted = self.run_install(running={'main-de'})
        self.assertEqual(result, 0)
        self.assertEqual(restarted, ['main-de'], 'Only the running server is restarted')
        self.assertEqual((self.mod_dir / 'mod.ff').read_bytes(), b'new fastfile!')
        self.assertEqual(zipfile.ZipFile(self.mod_dir / 'z_opencj.iwd').namelist(), ['images/new.iwi'])
        [backup] = self.backups()
        self.assertEqual((backup / 'mod.ff').read_bytes(), b'old fastfile')
        self.assertEqual(zipfile.ZipFile(backup / 'z_opencj.iwd').namelist(), ['images/old.iwi'])
        self.assertEqual(sorted(path.name for path in self.mod_dir.iterdir()), ['mod.ff', 'z_opencj.iwd'],
                         'No temporary file may stay in the folder every server links IWDs from')

    def test_a_refused_restart_leaves_the_new_files_and_reports_unfinished_work(self):
        result, restarted = self.run_install(running={'main-de'}, restart_error=SystemExit('players connected'))
        self.assertEqual(result, 1, 'The command must not report success while a server offers the old file')
        self.assertEqual((self.mod_dir / 'mod.ff').read_bytes(), b'new fastfile!')

    def test_a_server_still_offering_the_old_size_after_restart_is_an_error(self):
        with self.assertRaises(RuntimeError):
            self.run_install(running={'main-de'}, offered_bytes=len(b'old fastfile'))

    def test_damaged_build_changes_nothing(self):
        (self.build / 'z_opencj.iwd').write_bytes(b'not a zip archive')
        with self.assertRaises(ValueError):
            self.run_install(running={'main-de'})
        self.assertEqual((self.mod_dir / 'mod.ff').read_bytes(), b'old fastfile')
        self.assertEqual(self.backups(), [])


class RestartTests(unittest.TestCase):
    """A restart refuses to disconnect players unless told to, and brings back the active map."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.host = Path(temporary.name)
        (self.host / 'main-de').mkdir()

    def run_restart(self, *, players, assume_yes=False, answer=None, running=True):
        calls = []

        def ask_yes_no(label, default):
            calls.append(('asked', label))
            if answer is None:
                raise EOFError
            return answer

        def start_services(instance, settings, *, active_map=''):
            calls.append(('start', active_map, (instance / install.HOLD_RECORD).exists()))

        with patch.object(install, 'load_installation', lambda instance: {}), \
                patch.object(service_control, 'require_available', lambda instance: None), \
                patch.object(install, 'silence_legacy_private_bridge', lambda instance, settings: None), \
                patch.object(install, 'server_is_running', lambda instance, settings: running), \
                patch.object(install, 'current_boot', lambda: 'boot'), \
                patch.object(install, 'check_ready', lambda instance, settings: calls.append(('ready',))), \
                patch.object(service_control, 'active_game',
                             lambda instance, settings: {'map': 'mp_test', 'players': players}), \
                patch.object(manage, 'ask_yes_no', ask_yes_no), \
                patch.object(manage, 'stop_held', lambda instance, settings: calls.append(('stop',))), \
                patch.object(manage, 'start_services', start_services), \
                patch('builtins.print'):
            manage.restart_instance(self.host, 'main-de', assume_yes=assume_yes)
        return calls

    def test_empty_server_restarts_and_loads_its_map(self):
        calls = self.run_restart(players=[])
        self.assertEqual(calls, [('stop',), ('start', 'mp_test', True), ('ready',)],
                         'The watchdog hold must cover the stop, and the captured map must be restored')
        self.assertFalse((self.host / 'main-de' / install.HOLD_RECORD).exists(),
                         'The hold must be lifted once the server runs again')

    def test_connected_players_without_an_answer_change_nothing(self):
        with self.assertRaises(SystemExit) as refusal:
            self.run_restart(players=['Alice', 'Bob'])
        self.assertIn('Alice, Bob', str(refusal.exception), 'The refusal names who is connected')
        self.assertFalse((self.host / 'main-de' / install.HOLD_RECORD).exists())

    def test_operator_can_confirm_or_skip_the_question(self):
        for label, options in (('answered yes', {'answer': True}), ('--yes', {'assume_yes': True})):
            with self.subTest(label):
                calls = self.run_restart(players=['Alice'], **options)
                self.assertIn(('stop',), calls)

    def test_stopped_server_is_not_started_by_a_restart(self):
        with self.assertRaises(RuntimeError):
            self.run_restart(players=[], running=False)


class StatusClientModTests(HostFixture):
    """`opencj status` lists the shared files and flags a server that still offers an older mod.ff."""

    def show(self, offered_bytes):
        report = status.Report()
        installations = [(name, self.host / name, {'mod_dir': str(self.mod_dir)}) for name in self.names]
        running = {'main-de'}
        with patch.object(status.install, 'compose',
                          lambda instance, settings, *arguments, **options: 'container' if instance.name in running else ''), \
                patch.object(status.client_mod, 'advertised_mod_bytes', lambda container: offered_bytes), \
                patch('builtins.print') as output:
            status.show_client_mod(installations, report)
        printed = '\n'.join(' '.join(str(part) for part in call.args) for call in output.call_args_list)
        return report.attention, printed

    def test_current_mod_needs_no_attention(self):
        attention, printed = self.show(len(b'old fastfile'))
        self.assertEqual(attention, [])
        self.assertIn('offers this mod.ff', printed)

    def test_older_mod_asks_for_a_restart(self):
        attention, _ = self.show(999)
        self.assertEqual(attention, ['main-de offers an older mod.ff (999 bytes): restart it with sudo opencj restart main-de'])


if __name__ == '__main__':
    unittest.main()
