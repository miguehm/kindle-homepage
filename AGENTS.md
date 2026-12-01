# AGENTS.md — KindleHome plugin invariants

Scope: `kindlehome.koplugin/` (KOReader plugin, Kindle e-ink target). Desktop KOReader is auxiliary only.

## Platform and structure
- Target: **Kindle with KOReader**. Do not assume desktop-only APIs/behavior.
- Keep plugin autocontained under `kindlehome.koplugin/` (`lib/`, `ui/`, `_meta.lua`, `main.lua`). Follow the archived structure/contracts in `docs/internals/PLAN.md`.

## Security and privacy
- **Never log `hnmd_api_key` (device token or legacy API key), auth headers, or sensitive payloads.** `logger.lua` must stay structured and secret-free.
- Treat device tokens and legacy API keys as local plaintext config (KOReader limitation); UI must mask by default when surfaced. The setting key stays `hnmd_api_key` for compatibility.

## Network and reliability
- All HTTP must go through `lib/http.lua`: timeouts, byte caps, `User-Agent`, typed results `{ok,status,body,headers?,error_kind}`.
- Article bodies are downloaded with `Http.get_to_file` (streaming to a `.tmp` file, `os.rename` on success); never buffer an article in RAM. The in-memory `Http.get` is for small JSON only (`/v1/top`, weather).
- Error kinds: `timeout, network, http_401, http_404, http_503, http_other, parse, too_large, incomplete`.
- Retries: at most 1 for transient `timeout/network`; **never** retry-loop on `401`.
- Respect `refresh_budget_s` and sequential per-source fetches to avoid freezing UI. Cache-first with stale fallback (see `lib/cache.lua`, `lib/refresh.lua`).

## Storage and data integrity
- Downloaded articles: only the canonical `<content root>/articles/hn/<id>-<slug>.md` is persisted in the content folder (never rekeyed by rank). The HTML needed by KOReader's native reader is rendered to `<DataDir>/cache/kindlehome/articles/` and removed when the reader/fallback closes; legacy adjacent `.md.html` files are migrated on startup. Never delete a local `.md` copy because of `404`/network errors.
- Cache: `<DataDir>/cache/kindlehome/*.json` with versioned envelope (`schema_version`, `fetched_at`, `ttl_seconds`, `source`, `status`, `error?`, `payload`). Corrupt/incompatible cache must be quarantined/regenerated without crashing.
- Use canonical paths via `lib/paths.lua`; create dirs on demand; safe filenames/slugs.
- **Atomic writes** (tmp + rename) for cache and persisted content (`.md/.html`).

## Config
- Centralize defaults/validation/sanitization in `lib/config.lua` (`LuaSettings`, `<settings dir>/kindlehome.lua`). Out-of-range/invalid values fall back to defaults.

## hnmd 2.0.0 TODO contract
- `/v1/todos` must return `schema_version: 2`; a v1 server is not supported by
  the 3.x plugin. A cached TODO payload whose `schema_version` is not 2 must be
  dropped and refetched, never painted as a flat fallback.
- Tasks have **one** hierarchy level. `parent_id: null` is a root; a subtask
  points to a root and cannot have children. `position` is the manual sibling
  order. `children_total/open/done` are read-only server progress values.
- Do not reorder tasks by due date/tag on the path that renders TODO'S; the
  server's `sort=position` order is authoritative. `sort=due` is only a legacy
  fallback.
- Create subtasks with `POST /todos/tasks` and `parent_id`. Move/reparent with
  `POST /todos/tasks/{id}/move` and `{parent_id, position}`; `parent_id: null`
  must be encoded as JSON `null`, and the request needs `If-Match`.
- Every `PATCH`/`DELETE`/`move` of a task must send `If-Match` with the stored
  `revision` (strong `"N"` validator). Never silently retry a `412`: refresh
  the list and let the user repeat the action. `428` means the local task has
  no usable revision.
- Deleting a task with children returns `409 has_children`; the UI must ask
  the user to delete the subtasks first. There is no client-side cascade.
- Marking a root done does not change its children; show progress instead of
  inventing derived done states.
- Tag/status filters are strict. A matching child whose parent is filtered out
  is shown as a root of that view; a parent never implies tags for its children.
- Creating a subtask **prefills** the editable Tags field with the parent's
  tags first, then the active tag filter if it still fits (deduplicated, max
  10). This is a creation-time copy, not backend inheritance: clearing a tag
  prevents it from being sent, and later parent tag edits do not propagate.
- After any successful write, keep the optimistic merge for open/done/total,
  tag counters and the affected parent's progress only. Never recompute
  `children_*` from a partial item window; preserve the server's global values
  and apply deltas to the affected parent.
- A `304` from `/v1/top` (or an article) is a successful revalidation: keep the cached payload/local Markdown and only refresh `fetched_at`. Never delete a local `.md` because of `304`, `404` or a network error.
- Do not negotiate gzip: send `Accept-Encoding: identity`. The Kindle HTTP path has no inflate step and validates `Content-Length` against received bytes.
- `/v1/todos` pagination: request `limit=500`, follow `next_offset` while `has_more`, cap at three pages, dedupe by `id`, and keep the server's global counters when `partial`. `truncated` means a 128 KiB byte trim, not "more pages".
- Parse the unified JSON error shape; map `field`/`error` to messages in `ui/messages.lua`. Never log the device token/API key or error payloads that may contain it.
- `todos_timezone` is an IANA pass-through to `tz` (empty = server default). Validate syntactically; the server returns `400 field: tz` for a name it does not know.

## Shopping (hnmd contract 1.9.0, JSON-only)
- The backend retired `/shopping.md`, `/shopping/tags/{tag}.md` and `/shopping/top` in 1.9.0. The plugin renders the list from `GET /shopping` and must never request those routes or write shopping documents to the content folder.
- Aisle grouping is a client responsibility: pending items keep the server order under `#<primary tag>` headers, untagged items go last and purchased items form a `Purchased` section sorted by `purchased_at` descending.
- Individual `PATCH`/`DELETE` of `/shopping/items/{id}` require `If-Match` with the stored `revision`; the same `412`/`428`/`missing_revision` handling as tasks applies. The bulk operations (`POST/PATCH /shopping/items/bulk`, `DELETE /shopping/purchased`) are idempotent and must not send `If-Match`.
- `price_minor` is the line total in the server currency's minor unit and must always be an integer (`2400`, not `24.00`); clearing it requires an explicit JSON `null` (`rapidjson.null`), not `0`. `unit`/`due_date` clear with `""`.
- The currency is fixed by the server (`MXN` since 1.9.0): read it from `totals.currency`/`item.currency` and never send it in create/update bodies (`additionalProperties: false` rejects it). Render rows as `$24.00` and the totals line as `~$56.00 MXN`; never default to `EUR`.
- Shopping cache payloads carry `currency_mode = "server"`. A cached payload without that marker (or with a currency inconsistent with `totals.currency`) is removed and refetched; never display amounts from a pre-migration cache.
- `GET /shopping` and `/shopping/tags` revalidate with `If-None-Match`; a `304` keeps `cache/kindlehome/shopping.json` and only refreshes its age. `shopping_timezone` is the IANA `tz` pass-through (empty = server default) and `shopping_due_soon_days` controls the `due_soon` window.

## Quality
- No dead code; no silent broad exception swallowing that hides corruption/state bugs.
- Row actions in TODO'S and SHOPPING: the row body opens the read-only view (`TodosView:view_task` / `ShoppingView:view_item`) and the pencil is the only way into the editor. Never reintroduce a per-row "details"/eye icon: the view must always render (status, the row's meta line and the full note or `No notes.`), so tapping a row can never dead-end in a notice. TODO'S adds a More action for hierarchy/order (Open subtasks, Add subtask, Move up/down, Make subtask, Change parent, Make top-level); More never opens the existing-task editor, and Delete stays behind `ConfirmBox`.
- `Open subtasks` switches the existing `TodosView` into a parent scope: the same rows, controls, status chips and height-based pagination, filtered to `parent_id`. It starts in **All** so completed children are visible; tag chips are hidden and status counters are scoped. A back control restores the previous filters/page. The card `+` while scoped must create a child of the explored parent, not a root task. No modal/native subtask list is used. Editing or moving a completed child must not change its `done` state.
- A write response contains only the changed task. `Todos.merge_payload` must reindex the affected sibling group(s) locally on create/delete/move; otherwise the optimistic order is stale until the deferred refresh. Move up/down actions stay visible and disable only the boundary direction.
- In the scoped subtask list, order by `position` only; Open/Done is a filter, not a section. Do not apply the root Open-before-Done comparator there, or moving a done child among open children will look like a no-op.
- Completed tasks and purchased items show an absolute `Done`/`Bought` stamp at the start of the muted meta line (`Done 27 Nov, 14:00`), from the server's `done_at`/`purchased_at`: device-local time, `ui_clock_24h`, year only when it differs from the current one. Never invent a stamp for a missing/invalid timestamp, never use a per-row icon, and keep the 12/24 h setting in the row-cache key.
- Creating inside a filter seeds the tag: `DashboardModel.filter_tag_seed` fills the Tags field of a new TODO'S task / SHOPPING item with the active `#tag`/aisle chip (canonical, no `#`). "No filter" and the "Untagged" pseudo-filter (`__untagged__`, rejected by the server's tag pattern) leave it empty. The seed is editable text and is never applied when editing an existing row.
- List pages (TODO'S and SHOPPING) are packed by real height through `lib/render/list_fit.lua`: each page starts at a cursor and grows until the next real row (with its `details` and, in shopping, its aisle header) no longer fits. The leftover is one block before the pager, never space between rows, and the breaks are cached by layout key. Never reintroduce a hard-coded row cap, a `page_size > 10` clamp in the model, or an inter-row filler.
- Keep UI messages brief/actionable (no stack traces to end users). Prefer centralized mapping in `ui/messages.lua` for user-facing states/errors.
- Record deviations and verification runs in `docs/internals/PLAN.md` ledgers when work diverges or is validated.

## Lua dialect (hard requirement)
- KOReader on Kindle runs **Lua 5.1 / LuaJIT**. Do not use Lua 5.2+ syntax: no bitwise operators (`~ & | << >>`), no integer division `//`, no `goto`/labels, no `table.unpack`/`math.tointeger`-only paths.
- Mandatory gates before release: `./scripts/check_lua51.sh` (Lua 5.1/LuaJIT syntax; uses `luac5.1`/`lua5.1`/`luajit`) , `./scripts/check_invariants.sh` (native scroll bodies only — no `ScrollHtmlWidget`; dashboard fits one screen, is top-left anchored, degrades story rows from the configured preferred count (default 4) down to 1 before scrolling and uses `ScrollableContainer` only as a measured last resort; article fallback uses the native pager; `Shell` wires `dialog`/`show_parent` to the top-level widget, menu registration, streamed downloads) and `./scripts/smoke_ui.sh` (offline Lua 5.1 rendering of dashboard/article, fit, adaptive-row and fallback paths, with stubbed KOReader modules). A system `luac` from 5.3+ is **not** a valid substitute: it accepts syntax that fails on device.
- Plugin load failures surface as `WARN Error when loading .../main.lua` in KOReader `crash.log`; treat any such line as a blocking defect.
