"""Game-authorized HTTP downloads, independent of public website map publishing."""

import base64
import hashlib
import hmac
from pathlib import Path
import subprocess
import time
import secrets

from compose_config import bind, service_defaults

# Reuse the website's maintained unprivileged image; its njs module supplies WebCrypto HMAC verification.
HTTP_IMAGE = 'nginxinc/nginx-unprivileged:1.27.3-alpine'
DEFAULT_PORT = 8081
CONTAINER_PORT = 8080
ROOT = Path(__file__).resolve().parents[2]


def nginx_configuration():
    return '''load_module /usr/lib/nginx/modules/ngx_http_js_module.so;
worker_processes 1;
pid /tmp/nginx.pid;
# nginx errors include original request URLs; keep signed query strings out of logs.
error_log /dev/null;
events {
    worker_connections 512;
}
http {
    js_import authorization from /etc/nginx/fast_downloads.js;
    default_type application/octet-stream;
    server_tokens off;
    sendfile on;
    autoindex off;
    disable_symlinks on;
    client_max_body_size 1k;
    client_header_timeout 15s;
    client_body_timeout 15s;
    send_timeout 30s;
    keepalive_timeout 15s;
    client_body_temp_path /tmp/client_body;
    proxy_temp_path /tmp/proxy;
    fastcgi_temp_path /tmp/fastcgi;
    uwsgi_temp_path /tmp/uwsgi;
    scgi_temp_path /tmp/scgi;
    # Never log the query string: it contains a short-lived download credential.
    log_format downloads '$remote_addr "$request_method $uri" $status $body_bytes_sent';
    access_log /dev/stdout downloads;
    limit_conn_zone $binary_remote_addr zone=per_address:1m;
    limit_conn_zone $server_name zone=all_downloads:1m;
    limit_req_zone $binary_remote_addr zone=requests:1m rate=64r/s;
    limit_req_status 429;
    limit_conn_status 429;
    server {
        listen 8080;
        if ($request_method !~ ^(GET|HEAD)$) {
            return 405;
        }
        add_header X-Content-Type-Options nosniff always;
        add_header Cache-Control "private, no-store" always;
        location = /health {
            access_log off;
            return 200 "ready\\n";
        }
        location / {
            limit_req zone=requests burst=128 nodelay;
            js_content authorization.download;
        }
        location ~ ^/__authorized/usermaps/(?<map>[A-Za-z0-9_]+)/(?<file>[A-Za-z0-9_][A-Za-z0-9_.-]*\\.(?:ff|iwd))$ {
            internal;
            limit_conn per_address 64;
            limit_conn all_downloads 128;
            alias /maps/$map/$file;
        }
        location ~ ^/__authorized/mods/opencj/(?<file>[A-Za-z0-9_][A-Za-z0-9_.-]*\\.(?:ff|iwd))$ {
            internal;
            limit_conn per_address 64;
            limit_conn all_downloads 128;
            alias /mod/$file;
        }
    }
}
'''


def enabled(settings):
    return settings.get('downloads', {}).get('mode') == 'managed'


def configure(settings):
    """Resolve the advertised endpoint and create its key before saving any install/apply receipt."""
    if not enabled(settings):
        return
    from server_browser import resolve_settings_host
    downloads = settings['downloads']
    host = resolve_settings_host(settings)
    downloads['base_url'] = 'http://' + host + ':' + str(downloads['port'])
    if 'key' not in downloads:
        downloads['key'] = secrets.token_hex(32)


def prepare(instance, settings, *, replace=False):
    """Persist one signing key and readable config for the locked HTTP identity."""
    if not enabled(settings):
        return
    from install import write_generated
    downloads = settings['downloads']
    if not (Path(settings['game_dir']) / 'usermaps').is_dir():
        (instance / 'empty-download-maps').mkdir(mode=0o755, exist_ok=True)
    identity = settings['linux_accounts']['downloads']
    owner = (identity['uid'], identity['gid'])
    contents = {'download-key': downloads['key'], 'downloads-nginx.conf': nginx_configuration(),
                'fast_downloads.js': (ROOT / 'dev-tools/setup/fast_downloads.js').read_text()}
    for name, text in contents.items():
        owned = name in settings.get('managed_hashes', {})
        write_generated(instance / name, text, owner=owner, replace=replace and owned)


def add_service(document, settings, instance):
    if not enabled(settings):
        return
    identity = settings['linux_accounts']['downloads']
    service = service_defaults(HTTP_IMAGE)
    maps = Path(settings['game_dir']) / 'usermaps'
    if not maps.is_dir():
        maps = instance / 'empty-download-maps'
    service.update({
        'user': f"{identity['uid']}:{identity['gid']}", 'read_only': True,
        'entrypoint': ['nginx', '-g', 'daemon off;'],
        'cap_drop': ['ALL'], 'pids_limit': 32, 'mem_limit': '192m',
        'tmpfs': ['/tmp:rw,nosuid,nodev,size=16m,mode=1777'],
        'group_add': sorted({str(path.stat().st_gid) for path in (maps, Path(settings['mod_dir']))
                             if path.stat().st_gid != 0}),
        'ports': [f"{settings['bind_ip']}:{settings['downloads']['port']}:{CONTAINER_PORT}/tcp"],
        'volumes': [bind(maps, '/maps'), bind(settings['mod_dir'], '/mod'),
                    bind(instance / 'download-key', '/run/opencj/download-key'),
                    bind(instance / 'downloads-nginx.conf', '/etc/nginx/nginx.conf'),
                    bind(instance / 'fast_downloads.js', '/etc/nginx/fast_downloads.js')],
        'networks': ['downloads'],
        'healthcheck': {'test': ['CMD', 'wget', '-q', '-O', '/dev/null', 'http://127.0.0.1:8080/health'],
                        'interval': '10s', 'timeout': '3s', 'retries': 6, 'start_period': '10s'},
    })
    document['services']['downloads'] = service
    document.setdefault('networks', {})['downloads'] = {}
    document['services']['server'].setdefault('depends_on', {})['downloads'] = {'condition': 'service_healthy'}


def start(instance, settings, *, recreate=False):
    if not enabled(settings):
        return
    from install import compose
    arguments = ['up', '-d', '--wait', '--wait-timeout', '90']
    if recreate:
        arguments.append('--force-recreate')
    compose(instance, settings, *arguments, 'downloads', timeout=120)


def ensure_image(instance, settings):
    """Fetch HTTP dependencies before migration can stop any source container."""
    if not enabled(settings):
        return
    from operations import run
    available = subprocess.run(['docker', 'image', 'inspect', HTTP_IMAGE, '--format', '{{.Id}}'],
                               capture_output=True, timeout=60)
    if available.returncode:
        run(['docker', 'pull', HTTP_IMAGE], log=instance / 'build.log', timeout=1200)


def check(instance, settings):
    """Verify key agreement and readable mod assets, not just nginx process health."""
    if not enabled(settings):
        return
    path = '/mods/opencj/mod.ff'
    expiry = str(int(time.time()) + 900)
    message = (expiry + '\n127.0.0.1\n' + path).encode()
    digest = hmac.new(settings['downloads']['key'].encode(), message, hashlib.sha256).digest()
    signature = base64.urlsafe_b64encode(digest).decode().rstrip('=')
    url = 'http://127.0.0.1:8080' + path
    # Pass the ticket through stdin, never command arguments or captured command logs.
    probe = """read -r url
# BusyBox wget reports a requested 206 as an error; check the HTTP status explicitly.
response=$(wget -S -O /dev/null --header='Range: bytes=0-0' "$url" 2>&1)
if ! printf '%s' "$response" | grep -q 'HTTP/1.1 206'; then
    exit 1
fi
response=$(wget -S -O /dev/null "${url%%\\?*}" 2>&1)
printf '%s' "$response" | grep -q 'HTTP/1.1 403'
"""
    command = ['docker', 'compose', '-p', settings['project'], '-f', str(instance / 'compose.json'),
               'exec', '-T', 'downloads', 'sh', '-c', probe]
    result = subprocess.run(command, input=url + '?e=' + expiry + '&s=' + signature + '\n',
                            text=True, capture_output=True, timeout=30)
    if result.returncode:
        raise RuntimeError('Protected fast download check failed: verify HTTP key, mod.ff and file permissions')


def require_engine(settings):
    """Do not enable a protected policy on a legacy binary that cannot enforce it."""
    probe = ("from pathlib import Path\nimport sys\n"
             "sys.exit(0 if b'sv_wwwDownloadKey' in Path('/opt/opencj/server').read_bytes() else 1)")
    result = subprocess.run(['docker', 'run', '--rm', '--network', 'none', '--read-only',
                             '--cap-drop', 'ALL', '--security-opt', 'no-new-privileges', '--user', '65534:65534',
                             '--entrypoint', 'python3', settings['image'], '-c', probe],
                            capture_output=True, timeout=30)
    if result.returncode:
        raise RuntimeError('This installed engine does not support protected fast downloads. '
                           'Keep its existing download policy until it has been upgraded to a supporting release.')
