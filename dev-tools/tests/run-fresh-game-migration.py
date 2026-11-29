#!/usr/bin/env python3
"""Exercise mixed migration files and SQL in isolated Docker resources.

Uses supplied licensed files to check transfer integrity, not game rendering.
Steam authentication/download and source maintenance are covered separately;
this exercises resume after Steam has published fresh game files.
"""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import secrets
import shutil
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import migration
import source
import steam_assets
from assets import sha256_file, validate_assets
from operations import save_json

SPEC = importlib.util.spec_from_file_location('backup_fixture', ROOT / 'dev-tools/scripts/backup.py')
backup = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(backup)


def start_database(name, credentials):
    backup.run_command(['docker', 'run', '-d', '--name', name, '--network', 'none',
                        '--memory', '768m', '--env-file', str(credentials), backup.RESTORE_IMAGE])
    command = ['docker', 'exec', '-i', name, 'sh', '-c',
               'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -N -u root']
    backup.wait_for_database(command)
    backup.run_command(command, input=b'CREATE DATABASE fresh_game_fixture4;')


def prepare_files(evidence, arguments):
    """Retain one actual map/mod package, with distinct old and fresh base trees."""
    old_game = evidence / 'source/game'
    map_source = arguments.game_dir / 'usermaps' / arguments.map
    shutil.copytree(map_source, old_game / 'usermaps' / arguments.map)
    (old_game / 'main').mkdir()
    (old_game / 'main/old-base.iwd').write_bytes(b'old base must not migrate')
    source_runtime = evidence / 'source/runtime'
    draft = source_runtime / 'mods/opencj/checkpoints/drafts/fixture.a'
    draft.parent.mkdir(parents=True)
    draft.write_bytes(b'synthetic editor draft; transfer check only')
    fresh_game = evidence / 'target/assets/game'
    for directory, pattern in [('main', '*.iwd'), ('zone', '**/*.ff')]:
        original = next((arguments.game_dir / directory).glob(pattern))
        target = fresh_game / original.relative_to(arguments.game_dir)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(original, target)
    for name in ('steam_api.so', 'steamclient.so'):
        shutil.copy2(arguments.game_dir / name, fresh_game / name)
    (fresh_game / 'usermaps').mkdir()
    return old_game, source_runtime, fresh_game


def exercise_transfer(evidence, arguments, containers):
    old_game, source_runtime, fresh_game = prepare_files(evidence, arguments)
    instance = evidence / 'target/server'
    bundle = instance / 'migration/bundle'
    selected = {'game': str(old_game), 'mod': str(arguments.mod_dir),
                'runtime': str(source_runtime), 'db': containers[0], 'database': 'fresh_game_fixture4'}
    source.copy_assets(selected, bundle, without_base_game=True)
    source.copy_runtime(selected, bundle)
    source.dump_database(selected, bundle)
    with source.MySQL(containers[0], selected['database']) as db:
        manifest = {'format': source.FORMAT_VERSION, 'database': selected['database'],
                    'map': arguments.map, 'mysql_version': db.query('SELECT VERSION();'),
                    'includes_assets': True, 'includes_base_game': False,
                    'tables': source.database_inventory(db), 'files': source.bundle_inventory(bundle)}
    save_json(bundle / 'manifest.json', manifest)
    migration.validate_bundle(bundle)
    stock_before = {str(path.relative_to(fresh_game)): sha256_file(path)
                    for path in fresh_game.rglob('*') if path.is_file()}
    settings = {'database': {'name': selected['database']}, 'uid': os.getuid(), 'gid': os.getgid(),
                'migration': {'game_source': 'steamcmd', 'verified': True,
                              'manifest_sha256': sha256_file(bundle / 'manifest.json')}}
    # Existing accepted Steam output must resume without login or network work.
    assert steam_assets.prepare_game_assets(instance, 'unused-fixture-image') == fresh_game
    migration.prepare_bundle(instance, settings)
    migration.restore_runtime(instance, settings)
    with source.MySQL(containers[1], selected['database']) as db:
        migration.restore_database(instance, settings, db, containers[1])
        assert db.query('SELECT value FROM migrationSentinel;') == '42'
        db.query('UPDATE migrationSentinel SET value=99;')
        migration.restore_database(instance, settings, db, containers[1])
        assert db.query('SELECT value FROM migrationSentinel;') == '99'
    migration.prepare_bundle(instance, settings)
    migration.restore_runtime(instance, settings)
    for name, digest in stock_before.items():
        assert sha256_file(fresh_game / name) == digest, name
    assert not (fresh_game / 'main/old-base.iwd').exists()
    for name, expected in manifest['files'].items():
        if name.startswith('game/usermaps/'):
            assert sha256_file(fresh_game / Path(name).relative_to('game')) == expected['sha256']
    draft = instance / 'runtime/mods/opencj/checkpoints/drafts/fixture.a'
    assert draft.read_bytes() == b'synthetic editor draft; transfer check only'
    draft.write_bytes(b'new editor work after migration')
    try:
        migration.restore_runtime(instance, settings)
    except RuntimeError as error:
        assert 'preserved' in str(error)
    else:
        raise AssertionError('Retry overwrote a newer editor draft')
    assert draft.read_bytes() == b'new editor work after migration'
    with source.MySQL(containers[0], selected['database']) as db:
        assert db.query('SELECT value FROM migrationSentinel;') == '42'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game-dir', type=Path, required=True)
    parser.add_argument('--mod-dir', type=Path, required=True)
    parser.add_argument('--map', required=True)
    arguments = parser.parse_args()
    if os.geteuid() != 0:
        parser.error('Run with sudo; the production Steam asset helper requires root')
    if '/' in arguments.map or '\\' in arguments.map or arguments.map in ('.', '..'):
        parser.error('Supply a map directory name')
    map_file = arguments.game_dir / 'usermaps' / arguments.map / (arguments.map + '.ff')
    if not map_file.is_file() or not (arguments.mod_dir / 'mod.ff').is_file():
        parser.error('Supplied map/mod files are missing')
    validate_assets(arguments.game_dir, 'game')
    validate_assets(arguments.mod_dir, 'mod')
    os.umask(0o077)
    identifier = uuid.uuid4().hex[:10]
    evidence = ROOT / 'dev-tools/local' / ('fresh-game-migration-' + identifier)
    evidence.mkdir(parents=True)
    credentials = evidence / 'credentials.env'
    credentials.write_text('MYSQL_ROOT_PASSWORD=' + secrets.token_hex(32) + '\n')
    containers = ['opencj-fresh-source-' + identifier, 'opencj-fresh-target-' + identifier]
    owned = []
    try:
        for name in containers:
            owned.append(name)
            start_database(name, credentials)
        with source.MySQL(containers[0], 'fresh_game_fixture4') as db:
            db.query('CREATE TABLE migrationSentinel(value INT NOT NULL) ENGINE=InnoDB;\n'
                     'INSERT INTO migrationSentinel VALUES(42);')
        exercise_transfer(evidence, arguments, containers)
        save_json(evidence / 'result.json', {'passed': True, 'scope': 'SQL, asset and draft transfer/retry'})
        print('PASS: real MySQL restore, independent data, map/draft transfer, fresh-file preservation and retries')
    finally:
        for name in reversed(owned):
            backup.run_command(['docker', 'rm', '-f', '-v', name])
        credentials.unlink(missing_ok=True)
        for name in ('source', 'target'):
            path = evidence / name
            if path.exists():
                shutil.rmtree(path)
        print('Evidence: ' + str(evidence))


if __name__ == '__main__':
    main()
