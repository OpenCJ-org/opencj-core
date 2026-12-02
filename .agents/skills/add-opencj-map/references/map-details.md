# Collect map details

Keep the evidence in the private map record and give the user a short summary.
OpenCJ stores these values in the database. Each target database gets them in
step 9 of the main workflow.

| Detail | Stored in | Notes |
| --- | --- | --- |
| Map name | `mapids.mapname` | The `.ff` name; also the displayed name |
| Mappers | `mappers.name`, linked through `mapMappers` | Many-to-many |
| Release date | `mapids.releaseDate` (`DATE`, nullable) | Shown as `Unknown` when NULL |
| Routes | Created later by checkpoint authoring | Keep the list in the private record |
| Source, hashes | Private record | Preview provenance goes in `map_previews.json` |

Schema and existing credits are documented in `docs/reference/maps/catalogue.md`.

## Mappers

- Use the handle exactly as the map credits it. Look in credit HUDs and
  `iPrintLn` text in the GSC, localized strings, loading-screen text, the readme
  and the release post.
- Check existing `mappers` rows in each target database before adding one. The
  `name` collation ignores case and accents, so a near spelling may already be
  that person. Reuse the existing row. Record other handles of the same person
  as aliases in the private record, as the catalogue does for `[TB]Mike`.
- Link every credited mapper. Script helpers, testers and later maintainers are
  not mappers unless the original release credits them as such.

## Release date

Prefer, in order:

1. the mapper's release post or original upload date
2. a catalogue entry date
3. a date in the readme
4. the newest file timestamp inside the map's IWDs or archive, which is an
   inference

Record which kind it is: announcement, distribution or inferred. If only a month
or year is known, or sources disagree, ask the user. Otherwise leave the date
NULL rather than inventing a day.

## Routes

Derive candidates from the map itself, then confirm them with the user:

- GSC rawfiles: finish messages such as "Easy way finished", hint strings,
  teleport and finish handlers, and route-tier names in function names
- entity strings (`.d3dbsp.ents`): `targetname`s such as `easy`, `inter`,
  `hard`, `advanced`, `secret`, `finish` or `end`, `gohere*` destinations, and
  trigger hint strings
- localized strings and loading-screen text
- the readme, the release post and walkthrough video titles

For each route, record a proposed name, its type (`normal`, `bonus` or `secret`,
as in `routes.routeType`), and its start and finish locations. Record a
difficulty only when a source states one. The route names feed the checkpoint
workflow, which creates the route rows. Do not insert routes here. Keep secret
routes out of public announcements.
