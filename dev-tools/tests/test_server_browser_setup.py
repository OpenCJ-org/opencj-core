"""Portable checks for advertised addresses; no network packets are sent."""

from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "setup"))
import server_browser


class BrowserAddressTests(unittest.TestCase):
    def test_explicit_host_and_concrete_bind_need_no_route_lookup(self):
        with patch.object(server_browser.socket, "socket") as socket:
            self.assertEqual(server_browser.resolve_host("dev.example.org", "0.0.0.0"), "dev.example.org")
            self.assertEqual(server_browser.resolve_host("", "192.168.1.20"), "192.168.1.20")
            self.assertEqual(server_browser.resolve_host("", "127.0.0.1"), "127.0.0.1")
        socket.assert_not_called()

    def test_wildcard_uses_route_address_without_sending_a_packet(self):
        with patch.object(server_browser.socket, "socket") as socket:
            connection = socket.return_value.__enter__.return_value
            connection.getsockname.return_value = ("192.168.1.20", 45000)
            host = server_browser.resolve_host("", "0.0.0.0")
        self.assertEqual(host, "192.168.1.20")
        connection.send.assert_not_called()
        connection.sendto.assert_not_called()
        socket.return_value.__exit__.assert_called_once()

    def test_unavailable_route_requires_an_explicit_address(self):
        with patch.object(server_browser.socket, "socket", side_effect=OSError("no route")):
            with self.assertRaisesRegex(ValueError, "supply"):
                server_browser.resolve_host("", "0.0.0.0")

    def test_invalid_or_unjoinable_hosts_are_rejected(self):
        for host in ("0.0.0.0", "255.255.255.255", "239.1.2.3", "999.1.2.3",
                     "host:28960", "https://example.org", 'host"; quit', "host\nquit", "-host", "host..org"):
            with self.subTest(host=host):
                with self.assertRaises(ValueError):
                    server_browser.resolve_host(host, "127.0.0.1")

    def test_location_is_an_optional_country_code(self):
        self.assertEqual(server_browser.validate_country(" nl "), "NL")
        self.assertEqual(server_browser.validate_country(""), "")
        with self.assertRaisesRegex(ValueError, "country code"):
            server_browser.validate_country("Netherlands")

    def test_complete_address_limit_includes_the_published_port(self):
        host = "a" * 54 + ".org"
        self.assertEqual(len(server_browser.join_address(host, 28960)), 64)
        with self.assertRaisesRegex(ValueError, "64"):
            server_browser.join_address("a" + host, 28960)


if __name__ == "__main__":
    unittest.main()
