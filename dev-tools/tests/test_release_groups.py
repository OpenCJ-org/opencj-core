"""Upgrading one database group while other servers stay on their release and checkout."""

import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'setup'))
import host_plan
import install
import maintenance
import manage
from operations import save_json

OLDER_RELEASE = 'fixture-older'
NEWER_RELEASE = 'fixture-newer'
FIXTURE_REVISION = 'fixture-checkout-revision'


class ReleaseGroupFixture(unittest.TestCase):
    """A host plan with synthetic installation records; no Docker, database or systemd."""

    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.host = Path(temporary.name) / 'host'
        self.host.mkdir()
        self.other_checkout = Path(temporary.name) / 'opencj-core-acceptance'
        self.other_checkout.mkdir()
        (self.other_checkout / 'opencj.sh').touch()
        self.command_link = Path(temporary.name) / 'opencj'
        self.fenced_owners = []
        self.job_owners = []
        self.printed = []

    def add_server(self, name, *, release=OLDER_RELEASE, owner=None, **extra):
        instance = self.host / name
        instance.mkdir()
        database = {'mode': 'instance', 'owner_instance': str(self.host / owner)} if owner else {'mode': 'new'}
        settings = {'name': name, 'instance_dir': str(instance), 'release': release,
                    'source_revision': FIXTURE_REVISION, 'project': 'opencj-' + name, 'database': database,
                    **extra}
        install.save_installation(instance, settings)
        return instance

    def save_plan(self, *names):
        save_json(self.host / 'host-setup.json', {'host_dir': str(self.host), 'completed': list(names),
                                                   'instances': [{'name': name} for name in names]})

    def record(self, name):
        return json.loads((self.host / name / 'installation.json').read_text())

    def link_command_to(self, checkout):
        self.command_link.symlink_to(checkout / 'opencj.sh')

    def fake_maintenance(self, owner, operation, *, assume_yes=False):
        fixture = self

        class RecordedMaintenance:
            def __enter__(self):
                fixture.fenced_owners.append(owner.name)
                return self

            def __exit__(self, kind, error, traceback):
                return False

            def resume(self, start_services):
                pass

        return RecordedMaintenance()

    @staticmethod
    def fake_upgrade_instance(directory, settings, *, source_revision):
        """The real stages build images and migrate MySQL; the integration runner covers them."""
        settings['upgrade'] = {'from': settings['release'], 'to': manage.RELEASE, 'stage': 'prepared'}
        settings['release'] = manage.RELEASE
        settings['source_revision'] = source_revision
        install.save_installation(directory, settings)

    def run_upgrade(self, action):
        """Run an upgrade with only the expensive or host-changing steps replaced by recorders."""
        with patch.object(install, 'checkout_revision', return_value=FIXTURE_REVISION), \
                patch.object(manage, 'DatabaseMaintenance', side_effect=self.fake_maintenance), \
                patch.object(manage, 'upgrade_instance', side_effect=self.fake_upgrade_instance), \
                patch.object(maintenance, 'configure_instance_jobs',
                             side_effect=lambda directory, settings: self.job_owners.append(directory.name)), \
                patch.object(maintenance, 'configure_host_jobs') as host_jobs, \
                patch.object(maintenance, 'COMMAND_LINK', self.command_link), \
                patch.object(maintenance, 'install_command_link') as command_link, \
                patch('builtins.print', side_effect=lambda *parts, **options: self.printed.append(' '.join(
                    str(part) for part in parts))):
            action()
        host_jobs.assert_not_called()
        return command_link


class SingleGroupUpgradeTests(ReleaseGroupFixture):
    def test_named_upgrade_moves_only_that_database_group(self):
        self.add_server('main-de')
        self.add_server('acceptance')
        self.save_plan('main-de', 'acceptance')
        self.link_command_to(self.other_checkout)
        main_before = (self.host / 'main-de/installation.json').read_bytes()

        command_link = self.run_upgrade(
            lambda: manage.upgrade_one_group(self.host, 'acceptance', assume_yes=False))

        self.assertEqual(self.fenced_owners, ['acceptance'], 'Only acceptance\'s database may be fenced')
        self.assertEqual(self.record('acceptance')['release'], manage.RELEASE)
        self.assertEqual(self.record('acceptance')['release_checkout'], str(manage.ROOT))
        self.assertNotIn('upgrade', self.record('acceptance'))
        self.assertEqual((self.host / 'main-de/installation.json').read_bytes(), main_before,
                         'main-de\'s installation record changed')
        self.assertEqual(self.job_owners, ['acceptance'], 'Only acceptance\'s backup/prune jobs may move')
        command_link.assert_not_called()
        self.assertEqual(self.command_link.resolve(), (self.other_checkout / 'opencj.sh').resolve(),
                         '`sudo opencj` must keep pointing at the host checkout')
        output = '\n'.join(self.printed)
        self.assertIn(str(manage.ROOT / 'opencj.sh') + ' configure acceptance', output)
        self.assertIn('still use ' + str(self.other_checkout.resolve()), output)

    def test_server_sharing_a_database_upgrades_with_its_whole_group_only_after_confirmation(self):
        self.add_server('main-de')
        self.add_server('shared', owner='main-de')
        self.add_server('acceptance')
        self.save_plan('main-de', 'shared', 'acceptance')
        before = {name: (self.host / name / 'installation.json').read_bytes()
                  for name in ('main-de', 'shared', 'acceptance')}

        with patch.object(manage, 'ask_yes_no', return_value=False):
            with self.assertRaisesRegex(SystemExit, 'Nothing was changed'):
                self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'shared', assume_yes=False))
        self.assertEqual(self.fenced_owners, [], 'Declining must stop before any service is fenced')
        for name, contents in before.items():
            self.assertEqual((self.host / name / 'installation.json').read_bytes(), contents)

        with patch.object(manage, 'ask_yes_no', return_value=True):
            self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'shared', assume_yes=False))
        self.assertEqual(self.fenced_owners, ['main-de'], 'The group is fenced once, through its owner')
        self.assertEqual([self.record(name)['release'] for name in ('main-de', 'shared')], [manage.RELEASE] * 2)
        self.assertEqual(self.record('acceptance')['release'], OLDER_RELEASE)
        self.assertEqual(self.job_owners, ['main-de', 'shared'], 'Owner first, then the server sharing it')

    def test_unknown_server_is_refused_before_anything_is_fenced(self):
        self.add_server('main-de')
        self.save_plan('main-de')
        with self.assertRaisesRegex(ValueError, 'not an installed server'):
            self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'missing', assume_yes=True))
        self.assertEqual(self.fenced_owners, [])

    def test_unfinished_upgrade_to_another_release_is_refused_before_fencing(self):
        self.add_server('acceptance', upgrade={'from': OLDER_RELEASE, 'to': NEWER_RELEASE, 'stage': 'built'})
        self.save_plan('acceptance')
        before = (self.host / 'acceptance/installation.json').read_bytes()
        with self.assertRaisesRegex(ValueError, 'unfinished upgrade to ' + NEWER_RELEASE):
            self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'acceptance', assume_yes=True))
        self.assertEqual(self.fenced_owners, [], 'The group must keep running')
        self.assertEqual((self.host / 'acceptance/installation.json').read_bytes(), before)

    def test_repeated_named_upgrade_only_records_the_managing_checkout(self):
        self.add_server('acceptance', release=manage.RELEASE)
        self.save_plan('acceptance')
        self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'acceptance', assume_yes=False))
        self.assertEqual(self.fenced_owners, [], 'Nothing to migrate means no maintenance window')
        self.assertEqual(self.record('acceptance')['release_checkout'], str(manage.ROOT))


class HostUpgradeTests(ReleaseGroupFixture):
    def test_host_upgrade_leaves_a_group_staged_by_another_checkout(self):
        self.add_server('main-de')
        self.add_server('acceptance', release=NEWER_RELEASE, release_checkout=str(self.other_checkout))
        self.save_plan('main-de', 'acceptance')
        staged_before = (self.host / 'acceptance/installation.json').read_bytes()

        command_link = self.run_upgrade(lambda: manage.upgrade_host(self.host))

        self.assertEqual(self.fenced_owners, ['main-de'], 'The staged group must not be moved to this release')
        self.assertEqual((self.host / 'acceptance/installation.json').read_bytes(), staged_before)
        self.assertNotIn('release_checkout', self.record('main-de'))
        command_link.assert_called_once()
        output = '\n'.join(self.printed)
        self.assertNotIn('All servers run', output)
        self.assertIn('acceptance runs release ' + NEWER_RELEASE + ' from ' + str(self.other_checkout), output)

    def test_host_upgrade_leaves_a_newer_commit_staged_by_another_checkout(self):
        self.add_server('main-de')
        self.add_server('acceptance', release=manage.RELEASE, source_revision='fix-branch-commit',
                        release_checkout=str(self.other_checkout))
        self.save_plan('main-de', 'acceptance')
        staged_before = (self.host / 'acceptance/installation.json').read_bytes()
        self.run_upgrade(lambda: manage.upgrade_host(self.host))
        self.assertEqual(self.fenced_owners, ['main-de'], 'The fix being tried must not be rebuilt back')
        self.assertEqual((self.host / 'acceptance/installation.json').read_bytes(), staged_before)

    def test_named_upgrade_rebuilds_a_newer_commit_of_the_same_release(self):
        self.add_server('main-de', release=manage.RELEASE)
        self.add_server('acceptance', release=manage.RELEASE, source_revision='older-commit')
        self.save_plan('main-de', 'acceptance')
        self.run_upgrade(lambda: manage.upgrade_one_group(self.host, 'acceptance', assume_yes=False))
        self.assertEqual(self.fenced_owners, ['acceptance'])
        self.assertEqual(self.record('acceptance')['source_revision'], FIXTURE_REVISION)
        self.assertEqual(self.record('main-de')['source_revision'], FIXTURE_REVISION)

    def test_unfinished_upgrade_to_another_release_is_not_resumed_here(self):
        self.add_server('main-de', release=manage.RELEASE)
        self.add_server('acceptance', upgrade={'from': OLDER_RELEASE, 'to': NEWER_RELEASE, 'stage': 'built'},
                        release_checkout=str(self.other_checkout))
        self.save_plan('main-de', 'acceptance')
        self.run_upgrade(lambda: manage.upgrade_host(self.host))
        self.assertEqual(self.fenced_owners, [])
        self.assertEqual(self.record('acceptance')['upgrade']['to'], NEWER_RELEASE)

    def test_host_upgrade_takes_back_a_group_already_on_this_release(self):
        self.add_server('main-de')
        self.add_server('acceptance', release=manage.RELEASE, release_checkout=str(self.other_checkout))
        self.save_plan('main-de', 'acceptance')

        self.run_upgrade(lambda: manage.upgrade_host(self.host))

        self.assertEqual(self.fenced_owners, ['main-de'], 'acceptance already runs this release')
        self.assertNotIn('release_checkout', self.record('acceptance'))
        self.assertEqual(sorted(self.job_owners), ['acceptance', 'main-de'],
                         'Both groups\' jobs must use the host checkout again')
        self.assertIn('All servers run ' + manage.RELEASE, '\n'.join(self.printed))


class OtherReleaseCommandTests(ReleaseGroupFixture):
    def test_command_for_a_staged_server_names_its_checkout(self):
        self.add_server('acceptance', release=NEWER_RELEASE, release_checkout=str(self.other_checkout))
        self.save_plan('acceptance')
        with self.assertRaises(ValueError) as refusal:
            manage.start_instance(self.host, 'acceptance')
        message = str(refusal.exception)
        self.assertIn('acceptance runs release ' + NEWER_RELEASE, message)
        self.assertIn('sudo bash ' + str(self.other_checkout / 'opencj.sh') + ' configure acceptance', message)

    def test_command_from_the_newer_checkout_explains_both_choices_for_an_older_server(self):
        self.add_server('main-de')
        self.save_plan('main-de')
        with self.assertRaises(ValueError) as refusal:
            manage.stop_instance(self.host, 'main-de', assume_yes=True)
        message = str(refusal.exception)
        self.assertIn('main-de runs release ' + OLDER_RELEASE + ' and this checkout is ' + manage.RELEASE, message)
        self.assertIn('upgrade main-de (only its database group)', message)


class HostCheckoutTests(ReleaseGroupFixture):
    def run_install(self):
        arguments = ['host_plan.py', '--host-dir', str(self.host)]
        with patch.object(sys, 'argv', arguments), patch.object(host_plan.os, 'geteuid', return_value=0), \
                patch.object(maintenance, 'COMMAND_LINK', self.command_link), \
                patch.object(host_plan, 'apply_host_configuration') as host_configuration, \
                patch.object(host_plan.subprocess, 'run', return_value=MagicMock(returncode=0)) as commands, \
                patch('builtins.print'):
            try:
                host_plan.main()
            finally:
                self.host_configuration = host_configuration
                self.commands = commands

    def test_install_from_another_checkout_is_refused_before_host_changes(self):
        self.add_server('main-de', state='ready')
        self.add_server('acceptance', release=manage.RELEASE, state='ready', release_checkout=str(manage.ROOT))
        self.save_plan('main-de', 'acceptance')
        self.link_command_to(self.other_checkout)

        with self.assertRaisesRegex(ValueError, 'Nothing was changed') as refusal:
            self.run_install()

        self.assertIn('main-de runs release ' + OLDER_RELEASE, str(refusal.exception))
        self.host_configuration.assert_not_called()
        self.commands.assert_not_called()
        self.assertEqual(self.command_link.resolve(), (self.other_checkout / 'opencj.sh').resolve())

    def test_host_checkout_rechecks_its_own_servers_and_skips_the_staged_one(self):
        self.add_server('main-de', release=manage.RELEASE, state='ready')
        self.add_server('acceptance', release=NEWER_RELEASE, state='ready',
                        release_checkout=str(self.other_checkout))
        self.save_plan('main-de', 'acceptance')
        self.link_command_to(manage.ROOT)

        self.run_install()

        self.host_configuration.assert_called_once()
        rechecked = [call.args[0][-1] for call in self.commands.call_args_list if '--instance-dir' in call.args[0]]
        self.assertEqual(rechecked, [str(self.host / 'main-de')], 'Only same-release servers are rechecked')

    def test_matching_releases_keep_the_previous_install_behaviour(self):
        self.add_server('main-de', release=manage.RELEASE, state='ready')
        self.save_plan('main-de')
        self.link_command_to(self.other_checkout)
        self.assertEqual(host_plan.require_host_checkout(self.host, json.loads(
            (self.host / 'host-setup.json').read_text())), [])


if __name__ == '__main__':
    unittest.main()
