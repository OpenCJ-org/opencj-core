"""Isolated native/HTTP contract, access denial, concurrency and key rotation checks."""

import argparse
import base64
import concurrent.futures
import hashlib
import hmac
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'dev-tools/setup'))
import fast_downloads
from operations import save_json

def run(command):
    result = subprocess.run(command, capture_output=True, text=True, timeout=120)
    if result.returncode:
        raise RuntimeError(result.stderr + result.stdout)
    return result.stdout.strip()



def main():
    parser = argparse.ArgumentParser(description='Compile native ticket signing and test real protected HTTP downloads.')
    parser.add_argument('--tomcrypt-library', required=True, type=Path,
                        help='32-bit libtomcrypt.a built from the pinned engine sources')
    args = parser.parse_args()
    library = args.tomcrypt_library.resolve()
    if not library.is_file():
        parser.error('Build the pinned engine and supply its 32-bit libtomcrypt.a')
    results = {}
    with tempfile.TemporaryDirectory(prefix='opencj-fast-http-') as temporary:
        fixture = Path(temporary)
        source = fixture / 'ticket.c'
        source.write_text('''#include <stdio.h>
    #include <assert.h>
    #include <stdlib.h>
    #include "sv_fastdownload.h"
    #include "tomcrypt/tomcrypt.h"
    int main(int argc, char **argv)
    {
        if (argc != 5 || register_hash(&sha256_desc) < 0)
        {
            return 2;
        }
        char url[256];
        const char *secret = "0000000000000000000000000000000000000000000000000000000000000000";
        assert(!SV_SignedDownloadURL(argv[1], secret, argv[2], argv[3], UINT64_MAX, url, sizeof(url)));
        assert(url[0] == '\\0');
        assert(!SV_SignedDownloadURL(NULL, secret, argv[2], argv[3], 1, url, sizeof(url)));
        assert(url[0] == '\\0');
        assert(!SV_SignedDownloadURL(argv[1], secret, argv[2], argv[3], 1, url, 4));
        assert(url[0] == '\\0');
        assert(!SV_SignedDownloadURL(argv[1], secret, argv[2], "", 1, url, sizeof(url)));
        assert(!SV_DownloadPathAllowed(NULL, "mp_fixture"));
        assert(!SV_DownloadPathAllowed(argv[2], NULL));
        if (!SV_DownloadPathAllowed(argv[2], "mp_fixture") ||
            !SV_SignedDownloadURL(argv[1], "0000000000000000000000000000000000000000000000000000000000000000",
                                  argv[2], argv[3], strtoull(argv[4], NULL, 10), url, sizeof(url)))
        {
            return 3;
        }
        puts(url);
        return 0;
    }
    ''')
        ticket = fixture / 'ticket'
        run(['gcc', '-m32', '-O2', '-std=gnu11', '-Wall', '-Wextra', '-Werror',
             '-I' + str(ROOT / 'cod4x-server/src'), str(source),
             str(ROOT / 'cod4x-server/src/sv_fastdownload.c'),
             str(library), '-o', str(ticket)])
        game = fixture / 'game'
        maps = game / 'usermaps/mp_fixture'
        maps.mkdir(parents=True)
        payload = b'fixture' * (1024 * 128)
        (maps / 'mp_fixture.ff').write_bytes(payload)
        (maps / 'linked.ff').symlink_to('/etc/passwd')
        mod = fixture / 'mod'
        mod.mkdir()
        (mod / 'mod.ff').write_bytes(b'synthetic mod')
        instance = fixture / 'instance'
        instance.mkdir()
        with socket.socket() as reserve:
            reserve.bind(('127.0.0.1', 0))
            port = reserve.getsockname()[1]
        project = 'opencj-fast-' + fixture.name.rsplit('-', 1)[-1]
        settings = {'name': 'fixture', 'project': project, 'bind_ip': '127.0.0.1',
                    'game_dir': str(game), 'mod_dir': str(mod),
                    'downloads': {'mode': 'managed', 'port': port, 'key': '0' * 64},
                    'linux_accounts': {'downloads': {'uid': os.getuid(), 'gid': os.getgid()}}}
        fast_downloads.prepare(instance, settings)
        document = {'name': project, 'services': {'server': {}}}
        fast_downloads.add_service(document, settings, instance)
        del document['services']['server']
        compose_file = fixture / 'compose.json'
        save_json(compose_file, document)
        compose = ['docker', 'compose', '-p', project, '-f', str(compose_file)]
        base = 'http://127.0.0.1:' + str(port)
        def request(url, headers=None, method='GET'):
            query = urllib.request.Request(url, headers=headers or {}, method=method)
            try:
                with urllib.request.urlopen(query, timeout=15) as response:
                    return response.status, response.read()
            except urllib.error.HTTPError as error:
                return error.code, error.read()
        try:
            run([*compose, 'up', '-d', '--wait', '--wait-timeout', '45'])
            unsigned = base + '/usermaps/mp_fixture/mp_fixture.ff'
            assert request(unsigned)[0] == 403
            container = run([*compose, 'ps', '--quiet', 'downloads'])
            logs = run(['docker', 'logs', container])
            client_ip = next(line.split()[0] for line in logs.splitlines() if 'GET /usermaps/' in line)
            def signed(path='usermaps/mp_fixture/mp_fixture.ff', ip=client_ip, now=None):
                return run([str(ticket), base, path, ip, str(int(time.time()) if now is None else now)])
            url = signed()
            expiry = url.split('?e=')[1].split('&')[0]
            message = (expiry + '\n' + client_ip + '\n/usermaps/mp_fixture/mp_fixture.ff').encode()
            expected = base64.urlsafe_b64encode(hmac.new(b'0' * 64, message, hashlib.sha256).digest())
            assert url.endswith('&s=' + expected.decode().rstrip('=')), 'Native HMAC differs from Python reference'
            status, body = request(url)
            assert status == 200 and body == payload, (status, body[:200])
            results['native_HMAC_ticket_accepted_by_real_nginx'] = True
            assert request(url, {'Range': 'bytes=1-3'}) == (206, payload[1:4])
            results['range_requests_work'] = True
            assert request(signed(ip='192.0.2.10'))[0] == 403
            assert request(signed(now=int(time.time()) - 901))[0] == 403
            assert request(url + '&s=duplicate')[0] == 403
            assert request(url.replace('mp_fixture.ff', 'other.ff'))[0] == 403
            assert request(base + '/__authorized/usermaps/mp_fixture/mp_fixture.ff')[0] == 404
            assert request(signed('usermaps/mp_fixture/linked.ff'))[0] == 403
            assert request(url, method='POST')[0] == 405
            results['unsigned_expired_wrong_IP_changed_file_duplicate_and_internal_requests_refused'] = True
            private_map = subprocess.run([str(ticket), base, 'usermaps/mp_private/mp_private.ff', client_ip,
                                          str(int(time.time()))], capture_output=True)
            assert private_map.returncode == 3
            results['other_installed_map_cannot_receive_a_game_ticket'] = True
            started = time.monotonic()
            with concurrent.futures.ThreadPoolExecutor(max_workers=32) as workers:
                downloads = list(workers.map(lambda _: request(url), range(32)))
            assert all(status == 200 and body == payload for status, body in downloads)
            results['simultaneous_downloads'] = 32
            results['parallel_download_seconds'] = round(time.monotonic() - started, 3)
            # Exercise the installer's real positive/negative probe using a Compose file at its normal path.
            save_json(instance / 'compose.json', document)
            fast_downloads.check(instance, settings)
            settings['downloads']['key'] = '1' * 64
            try:
                fast_downloads.check(instance, settings)
            except RuntimeError:
                pass
            else:
                raise AssertionError('Readiness accepted a mismatched signing key')
            settings['managed_hashes'] = {'download-key': 'fixture', 'downloads-nginx.conf': 'fixture',
                                          'fast_downloads.js': 'fixture'}
            fast_downloads.prepare(instance, settings, replace=True)
            run([*compose, 'up', '-d', '--force-recreate', '--wait', 'downloads'])
            assert request(url)[0] == 403, 'Old tickets survived key rotation'
            fast_downloads.check(instance, settings)
            results['readiness_and_key_rotation'] = True
            for path in ('usermaps/mp_fixture/../secret.ff', 'mods/opencj/config.cfg', 'x' * 512):
                invalid = subprocess.run([str(ticket), base, path, client_ip, str(int(time.time()))],
                                         capture_output=True, timeout=10)
                assert invalid.returncode == 3, 'Native signer accepted forbidden path'
            print(json.dumps(results, indent=2))
        except BaseException:
            container = subprocess.run([*compose, 'ps', '--all', '--quiet'], capture_output=True, text=True).stdout.strip()
            if container:
                diagnostic = subprocess.run(['docker', 'logs', container], capture_output=True, text=True)
                print(diagnostic.stdout + diagnostic.stderr, file=sys.stderr)
            raise
        finally:
            subprocess.run([*compose, 'down', '--remove-orphans'], check=True, capture_output=True, timeout=60)



if __name__ == '__main__':
    main()
