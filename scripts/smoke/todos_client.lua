-- SPDX-License-Identifier: MIT
-- Smoke test: hnmd /todos/top client and the todos JSON/CRUD client (Lua 5.1).
local PLUGIN = (arg and arg[1] or ".") .. "/"

package.preload["rapidjson"] = function()
    return { null = {} }
end

package.preload["lib/logger"] = function()
    return { info = function() end, warn = function() end, err = function() end }
end

local calls = {}
local next_json = {}
local next_failure = nil
package.preload["lib/http"] = function()
    local function respond(url, opts)
        table.insert(calls, { url = url, opts = opts })
        if next_failure then return next_failure end
        return { ok = true, status = 200, body = "{}", json = next_json }
    end
    return {
        get_json = respond,
        request_json = respond,
        request = respond,
    }
end

local Hnmd = dofile(PLUGIN .. "lib/hnmd.lua")
local Todos = dofile(PLUGIN .. "lib/todos.lua")

local cfg_values = {
    hnmd_base_url = "https://hnmd.miguehm.com/v1",
    hnmd_api_key = "key-1234567890",
    http_timeout_s = 6,
    http_max_bytes = 262144,
    index_max_bytes = 131072,
    hnmd_max_items = 10,
    todos_due_soon_days = 5,
}
local config = { get = function(_, key) return cfg_values[key] end }

local function last_call()
    return calls[#calls]
end

local function reset()
    calls = {}
    next_failure = nil
    next_json = {}
end

reset()
assert(Hnmd.fetch_todos_index == nil, "the /todos/top index must no longer be used")
assert(Hnmd.fetch_index and type(Hnmd.fetch_index) == "function", "legacy /top client must survive")
assert(Hnmd.resolve_content_url(cfg_values.hnmd_base_url, "/v1/todos/tags/casa.md")
    == "https://hnmd.miguehm.com/v1/todos/tags/casa.md", "per-tag markdown URL resolution failed")

reset()
next_json = {
    schema_version = 2,
    generated_at = "2026-11-22T14:00:00Z",
    filter = { tag = nil, status = "all", sort = "position" },
    counts = { open = 2, done = 1, total = 3, due_soon = 1, overdue = 1 },
    tags = { { tag = "casa", open = 1, done = 0, total = 1, due_soon = 1, overdue = 0 } },
    returned_count = 2,
    truncated = false,
    items = {
        { id = "a1b2c3", title = "Comprar leche", tags = { "casa", "urgente" },
          details = "Llamar a la tienda\nAntes de las 18:00", due_date = "2026-11-30", done = false,
          created_at = "2026-11-22T13:00:00Z", updated_at = "2026-11-22T13:00:00Z", revision = 1 },
        { id = "d4e5f6", title = "Pagar", tags = {}, done = true, revision = 2 },
    },
}
local index = Todos.fetch_index(config, { status = "all" })
assert(index.ok, "todos index failed")
assert(last_call().url == "https://hnmd.miguehm.com/v1/todos?status=all&sort=position&limit=500&offset=0",
    "todos index URL wrong")
assert(index.payload.offset == 0 and index.payload.limit == 500
    and index.payload.has_more == false and index.payload.partial == false,
    "pagination fields missing from payload")
assert(index.payload.returned_count == 2, "returned_count must reflect collected items")
assert(index.payload.counts.open == 2 and #index.payload.tags == 1, "counts/tags normalization failed")
assert(#index.payload.items == 2 and index.payload.items[1].tags[1] == "casa", "tasks normalization failed")
assert(index.payload.items[1].details == "Llamar a la tienda\nAntes de las 18:00", "details normalization failed")
assert(index.payload.items[2].details == "", "missing details must normalize to empty string")
assert(index.payload.items[2].done == true, "done normalization failed")
assert(index.payload.items[1].due_date == "2026-11-30", "due_date normalization failed")
assert(index.payload.items[2].due_date == nil, "missing due_date must stay nil")
assert(index.payload.counts.due_soon == 1 and index.payload.counts.overdue == 1,
    "due counts normalization failed")
assert(index.payload.tags[1].due_soon == 1, "tag due counts normalization failed")

reset()
next_json = { schema_version = 2, counts = {}, tags = {}, items = {} }
Todos.fetch_index(config, { status = "due_soon", due_days = 7 })
assert(last_call().url == "https://hnmd.miguehm.com/v1/todos?status=due_soon&sort=position&limit=500&offset=0&due_days=7",
    "due_days must be sent to the API")

reset()
cfg_values.todos_timezone = "Europe/Madrid"
next_json = { schema_version = 2, counts = {}, tags = {}, items = {} }
Todos.fetch_index(config, { status = "all" })
assert(last_call().url:sub(-#("&tz=Europe%2FMadrid")) == "&tz=Europe%2FMadrid",
    "configured IANA timezone must be URL-encoded into the request")
cfg_values.todos_timezone = "bad zone"
Todos.fetch_index(config, { status = "all" })
assert(last_call().url:find("&tz=", 1, true) == nil, "invalid timezone must not be sent")

reset()
next_json = { schema_version = 99, items = {} }
local bad_schema = Todos.fetch_index(config)
assert(not bad_schema.ok and bad_schema.error_kind == "unsupported_schema", "schema rejection failed")

reset()
next_failure = { ok = false, status = 401, error_kind = "http_401", body = '{"error":"unauthorized"}' }
local denied = Todos.fetch_index(config)
assert(not denied.ok and denied.error_kind == "http_401", "401 propagation failed")

reset()
next_json = { id = "new123", title = "Comprar leche", tags = { "casa" }, details = "nota", done = false, revision = 1 }
local created = Todos.create(config, "Comprar leche #casa", { "urgente" }, "nota")
assert(created.ok and created.task.id == "new123" and created.task.details == "nota", "create failed")
assert(last_call().url == "https://hnmd.miguehm.com/v1/todos/tasks", "create URL wrong")
assert(last_call().opts.method == "POST" and last_call().opts.retries == 0, "create method/retry wrong")
assert(last_call().opts.json_body.text == "Comprar leche #casa", "create text missing")
assert(last_call().opts.json_body.id:match("^[%w%-_]+$") ~= nil, "client idempotency id missing")
assert(#last_call().opts.json_body.id <= 64, "client id too long")
assert(last_call().opts.json_body.details == "nota", "create details missing")
assert(last_call().opts.bearer_token == cfg_values.hnmd_api_key, "create bearer missing")

local bad_details = Todos.create(config, "x", nil, string.rep("x", 1001))
assert(not bad_details.ok and bad_details.error_kind == "parse", "oversized details must be rejected")
assert(#calls == 1, "oversized details must not reach transport")

reset()
next_json = { id = "due1", title = "Tarea", tags = {}, details = "", due_date = "2026-11-30", done = false, revision = 1 }
local dated = Todos.create(config, "Tarea", nil, "", "2026-11-30")
assert(dated.ok and dated.task.due_date == "2026-11-30", "create with due date failed")
assert(last_call().opts.json_body.due_date == "2026-11-30", "create due date payload missing")
local bad_due = Todos.create(config, "x", nil, "", "30-11-2026")
assert(not bad_due.ok and bad_due.error_kind == "invalid_due_date", "invalid due date must be rejected")
assert(#calls == 1, "invalid due date must not reach transport")

reset()
next_json = { id = "new123", title = "Comprar leche", tags = { "casa" }, done = true, revision = 2 }
local updated = Todos.update(config, "new123", { done = true }, { revision = 2 })
assert(updated.ok and updated.task.done == true, "update failed")
assert(last_call().opts.method == "PATCH", "update method wrong")
assert(last_call().opts.if_match == '"2"', "PATCH must send If-Match with the stored revision")
assert(last_call().url == "https://hnmd.miguehm.com/v1/todos/tasks/new123", "update URL wrong")
assert(last_call().opts.json_body.done == true, "update payload wrong")

local no_revision = Todos.update(config, "new123", { done = false })
assert(not no_revision.ok and no_revision.error_kind == "missing_revision",
    "writes without a revision must fail locally")
assert(#calls == 1, "missing revision must not reach transport")

reset()
next_json = { id = "new123", title = "Comprar leche", tags = { "casa" }, details = "", revision = 3 }
local cleared = Todos.update(config, "new123", { details = "" }, { revision = 2 })
assert(cleared.ok and cleared.task.details == "", "details patch failed")
assert(last_call().opts.json_body.details == "", "details patch payload missing")

reset()
next_json = { id = "new123", title = "Comprar leche", tags = { "casa" }, due_date = "2026-12-01", revision = 4 }
local due_patch = Todos.update(config, "new123", { due_date = "2026-12-01" }, { revision = 3 })
assert(due_patch.ok and due_patch.task.due_date == "2026-12-01", "due patch failed")
assert(last_call().opts.json_body.due_date == "2026-12-01", "due patch payload missing")
Todos.update(config, "new123", { due_date = "" }, { revision = 4 })
assert(last_call().opts.json_body.due_date == "", "clearing a due date must send an empty string")
local bad_due_patch = Todos.update(config, "new123", { due_date = "2026-02-30" }, { revision = 4 })
assert(not bad_due_patch.ok and bad_due_patch.error_kind == "invalid_due_date",
    "invalid due date patch must be rejected")

reset()
local bad_id = Todos.update(config, "bad id", { done = true }, { revision = 1 })
assert(not bad_id.ok and bad_id.error_kind == "parse", "invalid task id must be rejected")
assert(#calls == 0, "invalid task id must not reach transport")

reset()
local deleted = Todos.delete_task(config, "new123", { revision = 4 })
assert(deleted.ok and deleted.status == 200, "delete failed")
assert(last_call().opts.method == "DELETE", "delete method wrong")
assert(last_call().opts.if_match == '"4"', "DELETE must send If-Match")
local no_delete_revision = Todos.delete_task(config, "new123")
assert(not no_delete_revision.ok and no_delete_revision.error_kind == "missing_revision",
    "DELETE without revision must fail locally")

local parsed = assert(Todos.parse_tags("#Casa, urgente casa"))
assert(#parsed == 2 and parsed[1] == "casa" and parsed[2] == "urgente", "tag parsing failed")
assert(#assert(Todos.parse_tags("")) == 0, "empty tag field must be valid")
assert(Todos.parse_tags("bad!tag") == nil, "invalid tag must be rejected")

reset()
next_json = { id = "new123", title = "Tarea", tags = {}, details = "", done = false, revision = 4 }
local tags_cleared = Todos.update(config, "new123", { tags = {} }, { revision = 5 })
assert(tags_cleared.ok, "clearing tags failed")
assert(type(last_call().opts.json_body.tags) == "table"
    and #last_call().opts.json_body.tags == 0, "empty tags patch missing")
assert(last_call().opts.json_options and last_call().opts.json_options.empty_table_as_array == true,
    "empty tags must be encoded as a JSON array")

local payload = index.payload
local after_create = Todos.merge_payload(payload, "create", {
    id = "new1", title = "Nueva", tags = { "casa" }, done = false,
})
assert(#after_create.items == 3 and after_create.counts.open == 3
    and after_create.counts.done == 1 and after_create.counts.total == 4,
    "local create merge failed")
assert(after_create.counts.due_soon == 1 and after_create.counts.overdue == 1,
    "local merge must preserve the server's due counters")
local after_update = Todos.merge_payload(after_create, "update", {
    id = "new1", title = "Nueva", tags = { "casa" }, done = true, done_at = "2026-11-22T15:00:00Z",
})
assert(#after_update.items == 3 and after_update.counts.done == 2
    and after_update.counts.open == 2 and after_update.counts.total == 4,
    "local update merge failed")
local merged_new
for _, item in ipairs(after_update.items) do
    if item.id == "new1" then merged_new = item break end
end
assert(merged_new and merged_new.done_at == "2026-11-22T15:00:00Z",
    "local merge must keep the server completion timestamp")
local tagged = after_update.tags[1]
assert(tagged.tag == "casa" and tagged.open == 1 and tagged.done == 1 and tagged.total == 2,
    "tag counters must follow a done flip")
local after_delete = Todos.merge_payload(after_update, "delete", nil, "new1")
assert(#after_delete.items == 2 and after_delete.counts.done == 1
    and after_delete.counts.open == 2 and after_delete.counts.total == 3,
    "local delete merge failed")
assert(#payload.items == 2, "merge must not mutate the source payload")

assert(Todos.format_due("2026-11-30") == "30-11-2026", "DD-MM-YYYY formatting failed")
assert(Todos.valid_due_date("2026-11-30") and not Todos.valid_due_date("30-11-2026"),
    "due date validation failed")
local bounds_now = os.time()
local today_iso, limit_iso = Todos.due_bounds(bounds_now, 3)
assert(Todos.classify_due("2000-01-01", today_iso, limit_iso) == "overdue",
    "overdue classification failed")
assert(Todos.classify_due(today_iso, today_iso, limit_iso) == "due_soon",
    "due soon classification failed")

-- Regression: the device's date must never fabricate due counters. Whatever
-- the task's deadline is, the server's counts survive a local write; only
-- deterministic open/done/total deltas are applied.
local due_payload = { counts = { open = 0, done = 0, total = 0,
                                 due_soon = 0, overdue = 0 }, tags = {}, items = {} }
local merged_due = Todos.merge_payload(due_payload, "create", {
    id = "d1", title = "Pronto", tags = { "casa" }, due_date = today_iso, done = false,
})
assert(merged_due.counts.due_soon == 0 and merged_due.counts.overdue == 0,
    "local merge must not invent due counters from the device date")
assert(merged_due.counts.open == 1 and merged_due.counts.total == 1,
    "local create delta must update open/total")
assert(merged_due.tags[1].tag == "casa" and merged_due.tags[1].open == 1
    and merged_due.tags[1].due_soon == 0, "tag delta must not invent due counters")
local merged_late = Todos.merge_payload(due_payload, "create", {
    id = "d2", title = "Vencida", tags = {}, due_date = "2000-01-01", done = false,
})
assert(merged_late.counts.overdue == 0,
    "a past due date must not create a local overdue count")
assert(merged_late.counts.open == 1 and merged_late.counts.total == 1,
    "second create delta must be independent of the due date")
local recreated = Todos.merge_payload(merged_due, "create", {
    id = "d1", title = "Pronto", tags = { "casa" }, due_date = today_iso, done = false,
})
assert(#recreated.items == 1 and recreated.counts.open == 1 and recreated.counts.total == 1,
    "idempotent create must replace, not double count")

-- hnmd 2.0.0: hierarchy/order normalization, create subtask, move and
-- progress deltas. The server order is pre-order; the client must rebuild it
-- even if a page arrives out of order.
reset()
next_json = {
    schema_version = 2,
    filter = { status = "all", sort = "position" },
    counts = { open = 3, done = 0, total = 3 },
    tags = {},
    items = {
        { id = "p", title = "Parent", parent_id = nil, position = 0,
          children_total = 2, children_open = 2, children_done = 0, done = false, revision = 1 },
        { id = "c2", title = "Second", parent_id = "p", position = 1, done = false, revision = 1 },
        { id = "c1", title = "First", parent_id = "p", position = 0, done = false, revision = 1 },
    },
}
local tree = Todos.fetch_index(config, { status = "all" })
assert(tree.ok, "hierarchy fetch failed")
assert(#tree.payload.items == 3 and tree.payload.items[1].id == "p"
    and tree.payload.items[2].id == "c1" and tree.payload.items[3].id == "c2",
    "forest order must put roots before ordered children")
assert(tree.payload.filter.sort == "position", "filter.sort must be preserved")

reset()
next_json = { id = "child1", title = "Child", parent_id = "p", position = 0,
              children_total = 0, children_open = 0, children_done = 0, done = false, revision = 1 }
local child = Todos.create(config, "Child", nil, nil, nil, { parent_id = "p" })
assert(child.ok and child.task.parent_id == "p", "create subtask failed")
assert(last_call().opts.json_body.parent_id == "p", "create must send parent_id")

reset()
next_json = { id = "c1", title = "First", parent_id = nil, position = 0,
              children_total = 0, children_open = 0, children_done = 0, done = false, revision = 2 }
local moved = Todos.move(config, "c1", nil, 0, { revision = 1 })
assert(moved.ok and moved.task.parent_id == nil, "move to root failed")
assert(last_call().url == "https://hnmd.miguehm.com/v1/todos/tasks/c1/move", "move URL wrong")
assert(last_call().opts.method == "POST" and last_call().opts.if_match == '"1"', "move must POST/If-Match")
assert(type(last_call().opts.json_body.parent_id) == "table", "move to root must encode parent_id:null")
assert(last_call().opts.json_body.position == 0, "move position missing")

reset()
next_json = { id = "c1", title = "First", parent_id = "p", position = 1,
              children_total = 0, children_open = 0, children_done = 0, done = false, revision = 3 }
assert(Todos.move(config, "c1", "p", 1, { revision = 2 }).ok, "move under parent failed")
assert(last_call().opts.json_body.parent_id == "p", "move parent_id wrong")
local missing_move = Todos.move(config, "c1", "p", 1)
assert(not missing_move.ok and missing_move.error_kind == "missing_revision",
    "move without If-Match failed")
local bad_parent = Todos.move(config, "c1", "bad id", 0, { revision = 1 })
assert(not bad_parent.ok and bad_parent.error_kind == "invalid_parent",
    "move with an invalid parent must fail locally")
local bad_position = Todos.move(config, "c1", "p", -1, { revision = 1 })
assert(not bad_position.ok and bad_position.error_kind == "invalid_position",
    "move with a negative position must fail locally")

local hierarchy = {
    schema_version = 2,
    filter = { status = "all", sort = "position" },
    counts = { open = 3, done = 0, total = 3, due_soon = 0, overdue = 0 },
    tags = {},
    items = {
        { id = "p", title = "Parent", parent_id = nil, position = 0,
          children_total = 2, children_open = 2, children_done = 0, done = false, revision = 1 },
        { id = "c1", title = "First", parent_id = "p", position = 0, done = false, revision = 1 },
        { id = "c2", title = "Second", parent_id = "p", position = 1, done = false, revision = 1 },
    },
}
local with_child = Todos.merge_payload(hierarchy, "create", {
    id = "c3", title = "Third", parent_id = "p", position = 2, done = false, revision = 1,
})
local parent = with_child.items[1]
assert(parent.children_total == 3 and parent.children_open == 3, "create child progress wrong")
local child_done = Todos.merge_payload(with_child, "update", {
    id = "c1", title = "First", parent_id = "p", position = 0, done = true, revision = 2,
})
parent = child_done.items[1]
assert(parent.children_open == 2 and parent.children_done == 1, "child done progress wrong")
local child_deleted = Todos.merge_payload(child_done, "delete", nil, "c2")
parent = child_deleted.items[1]
assert(parent.children_total == 2 and parent.children_open == 1 and parent.children_done == 1,
    "delete child progress wrong")
local child_moved = Todos.merge_payload(child_deleted, "move", {
    id = "c1", title = "First", parent_id = nil, position = 0, done = true, revision = 3,
})
parent = child_moved.items[1]
assert(parent.children_total == 1 and parent.children_open == 1 and parent.children_done == 0,
    "move child progress wrong")
local moved_root
for _, item in ipairs(child_moved.items) do
    if item.id == "c1" then moved_root = item break end
end
assert(moved_root and moved_root.parent_id == nil, "moved child must become a root")

-- A move response contains only the moved task; the client must reindex the
-- old/new sibling groups locally so the order changes before the refresh.
local reorder = {
    filter = { status = "all", sort = "position" },
    counts = { open = 3, done = 0, total = 3 }, tags = {},
    items = {
        { id = "p", title = "Parent", parent_id = nil, position = 0, done = false, revision = 1 },
        { id = "c1", title = "One", parent_id = "p", position = 0, done = false, revision = 1 },
        { id = "c2", title = "Two", parent_id = "p", position = 1, done = false, revision = 1 },
    },
}
local moved_down = Todos.merge_payload(reorder, "move", {
    id = "c1", title = "One", parent_id = "p", position = 1, done = false, revision = 2,
})
local positions = {}
for _, item in ipairs(moved_down.items) do positions[item.id] = item.position end
assert(positions.c2 == 0 and positions.c1 == 1,
    "moving down must reindex both children locally")
local moved_root = Todos.merge_payload(moved_down, "move", {
    id = "c1", title = "One", parent_id = nil, position = 0, done = false, revision = 3,
})
positions = {}
for _, item in ipairs(moved_root.items) do positions[item.id] = item.position end
assert(positions.c1 == 0 and positions.p == 1 and positions.c2 == 0,
    "moving to root must reindex the old and new sibling groups")
local with_third = Todos.merge_payload(reorder, "create", {
    id = "c3", title = "Three", parent_id = "p", position = 2, done = false, revision = 1,
})
positions = {}
for _, item in ipairs(with_third.items) do positions[item.id] = item.position end
assert(positions.c1 == 0 and positions.c2 == 1 and positions.c3 == 2,
    "create must keep sibling positions contiguous")
local after_delete = Todos.merge_payload(with_third, "delete", nil, "c1")
positions = {}
for _, item in ipairs(after_delete.items) do positions[item.id] = item.position end
assert(positions.c2 == 0 and positions.c3 == 1,
    "delete must keep the remaining sibling positions contiguous")

print("OK todos client smoke: /todos JSON, due dates/filters, per-tag markdown URL, CRUD, details, tags, local merge, bearer, validation, hierarchy/move/progress/reindex")
