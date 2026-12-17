# Integrated country flags

Automatic data updates are opt-in. See the [updater guide](../../../server-db/tools/geoip/README.md) for manual imports and optional automation.

Country lookup runs once after successful login. Downloading/unauthenticated
clients produce no connection announcement or lookup. Login announces exactly
Player <name> connected, without a country in chat. Repeated login events on the
same connection do not repeat it. A new connection resets this state.

server-gsc/opencj/country.gsc calls the indexed geoIPLookupCode SQL function.
The scoreboard resolves country codes through generated flagatlas.gsc, sending
one of eight atlas materials plus a cell selector. Unknown/unmapped countries
use the existing default material (the question-mark artwork). Connecting rows,
and players whose login or lookup has not finished yet, show no flag (a negative
selector); a failed lookup then shows the question mark. The rank icon likewise
stays hidden until the player's challenge rank has loaded, and shows the question
mark if that load fails. There is no invented GB/UK fallback.

Failures produce one OpenCJ GeoIP log entry containing entity slot, player ID
and a reason, without raw IP or SQL. Reasons include missing_address,
unsupported_ip_family, query_unavailable, query_failed (status and numeric MySQL
code), empty_query_result, invalid_ip, non_public_ip, database_unavailable,
range_not_found, country_not_reported and unsupported_country_code. Login is
not blocked by a failed lookup. The DB query has a five-second deadline.

Setup and maintenance: [updater](../../../server-db/tools/geoip/README.md) and
[flag pipeline](../../../client-mod/assets/flags/README.md).

The [server browser](server-browser.md) uses the same atlas with the configured
two-letter country code in opencj_server_location. Server country flags are
configured by the operator; they do not invoke the player GeoIP lookup.
