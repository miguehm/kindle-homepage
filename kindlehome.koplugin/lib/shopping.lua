-- SPDX-License-Identifier: MIT
-- hnmd /shopping client (contract 1.9.0, JSON only).
--
-- The backend retired /shopping.md, /shopping/tags/{tag}.md and /shopping/top
-- in 1.9.0: the list is rendered from the JSON index. Everything here assumes
-- that contract; the JSON fields themselves are unchanged from 1.8.0, so the
-- same client also works against an 1.8.0 server.
local Http = require("lib/http")
local Hnmd = require("lib/hnmd")
local Id = require("lib/id")
local Logger = require("lib/logger")
local rapidjson = require("rapidjson")

local Shopping = {}

Shopping.API_VERSION = 1

local ID_PATTERN = "^[A-Za-z0-9_%-]+$"
local TAG_PATTERN = "^[a-z0-9][a-z0-9_%-]*$"
local UNIT_PATTERN = "^[a-z0-9]+$"
local DUE_PATTERN = "^(%d%d%d%d)%-(%d%d)%-(%d%d)$"
local DEFAULT_PAGE_LIMIT = 500
local MAX_PAGES = 3
local MAX_QUANTITY = 9999
local MIN_QUANTITY = 0.001
local MAX_PRICE_MINOR = 100000000
local MAX_DETAILS_BYTES = 1000
local MAX_TAGS = 10
local MAX_UNIT_LEN = 16
local MAX_BULK_UPDATE = 200
local MAX_BULK_CREATE = 100

-- Clearing `price_minor` needs an explicit JSON null (`0` is a valid price).
local JSON_NULL = rapidjson.null

local function to_str(v)
    if v == nil then return nil end
    return tostring(v)
end

local function to_num(v)
    local n = tonumber(v)
    if type(n) ~= "number" or n ~= n then return nil end
    return n
end

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$") or ""
end

local function clamp_count(value)
    local n = math.floor(tonumber(value) or 0)
    if n < 0 then return 0 end
    return n
end

local function valid_id(id)
    return type(id) == "string" and id ~= "" and #id <= 64 and id:match(ID_PATTERN) ~= nil
end

local function valid_tag(tag)
    return type(tag) == "string" and #tag >= 1 and #tag <= 32 and tag:match(TAG_PATTERN) ~= nil
end

-- The server owns the currency (`MXN` since 1.9.0, no conversion of stored
-- price_minor). Clients only read it from responses and never send it.
local function valid_currency(value)
    return type(value) == "string" and value:match("^[A-Z][A-Z][A-Z]$") ~= nil
end

-- Deadlines are canonical YYYY-MM-DD strings. os.time/os.date only reject
-- impossible calendar dates; both exist in Lua 5.1/LuaJIT.
local function normalize_due_date(value)
    if value == nil then return nil end
    local text = tostring(value)
    if text == "" then return nil end
    local year, month, day = text:match(DUE_PATTERN)
    if not year then return nil, "invalid_due_date" end
    local y, m, d = tonumber(year), tonumber(month), tonumber(day)
    if not y or not m or not d or m < 1 or m > 12 or d < 1 or d > 31 then
        return nil, "invalid_due_date"
    end
    local ok, stamp = pcall(os.time, { year = y, month = m, day = d, hour = 12, min = 0, sec = 0 })
    if not ok or not stamp then return nil, "invalid_due_date" end
    local ok_date, parts = pcall(os.date, "!*t", stamp)
    if not ok_date or type(parts) ~= "table" then return nil, "invalid_due_date" end
    if parts.year ~= y or parts.month ~= m or parts.day ~= d then
        return nil, "invalid_due_date"
    end
    return text
end

function Shopping.valid_due_date(value)
    if value == nil or value == "" then return true end
    local _, err = normalize_due_date(value)
    return err == nil
end

local function valid_quantity(value)
    local n = to_num(value)
    if not n or n < MIN_QUANTITY or n > MAX_QUANTITY then return false end
    local scaled = n * 1000
    return math.abs(scaled - math.floor(scaled + 0.5)) < 0.000001
end

-- "2" | "2,5" | "2.5" -> number; "" -> nil (not provided); invalid -> nil,err
function Shopping.parse_quantity(value)
    if value == nil then return nil end
    if type(value) == "number" then
        if not valid_quantity(value) then return nil, "invalid_quantity" end
        return value
    end
    local text = trim(value)
    if text == "" then return nil end
    local n = tonumber((text:gsub(",", ".")))
    if not n or not valid_quantity(n) then return nil, "invalid_quantity" end
    return n
end

function Shopping.valid_unit(value)
    if value == nil or value == "" then return true end
    local text = tostring(value)
    return #text <= MAX_UNIT_LEN and text:match(UNIT_PATTERN) ~= nil
end

-- "2,40" | "2.40" | "2" -> 240 | 240 | 200 ; "" -> nil ; invalid -> nil,err
function Shopping.parse_price(value)
    if value == nil then return nil end
    if type(value) == "number" then
        local minor = math.floor(value + 0.5)
        if minor < 0 or minor > MAX_PRICE_MINOR then return nil, "invalid_price" end
        return minor
    end
    local text = trim(value):gsub("%s", ""):gsub(",", ".")
    if text == "" then return nil end
    text = text:gsub("€", ""):gsub("%$", ""):gsub("£", "")
    local whole, frac = text:match("^(%d+)%.?(%d*)$")
    if not whole or #frac > 2 then return nil, "invalid_price" end
    frac = (frac .. "00"):sub(1, 2)
    local minor = tonumber(whole) * 100 + tonumber(frac)
    if not minor or minor > MAX_PRICE_MINOR then return nil, "invalid_price" end
    return minor
end

-- "2 kg" -> "2 kg"; 2 with no unit -> "2"; 1.5 -> "1.5"
function Shopping.format_quantity(quantity, unit)
    local n = to_num(quantity) or 1
    local text = string.format("%.3f", n):gsub("0+$", ""):gsub("%.$", "")
    if text == "" then text = "0" end
    if type(unit) == "string" and unit ~= "" then
        return text .. " " .. unit
    end
    return text
end

local function urlencode(value)
    value = tostring(value or "")
    return (value:gsub("([^%w%-_~%.])", function(c)
        return string.format("%%%02X", string.byte(c))
    end))
end

local function normalized_tags(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    for _, value in ipairs(raw) do
        local tag = to_str(value)
        if valid_tag(tag) then
            local seen = false
            for _, existing in ipairs(out) do
                if existing == tag then seen = true break end
            end
            if not seen and #out < MAX_TAGS then table.insert(out, tag) end
        end
    end
    return out
end

local function normalize_unit(raw)
    local unit = to_str(raw)
    if not unit or unit == "" then return nil end
    if not Shopping.valid_unit(unit) then return nil end
    return unit
end

local function normalize_item(raw)
    if type(raw) ~= "table" then return nil end
    local id = to_str(raw.id)
    if not valid_id(id) then return nil end
    local title = to_str(raw.title)
    if not title or title == "" then return nil end
    local quantity = to_num(raw.quantity) or 1
    if quantity < MIN_QUANTITY then quantity = MIN_QUANTITY end
    if quantity > MAX_QUANTITY then quantity = MAX_QUANTITY end
    local price = to_num(raw.price_minor)
    if price then
        price = math.floor(price + 0.5)
        if price < 0 or price > MAX_PRICE_MINOR then price = nil end
    end
    local due = normalize_due_date(raw.due_date)
    local currency = to_str(raw.currency)
    if not valid_currency(currency) then currency = nil end
    return {
        id = id,
        title = title,
        tags = normalized_tags(raw.tags),
        details = to_str(raw.details) or "",
        due_date = due,
        quantity = quantity,
        unit = normalize_unit(raw.unit),
        price_minor = price,
        currency = currency,
        purchased = raw.purchased and true or false,
        created_at = to_str(raw.created_at),
        updated_at = to_str(raw.updated_at),
        purchased_at = to_str(raw.purchased_at),
        revision = math.floor(to_num(raw.revision) or 0),
    }
end

local function normalize_counts(raw)
    raw = type(raw) == "table" and raw or {}
    return {
        open = clamp_count(raw.open),
        purchased = clamp_count(raw.purchased),
        total = clamp_count(raw.total),
        due_soon = clamp_count(raw.due_soon),
        overdue = clamp_count(raw.overdue),
    }
end

local function normalize_totals(raw)
    raw = type(raw) == "table" and raw or {}
    local currency = to_str(raw.currency)
    if not valid_currency(currency) then currency = nil end
    return {
        currency = currency,
        open_minor = clamp_count(raw.open_minor),
        purchased_minor = clamp_count(raw.purchased_minor),
        total_minor = clamp_count(raw.total_minor),
        unpriced_open = clamp_count(raw.unpriced_open),
    }
end

local function normalize_tag_counts(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    for _, entry in ipairs(raw) do
        if type(entry) == "table" then
            local tag = to_str(entry.tag)
            if valid_tag(tag) then
                table.insert(out, {
                    tag = tag,
                    open = clamp_count(entry.open),
                    purchased = clamp_count(entry.purchased),
                    total = clamp_count(entry.total),
                    due_soon = clamp_count(entry.due_soon),
                    overdue = clamp_count(entry.overdue),
                })
            end
        end
    end
    return out
end

-- Parse the free-form Tags field: space or comma separated, optional '#'.
function Shopping.parse_tags(input)
    local out = {}
    if input == nil then return out, nil end
    for part in tostring(input):gmatch("[^%s,]+") do
        local tag = part:match("^#+(.+)$") or part
        tag = tag:lower()
        if not valid_tag(tag) then return nil, "invalid_tags" end
        local seen = false
        for _, existing in ipairs(out) do
            if existing == tag then seen = true break end
        end
        if not seen then
            if #out >= MAX_TAGS then return nil, "invalid_tags" end
            table.insert(out, tag)
        end
    end
    return out, nil
end

-- Contract order: pending items by primary tag, then due date ascending (no
-- date last), then title/creation; purchased items last by purchased_at desc.
local function primary_tag(item)
    return (item.tags and item.tags[1]) or ""
end

local function sort_items(a, b)
    if a.purchased ~= b.purchased then return not a.purchased end
    if not a.purchased then
        local ta, tb = primary_tag(a), primary_tag(b)
        if ta ~= tb then
            if ta == "" then return false end
            if tb == "" then return true end
            return ta < tb
        end
        local da, db = a.due_date, b.due_date
        if (da ~= nil) ~= (db ~= nil) then return da ~= nil end
        if da and db and da ~= db then return da < db end
        local na, nb = a.title:lower(), b.title:lower()
        if na ~= nb then return na < nb end
        local ca, cb = a.created_at or "", b.created_at or ""
        if ca ~= cb then return ca < cb end
        return tostring(a.id) < tostring(b.id)
    end
    local pa, pb = a.purchased_at or "", b.purchased_at or ""
    if pa ~= pb then return pa > pb end
    return tostring(a.id) < tostring(b.id)
end

local function request_opts(config, opts)
    opts = opts or {}
    local api_key = config and config:get("hnmd_api_key") or ""
    return {
        timeout_s = opts.timeout_s or (config and config:get("http_timeout_s")) or 10,
        max_bytes = opts.max_bytes or (config and config:get("http_max_bytes")) or 262144,
        retries = 1,
        bearer_token = (type(api_key) == "string" and api_key ~= "") and api_key or nil,
        accept = "application/json",
        if_none_match = opts.if_none_match,
    }
end

local FIELD_ERRORS = {
    text = "invalid_text",
    tags = "invalid_tags",
    details = "invalid_details",
    due_date = "invalid_due_date",
    quantity = "invalid_quantity",
    unit = "invalid_unit",
    price_minor = "invalid_price",
    tz = "invalid_timezone",
    due_days = "invalid_due_days",
    limit = "invalid_limit",
    offset = "invalid_offset",
    id = "invalid_item_id",
}

local function classify_write_error(res)
    if res.ok then return res end
    local code = res.error_code or ""
    if code == "precondition_required" or code == "revision_conflict"
            or code == "forbidden" then
        res.error_kind = code
    elseif res.status == 403 then
        res.error_kind = "forbidden"
    elseif code == "invalid_request" or res.status == 400 then
        -- `items[3].text` -> `text` so the UI can map the field.
        local field = res.error_field and tostring(res.error_field):match("([%w_]+)$") or nil
        res.error_kind = (field and FIELD_ERRORS[field])
            or (res.error_field and "invalid_field")
            or "invalid_text"
    end
    return res
end

local function write_opts(config, opts, method, payload)
    local merged = request_opts(config, opts)
    merged.method = method
    if method == "POST" or method == "PATCH" then
        merged.json_body = payload
        -- rapidjson encodes an empty Lua table as {}; the API needs [] for
        -- tag lists and id batches.
        merged.json_options = { empty_table_as_array = true }
        merged.retries = method == "POST" and 0 or 1
    else
        merged.body = ""
    end
    return merged
end

local function if_match_for(opts)
    opts = type(opts) == "table" and opts or {}
    if opts.if_match ~= nil and opts.if_match ~= "" then
        return tostring(opts.if_match)
    end
    local revision = tonumber(opts.revision)
    if revision then
        return string.format('"%d"', math.floor(revision))
    end
    return nil
end

-- Shopping timezones are validated syntactically; the server answers 400
-- `field: tz` for a name it does not know.
local function timezone_of(config)
    local tz = to_str(config and config:get("shopping_timezone")) or ""
    if #tz > 64 or not tz:match("^[%w%+%-_/]+$")
            or tz:sub(1, 1) == "/" or tz:sub(-1) == "/" or tz:find("//", 1, true) then
        return ""
    end
    return tz
end

function Shopping.fetch_index(config, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    local status = "all"
    if opts.status == "open" or opts.status == "purchased" or opts.status == "all"
            or opts.status == "due_soon" or opts.status == "overdue" then
        status = opts.status
    end
    local tag = to_str(opts.tag)
    local due_days = tonumber(opts.due_days)
    local tz = timezone_of(config)

    -- hnmd paginates /shopping (limit <= 500). Follow next_offset with a hard
    -- page cap: the store is limited to 1000 items, so three pages normally
    -- hold the whole list and the local `untagged` count stays exact.
    local max_pages = tonumber(opts.max_pages) or MAX_PAGES
    if max_pages < 1 then max_pages = 1 end
    if max_pages > 10 then max_pages = 10 end
    local items, seen, first = {}, {}, nil
    local offset, pages = 0, 0
    local has_more, next_offset, byte_trimmed, partial = false, nil, false, false
    local etag = nil

    while true do
        local url = base .. "/shopping?status=" .. urlencode(status)
            .. "&limit=" .. tostring(DEFAULT_PAGE_LIMIT)
            .. "&offset=" .. tostring(offset)
        if tag and tag ~= "" then url = url .. "&tag=" .. urlencode(tag) end
        if due_days then url = url .. "&due_days=" .. tostring(due_days) end
        if tz ~= "" then url = url .. "&tz=" .. urlencode(tz) end

        local page_opts = request_opts(config, opts)
        if pages == 0 then page_opts.if_none_match = opts.etag end
        local res = Http.get_json(url, page_opts)
        if not res.ok then
            if pages == 0 then
                Logger.warn("shopping", "index_failed", { kind = res.error_kind, status = res.status })
                return res
            end
            Logger.warn("shopping", "page_failed", { kind = res.error_kind, page = pages })
            partial = true
            break
        end
        if res.not_modified then
            Logger.info("shopping", "index_not_modified")
            return { ok = true, status = 304, not_modified = true,
                     etag = opts.etag, fetched_at = os.time() }
        end

        if pages == 0 and res.headers then
            etag = res.headers["etag"] or res.headers["ETag"]
        end
        local data = res.json
        if type(data) ~= "table" then
            return { ok = false, error_kind = "parse", error = "invalid_response" }
        end
        if pages == 0 then
            first = data
            if to_num(data.schema_version) ~= Shopping.API_VERSION then
                return { ok = false, error_kind = "parse", error = "unsupported_schema" }
            end
            if type(data.items) ~= "table" or type(data.counts) ~= "table"
                    or type(data.totals) ~= "table" then
                return { ok = false, error_kind = "parse", error = "missing_fields" }
            end
            if not valid_currency(to_str(data.totals.currency)) then
                return { ok = false, error_kind = "parse", error = "missing_currency" }
            end
        elseif type(data.items) ~= "table" then
            partial = true
            break
        end

        for _, raw in ipairs(data.items) do
            local item = normalize_item(raw)
            if item and not seen[item.id] then
                seen[item.id] = true
                table.insert(items, item)
            end
        end

        has_more = data.has_more and true or false
        next_offset = tonumber(data.next_offset)
        byte_trimmed = byte_trimmed or (data.truncated and true or false)
        pages = pages + 1

        if not has_more then break end
        if not next_offset or next_offset <= offset then
            partial = true
            break
        end
        if pages >= max_pages then
            partial = true
            break
        end
        offset = next_offset
    end

    local data = first
    local filter = type(data.filter) == "table" and data.filter or {}
    local payload = {
        schema_version = Shopping.API_VERSION,
        currency_mode = "server",
        generated_at = to_str(data.generated_at),
        filter = {
            tag = to_str(filter.tag),
            status = to_str(filter.status) or status,
            due_days = tonumber(filter.due_days),
        },
        counts = normalize_counts(data.counts),
        totals = normalize_totals(data.totals),
        tags = normalize_tag_counts(data.tags),
        offset = tonumber(data.offset) or 0,
        limit = tonumber(data.limit) or DEFAULT_PAGE_LIMIT,
        has_more = has_more,
        next_offset = next_offset,
        returned_count = #items,
        truncated = byte_trimmed,
        partial = partial,
        items = items,
        source_base_url = base,
    }
    Logger.info("shopping", "index_ok", { count = #items, pages = pages, partial = partial })
    return { ok = true, payload = payload, etag = etag, fetched_at = os.time() }
end

local function validate_tags(tags)
    if tags == nil then return nil end
    if type(tags) ~= "table" then return nil, "invalid_tags" end
    if #tags > MAX_TAGS then return nil, "invalid_tags" end
    local out, seen = {}, {}
    for _, value in ipairs(tags) do
        local tag = to_str(value)
        if not valid_tag(tag) or seen[tag] then return nil, "invalid_tags" end
        seen[tag] = true
        out[#out + 1] = tag
    end
    return out
end

local function common_create_body(fields)
    local text = trim(fields.text)
    if text == "" then return nil, "invalid_text" end
    local body = { text = text }
    if fields.tags ~= nil then
        local tags, tag_err = validate_tags(fields.tags)
        if tag_err then return nil, tag_err end
        if #tags > 0 then body.tags = tags end
    end
    if fields.details ~= nil then
        local details = tostring(fields.details)
        if #details > MAX_DETAILS_BYTES then return nil, "invalid_details" end
        if details ~= "" then body.details = details end
    end
    if fields.due_date ~= nil then
        local due, err = normalize_due_date(fields.due_date)
        if err then return nil, err end
        if due then body.due_date = due end
    end
    if fields.quantity ~= nil then
        local quantity, err = Shopping.parse_quantity(fields.quantity)
        if err then return nil, err end
        if quantity then body.quantity = quantity end
    end
    if fields.unit ~= nil and tostring(fields.unit) ~= "" then
        local unit = tostring(fields.unit)
        if not Shopping.valid_unit(unit) then return nil, "invalid_unit" end
        body.unit = unit
    end
    if fields.price_minor ~= nil and fields.price_minor ~= "" then
        local price = Shopping.parse_price(fields.price_minor)
        if price == nil then return nil, "invalid_price" end
        body.price_minor = price
    end
    return body
end

-- fields: { text, tags?, details?, due_date?, quantity?, unit?, price_minor? }
function Shopping.create(config, fields, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    local body, err = common_create_body(fields or {})
    if not body then
        return { ok = false, error_kind = err or "parse", error = err or "invalid_fields" }
    end
    body.id = opts.id or Id.new_id()
    local res = Http.request_json(base .. "/shopping/items", write_opts(config, opts, "POST", body))
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "create_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    local item = normalize_item(res.json)
    if not item then
        return { ok = false, error_kind = "parse", error = "invalid_item", status = res.status }
    end
    Logger.info("shopping", "create_ok", { id = item.id, status = res.status })
    return { ok = true, status = res.status, item = item, existed = res.status == 200 }
end

-- Up to 100 items in one atomic request. Any invalid item rejects the batch.
function Shopping.bulk_create(config, items, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    if type(items) ~= "table" or #items == 0 or #items > MAX_BULK_CREATE then
        return { ok = false, error_kind = "parse", error = "invalid_batch" }
    end
    local payload = {}
    for index, fields in ipairs(items) do
        local body, err = common_create_body(fields or {})
        if not body then
            return { ok = false, error_kind = err or "parse", error = "batch_item", index = index }
        end
        body.id = fields.id or Id.new_id()
        payload[index] = body
    end
    local res = Http.request_json(base .. "/shopping/items/bulk",
        write_opts(config, opts, "POST", { items = payload }))
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "bulk_create_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    local data = type(res.json) == "table" and res.json or {}
    local out = {}
    for _, raw in ipairs(data.items or {}) do
        local item = normalize_item(raw)
        if item then out[#out + 1] = item end
    end
    Logger.info("shopping", "bulk_create_ok", { created = #out, status = res.status })
    return {
        ok = true,
        status = res.status,
        items = out,
        created_count = tonumber(data.created_count) or 0,
        existing_count = tonumber(data.existing_count) or 0,
    }
end

-- patch: { text?, tags?, details?, due_date?, quantity?, unit?, price_minor?,
--          purchased? }. `due_date`/`unit` with "" and `price_minor` with ""
-- clear the stored value (null in the JSON body).
function Shopping.update(config, id, patch, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    if not valid_id(id) then
        return { ok = false, error_kind = "parse", error = "invalid_id" }
    end
    if type(patch) ~= "table" then
        return { ok = false, error_kind = "parse", error = "invalid_patch" }
    end
    local body = {}
    if patch.text ~= nil then
        local text = trim(patch.text)
        if text == "" then return { ok = false, error_kind = "invalid_text" } end
        body.text = text
    end
    if patch.tags ~= nil then
        local tags, tag_err = validate_tags(patch.tags)
        if tag_err then return { ok = false, error_kind = "invalid_tags" } end
        body.tags = tags
    end
    if patch.details ~= nil then
        local details = tostring(patch.details)
        if #details > MAX_DETAILS_BYTES then
            return { ok = false, error_kind = "invalid_details" }
        end
        body.details = details
    end
    if patch.due_date ~= nil then
        local due, err = normalize_due_date(patch.due_date)
        if err then return { ok = false, error_kind = err } end
        body.due_date = due or ""
    end
    if patch.quantity ~= nil then
        local quantity, err = Shopping.parse_quantity(patch.quantity)
        if err then return { ok = false, error_kind = err } end
        if quantity then body.quantity = quantity end
    end
    if patch.unit ~= nil then
        local unit = tostring(patch.unit)
        if unit == "" then
            body.unit = ""
        elseif not Shopping.valid_unit(unit) then
            return { ok = false, error_kind = "invalid_unit" }
        else
            body.unit = unit
        end
    end
    if patch.price_minor ~= nil then
        if patch.price_minor == "" then
            body.price_minor = JSON_NULL
        else
            local price = Shopping.parse_price(patch.price_minor)
            if price == nil then return { ok = false, error_kind = "invalid_price" } end
            body.price_minor = price
        end
    end
    if patch.purchased ~= nil then body.purchased = patch.purchased and true or false end
    if next(body) == nil then
        return { ok = false, error_kind = "parse", error = "empty_patch" }
    end

    local if_match = if_match_for(opts)
    if not if_match then
        return { ok = false, error_kind = "missing_revision", error = "missing_revision" }
    end
    local req = write_opts(config, opts, "PATCH", body)
    req.if_match = if_match
    local res = Http.request_json(base .. "/shopping/items/" .. urlencode(id), req)
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "update_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    local item = normalize_item(res.json)
    if not item then
        return { ok = false, error_kind = "parse", error = "invalid_item", status = res.status }
    end
    Logger.info("shopping", "update_ok", { id = item.id })
    return { ok = true, status = res.status, item = item }
end

function Shopping.set_purchased(config, id, purchased, opts)
    return Shopping.update(config, id, { purchased = purchased and true or false }, opts)
end

function Shopping.delete_item(config, id, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    if not valid_id(id) then
        return { ok = false, error_kind = "parse", error = "invalid_id" }
    end
    local if_match = if_match_for(opts)
    if not if_match then
        return { ok = false, error_kind = "missing_revision", error = "missing_revision" }
    end
    local req = write_opts(config, opts, "DELETE", nil)
    req.if_match = if_match
    local res = Http.request(base .. "/shopping/items/" .. urlencode(id), req)
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "delete_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    Logger.info("shopping", "delete_ok", { id = id })
    return { ok = true, status = res.status }
end

-- Idempotent bulk checkout (no If-Match). Chunks to the contract's 200-id max.
function Shopping.checkout(config, ids, purchased, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    if type(ids) ~= "table" or #ids == 0 then
        return { ok = false, error_kind = "parse", error = "invalid_batch" }
    end
    local result = { updated = {}, unchanged = {}, not_found = {}, batches = 0 }
    local chunk, seen = {}, {}
    for _, raw in ipairs(ids) do
        local id = to_str(raw)
        if valid_id(id) and not seen[id] then
            seen[id] = true
            chunk[#chunk + 1] = id
            if #chunk == MAX_BULK_UPDATE then
                local res = Shopping.checkout_batch(config, chunk, purchased, opts)
                if not res.ok then
                    res.partial = true
                    res.updated_count = #result.updated
                    return res
                end
                Shopping.merge_bulk_result(result, res)
                chunk = {}
            end
        end
    end
    if #chunk > 0 then
        local res = Shopping.checkout_batch(config, chunk, purchased, opts)
        if not res.ok then
            res.partial = true
            res.updated_count = #result.updated
            return res
        end
        Shopping.merge_bulk_result(result, res)
    end
    Logger.info("shopping", "checkout_ok", { updated = #result.updated, batches = result.batches })
    return { ok = true, status = 200, result = result }
end

function Shopping.merge_bulk_result(acc, res)
    acc.batches = (acc.batches or 0) + 1
    for _, list in ipairs({ "updated", "unchanged", "not_found" }) do
        for _, id in ipairs(res[list] or {}) do
            table.insert(acc[list], tostring(id))
        end
    end
end

function Shopping.checkout_batch(config, ids, purchased, opts)
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    local body = { ids = ids, purchased = purchased and true or false }
    local res = Http.request_json(base .. "/shopping/items/bulk",
        write_opts(config, opts, "PATCH", body))
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "checkout_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    local data = type(res.json) == "table" and res.json or {}
    return {
        ok = true,
        status = res.status,
        updated = data.updated or {},
        unchanged = data.unchanged or {},
        not_found = data.not_found or {},
    }
end

-- Deletes every purchased item (or those bought before `before`, YYYY-MM-DD).
function Shopping.clear_purchased(config, before, opts)
    opts = opts or {}
    local base = Hnmd.base_url(config)
    if not base then
        return { ok = false, error_kind = "parse", error = "bad_base_url" }
    end
    local url = base .. "/shopping/purchased"
    if before ~= nil and before ~= "" then
        local due, err = normalize_due_date(before)
        if err then return { ok = false, error_kind = err } end
        url = url .. "?before=" .. urlencode(due)
    end
    local req = write_opts(config, opts, "DELETE", nil)
    local res = Http.request(url, req)
    if not res.ok then
        classify_write_error(res)
        Logger.warn("shopping", "clear_failed", { kind = res.error_kind, status = res.status })
        return res
    end
    local data = type(res.json) == "table" and res.json or {}
    local deleted = tonumber(data.deleted_count) or 0
    Logger.info("shopping", "clear_ok", { deleted = deleted })
    return { ok = true, status = res.status, deleted_count = deleted }
end

-- -- Local merge after a successful write ------------------------------------

local function adjust_counts(counts, item, sign)
    if item.purchased then
        counts.purchased = counts.purchased + sign
    else
        counts.open = counts.open + sign
    end
    counts.total = counts.total + sign
end

local function adjust_totals(totals, item, sign)
    local price = item.price_minor
    if price then
        if item.purchased then
            totals.purchased_minor = totals.purchased_minor + sign * price
        else
            totals.open_minor = totals.open_minor + sign * price
        end
        totals.total_minor = totals.total_minor + sign * price
    elseif not item.purchased then
        totals.unpriced_open = totals.unpriced_open + sign
    end
end

local function adjust_tags(tag_counts, item, sign)
    for _, tag in ipairs(item.tags or {}) do
        local entry = tag_counts[tag]
        if not entry then
            entry = { tag = tag, open = 0, purchased = 0, total = 0, due_soon = 0, overdue = 0 }
            tag_counts[tag] = entry
        end
        if item.purchased then
            entry.purchased = entry.purchased + sign
        else
            entry.open = entry.open + sign
        end
        entry.total = entry.total + sign
    end
end

local function serialized_tag_counts(tag_counts)
    local names = {}
    for name, entry in pairs(tag_counts) do
        if entry.total > 0 then table.insert(names, name) end
    end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do table.insert(out, tag_counts[name]) end
    return out
end

local function copy_item(item)
    local out = {}
    for key, value in pairs(item) do
        if type(value) == "table" then
            local list = {}
            for index, entry in ipairs(value) do list[index] = entry end
            out[key] = list
        else
            out[key] = value
        end
    end
    return out
end

local function put_item(items, by_id, item)
    if by_id[item.id] then
        for index, existing in ipairs(items) do
            if existing.id == item.id then items[index] = item break end
        end
    else
        table.insert(items, item)
    end
    by_id[item.id] = item
end

local function drop_item(items, by_id, id)
    for index, existing in ipairs(items) do
        if existing.id == id then table.remove(items, index) break end
    end
    by_id[id] = nil
end

local function merge_one(items, by_id, counts, totals, tag_counts, old, new)
    if old then
        adjust_counts(counts, old, -1)
        adjust_totals(totals, old, -1)
        adjust_tags(tag_counts, old, -1)
    end
    if new then
        adjust_counts(counts, new, 1)
        adjust_totals(totals, new, 1)
        adjust_tags(tag_counts, new, 1)
    end
    if new then
        put_item(items, by_id, new)
    elseif old then
        drop_item(items, by_id, old.id)
    end
end

-- Apply a successful write to the cached payload so the change is visible
-- immediately. Counters and totals get deterministic deltas; `due_soon` and
-- `overdue` always keep the server's values (the refresh after the write
-- replaces everything, and the device day can differ from the server's tz).
function Shopping.merge_payload(payload, mutation)
    payload = payload or {}
    mutation = type(mutation) == "table" and mutation or {}
    local partial = payload.partial and true or false
    local items, by_id = {}, {}
    for _, raw in ipairs(payload.items or {}) do
        local item = normalize_item(raw)
        if item then
            table.insert(items, item)
            by_id[item.id] = item
        end
    end

    local counts = normalize_counts(payload.counts)
    local totals = normalize_totals(payload.totals)
    local tag_counts = {}
    for _, entry in ipairs(normalize_tag_counts(payload.tags)) do
        tag_counts[entry.tag] = entry
    end

    local kind = mutation.kind
    if kind == "create" or kind == "update" then
        local new = normalize_item(mutation.item)
        if new then
            merge_one(items, by_id, counts, totals, tag_counts, by_id[new.id], new)
        end
    elseif kind == "delete" then
        local id = tostring(mutation.id or "")
        local old = by_id[id] or normalize_item(mutation.item)
        if old then merge_one(items, by_id, counts, totals, tag_counts, old, nil) end
    elseif kind == "toggle" then
        local id = tostring(mutation.id or "")
        local old = by_id[id] or normalize_item(mutation.item)
        if old then
            local new = copy_item(old)
            new.purchased = mutation.purchased and true or false
            new.purchased_at = new.purchased and os.date("!%Y-%m-%dT%H:%M:%SZ") or nil
            new.revision = (tonumber(old.revision) or 0) + 1
            merge_one(items, by_id, counts, totals, tag_counts, old, new)
        end
    elseif kind == "checkout" then
        local purchased = mutation.purchased and true or false
        for _, raw in ipairs(mutation.updated or {}) do
            local id = tostring(raw)
            local old = by_id[id]
            if old and old.purchased ~= purchased then
                local new = copy_item(old)
                new.purchased = purchased
                new.purchased_at = purchased and os.date("!%Y-%m-%dT%H:%M:%SZ") or nil
                new.revision = (tonumber(old.revision) or 0) + 1
                merge_one(items, by_id, counts, totals, tag_counts, old, new)
            end
        end
    elseif kind == "clear" then
        local removed = {}
        for index = #items, 1, -1 do
            local item = items[index]
            if item.purchased then
                table.insert(removed, item)
                table.remove(items, index)
                by_id[item.id] = nil
            end
        end
        for _, item in ipairs(removed) do
            adjust_counts(counts, item, -1)
            adjust_totals(totals, item, -1)
            adjust_tags(tag_counts, item, -1)
        end
    elseif kind == "bulk_create" then
        for _, raw in ipairs(mutation.items or {}) do
            local new = normalize_item(raw)
            if new then
                merge_one(items, by_id, counts, totals, tag_counts, by_id[new.id], new)
            end
        end
    end

    counts.open = clamp_count(counts.open)
    counts.purchased = clamp_count(counts.purchased)
    counts.total = clamp_count(counts.total)
    totals.open_minor = clamp_count(totals.open_minor)
    totals.purchased_minor = clamp_count(totals.purchased_minor)
    totals.total_minor = clamp_count(totals.total_minor)
    totals.unpriced_open = clamp_count(totals.unpriced_open)

    table.sort(items, sort_items)
    return {
        schema_version = payload.schema_version or Shopping.API_VERSION,
        currency_mode = payload.currency_mode,
        generated_at = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        filter = payload.filter or { status = "all" },
        counts = counts,
        totals = totals,
        tags = serialized_tag_counts(tag_counts),
        offset = payload.offset,
        limit = payload.limit,
        has_more = payload.has_more and true or false,
        next_offset = payload.next_offset,
        returned_count = #items,
        truncated = payload.truncated and true or false,
        partial = partial,
        items = items,
        source_base_url = payload.source_base_url,
    }
end

return Shopping
