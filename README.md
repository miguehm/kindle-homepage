# Kindle Home (KOReader plugin)

[![CI](https://github.com/miguehm/kindle-homepage/actions/workflows/ci.yml/badge.svg)](https://github.com/miguehm/kindle-homepage/actions/workflows/ci.yml)
[License: MIT](LICENSE)

A KOReader homepage plugin built for Kindle e-ink devices. It shows the time,
device status and weather on one screen, plus a paginated **Top Stories** list
of Hacker News items delivered by the hnmd service.
Articles are saved as Markdown and read offline in KOReader's native reader.

![Dashboard mockup](dashboard.png)

## Features

- Clock (12/24 h), battery/network status and current weather with wind,
  humidity and tomorrow's high/low (Open-Meteo).
- Hacker News Top Stories with configurable rows per page, in-card refresh and
  session page memory.
- Offline reading: articles stream to `.md` files and open in KOReader's native
  reader (selection, annotations, progress, dictionary, night mode).
- Cache-first with stale fallback; timeouts, byte caps and typed errors for
  unreliable WiFi.
- **TODO'S** (tasks) and **SHOPPING** (shopping list) tabs with native
  checkboxes, aisle grouping, due dates, prices and totals in the server
  currency (fixed `MXN` since hnmd 1.9.0), filter chips and full CRUD.
  TODO'S supports one level of subtasks, child progress, manual ordering and a
  per-row More menu for adding subtasks and moving/reparenting them (requires
  hnmd 2.0.0).
- Dashboard built from native widgets that fit one screen, with a native
  scroll container only as a measured last resort.

## Quickstart

1. Download the latest `kindlehome.koplugin-v*.zip` from
   [Releases](https://github.com/miguehm/kindle-homepage/releases).
2. Extract the `kindlehome.koplugin/` directory into
   `/mnt/us/koreader/plugins/` on your Kindle.
3. **Restart KOReader** (required on Kindle for new plugins to load).
4. Open **Tools → Kindle Home**.

To install from a checkout instead, copy `kindlehome.koplugin/` to the same
plugins directory and restart KOReader.

## Prerequisites

- A Kindle running KOReader (the target platform; Lua 5.1 / LuaJIT).
- Optional: an hnmd device token (or a legacy API key while the server runs in
  dual mode). Generate it from the Kh web app: **Settings → Devices → Create
  token**, or with `POST /v1/auth/devices`. The default endpoint is
  `https://hnmd.miguehm.com/v1`; it can be changed in settings.
- Weather needs either a configured place or latitude/longitude. Open-Meteo
  does not require an API key.
- Desktop KOReader is useful for iteration but is **not** a supported target.

## Configuration

Everything is configurable from the gear button in the dashboard, which opens
a native full-screen settings menu: Weather, Hacker News (with Account &
server), TODO'S, SHOPPING, Sections, Interface, Refresh and network, and Paths
and storage. Advanced users can edit the settings file KOReader writes at
`<settings dir>/kindlehome.lua` while KOReader is closed.

| Setting | Default | Meaning |
| --- | --- | --- |
| `hnmd_base_url` | `https://hnmd.miguehm.com/v1` | hnmd API base URL (https only) |
| `hnmd_api_key` | empty | Device token (JWT, 90 days) or legacy API key; masked in the UI, never logged. The key name is kept for compatibility. |
| `hnmd_max_items` | `10` | Items requested from `/v1/top` (1–20) |
| `todos_timezone` | empty | IANA name sent as `tz` for TODO'S; empty uses the server's `TODO_TIMEZONE` (UTC) |
| `shopping_enabled` | `true` | Enable the SHOPPING tab |
| `shopping_timezone` | empty | IANA name sent as `tz` for SHOPPING; empty uses the server's `SHOPPING_TIMEZONE` (UTC) |
| `shopping_ttl_minutes`, `shopping_due_soon_days` | `5`, `3` | SHOPPING refresh interval and "due soon" window (1–30 days) |
| `todos_include_tags`, `todos_ttl_minutes`, `todos_due_soon_days` | `true`, `5`, `3` | TODO'S chips, refresh interval and "due soon" window |
| `hn_items_per_page` | `4` | Preferred Top Stories rows (1–10, degrades to fit) |
| `weather_enabled`, `hnmd_enabled` | `true` | Enable each section |
| `weather_lat`, `weather_lon`, `weather_place_name` | unset | Weather location |
| `refresh_on_open` | `false` | Refresh in the background when opening |
| `refresh_budget_s`, `http_timeout_s` | `20`, `6` | Refresh budget and request timeout |
| `index_max_bytes`, `article_max_bytes` | 128 KiB, 512 KiB | Download byte caps |
| `ui_font_scale`, `ui_clock_24h`, `ui_fullscreen` | `1.0`, `false`, `true` | Interface |
| `storage_mode`, `documents_subdir` | `documents`, `KindleHome` | Content root |
| `custom_content_dir` | empty | Optional absolute content folder override |

### Device token

Create a token in the Kh web app under **Settings → Devices**, or directly:

```bash
curl -X POST https://hnmd.miguehm.com/v1/auth/devices \
  -H "Authorization: Bearer <access-token>" \
  -H 'Content-Type: application/json' \
  -d '{"name":"kindle-casa","client":"kindle"}'
```

The token is shown **once**, lasts 90 days and can be revoked from the same
Devices screen. Paste it in **Settings → Hacker News → Account & server →
Device token**. While hnmd runs in `AUTH_MODE=dual`, the old API key keeps
working; when hnmd moves to JWT-only, the device token is the supported path.
The setting key remains `hnmd_api_key` so existing installations migrate
without editing `settings/kindlehome.lua`.

### Storage

- Content root: a custom absolute folder if set, otherwise
  `<documents>/KindleHome` (on Kindle, `/mnt/us/documents/KindleHome`) or
  `<DataDir>/news/kindlehome` with `storage_mode = "datadir"`.
- Hacker News articles: `<content root>/articles/hn/<id>-<slug>.md`. Only
  Markdown is persisted there; the HTML needed by the reader is rendered to
  `<DataDir>/cache/kindlehome/articles/` and deleted when the reader closes.
- Cache: `<DataDir>/cache/kindlehome/*.json`, with a versioned envelope.
  Corrupt or incompatible cache is quarantined and regenerated. The current
  Top Stories page lives in `ui_state.json` in the same folder. TODO'S cache
  payloads must be `schema_version: 2`; a 1.x payload is removed and refetched
  instead of being shown as a flat tree.
- The shopping list is **JSON-only**: since hnmd 1.9.0 there is no shopping
  Markdown document, so nothing is written to the content folder. The list
  lives in `cache/kindlehome/shopping.json` and the card groups it by aisle.
  The cache records that its amounts were produced by the server
  (`currency_mode = "server"`); an older cache without that marker, or with a
  different currency, is dropped and refetched instead of being shown.

## Usage

- Tap a headline to download (if needed) and open its Markdown article. If no
  body is available, a persistent link card opens with the HN discussion and
  source URLs so they can be copied or opened manually.
- Top Stories remembers its page across dashboard reopens and KOReader
  restarts. Only an explicit refresh (the in-card reload button or the
  Dispatcher/gesture refresh action) returns to page 1; opening the dashboard,
  `refresh_on_open` and settings repaints keep it.
- HN and source URLs are real links in the document; Markdown images become
  clickable alt-text links and are never fetched implicitly.
- The **Kindle Home** Dispatcher action (`kindlehome_show_dashboard`) can be
  assigned to a gesture or Profile.
- **Settings → Hacker News → Server status** queries `/v1/status` and shows the
  server version, readiness, auth state, task count and server time (needs a
  valid device token when the server requires one).
- With hnmd 2.0.0 the index is revalidated with its weak `ETag`: an unchanged
  snapshot returns `304` and the cached list is kept, with only its age reset.
- Task writes always send `If-Match` with the stored revision. If another device
  changed the task, the list is refreshed and you are asked to repeat the
  action; the plugin never silently overwrites it.
- **SHOPPING** renders `GET /v1/shopping` natively (no Markdown document):
  pending items are grouped by their first tag (the aisle), untagged items go
  last and purchased items form a `Purchased` section, with the pending total
  and the number of unpriced items in the card header. Prices are shown as
  `$24.00` per row and `~$56.00 MXN` in the totals line; the currency is always
  read from the server response and never sent in writes. The checkbox marks an
  item purchased (`PATCH` with `If-Match`), a row tap opens its read-only view
  and the pencil edits it, and the `⋯` action offers *Mark all open as
  purchased* (idempotent bulk checkout), *Add several items…* (one per line) and
  *Clear purchased*. Purchased rows lead with when they were bought
  (`Bought 27 Nov, 10:00`). Chips filter by status (**Open / Purchased / All /
  Due soon / Overdue**) and by aisle, showing the server counters.

### Troubleshooting

| Symptom | What to do |
| --- | --- |
| No menu entry | Folder must be `kindlehome.koplugin` directly under `plugins/`; restart KOReader. Check `crash.log` for a load error. |
| `401` from hnmd | The device token is invalid or expired. Generate a new one from Kh → Settings → Devices and paste it in HN settings. There is no automatic retry on `401`. |
| `503`, offline, timeout, `too_large` | Cached content is used when available; retry later. |
| "Task changed elsewhere" | Another device edited the task. The list was refreshed; repeat the action. |
| "Item changed elsewhere" | The same, for a shopping item: the list was refreshed, repeat the action. |
| Shopping writes return `403` | The server disables them; configure `API_KEYS` or `SHOPPING_ALLOW_INSECURE_WRITES=true` in hnmd. |
| TODO'S says “TODO contract changed” | The plugin needs hnmd 2.0.0 (`schema_version: 2`). Upgrade the server and refresh; the old flat cache is discarded automatically. |
| Prices changed after upgrading hnmd to 1.9.0 | The server now treats every `price_minor` as Mexican centavos (no conversion). The plugin drops the old currency cache and shows the values from the next `/shopping` response. |
| "Showing the first tasks" | More than three pages of tasks exist. The server's counts stay authoritative; refresh after reducing the list. |
| No article body | hnmd may not have extracted it yet (`no_content`/`warming_up`). A link card is opened; `404` means the server has no body. |
| Corrupted cache | Removed automatically and regenerated on the next fetch. |
| Plugin load error mentioning `~`, `//` or `goto` | Lua 5.2+ syntax was introduced; run `./scripts/check_lua51.sh` and reinstall. |

## Limitations

- Hacker News content comes only from hnmd; RSS/Atom and arbitrary external
  URL fetch are not supported.
- **Todo's** reads `/todos` from hnmd and supports adding, toggling, editing
  and deleting tasks. The task list
  has five status chips (**Open / Done / All / Due soon / Overdue**, active by
  default **Open**) combined with tag chips (**No filter / #tag / Untagged**);
  each chip shows its count after a colon (e.g. `Open: 5`). A long press on a
  tag chip opens its Markdown in the native reader. Writes need a valid device token
  and server-side write permissions. The modal has four fields (Task, Tags,
  Details, Due date); tags and the due date are optional. The due date accepts
  an exact `YYYY-MM-DD` or can be filled with the **Today / Tomorrow / +1 week**
  presets and KOReader's native date picker (**Pick…** / **Clear**). Rows show
  `Due 27 Nov 2026`, and completed tasks lead with `Done 27 Nov, 14:00` (year
  only when it differs) in the device's local time and the configured 12/24-hour
  clock. The **Due soon** horizon is set in Settings → TODO'S → *Due soon window
  (days)* (default 3, range 1–30). Editing a task or clearing its details never
  erases its tags. The timezone can be set in Settings → TODO'S → *TODO'S
  timezone*; leave it empty to follow the server (UTC by default).

  **TODO'S requires hnmd 2.0.0.** Roots can own one level of subtasks; child
  rows are indented and a root's row shows its `done/total` progress. The
  server's manual order is authoritative. The row **More** action offers:
  *Open subtasks* (roots with children), *Add subtask* (roots), *Move up/down*,
  *Make subtask* (roots without children), *Change parent* and *Make top-level*
  (subtasks). *Open subtasks* switches the same TODO'S list into a scope
  filtered to that parent, with the normal rows, buttons and pagination. It
  starts in **All**, so completed subtasks are visible and can be edited,
  toggled, reordered, made top-level, moved under another parent or deleted;
  status chips are scoped to the children and tag chips are hidden. The `+`
  button inside the scope creates another subtask of that parent. Move up/down
  shows both directions (the boundary direction is disabled) and updates the
  order immediately. A back control returns to the previous filters/page. Deleting a root
  with subtasks is blocked until they are deleted; tagging a subtask does not
  affect its parent. Creating a subtask prefills the editable Tags field with
  the parent's tags first and then the active tag filter if it still fits; this
  is a creation-time copy, not ongoing inheritance, so clearing a tag means it
  is not sent and later parent tag edits do not propagate. A cached TODO list from the 1.x contract is discarded and
  refreshed, and an older server shows “TODO contract changed” instead of a
  flat list. The TASKS card header has a two-arrow refresh button and the card
  fills the available height.
- Full internationalization and a screensaver/userpatch integration are not
  implemented.
- The device token (or legacy API key) is stored as local plaintext by
  KOReader's settings system; it is masked in the UI and never logged.

## Project layout

```
kindlehome.koplugin/   plugin loaded by KOReader
├── main.lua, _meta.lua               entry point and plugin metadata
├── lib/                              config, cache, HTTP, refresh, hnmd,
│                                     weather, paths and Markdown rendering
├── ui/                               dashboard, article view, menus and
│                                     native widget components (dashboard,
│                                     TODO'S and SHOPPING)
└── assets/icons/                     monochrome SVG icons
scripts/                              Lua 5.1 syntax, invariant and smoke gates
docs/internals/                       archived development plan and review
dashboard.png                         design mockup
```

## Development

The plugin targets Lua 5.1 / LuaJIT. A system `luac` from 5.3+ is **not** a
valid substitute: it accepts syntax that fails on device. Run all three gates
before committing:

```bash
./scripts/check_lua51.sh      # Lua 5.1/LuaJIT syntax
./scripts/check_invariants.sh # structural invariants
./scripts/smoke_ui.sh         # offline widget rendering and action wiring
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow and
[AGENTS.md](AGENTS.md) for the invariants that must not be broken.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md)
and the [code of conduct](CODE_OF_CONDUCT.md).

## Security

Please report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## License

MIT — see [LICENSE](LICENSE). Third-party notices are in [NOTICE](NOTICE).

## Acknowledgements

Built on [KOReader](https://github.com/koreader/koreader) (AGPL-3.0; the plugin
uses its APIs and does not bundle its code). Weather data from
[Open-Meteo](https://open-meteo.com/), Hacker News content from hnmd, and
discussion links to [Hacker News](https://news.ycombinator.com/). The dashboard
uses the Noto fonts shipped with KOReader (SIL Open Font License 1.1).
