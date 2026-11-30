"""Create a saved host plan for separate, copied and shared OpenCJ instances, and set them up."""

import argparse
import getpass
import os
from pathlib import Path
import re
import subprocess
import sys

import terminal_ui as ui
from configuration import RELEASE

from configuration import ask, ask_int, ask_on_demand, ask_port, ask_yes_no, choose_port, collect_database
from configuration import collect_discord, collect_import_source, collect_new_access, collect_server_files
from configuration import ask_game_port, configured_ports, safe_cvar
from configuration import collect_downloads, prompt, REMOTE_DATABASE_ENABLED, validate_port
from operations import operation_lock, read_json, save_json

ROOT = Path(__file__).resolve().parents[2]
INSTANCE_NAME_PATTERN = r'[a-z][a-z0-9-]{0,30}'
LOCAL_DATABASE_CHOICES = ('new', 'migrate', 'restore', 'copy', 'share')
REMOTE_DATABASE_CHOICES = ('owner', 'existing')
DATABASE_CHOICES = LOCAL_DATABASE_CHOICES + (REMOTE_DATABASE_CHOICES if REMOTE_DATABASE_ENABLED else ())
INSTANCE_SETUP_TIMEOUT_SECONDS = 14400


def validate_location_text(text):
    from configuration import validate_location
    return validate_location(text)


def parse_address(text):
    """A DNS name or IPv4 address players connect to; blank selects the host address."""
    from server_browser import validate_host
    return validate_host(text.strip())


def validate_instance_name(name):
    if not re.fullmatch(INSTANCE_NAME_PATTERN, name):
        raise ValueError('use lowercase letters, digits and hyphens, starting with a letter (max 31)')
    return name


def collect_instance(index, name, instances, used_ports, *, total=None):
    """All questions for one server; nothing is created yet."""
    context = f'SERVER {index + 1}/{total}  /  {name}' if total else f'SERVER  /  {name}'
    ui.ServerSection.CONNECTION.show(context)
    default_port = choose_port(28960 + index)
    while default_port in used_ports:
        default_port = choose_port(default_port + 1)
    settings = {
        'name': name, 'hostname': ask('Display name shown to players', 'OpenCJ ' + name, parse=safe_cvar),
        'port': ask_game_port('Game port (TCP and UDP)', default_port, reserved_ports=used_ports),
        'address': ask('Join address (DNS or IPv4, blank uses this machine\'s IP)', '',
                       parse=parse_address),
        'location': ask('Server browser country (two letters, e.g. DE, blank for unknown)',
                        '', parse=validate_location_text),
        'bind_ip': '0.0.0.0',
        'slots': ask_int('Player slots', 32, 1, 32),
    }

    ui.ServerSection.DATABASE.show(context)
    default = 'new'
    if index == 0:
        default = 'migrate'
    elif name == 'acceptance':
        default = 'copy'
    choices = DATABASE_CHOICES if instances else tuple(
        value for value in DATABASE_CHOICES if value not in ('copy', 'share'))
    ui.option('new', 'Start with a separate, empty database.')
    ui.option('migrate', 'Bring over the database, maps, compiled mod and checkpoint drafts. '
              'Later, choose copied or fresh SteamCMD base game files.')
    ui.option('restore', 'Import an exported migration bundle already on this machine.')
    if instances:
        ui.option('copy', 'Take an independent snapshot of an earlier server. Later changes do not sync.')
        ui.option('share', 'Use the live database of an earlier server, including its players, '
                  'standings and admin permissions.')
    choice = ask('Database or migration', default, choices=choices)
    if choice in ('copy', 'share'):
        owners = [item['name'] for item in instances]
        reference = ask('Earlier server in this list whose data to ' + choice, owners[0], choices=owners)
        settings['copy_from' if choice == 'copy' else 'share_with'] = reference
        keep_running(instances, reference, name + ' uses its data')
    elif choice in ('migrate', 'restore'):
        settings['database'] = {'mode': 'new', 'publish_port': 0}
        settings['migration'] = collect_import_source(choice)
    elif choice in ('existing', 'owner'):
        print('Enter the existing restricted database connection.', flush=True)
        settings['database'] = collect_database(choice)
    else:
        settings['database'] = {'mode': 'new', 'publish_port': 0}
    if REMOTE_DATABASE_ENABLED and index == 0 and settings.get('database', {}).get('mode') == 'new':
        settings['database']['publish_port'] = ask_port(
            'Loopback database port for future servers in other countries (0 disables)', choose_port(3306),
            allow_disabled=True)

    ui.ServerSection.FILES.show(context)
    collect_server_files(settings, asset_sources=[item['name'] for item in instances], reserved_ports=used_ports)

    ui.ServerSection.ACCESS.show(context)
    settings['on_demand'] = ask_on_demand(name)
    collect_new_access(settings)

    ui.ServerSection.DISCORD.show(context)
    settings['discord'] = collect_discord(name)

    ui.ServerSection.MAINTENANCE.show(context)
    from maintenance import collect_database_maintenance
    owns_database = choice in ('new', 'migrate', 'restore', 'copy')
    settings.update(collect_database_maintenance(name, owns_database=owns_database))
    return settings


def keep_running(instances, name, reason):
    """A server that others depend on cannot be switched off on demand."""
    settings = next(item for item in instances if item['name'] == name)
    if settings.get('on_demand'):
        settings['on_demand'] = False
        print(name + ' will always run: ' + reason + '.', flush=True)


def collect_website_choice(instances):
    ui.heading('Website', context='HOST')
    if not ask_yes_no('Run the OpenCJ website on this machine?', False):
        return
    ui.note('Choose your main server to publish its map pool and statistics. '
            'Fast downloads while joining a game work independently of the website.')
    names = [item['name'] for item in instances]
    selected = ask('Server whose database and statistics the website will show', names[0], choices=names)
    settings = next(item for item in instances if item['name'] == selected)
    keep_running(instances, selected, 'the website reads its database')
    from website import collect_website
    reserved_ports = {port for item in instances for port in configured_ports(item)}
    settings['website'] = collect_website(settings['port'], game_address=settings.get('address', ''),
                                           reserved_ports=reserved_ports)
    if settings.get('database', {}).get('mode') == 'existing':
        settings['website']['user'] = prompt('Dedicated external read-only website account')
        settings['website']['password'] = getpass.getpass('Website database password: ')


def collect_host_settings(plan):
    from firewall import collect_firewall
    from maintenance import collect_alerts, collect_updates
    from ssh_hardening import collect_ssh_hardening
    ui.heading('Updates, firewall and SSH access', context='HOST')
    plan['security_updates'] = collect_updates()
    plan['firewall'] = collect_firewall()
    plan['ssh_hardening'] = collect_ssh_hardening()
    plan['alerts'] = collect_alerts()


def database_summary(settings):
    if settings.get('copy_from'):
        return 'copy of ' + settings['copy_from']
    if settings.get('share_with'):
        return 'shared with ' + settings['share_with']
    if settings.get('migration'):
        return 'migrated (' + settings['migration'].get('intent', 'bundle') + ')'
    return settings['database']['mode']


def print_summary(plan):
    ui.heading('Review your installation', context='PLAN')
    for settings in plan['instances']:
        extras = []
        if settings.get('downloads', {}).get('mode') == 'managed':
            extras.append('fast downloads TCP ' + str(settings['downloads']['port']))
        if settings.get('backups', {}).get('enabled'):
            offsite = settings['backups'].get('offsite', {})
            extras.append('backups' + (' + off-site' if offsite.get('enabled') else ''))
        if settings.get('pruning', {}).get('enabled'):
            extras.append('prune runs > ' + str(settings['pruning']['months']) + ' months')
        if settings.get('geoip', {}).get('enabled'):
            extras.append('IP-country updates')
        if settings['discord']['enabled']:
            extras.append('Discord active' if settings['public'] else 'Discord saved, silent while private')
        if settings.get('website'):
            website = settings['website']
            extras.append('website ' + (' + '.join([website['domain'], *website.get('aliases', [])])
                                        if website['domain'] else 'local'))
        if settings.get('address'):
            extras.append('address ' + settings['address'])
        if settings.get('on_demand'):
            extras.append('off until started')
        ui.heading(settings['name'])
        access = 'public' if settings['public'] else 'private'
        ui.note(f"Game port {settings['port']}  |  {access}  |  Database: {database_summary(settings)}")
        if settings['downloads']['mode'] != 'managed':
            extras.append('downloads: ' + settings['downloads']['mode'])
        if extras:
            ui.note('  /  '.join(extras))
    ui.heading('Host settings')
    updates = plan['security_updates']
    print('  Security updates: ' + ('daily ' + updates['time'] + (', reboot when needed'
                                    if updates.get('reboot') else '') if updates['enabled'] else 'off'), flush=True)
    print('  Firewall: ' + ('on' if plan['firewall']['enabled'] else 'off')
          + '; alerts: ' + ('Discord webhook' if plan['alerts']['discord_webhook'] else 'log only'), flush=True)
    hardening = plan.get('ssh_hardening', {})
    if hardening:
        print('  SSH: ' + ('key-only' if hardening['key_only'] else 'passwords allowed')
              + (', root login off (administrator: ' + hardening['admin_account'] + ')'
                 if not hardening.get('root_login', True) else '')
              + (', idle Bash prompt logout ' + str(hardening['idle_minutes']) + ' min'
                 if hardening.get('idle_minutes', 0) else ', idle logout off')
              + (', fail2ban' if hardening['fail2ban'] else '')
              + (', move to port ' + str(hardening['new_port']) if hardening.get('new_port') else ''), flush=True)



def parse_instance_names(text):
    names = [validate_instance_name(name.strip()) for name in text.split(',')]
    if len(names) != len(set(names)):
        raise ValueError('list each server name only once')
    return names

def collect_plan():
    """Collect topology and host choices, then confirm before creating game services."""
    ui.heading('Server setup', context='OpenCJ ' + RELEASE)
    ui.note('Press Enter to accept [defaults]. Configure each game server, then the host, '
            'and review your choices before installation.')
    ui.heading('Choose your servers')
    ui.note('Use comma-separated names: lowercase letters, digits and hyphens. '
            'Names starting with main- get production defaults.')
    names = ask('Server names', 'main-eu,acceptance,map-test', parse=parse_instance_names)
    instances = []
    used_ports = set()
    for index, name in enumerate(names):
        settings = collect_instance(index, name, instances, used_ports, total=len(names))
        used_ports.update(configured_ports(settings))
        instances.append(settings)
    collect_website_choice(instances)
    plan = {'instances': instances}
    collect_host_settings(plan)
    import dns_guide
    if dns_guide.wanted_names(plan):
        dns_guide.ensure_public_ipv4(plan)
    print_summary(plan)
    # Shown now, so the records can spread while the servers are installed.
    dns_guide.print_records(plan)
    if not ask_yes_no('Install with these choices?', True):
        raise SystemExit('Game server installation cancelled. Host prerequisites or an administrator created during '
                         'SSH setup remain in place. Run setup again to choose differently.')
    return plan


def validate_plan(plan):
    """Reject ambiguous ownership and dependency cycles before the first installation."""
    previous = set()
    ports = set()
    # Reserve explicit choices first so inferred HTTP ports cannot collide with a later server.
    reserved = {port for item in plan['instances'] for port in configured_ports(item)}
    for settings in plan['instances']:
        if 'downloads' not in settings:
            settings['downloads'] = collect_downloads(settings['name'], reserved_ports=reserved)
            reserved.add(settings['downloads']['port'])
    for settings in plan['instances']:
        name = validate_instance_name(settings['name'])
        if name in previous:
            raise ValueError('Instance names must be unique')
        for port in configured_ports(settings):
            validate_port(port)
            if port in ports:
                raise ValueError('Game, fast downloads, website and database ports must be distinct')
            ports.add(port)
        for dependency in ('copy_from', 'share_with', 'assets_from'):
            if dependency in settings and settings[dependency] not in previous:
                raise ValueError('Place referenced instances before their dependents')
        database = settings.get('database', {})
        if not REMOTE_DATABASE_ENABLED and (database.get('mode') in REMOTE_DATABASE_CHOICES
                                            or database.get('publish_port')):
            raise ValueError('Sharing a database with another machine is switched off until it has been tested'
                             ' (REMOTE_DATABASE_ENABLED in dev-tools/setup/configuration.py)')
        settings['address'] = parse_address(settings.get('address', ''))
        settings['location'] = validate_location_text(settings.get('location', ''))
        previous.add(name)
    if not previous:
        raise ValueError('Choose at least one game instance')
    from configuration import check_discord_channels, check_on_demand
    check_discord_channels(plan['instances'])
    check_on_demand(plan['instances'])
    if sum(1 for settings in plan['instances'] if settings.get('website', {}).get('domain')) > 1:
        raise ValueError('Only one website with a domain can use ports 80/443 on this machine')
    from maintenance import validate_updates, validate_webhook
    plan['security_updates'] = validate_updates(plan.get('security_updates', {}))
    plan.setdefault('firewall', {'enabled': False})
    plan.setdefault('alerts', {'discord_webhook': ''})
    validate_webhook(plan['alerts']['discord_webhook'])
    from ssh_hardening import validate_ssh_hardening
    plan['ssh_hardening'] = validate_ssh_hardening(plan.get('ssh_hardening', {}))


def resolve_settings(host, settings):
    """Resolve dependencies only after their installation has passed its readiness checks."""
    result = dict(settings)
    reference = result.pop('copy_from', None)
    if reference:
        result['database'] = {'mode': 'new', 'publish_port': 0}
        result['copy_source'] = reference
        result['migration'] = {
            'transport': 'local', 'source_root': str(ROOT), 'source_instance': str(host / reference),
            'intent': 'rehearsal', 'shared_assets': True,
        }
    reference = result.pop('share_with', None)
    if reference:
        result['database'] = {'mode': 'instance', 'instance_dir': str(host / reference)}
    reference = result.pop('assets_from', None)
    if reference:
        source = read_json(host / reference / 'installation.json')
        if source.get('state') != 'ready' or source.get('instance_dir') != str(host / reference):
            raise ValueError('Asset source is not a ready installation')
        result['game_assets'] = source['game_dir']
        result['mod_assets'] = source['mod_dir']
    return result


def show_resume(host, plan):
    from install import next_install_step
    instances = plan['instances']
    for position, item in enumerate(instances, 1):
        name = validate_instance_name(item['name'])
        record = host / name / 'installation.json'
        settings = read_json(record) if record.is_file() else {}
        if name in plan['completed'] and settings.get('state') == 'ready':
            continue
        ui.heading(name, context=f'Resuming installation {position}/{len(instances)}')
        ui.note('Next unfinished step: ' + next_install_step(settings))
        ui.note('Host settings and any earlier installed servers are rechecked first.')
        return
    ui.heading('Rechecking the completed installation')
    ui.note(f"All {len(instances)} servers are marked complete.")


def require_host_checkout(host, plan):
    """Return the completed servers that run another release, if this checkout may manage the host.

    While servers run different releases (for example acceptance trying a newer one),
    the host-wide jobs and the `opencj` link stay with the checkout that `sudo opencj`
    runs. Another checkout is refused before it changes anything, so it cannot
    silently move the watchdog to its own code.
    """
    from install import load_installation, other_release_guidance
    from maintenance import command_link_checkout
    others = []
    for name in plan.get('completed', []):
        if not (host / name / 'installation.json').is_file():
            continue
        settings = load_installation(host / name, allow_other_release=True)
        if settings['release'] != RELEASE:
            others.append(settings)
    if not others or command_link_checkout() == ROOT:
        return others
    details = '\n'.join(other_release_guidance(settings) for settings in others)
    raise ValueError('Servers on this machine run other releases than this checkout (' + RELEASE + '):\n'
                     + details + '\nRun install and add-server from the checkout that `sudo opencj` uses. '
                     'Nothing was changed.')


def apply_host_configuration(host, plan, record):
    """Firewall, updates and host-wide timers: re-applied on every run so they follow the plan."""
    from firewall import configure_firewall
    from maintenance import configure_host_jobs, configure_updates, install_command_link
    from ssh_hardening import apply_ssh_hardening
    install_command_link()
    # Allow every planned port before servers start, so a new server is reachable at once.
    with ui.activity('Applying host firewall settings'):
        configure_firewall(plan, plan['instances'])

    def open_firewall(extra_ssh_ports=()):
        configure_firewall(plan, plan['instances'], extra_ssh_ports=extra_ssh_ports)

    try:
        ui.subheading('Checking SSH access and hardening settings')
        apply_ssh_hardening(plan, open_firewall)
    finally:
        save_json(record, plan)
    ui.subheading('Checking scheduled maintenance and host updates')
    if not plan.get('updates_configured'):
        configure_updates(plan.get('security_updates', {}))
        plan['updates_configured'] = True
        save_json(record, plan)
    configure_host_jobs(host)


def install_instances(host, plan, record, *, other_release=()):
    """Install or recheck each planned server; servers of another release keep their own checkout."""
    skipped = {settings['name']: settings for settings in other_release}
    for position, raw_settings in enumerate(plan['instances'], start=1):
        name = raw_settings['name']
        instance = host / name
        if name in skipped:
            from install import other_release_guidance
            ui.heading(name, context=f"SKIPPED {position}/{len(plan['instances'])}")
            ui.note(other_release_guidance(skipped[name]))
            continue
        arguments = [sys.executable, '-B', str(ROOT / 'dev-tools/setup/install.py'),
                     '--instance-dir', str(instance)]
        label = 'RECHECK' if name in plan['completed'] and (instance / 'installation.json').is_file() else 'INSTALL'
        ui.heading(name, context=f"{label} {position}/{len(plan['instances'])}")
        answers = None
        if not (instance / 'installation.json').exists():
            answers = host / ('.' + name + '-answers.json')
            resolved = resolve_settings(host, raw_settings)
            if plan.get('public_ipv4'):
                resolved['public_ipv4'] = plan['public_ipv4']
            save_json(answers, resolved)
            arguments.extend(['--config', str(answers)])
        try:
            result = subprocess.run(arguments, timeout=INSTANCE_SETUP_TIMEOUT_SECONDS)
            if result.returncode:
                raise SystemExit(f'{name} stopped. Resolve the reported issue and rerun the same install command to resume.')
        finally:
            if answers:
                answers.unlink(missing_ok=True)
        if name not in plan['completed']:
            plan['completed'].append(name)
            save_json(record, plan)


def add_server(host, plan, record):
    """Append one server to an existing host plan; existing servers are not touched."""
    names = [item['name'] for item in plan['instances']]
    name = ask('Name of the new server', parse=validate_instance_name)
    if name in names:
        raise ValueError('A server with that name already exists')
    used_ports = {port for item in plan['instances'] for port in configured_ports(item)}
    # Copies: an installed server's settings change only through `opencj configure`.
    existing = [dict(item) for item in plan['instances']]
    settings = collect_instance(len(existing), name, existing, used_ports)
    for before, after in zip(plan['instances'], existing):
        if before.get('on_demand') and not after['on_demand']:
            raise ValueError(before['name'] + ' is off until started; first make it always run with: sudo opencj'
                             ' configure ' + before['name'])
    candidate = dict(plan)
    candidate['instances'] = [*plan['instances'], settings]
    validate_plan(candidate)
    print_summary({**candidate, 'instances': [settings]})
    import dns_guide
    if settings.get('address'):
        dns_guide.ensure_public_ipv4(plan)
        dns_guide.print_records({**plan, 'instances': [settings]})
    if not ask_yes_no('Add this server?', True):
        raise SystemExit('Nothing was changed.')
    plan['instances'].append(settings)
    save_json(record, plan)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', nargs='?', choices=['add-server'])
    parser.add_argument('--host-dir', type=Path, default=Path('/srv/opencj'))
    parser.add_argument('--plan', type=Path, help='Private JSON host plan for unattended setup')
    args = parser.parse_args()
    os.umask(0o077)
    if os.geteuid() != 0:
        parser.error('Run with sudo: setup creates dedicated Linux service users')
    host = args.host_dir.expanduser().resolve()
    host.mkdir(mode=0o700, parents=True, exist_ok=True)
    with operation_lock(host / '.host-setup.lock'):
        record = host / 'host-setup.json'
        plan = None
        other_release = []
        if record.exists():
            if args.plan:
                raise ValueError('Existing host plan preserved; rerun without --plan')
            plan = read_json(record)
            if plan.get('host_dir') != str(host):
                raise ValueError('Host plan belongs to another directory')
            other_release = require_host_checkout(host, plan)
            if args.command != 'add-server':
                show_resume(host, plan)
        elif args.command == 'add-server':
            raise ValueError('No servers are installed yet; run setup without add-server first')

        ui.subheading('Checking Docker and Compose prerequisites')
        subprocess.run(['bash', str(ROOT / 'dev-tools/scripts/install-host.sh'), '--if-needed'], check=True)
        if args.command == 'add-server':
            add_server(host, plan, record)
        elif plan is None:
            plan = read_json(args.plan) if args.plan else collect_plan()
            validate_plan(plan)
            plan['host_dir'] = str(host)
            plan['completed'] = []
            save_json(record, plan)
        apply_host_configuration(host, plan, record)
        # Wait for DNS only while a website still has to be installed; reruns of a finished
        # installation should not stop on a DNS question.
        if any(settings.get('website', {}).get('domain') and settings['name'] not in plan['completed']
               for settings in plan['instances']):
            import dns_guide
            dns_guide.wait_for_website_dns(plan)
        install_instances(host, plan, record, other_release=other_release)
        ui.success('All selected instances are ready. Private connection details are in their installation directories.')
        ui.subheading('Check server status and alerts')
        ui.command('sudo opencj status\nsudo opencj alerts')
        ui.note('\nAdministrator guide: docs/operations/server-administration.md')


if __name__ == '__main__':
    main()
