-- SPDX-License-Identifier: MIT
-- Smoke test: hnmd /shopping client (Lua 5.1).
-- Contract 1.9.0 is JSON-only: no /shopping.md, /shopping/tags/{tag}.md or
-- /shopping/top request may ever be built.
local PLUGIN = (arg and arg[1] or ".") .. "/"

package.preload["lib/logger"] = function()
    return { info = function() end, warn = function() end, err = function() end }
end

local JSON_NULL = setmetatable({}, { __tostring = function() return "null" end })
package.preload["rapidjson"] = function()
    return {
        null = JSON_NULL,
        encode = function() return "{}" end,
        decode = function() return {} end,
    }
end

local calls = {}
local plans = {}
package.preload["lib/http"] = function()
    local function respond(kind, url, opts)
        calls[#calls + 1] = { kind = kind, url = url, opts = opts }
        local res = table.remove(plans, 1)
        if type(res) == "function" then return res(url, opts) end
        return res or { ok = true, status = 200, json = {} }
    end
    return {
        get_json = function(url, opts) return respond("GET", url, opts) end,
        request_json = function(url, opts) return respond("WRITE", url, opts) end,
        request = function(url, opts) return respond("WRITE", url, opts) end,
    }
end

local Hnmd = dofile(PLUGIN .. "lib/hnmd.lua")
local Shopping = dofile(PLUGIN .. "lib/shopping.lua")

local values = {
    hnmd_base_url = "https://hnmd.miguehm.com/v1",
    hnmd_api_key = "key-1234567890",
    http_timeout_s = 6,
    http_max_bytes = 262144,
    shopping_timezone = "Europe/Madrid",
    shopping_due_soon_days = 5,
}
local config = { get = function(_, key) return values[key] end }

local function last_call()
    return calls[#calls]
end
local function reset()
    calls, plans = {}, {}
end
local function enqueue(res)
    plans[#plans + 1] = res
end

local function index_page(extra)
    local page = {
        schema_version = 1,
        generated_at = "2026-11-28T10:00:00Z",
        filter = { tag = nil, status = "all", due_days = 5 },
        counts = { open = 2, purchased = 1, total = 3, due_soon = 1, overdue = 0 },
        totals = { currency = "MXN", open_minor = 240, purchased_minor = 110,
                   total_minor = 350, unpriced_open = 1 },
        tags = {
            { tag = "frescos", open = 1, purchased = 1, total = 2, due_soon = 1, overdue = 0 },
        },
        offset = 0, limit = 500, returned_count = 2, truncated = false,
        has_more = false, next_offset = nil,
        items = {
            { id = "a1b2c3d4e5f6a7b8", title = "Patatas", tags = { "frescos", "BAD TAG" },
              details = "Las de bolsa", due_date = "2026-11-30", quantity = 2, unit = "kg",
              price_minor = 240, currency = "MXN", purchased = false,
              created_at = "2026-11-28T09:00:00Z", updated_at = "2026-11-28T09:00:00Z",
              purchased_at = nil, revision = 1 },
        },
    }
    for key, value in pairs(extra or {}) do page[key] = value end
    return { ok = true, status = 200, json = page }
end

-- -- Index: URL, normalization, conditional read and pagination ---------------

reset()
enqueue(index_page())
local res = Shopping.fetch_index(config, { status = "all", due_days = 5 })
assert(res.ok and res.payload, "shopping index failed")
assert(last_call().url == "https://hnmd.miguehm.com/v1/shopping?status=all&limit=500&offset=0"
    .. "&due_days=5&tz=Europe%2FMadrid", "shopping index URL wrong: " .. tostring(last_call().url))
assert(last_call().kind == "GET" and last_call().opts.bearer_token == values.hnmd_api_key,
    "shopping index must be a bearer GET")
assert(res.payload.totals.currency == "MXN" and res.payload.totals.open_minor == 240
    and res.payload.totals.total_minor == 350, "totals normalization failed")
assert(res.payload.currency_mode == "server",
    "the payload must mark its currency as server-owned")

-- An index without a usable currency is rejected instead of guessing a symbol.
reset()
local no_currency = index_page()
no_currency.json.totals.currency = nil
enqueue(no_currency)
local missing_currency = Shopping.fetch_index(config, { status = "all" })
assert(not missing_currency.ok and missing_currency.error == "missing_currency",
    "a missing currency must be a parse error")
assert(res.payload.counts.purchased == 1 and res.payload.counts.due_soon == 1,
    "counts normalization failed")
assert(#res.payload.tags == 1 and res.payload.tags[1].tag == "frescos", "tag counters lost")
local item = res.payload.items[1]
assert(item.quantity == 2 and item.unit == "kg" and item.price_minor == 240,
    "quantity/unit/price normalization failed")
assert(#item.tags == 1 and item.tags[1] == "frescos", "invalid tags must be dropped")
assert(item.due_date == "2026-11-30" and item.purchased == false and item.revision == 1,
    "item fields lost")
local no_item_currency = index_page()
no_item_currency.json.items[1].currency = nil
reset()
enqueue(no_item_currency)
local inherited = Shopping.fetch_index(config, { status = "all" })
assert(inherited.payload.items[1].currency == nil,
    "a missing item currency must stay nil so the server total is used")

-- A 304 keeps the cached payload and only refreshes its age.
reset()
enqueue({ ok = true, status = 304, not_modified = true, headers = { etag = 'W/"abc"' } })
local not_modified = Shopping.fetch_index(config, { status = "all", etag = 'W/"abc"' })
assert(not_modified.ok and not_modified.not_modified == true, "304 must be reported")
assert(last_call().opts.if_none_match == 'W/"abc"', "If-None-Match must be sent")

-- Pagination follows next_offset, dedupes ids and keeps the global counters.
reset()
local page1 = index_page()
page1.json.has_more = true
page1.json.next_offset = 2
page1.json.truncated = true
local page2 = index_page()
page2.json.offset = 2
page2.json.items = {
    page1.json.items[1],
    { id = "b2", title = "Pilas", tags = {}, quantity = 1, price_minor = nil,
      purchased = false, revision = 1 },
}
enqueue(page1)
enqueue(page2)
local paged = Shopping.fetch_index(config, { status = "all" })
assert(paged.ok and #paged.payload.items == 2, "pagination must dedupe by id")
assert(paged.payload.returned_count == 2 and paged.payload.partial == false,
    "pagination counters wrong")
assert(paged.payload.truncated == true, "byte trim must be reported")
assert(calls[2].url:find("offset=2", 1, true), "next_offset must drive the second page")

-- Three pages is the cap: more pages are reported as partial.
reset()
for page = 1, 3 do
    local res_page = index_page()
    res_page.json.has_more = true
    res_page.json.next_offset = page * 2
    res_page.json.items = { { id = "id" .. tostring(page), title = "Item " .. tostring(page),
        tags = {}, quantity = 1, purchased = false, revision = 1 } }
    enqueue(res_page)
end
local capped = Shopping.fetch_index(config, { status = "all" })
assert(capped.ok and capped.payload.partial == true and #calls == 3,
    "pagination must be capped and reported as partial")

-- -- Writes -------------------------------------------------------------------

reset()
enqueue({ ok = true, status = 201, json = {
    id = "c1", title = "Leche entera", tags = { "frescos" }, quantity = 2, unit = "l",
    price_minor = 240, currency = "MXN", purchased = false, revision = 1 } })
local created = Shopping.create(config, {
    text = "Leche entera #frescos", quantity = 2, unit = "l", price_minor = "2,40",
    details = "Entera", due_date = "2026-12-01",
})
assert(created.ok and created.existed == false and created.item.id == "c1", "create failed")
local body = last_call().opts.json_body
assert(last_call().opts.method == "POST" and last_call().url:find("/shopping/items", 1, true),
    "create must POST /shopping/items")
assert(type(body.id) == "string" and #body.id == 16 and body.id:match("^[A-Za-z0-9_%-]+$"),
    "create must send a client id for idempotency")
assert(body.quantity == 2 and body.unit == "l" and body.price_minor == 240,
    "create body wrong")
assert(body.currency == nil,
    "currency is read-only: create must not send it (additionalProperties: false)")
assert(body.price_minor == math.floor(body.price_minor),
    "price_minor must be an integer number of cents")
assert(body.details == "Entera" and body.due_date == "2026-12-01", "create lost details/due")
assert(last_call().opts.json_options.empty_table_as_array == true,
    "write bodies must encode empty tables as arrays")

reset()
enqueue({ ok = true, status = 200, json = { id = "c1", title = "Leche", tags = {},
    quantity = 1, purchased = false, revision = 4 } })
local existed = Shopping.create(config, { text = "Leche" })
assert(existed.existed == true, "200 on create must be reported as idempotent")

-- Validation never reaches the network.
reset()
local invalid = {
    { { text = "   " }, "invalid_text" },
    { { text = "X", quantity = 0 }, "invalid_quantity" },
    { { text = "X", quantity = 1.2345 }, "invalid_quantity" },
    { { text = "X", unit = "KG" }, "invalid_unit" },
    { { text = "X", price_minor = "1.234" }, "invalid_price" },
    { { text = "X", tags = { "ok", "BAD TAG" } }, "invalid_tags" },
}
for _, case in ipairs(invalid) do
    local bad = Shopping.create(config, case[1])
    assert(not bad.ok and bad.error_kind == case[2],
        "expected " .. case[2] .. ", got " .. tostring(bad.error_kind))
end
assert(#calls == 0, "invalid fields must not hit the network")

-- Update sends If-Match, clears values with null/"" and rejects empty patches.
reset()
enqueue({ ok = true, status = 200, json = { id = "a1", title = "Patatas", tags = {},
    quantity = 3, purchased = true, revision = 5 } })
local updated = Shopping.update(config, "a1", {
    quantity = 3, price_minor = "", unit = "", due_date = "", tags = {}, purchased = true,
}, { revision = 4 })
assert(updated.ok and updated.item.revision == 5, "update failed")
assert(last_call().opts.method == "PATCH" and last_call().opts.if_match == '"4"',
    "update must send If-Match with the stored revision")
assert(last_call().opts.json_body.price_minor == JSON_NULL,
    "clearing the price must send JSON null")
assert(last_call().opts.json_body.currency == nil,
    "currency is read-only: update must not send it")
assert(last_call().opts.json_body.unit == "" and last_call().opts.json_body.due_date == "",
    "unit/due_date must be cleared with empty strings")
assert(type(last_call().opts.json_body.tags) == "table"
    and #last_call().opts.json_body.tags == 0, "tags must be replaceable with []")

reset()
local empty = Shopping.update(config, "a1", {}, { revision = 1 })
assert(not empty.ok and empty.error == "empty_patch", "empty patches must be rejected")
local no_revision = Shopping.update(config, "a1", { quantity = 2 }, {})
assert(not no_revision.ok and no_revision.error_kind == "missing_revision",
    "PATCH without a revision must fail locally")
local no_del = Shopping.delete_item(config, "a1", {})
assert(not no_del.ok and no_del.error_kind == "missing_revision",
    "DELETE without a revision must fail locally")
enqueue({ ok = true, status = 204, body = "" })
local deleted = Shopping.delete_item(config, "a1", { revision = 7 })
assert(deleted.ok, "delete failed")
assert(last_call().opts.method == "DELETE" and last_call().opts.if_match == '"7"',
    "delete must send If-Match")

-- Bulk create and bulk checkout chunk to the contract limits.
reset()
local too_many = {}
for i = 1, 101 do too_many[i] = { text = "Item " .. tostring(i) } end
local batch = Shopping.bulk_create(config, too_many)
assert(not batch.ok and batch.error == "invalid_batch", "101 items must be rejected locally")
assert(#calls == 0, "an oversized batch must not hit the network")
enqueue({ ok = true, status = 200, json = {
    created_count = 2, existing_count = 0,
    items = { { id = "x1", title = "Leche", tags = {}, quantity = 1, purchased = false, revision = 1 },
              { id = "x2", title = "Pan", tags = {}, quantity = 1, purchased = false, revision = 1 } },
} })
local bulk = Shopping.bulk_create(config, {
    { text = "Leche", price_minor = "24.00" },
    { text = "Pan #pan", price_minor = 899 },
})
assert(bulk.ok and bulk.created_count == 2 and #bulk.items == 2, "bulk create failed")
assert(last_call().opts.method == "POST" and last_call().url:find("/shopping/items/bulk", 1, true),
    "bulk create must POST /shopping/items/bulk")
for _, entry in ipairs(last_call().opts.json_body.items) do
    assert(entry.currency == nil, "bulk create must not send currency")
    if entry.price_minor ~= nil then
        assert(entry.price_minor == math.floor(entry.price_minor),
            "bulk price_minor must be an integer")
    end
end
assert(last_call().opts.json_body.items[1].price_minor == 2400
    and last_call().opts.json_body.items[2].price_minor == 899,
    "prices must be sent as integer cents")

reset()
local ids = {}
for i = 1, 450 do ids[i] = "id" .. tostring(i) end
for batch_index = 1, 3 do
    enqueue({ ok = true, status = 200, json = {
        updated = {}, unchanged = {}, not_found = { "id" .. tostring(batch_index) } } })
end
local checkout = Shopping.checkout(config, ids, true)
assert(checkout.ok and #calls == 3, "checkout must chunk in batches of 200")
assert(#calls[1].opts.json_body.ids == 200 and #calls[2].opts.json_body.ids == 200
    and #calls[3].opts.json_body.ids == 50, "checkout chunk sizes wrong")
assert(calls[1].opts.if_match == nil, "bulk checkout must not send If-Match")
assert(calls[1].opts.json_body.purchased == true, "checkout must mark purchased")
assert(#checkout.result.not_found == 3, "checkout must aggregate the batch results")

reset()
enqueue({ ok = true, status = 200, json = { deleted_count = 2 } })
local cleared = Shopping.clear_purchased(config)
assert(cleared.ok and cleared.deleted_count == 2, "clear purchased failed")
assert(last_call().url == "https://hnmd.miguehm.com/v1/shopping/purchased"
    and last_call().opts.method == "DELETE" and last_call().opts.if_match == nil,
    "clear purchased must DELETE /shopping/purchased without If-Match")
reset()
enqueue({ ok = true, status = 200, json = { deleted_count = 1 } })
Shopping.clear_purchased(config, "2026-11-01")
assert(last_call().url:find("before=2026-11-01", 1, true), "clear purchased must accept before")

-- -- Local merge ---------------------------------------------------------------

local function payload()
    return {
        schema_version = 1,
        generated_at = "2026-11-28T10:00:00Z",
        filter = { status = "all" },
        counts = { open = 2, purchased = 1, total = 3, due_soon = 1, overdue = 0 },
        totals = { currency = "MXN", open_minor = 240, purchased_minor = 110,
                   total_minor = 350, unpriced_open = 1 },
        tags = {
            { tag = "frescos", open = 1, purchased = 1, total = 2, due_soon = 1, overdue = 0 },
        },
        offset = 0, limit = 500, has_more = false, returned_count = 3, truncated = false,
        items = {
            { id = "a", title = "Patatas", tags = { "frescos" }, quantity = 2, unit = "kg",
              price_minor = 240, purchased = false, due_date = "2026-11-30", revision = 1 },
            { id = "b", title = "Pilas", tags = {}, quantity = 1, purchased = false, revision = 2 },
            { id = "c", title = "Tomate", tags = { "frescos" }, quantity = 1, price_minor = 110,
              purchased = true, purchased_at = "2026-11-27T10:00:00Z", revision = 3 },
        },
    }
end

local toggled = Shopping.merge_payload(payload(), {
    kind = "toggle", id = "a", purchased = true,
})
assert(toggled.counts.open == 1 and toggled.counts.purchased == 2, "toggle counts wrong")
assert(toggled.totals.open_minor == 0 and toggled.totals.purchased_minor == 350,
    "toggle totals wrong")
assert(toggled.totals.total_minor == 350 and toggled.totals.unpriced_open == 1,
    "toggle changed other totals")
assert(toggled.counts.due_soon == 1, "server due counters must be preserved")
assert(toggled.items[1].id == "b", "pending items must sort first")
assert(toggled.items[2].id == "a" and toggled.items[3].id == "c",
    "purchased items must sort by purchased_at descending")
assert(toggled.items[2].purchased_at and toggled.items[2].purchased_at ~= "",
    "a local toggle must keep a purchase timestamp for the row")
local tag = toggled.tags[1]
assert(tag.tag == "frescos" and tag.open == 0 and tag.purchased == 2,
    "tag counters must follow the toggle")

local created = Shopping.merge_payload(payload(), {
    kind = "create",
    item = { id = "d", title = "Pan", tags = { "pan" }, quantity = 1, price_minor = 200,
             purchased = false, revision = 1 },
})
assert(created.counts.open == 3 and created.counts.total == 4, "create counts wrong")
assert(created.totals.open_minor == 440 and created.totals.unpriced_open == 1,
    "create totals wrong")
local pan = nil
for _, entry in ipairs(created.tags) do if entry.tag == "pan" then pan = entry end end
assert(pan and pan.open == 1, "new aisle counter missing")

local idempotent = Shopping.merge_payload(created, {
    kind = "create",
    item = { id = "d", title = "Pan", tags = { "pan" }, quantity = 1, price_minor = 200,
             purchased = false, revision = 1 },
})
assert(idempotent.counts.open == created.counts.open, "idempotent create must not double count")

local removed = Shopping.merge_payload(payload(), { kind = "delete", id = "c" })
assert(removed.counts.purchased == 0 and removed.counts.total == 2, "delete counts wrong")
assert(removed.totals.purchased_minor == 0 and removed.totals.total_minor == 240,
    "delete totals wrong")

local checked = Shopping.merge_payload(payload(), {
    kind = "checkout", purchased = true, updated = { "a", "b" },
})
assert(checked.counts.open == 0 and checked.counts.purchased == 3, "checkout counts wrong")
assert(checked.totals.open_minor == 0 and checked.totals.purchased_minor == 350,
    "checkout totals wrong")
assert(checked.totals.unpriced_open == 0, "checked-out unpriced items must leave the counter")

local cleared_local = Shopping.merge_payload(payload(), { kind = "clear" })
assert(cleared_local.counts.purchased == 0 and cleared_local.counts.total == 2,
    "clear counts wrong")
assert(#cleared_local.items == 2 and cleared_local.totals.purchased_minor == 0,
    "clear must remove bought items only")

-- -- Formatting helpers --------------------------------------------------------

assert(Shopping.format_quantity(2, "kg") == "2 kg", "quantity formatting wrong")
assert(Shopping.format_quantity(1.5, nil) == "1.5", "decimal quantity formatting wrong")
assert(Shopping.parse_price("2,40") == 240 and Shopping.parse_price("2.4") == 240,
    "price parsing wrong")
assert(Shopping.parse_price("") == nil, "empty price must mean no price")
assert(select(2, Shopping.parse_price("1.234")) == "invalid_price", "3 decimals must be rejected")
assert(Shopping.parse_quantity("2,5") == 2.5, "comma quantity must parse")
assert(Shopping.valid_due_date("2026-02-29") == false, "impossible dates must be rejected")
assert(Shopping.valid_due_date("2028-02-29") == true, "leap days must be accepted")

-- No retired shopping route may ever be requested.
for _, call in ipairs(calls) do
    assert(not call.url:find("shopping.md", 1, true)
        and not call.url:find("shopping/top", 1, true)
        and not call.url:find("shopping-tag-", 1, true),
        "removed shopping route requested: " .. tostring(call.url))
end

print("OK shopping client smoke: index=" .. tostring(3) .. " pages, 304, CRUD, bulk, merge")
