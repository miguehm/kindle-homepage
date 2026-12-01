-- SPDX-License-Identifier: MIT
local ListFit = require("lib/render/list_fit")

local DashboardModel = {}

local PAGE_SIZE = 4
local DUE_PATTERN = "^(%d%d%d%d)%-(%d%d)%-(%d%d)$"
local DEFAULT_DUE_DAYS = 3

-- Deadlines are canonical YYYY-MM-DD strings; comparing them lexicographically
-- is the same as comparing calendar dates. With todos_timezone configured the
-- device clock is expected to match that zone, so use the local day; otherwise
-- both the plugin and the server use UTC.
local function due_bounds(now, due_days, use_local)
    now = tonumber(now) or os.time()
    due_days = tonumber(due_days) or DEFAULT_DUE_DAYS
    if due_days < 1 then due_days = 1 end
    if due_days > 30 then due_days = 30 end
    local fmt = use_local and "%Y-%m-%d" or "!%Y-%m-%d"
    return os.date(fmt, now), os.date(fmt, now + due_days * 86400)
end

local function classify_due(due, today, limit)
    if type(due) ~= "string" or due == "" then return nil end
    if due < today then return "overdue" end
    if due <= limit then return "due_soon" end
    return nil
end

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun",
                 "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- "27 Nov 2026" (no locale dependency: os.date month names follow the C
-- locale on device, which may not be English).
local function format_due(due)
    if type(due) ~= "string" then return nil end
    local y, m, d = due:match(DUE_PATTERN)
    if not y then return due end
    local month = MONTHS[tonumber(m)]
    if not month then return due end
    return tostring(tonumber(d)) .. " " .. month .. " " .. y
end

local function fmt_temp(value)
    if type(value) ~= "number" then return nil end
    return tostring(math.floor(value + 0.5)) .. "°C"
end

local function fmt_int(value)
    if type(value) ~= "number" then return nil end
    return tostring(math.floor(value + 0.5))
end

local function non_empty(value)
    if type(value) ~= "string" or value == "" then return nil end
    return value
end

local function redundant_notice(message, hint)
    if not hint or not message then return false end
    if message == hint then return true end
    return message:find("Offline", 1, true) ~= nil
        or message:find("Network timeout", 1, true) ~= nil
        or message:find("Network error", 1, true) ~= nil
        or message:find("cached", 1, true) ~= nil
        or message:find("Refresh issue", 1, true) ~= nil
        or message:find("Refresh budget exceeded", 1, true) ~= nil
end

-- Local timezone offset in seconds east of UTC, computed at `now`.
local function local_offset(now)
    local ok, utc_fields = pcall(os.date, "!*t", now)
    if not ok or not utc_fields then return 0 end
    local as_utc = os.time(utc_fields)
    if type(as_utc) ~= "number" then return 0 end
    return now - as_utc
end

-- hnmd publishes RFC3339 timestamps. Lua 5.1 has no ISO parser, so accept the
-- common forms (`...Z`, `...+02:00`, optional seconds/fractions) and return nil
-- for anything else; callers simply omit the age rather than guessing.
function DashboardModel.parse_time(value)
    if type(value) ~= "string" then return nil end
    local date_part, time_part = value:match("^(%d%d%d%d%-%d%d%-%d%d)[Tt ](%d%d:%d%d)")
    if not date_part or not time_part then return nil end
    local y, m, d = date_part:match("^(%d+)%-(%d+)%-(%d+)")
    local hour, minute = time_part:match("^(%d+):(%d+)")
    if not (y and m and d and hour and minute) then return nil end
    local rest = value:sub(#date_part + 1 + #time_part + 1)
    local second = tonumber(rest:match("^:(%d%d)") or "0") or 0
    local sign, oh, om = rest:match("([%+%-])(%d%d):?(%d%d)")
    local offset = 0
    if sign then
        offset = ((tonumber(oh) or 0) * 60 + (tonumber(om) or 0)) * 60
        if sign == "-" then offset = -offset end
    end
    local ok, t = pcall(os.time, {
        year = tonumber(y), month = tonumber(m), day = tonumber(d),
        hour = tonumber(hour), min = tonumber(minute), sec = second,
    })
    if not ok or type(t) ~= "number" then return nil end
    return t + local_offset(t) - offset
end

local function fmt_age(published_at, now)
    local ts = DashboardModel.parse_time(published_at)
    if not ts then return nil end
    local delta = (now or os.time()) - ts
    if delta < 0 then delta = 0 end
    if delta < 60 then return "now" end
    local minutes = math.floor(delta / 60)
    if minutes < 60 then return minutes .. "m" end
    local hours = math.floor(minutes / 60)
    if hours < 24 then return hours .. "h" end
    return math.floor(hours / 24) .. "d"
end

-- One compact line: domain · points · comments · age, plus availability.
-- The author is left out to keep the line short enough for a single row.
local function hn_meta_line(item, now)
    local parts = {}
    if non_empty(item.domain) then table.insert(parts, item.domain) end
    if tonumber(item.score) then table.insert(parts, tostring(item.score) .. " pts") end
    if tonumber(item.descendants) then table.insert(parts, tostring(item.descendants) .. " comments") end
    local age = fmt_age(item.published_at, now)
    if age then table.insert(parts, age) end
    if item.url == nil then table.insert(parts, "Ask HN") end
    if item.content_status and item.content_status ~= "ok" then
        table.insert(parts, "unavailable")
    end
    return table.concat(parts, " · ")
end

local function short_date(now)
    local ok, value = pcall(os.date, "%a, %d %b", now or os.time())
    if not ok or not value then return "" end
    return value:upper()
end

local function clock_with_meridiem(clock, use_24h)
    local hour, minute = tostring(clock or ""):match("^(%d+):(%d+)")
    if not (hour and minute) then return tostring(clock or "--:--"), nil end
    local h = tonumber(hour)
    if use_24h or not h then return tostring(clock), nil end
    local suffix = h < 12 and "AM" or "PM"
    local display = h % 12
    if display == 0 then display = 12 end
    return string.format("%d:%s", display, minute), suffix
end

local function fmt_clock(ts, use_24h)
    if type(ts) ~= "number" then return nil end
    local ok, value = pcall(os.date, "%H:%M", ts)
    if not ok or not value then return nil end
    local clock, meridiem = clock_with_meridiem(value, use_24h)
    return meridiem and (clock .. " " .. meridiem) or clock
end

-- Absolute completion stamp for a row: "27 Nov, 14:00", or "27 Nov 2025,
-- 14:00" when the year is not the current one. The server sends RFC3339 UTC
-- (done_at / purchased_at); parse_time converts it to the device's local time,
-- the same clock the hero and the due-date presets use. MONTHS keeps the month
-- English regardless of the device C locale, and fmt_clock honours the 12/24h
-- setting. Returns nil for a missing or unparseable value: the row omits the
-- stamp instead of inventing one.
function DashboardModel.format_completed_at(iso, opts, now)
    local ts = DashboardModel.parse_time(iso)
    if not ts then return nil end
    local ok, fields = pcall(os.date, "*t", ts)
    if not ok or type(fields) ~= "table" then return nil end
    local month = MONTHS[fields.month]
    if not month then return nil end
    local label = tostring(fields.day) .. " " .. month
    local ok_now, current = pcall(os.date, "*t", tonumber(now) or os.time())
    if ok_now and type(current) == "table" and current.year ~= fields.year then
        label = label .. " " .. tostring(fields.year)
    end
    local clock = fmt_clock(ts, opts and opts.clock_24h == true)
    if not clock then return nil end
    return label .. ", " .. clock
end

-- Absolute refresh time ("Updated 10:40"). Unlike "5 min ago" it does not
-- change every minute, so the stories card is not repainted on clock ticks.
local function freshness_label(state, use_24h)
    local clock = fmt_clock(state.refreshed_at, use_24h)
    if not clock then return nil end
    return (state.refreshed_stale and "Cached " or "Updated ") .. clock
end

local function build_shared(state, now, opts)
    local clock, meridiem = clock_with_meridiem(state.time, opts.clock_24h == true)
    local battery = tostring(state.battery or "")
    local network = tostring(state.network or "")
    local charging = false
    if battery:find("charging", 1, true) and not battery:find("not charging", 1, true) then
        charging = true
    end
    local hero = {
        clock = clock,
        meridiem = meridiem,
        date_short = short_date(now),
        battery_pct = tonumber(battery:match("(%d+)%%")),
        charging = charging,
        wifi = network:find("connected", 1, true) and true or false,
        refreshing = state.refreshing == true,
        show_battery = state.show_battery ~= false,
        show_network = state.show_network ~= false,
    }
    return hero, non_empty(state.refresh_hint)
end

function DashboardModel.build(state, opts)
    state = state or {}
    opts = opts or {}
    local now = opts.now or os.time()
    local page_size = tonumber(opts.page_size) or PAGE_SIZE

    local hero, hint = build_shared(state, now, opts)
    -- The Top Stories header carries the refresh indicator; the hero shows it
    -- only when that card is hidden. Keeping the flag off otherwise means a
    -- refresh toggle does not repaint the hero.
    hero.refreshing = hero.refreshing and state.show_hn == false

    local weather = nil
    if state.show_weather ~= false then
        local w = state.weather or {}
        local p = w.payload or {}
        local weather_message = non_empty(w.message)
        if redundant_notice(weather_message, hint) then weather_message = nil end
        local weather_fallback = (not fmt_temp(p.current_temp) and not non_empty(p.condition_text))
            and tostring(w.line or "Weather unavailable.") or nil
        if redundant_notice(weather_fallback, hint) then weather_fallback = nil end
        weather = {
            icon = non_empty(p.icon) or "unknown",
            temp = fmt_temp(p.current_temp),
            condition = non_empty(p.condition_text),
            wind = fmt_int(p.wind_kmh) and (fmt_int(p.wind_kmh) .. " km/h") or nil,
            humidity = fmt_int(p.humidity) and (fmt_int(p.humidity) .. "%") or nil,
            hi = fmt_temp(p.temp_max),
            lo = fmt_temp(p.temp_min),
            place = non_empty(p.place_name),
            tomorrow = {
                icon = non_empty(p.tomorrow_icon) or "unknown",
                hi = fmt_temp(p.tomorrow_temp_max),
                lo = fmt_temp(p.tomorrow_temp_min),
            },
            fallback = weather_fallback,
            message = weather_message,
            stale = w.stale and true or false,
        }
    end

    local hn = nil
    if state.show_hn ~= false then
        local h = state.hn or {}
        local items = {}
        for index, item in ipairs(h.items or {}) do
            local id = item.id ~= nil and tostring(item.id) or nil
            if id == "" then id = nil end
            local meta = hn_meta_line(item, now)
            if item.saved then meta = meta .. (meta ~= "" and " · " or "") .. "Saved" end
            table.insert(items, {
                id = id,
                rank = tonumber(item.rank) or index,
                title = tostring(item.title or "(untitled)"),
                meta = meta,
                saved = item.saved == true,
                unavailable = item.content_status ~= nil and item.content_status ~= "ok",
            })
        end
        local refreshed = freshness_label(state, opts.clock_24h == true)
        local hn_message = non_empty(h.message)
        if redundant_notice(hn_message, hint) then hn_message = nil end
        local pages = math.ceil(#items / page_size)
        local page = tonumber(opts.page) or 1
        if page < 1 then page = 1 end
        if pages > 0 and page > pages then page = pages end
        local visible = {}
        if opts.worst_case then
            -- Layout probe: the rows with the longest titles, so the row
            -- count measured on them fits every page of the feed.
            local sorted = {}
            for i, item in ipairs(items) do sorted[i] = item end
            table.sort(sorted, function(a, b)
                if #a.title ~= #b.title then return #a.title > #b.title end
                return #a.meta > #b.meta
            end)
            for i = 1, math.min(page_size, #sorted) do visible[i] = sorted[i] end
        else
            local first = (page - 1) * page_size + 1
            local last = math.min(#items, first + page_size - 1)
            for i = first, last do visible[#visible + 1] = items[i] end
        end
        local empty, empty_kind = nil, nil
        if #items == 0 then
            -- Nothing cached and no fetch attempted yet (cache-first open
            -- while offline): say so instead of claiming HN is down.
            if type(h.fetched_at) ~= "number" and not h.error_kind then
                empty, empty_kind = "Not loaded yet. Tap refresh to load stories.", "not_loaded"
            else
                empty, empty_kind = tostring(h.line or "HN unavailable."), "error"
            end
        end
        hn = {
            badge = "Y/HN",
            title = "TOP STORIES",
            items = visible,
            page = pages > 0 and page or 1,
            pages = pages,
            page_size = page_size,
            empty = empty,
            empty_kind = empty_kind,
            message = hn_message,
            refreshed = refreshed,
            refreshing = state.refreshing == true,
            longest_title = (function()
                local n = 0
                for _, item in ipairs(items) do if #item.title > n then n = #item.title end end
                return n
            end)(),
            total = #items,
        }
    end

    return {
        hero = hero,
        hint = hint,
        weather = weather,
        hn = hn,
        nav = { active = "dashboard", tabs = { "dashboard", "todos", "shopping" } },
    }
end

local function clamp_page(page, pages)
    page = math.floor(tonumber(page) or 1)
    if page < 1 then page = 1 end
    if pages > 0 and page > pages then page = pages end
    return page
end

local UNTAGGED_FILTER = "__untagged__"

-- Tag (TODO'S) or aisle (SHOPPING) a "new" editor starts from: the active
-- filter, unless it is the untagged pseudo-filter or does not parse as exactly
-- one valid tag ("__untagged__" starts with "_", so the server would reject
-- it). Returns the canonical tag without "#", the same shape the edit path
-- seeds the field with. An empty filter keeps the field empty.
function DashboardModel.filter_tag_seed(filter, parse_tags)
    if type(filter) ~= "string" or filter == "" then return "" end
    if filter == UNTAGGED_FILTER then return "" end
    local parsed = type(parse_tags) == "function" and parse_tags(filter) or nil
    if type(parsed) ~= "table" or #parsed ~= 1 then return "" end
    return parsed[1]
end

local function detail_preview(details)
    details = tostring(details or "")
    if details == "" then return nil end
    details = details:gsub("%s+", " ")
    if #details > 120 then
        return details:sub(1, 119) .. "…"
    end
    return details
end

-- Cheap digest of the painted row metrics. The list bodies pack pages by
-- measuring real rows, so a title or detail edit that keeps `longest` unchanged
-- must still invalidate the cached page breaks.
local function rows_digest(rows)
    local hash = 5381
    for _, row in ipairs(rows or {}) do
        local values = { #tostring(row.title or ""), #(row.detail_preview or ""),
                         row.has_details and 1 or 0, tonumber(row.depth) or 0,
                         tonumber(row.children_total) or 0,
                         tonumber(row.children_open) or 0,
                         tonumber(row.children_done) or 0,
                         row.collapsed and 1 or 0 }
        for _, value in ipairs(values) do
            hash = (hash * 33 + value) % 2147483647
        end
        local group = row.group_key
        if group then
            for index = 1, #group do
                hash = (hash * 33 + group:byte(index)) % 2147483647
            end
        end
    end
    return hash
end

local function matches_tag(task, filter)
    if not filter or filter == "" then return true end
    local tags = task.tags or {}
    if filter == UNTAGGED_FILTER then return #tags == 0 end
    for _, tag in ipairs(tags) do
        if tostring(tag) == filter then return true end
    end
    return false
end

local function matches_status(task, status, today, limit)
    if status == "open" then return task.done ~= true end
    if status == "done" then return task.done == true end
    if status == "due_soon" or status == "overdue" then
        if task.done then return false end
        return classify_due(task.due_date, today, limit) == status
    end
    return true
end

local function status_count(counts, status)
    counts = counts or {}
    if status == "open" then return tonumber(counts.open) or 0 end
    if status == "done" then return tonumber(counts.done) or 0 end
    if status == "due_soon" then return tonumber(counts.due_soon) or 0 end
    if status == "overdue" then return tonumber(counts.overdue) or 0 end
    return tonumber(counts.total) or 0
end

local function status_word(status)
    if status == "open" then return "open tasks" end
    if status == "done" then return "done tasks" end
    if status == "due_soon" then return "tasks due soon" end
    if status == "overdue" then return "overdue tasks" end
    return "tasks"
end

-- The list bodies probe several windows of the same state while packing a
-- layout. Formatting every row for each probe is what makes packing expensive,
-- so the formatted rows are cached per state table (weak keys: the views
-- replace `last_state` on every refresh, so an entry dies with its state).
local todo_rows_cache = setmetatable({}, { __mode = "k" })

local function todo_row(task, today, limit, opts, now)
    local parts = {}
    -- A completed task leads with when it was completed: `line_fit` clips from
    -- the right, so the new datum must not be the first token to disappear on a
    -- narrow row. Open tasks keep the previous order (tags, then due date).
    local completed = nil
    if task.done then
        completed = DashboardModel.format_completed_at(task.done_at, opts, now)
        if completed then table.insert(parts, "Done " .. completed) end
    end
    local children_total = math.max(0, tonumber(task.children_total) or 0)
    local children_done = math.max(0, tonumber(task.children_done) or 0)
    if children_total > 0 then
        table.insert(parts, string.format("%d/%d subtasks", children_done, children_total))
    end
    local tag_parts = {}
    for _, tag in ipairs(task.tags or {}) do
        table.insert(tag_parts, "#" .. tostring(tag))
    end
    if #tag_parts > 0 then table.insert(parts, table.concat(tag_parts, " ")) end
    local due_label = format_due(task.due_date)
    if due_label then
        local class = (not task.done) and classify_due(task.due_date, today, limit) or nil
        table.insert(parts, (class == "overdue" and "Overdue " or "Due ") .. due_label)
    end
    local details = tostring(task.details or "")
    return {
        id = tostring(task.id),
        title = tostring(task.title or ""),
        done = task.done == true,
        due_date = task.due_date,
        done_at = task.done_at,
        created_at = task.created_at,
        parent_id = task.parent_id,
        position = tonumber(task.position) or 0,
        children_total = children_total,
        children_open = math.max(0, tonumber(task.children_open) or 0),
        children_done = children_done,
        completed = completed,
        tags = task.tags or {},
        meta = #parts > 0 and table.concat(parts, " · ") or "—",
        details = details,
        detail_preview = detail_preview(details),
        has_details = details ~= "",
    }
end

local function cached_todo_rows(state, payload, today, limit, opts, now)
    local use_24h = opts and opts.clock_24h == true or false
    local cached = todo_rows_cache[state]
    if cached and cached.payload == payload and cached.today == today
            and cached.limit == limit and cached.use_24h == use_24h then
        return cached.rows, cached.total
    end
    local rows, total = {}, 0
    for _, task in ipairs(payload.items or {}) do
        rows[#rows + 1] = todo_row(task, today, limit, opts, now)
        total = total + 1
    end
    todo_rows_cache[state] = {
        payload = payload, today = today, limit = limit, use_24h = use_24h,
        rows = rows, total = total,
    }
    return rows, total
end

local function row_due_less(a, b)
    if (a.done and true or false) ~= (b.done and true or false) then
        return not (a.done and true or false)
    end
    if not a.done then
        local da, db = a.due_date, b.due_date
        if (da ~= nil) ~= (db ~= nil) then return da ~= nil end
        if da and db and da ~= db then return da < db end
        local ta = (a.tags and a.tags[1]) or ""
        local tb = (b.tags and b.tags[1]) or ""
        if ta == "" and tb ~= "" then return false end
        if ta ~= "" and tb == "" then return true end
        if ta ~= tb then return ta < tb end
        local ca, cb = tostring(a.created_at or ""), tostring(b.created_at or "")
        if ca ~= cb then return ca < cb end
        return tostring(a.id or "") < tostring(b.id or "")
    end
    local da, db = a.done_at, b.done_at
    if (da == nil) ~= (db == nil) then return da ~= nil end
    if da and db and da ~= db then return da > db end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function row_position_less(a, b)
    local pa, pb = tonumber(a.position) or 0, tonumber(b.position) or 0
    if pa ~= pb then return pa < pb end
    local ca, cb = tostring(a.created_at or ""), tostring(b.created_at or "")
    if ca ~= cb then return ca < cb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function row_root_position_less(a, b)
    if (a.done and true or false) ~= (b.done and true or false) then
        return not (a.done and true or false)
    end
    return row_position_less(a, b)
end

-- Build the local forest after tag/status filters. A row whose parent is not
-- in the filtered set becomes a root, matching the server's filtered views.
local function order_todo_rows(rows, mode, collapsed, scoped)
    collapsed = type(collapsed) == "table" and collapsed or {}
    local by_id, roots, children = {}, {}, {}
    for _, row in ipairs(rows or {}) do by_id[row.id] = row end
    for _, row in ipairs(rows or {}) do
        local parent_id = row.parent_id
        if not parent_id or parent_id == row.id or not by_id[parent_id] then
            roots[#roots + 1] = row
        else
            local list = children[parent_id]
            if not list then list = {}; children[parent_id] = list end
            list[#list + 1] = row
        end
    end

    if mode == "due" and not scoped then
        table.sort(roots, row_due_less)
        for _, list in pairs(children) do table.sort(list, row_due_less) end
    else
        -- A scoped subtask list is a manual checklist: Open/Done is a filter,
        -- not a section. Never let it override the server's position order.
        table.sort(roots, scoped and row_position_less or row_root_position_less)
        for _, list in pairs(children) do table.sort(list, row_position_less) end
    end

    local out, seen = {}, {}
    local function walk(row, depth)
        if seen[row.id] then return end
        seen[row.id] = true
        local view = {}
        for key, value in pairs(row) do view[key] = value end
        view.depth = depth
        view.has_children = #(children[row.id] or {}) > 0
        view.collapsed = collapsed[row.id] == true
        out[#out + 1] = view
        if view.collapsed then return end
        for _, child in ipairs(children[row.id] or {}) do walk(child, depth + 1) end
    end
    for _, root in ipairs(roots) do walk(root, 0) end
    for _, row in ipairs(rows or {}) do
        if not seen[row.id] then walk(row, 0) end
    end
    return out
end

local function counts_for_rows(rows, today, limit)
    local out = { open = 0, done = 0, total = 0, due_soon = 0, overdue = 0 }
    for _, row in ipairs(rows or {}) do
        out.total = out.total + 1
        if row.done then
            out.done = out.done + 1
        else
            out.open = out.open + 1
            local class = classify_due(row.due_date, today, limit)
            if class == "due_soon" then out.due_soon = out.due_soon + 1
            elseif class == "overdue" then out.overdue = out.overdue + 1 end
        end
    end
    return out
end

local function scoped_empty(status)
    if status == "open" then return "No open subtasks." end
    if status == "done" then return "No done subtasks." end
    if status == "due_soon" then return "No subtasks due soon." end
    if status == "overdue" then return "No overdue subtasks." end
    return "No subtasks."
end

function DashboardModel.build_todos(state, opts)
    state = state or {}
    opts = opts or {}
    local now = opts.now or os.time()
    local hero, hint = build_shared(state, now, opts)

    local todos_state = state.todos or {}
    local payload = todos_state.payload or {}
    local counts = payload.counts or {}
    local scoped = opts.parent_id ~= nil
    local filter = opts.tag_filter or ""
    if scoped then filter = "" end
    if filter == "all" then filter = "" end
    local status_filter = opts.status_filter or "all"
    if status_filter ~= "open" and status_filter ~= "done" and status_filter ~= "all"
            and status_filter ~= "due_soon" and status_filter ~= "overdue" then
        status_filter = "all"
    end
    local today, limit = due_bounds(now, opts.due_days, opts.use_local)

    local untagged = { open = 0, done = 0, total = 0, due_soon = 0, overdue = 0 }
    for _, task in ipairs(payload.items or {}) do
        if #(task.tags or {}) == 0 then
            untagged.total = untagged.total + 1
            local class = (not task.done) and classify_due(task.due_date, today, limit) or nil
            if task.done then untagged.done = untagged.done + 1 else untagged.open = untagged.open + 1 end
            if class == "due_soon" then untagged.due_soon = untagged.due_soon + 1
            elseif class == "overdue" then untagged.overdue = untagged.overdue + 1 end
        end
    end

    -- One row per task, built once per state and reused by every packing
    -- probe. `tasks` keeps the filtered order and `longest` drives the layout
    -- key/signature. In a parent scope, only direct children are rows; they
    -- are rendered as roots so the normal row/pager machinery is reused.
    local all_rows, total_rows = cached_todo_rows(state, payload, today, limit, opts, now)
    local scope_rows = all_rows
    if scoped then
        scope_rows = {}
        for _, row in ipairs(all_rows) do
            if row.parent_id == opts.parent_id then scope_rows[#scope_rows + 1] = row end
        end
        total_rows = #scope_rows
        counts = counts_for_rows(scope_rows, today, limit)
    end
    local filtered = {}
    for _, row in ipairs(scope_rows) do
        if matches_tag(row, filter) and matches_status(row, status_filter, today, limit) then
            filtered[#filtered + 1] = row
        end
    end
    local sort_mode = payload.filter and payload.filter.sort or "position"
    local tasks = order_todo_rows(filtered, sort_mode, opts.collapsed, scoped)
    local longest = 0
    for _, row in ipairs(tasks) do
        local weight = #row.title + #(row.detail_preview or "") + (tonumber(row.depth) or 0)
        if weight > longest then longest = weight end
    end

    local status_chips = {
        { kind = "status", value = "open", label = "Open",
          count = status_count(counts, "open"), active = status_filter == "open" },
        { kind = "status", value = "done", label = "Done",
          count = status_count(counts, "done"), active = status_filter == "done" },
        { kind = "status", value = "all", label = "All",
          count = status_count(counts, "total"), active = status_filter == "all" },
        { kind = "status", value = "due_soon", label = "Due soon",
          count = status_count(counts, "due_soon"), active = status_filter == "due_soon" },
        { kind = "status", value = "overdue", label = "Overdue",
          count = status_count(counts, "overdue"), active = status_filter == "overdue" },
    }

    local chips = {}
    if not scoped and opts.show_tags ~= false then
        table.insert(chips, {
            tag = "all", label = "No filter", count = status_count(counts, status_filter),
            active = filter == "", can_open = false,
        })
        for _, entry in ipairs(payload.tags or {}) do
            local tag = tostring(entry.tag or "")
            if tag ~= "" and (tonumber(entry.total) or 0) > 0 then
                local count = status_count(entry, status_filter)
                table.insert(chips, {
                    tag = tag, label = "#" .. tag, count = count,
                    active = filter == tag, can_open = count > 0,
                })
            end
        end
        local untagged_count = status_count(untagged, status_filter)
        if untagged_count > 0 then
            table.insert(chips, {
                tag = UNTAGGED_FILTER, label = "Untagged", count = untagged_count,
                active = filter == UNTAGGED_FILTER, can_open = false,
            })
        end
    end

    local page_size = math.floor(tonumber(opts.task_rows) or ListFit.PREFERRED_ROWS)
    if page_size < 1 then page_size = 1 end
    if page_size > ListFit.HARD_CAP then page_size = ListFit.HARD_CAP end
    local pages = tonumber(opts.todos_pages)
    local page, offset
    if pages then
        -- The body packed the pages by real height and owns the cursor.
        pages = math.max(0, math.floor(pages))
        page = clamp_page(opts.todos_page, pages)
        offset = math.max(0, math.floor(tonumber(opts.task_offset) or 0))
    else
        pages = math.ceil(#tasks / page_size)
        page = clamp_page(opts.todos_page, pages)
        offset = (page - 1) * page_size
    end
    local visible = {}
    local first = offset + 1
    local last = math.min(#tasks, offset + page_size)
    for index = first, last do visible[#visible + 1] = tasks[index] end

    local todos_message = non_empty(todos_state.message)
    if redundant_notice(todos_message, hint) then todos_message = nil end
    local empty = nil
    if #tasks == 0 then
        local line = tostring(todos_state.line or "")
        if scoped then
            empty = scoped_empty(status_filter)
        elseif filter == "" and #(payload.items or {}) == 0 and line:find("unavailable", 1, true) then
            empty = line
        elseif filter == UNTAGGED_FILTER then
            empty = "No untagged " .. status_word(status_filter) .. "."
        elseif filter ~= "" then
            empty = "No " .. status_word(status_filter) .. " tagged #" .. filter .. "."
        else
            empty = "No " .. status_word(status_filter) .. "."
        end
    end
    -- Compact date + time line for the TASKS card header. The dashboard keeps
    -- its large hero clock; the TODO'S view gets the same information in small
    -- muted type. No timer: it is rebuilt whenever the view is repainted.
    local clock_line = hero.date_short or ""
    if hero.clock and hero.clock ~= "" then
        clock_line = clock_line .. (clock_line ~= "" and " · " or "") .. hero.clock
        if hero.meridiem then clock_line = clock_line .. " " .. hero.meridiem end
    end

    local todos_model = {
        badge = scoped and "SUB" or "TODO",
        title = scoped and "SUBTASKS" or "TASKS",
        scoped = scoped,
        scope_title = scoped and opts.scope_title or nil,
        clock_line = clock_line,
        items = visible,
        page = pages > 0 and page or 1,
        pages = pages,
        page_size = page_size,
        empty = empty,
        message = todos_message,
        counts = { open = counts.open or 0, done = counts.done or 0,
                   due_soon = counts.due_soon or 0, overdue = counts.overdue or 0 },
        truncated = payload.truncated and true or false,
        partial = payload.partial and true or false,
        visible_count = #tasks,
        refreshing = hero.refreshing == true,
        total = total_rows,
        longest = longest,
        rows_digest = rows_digest(tasks),
        tags = chips,
        status_chips = status_chips,
        active_tag = filter,
        active_status = status_filter,
    }

    return {
        hero = hero,
        hint = hint,
        todos = todos_model,
        nav = { active = "todos", tabs = { "dashboard", "todos", "shopping" } },
    }
end

-- -- SHOPPING -----------------------------------------------------------------
--
-- The backend is JSON-only since contract 1.9.0 (no /shopping.md), so the
-- aisle grouping the server Markdown used to provide is built here: pending
-- items keep the server order and are shown under "#<primary tag>" headers,
-- untagged items under "Untagged", and purchased items under "Purchased".

local PURCHASED_GROUP = "__purchased__"

-- hnmd fixes the shopping currency to MXN (1.9.0); the code always comes from
-- the response, never from the request or a local default.
local SHOP_CURRENCY_SYMBOLS = { MXN = "$", USD = "$", EUR = "€", GBP = "£" }
-- "$" is ambiguous, so the totals line appends the ISO code for these.
local SHOP_AMBIGUOUS_SYMBOL = { MXN = true, USD = true }

-- Local copy of the client's formatter: this module is loaded by the UI
-- smokes before the HTTP stack, so it must not require the client.
local function shop_price(minor, currency, with_code)
    local value = tonumber(minor)
    if not value then return nil end
    value = math.max(0, math.floor(value + 0.5))
    local amount = tostring(math.floor(value / 100)) .. "." .. string.format("%02d", value % 100)
    local code = type(currency) == "string" and currency ~= "" and currency or nil
    local symbol = code and SHOP_CURRENCY_SYMBOLS[code] or nil
    if not symbol then
        -- Unknown or missing currency: never guess a symbol.
        return (code and (code .. " ") or "") .. amount
    end
    if with_code and code and SHOP_AMBIGUOUS_SYMBOL[code] then
        return symbol .. amount .. " " .. code
    end
    return symbol .. amount
end

local function shop_quantity(quantity, unit)
    local n = tonumber(quantity) or 1
    local text = string.format("%.3f", n):gsub("0+$", ""):gsub("%.$", "")
    if text == "" then text = "0" end
    if type(unit) == "string" and unit ~= "" then return text .. " " .. unit end
    return text
end

local function shop_group_label(item)
    if item.purchased then return "Purchased" end
    local tag = (item.tags and item.tags[1]) or ""
    if tag == "" then return "Untagged" end
    return "#" .. tostring(tag)
end

local function shop_group_key(item)
    if item.purchased then return PURCHASED_GROUP end
    return (item.tags and item.tags[1]) or ""
end

local function shop_status_count(counts, status)
    counts = counts or {}
    if status == "open" then return tonumber(counts.open) or 0 end
    if status == "purchased" then return tonumber(counts.purchased) or 0 end
    if status == "due_soon" then return tonumber(counts.due_soon) or 0 end
    if status == "overdue" then return tonumber(counts.overdue) or 0 end
    return tonumber(counts.total) or 0
end

local function shop_status_word(status)
    if status == "open" then return "open" end
    if status == "purchased" then return "purchased" end
    if status == "due_soon" then return "due soon" end
    if status == "overdue" then return "overdue" end
    return nil
end

local function shop_matches_status(item, status, today, limit)
    if status == "open" then return item.purchased ~= true end
    if status == "purchased" then return item.purchased == true end
    if status == "due_soon" or status == "overdue" then
        if item.purchased then return false end
        return classify_due(item.due_date, today, limit) == status
    end
    return true
end

-- Same per-state row cache as TODO'S: the packing probes reformat every item
-- otherwise. Weak keys keep it bounded to the states the views still hold.
local shop_rows_cache = setmetatable({}, { __mode = "k" })

function DashboardModel.build_shopping(state, opts)
    state = state or {}
    opts = opts or {}
    local now = opts.now or os.time()
    local hero, hint = build_shared(state, now, opts)

    local shop_state = state.shopping or {}
    local payload = shop_state.payload or {}
    local counts = payload.counts or {}
    local totals = payload.totals or {}
    local currency = totals.currency
    local filter = opts.tag_filter or ""
    if filter == "all" then filter = "" end
    local status_filter = opts.status_filter or "open"
    if status_filter ~= "open" and status_filter ~= "purchased" and status_filter ~= "all"
            and status_filter ~= "due_soon" and status_filter ~= "overdue" then
        status_filter = "open"
    end
    local today, limit = due_bounds(now, opts.due_days, opts.use_local)

    -- Untagged counters are not part of the /shopping response (only
    -- /shopping/tags). They are derived from the cached window, which covers
    -- the whole store (server cap 1000 items, three pages of 500).
    local untagged = { open = 0, purchased = 0, total = 0, due_soon = 0, overdue = 0 }
    for _, item in ipairs(payload.items or {}) do
        if #(item.tags or {}) == 0 then
            untagged.total = untagged.total + 1
            if item.purchased then
                untagged.purchased = untagged.purchased + 1
            else
                untagged.open = untagged.open + 1
                local class = classify_due(item.due_date, today, limit)
                if class == "due_soon" then untagged.due_soon = untagged.due_soon + 1
                elseif class == "overdue" then untagged.overdue = untagged.overdue + 1 end
            end
        end
    end

    local function item_row(item)
        local meta_parts = {}
        -- Purchased rows lead with when they were bought, for the same reason
        -- as completed tasks: `line_fit` clips from the right.
        local completed = nil
        if item.purchased then
            completed = DashboardModel.format_completed_at(item.purchased_at, opts, now)
            if completed then table.insert(meta_parts, "Bought " .. completed) end
        end
        table.insert(meta_parts, shop_quantity(item.quantity, item.unit))
        local price = shop_price(item.price_minor, item.currency or currency)
        if price then table.insert(meta_parts, price) end
        if not item.purchased then
            local due_label = format_due(item.due_date)
            if due_label then
                local class = classify_due(item.due_date, today, limit)
                table.insert(meta_parts, (class == "overdue" and "Overdue " or "Due ") .. due_label)
            end
        end
        local details = tostring(item.details or "")
        return {
            id = tostring(item.id),
            title = tostring(item.title or ""),
            purchased = item.purchased == true,
            due_date = item.due_date,
            purchased_at = item.purchased_at,
            completed = completed,
            tags = item.tags or {},
            meta = table.concat(meta_parts, " · "),
            details = details,
            detail_preview = detail_preview(details),
            has_details = details ~= "",
            group_key = shop_group_key(item),
            group_label = shop_group_label(item),
        }
    end

    -- Rows for every item (unfiltered) drive the layout key and the digest;
    -- they are formatted once per state and reused by every packing probe.
    local all_rows, rows = {}, {}
    local use_24h = opts.clock_24h == true
    local cached_rows = shop_rows_cache[state]
    if cached_rows and cached_rows.payload == payload and cached_rows.currency == currency
            and cached_rows.today == today and cached_rows.limit == limit
            and cached_rows.use_24h == use_24h then
        all_rows = cached_rows.rows
    else
        for _, item in ipairs(payload.items or {}) do
            all_rows[#all_rows + 1] = item_row(item)
        end
        shop_rows_cache[state] = {
            payload = payload, currency = currency, today = today, limit = limit,
            use_24h = use_24h, rows = all_rows,
        }
    end
    for _, row in ipairs(all_rows) do
        if matches_tag(row, filter) and shop_matches_status(row, status_filter, today, limit) then
            rows[#rows + 1] = row
        end
    end

    local status_chips = {
        { kind = "status", value = "open", label = "Open",
          count = shop_status_count(counts, "open"), active = status_filter == "open" },
        { kind = "status", value = "purchased", label = "Purchased",
          count = shop_status_count(counts, "purchased"), active = status_filter == "purchased" },
        { kind = "status", value = "all", label = "All",
          count = shop_status_count(counts, "all"), active = status_filter == "all" },
        { kind = "status", value = "due_soon", label = "Due soon",
          count = shop_status_count(counts, "due_soon"), active = status_filter == "due_soon" },
        { kind = "status", value = "overdue", label = "Overdue",
          count = shop_status_count(counts, "overdue"), active = status_filter == "overdue" },
    }

    local chips = {
        {
            tag = "all", label = "No filter", count = shop_status_count(counts, status_filter),
            active = filter == "", can_open = false,
        },
    }
    for _, entry in ipairs(payload.tags or {}) do
        local tag = tostring(entry.tag or "")
        if tag ~= "" and (tonumber(entry.total) or 0) > 0 then
            local count = shop_status_count(entry, status_filter)
            table.insert(chips, {
                tag = tag, label = "#" .. tag, count = count,
                active = filter == tag, can_open = false,
            })
        end
    end
    local untagged_count = shop_status_count(untagged, status_filter)
    if untagged_count > 0 then
        table.insert(chips, {
            tag = UNTAGGED_FILTER, label = "Untagged", count = untagged_count,
            active = filter == UNTAGGED_FILTER, can_open = false,
        })
    end

    local page_size = math.floor(tonumber(opts.item_rows) or ListFit.PREFERRED_ROWS)
    if page_size < 1 then page_size = 1 end
    if page_size > ListFit.HARD_CAP then page_size = ListFit.HARD_CAP end
    local pages = tonumber(opts.shopping_pages)
    local page, offset
    if pages then
        -- The body packed the pages by real height and owns the cursor.
        pages = math.max(0, math.floor(pages))
        page = clamp_page(opts.shopping_page, pages)
        offset = math.max(0, math.floor(tonumber(opts.item_offset) or 0))
    else
        pages = math.ceil(#rows / page_size)
        page = clamp_page(opts.shopping_page, pages)
        offset = (page - 1) * page_size
    end

    local function group_rows(list)
        local groups, index = {}, {}
        for _, row in ipairs(list) do
            local key = row.group_key
            local group = index[key]
            if not group then
                group = { key = key, label = row.group_label, items = {} }
                index[key] = group
                table.insert(groups, group)
            end
            table.insert(group.items, row)
        end
        return groups
    end

    local page_rows = {}
    local longest = 0
    for _, row in ipairs(all_rows) do
        local weight = #row.title + #(row.detail_preview or "")
        if weight > longest then longest = weight end
    end
    local first = offset + 1
    local last = math.min(#rows, offset + page_size)
    for index = first, last do page_rows[#page_rows + 1] = rows[index] end

    local message = non_empty(shop_state.message)
    if redundant_notice(message, hint) then message = nil end
    local empty = nil
    if #rows == 0 then
        local line = tostring(shop_state.line or "")
        local word = shop_status_word(status_filter)
        local qualifier = word and (word .. " ") or ""
        if filter == "" and #(payload.items or {}) == 0 and line:find("unavailable", 1, true) then
            empty = line
        elseif filter == UNTAGGED_FILTER then
            empty = "No " .. qualifier .. "untagged items."
        elseif filter ~= "" then
            empty = "No " .. qualifier .. "items tagged #" .. filter .. "."
        else
            empty = "No " .. qualifier .. "items."
        end
    end

    local clock_line = hero.date_short or ""
    if hero.clock and hero.clock ~= "" then
        clock_line = clock_line .. (clock_line ~= "" and " · " or "") .. hero.clock
        if hero.meridiem then clock_line = clock_line .. " " .. hero.meridiem end
    end

    local shopping_model = {
        badge = "BUY",
        title = "SHOPPING",
        clock_line = clock_line,
        groups = group_rows(page_rows),
        page = pages > 0 and page or 1,
        pages = pages,
        page_size = page_size,
        empty = empty,
        message = message,
        counts = {
            open = counts.open or 0, purchased = counts.purchased or 0,
            due_soon = counts.due_soon or 0, overdue = counts.overdue or 0,
            total = counts.total or 0,
        },
        totals = {
            currency = currency or "",
            open_minor = totals.open_minor or 0,
            purchased_minor = totals.purchased_minor or 0,
            total_minor = totals.total_minor or 0,
            unpriced_open = totals.unpriced_open or 0,
        },
        totals_line = (function()
            local parts = { tostring(counts.open or 0) .. " open" }
            local amount = shop_price(totals.open_minor or 0, currency, true)
            local unpriced = tonumber(totals.unpriced_open) or 0
            if amount then
                table.insert(parts, (unpriced > 0 and "~" or "") .. amount)
            end
            if unpriced > 0 then
                table.insert(parts, tostring(unpriced) .. " unpriced")
            end
            return table.concat(parts, " · ")
        end)(),
        truncated = payload.truncated and true or false,
        partial = payload.partial and true or false,
        visible_count = #rows,
        refreshing = hero.refreshing == true,
        total = #all_rows,
        longest = longest,
        rows_digest = rows_digest(rows),
        tags = chips,
        status_chips = status_chips,
        active_tag = filter,
        active_status = status_filter,
    }

    return {
        hero = hero,
        hint = hint,
        shopping = shopping_model,
        nav = { active = "shopping", tabs = { "dashboard", "todos", "shopping" } },
    }
end

return DashboardModel
