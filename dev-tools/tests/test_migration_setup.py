"""Migration boundaries: corrupted transfers, retry preservation, topology and website grants."""

import gzip
from contextlib import ExitStack
import importlib.util
import json
import os
import shutil
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import host_plan
import migration
import maintenance
import operations
import source
import website
from operations import save_json


class MigrationSetupTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.bundle = self.root / 'bundle'
        for name in ('game/main', 'game/zone', 'game/usermaps', 'mod', 'runtime'):
            (self.bundle / name).mkdir(parents=True, exist_ok=True)
        for name in ('game/main/base.iwd', 'game/zone/map.ff', 'game/steam_api.so',
                     'game/steamclient.so', 'mod/mod.ff', 'mod/mod.iwd',
                     'runtime/mods/opencj/checkpoints/draft.a', 'database.sql'):
            path = self.bundle / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'fixture bytes')
        self.manifest = {
            'format': source.FORMAT_VERSION, 'database': 'fixture_cod4', 'map': 'mp_killhouse',
            'mysql_version': '8.0.46', 'tables': {}, 'files': source.bundle_inventory(self.bundle),
        }
        save_json(self.bundle / 'manifest.json', self.manifest)

    def maps_only_bundle(self):
        exported = self.root / 'maps-only'
        source_map = self.bundle / 'game/usermaps/mp_fixture/mp_fixture.ff'
        source_map.parent.mkdir(parents=True)
        source_map.write_bytes(b'custom map bytes')
        selected = {'game': str(self.bundle / 'game'), 'mod': str(self.bundle / 'mod')}
        source.copy_assets(selected, exported, without_base_game=True)
        shutil.copytree(self.bundle / 'runtime', exported / 'runtime')
        (exported / 'database.sql').write_bytes(b'fixture database')
        manifest = dict(self.manifest, includes_base_game=False, includes_assets=True,
                        files=source.bundle_inventory(exported))
        save_json(exported / 'manifest.json', manifest)
        return exported, manifest

    def test_fresh_game_export_keeps_maps_mod_and_drafts_without_old_stock_files(self):
        exported, manifest = self.maps_only_bundle()
        migration.validate_bundle(exported)
        self.assertEqual((exported / 'game/usermaps/mp_fixture/mp_fixture.ff').read_bytes(),
                         b'custom map bytes')
        self.assertEqual((exported / 'mod/mod.ff').read_bytes(), b'fixture bytes')
        self.assertTrue((exported / 'runtime/mods/opencj/checkpoints/draft.a').is_file())
        for name in ('main', 'zone', 'steam_api.so', 'steamclient.so'):
            self.assertFalse((exported / 'game' / name).exists(), name)

    def test_export_copies_selected_usermaps_instead_of_hidden_game_directory(self):
        player_maps = self.root / 'player maps'
        selected_map = player_maps / 'mp_selected/mp_selected.ff'
        selected_map.parent.mkdir(parents=True)
        selected_map.write_bytes(b'player map bytes')
        hidden_map = self.bundle / 'game/usermaps/mp_hidden/mp_hidden.ff'
        hidden_map.parent.mkdir(parents=True)
        hidden_map.write_bytes(b'hidden map bytes')
        selected = {'game': str(self.bundle / 'game'), 'mod': str(self.bundle / 'mod'),
                    'usermaps': str(player_maps)}

        for without_base_game in (False, True):
            with self.subTest(without_base_game=without_base_game):
                exported = self.root / ('export-' + str(without_base_game))
                source.copy_assets(selected, exported, without_base_game=without_base_game)
                self.assertEqual((exported / 'game/usermaps/mp_selected/mp_selected.ff').read_bytes(),
                                 b'player map bytes')
                self.assertFalse((exported / 'game/usermaps/mp_hidden').exists())
                self.assertEqual(selected_map.read_bytes(), b'player map bytes')

    def test_fresh_game_bundle_cannot_smuggle_old_base_game_files(self):
        exported, manifest = self.maps_only_bundle()
        (exported / 'game/steam_api.so').write_bytes(b'old library')
        manifest['files'] = source.bundle_inventory(exported)
        save_json(exported / 'manifest.json', manifest)
        with self.assertRaisesRegex(ValueError, 'base-game files'):
            migration.validate_bundle(exported)

    def test_fresh_game_map_publication_and_retry_preserve_new_stock_files(self):
        exported, manifest = self.maps_only_bundle()
        instance = self.root / 'destination'
        instance.mkdir()
        target = migration.shared_assets_root(instance) / 'game'
        shutil.copytree(self.bundle / 'game', target)
        fresh_library = target / 'steam_api.so'
        fresh_library.write_bytes(b'fresh Steam support library')
        (target / 'usermaps/mp_fixture/mp_fixture.ff').unlink()
        settings = {'migration': {'game_source': 'steamcmd'}}

        def copy_rsync(command, **options):
            self.assertEqual(command[:3], ['rsync', '-rtp', '--no-links'])
            shutil.copytree(command[3], command[4], dirs_exist_ok=True)

        with patch.object(migration, 'run', side_effect=copy_rsync):
            migration.publish_shared_assets(instance, settings, exported, manifest)
        self.assertEqual(fresh_library.read_bytes(), b'fresh Steam support library')
        self.assertEqual((target / 'usermaps/mp_fixture/mp_fixture.ff').read_bytes(), b'custom map bytes')
        migration.validate_bundle(exported, published_kinds=settings['migration']['published_kinds'])
        migration.publish_shared_assets(instance, settings, exported, manifest)
        self.assertEqual(fresh_library.read_bytes(), b'fresh Steam support library')

    def test_fresh_maps_cannot_replace_missing_base_game(self):
        exported, manifest = self.maps_only_bundle()
        instance = self.root / 'destination'
        instance.mkdir()
        with self.assertRaises(ValueError):
            migration.publish_shared_assets(instance, {'migration': {}}, exported, manifest)
        self.assertTrue((exported / 'game/usermaps/mp_fixture/mp_fixture.ff').is_file())

    def test_busy_source_stays_untouched_and_waits_for_exclusive_access(self):
        directory = self.root / 'main'
        directory.mkdir()
        lock_path = directory / '.setup.lock'
        target = self.root / 'snapshot'
        with ExitStack() as owner, patch.object(source, 'export_locked', return_value='snapshot') as export:
            owner.enter_context(operations.operation_lock(lock_path))
            with patch.object(source, 'SOURCE_LOCK_WAIT_SECONDS', 0):
                with self.assertRaisesRegex(operations.OperationInProgress, 'main/.setup.lock'):
                    source.export_source(directory, target, intent='rehearsal', without_assets=True)
            export.assert_not_called()
            self.assertFalse(target.exists())

            def inspect_exclusive_lock(*args, **kwargs):
                with self.assertRaises(operations.OperationInProgress):
                    with operations.operation_lock(lock_path):
                        self.fail('Snapshot lost its exclusive lock')
                return 'snapshot'

            export.side_effect = inspect_exclusive_lock
            with patch.object(operations.time, 'sleep', side_effect=lambda seconds: owner.close()) as wait:
                result = source.export_source(directory, target, intent='rehearsal', without_assets=True)
            self.assertEqual(result, 'snapshot')
            wait.assert_called_once()
            export.assert_called_once()

    def test_busy_local_copy_reports_source_and_can_retry_without_reset(self):
        instance = self.root / 'acceptance'
        instance.mkdir()
        selected = {'transport': 'local', 'shared_assets': True, 'intent': 'rehearsal',
                    'source_instance': str(self.root / 'main'), 'source_bundle': str(self.bundle),
                    'source_root': str(ROOT)}
        settings = {'migration': selected, 'database': {}}
        with patch.object(migration, 'run', side_effect=operations.CommandFailed('fixture lock', os.EX_TEMPFAIL)):
            with self.assertRaisesRegex(RuntimeError, r'snapshot is busy .*main.*sudo lslocks'):
                migration.prepare_bundle(instance, settings)
        self.assertFalse(selected.get('verified'))
        def transfer(command, bundle, log):
            shutil.copytree(self.bundle, bundle, dirs_exist_ok=True)
        with patch.object(migration, 'run'), patch.object(migration, 'transfer_bundle', side_effect=transfer), \
                patch.object(migration, 'publish_shared_assets'):
            self.assertEqual(migration.prepare_bundle(instance, settings), self.manifest)
        self.assertTrue(selected['verified'])

    def test_source_export_cannot_change_game_selection_on_retry(self):
        selected = {'directory': str(self.root / 'source'), 'game': str(self.bundle / 'game'),
                    'mod': str(self.bundle / 'mod')}
        source_directory = Path(selected['directory'])
        source_directory.mkdir()
        exported = self.root / 'exported'
        with patch.object(source, 'select_source', return_value=selected):
            source.export_source(source_directory, exported, intent='rehearsal',
                                 prepare_only=True, without_base_game=True)
            with self.assertRaisesRegex(ValueError, 'selection changed'):
                source.export_source(source_directory, exported, intent='rehearsal',
                                     prepare_only=True, without_base_game=False)

    def test_fresh_game_download_failure_never_stops_source(self):
        import install
        import steam_assets
        settings = {'migration': {'game_source': 'steamcmd'}, 'image': 'fixture-image'}
        with patch.object(install.database_owner, 'prepare_client'), \
                patch.object(steam_assets, 'prepare_game_assets', side_effect=RuntimeError('login failed')), \
                patch.object(migration, 'prepare_bundle') as export:
            with self.assertRaisesRegex(RuntimeError, 'login failed'):
                install.prepare_instance(self.root, settings)
        export.assert_not_called()

    def test_fresh_game_migration_configuration_rejects_incompatible_sources(self):
        import configuration
        selected = {'transport': 'local', 'source_root': '/srv/source',
                    'source_instance': '/srv/source/dev-tools', 'intent': 'rehearsal',
                    'game_source': 'steamcmd'}
        configuration.validate_migration(selected, 'fixture-project')
        self.assertEqual(selected['source_bundle'], '/srv/source/dev-tools/local/transfers/fixture-project')
        for changes in ({'shared_assets': True}, {'transport': 'bundle'}, {'game_source': 'unknown'}):
            with self.subTest(changes=changes):
                with self.assertRaises(ValueError):
                    configuration.validate_migration(dict(selected, **changes), 'fixture-project')

    def test_export_command_passes_fresh_game_selection(self):
        arguments = ['migration.py', 'export', '--source-instance', '/srv/source',
                     '--bundle', '/srv/bundle', '--without-base-game']
        with patch.object(sys, 'argv', arguments), patch.object(migration, 'export_source') as export:
            migration.main()
        self.assertTrue(export.call_args.kwargs['without_base_game'])
        self.assertFalse(export.call_args.kwargs['without_assets'])

    def test_transfer_validates_every_file_before_use(self):
        self.assertEqual(migration.validate_bundle(self.bundle)['database'], 'fixture_cod4')
        (self.bundle / 'database.sql').write_bytes(b'changed snapshot')
        with self.assertRaisesRegex(ValueError, 'checksum'):
            migration.validate_bundle(self.bundle)

    def test_unlisted_files_and_links_are_rejected(self):
        extra = self.bundle / 'game/main/injected.iwd'
        extra.touch()
        with self.assertRaisesRegex(ValueError, 'inventory'):
            migration.validate_bundle(self.bundle)
        extra.unlink()
        extra.symlink_to(self.bundle / 'database.sql')
        with self.assertRaisesRegex(ValueError, 'links'):
            migration.validate_bundle(self.bundle)

    def test_runtime_retry_preserves_completed_and_operator_edited_files(self):
        instance = self.root / 'instance'
        (instance / 'migration').mkdir(parents=True)
        self.bundle.rename(instance / 'migration/bundle')
        settings = {'uid': os.getuid(), 'gid': os.getgid()}
        migration.restore_runtime(instance, settings)
        target = instance / 'runtime/mods/opencj/checkpoints/draft.a'
        migration.restore_runtime(instance, settings)
        self.assertEqual(target.read_bytes(), b'fixture bytes')
        target.write_bytes(b'new editor draft')
        with self.assertRaisesRegex(RuntimeError, 'preserved'):
            migration.restore_runtime(instance, settings)
        self.assertEqual(target.read_bytes(), b'new editor draft')

    def test_interrupted_runtime_copy_can_resume_without_publishing_partial_draft(self):
        instance = self.root / 'instance'
        (instance / 'migration').mkdir(parents=True)
        self.bundle.rename(instance / 'migration/bundle')
        settings = {'uid': os.getuid(), 'gid': os.getgid()}
        target = instance / 'runtime/mods/opencj/checkpoints/draft.a'
        def interrupted_copy(incoming, outgoing, chunk_size):
            outgoing.write(incoming.read(3))
            raise OSError('simulated interrupted copy')
        with patch.object(source.shutil, 'copyfileobj', side_effect=interrupted_copy):
            with self.assertRaisesRegex(OSError, 'interrupted'):
                migration.restore_runtime(instance, settings)
        self.assertFalse(target.exists())
        migration.restore_runtime(instance, settings)
        self.assertEqual(target.read_bytes(), b'fixture bytes')

    def test_accepted_database_cannot_be_replaced_by_retry(self):
        settings = {'migration': {'restore_state': 'importing'}, 'state': 'ready'}
        with patch.object(migration, 'run') as docker:
            with self.assertRaisesRegex(RuntimeError, 'accepted'):
                migration.reset_incomplete_restore(self.root, settings)
        docker.assert_not_called()

    def test_player_allowlist_controls_source_shutdown(self):
        cases = (
            ('Operator', ['AnotherPlayer'], False),
            ('Alice, Bob', ['Alice', 'Unlisted'], False),
            ('Alice, Bob', ['Alice', 'Bob'], True),
            ('Operator', ['Operator'], True),
            ('"Alice, Jr", Bob', ['Alice, Jr', 'Bob'], True),
            ('', ['Alice'], False),
            ('', [], True),
        )
        for index, (allowed, connected, may_stop) in enumerate(cases):
            with self.subTest(allowed=allowed, connected=connected):
                bundle = self.root / ('export-' + str(index))
                source_directory = self.root / ('source-' + str(index))
                source_directory.mkdir()
                selected = {'directory': str(source_directory), 'server': 'fixture-server',
                            'db': 'fixture-db', 'database': 'fixture_cod4'}
                with ExitStack() as mocks:
                    mocks.enter_context(patch.object(source, 'select_source', return_value=selected))
                    mocks.enter_context(patch.object(source, 'copy_assets'))
                    mocks.enter_context(patch.object(source, 'source_status',
                                                     return_value={'map': 'mp_killhouse', 'players': connected}))
                    docker = mocks.enter_context(patch.object(source, 'run'))
                    # Stop at the database boundary after observing the real player guard and stop command.
                    database = mocks.enter_context(patch.object(source, 'MySQL',
                                                                 side_effect=RuntimeError('fixture database boundary')))
                    expected = 'fixture database boundary' if may_stop else 'players'
                    with self.assertRaisesRegex(RuntimeError, expected):
                        source.export_source(source_directory, bundle, intent='cutover', allowed_player=allowed)
                if may_stop:
                    docker.assert_called_once_with(['docker', 'stop', '--time', '60', 'fixture-server'], timeout=90)
                    database.assert_called_once()
                else:
                    docker.assert_not_called()
                    database.assert_not_called()

    def test_invalid_player_csv_is_rejected_before_export_work(self):
        source_directory = self.root / 'source'
        source_directory.mkdir()
        bundle = self.root / 'invalid-export'
        with patch.object(source, 'select_source') as select, patch.object(source, 'run') as commands:
            with self.assertRaises(ValueError):
                source.export_source(source_directory, bundle, intent='cutover', allowed_player='Alice,')
        self.assertFalse(bundle.exists())
        select.assert_not_called()
        commands.assert_not_called()

    def test_host_plan_requires_distinct_ports_and_prior_dependencies(self):
        host_plan.validate_plan({'instances': [
            {'name': 'main-eu', 'port': 28960},
            {'name': 'acceptance', 'port': 28961, 'copy_from': 'main-eu'},
            {'name': 'map-test', 'port': 28962, 'assets_from': 'main-eu'},
        ]})
        for instances in (
                [{'name': 'main-eu', 'port': 28960}, {'name': 'acceptance', 'port': 28960}],
                [{'name': 'acceptance', 'copy_from': 'main-eu'}]):
            with self.subTest(instances=instances):
                with self.assertRaises(ValueError):
                    host_plan.validate_plan({'instances': instances})

    def test_acceptance_is_a_copy_not_a_shared_connection(self):
        result = host_plan.resolve_settings(self.root, {'name': 'acceptance', 'copy_from': 'main-eu'})
        self.assertEqual(result['database']['mode'], 'new')
        self.assertEqual(result['migration']['intent'], 'rehearsal')
        self.assertEqual(result['migration']['source_instance'], str(self.root / 'main-eu'))

    def test_website_account_rejects_private_reads_and_writes(self):
        class WebsiteDatabase:
            def __init__(self, grants):
                self.grants = grants

            def query(self, sql):
                self.assert_query = sql
                return '\n'.join(self.grants)

        principal = "'fixture_web'@'%'"
        grants = ['GRANT USAGE ON *.* TO ' + principal]
        for table in website.web_access.WEB_READABLE_TABLES:
            grants.append('GRANT SELECT ON `fixture_cod4`.`' + table + '` TO ' + principal)
        settings = {'database': {'name': 'fixture_cod4'}}
        website.check_grants(WebsiteDatabase(grants), settings)
        for unsafe in ('SELECT ON `fixture_cod4`.`playerLogin`',
                       'INSERT ON `fixture_cod4`.`playerRuns`', 'SELECT ON *.*'):
            with self.subTest(grant=unsafe):
                with self.assertRaisesRegex(RuntimeError, 'allowlist'):
                    website.check_grants(WebsiteDatabase(grants + ['GRANT ' + unsafe + ' TO ' + principal]), settings)

    def test_backup_stream_is_complete_and_cleans_up_on_capacity_failure(self):
        target = self.root / 'dump.gz'
        payload = b'CREATE TABLE fixture(id INT);\n' * 1000
        command = [sys.executable, '-c', 'import sys; sys.stdout.buffer.write(' + repr(payload) + ')']
        with patch.object(maintenance.shutil, 'disk_usage', return_value=type('Disk', (), {'free': 1000000})()):
            with patch('maintenance.run') as cleanup:
                maintenance.compress_dump(command, target, byte_limit=100000, reserve_bytes=100,
                                          cleanup=cleanup)
                cleanup.assert_called_once()
            self.assertEqual(gzip.decompress(target.read_bytes()), payload)
            target.unlink()
            with patch('maintenance.run') as cleanup:
                with self.assertRaisesRegex(RuntimeError, 'storage limit'):
                    maintenance.compress_dump(command, target, byte_limit=10, reserve_bytes=100,
                                              cleanup=cleanup)
                cleanup.assert_called_once()

    def test_backup_retention_keeps_last_success_and_refuses_foreign_files(self):
        backups = self.root / 'backups'
        backups.mkdir()
        for day in range(1, 5):
            (backups / f'2026010{day}T033000Z.sql.gz').write_bytes(b'backup')
        policy = {'keep': 2, 'max_gib': 2}
        maintenance.prune_backups(backups, policy)
        self.assertEqual([p.name for p in maintenance.retained_backups(backups)],
                         ['20260103T033000Z.sql.gz', '20260104T033000Z.sql.gz'])
        maintenance.prune_backups(backups, {**policy, 'keep': 1})
        self.assertEqual(len(maintenance.retained_backups(backups)), 1)
        (backups / 'unrelated.txt').touch()
        with self.assertRaisesRegex(RuntimeError, 'preserved'):
            maintenance.prune_backups(backups, policy)
        self.assertTrue((backups / '20260104T033000Z.sql.gz').exists())

    def test_maintenance_uses_amsterdam_and_only_database_owner_backs_up(self):
        self.assertEqual(maintenance.calendar('05:00'), '*-*-* 05:00:00 Europe/Amsterdam')
        with self.assertRaises(ValueError):
            maintenance.calendar('25:00')
        with self.assertRaisesRegex(ValueError, 'Boolean'):
            maintenance.validate_updates({'enabled': 'false'})
        with self.assertRaisesRegex(ValueError, 'owning'):
            maintenance.backup_policy({'database': {'mode': 'existing'}, 'backups': {'enabled': True}})
        policy = maintenance.backup_policy({'database': {'mode': 'new'}, 'backups': {'enabled': True}})
        self.assertEqual((policy['keep'], policy['max_gib'], policy['reserve_gib']), (7, 2, 2))


    def test_console_status_uses_real_map_and_includes_connecting_players(self):
        response = ("hostname: fixture\nmap     : mp_killhouse\n\n"
                    "num score ping playerid steamid name lastmsg address qport rate\n"
                    "--- ----- ---- -------- ------- ---- ------- ------- ----- ----\n"
                    "0 10 42 123 456 ^2Operator^7 5 127.0.0.1:1234 1234 25000\n"
                    "1 0 CNCT 0 0 Another Player^7 7 127.0.0.1:4321 4321 25000\n"
                    "\nSV packet 127.0.0.1:1234 getstatus\n]echo OPENCJ_END_fixture\n")
        self.assertEqual(source.parse_console_status(response),
                         {'map': 'mp_killhouse', 'players': ['Operator', 'Another Player']})
        with self.assertRaisesRegex(RuntimeError, 'status'):
            source.parse_console_status(response.replace('1 0 CNCT 0 0', 'truncated'))
        self.assertEqual(source.console_text(b']\b \bOPENCJ_END_fixture\x1b[0m\r\n'),
                         'OPENCJ_END_fixture\n')

    def test_source_selection_excludes_oneoffs_and_resolves_compatibility_paths(self):
        directory = self.root / 'source'
        directory.mkdir()
        (directory / 'compose.json').touch()
        alias = self.root / 'compatibility-source'
        alias.symlink_to(directory, target_is_directory=True)
        save_json(directory / 'installation.json', {
            'instance_dir': str(directory), 'state': 'ready', 'project': 'fixture-source',
            'database': {'mode': 'new', 'name': 'fixture_cod4'}, 'source_revision': 'fixture-revision',
        })
        containers = {}
        for name, oneoff in [('game', 'False'), ('oneoff', 'True'), ('database', 'False')]:
            containers[name] = {'Id': name, 'Config': {'Labels': {
                'com.docker.compose.oneoff': oneoff,
                'com.docker.compose.project.config_files': str(alias / 'compose.json'),
            }}, 'Mounts': [{'Destination': '/game', 'Source': '/fixture/game'},
                          {'Destination': '/mod-assets', 'Source': '/fixture/mod'}]}
        def selected_ids(command):
            return 'game\noneoff' if command[-1] == 'server' else 'database'
        with patch.object(source, 'run', side_effect=selected_ids), \
                patch.object(source, 'inspect_container', side_effect=containers.__getitem__):
            selected = source.select_source(alias)
        self.assertEqual((selected['server'], selected['db']), ('game', 'database'))


if __name__ == '__main__':
    unittest.main()


class LoginHandshakeTests(unittest.TestCase):
    """The writer check waits for a connection that is still logging in instead of failing."""

    class FakeDatabase:
        def __init__(self, process_lists, grants):
            self.process_lists = list(process_lists)
            self.grants = grants

        def query(self, sql):
            if sql.startswith('SELECT DISTINCT USER'):
                return self.process_lists.pop(0) if len(self.process_lists) > 1 else self.process_lists[0]
            if sql.startswith('SHOW GRANTS FOR '):
                user = sql.split("'")[1]
                if user == 'unauthenticated user':
                    raise RuntimeError('ERROR 1141: There is no such grant defined')
                return self.grants[user]
            raise AssertionError('Unexpected query: ' + sql)

    def test_a_login_in_progress_is_judged_once_it_finishes(self):
        reader = "GRANT SELECT ON `opencj`.* TO `website`@`%`"
        db = self.FakeDatabase(['unauthenticated user', 'website'], {'website': reader})
        with patch.object(source.time, 'sleep') as sleep:
            source.require_no_other_writers(db)
        sleep.assert_called()

    def test_a_login_that_becomes_an_administrator_still_blocks(self):
        db = self.FakeDatabase(['unauthenticated user', 'root'], {})
        with patch.object(source.time, 'sleep'):
            with self.assertRaisesRegex(RuntimeError, 'administrator'):
                source.require_no_other_writers(db)

    def test_a_login_that_never_finishes_stops_with_a_retry_message(self):
        db = self.FakeDatabase(['unauthenticated user'], {})
        clock = iter(range(0, 1000))
        with patch.object(source.time, 'sleep'), \
                patch.object(source.time, 'monotonic', lambda: next(clock)):
            with self.assertRaisesRegex(RuntimeError, 'still logging in'):
                source.require_no_other_writers(db)
