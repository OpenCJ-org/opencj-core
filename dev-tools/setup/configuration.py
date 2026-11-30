"""Collect and validate one independent OpenCJ installation's settings."""

import csv
import getpass
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import socket

import terminal_ui as ui

RELEASE = 'beta-0.1.0'
MYSQL_IMAGE = 'mysql:8.0@sha256:7dcddc01f13bab2f15cde676d44d01f61fc9f99fe7785e86196dfc07d358ae2b'


DOWNLOAD_MODES = ('managed', 'website', 'in-game', 'off')
# The CoD4 client's `rcon login` accepts at most 28 characters (observed in game);
# the server compares the whole cvar, so a longer password can never log in.
RCON_PASSWORD_MAX_CHARACTERS = 28
DISCORD_SNOWFLAKE_PATTERN = r'[0-9]{15,22}'
DISCORD_TOKEN_MAX_CHARACTERS = 200
# The bridge accepts at most this many users that players may mention.
DISCORD_MENTION_USERS_MAX = 25
# Servers on another machine using a database here (through an SSH tunnel). The code
# stays, but the prompts do not offer it until it has been tested between two real
# machines; see docs/setup/server.md.
REMOTE_DATABASE_ENABLED = False
# Official Discord how-to pages, shown next to the questions that need their answers.
DISCORD_BOT_GUIDE = 'https://docs.discord.com/developers/quick-start/getting-started'
DISCORD_APPLICATIONS_URL = 'https://discord.com/developers/applications'
DISCORD_MESSAGE_CONTENT_GUIDE = 'https://docs.discord.com/developers/events/gateway#message-content-intent'
DISCORD_ID_GUIDE = 'https://support.discord.com/hc/en-us/articles/206346498'
DISCORD_WEBHOOK_GUIDE = 'https://support.discord.com/hc/en-us/articles/228383668'

def ask(label, default='', *, parse=None, choices=None):
    """Ask until the answer is valid, so one typo does not discard all earlier answers.

    parse converts the text and raises ValueError for an invalid answer; choices
    limits the answer to fixed words. End of input still stops setup (EOFError).
    """
    if choices and len(choices) == 1:
        print(label + ': ' + str(choices[0]) + ' (only available choice)', flush=True)
        return parse(choices[0]) if parse else choices[0]
    while True:
        answer = input(ui.question(label, default)).strip() or str(default)
        if choices and answer not in choices:
            ui.warning('Choose one of: ' + ', '.join(choices))
            continue
        if parse is None:
            return answer
        try:
            return parse(answer)
        except ValueError as error:
            ui.warning('Invalid answer: ' + str(error))


def ask_secret(label, *, parse):
    """Validate a hidden answer without discarding the rest of the questionnaire."""
    while True:
        answer = getpass.getpass(ui.question(label + ' (hidden)', hidden=True)).strip()
        try:
            return parse(answer)
        except ValueError as error:
            ui.warning('Invalid answer: ' + str(error))

def ask_game_port(label, default, *, reserved_ports=()):
    def parse(text):
        port = int(text)
        if not 1024 <= port <= 65535:
            raise ValueError('use a whole number from 1024 to 65535')
        if port in reserved_ports:
            raise ValueError('that port is already reserved by another OpenCJ service')
        return port
    return ask(label + ' (1024-65535)', default, parse=parse)

def configured_ports(settings):
    """Host ports reserved by one installation, including its supporting services."""
    ports = [settings.get('port', 28960), settings.get('database', {}).get('publish_port', 0)]
    if settings.get('downloads', {}).get('mode') == 'managed':
        ports.append(settings['downloads']['port'])
    if settings.get('website'):
        ports.append(settings['website'].get('port', 8090))
        if settings['website'].get('domain'):
            ports.extend((80, 443))
    return [port for port in ports if port]

def local_file(text):
    path = Path(text).expanduser()
    if not path.is_absolute() or not path.is_file() or not os.access(path, os.R_OK):
        raise ValueError('enter the full path to a readable file on THIS machine, starting with / or ~/')
    return str(path.resolve())


def prompt(label, default=''):
    return ask(label, default)

def ask_yes_no(label, default):
    answer = ask(label + ' yes/no', 'yes' if default else 'no', choices=('yes', 'no'))
    return answer == 'yes'

def ask_int(label, default, minimum, maximum):
    def parse(text):
        value = int(text)
        if not minimum <= value <= maximum:
            raise ValueError(f'use a number from {minimum} to {maximum}')
        return value
    return ask(label, default, parse=parse)

def ask_port(label, default, *, allow_disabled=False):
    return ask_int(label, default, 0 if allow_disabled else 1, 65535)

def is_main_instance(name):
    """Main/production servers get production defaults (backups, Discord, GeoIP)."""
    return name == 'main' or name.startswith('main-')

def ask_on_demand(name, current=None):
    """Test servers (acceptance, map-test) are normally off and started only when needed."""
    default = not is_main_instance(name) if current is None else current
    return ask_yes_no('Keep ' + name + ' off until you start it (sudo opencj start ' + name + ')?', default)

def collect_public_access(name):
    print('Access for ' + name + ': no creates a private server with a generated join password; '
          'setup shows where to find it. You can change or remove it later with sudo opencj configure '
          + name + '.', flush=True)
    return ask_yes_no('Allow public access to ' + name + ' without a join password?', False)


def collect_new_access(settings):
    """Independent copies start private; do not ask for a public choice setup must reject."""
    copied = settings.get('copy_from') or settings.get('migration', {}).get('intent') == 'rehearsal'
    if copied:
        settings['public'] = False
        print(settings['name'] + ' is an independent copy and starts private with a generated join password. '
              'Open it later with sudo opencj configure ' + settings['name'] + '.', flush=True)
    else:
        settings['public'] = collect_public_access(settings['name'])
    if settings['public']:
        settings['auth_token'] = collect_auth_token()

def validate_on_demand(settings):
    """An on-demand server stops completely, its own database included.

    The website reads its server's database, so that server must always run.
    """
    on_demand = settings.get('on_demand', False)
    if type(on_demand) is not bool:
        raise ValueError('on_demand must be a Boolean')
    if on_demand and settings.get('website'):
        raise ValueError(settings['name'] + ' runs the website, so it cannot be switched off on demand')
    return on_demand

def check_on_demand(instances):
    """Refuse on-demand servers that other servers need running: database shared with or copied by another."""
    needed = {}
    for settings in instances:
        for dependency, reason in (('share_with', 'shares its database'), ('copy_from', 'copies its data'),
                                   ('copy_source', 'copies its data')):
            if settings.get(dependency):
                needed.setdefault(settings[dependency], settings['name'] + ' ' + reason)
    for settings in instances:
        validate_on_demand(settings)
        if settings.get('on_demand') and settings['name'] in needed:
            raise ValueError(settings['name'] + ' cannot be switched off on demand: '
                             + needed[settings['name']])

def collect_downloads(name, *, reserved_ports=()):
    from fast_downloads import DEFAULT_PORT
    port = choose_port(DEFAULT_PORT, reserved_ports=reserved_ports)
    ui.note(f'{name} will use TCP {port} for protected fast downloads. '
            'The optional website publishes its selected map pool separately.')
    return {'mode': 'managed', 'port': port}

def has_public_access(settings):
    """A confirmed public installation without a join password; anything else is still hidden."""
    return settings.get('public') is True and settings.get('join_password') == ''


def discord_bridge_active(settings):
    """Only a confirmed public installation without a join password may publish to Discord."""
    return settings.get('discord', {}).get('enabled') is True and has_public_access(settings)


def collect_discord(name):
    """Optional chat bridge between this server and one Discord channel."""
    ui.note('The game bridge runs only with public access and an empty join password. '
            'You can save its settings now for when you open this server.')
    if not ask_yes_no('Configure the Discord bridge for ' + name + '?', is_main_instance(name)):
        return {'enabled': False}
    print('\nThe chat bridge needs a Discord bot (one bot can serve every server):\n'
          '  1. Create an application and its bot at ' + DISCORD_APPLICATIONS_URL + '\n'
          '     (step by step: ' + DISCORD_BOT_GUIDE + ').\n'
          '  2. On the Bot page, switch on "Message Content Intent": the bridge reads chat messages\n'
          '     (' + DISCORD_MESSAGE_CONTENT_GUIDE + ').\n'
          '  3. Invite the bot to your Discord server with permission to view the channel and send messages.\n'
          '  4. In Discord: User Settings > Advanced > Developer Mode on; then right-click your server and the\n'
          '     chat channel > Copy ID (' + DISCORD_ID_GUIDE + ').\n'
          '  5. Bot page > Reset Token, and copy the token (it is shown once).', flush=True)
    result = {
        'enabled': True,
        'guild_id': ask('Discord server (guild) ID', parse=validate_discord_id),
        'channel_id': ask('Discord channel ID for server chat', parse=validate_discord_id),
        'token': ask_secret('Discord bot token', parse=validate_discord_token),
    }
    print('Players can never ping @everyone, @here or roles. You may allow pings of a few people, for example'
          ' the admins (right-click a user > Copy User ID).', flush=True)
    result['mention_user_ids'] = ask('Discord user IDs players may mention, comma-separated (blank for none)',
                                     '', parse=parse_mention_user_ids)
    print('Kicks, bans, mutes, permission and name changes can go to a separate private channel for your'
          ' moderators (several servers may share it). The bot needs permission to send messages there.',
          flush=True)
    result['moderation_channel_id'] = ask('Discord channel ID for moderation messages (blank for none)', '',
                                          parse=parse_optional_discord_id)
    return result

def parse_optional_discord_id(value):
    """A Discord ID, or '' when left blank."""
    value = str(value or '').strip()
    if not value:
        return ''
    return validate_discord_id(value)

def parse_mention_user_ids(text):
    """Comma-separated Discord user IDs; duplicates dropped, at most DISCORD_MENTION_USERS_MAX."""
    if isinstance(text, list):
        values = [str(value) for value in text]
    else:
        values = [value.strip() for value in text.split(',') if value.strip()]
    result = []
    for value in values:
        validate_discord_id(value)
        if value not in result:
            result.append(value)
    if len(result) > DISCORD_MENTION_USERS_MAX:
        raise ValueError('at most ' + str(DISCORD_MENTION_USERS_MAX) + ' users')
    return result

def validate_download_url(url):
    if not re.fullmatch(r'http://[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?', url):
        raise ValueError('use http://hostname without a path; the game appends usermaps/<map>/<file>')
    return url

def validate_discord_id(value):
    if not re.fullmatch(DISCORD_SNOWFLAKE_PATTERN, value):
        raise ValueError('Discord IDs are 15-22 digits (enable Developer Mode, then Copy ID)')
    return value

def validate_discord_token(token):
    # The bridge reads key=value lines, so a token must be one line without spaces.
    if not token or len(token) > DISCORD_TOKEN_MAX_CHARACTERS or not re.fullmatch(r'[A-Za-z0-9._-]+', token):
        raise ValueError('Invalid Discord bot token')
    return token

def validate_downloads(downloads):
    if not isinstance(downloads, dict) or downloads.get('mode') not in DOWNLOAD_MODES:
        raise ValueError('downloads.mode must be one of: ' + ', '.join(DOWNLOAD_MODES))
    result = {'mode': downloads['mode']}
    if result['mode'] == 'managed':
        validate_port(downloads.get('port'))
        if downloads['port'] < 1024:
            raise ValueError('Fast download port must be at least 1024')
        result['port'] = downloads['port']
        if 'key' in downloads:
            if not re.fullmatch(r'[a-f0-9]{64}', downloads['key']):
                raise ValueError('Invalid fast download signing key')
            result['key'] = downloads['key']
    if result['mode'] == 'website':
        result['base_url'] = validate_download_url(downloads.get('base_url', ''))
    return result

def validate_discord(discord):
    if not isinstance(discord, dict) or type(discord.get('enabled')) is not bool:
        raise ValueError('discord.enabled must be a Boolean')
    if not discord['enabled']:
        return {'enabled': False}
    result = {'enabled': True,
              'guild_id': validate_discord_id(str(discord.get('guild_id', ''))),
              'channel_id': validate_discord_id(str(discord.get('channel_id', ''))),
              'token': validate_discord_token(str(discord.get('token', ''))),
              'mention_user_ids': parse_mention_user_ids(discord.get('mention_user_ids', [])),
              # Installations from before the moderation channel have none.
              'moderation_channel_id': parse_optional_discord_id(discord.get('moderation_channel_id', ''))}
    if result['moderation_channel_id'] == result['channel_id']:
        raise ValueError('The moderation channel must not be the public chat channel')
    return result

def check_discord_channels(instances):
    """Each bridge relays one server's chat; two servers in one channel would mix their chat.

    The bridge itself only reads its own server's events and only messages from its
    configured channel, so a distinct channel per server keeps them apart.
    """
    owners = {}
    for settings in instances:
        discord = settings.get('discord') or {}
        if not discord.get('enabled'):
            continue
        channel = str(discord['channel_id'])
        if channel in owners:
            raise ValueError('Servers ' + owners[channel] + ' and ' + settings['name'] + ' would share Discord channel '
                             + channel + '; give each bridge its own channel')
        owners[channel] = settings['name']
    # Servers may share one moderation channel, but it must not be anyone's public chat channel.
    for settings in instances:
        discord = settings.get('discord') or {}
        moderation_channel = str(discord.get('moderation_channel_id') or '')
        if discord.get('enabled') and moderation_channel in owners:
            raise ValueError('The moderation channel of ' + settings['name'] + ' is the public chat channel of '
                             + owners[moderation_channel])

def choose_port(first, *, reserved_ports=()):
    """Suggest an unused TCP/UDP port without modifying firewall or unrelated services."""
    for port in range(first, min(first + 1000, 65536)):
        if port in reserved_ports:
            continue
        try:
            with socket.socket() as tcp, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                tcp.bind(('0.0.0.0', port))
                udp.bind(('0.0.0.0', port))
                return port
        except OSError:
            continue
    raise ValueError('No free suggested port; specify a port explicitly')

def collect_database(mode=None):
    """Keep existing-database credentials separate from new local administration."""
    choices = ('new', 'instance', 'owner', 'existing') if REMOTE_DATABASE_ENABLED else ('new', 'instance')
    if mode is None:
        print('new creates an independent empty database; instance shares the live database of an existing '
              'OpenCJ server on THIS machine, including players, standings and permissions.', flush=True)
        mode = ask('Database: ' + ' / '.join(choices), 'new', choices=choices)
    if mode not in choices:
        raise ValueError('Sharing a database with another machine is switched off until it has been tested')
    if mode == 'new':
        publish_port = 0
        if REMOTE_DATABASE_ENABLED:
            publish_port = ask_port('Local database port (SSH sharing; 0 disables)', choose_port(3306),
                                    allow_disabled=True)
        return {'mode': 'new', 'name': 'openCJ_cod4', 'publish_port': publish_port}
    if mode == 'instance':
        return {'mode': 'instance', 'instance_dir': ask('Existing server folder on THIS machine (contains installation.json, e.g. /srv/opencj/main-eu)',
                                                       parse=source_directory)}
    if mode == 'owner':
        ssh = collect_ssh()
        return {'mode': 'owner', 'ssh': ssh, 'owner_remote': {
            'root': prompt('Database owner opencj-core checkout'),
            'instance': prompt('Database owner installation directory'),
            'sudo': ask_yes_no('Use passwordless sudo on the SOURCE for Docker and administration?',
                               ssh['user'] != 'root'),
        }}
    if mode != 'existing':
        raise ValueError('Database choice must be new, instance, owner, or existing')
    database = {'mode': 'existing', 'transport': ask('Database transport: ssh / private', 'ssh',
                                                     choices=('ssh', 'private'))}
    database['host'] = prompt('Database hostname as reached by that connection', '127.0.0.1')
    database['port'] = ask_port('Database port', 3306)
    database['name'] = prompt('Existing database name (must end in 4)', 'openCJ_cod4')
    database['user'] = prompt('Restricted gameplay database user', 'opencj')
    database['password'] = getpass.getpass('Gameplay database password (hidden): ')
    if database['transport'] == 'ssh':
        database['ssh'] = {
            'host': prompt('SSH hostname'), 'port': ask_port('SSH port', 22),
            'user': prompt('SSH user'), 'key': prompt('SSH private-key file'),
            'known_hosts': prompt('Verified SSH known_hosts file'),
        }
    return database

def collect_ssh(*, for_migration=False):
    ui.subheading('SSH connection to the source')
    ui.note('Enter the SSH address of the existing server. Verify its fingerprint using your trusted source session.')
    ssh = {
        'host': ask('SOURCE SSH hostname or IP address', parse=validate_host),
        'port': ask_port('SOURCE SSH port', 22),
    }
    if for_migration:
        ssh['read_only_export'] = ask_yes_no(
            'Use a dedicated read-only export key and run the snapshot yourself on the source?', True)
    if ssh.get('read_only_export'):
        ui.note('Setup will create a passphrase-protected key here and print the commands to run on the source.')
    else:
        ssh['user'] = ask('Administrator SSH username on the SOURCE machine', parse=validate_ssh_user)
        ssh['key'] = ask('Path to SSH private-key file on THIS machine (for example /root/.ssh/migration_key)',
                         parse=local_file)
        if for_migration:
            ui.note('For encrypted keys, ssh-add will ask for the passphrase when the source connection is needed.')
    from maintenance import scan_host_key
    ssh['verified_host_keys'] = scan_host_key(ssh['host'], ssh['port'])
    return ssh

def collect_asset_input(kind):
    if kind == 'game':
        choice = ask('Base CoD4 files: steamcmd (download with Steam login) / supplied (existing files)', 'steamcmd',
                     choices=('steamcmd', 'supplied'))
        if choice == 'steamcmd':
            print('SteamCMD will ask you to sign into an account owning CoD4 (2007) during installation.', flush=True)
            return 'steamcmd'
    if kind == 'mod':
        print('Compiled OpenCJ assets means the mod.ff and IWD files, not the Git source files.', flush=True)
    return ask(kind.title() + ' assets: full directory/archive path on THIS machine, or HTTPS download URL',
               parse=asset_location)


def asset_location(text):
    if text.startswith('https://'):
        from urllib.parse import urlsplit
        address = urlsplit(text)
        if not address.hostname or address.username or address.password:
            raise ValueError('use an HTTPS archive URL without embedded credentials')
        return text
    path = Path(text).expanduser()
    if not path.is_absolute() or not path.exists() or not os.access(path, os.R_OK):
        raise ValueError('use a readable full directory/archive path on THIS machine, or an HTTPS archive URL')
    return str(path.resolve())


def archive_checksum(text):
    if not re.fullmatch(r'[a-fA-F0-9]{64}', text):
        raise ValueError('enter exactly 64 hexadecimal characters from the archive provider')
    return text.lower()


def migration_bundle(text):
    path = Path(asset_location(text))
    if not path.is_dir() or not (path / 'manifest.json').is_file():
        raise ValueError('enter a directory on THIS machine containing the exported manifest.json, SQL and assets')
    return str(path)

def source_directory(text):
    """Validate a source-machine path without resolving it on the destination."""
    if not isinstance(text, str) or not text.startswith('/') or any(char in text for char in '\n\r\x00'):
        raise ValueError('enter a full path on the source machine, starting with /')
    return text

def collect_migration_paths():
    """Explain the two source locations and derive the development instance directory."""
    ui.subheading('Source checkout')
    ui.note('Enter the path on the server you are copying from. Its OpenCJ checkout contains opencj.sh '
            'and the export tools.')
    root = ask('OpenCJ checkout directory on the SOURCE machine', parse=source_directory)
    ui.subheading('Source installation')
    ui.option('development', 'A development server started with dev.py.')
    ui.option('installed', 'A server created with opencj.sh, with its own installation folder.')
    kind = ask('How was the SOURCE server set up? development / installed', 'installed',
               choices=('development', 'installed'))
    if kind == 'development':
        instance = root.rstrip('/') + '/dev-tools'
        print('Using the development server configuration at ' + instance, flush=True)
    else:
        print('Choose the SOURCE server folder containing installation.json, for example '
              '/srv/opencj/main-eu. This identifies which server to copy; it is not the MySQL data folder.',
              flush=True)
        instance = ask('Existing server folder on the SOURCE machine', parse=source_directory)
    return {'source_root': root, 'source_instance': instance}

def collect_migration_intent():
    ui.subheading('What happens to the source server?')
    ui.warning('Both options pause the source game and freeze database writes to take a consistent snapshot.')
    ui.option('rehearsal', 'Create an independent, private copy, then resume the source. '
              'You can open the copy later with sudo opencj configure.')
    ui.option('cutover', 'Move service here and leave the source game and database stopped. '
              'After setup succeeds, you can restart the old development server separately.')
    ui.note('Both preserve the original files and database volumes. Later changes do not sync.')
    return ask('Migration intent: rehearsal / cutover', 'rehearsal', choices=('rehearsal', 'cutover'))

def parse_player_allowlist(text):
    """Read exact player names from one CSV row; blank permits only an empty server."""
    if not isinstance(text, str) or any(char in text for char in '\n\r\x00'):
        raise ValueError('use one CSV line of player names')
    if not text.strip():
        return set()
    try:
        names = next(csv.reader([text], skipinitialspace=True, strict=True))
    except csv.Error as error:
        raise ValueError('invalid CSV; quote a name containing a comma with double quotes') from error
    players = {name.strip() for name in names}
    if '' in players:
        raise ValueError('each CSV entry must contain a player name; omit trailing commas')
    return players

def collect_migration_players():
    def validate(text):
        parse_player_allowlist(text)
        return text

    print('Example: Alice, Bob. Use exact names; quote a name containing a comma as "Alice, Jr".\n'
          'Any connected player not listed here prevents the source from being stopped.', flush=True)
    return ask('Connected player(s) allowed to be disconnected (CSV; blank requires an empty source)',
               parse=validate)

def collect_migration_game_source():
    """Choose base-game files independently of the database, maps and editor drafts."""
    ui.subheading('Base game files')
    ui.note('Both choices import the database, usermaps, compiled mod and checkpoint drafts.')
    return ask(
        'Base CoD4 files: copy from source / steamcmd for a fresh download (enter copy or steamcmd)',
        'copy', choices=('copy', 'steamcmd'))

def validate_auth_token(token):
    if not isinstance(token, str) or (token and not re.fullmatch(r'[A-Za-z0-9]{32}', token)):
        raise ValueError('CoD4x auth token must be 32 letters/digits, or empty for no master-list registration')
    return token

def collect_auth_token(current=''):
    """The operator obtains this per-server token; never echo it or request Steam credentials."""
    print('Master-list registration requires a CoD4x sv_authtoken. Obtain one using the token link in '
          'https://github.com/callofduty4x/CoD4x_Server#setting-up-a-call-of-duty-4-server-with-cod4x', flush=True)
    print('Blank keeps the current token; "off" disables registration. Without a token, use direct connect.',
          flush=True)
    while True:
        token = getpass.getpass(ui.question('CoD4x token (hidden)', hidden=True)).strip()
        if not token:
            return current
        if token == 'off':
            return ''
        try:
            return validate_auth_token(token)
        except ValueError as error:
            print(str(error), flush=True)

def validate_server_host(text):
    from server_browser import validate_host
    return validate_host(text.strip())


def collect_import_source(mode):
    if mode == 'restore':
        bundle = ask('Migration bundle directory on THIS machine (containing manifest.json, SQL and assets)',
                     parse=migration_bundle)
        return {'transport': 'bundle', 'bundle': bundle}

    local = ask_yes_no('Is the existing/source server on this machine?', False)
    paths = collect_migration_paths()
    result = {
        **paths,
        'transport': 'local' if local else 'ssh',
        'intent': collect_migration_intent(),
        'allowed_player': collect_migration_players(),
    }
    if not local:
        result['ssh'] = collect_ssh(for_migration=True)
    return result


def collect_server_files(settings, *, asset_sources=(), reserved_ports=()):
    migration = settings.get('migration')
    if migration:
        if migration['transport'] == 'bundle':
            ui.note('Setup will read the game files, maps and compiled mod from the migration bundle.')
        else:
            migration['game_source'] = collect_migration_game_source()
    elif settings.get('copy_from'):
        ui.note(f"Game files, maps and the compiled mod are reused from {settings['copy_from']}.")
    else:
        settings['map'] = ask('Starting map folder name (not its display title)', 'mp_killhouse', parse=validate_map)
        if asset_sources:
            settings['assets_from'] = ask(
                'Earlier server whose game/map/mod files to reuse (independent of database choice)',
                asset_sources[0], choices=asset_sources)
        else:
            for kind in ('game', 'mod'):
                source = collect_asset_input(kind)
                settings[kind + '_assets'] = source
                if source.startswith('https://'):
                    settings[kind + '_sha256'] = ask(
                        kind.title() + ' archive SHA-256 checksum (64 hex characters from its provider)',
                        parse=archive_checksum)
    settings['downloads'] = collect_downloads(settings['name'], reserved_ports={*reserved_ports, settings['port']})


def collect_configuration(instance_dir):
    name = prompt('Server instance name (used in opencj commands)', instance_dir.name)
    context = f'SERVER  /  {name}'
    ui.ServerSection.CONNECTION.show(context)
    result = {
        'name': name, 'hostname': ask('Server display name (shown to players)', f'OpenCJ {name}', parse=safe_cvar),
        'port': ask_game_port('Game port (TCP and UDP)', choose_port(28960)),
        'bind_ip': '0.0.0.0',
        'address': ask('Address players connect to (DNS name or IPv4; blank: automatic)', '',
                       parse=validate_server_host),
        'location': ask('Country code for the server browser, for example NL (blank: unknown)', '', parse=validate_location),
        'slots': ask_int('Player slots', 32, 1, 32),
    }
    ui.ServerSection.DATABASE.show(context)
    print('Installation: new starts with a clean database; migrate copies an existing server; '
          'restore imports an already exported migration bundle.', flush=True)
    mode = ask('Installation: new / migrate / restore', 'new', choices=('new', 'migrate', 'restore'))
    if mode == 'new':
        result['database'] = collect_database()
    else:
        result['database'] = {'mode': 'new', 'publish_port': 0}
        result['migration'] = collect_import_source(mode)

    ui.ServerSection.FILES.show(context)
    collect_server_files(result)

    ui.ServerSection.ACCESS.show(context)
    collect_new_access(result)

    ui.ServerSection.DISCORD.show(context)
    result['discord'] = collect_discord(name)

    ui.ServerSection.MAINTENANCE.show(context)
    from maintenance import collect_database_maintenance
    result.update(collect_database_maintenance(name, owns_database=result['database']['mode'] == 'new'))

    ui.heading('Website', context='HOST')
    if ask_yes_no('Run the OpenCJ website?', False):
        from website import collect_website
        result['website'] = collect_website(
            result['port'], game_address=result['address'], reserved_ports={result['port'], result['downloads']['port']})
        if result['database']['mode'] == 'existing':
            result['website']['user'] = prompt('Existing dedicated read-only website database user')
            result['website']['password'] = getpass.getpass('Website database password (hidden): ')
    return result

def validate_location(text):
    """The optional country flag code shown in the server browser."""
    from server_browser import validate_country
    return validate_country(text)

def safe_cvar(value):
    value = str(value)
    if not value or len(value) > 250 or any(char in value for char in '\r\n\x00"\\;'):
        raise ValueError('A server setting is empty, too long, or contains unsafe config characters')
    return value

def validate_host(host):
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9.-]{0,252}', host):
        raise ValueError('Use a DNS hostname or IPv4 address')
    return host

def validate_port(port, *, allow_disabled=False):
    minimum = 0 if allow_disabled else 1
    if type(port) is not int or not minimum <= port <= 65535:
        raise ValueError('Invalid TCP/UDP port')


def validate_ssh_user(text):
    if not re.fullmatch(r'[a-z_][a-z0-9_-]*', text):
        raise ValueError('enter a Linux login name, for example operator or root')
    return text

def validate_map(text):
    if not re.fullmatch(r'[a-z0-9_]+', text):
        raise ValueError('enter the installed map folder name using lowercase letters, digits and underscores')
    return text


def validate_ssh(ssh, *, for_migration=False):
    validate_host(ssh['host'])
    validate_port(ssh['port'])
    read_only = ssh.get('read_only_export', False)
    if type(read_only) is not bool or (read_only and not for_migration):
        raise ValueError('Read-only export keys apply only to migrations')
    files = []
    if not read_only:
        validate_ssh_user(ssh['user'])
        files.append('key')
    if 'verified_host_keys' in ssh:
        from ssh_trust import validate_host_keys
        validate_host_keys(ssh['host'], ssh['port'], ssh['verified_host_keys'])
    else:
        files.append('known_hosts')
    for key in files:
        path = Path(ssh[key]).expanduser().resolve()
        if not path.is_file():
            raise ValueError(f'Missing SSH {key} file')
        ssh[key] = str(path)

def validate_migration(migration, project):
    transport = migration.get('transport')
    game_source = migration.get('game_source', 'copy')
    if game_source not in ('copy', 'steamcmd'):
        raise ValueError('Migration game_source must be copy or steamcmd')
    if game_source == 'steamcmd' and (transport == 'bundle' or migration.get('shared_assets')):
        raise ValueError('Fresh SteamCMD migration requires a local or SSH source without shared assets')
    if transport == 'bundle':
        path = Path(migration['bundle']).expanduser().resolve()
        if not (path / 'manifest.json').is_file():
            raise ValueError('Migration bundle manifest is missing')
        migration['bundle'] = str(path)
        return
    if transport not in ('local', 'ssh') or migration.get('intent') not in ('rehearsal', 'cutover'):
        raise ValueError('Invalid source transport or migration intent')
    for key in ('source_root', 'source_instance'):
        value = migration[key]
        if not isinstance(value, str) or not value.startswith('/') or any(char in value for char in '\n\r\x00'):
            raise ValueError('Source paths must be absolute paths without control characters')
    parse_player_allowlist(migration.get('allowed_player', ''))
    migration['source_bundle'] = migration['source_root'] + '/dev-tools/local/transfers/' + project
    if transport == 'ssh':
        validate_ssh(migration['ssh'], for_migration=True)

def resolve_database(database):
    """Resolve shared local instances to their runtime account; never copy their admin secret."""
    mode = database['mode']
    if mode == 'owner':
        database = dict(database)
        database.update(name='openCJ_cod4', host='127.0.0.1', port=3306,
                        user='pending', password='pending', transport='ssh')
        for key in ('root', 'instance'):
            path = database['owner_remote'][key]
            if not isinstance(path, str) or not path.startswith('/') or any(char in path for char in '\n\r\x00'):
                raise ValueError('Remote owner paths must be absolute')
    if mode == 'instance':
        source = Path(database['instance_dir']).expanduser().resolve()
        previous = json.loads((source / 'installation.json').read_text())
        if previous.get('instance_dir') != str(source):
            raise ValueError('Shared database record belongs to another directory')
        if previous.get('release') != RELEASE or previous.get('state') != 'ready':
            raise ValueError('Shared instance must be ready on the same release')
        prior_database = previous['database']
        if prior_database['mode'] != 'new':
            raise ValueError('Select the instance that owns the local database')
        database = {key: prior_database[key] for key in ('name', 'user', 'password', 'host', 'port')}
        database.update(mode='existing', transport='instance', network=previous['project'] + '_default',
                        owner_instance=str(source))
    if mode == 'new':
        database = dict(database)
        database.setdefault('name', 'openCJ_cod4')
        database.update(user='opencj', password=secrets.token_hex(24), host='db', port=3306)
        database.setdefault('publish_port', 0)
        validate_port(database['publish_port'], allow_disabled=True)
    if not re.fullmatch(r'[A-Za-z][A-Za-z0-9_]{0,62}4', database['name']):
        raise ValueError('Database names must be SQL identifiers ending in 4 (the CoD4 suffix)')
    validate_host(database['host'])
    validate_port(database['port'])
    safe_cvar(database['user'])
    safe_cvar(database['password'])
    if database['mode'] != 'new':
        if database.get('transport') not in ('ssh', 'private', 'instance'):
            raise ValueError('Choose an SSH tunnel or an already-secured private database network')
        if database['transport'] == 'ssh':
            validate_ssh(database['ssh'])
    return database

def validate_configuration(settings):
    """Validate all operator choices before creating resources or downloading assets."""
    result = dict(settings)
    if not re.fullmatch(r'[a-z][a-z0-9-]{0,30}', result['name']):
        raise ValueError('Instance name must use lowercase letters, digits and hyphens')
    result.setdefault('hostname', 'OpenCJ ' + result['name'])
    safe_cvar(result['hostname'])
    result.setdefault('bind_ip', '0.0.0.0')
    ipaddress.IPv4Address(result['bind_ip'])
    result.setdefault('port', 28960)
    validate_port(result['port'])
    if result['port'] < 1024:
        raise ValueError('Game port must be at least 1024')
    from server_browser import validate_host, join_address
    result['address'] = validate_host(result.get('address', ''))
    if result['address']:
        join_address(result['address'], result['port'])
    result['location'] = validate_location(result.get('location', ''))
    result.setdefault('slots', 32)
    if type(result['slots']) is not int or not 1 <= result['slots'] <= 32:
        raise ValueError('This release supports 1–32 player slots')
    result.setdefault('public', False)
    if type(result['public']) is not bool:
        raise ValueError('public must be a Boolean')
    result['auth_token'] = validate_auth_token(result.get('auth_token', ''))
    result['on_demand'] = validate_on_demand(result)
    result.setdefault('map', 'mp_killhouse')
    if not re.fullmatch(r'[a-z0-9_]+', result['map']):
        raise ValueError('Invalid starting map')
    for kind in ('game', 'mod'):
        if not result.get('migration') and not isinstance(result.get(f'{kind}_assets'), str):
            raise ValueError(f'Supply {kind} assets')
    result['database'] = resolve_database(result.get('database', {'mode': 'new'}))
    if result.get('website_compose'):
        website = Path(result['website_compose']).expanduser().resolve()
        if not website.is_file():
            raise ValueError('Website Compose project is not supplied yet; choose no or provide its file')
        result['website_compose'] = str(website)
    result['release'] = RELEASE
    result['project'] = 'opencj-' + result['name'] + '-' + secrets.token_hex(4)
    result['volume'] = result['project'] + '-database'
    if result['database']['mode'] in ('new', 'owner') or result['database'].get('owner_instance'):
        result['database']['user'] = 'game_' + secrets.token_hex(8)
        result['database']['password'] = secrets.token_hex(24)
    if result.get('migration'):
        if result['database']['mode'] != 'new':
            raise ValueError('Restore requires a new independent database')
        validate_migration(result['migration'], result['project'])
        if result['migration'].get('intent') == 'rehearsal' and result['public']:
            raise ValueError('Rehearsals must remain private')
    if result.get('website'):
        from website import validate_website
        website = dict(result['website'])
        if not website.get('connect_address'):
            from server_browser import resolve_settings_host
            website['connect_address'] = join_address(resolve_settings_host(result), result['port'])
        result['website'] = validate_website(website, result['database'])
    downloads = result.get('downloads')
    if downloads is None:
        from fast_downloads import DEFAULT_PORT
        downloads = {'mode': 'managed', 'port': choose_port(DEFAULT_PORT, reserved_ports=configured_ports(result))}
    result['downloads'] = validate_downloads(downloads)
    ports = configured_ports(result)
    if len(ports) != len(set(ports)):
        raise ValueError('Game, fast downloads, website and database ports must be distinct')
    from fast_downloads import configure
    configure(result)
    result['discord'] = validate_discord(result.get('discord', {'enabled': False}))
    from maintenance import backup_policy, geoip_policy, prune_policy
    result['backups'] = backup_policy(result)
    result['pruning'] = prune_policy(result)
    result['geoip'] = geoip_policy(result)
    if result['geoip']['enabled']:
        # The GeoIP provisioning helper accepts only geoip_* account names.
        result['geoip']['user'] = 'geoip_' + secrets.token_hex(6)
    result['uid'] = os.getuid() or 10000
    result['gid'] = os.getgid() or 10000
    result['join_password'] = '' if result['public'] else secrets.token_hex(12)
    result['rcon_password'] = secrets.token_hex(12)  # 24 characters, within the client limit
    return result
