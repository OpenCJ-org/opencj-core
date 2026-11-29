"""Choose the host and published port used by the in-game server browser."""

import ipaddress
import re
import socket

# Matches the GSC browser and gameServers.address, including the colon and port.
MAX_ADDRESS_LENGTH = 64


def validate_host(host):
    """Accept a DNS hostname or IPv4 address without a port or console syntax."""
    if not isinstance(host, str):
        raise ValueError("Use a DNS hostname or IPv4 address")
    if not host:
        return ""
    try:
        address = ipaddress.IPv4Address(host)
    except ipaddress.AddressValueError:
        if re.fullmatch(r"[0-9.]+", host):
            raise ValueError("Use a valid IPv4 address")
        labels = host.split(".")
        for label in labels:
            if not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", label):
                raise ValueError("Use a DNS hostname or IPv4 address without a port")
    else:
        if address.is_unspecified or address.is_multicast or str(address) == "255.255.255.255":
            raise ValueError("Use an address players can connect to, not a wildcard or broadcast")
    return host


def resolve_host(host, bind_ip):
    """Use an explicit host, the bound interface, or the host's default IPv4 route."""
    if host:
        return validate_host(host)
    if bind_ip != "0.0.0.0":
        return validate_host(bind_ip)
    try:
        # UDP connect selects a local route without sending a packet. The reserved
        # documentation destination is never contacted; no outside IP service is used.
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as connection:
            connection.connect(("192.0.2.1", 9))
            host = connection.getsockname()[0]
    except OSError as error:
        raise ValueError("Cannot determine the server address; supply its DNS name or IPv4 address") from error
    return validate_host(host)


def resolve_settings_host(settings):
    """Preserve automatic address selection across retries and honor explicit later choices."""
    host = settings.get('address')
    if host:
        return validate_host(host)
    host = settings.get('browser_host')
    if not host and settings['bind_ip'] == '0.0.0.0':
        host = settings.get('public_ipv4')
    host = resolve_host(host, settings['bind_ip'])
    settings['browser_host'] = host
    return host


def join_address(host, port):
    """Keep the complete connect address within the browser's storage and GSC limit."""
    validate_host(host)
    address = f"{host}:{port}"
    if not host or len(address) > MAX_ADDRESS_LENGTH:
        raise ValueError("Server browser address including its port must fit within 64 characters")
    return address


def validate_country(country):
    """Normalize the optional two-letter flag code stored in the location setting."""
    country = country.strip().upper()
    if country and not re.fullmatch(r"[A-Z]{2}", country):
        raise ValueError("Server location must be a two-letter country code, such as NL, or blank")
    return country
