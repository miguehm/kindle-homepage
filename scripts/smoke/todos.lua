-- SPDX-License-Identifier: MIT
-- Smoke test: TODO'S view (Lua 5.1): model, nav, body, CRUD prompts and doc open.
local PLUGIN = (arg and arg[1] or ".") .. "/"

local SCREEN_W, SCREEN_H, SCROLLBAR = 1200, 1600, 12
local captured_shell, shown, dispatched, notices, scheduled = nil, 0, {}, {}, {}
local inputs, dialogs, confirms, viewers, tap_icons, datepickers = {}, {}, {}, {}, {}, {}
local action_dialogs, touch_menus = {}, {}
local writes = {}
local dirty_calls, body_updates, UIManager = {}, 0, nil

local function geom(o)
    o = o or {}
    if o.x == nil then o.x = 0 end
    if o.y == nil then o.y = 0 end
    function o:contains() return true end
    return o
end
local function size_of(widget)
    if type(widget.getSize) == "function" then return widget:getSize() end
    return { w = 0, h = 0 }
end

package.preload["device"] = function()
    return {
        screen = {
            scaleBySize = function(_, n) return math.floor(n * 2) end,
            getWidth = function() return SCREEN_W end,
            getHeight = function() return SCREEN_H end,
            getSize = function() return { w = SCREEN_W, h = SCREEN_H } end,
        },
        getPowerDevice = function()
            return { getCapacity = function() return 90 end, isCharging = function() return false end }
        end,
    }
end
package.preload["ui/network/manager"] = function()
    return { isConnected = function() return true end }
end
package.preload["gettext"] = function()
    return function(text) return text end
end
package.preload["ui/uimanager"] = function()
    UIManager = {
        show = function(_, w) shown = shown + 1; return w end,
        close = function() end,
        setDirty = function(_, w, how, region)
            dirty_calls[#dirty_calls + 1] = { widget = w, mode = how, region = region }
        end,
        forceRePaint = function() end,
        scheduleIn = function(_, delay, cb) table.insert(scheduled, cb) end,
    }
    return UIManager
end
package.preload["ui/widget/infomessage"] = function()
    local M = {}
    function M:new(o) notices[#notices + 1] = o.text; return o end
    return M
end
package.preload["ffi/blitbuffer"] = function()
    return dofile(PLUGIN .. "../scripts/smoke/blitbuffer_stub.lua")
end
package.preload["ui/font"] = function()
    return { getFace = function(name, size) return { name = name, size = size } end }
end
package.preload["ui/widget/widget"] = function()
    local Widget = {}
    Widget.__index = Widget
    function Widget:handleEvent() return false end
    function Widget:extend(o)
        o = o or {}; setmetatable(o, self); self.__index = self; return o
    end
    function Widget:new(o) o = self:extend(o); if o.init then o:init() end return o end
    function Widget:getSize() return self.dimen end
    function Widget:paintTo() end
    return Widget
end
package.preload["ui/geometry"] = function()
    local Geom = {}
    Geom.__index = Geom
    function Geom:new(o) return geom(o) end
    return Geom
end
package.preload["ui/gesturerange"] = function()
    return { new = function(_, o) return o end }
end
package.preload["ui/size"] = function()
    return { border = { window = 2 }, line = { thin = 1 } }
end
local TEXT_H = 14
package.preload["ui/widget/textwidget"] = function()
    local M = {}
    function M:new(o)
        o.text = tostring(o.text or "")
        o.getSize = function(self) return { w = math.min(#self.text * 6, 400), h = TEXT_H } end
        return o
    end
    return M
end
package.preload["ui/widget/textboxwidget"] = function()
    local M = {}
    function M:new(o)
        o.text = tostring(o.text or "")
        o.getSize = function(self) return { w = self.width, h = TEXT_H } end
        return o
    end
    return M
end
package.preload["ui/widget/linewidget"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return self.dimen end; return o end
    return M
end
package.preload["ui/widget/verticalspan"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return { w = 0, h = self.width } end; return o end
    return M
end
package.preload["ui/widget/horizontalspan"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return { w = self.width, h = 0 } end; return o end
    return M
end
package.preload["ui/widget/verticalgroup"] = function()
    local M = {}
    function M:new(o)
        o = o or {}
        function o:getSize()
            local w, h = 0, 0
            for _, child in ipairs(self) do
                local s = size_of(child)
                if s.w > w then w = s.w end
                h = h + s.h
            end
            return { w = w, h = h }
        end
        return o
    end
    return M
end
package.preload["ui/widget/horizontalgroup"] = function()
    local M = {}
    function M:new(o)
        o = o or {}
        function o:getSize()
            local w, h = 0, 0
            for _, child in ipairs(self) do
                local s = size_of(child)
                w = w + s.w
                if s.h > h then h = s.h end
            end
            return { w = w, h = h }
        end
        return o
    end
    return M
end
package.preload["ui/widget/iconwidget"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return { w = self.width or 24, h = self.height or 24 } end; return o end
    return M
end
package.preload["ui/widget/container/centercontainer"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return self.dimen end; return o end
    return M
end
package.preload["ui/widget/container/leftcontainer"] = function()
    local M = {}
    function M:new(o) o.getSize = function(self) return self.dimen end; return o end
    return M
end
package.preload["ui/widget/container/framecontainer"] = function()
    local M = {}
    function M:new(o)
        o.getSize = function(self)
            local s = size_of(self[1])
            local extra = 2 * ((self.bordersize or 0) + (self.padding or 0))
            return { w = s.w + extra, h = s.h + extra }
        end
        return o
    end
    return M
end
package.preload["ui/widget/container/inputcontainer"] = function()
    local M = {}
    function M:getSize() return self.dimen end
    function M:handleEvent() return false end
    function M:paintTo() end
    function M:extend(o)
        o = o or {}; setmetatable(o, self); self.__index = self; return o
    end
    function M:new(o)
        o = self:extend(o)
        inputs[#inputs + 1] = o
        if o.content_group then o.is_row = true end
        if o.icon or o.file then tap_icons[#tap_icons + 1] = o end
        if o.init then o:init() end
        return o
    end
    return M
end
package.preload["ui/widget/container/scrollablecontainer"] = function()
    local M = { getScrollbarWidth = function() return SCROLLBAR end }
    function M:new(o)
        o.getSize = function(self) return self.dimen end
        o.getCropRegion = function(self) return self.dimen end
        return o
    end
    return M
end
local region_updates = {}
package.preload["ui/shell"] = function()
    local M = {}
    function M:new(o)
        captured_shell = o
        shown = shown + 1
        local instance
        instance = {
            show = function() UIManager.setDirty(nil, instance, "full") end,
            request_close = function() end, _closing = false,
        }
        if o.header_factory then
            o.header = o.header_factory(SCREEN_W, instance)
        end
        local factory = o.body_factory
        o.body_factory = function(w, h, parent)
            o.body = factory(w, h, parent or instance)
            o.body.dialog = instance
            o.body.show_parent = instance
            instance.body = o.body
            return o.body
        end
        instance.update_regions = function(_, regions)
            region_updates[#region_updates + 1] = regions
            for _, region in ipairs(regions) do
                UIManager.setDirty(nil, instance, "ui", region)
            end
            return true
        end
        if factory then o.body_factory(SCREEN_W, SCREEN_H - 100, instance) end
        instance.update_body = function()
            body_updates = body_updates + 1
            local body = o.body_factory(SCREEN_W, SCREEN_H - 100, instance)
            local region = type(body.getCropRegion) == "function"
                and body:getCropRegion() or nil
            UIManager.setDirty(nil, instance, "ui", region)
            return true
        end
        return instance
    end
    return M
end
package.preload["ui/widget/dashboard_header"] = function()
    local M = {}
    function M:new(o)
        o.settings_button = { on_tap = o.on_settings }
        o.close_button = { on_tap = o.on_close }
        o.getSize = function() return { w = SCREEN_W, h = 100 } end
        return o
    end
    return M
end
package.preload["ui/widget/multiinputdialog"] = function()
    local M = {}
    function M:new(o)
        o.getFields = function()
            local out = {}
            for i, field in ipairs(o.fields or {}) do out[i] = field.text or "" end
            return out
        end
        o.input_fields = {}
        for i, field in ipairs(o.fields or {}) do
            o.input_fields[i] = {
                text = field.text or "",
                setText = function(self, value)
                    self.text = value
                    field.text = value
                end,
            }
        end
        dialogs[#dialogs + 1] = o
        return o
    end
    return M
end
package.preload["ui/widget/datetimewidget"] = function()
    local M = {}
    function M:new(o)
        datepickers[#datepickers + 1] = o
        o.onClose = function() end
        return o
    end
    return M
end
package.preload["ui/widget/textviewer"] = function()
    local M = {}
    function M:new(o)
        viewers[#viewers + 1] = o
        return o
    end
    return M
end
package.preload["ui/widget/confirmbox"] = function()
    local M = {}
    function M:new(o) confirms[#confirms + 1] = o; return o end
    return M
end
package.preload["ui/widget/buttondialog"] = function()
    local M = {}
    function M:new(o) action_dialogs[#action_dialogs + 1] = o; return o end
    return M
end
package.preload["ui/widget/touchmenu"] = function()
    local M = {}
    function M:new(o) touch_menus[#touch_menus + 1] = o; return o end
    return M
end
package.preload["lib/logger"] = function()
    return { info = function() end, warn = function() end, err = function() end }
end
package.preload["lib/refresh"] = function()
    return {
        new_budget = function() return {} end,
        is_in_progress = function() return false end,
    }
end
package.preload["lib/hnmd"] = function()
    return {
        base_url = function() return "https://example.com/v1" end,
        resolve_content_url = function(_, path) return "https://example.com" .. path end,
    }
end

local function due_date(offset)
    return os.date("!%Y-%m-%d", os.time() + offset * 86400)
end
local today_due, past_due = due_date(0), due_date(-2)

local state_payload = {
    schema_version = 2,
    counts = { open = 2, done = 1, total = 3, due_soon = 1, overdue = 1 },
    tags = {
        { tag = "casa", open = 1, done = 0, total = 1, due_soon = 1, overdue = 0 },
        { tag = "trabajo", open = 0, done = 1, total = 1, due_soon = 0, overdue = 0 },
    },
    truncated = false,
    items = {
        { id = "a1", title = "Comprar leche", tags = { "casa" }, details = "Llamar a la tienda", due_date = today_due, done = false, revision = 1 },
        { id = "b2", title = "Pagar alquiler", tags = {}, details = "", due_date = past_due, done = false, revision = 1 },
        { id = "c3", title = "Revisar correo", tags = { "trabajo" }, details = "", due_date = today_due, done = true, done_at = "2026-11-22T15:00:00Z", revision = 2 },
    },
}
local hierarchy_payload = {
    schema_version = 2,
    filter = { status = "all", sort = "position" },
    counts = { open = 3, done = 1, total = 4, due_soon = 0, overdue = 0 },
    tags = {
        { tag = "casa", open = 2, done = 0, total = 2, due_soon = 0, overdue = 0 },
        { tag = "trabajo", open = 0, done = 1, total = 1, due_soon = 0, overdue = 0 },
    },
    truncated = false,
    items = {
        { id = "p", title = "Proyecto", tags = { "casa" }, parent_id = nil, position = 0,
          children_total = 2, children_open = 1, children_done = 1, done = false, revision = 1 },
        { id = "c1", title = "Hija uno", tags = { "casa" }, parent_id = "p", position = 0,
          done = false, revision = 1 },
        { id = "c2", title = "Hija dos", tags = { "trabajo" }, parent_id = "p", position = 1,
          done = true, done_at = "2026-11-22T15:00:00Z", revision = 1 },
        { id = "q", title = "Otra raíz", tags = {}, parent_id = nil, position = 1,
          done = false, revision = 1 },
    },
}

local applied = 0
local active_payload = state_payload
package.preload["lib/todos_state"] = function()
    return {
        load = function()
            return { status = "ok", line = "TODO'S — 2 open, 1 done", payload = active_payload,
                     fetched_at = os.time(), stale = false }
        end,
        apply = function(_, _payload) applied = applied + 1 end,
        invalidate = function() end,
    }
end
package.preload["lib/todos"] = function()
    local function success(id, task)
        return { ok = true, status = 200,
                 task = task or { id = id or "new1", title = "Task", tags = {}, done = false, revision = 1 } }
    end
    -- Mirrors lib/todos.lua: server due counters are preserved, only
    -- deterministic open/done/total deltas are applied locally.
    local function merge(payload, action, task, id)
        payload = payload or {}
        local items, by_id = {}, {}
        for _, item in ipairs(payload.items or {}) do
            table.insert(items, item)
            by_id[item.id] = item
        end
        local d_open, d_done = 0, 0
        if action == "create" and task then
            if by_id[task.id] then
                for index, item in ipairs(items) do
                    if item.id == task.id then items[index] = task break end
                end
                if by_id[task.id].done ~= task.done then
                    if task.done then d_open, d_done = -1, 1 else d_open, d_done = 1, -1 end
                end
            else
                table.insert(items, task)
                if task.done then d_done = 1 else d_open = 1 end
            end
        elseif action == "update" and task then
            local old = by_id[task.id]
            for index, item in ipairs(items) do
                if item.id == task.id then items[index] = task break end
            end
            if old and old.done ~= task.done then
                if task.done then d_open, d_done = -1, 1 else d_open, d_done = 1, -1 end
            end
        elseif action == "move" and task then
            for index, item in ipairs(items) do
                if item.id == task.id then items[index] = task break end
            end
        elseif action == "delete" then
            for index, item in ipairs(items) do
                if item.id == tostring(id) then
                    if item.done then d_done = -1 else d_open = -1 end
                    table.remove(items, index)
                    break
                end
            end
        end
        local counts = {}
        for key, value in pairs(payload.counts or {}) do counts[key] = value end
        counts.open = (counts.open or 0) + d_open
        counts.done = (counts.done or 0) + d_done
        counts.total = (counts.total or 0) + d_open + d_done
        return { items = items, tags = payload.tags or {}, counts = counts,
                 truncated = false, partial = payload.partial and true or false }
    end
    return {
        valid_due_date = function(value)
            return value == nil or value == "" or type(value) == "string"
                and value:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil
        end,
        create = function(_, text, tags, details, due, opts)
            local parent_id = opts and opts.parent_id or nil
            table.insert(writes, { kind = "create", text = text, tags = tags, details = details, due = due,
                                   parent_id = parent_id })
            return success(nil, { id = "new1", title = text, tags = tags or {}, details = details,
                                  parent_id = parent_id, position = 0,
                                  children_total = 0, children_open = 0, children_done = 0,
                                  due_date = due, done = false, revision = 1 })
        end,
        update = function(_, id, patch)
            table.insert(writes, { kind = "update", id = id, patch = patch })
            local original = {}
            for _, item in ipairs(active_payload.items) do
                if item.id == id then
                    for k, v in pairs(item) do original[k] = v end
                    break
                end
            end
            if patch.text ~= nil then original.title = patch.text end
            if patch.tags ~= nil then original.tags = patch.tags end
            if patch.details ~= nil then original.details = patch.details end
            if patch.done ~= nil then original.done = patch.done end
            if patch.due_date ~= nil then
                original.due_date = patch.due_date ~= "" and patch.due_date or nil
            end
            original.revision = (original.revision or 1) + 1
            return success(id, original)
        end,
        delete_task = function(_, id) table.insert(writes, { kind = "delete", id = id }); return { ok = true, status = 204 } end,
        move = function(_, id, parent_id, position)
            table.insert(writes, { kind = "move", id = id, parent_id = parent_id, position = position })
            local original = {}
            for _, item in ipairs(active_payload.items) do
                if item.id == id then for k, v in pairs(item) do original[k] = v end break end
            end
            original.parent_id = parent_id
            original.position = position or 0
            original.revision = (original.revision or 1) + 1
            return success(id, original)
        end,
        merge_payload = merge,
        parse_tags = function(input)
            local out = {}
            if input == nil then return out, nil end
            for part in tostring(input):gmatch("[^%s,]+") do
                local tag = part:match("^#+(.+)$") or part
                table.insert(out, tag:lower())
            end
            return out, nil
        end,
    }
end
local store_calls = {}
package.preload["lib/article_store"] = function()
    return {
        new = function() return {
            ensure_local = function(_, _, item, o)
                table.insert(store_calls, { id = item.id, force = o and o.force })
                return { ok = true, md_path = "/tmp/todos.md", html_path = "/tmp/todos.html" }
            end,
            is_local = function() return true end,
            render_derived = function() return "/tmp/todos.html" end,
            load_md = function() return "" end,
            remove_ephemeral = function() end,
        } end,
    }
end

for _, name in ipairs({
    "ui/widget/infomessage", "ui/widget/textwidget", "ui/widget/textboxwidget",
    "ui/widget/linewidget", "ui/widget/verticalspan", "ui/widget/horizontalspan",
    "ui/widget/verticalgroup", "ui/widget/horizontalgroup", "ui/widget/iconwidget",
    "ui/widget/container/centercontainer", "ui/widget/container/leftcontainer",
    "ui/widget/container/framecontainer", "ui/widget/container/scrollablecontainer",
    "ui/widget/dashboard_header", "ui/widget/inputdialog", "ui/widget/confirmbox",
}) do
    local original = package.preload[name]
    package.preload[name] = function()
        local module = original()
        if type(module) == "table" and type(module.new) == "function" then
            local original_new = module.new
            module.new = function(...)
                local widget = original_new(...)
                if type(widget) == "table" and type(widget.handleEvent) ~= "function" then
                    widget.handleEvent = function() return false end
                end
                return widget
            end
        end
        return module
    end
end

local DashboardModel = dofile(PLUGIN .. "lib/dashboard_model.lua")
local TodosView = dofile(PLUGIN .. "ui/todos.lua")

local raw_state = {
    time = "14:00", date = "Sunday", battery = "Battery: 90%", network = "Network: connected",
    todos = { status = "ok", payload = state_payload, fetched_at = os.time(), line = "TODO'S" },
    refreshed_at = os.time(),
}
local model = DashboardModel.build_todos(raw_state, { task_rows = 6, todos_page = 1 })
assert(model.nav.active == "todos" and #model.nav.tabs == 3, "todos nav model wrong")
assert(model.todos.items[1].title == "Comprar leche" and model.todos.counts.open == 2, "todos model rows wrong")
assert(model.todos.items[1].details == "Llamar a la tienda", "details lost in model")
assert(#model.todos.tags == 4 and model.todos.tags[1].tag == "all"
    and model.todos.tags[1].label == "No filter", "tag chips missing")
assert(model.docs == nil, "the TASK LISTS card must be gone")
assert(model.todos.clock_line and model.todos.clock_line:find("2:00 PM", 1, true),
    "todos model must expose a small 12h date/time line")
local model_24h = DashboardModel.build_todos(raw_state, { task_rows = 6, clock_24h = true })
assert(model_24h.todos.clock_line:find("14:00", 1, true) ~= nil,
    "clock line must respect ui_clock_24h")
local updating_state = {}
for key, value in pairs(raw_state) do updating_state[key] = value end
updating_state.refreshing = true
local updating_model = DashboardModel.build_todos(updating_state, { clock_24h = true })
assert(updating_model.todos.refreshing == true
    and updating_model.todos.clock_line:find("Updating", 1, true) == nil,
    "the refresh state must reach the card header badge, not the clock line")
local filtered = DashboardModel.build_todos(raw_state, { task_rows = 6, tag_filter = "casa" })
assert(#filtered.todos.items == 1 and filtered.todos.items[1].title == "Comprar leche", "local tag filter failed")
local untagged = DashboardModel.build_todos(raw_state, { task_rows = 6, tag_filter = "__untagged__" })
assert(#untagged.todos.items == 1 and untagged.todos.items[1].title == "Pagar alquiler", "untagged filter failed")
local empty_state = {}
empty_state.todos = { line = "TODO'S unavailable.", payload = { counts = {}, items = {} } }
local empty_model = DashboardModel.build_todos(empty_state, {})
assert(empty_model.todos.empty == "TODO'S unavailable.", "empty model wrong")
local pending_model = DashboardModel.build_todos(raw_state, { task_rows = 6, status_filter = "open" })
assert(pending_model.todos.active_status == "open" and #pending_model.todos.items == 2,
    "pending status filter failed")
local done_model = DashboardModel.build_todos(raw_state, { task_rows = 6, status_filter = "done" })
assert(#done_model.todos.items == 1 and done_model.todos.items[1].title == "Revisar correo",
    "done status filter failed")
local done_row = done_model.todos.items[1]
assert(done_row.done_at == "2026-11-22T15:00:00Z", "done_at must reach the row")
assert(done_row.completed and #done_row.completed > 0, "done rows must expose a completion stamp")
assert(done_row.meta:find("Done " .. done_row.completed, 1, true) == 1,
    "done rows must lead with when they were completed: " .. tostring(done_row.meta))
local done_24h = DashboardModel.build_todos(raw_state, {
    task_rows = 6, status_filter = "done", clock_24h = true,
})
local done_12h = DashboardModel.build_todos(raw_state, {
    task_rows = 6, status_filter = "done", clock_24h = false,
})
assert(done_24h.todos.items[1].completed ~= done_12h.todos.items[1].completed,
    "the completion stamp must honour ui_clock_24h (row cache must key on it)")
assert(pending_model.todos.items[1].meta:find("Done ", 1, true) == nil,
    "open tasks must not show a completion stamp")
local legacy_state = { todos = { status = "ok", payload = {
    counts = { open = 0, done = 1, total = 1 }, tags = {},
    items = { { id = "old1", title = "Old task", tags = {}, done = true, revision = 1 } },
} } }
local legacy_model = DashboardModel.build_todos(legacy_state, { task_rows = 1 })
assert(legacy_model.todos.items[1].completed == nil
    and legacy_model.todos.items[1].meta == "—",
    "a done task without done_at must not invent a completion stamp")
assert(#pending_model.todos.status_chips == 5
    and pending_model.todos.status_chips[1].value == "open"
    and pending_model.todos.status_chips[2].value == "done"
    and pending_model.todos.status_chips[3].value == "all"
    and pending_model.todos.status_chips[4].value == "due_soon"
    and pending_model.todos.status_chips[5].value == "overdue", "status chips missing")
local soon_model = DashboardModel.build_todos(raw_state, { task_rows = 6, status_filter = "due_soon" })
assert(#soon_model.todos.items == 1 and soon_model.todos.items[1].id == "a1",
    "due_soon filter failed")
local overdue_model = DashboardModel.build_todos(raw_state, { task_rows = 6, status_filter = "overdue" })
assert(#overdue_model.todos.items == 1 and overdue_model.todos.items[1].id == "b2",
    "overdue filter failed")
local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
local today_t = os.date("!*t", os.time())
local due_label = tostring(today_t.day) .. " " .. MONTHS[today_t.month] .. " " .. tostring(today_t.year)
assert(soon_model.todos.items[1].meta:find("Due " .. due_label, 1, true) ~= nil,
    "due date must be rendered as 'Due D Mon YYYY' in the row meta: " .. soon_model.todos.items[1].meta)
assert(overdue_model.todos.items[1].meta:find("Overdue ", 1, true) ~= nil,
    "overdue tasks must say so in the row meta")
local window_model = DashboardModel.build_todos(raw_state, {
    task_rows = 1, task_offset = 1, todos_page = 2, todos_pages = 3,
    status_filter = "open",
})
assert(#window_model.todos.items == 1 and window_model.todos.items[1].id == "b2"
    and window_model.todos.page == 2 and window_model.todos.pages == 3,
    "the body window must slice by cursor, not by the fixed page grid")
local both_model = DashboardModel.build_todos(raw_state, {
    task_rows = 6, status_filter = "open", tag_filter = "casa",
})
assert(#both_model.todos.items == 1, "status and tag filters must combine")

local config = {
    get = function(_, key)
        local values = {
            hn_items_per_page = 6, ui_clock_24h = false, show_battery = true,
            show_network = true, refresh_budget_s = 20, ui_font_scale = 1.0,
            todos_include_tags = true, todos_due_soon_days = 3, todos_timezone = "",
        }
        return values[key]
    end,
}
local actions = {
    dispatch = function(_, id, ctx) table.insert(dispatched, { id = id, ctx = ctx }); return true end,
}
local article_doc
local article_view = {
    will_open_in_reader = function() return false end,
    show = function(_, doc) article_doc = doc end,
}
-- hnmd 2.0.0: one-level forest, progress and filtered-view promotion.
local hierarchy_state = { todos = { status = "ok", payload = hierarchy_payload, fetched_at = os.time() } }
local hierarchy_model = DashboardModel.build_todos(hierarchy_state, { task_rows = 10 })
assert(#hierarchy_model.todos.items == 4
    and hierarchy_model.todos.items[1].id == "p"
    and hierarchy_model.todos.items[2].id == "c1"
    and hierarchy_model.todos.items[3].id == "c2"
    and hierarchy_model.todos.items[4].id == "q", "hierarchy order wrong")
assert(hierarchy_model.todos.items[1].depth == 0
    and hierarchy_model.todos.items[2].depth == 1
    and hierarchy_model.todos.items[3].depth == 1
    and hierarchy_model.todos.items[4].depth == 0, "hierarchy depth wrong")
assert(hierarchy_model.todos.items[1].meta:find("1/2 subtasks", 1, true) ~= nil,
    "parent progress missing from row meta")
local hierarchy_open = DashboardModel.build_todos(hierarchy_state, { task_rows = 10, status_filter = "open" })
assert(#hierarchy_open.todos.items == 3 and hierarchy_open.todos.items[2].id == "c1"
    and hierarchy_open.todos.items[3].id == "q",
    "open filter must keep the open child under the parent")
local hierarchy_done = DashboardModel.build_todos(hierarchy_state, { task_rows = 10, status_filter = "done" })
assert(#hierarchy_done.todos.items == 1 and hierarchy_done.todos.items[1].id == "c2"
    and hierarchy_done.todos.items[1].depth == 0,
    "a done child whose open parent is filtered out must be promoted to a root")
local hierarchy_tag = DashboardModel.build_todos(hierarchy_state, { task_rows = 10, tag_filter = "trabajo" })
assert(#hierarchy_tag.todos.items == 1 and hierarchy_tag.todos.items[1].id == "c2"
    and hierarchy_tag.todos.items[1].depth == 0,
    "a filtered child without its parent must be promoted to a root")

-- In a scoped subtask list the manual position wins over Open/Done; the
-- latter is only a filter, not a section.
local mixed_payload = {
    schema_version = 2,
    filter = { status = "all", sort = "position" },
    counts = { open = 1, done = 1, total = 2 },
    tags = {},
    items = {
        { id = "mp", title = "Mixed parent", parent_id = nil, position = 0,
          children_total = 2, children_open = 1, children_done = 1, done = false, revision = 1 },
        { id = "open1", title = "Open child", parent_id = "mp", position = 1,
          done = false, revision = 1 },
        { id = "done1", title = "Done child", parent_id = "mp", position = 0,
          done = true, revision = 1 },
    },
}
local mixed_scope = DashboardModel.build_todos({
    todos = { status = "ok", payload = mixed_payload, fetched_at = os.time() },
}, {
    parent_id = "mp", status_filter = "all", task_rows = 10,
})
assert(#mixed_scope.todos.items == 2
    and mixed_scope.todos.items[1].id == "done1"
    and mixed_scope.todos.items[2].id == "open1",
    "scoped subtasks must follow position even when done/open are mixed")

local view = TodosView:new{
    config = config, paths = { article_md_path = function() return "/tmp/todos.md" end },
    actions = actions, article_view = article_view, plugin_dir = PLUGIN,
}

view:show({ allow_network = false })
assert(shown == 1 and captured_shell and captured_shell.title == "TODO'S", "todos shell missing")
assert(dirty_calls[#dirty_calls].widget == view.widget
    and dirty_calls[#dirty_calls].mode == "full", "opening must use one full refresh")
local repaints_before = #dirty_calls
local updates_before = body_updates
view:show({ state = view.last_state, allow_network = false })
assert(#dirty_calls == repaints_before and body_updates == updates_before,
    "an unchanged refresh must not repaint the screen")
assert(captured_shell.body.fits ~= nil, "todos body fit flag missing")
assert(captured_shell.body.fits == true, "todos body must fit without scrolling")
assert(captured_shell.body.filler == nil or (captured_shell.body.filler.width or 0) <= 0,
    "todos card must absorb the leftover viewport height")
local TodosCard = require("ui/widget/todos_card")
local pager_content = {
    { tag = "header" }, { tag = "row" }, { tag = "divider" }, { tag = "pager" },
    getSize = function() return { w = 10, h = 100 } end,
}
local pager_card = { fill_info = { border = 1, padding = 2, has_pager = true }, [1] = pager_content }
TodosCard.apply_fill(pager_card, 120)
assert(#pager_content == 5 and pager_content[3].width == 14 and pager_content[4].tag == "divider"
    and pager_content[5].tag == "pager" and pager_card.fill_info == nil,
    "divider + pager must stay bottom-anchored inside the filled card")
assert(#captured_shell.body.model.todos.status_chips == 5, "shell must show all five status chips")
assert(type(captured_shell.body.getCropRegion) == "function", "crop region missing")
assert(captured_shell.body.dialog and captured_shell.body.show_parent, "dialog wiring missing")
assert(captured_shell.body.model.nav.active == "todos", "active tab must be todos")
assert(captured_shell.body.model.todos.active_status == "open", "default status must be pending")
assert(#captured_shell.body.model.todos.items == 2, "default view must show only pending tasks")

local nav_cells = {}
for _, input in ipairs(inputs) do
    if input.name then nav_cells[#nav_cells + 1] = input end
end
assert(#nav_cells == 3, "expected 3 tabs, got " .. tostring(#nav_cells))
for _, cell in ipairs(nav_cells) do
    assert(type(cell.on_tap) == "function", "nav wiring wrong")
end
nav_cells[1]:onTapNavCell()
assert(dispatched[#dispatched].id == "nav" and dispatched[#dispatched].ctx.tab == "dashboard", "nav to dashboard failed")
assert(dispatched[#dispatched].ctx.from == "todos", "nav origin missing")
nav_cells[3]:onTapNavCell()
assert(dispatched[#dispatched].ctx.tab == "shopping", "the third tab must be SHOPPING")

local function glyph(text)
    for _, input in ipairs(inputs) do
        if input.text == text then return input end
    end
    return nil
end

local function icon(name)
    for _, widget in ipairs(tap_icons) do
        if widget.icon == name then return widget end
        if type(widget.file) == "string" and widget.file:find("/" .. name .. ".svg", 1, true) then
            return widget
        end
    end
    return nil
end

local function checkbox_for(checked)
    for _, input in ipairs(inputs) do
        if input.onTapCheckbox and input.checked == checked then return input end
    end
    return nil
end

local function chip(text)
    for _, input in ipairs(inputs) do
        if input.text == text then return input end
    end
    return nil
end

local refresh = nil
for _, widget in ipairs(tap_icons) do
    if type(widget.file) == "string" and widget.file:find("refresh.svg", 1, true) then
        refresh = widget
        break
    end
end
assert(refresh and type(refresh.on_tap) == "function" and refresh.icon == nil,
    "two-arrow refresh asset missing in TASKS header")
refresh:onTapIcon()
assert(dispatched[#dispatched].id == "refresh" and dispatched[#dispatched].ctx.source == "todos",
    "refresh button must dispatch refresh from todos")
assert(icon("book.opened") == nil, "tag chips must not render a book icon")
for _, widget in ipairs(tap_icons) do
    assert(not (type(widget.file) == "string" and widget.file:find("eye.svg", 1, true)),
        "rows must not ship a per-row details icon (the row opens the view)")
end

local status_done = chip("Done: 1")
assert(status_done and type(status_done.on_tap) == "function", "done status chip missing")
status_done:onTapChip()
assert(#captured_shell.body.model.todos.items == 1
    and captured_shell.body.model.todos.active_status == "done", "done filter failed")
chip("All: 3"):onTapChip()
assert(#captured_shell.body.model.todos.items == 3, "All status chip must show every task")
chip("Open: 2"):onTapChip()
assert(#captured_shell.body.model.todos.items == 2, "Open status chip must reset to open")
chip("Due soon: 1"):onTapChip()
assert(#captured_shell.body.model.todos.items == 1
    and captured_shell.body.model.todos.active_status == "due_soon", "due soon chip failed")
chip("Overdue: 1"):onTapChip()
assert(#captured_shell.body.model.todos.items == 1
    and captured_shell.body.model.todos.active_status == "overdue", "overdue chip failed")
chip("Open: 2"):onTapChip()

local casa_chip = chip("#casa: 1")
assert(casa_chip and type(casa_chip.on_tap) == "function", "tag chip missing")
assert(type(casa_chip.on_hold) == "function", "tag chip must support long press")
local updates_before_filter = body_updates
local repaints_before_filter = #dirty_calls
local regions_before_filter = #region_updates
local shells_before_filter = shown
casa_chip:onTapChip()
assert(#captured_shell.body.model.todos.items == 1, "chip must filter the task list")
assert(captured_shell.body.model.todos.active_tag == "casa", "chip must set the active tag")
assert(shown == shells_before_filter, "a filter change must reuse the open shell")
assert(body_updates == updates_before_filter + 1,
    "a filter change re-fits the rows: the body is rebuilt once, the shell is reused")
assert(#region_updates == regions_before_filter,
    "a re-fit rebuilds the body instead of swapping the chips/card sections")
assert(#dirty_calls > repaints_before_filter
    and dirty_calls[#dirty_calls].widget == view.widget
    and dirty_calls[#dirty_calls].mode == "ui" and dirty_calls[#dirty_calls].region ~= nil,
    "filter changes must repaint the body region without a full refresh")
assert(dirty_calls[#dirty_calls].region.h > 0
    and dirty_calls[#dirty_calls].region.h <= SCREEN_H - 100,
    "the filter repaint must stay inside the body")
-- Creating inside a tag filter seeds the Tags field with that tag so it never
-- has to be retyped; the Task field stays empty and the focus is unchanged.
local dialogs_before_seed = #dialogs
view:add_task()
local seeded_dialog = dialogs[dialogs_before_seed + 1]
assert(seeded_dialog and seeded_dialog:getFields()[2] == "casa",
    "creating inside #casa must prefill the Tags field")
assert(seeded_dialog:getFields()[1] == "", "the Task field must stay empty on create")
-- The "Untagged" pseudo-filter is not a tag: "__untagged__" fails the server's
-- TAG_PATTERN and would be rejected on save.
view.tag_filter = "__untagged__"
view:add_task()
assert(dialogs[#dialogs]:getFields()[2] == "",
    "the untagged pseudo-filter must not seed a tag")
view.tag_filter = "casa"
chip("No filter: 2"):onTapChip()
assert(#captured_shell.body.model.todos.items == 2, "No filter must clear the tag filter")
view:add_task()
assert(dialogs[#dialogs]:getFields()[2] == "",
    "No filter must leave the Tags field empty")

local plus = nil
for _, widget in ipairs(tap_icons) do
    if type(widget.file) == "string" and widget.file:find("plus.svg", 1, true) then
        plus = widget
        break
    end
end
assert(plus and type(plus.on_tap) == "function", "solid '+' add icon missing")
assert(plus.width >= 28, "add icon must stay larger than the row icons")
plus:onTapIcon()
local add_dialog = dialogs[#dialogs]
assert(add_dialog and type(add_dialog.getFields) == "function" and #add_dialog.fields == 4,
    "add modal must have four fields")
assert(add_dialog.fields[3].allow_newline == true, "details field must allow newlines")
assert(add_dialog.fields[4].hint == "YYYY-MM-DD", "due date field must document its format")
local due_row = add_dialog.buttons[2]
assert(#due_row == 5, "quick due presets and picker buttons missing")
due_row[1].callback()
assert(add_dialog:getFields()[4] == due_date(0), "Today preset must write a canonical date")
due_row[2].callback()
assert(add_dialog:getFields()[4] == due_date(1), "Tomorrow preset must write a canonical date")
due_row[3].callback()
assert(add_dialog:getFields()[4] == due_date(7), "+1 week preset must write a canonical date")
local pick_button = due_row[4]
assert(pick_button.text == "Pick…", "native date picker button missing")
pick_button.callback()
local picker = datepickers[#datepickers]
assert(picker and picker.year and picker.month and picker.day, "date picker must open with a valid date")
picker.callback({ year = 2027, month = 2, day = 3 })
assert(add_dialog:getFields()[4] == "2027-02-03", "picker must write a canonical due date")
picker.extra_callback(picker)
assert(add_dialog:getFields()[4] == "", "Clear must empty the due date")
add_dialog.fields[1].text = "Comprar pan #casa"
add_dialog.fields[2].text = "casa urgente"
add_dialog.fields[3].text = "En la panadería de la esquina"
add_dialog.fields[4].text = today_due
add_dialog.buttons[1][2].callback()
assert(writes[#writes].kind == "create" and writes[#writes].text == "Comprar pan #casa", "create not dispatched")
assert(writes[#writes].details == "En la panadería de la esquina", "create must send details")
assert(writes[#writes].due == today_due, "create must send the due date")
assert(writes[#writes].tags[1] == "casa" and writes[#writes].tags[2] == "urgente", "create must send tags")
assert(applied == 1, "write must apply locally")
assert(notices[#notices] == "Task added.", "create notice missing")
assert(#scheduled == 1, "create must defer one refresh outside the dialog callback")
local before_auto = #dispatched
scheduled[#scheduled]()
assert(#dispatched == before_auto + 1 and dispatched[#dispatched].id == "refresh"
    and dispatched[#dispatched].ctx.source == "todos"
    and dispatched[#dispatched].ctx.auto == true
    and dispatched[#dispatched].ctx.allow_network == true,
    "create must auto-refresh the TODO'S counters from the server")

local checkbox = checkbox_for(false)
assert(checkbox, "open-task checkbox missing")
assert(checkbox.dimen.w >= 96 and checkbox.dimen.h >= 96, "checkbox touch slot must be at least 48dp")
checkbox:onTapCheckbox()
assert(writes[#writes].kind == "update" and writes[#writes].patch.done == true, "toggle failed")
local done_checkbox = checkbox_for(true)
assert(done_checkbox, "done-task checkbox missing")
done_checkbox:onTapCheckbox()
assert(writes[#writes].patch.done == false, "untoggle failed")

local rows = {}
for _, input in ipairs(inputs) do
    if input.is_row then rows[#rows + 1] = input end
end
assert(#rows >= 3, "task rows missing")
local edit_icons = {}
for _, widget in ipairs(tap_icons) do
    if type(widget.file) == "string" and widget.file:find("/edit.svg", 1, true) then
        edit_icons[#edit_icons + 1] = widget
    end
end
assert(#edit_icons == #rows, "exactly one pencil per row; the row body must not add a details icon")

-- Read path: the row body opens the read-only view, never the editor.
local dialogs_before_view = #dialogs
local views_before_view = #viewers
rows[1]:onTapRow()
assert(#dialogs == dialogs_before_view, "tapping a row must not open the editor")
assert(#viewers == views_before_view + 1, "tapping a row must open the read-only view")
local viewed = viewers[#viewers]
assert(viewed.title == "Comprar leche", "the view must carry the row title")
assert(viewed.text:find(viewed.title, 1, true) == 1,
    "the view body must start with the full title (the window bar truncates it)")
assert(viewed.text:find("Status: Open", 1, true) ~= nil, "the view must show the status")
assert(viewed.text:find("#casa", 1, true) ~= nil, "the view must show the row meta line")
assert(viewed.text:find("Llamar a la tienda", 1, true) ~= nil, "the view must show the full note")

-- The read-only view of a completed task shows when it was completed.
view:view_task(done_row)
assert(viewers[#viewers].text:find(done_row.completed, 1, true) ~= nil,
    "the view must show when the task was completed")

-- A task without notes opens the same view with a placeholder, never a dead end.
local function latest_rows()
    local model = captured_shell.body.model.todos
    local wanted = #(model.items or {})
    local out = {}
    for index = #inputs, 1, -1 do
        if inputs[index].is_row then
            table.insert(out, 1, inputs[index])
            if #out == wanted then break end
        end
    end
    return out, model
end
local current_rows, current_model = latest_rows()
for index, item in ipairs(current_model.items or {}) do
    if tostring(item.details or "") == "" then
        current_rows[index]:onTapRow()
        assert(viewers[#viewers].title == item.title, "the empty-note view must identify the task")
        assert(viewers[#viewers].text:find("No notes.", 1, true) ~= nil,
            "the view must render a placeholder when there are no notes")
        break
    end
end

-- Write path: the pencil keeps the editor and its prefill.
icon("edit"):onTapIcon()
assert(dialogs[#dialogs].fields[1].text == "Comprar leche", "edit modal not prefilled")
assert(dialogs[#dialogs].fields[2].text == "casa", "tags not prefilled in modal")
assert(dialogs[#dialogs].fields[3].text == "Llamar a la tienda", "details not prefilled in modal")
assert(dialogs[#dialogs].fields[4].text == today_due, "due date not prefilled in modal")
dialogs[#dialogs].fields[1].text = "Comprar leche entera"
dialogs[#dialogs].fields[3].text = "Llamar a la tienda grande"
dialogs[#dialogs].buttons[1][2].callback()
assert(writes[#writes].patch.text == "Comprar leche entera", "rename failed")
assert(writes[#writes].patch.details == "Llamar a la tienda grande", "edit must send details")
assert(writes[#writes].patch.tags[1] == "casa", "rename must resend tags")
assert(writes[#writes].patch.due_date == nil, "unchanged due date must not be resent")

-- After a write the row view reflects the saved note.
local reread_rows = latest_rows()
reread_rows[1]:onTapRow()
assert(viewers[#viewers].text:find("Llamar a la tienda grande", 1, true) ~= nil,
    "the view must reflect the saved note")

icon("edit"):onTapIcon()
assert(dialogs[#dialogs].fields[3].text == "Llamar a la tienda grande", "edit icon must prefill details")
assert(dialogs[#dialogs].fields[4].text == today_due, "edit icon must prefill due date")
dialogs[#dialogs].fields[3].text = "nueva nota"
dialogs[#dialogs].buttons[1][2].callback()
assert(writes[#writes].patch.details == "nueva nota", "details patch failed")
assert(writes[#writes].patch.text == nil and writes[#writes].patch.tags == nil,
    "details-only save must not touch text or tags")

icon("edit"):onTapIcon()
dialogs[#dialogs].fields[2].text = ""
dialogs[#dialogs].buttons[1][2].callback()
assert(type(writes[#writes].patch.tags) == "table" and #writes[#writes].patch.tags == 0,
    "emptying the tags field must send an empty tag list")
assert(writes[#writes].patch.text == nil and writes[#writes].patch.details == nil,
    "clearing tags must not touch text or details")

local del = icon("delete")
assert(del, "delete button missing")
assert(del.dimen.w >= 96, "delete touch slot must be at least 48dp")
del:onTapIcon()
assert(confirms[#confirms] and type(confirms[#confirms].ok_callback) == "function", "delete confirmation missing")
confirms[#confirms].ok_callback()
assert(writes[#writes].kind == "delete" and writes[#writes].id == "a1", "delete failed")

view:handle_link("kh:todos:tagdoc:casa")
assert(store_calls[#store_calls].id == "todos-tag-casa" and store_calls[#store_calls].force == true,
    "per-tag markdown must be re-downloaded on open")
assert(article_doc and article_doc.kind == "todo" and article_doc.origin == "todos", "todo doc missing")
assert(type(article_doc.on_close) == "function", "todo doc close hook missing")

view:handle_link("kh:settings")
assert(dispatched[#dispatched].id == "settings", "settings link failed")
view:handle_link("kh:refresh")
assert(dispatched[#dispatched].id == "refresh" and dispatched[#dispatched].ctx.source == "todos", "refresh source wrong")

local function has_text(node, needle, seen)
    if type(node) ~= "table" or seen[node] then return false end
    seen[node] = true
    if type(node.text) == "string" and node.text:find(needle, 1, true) then return true end
    for _, child in pairs(node) do
        if has_text(child, needle, seen) then return true end
    end
    return false
end
assert(has_text(captured_shell.body, captured_shell.body.model.todos.clock_line, {}),
    "TASKS card must render the small clock/date line")

local function has_handle_event(node, seen)
    if type(node) ~= "table" or seen[node] then return true end
    seen[node] = true
    if type(node.getSize) == "function" then
        assert(type(node.handleEvent) == "function", "widget without handleEvent in tree")
    end
    for _, child in pairs(node) do has_handle_event(child, seen) end
    return true
end
has_handle_event(captured_shell.body, {})

local TodosBody = dofile(PLUGIN .. "ui/todos_body.lua")
local small_body = TodosBody.build(model, config, 600, 800, {
    show_parent = {}, plugin_dir = PLUGIN,
    on_status = function() end, on_tag = function() end, on_tag_doc = function() end,
    on_nav = function() end,
})
assert(small_body and small_body.dimen.h == 800
    and #small_body.model.todos.status_chips == 5,
    "todos body with five status chips must build at small scale")
assert(small_body.pagination and #small_body.pagination.breaks == 1
    and small_body.pagination.breaks[1].count == #small_body.model.todos.items,
    "a short list must fit on one page without spreading rows")

-- A screen with room for more rows must grow past the default six: sizing the
-- page on a hard-coded count is what left the card with a visible hole.
local many_items = {}
for index = 1, 12 do
    many_items[index] = {
        id = "many" .. tostring(index), title = "Task " .. tostring(index),
        tags = {}, details = "", done = false, revision = 1,
    }
end
local many_state = {
    time = "14:00", battery = "Battery: 90%", network = "Network: connected",
    todos = {
        status = "ok", line = "TODO'S", fetched_at = os.time(),
        payload = { counts = { open = 12, done = 0, total = 12 }, tags = {}, items = many_items },
    },
}
local function many_model(rows, worst_case, offset, page, pages)
    return DashboardModel.build_todos(many_state, {
        task_rows = rows, task_offset = offset, todos_page = page, todos_pages = pages,
        status_filter = "open", worst_case = worst_case,
    })
end
local grown_callbacks = {
    show_parent = {}, plugin_dir = PLUGIN, page = 1,
    on_status = function() end, on_tag = function() end, on_tag_doc = function() end,
    on_nav = function() end,
    model_for = many_model,
    model_window = function(offset, count, page, pages)
        return many_model(count, false, offset, page, pages)
    end,
}
local grown_body = TodosBody.build(many_model(6), config, SCREEN_W, SCREEN_H - 100, grown_callbacks)
assert(grown_body.fits == true, "a list with room for more rows must fit without scrolling")
assert(grown_body.rows > 6,
    "the page must grow past the default six rows, got " .. tostring(grown_body.rows))
assert(grown_body.filler == nil or (grown_body.filler.width or 0) <= 0,
    "the grown page must absorb the whole viewport")
assert(grown_body.card and grown_body.card.fill_info == nil, "the grown card must be filled")
assert(grown_body.pagination and #grown_body.pagination.breaks >= 2,
    "twelve short rows must pack into more than one page")
local first_break = grown_body.pagination.breaks[1]
assert(first_break.offset == 0 and first_break.count == grown_body.rows,
    "the first break must start at the cursor with the measured row count")

-- A page turn must reuse the cached breaks: no re-measure, same layout.
local turn_callbacks = {}
for key, value in pairs(grown_callbacks) do turn_callbacks[key] = value end
turn_callbacks.pagination = grown_body.pagination
turn_callbacks.page = 2
local second_break = grown_body.pagination.breaks[2]
local turned_body = TodosBody.build(
    many_model(second_break.count, false, second_break.offset, 2, #grown_body.pagination.breaks),
    config, SCREEN_W, SCREEN_H - 100, turn_callbacks)
assert(turned_body.rows == second_break.count and turned_body.probes == 0,
    "a page turn must reuse the cached breaks without measuring")

-- The view turns pages through the packed breaks: the shell is reused, the
-- card is swapped in place and no layout is re-measured.
local paged_view = TodosView:new{
    config = config, paths = { article_md_path = function() return "/tmp/todos.md" end },
    actions = actions, article_view = article_view, plugin_dir = PLUGIN,
}
paged_view:show({ state = many_state, allow_network = false })
assert(paged_view.model.todos.pages == #paged_view._pagination.breaks
    and paged_view.model.todos.pages >= 2, "the view must use the packed page count")
local first_id = paged_view.model.todos.items[1].id
local regions_before_turn = #region_updates
local probes_before_turn = captured_shell.body.probes
paged_view:_page_by(1)
assert(paged_view.todos_page == 2 and paged_view.model.todos.page == 2,
    "a page turn must advance the packed cursor")
assert(paged_view.model.todos.items[1].id ~= first_id,
    "the second packed page must start after the first page's rows")
assert(#region_updates == regions_before_turn + 1,
    "a page turn must repaint only the swapped card")
assert(captured_shell.body.probes == probes_before_turn,
    "a page turn must reuse the cached breaks without measuring")

-- The filler is a single block before the divider + pager: rows keep their
-- natural spacing and nothing is inserted between them.
local fill_content = {
    { tag = "header" }, { tag = "row1" }, { tag = "divider" }, { tag = "row2" },
    { tag = "divider" }, { tag = "row3" }, { tag = "divider" }, { tag = "pager" },
    getSize = function() return { w = 10, h = 100 } end,
}
local fill_card = {
    fill_info = { border = 1, padding = 2, has_pager = true },
    [1] = fill_content,
}
TodosCard.apply_fill(fill_card, 160)
assert(#fill_content == 9, "the fill must insert exactly one spacer")
assert(fill_content[7].width == 54, "the leftover must stay in one bottom block")
assert(fill_content[8].tag == "divider" and fill_content[9].tag == "pager",
    "the divider + pager pair must stay last after the fill")
assert(fill_card.fill_info == nil, "apply_fill must consume its info")

-- hnmd 2.0.0 UI: tree rows, progress, More menu, subtask create, move and
-- parent-delete guard.
active_payload = hierarchy_payload
local function count_more_icons()
    local n = 0
    for _, widget in ipairs(tap_icons) do
        if type(widget.file) == "string" and widget.file:find("more.svg", 1, true) then n = n + 1 end
    end
    return n
end
local more_before = count_more_icons()
local hview = TodosView:new{
    config = config, paths = { article_md_path = function() return "/tmp/todos.md" end },
    actions = actions, article_view = article_view, plugin_dir = PLUGIN,
}
hview.status_filter = "all"
hview:show({ allow_network = false })
assert(#hview.model.todos.items == 4 and hview.model.todos.items[2].depth == 1,
    "view must build the hierarchy forest")
assert(count_more_icons() >= more_before + 4, "each task row must offer a More icon")
local more_widget
for i = #tap_icons, 1, -1 do
    local widget = tap_icons[i]
    if type(widget.file) == "string" and widget.file:find("more.svg", 1, true) then
        more_widget = widget
        break
    end
end
assert(more_widget and type(more_widget.on_tap) == "function", "More row action is not wired")
more_widget:onTapIcon()
assert(action_dialogs[#action_dialogs] and action_dialogs[#action_dialogs].title == "Task actions",
    "More icon must open the task action dialog")
local hierarchy_rows = hview.model.todos.items
hview:view_task(hierarchy_rows[1])
assert(viewers[#viewers].text:find("Subtasks: 1/2 done", 1, true) ~= nil,
    "read-only view must show child progress")
assert(viewers[#viewers].text:find("Hija uno", 1, true) ~= nil
    and viewers[#viewers].text:find("Hija dos", 1, true) ~= nil,
    "read-only view must list subtasks")

hview:show_task_actions("p")
local parent_actions = action_dialogs[#action_dialogs]
assert(parent_actions and parent_actions.title == "Task actions", "parent action dialog missing")
local labels = {}
for _, row in ipairs(parent_actions.buttons or {}) do
    for _, button in ipairs(row or {}) do labels[#labels + 1] = button.text end
end
assert(#labels >= 2 and labels[1] == "Open subtasks (2)…" and labels[2] == "Add subtask…",
    "root must offer Open subtasks and Add subtask")

-- The scoped view reuses the normal TODO'S rows and includes done children.
hview.status_filter = "open"
local open_subtasks_action
for _, row in ipairs(parent_actions.buttons or {}) do
    for _, button in ipairs(row or {}) do
        if type(button.text) == "string" and button.text:find("Open subtasks", 1, true) then
            open_subtasks_action = button
        end
    end
end
assert(open_subtasks_action and type(open_subtasks_action.callback) == "function",
    "Open subtasks action is not wired")
open_subtasks_action.callback()
assert(hview.scope_parent == "p" and hview.model.todos.scoped == true
    and hview.model.todos.title == "SUBTASKS"
    and hview.model.todos.scope_title == "Proyecto",
    "scope must switch TODO'S to the parent's subtasks")
assert(#hview.model.todos.items == 2 and hview.model.todos.items[1].id == "c1"
    and hview.model.todos.items[2].id == "c2", "scope must include open and done children")
assert(hview.model.todos.items[2].done == true, "done children must stay visible in scope")
assert(#hview.model.todos.tags == 0, "scope must hide global tag chips")
assert(hview.model.todos.status_chips[1].count == 1
    and hview.model.todos.status_chips[2].count == 1
    and hview.model.todos.status_chips[3].count == 2,
    "scope status counters must use only the children")
local function action_buttons(id)
    hview:show_task_actions(id)
    local dialog = action_dialogs[#action_dialogs]
    local out = {}
    for _, row in ipairs(dialog.buttons or {}) do
        for _, button in ipairs(row or {}) do out[button.text] = button end
    end
    return out
end
local first_actions = action_buttons("c1")
assert(first_actions["Move up"] and first_actions["Move down"],
    "first sibling must show both move options")
assert(first_actions["Move up"].enabled == false
    and first_actions["Move down"].enabled == true,
    "first sibling must disable only Move up")
local last_actions = action_buttons("c2")
assert(last_actions["Move up"] and last_actions["Move down"],
    "last sibling must show both move options")
assert(last_actions["Move up"].enabled == true
    and last_actions["Move down"].enabled == false,
    "last sibling must disable only Move down")
local back_button
for i = #tap_icons, 1, -1 do
    local widget = tap_icons[i]
    if type(widget.file) == "string" and widget.file:find("prev.svg", 1, true) then
        back_button = widget
        break
    end
end
assert(back_button and type(back_button.on_tap) == "function", "scope back button missing")
hview:move_task_by("c2", -1)
assert(writes[#writes].kind == "move" and writes[#writes].id == "c2"
    and writes[#writes].parent_id == "p" and writes[#writes].position == 0,
    "a done child must be movable inside the scope")
hview:add_task()
local scoped_add = dialogs[#dialogs]
assert(scoped_add and scoped_add.title == "New subtask",
    "the + inside a scope must create a subtask")
assert(scoped_add:getFields()[2] == "casa",
    "a scoped + must prefill the parent's tags")
scoped_add.fields[1].text = "Hija desde scope"
scoped_add.buttons[1][2].callback()
assert(writes[#writes].kind == "create" and writes[#writes].parent_id == "p",
    "the scoped + must send parent_id")
back_button:onTapIcon()
assert(hview.scope_parent == nil and not hview.model.todos.scoped,
    "Back must restore the main TODO'S view")
assert(hview.status_filter == "open", "Back must restore the previous status filter")
hview.status_filter = "all"

hview:choose_parent("c1")
local parent_picker = touch_menus[#touch_menus]
assert(parent_picker and parent_picker.tab_item_table and parent_picker.tab_item_table[1],
    "parent picker menu missing")
local parent_items = parent_picker.tab_item_table[1]
local picked = false
for _, item in ipairs(parent_items) do
    if item.text == "Otra raíz" and type(item.callback) == "function" then
        item.callback()
        picked = true
        break
    end
end
assert(picked and writes[#writes].kind == "move" and writes[#writes].parent_id == "q",
    "parent picker must move the task")

hview:choose_parent("p")
assert(notices[#notices] == "Task has subtasks; delete them first.",
    "a parent with children cannot be moved under another task")

local inherited = hview:_subtask_tags(hview:get_task("p"))
assert(#inherited == 1 and inherited[1] == "casa",
    "a subtask must prefill the parent's tags")
hview.tag_filter = "trabajo"
inherited = hview:_subtask_tags(hview:get_task("p"))
assert(#inherited == 2 and inherited[1] == "casa" and inherited[2] == "trabajo",
    "parent tags must come before the active filter tag")
hview.tag_filter = nil

hview:add_subtask("p")
local subtask_dialog = dialogs[#dialogs]
assert(subtask_dialog and subtask_dialog.title == "New subtask", "subtask editor missing")
assert(subtask_dialog:getFields()[2] == "casa", "subtask tags must be prefilled in the editor")
subtask_dialog.fields[1].text = "Hija nueva"
subtask_dialog.buttons[1][2].callback()
assert(writes[#writes].kind == "create" and writes[#writes].parent_id == "p",
    "add subtask must create with parent_id")
assert(writes[#writes].tags and writes[#writes].tags[1] == "casa",
    "the prefilled parent tag must be sent explicitly")

local confirms_before = #confirms
local notices_before = #notices
hview:delete_task("p")
assert(#confirms == confirms_before, "parent delete must be blocked before confirmation")
assert(notices[#notices] == "Task has subtasks; delete them first.",
    "parent delete must explain that subtasks are required")

print("OK todos UI smoke: model=3 tasks nav=3 rows=" .. tostring(#rows)
    .. " grown=" .. tostring(grown_body.rows) .. " writes=" .. tostring(#writes)
    .. " hierarchy/more/move")
