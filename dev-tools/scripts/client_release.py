#!/usr/bin/env python3
"""Prepare and review a client mod release build (mod.ff and z_opencj.iwd).

    export   Write the Windows build inputs of one commit as a tar archive: stage/
             holds client-mod/cod4, source/ the build helper with the shader and
             manifest names it expects. Extract it into a new private build folder
             under the Mod Tools builder and run source/build_client_assets_windows.py
             from there (docs/operations/client-assets.md).
    compare  Dump a new build, the live build and optionally the development
             server's build with Unlinker, list every compiled file that differs,
             run the compiled-menus checks from the test catalogue on the new build
             and compare the IWD entries with the live IWD.

The comparison lists differences; it does not judge them. Each listed change must
still be explained by the commits being released before the build is installed.
"""

import argparse
import filecmp
import hashlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
CATALOGUE = ROOT / 'dev-tools/tests/catalogue.json'
COMPILED_MENUS_GROUP = 'compiled-menus'
MENU_VIDEO_MANIFEST = 'client-mod/assets/main-menu/video/manifest.json'
# Repository path -> path in the build folder. The Windows helper looks for the
# shaders and manifest under these names next to itself (see its staging code).
BUILD_SOURCE_FILES = {
    'client-mod/source/build_client_assets_windows.py': 'source/build_client_assets_windows.py',
    'client-mod/source/flag_atlas.hlsl': 'source/opencj_flag_atlas.hlsl',
    'client-mod/source/menu_video.hlsl': 'source/opencj_menu_video.hlsl',
    MENU_VIDEO_MANIFEST: 'source/opencj_menu_video_manifest.json',
}
CLIENT_MOD_FOLDER = 'client-mod/cod4/'
STAGE_FOLDER = 'stage/'
UNLINKED_ASSET_TYPES = 'menulist,menu,material,localize,techset,weapon,sound,xmodel,xanim'
UNLINKER_TIMEOUT_SECONDS = 600
CHECK_TIMEOUT_SECONDS = 600
# Every dump copies its fastfile in under this one name, so the files Unlinker
# names after the fastfile (zone source, localized strings) match between builds.
DUMPED_FASTFILE_NAME = 'mod.ff'


def file_digest(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as stream:
        for block in iter(lambda: stream.read(1 << 20), b''):
            digest.update(block)
    return digest.hexdigest()


# Export ------------------------------------------------------------------------


def build_folder_path(repository_path):
    """Where one archived repository file goes in the build folder, or None to leave it out."""
    if repository_path in BUILD_SOURCE_FILES:
        return BUILD_SOURCE_FILES[repository_path]
    if repository_path.startswith(CLIENT_MOD_FOLDER) and len(repository_path) > len(CLIENT_MOD_FOLDER):
        return STAGE_FOLDER + repository_path[len(CLIENT_MOD_FOLDER):]
    return None


def export_build_inputs(commit, output):
    """Write the commit's build inputs, renamed into the build folder layout, as a tar archive."""
    paths = [CLIENT_MOD_FOLDER.rstrip('/'), *BUILD_SOURCE_FILES]
    archive_bytes = subprocess.run(['git', '-C', str(ROOT), 'archive', '--format=tar', commit, '--', *paths],
                                   check=True, capture_output=True).stdout
    written = set()
    with tarfile.open(fileobj=io.BytesIO(archive_bytes)) as source_archive, \
            tarfile.open(fileobj=output, mode='w|') as build_archive:
        for member in source_archive:
            target_path = build_folder_path(member.name.rstrip('/'))
            if target_path is None or not (member.isfile() or member.isdir()):
                continue
            content = source_archive.extractfile(member) if member.isfile() else None
            member.name = target_path
            build_archive.addfile(member, content)
            written.add(target_path)
    missing = sorted(path for path in BUILD_SOURCE_FILES.values() if path not in written)
    if missing:
        raise RuntimeError(commit + ' lacks build inputs: ' + ', '.join(missing))


# Compare -----------------------------------------------------------------------


def unlink(unlinker, fastfile, dump_dir):
    """Dump the reviewed asset types of one fastfile; return the folder with the dumped assets."""
    if dump_dir.exists():
        shutil.rmtree(dump_dir)
    dump_dir.mkdir(parents=True)
    shutil.copyfile(fastfile, dump_dir / DUMPED_FASTFILE_NAME)
    # The Unlinker runs inside the dump folder, so a relative path would point elsewhere.
    result = subprocess.run([str(unlinker.resolve()), '--no-color', '--include-assets', UNLINKED_ASSET_TYPES,
                             '--output-folder', 'out', DUMPED_FASTFILE_NAME],
                            cwd=dump_dir, capture_output=True, text=True, timeout=UNLINKER_TIMEOUT_SECONDS)
    (dump_dir / 'unlinker.log').write_text(result.stdout + result.stderr)
    if result.returncode != 0:
        raise RuntimeError('Unlinker failed on ' + str(fastfile) + '; see ' + str(dump_dir / 'unlinker.log'))
    return dump_dir / 'out'


def differing_files(old_root, new_root):
    """(removed, added, changed) relative paths between two dumped asset trees."""
    removed = []
    added = []
    changed = []
    pending = [filecmp.dircmp(old_root, new_root)]
    while pending:
        comparison = pending.pop()
        relative = Path(comparison.left).relative_to(old_root)
        removed.extend(str(relative / name) for name in comparison.left_only)
        added.extend(str(relative / name) for name in comparison.right_only)
        for name in comparison.common_files:
            if not filecmp.cmp(Path(comparison.left) / name, Path(comparison.right) / name, shallow=False):
                changed.append(str(relative / name))
        pending.extend(comparison.subdirs.values())
    return sorted(removed), sorted(added), sorted(changed)


def print_differences(label, old_root, new_root):
    removed, added, changed = differing_files(old_root, new_root)
    print('== ' + label)
    if not (removed or added or changed):
        print('  no differences')
    for kind, paths in (('removed', removed), ('added', added), ('changed', changed)):
        for path in paths:
            print(f'  {kind:8} {path}')


def compiled_menu_commands(dump_root):
    """The compiled-menus commands from the test catalogue, filled in for one dump."""
    placeholders = {'UNLINKED_MENU_ROOT': str(dump_root), 'FRAME_MANIFEST': str(ROOT / MENU_VIDEO_MANIFEST)}
    catalogue = json.loads(CATALOGUE.read_text())
    for group in catalogue['groups']:
        if group['id'] == COMPILED_MENUS_GROUP:
            commands = []
            for command in group['commands']:
                arguments = [placeholders.get(argument, argument) for argument in command.split()]
                commands.append(arguments)
            return commands
    raise RuntimeError('The test catalogue has no ' + COMPILED_MENUS_GROUP + ' group')


def run_compiled_menu_checks(dump_root):
    """Run every compiled-menus check; return the number that failed."""
    failed = 0
    for arguments in compiled_menu_commands(dump_root):
        result = subprocess.run(arguments, cwd=ROOT, capture_output=True, text=True, timeout=CHECK_TIMEOUT_SECONDS)
        verdict = 'pass' if result.returncode == 0 else 'FAIL (exit ' + str(result.returncode) + ')'
        # Catalogue commands read: python3 -B dev-tools/tests/<check> <arguments>.
        check_name = Path(arguments[2]).name
        print(f'  {verdict:6} {check_name}')
        if result.returncode != 0:
            failed += 1
            print('\n'.join('    ' + line for line in (result.stdout + result.stderr).splitlines()[-10:]))
    return failed


def iwd_entries(iwd):
    """Entry name -> CRC-32 of its contents; timestamps are left out on purpose."""
    with zipfile.ZipFile(iwd) as archive:
        return {entry.filename: entry.CRC for entry in archive.infolist() if not entry.is_dir()}


def compare_iwds(live_iwd, new_iwd):
    """Print removed, added and changed IWD entries; return True when the contents are the same."""
    live_entries = iwd_entries(live_iwd)
    new_entries = iwd_entries(new_iwd)
    removed = sorted(set(live_entries) - set(new_entries))
    added = sorted(set(new_entries) - set(live_entries))
    changed = sorted(name for name in set(live_entries) & set(new_entries) if live_entries[name] != new_entries[name])
    print(f'== IWD entries: live {len(live_entries)}, new {len(new_entries)}')
    for kind, names in (('removed', removed), ('added', added), ('changed', changed)):
        for name in names:
            print(f'  {kind:8} {name}')
    same_contents = not (removed or added or changed)
    if same_contents:
        print('  same entries and contents: the live IWD can stay (only zip timestamps differ)')
    return same_contents


def print_file(label, path):
    print(f'  {label:13} {path.stat().st_size:>10} bytes  sha256 {file_digest(path)}  {path}')


def compare_builds(options):
    """Print every difference that review must explain; return 1 when a compiled check failed."""
    work_dir = options.work_dir
    work_dir.mkdir(parents=True, exist_ok=True)
    builds = [('new', options.new), ('live', options.live)]
    if options.dev:
        builds.append(('dev', options.dev))
    print('== Files')
    for label, path in builds:
        print_file(label + ' mod.ff', path)
    print_file('new iwd', options.new_iwd)
    print_file('live iwd', options.live_iwd)
    dumps = {}
    for label, path in builds:
        dumps[label] = unlink(options.unlinker, path, work_dir / ('dump-' + label))
    print_differences('live -> new (expect only the released commits)', dumps['live'], dumps['new'])
    if 'dev' in dumps:
        print_differences('dev -> new (expect only development-only branches)', dumps['dev'], dumps['new'])
    print('== compiled-menus checks on the new build')
    failed_checks = run_compiled_menu_checks(dumps['new'])
    compare_iwds(options.live_iwd, options.new_iwd)
    print('Dumps are in ' + str(work_dir) + '; remove them when the review is done.')
    return 1 if failed_checks else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)
    export_parser = commands.add_parser('export', help='write a commit\'s build inputs as a tar archive')
    export_parser.add_argument('commit')
    export_parser.add_argument('--output', type=Path, help='tar file to write; standard output when omitted')
    compare_parser = commands.add_parser('compare', help='list compiled differences and run compiled checks')
    compare_parser.add_argument('--new', type=Path, required=True, help='the new build\'s mod.ff')
    compare_parser.add_argument('--live', type=Path, required=True, help='the mod.ff players get now')
    compare_parser.add_argument('--dev', type=Path, help='the development server\'s mod.ff')
    compare_parser.add_argument('--new-iwd', type=Path, required=True)
    compare_parser.add_argument('--live-iwd', type=Path, required=True)
    compare_parser.add_argument('--unlinker', type=Path, required=True, help='the Unlinker executable')
    compare_parser.add_argument('--work-dir', type=Path, required=True, help='private folder for the dumps')
    options = parser.parse_args()
    try:
        if options.command == 'export':
            if options.output:
                with open(options.output, 'wb') as output:
                    export_build_inputs(options.commit, output)
            else:
                export_build_inputs(options.commit, sys.stdout.buffer)
            return 0
        return compare_builds(options)
    except (OSError, RuntimeError, subprocess.CalledProcessError, subprocess.TimeoutExpired,
            zipfile.BadZipFile) as error:
        print(options.command + ' failed: ' + str(error), file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
