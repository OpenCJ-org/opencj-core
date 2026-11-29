"""Offline host-package selection, security policy and reboot-condition checks."""

import contextlib
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import maintenance
import security_updates


class HostBootstrapTests(unittest.TestCase):
    def run_installer(self, distribution, version, *, architecture='x86_64', existing_docker=False):
        """Run the real Bash entry point with package/system writes redirected into a fixture."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            environment = root / 'environment.sh'
            environment.write_text('''
source() {
    ID=$FIXTURE_DISTRIBUTION
    VERSION_ID=$FIXTURE_VERSION
}
uname() {
    echo "$FIXTURE_ARCHITECTURE"
}
id() {
    echo 0
}
command() {
    if [[ "$1" == -v && "$2" == docker && ! -f "$FIXTURE_ROOT/docker-installed" ]]; then
        return 1
    fi
    builtin command "$@"
}
apt-get() {
    echo "$*" >> "$FIXTURE_ROOT/apt-commands"
    if [[ "$*" == *docker-ce* ]]; then
        touch "$FIXTURE_ROOT/docker-installed"
    fi
}
curl() {
    echo "$*" >> "$FIXTURE_ROOT/key-downloads"
}
install() {
    :
}
chmod() {
    :
}
tee() {
    cat > "$FIXTURE_ROOT/docker.sources"
}
docker() {
    echo "$*" >> "$FIXTURE_ROOT/docker-commands"
}
''')
            if existing_docker:
                (root / 'docker-installed').touch()
            result = subprocess.run(['/bin/bash', str(ROOT / 'dev-tools/scripts/install-host.sh')],
                                    capture_output=True, text=True, timeout=10, env={
                                        **os.environ, 'BASH_ENV': str(environment),
                                        'FIXTURE_ROOT': str(root), 'FIXTURE_DISTRIBUTION': distribution,
                                        'FIXTURE_VERSION': version, 'FIXTURE_ARCHITECTURE': architecture})
            artifacts = {}
            for name in ('docker.sources', 'apt-commands', 'key-downloads', 'docker-commands'):
                path = root / name
                artifacts[name] = path.read_text() if path.exists() else ''
            return result, artifacts

    def test_each_supported_host_uses_its_own_docker_repository(self):
        for distribution, version, suite in [('ubuntu', '24.04', 'noble'), ('debian', '13', 'trixie')]:
            with self.subTest(distribution=distribution):
                result, artifacts = self.run_installer(distribution, version)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('URIs: https://download.docker.com/linux/' + distribution + '\n',
                              artifacts['docker.sources'])
                self.assertIn('Suites: ' + suite + '\n', artifacts['docker.sources'])
                self.assertIn('/linux/' + distribution + '/gpg', artifacts['key-downloads'])
                self.assertIn('sudo', artifacts['apt-commands'].split())
                self.assertIn('adduser', artifacts['apt-commands'].split())
                self.assertIn('tzdata', artifacts['apt-commands'].split())
                self.assertIn('docker-ce docker-ce-cli containerd.io', artifacts['apt-commands'])
                self.assertIn('compose version', artifacts['docker-commands'])

    def test_unsupported_distribution_release_or_architecture_fails_before_packages(self):
        for distribution, version, architecture in [('debian', '12', 'x86_64'),
                                                    ('ubuntu', '22.04', 'x86_64'),
                                                    ('fedora', '43', 'x86_64'),
                                                    ('debian', '13', 'aarch64')]:
            with self.subTest(distribution=distribution, version=version, architecture=architecture):
                result, artifacts = self.run_installer(distribution, version, architecture=architecture)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(artifacts.values()), 'Unsupported hosts must remain untouched')

    def test_existing_docker_is_checked_without_replacing_packages_or_repository(self):
        result, artifacts = self.run_installer('debian', '13', existing_docker=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(artifacts['docker.sources'], '')
        self.assertEqual(artifacts['key-downloads'], '')
        self.assertNotIn('docker-ce', artifacts['apt-commands'])
        self.assertIn('info', artifacts['docker-commands'])


class SecurityUpdateTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.marker = self.root / 'reboot-required'
        self.enterContext(patch.object(security_updates, 'REBOOT_MARKER', self.marker))

    def test_distribution_detection_rejects_unsupported_releases(self):
        for distribution, version in [('ubuntu', '24.04'), ('debian', '13')]:
            with patch('security_updates.platform.freedesktop_os_release',
                       return_value={'ID': distribution, 'VERSION_ID': version}):
                self.assertEqual(security_updates.host_distribution(), distribution)
        with patch('security_updates.platform.freedesktop_os_release', return_value={'ID': 'debian'}):
            with self.assertRaises(RuntimeError):
                security_updates.host_distribution()

    def test_debian_kernel_status_distinguishes_upgrade_current_and_unknown(self):
        with patch('security_updates.host_distribution', return_value='debian'):
            for state, expected in [(1, False), (2, True), (3, True)]:
                result = subprocess.CompletedProcess([], 0, f'NEEDRESTART-KSTA: {state}\n', '')
                with self.subTest(state=state), patch('security_updates.subprocess.run', return_value=result) as run:
                    self.assertEqual(security_updates.reboot_required(), expected)
                    self.assertEqual(run.call_args.args[0], ['/usr/sbin/needrestart', '-b', '-k'])
            for output in ['', 'NEEDRESTART-KSTA: 0\n', 'NEEDRESTART-KSTA: 1\nNEEDRESTART-KSTA: 3\n']:
                result = subprocess.CompletedProcess([], 0, output, '')
                with patch('security_updates.subprocess.run', return_value=result):
                    with self.assertRaises(RuntimeError):
                        security_updates.reboot_required()

    def test_reboot_marker_applies_to_both_hosts_and_ubuntu_needs_no_kernel_probe(self):
        for distribution in ('ubuntu', 'debian'):
            self.marker.touch()
            with patch('security_updates.host_distribution', return_value=distribution), \
                    patch('security_updates.subprocess.run') as run:
                self.assertTrue(security_updates.reboot_required())
                run.assert_not_called()
            self.marker.unlink()
        with patch('security_updates.host_distribution', return_value='ubuntu'), \
                patch('security_updates.subprocess.run') as run:
            self.assertFalse(security_updates.reboot_required())
            run.assert_not_called()

    def test_failed_probe_is_a_failed_systemd_condition_instead_of_a_clean_skip(self):
        with patch.object(sys, 'argv', ['security_updates.py', '--reboot-required']), \
                patch('security_updates.reboot_required', side_effect=RuntimeError('unknown kernel')), \
                contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(security_updates.main(), 255)

    def test_security_policy_is_distribution_specific_and_preserves_foreign_configuration(self):
        for distribution in ('ubuntu', 'debian'):
            with self.subTest(distribution=distribution):
                root = self.root / distribution
                apt_config = root / 'apt.conf'
                units = root / 'systemd'
                root.mkdir()
                with patch('maintenance.host_distribution', return_value=distribution), \
                        patch('maintenance.Path', return_value=apt_config), \
                        patch.object(maintenance, 'SYSTEMD', units), patch('maintenance.run') as run:
                    maintenance.configure_updates({'enabled': True, 'reboot': True})
                    config = apt_config.read_text()
                    self.assertIn('#clear Unattended-Upgrade::Allowed-Origins;', config)
                    self.assertIn('#clear Unattended-Upgrade::Origins-Pattern;', config)
                    self.assertIn('Unattended-Upgrade::Automatic-Reboot "false";', config)
                    if distribution == 'debian':
                        self.assertIn('codename=${distro_codename}-security,label=Debian-Security', config)
                        self.assertNotIn('label=Debian"', config)
                        self.assertIn('needrestart', run.call_args_list[0].args[0])
                    else:
                        self.assertIn('${distro_id}ESMApps:${distro_codename}-apps-security', config)
                        self.assertNotIn('needrestart', run.call_args_list[0].args[0])
                    self.assertIn('05:00:00 Europe/Amsterdam',
                                  (units / 'apt-daily-upgrade.timer.d/opencj.conf').read_text())
                    self.assertIn('04:45:00 Europe/Amsterdam',
                                  (units / 'apt-daily.timer.d/opencj.conf').read_text())
                    self.assertIn('05:30:00 Europe/Amsterdam',
                                  (units / 'opencj-security-reboot.timer').read_text())
                    self.assertIn('--reboot-required', (units / 'opencj-security-reboot.service').read_text())
                    maintenance.configure_updates({'enabled': True, 'reboot': True})
                    self.assertEqual(apt_config.read_text(), config)
                    apt_config.write_text('// Existing administrator policy\n')
                    with self.assertRaisesRegex(RuntimeError, 'preserved'):
                        maintenance.configure_updates({'enabled': True, 'reboot': True})
                    self.assertEqual(apt_config.read_text(), '// Existing administrator policy\n')


if __name__ == '__main__':
    unittest.main()
