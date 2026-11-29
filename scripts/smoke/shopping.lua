-- SPDX-License-Identifier: MIT
-- Smoke test: SHOPPING view (Lua 5.1): aisle grouping built from the JSON index
-- (contract 1.9.0 has no shopping Markdown), chips, totals, editor, writes,
-- bulk actions and tab switching.
local PLUGIN = (arg and arg[1] or ".") .. "/"

local SCREEN_W, SCREEN_H, SCROLLBAR = 1200, 1600, 12
local captured_shell, shown, dispatched, notices, scheduled = nil, 0, {}, {}, {}
local inputs, dialogs, button_dialogs, confirms, viewers, tap_icons, datepickers = {}, {}, {}, {}, {}, {}, {}
local writes = {}
local dirty_calls, body_updates, applied, UIManager = {}, 0, 0, nil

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
    function Widget:new(o) o = self:extend(o); if o.init then o:init() end; return o end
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
        function o:resetLayout() end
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
        function o:resetLayout() end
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
    function M:new(o) button_dialogs[#button_dialogs + 1] = o; return o end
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

local function due_date(offset)
    return os.date("!%Y-%m-%d", os.time() + offset * 86400)
end
local today_due, past_due = due_date(0), due_date(-2)

local state_payload = {
    schema_version = 1,
    generated_at = "2026-11-28T10:00:00Z",
    counts = { open = 4, purchased = 1, total = 5, due_soon = 1, overdue = 1 },
    totals = { currency = "MXN", open_minor = 560, purchased_minor = 110,
               total_minor = 670, unpriced_open = 1 },
    tags = {
        { tag = "frescos", open = 2, purchased = 1, total = 3, due_soon = 1, overdue = 1 },
        { tag = "limpieza", open = 1, purchased = 0, total = 1, due_soon = 0, overdue = 0 },
    },
    truncated = false,
    items = {
        { id = "a1", title = "Patatas", tags = { "frescos" }, details = "Las de bolsa",
          due_date = today_due, quantity = 2, unit = "kg", price_minor = 240,
          currency = "MXN", purchased = false, revision = 1 },
        { id = "b2", title = "Leche", tags = { "frescos", "urgente" }, details = "",
          due_date = past_due, quantity = 1, unit = "l", price_minor = 120,
          currency = "MXN", purchased = false, revision = 1 },
        { id = "d4", title = "Detergente", tags = { "limpieza" }, details = "",
          due_date = nil, quantity = 1, unit = "pack", price_minor = 200,
          currency = "MXN", purchased = false, revision = 1 },
        { id = "c3", title = "Pilas", tags = {}, details = "", due_date = nil,
          quantity = 4, unit = nil, price_minor = nil, currency = "MXN",
          purchased = false, revision = 1 },
        { id = "e5", title = "Tomate", tags = { "frescos" }, details = "",
          due_date = nil, quantity = 1, unit = nil, price_minor = 110,
          currency = "MXN", purchased = true, purchased_at = "2026-11-27T10:00:00Z",
          revision = 2 },
    },
}
package.preload["lib/shopping_state"] = function()
    return {
        load = function()
            return { status = "ok", line = "SHOPPING — 4 open, 1 purchased",
                     payload = state_payload, fetched_at = os.time(), stale = false }
        end,
        apply = function() applied = applied + 1 end,
        invalidate = function() end,
    }
end
package.preload["lib/shopping"] = function()
    local function success(item)
        return { ok = true, status = 200, item = item }
    end
    local function sorted_items()
        local out = {}
        for _, item in ipairs(state_payload.items) do out[#out + 1] = item end
        table.sort(out, function(x, y)
            if x.purchased ~= y.purchased then return not x.purchased end
            return tostring(x.id) < tostring(y.id)
        end)
        return out
    end
    return {
        create = function(_, fields)
            assert(fields.currency == nil, "create must not send currency")
            if fields.price_minor ~= nil then
                assert(fields.price_minor == math.floor(fields.price_minor),
                    "price_minor must be integer cents")
            end
            table.insert(writes, { kind = "create", fields = fields })
            return success({
                id = "new1", title = fields.text, tags = fields.tags or {},
                details = fields.details or "", due_date = fields.due_date,
                quantity = fields.quantity or 1, unit = fields.unit,
                price_minor = fields.price_minor, currency = "MXN",
                purchased = false, revision = 1,
            })
        end,
        bulk_create = function(_, items)
            table.insert(writes, { kind = "bulk_create", items = items })
            local out = {}
            for index, fields in ipairs(items) do
                out[index] = { id = "bulk" .. tostring(index), title = fields.text,
                    tags = {}, quantity = 1, purchased = false, revision = 1 }
            end
            return { ok = true, status = 200, items = out, created_count = #out }
        end,
        update = function(_, id, patch)
            assert(patch.currency == nil, "update must not send currency")
            table.insert(writes, { kind = "update", id = id, patch = patch })
            local item = {}
            for _, candidate in ipairs(state_payload.items) do
                if candidate.id == id then
                    for k, v in pairs(candidate) do item[k] = v end
                end
            end
            if patch.text ~= nil then item.title = patch.text end
            if patch.tags ~= nil then item.tags = patch.tags end
            if patch.details ~= nil then item.details = patch.details end
            if patch.due_date ~= nil then item.due_date = patch.due_date ~= "" and patch.due_date or nil end
            if patch.quantity ~= nil then item.quantity = patch.quantity end
            if patch.unit ~= nil then item.unit = patch.unit ~= "" and patch.unit or nil end
            if patch.price_minor ~= nil then
                item.price_minor = patch.price_minor ~= "" and patch.price_minor or nil
            end
            if patch.purchased ~= nil then item.purchased = patch.purchased end
            item.revision = (item.revision or 1) + 1
            return success(item)
        end,
        set_purchased = function(_, id, purchased)
            table.insert(writes, { kind = "toggle", id = id, purchased = purchased })
            local item = {}
            for _, candidate in ipairs(state_payload.items) do
                if candidate.id == id then
                    for k, v in pairs(candidate) do item[k] = v end
                end
            end
            item.purchased = purchased
            item.revision = (item.revision or 1) + 1
            return success(item)
        end,
        delete_item = function(_, id)
            table.insert(writes, { kind = "delete", id = id })
            return { ok = true, status = 204 }
        end,
        checkout = function(_, ids, purchased)
            table.insert(writes, { kind = "checkout", ids = ids, purchased = purchased })
            return { ok = true, status = 200,
                     result = { updated = ids, unchanged = {}, not_found = {} } }
        end,
        clear_purchased = function()
            table.insert(writes, { kind = "clear" })
            return { ok = true, status = 200, deleted_count = 1 }
        end,
        merge_payload = function(payload, mutation)
            table.insert(writes, { kind = "merge", target = mutation and mutation.kind })
            local out = {}
            for k, v in pairs(payload or {}) do out[k] = v end
            out.items = sorted_items()
            out.counts = out.counts or state_payload.counts
            return out
        end,
        sort_items = function(items) return items end,
        parse_tags = function(input)
            local out = {}
            if input == nil then return out, nil end
            for part in tostring(input):gmatch("[^%s,]+") do
                table.insert(out, (part:match("^#+(.+)$") or part):lower())
            end
            return out, nil
        end,
        parse_quantity = function(value)
            if value == nil then return nil end
            if type(value) == "number" then return value end
            local text = tostring(value):match("^%s*(.-)%s*$") or ""
            if text == "" then return nil end
            local n = tonumber((text:gsub(",", ".")))
            if not n then return nil, "invalid_quantity" end
            return n
        end,
        parse_price = function(value)
            if value == nil then return nil end
            if type(value) == "number" then return math.floor(value + 0.5) end
            local text = tostring(value):gsub(" ", ""):gsub(",", "."):gsub("€", "")
            if text == "" then return nil end
            local whole, frac = text:match("^(%d+)%.?(%d*)$")
            if not whole or #frac > 2 then return nil, "invalid_price" end
            return tonumber(whole) * 100 + tonumber((frac .. "00"):sub(1, 2))
        end,
        format_quantity = function(quantity, unit)
            local text = string.format("%.3f", tonumber(quantity) or 1):gsub("0+$", ""):gsub("%.$", "")
            if unit and unit ~= "" then return text .. " " .. unit end
            return text
        end,
        format_due = function(due) return due end,
        valid_unit = function(value)
            return value == nil or value == "" or tostring(value):match("^[a-z0-9]+$") ~= nil
        end,
        valid_due_date = function(value)
            return value == nil or value == ""
                or tostring(value):match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil
        end,
    }
end

for _, name in ipairs({
    "ui/widget/infomessage", "ui/widget/textwidget", "ui/widget/textboxwidget",
    "ui/widget/linewidget", "ui/widget/verticalspan", "ui/widget/horizontalspan",
    "ui/widget/verticalgroup", "ui/widget/horizontalgroup", "ui/widget/iconwidget",
    "ui/widget/container/centercontainer", "ui/widget/container/leftcontainer",
    "ui/widget/container/framecontainer", "ui/widget/container/scrollablecontainer",
    "ui/widget/dashboard_header", "ui/widget/inputdialog", "ui/widget/confirmbox",
    "ui/widget/buttondialog",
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
local ShoppingView = dofile(PLUGIN .. "ui/shopping.lua")

-- -- Model ---------------------------------------------------------------------

local raw_state = {
    time = "14:00", date = "Sunday", battery = "Battery: 90%", network = "Network: connected",
    shopping = { status = "ok", payload = state_payload, fetched_at = os.time(), line = "SHOPPING" },
    refreshed_at = os.time(),
}
local model = DashboardModel.build_shopping(raw_state, { item_rows = 6, shopping_page = 1 })
assert(model.nav.active == "shopping" and #model.nav.tabs == 3, "shopping nav model wrong")
assert(model.shopping.badge == "BUY" and model.shopping.title == "SHOPPING", "card header wrong")
assert(#model.shopping.groups == 3, "open items must group into three aisles")
assert(model.shopping.groups[1].label == "#frescos"
    and model.shopping.groups[2].label == "#limpieza"
    and model.shopping.groups[3].label == "Untagged", "aisle order wrong")
assert(#model.shopping.groups[1].items == 2 and model.shopping.groups[3].items[1].title == "Pilas",
    "group contents wrong")
local patatas = model.shopping.groups[1].items[1]
assert(patatas.meta:find("2 kg", 1, true) and patatas.meta:find("$2.40", 1, true),
    "row meta must show quantity/unit and price: " .. tostring(patatas.meta))
assert(model.shopping.totals_line == "4 open · ~$5.60 MXN · 1 unpriced",
    "totals line wrong: " .. tostring(model.shopping.totals_line))
assert(#model.shopping.status_chips == 5
    and model.shopping.status_chips[1].value == "open"
    and model.shopping.status_chips[2].value == "purchased"
    and model.shopping.status_chips[3].value == "all"
    and model.shopping.status_chips[4].value == "due_soon"
    and model.shopping.status_chips[5].value == "overdue", "status chips missing")
assert(model.shopping.tags[1].label == "No filter" and model.shopping.tags[1].tag == "all",
    "no-filter chip missing")
local frescos_chip, untagged_chip
for _, chip in ipairs(model.shopping.tags) do
    if chip.tag == "frescos" then frescos_chip = chip end
    if chip.tag == "__untagged__" then untagged_chip = chip end
end
assert(frescos_chip and frescos_chip.count == 2 and frescos_chip.can_open == false,
    "aisle chip counts wrong")
assert(untagged_chip and untagged_chip.count == 1, "untagged chip must be derived locally")

local all_model = DashboardModel.build_shopping(raw_state, { item_rows = 10, status_filter = "all" })
assert(#all_model.shopping.groups == 4
    and all_model.shopping.groups[4].label == "Purchased",
    "all filter must append the Purchased group last")
local purchased_row = all_model.shopping.groups[4].items[1]
assert(purchased_row.purchased_at == "2026-11-27T10:00:00Z", "purchased_at must reach the row")
assert(purchased_row.completed
    and purchased_row.meta:find("Bought " .. purchased_row.completed, 1, true) == 1,
    "purchased rows must lead with when they were bought: " .. tostring(purchased_row.meta))
assert(purchased_row.meta:find("$1.10", 1, true), "purchased rows must keep the price")
local purchased_24h = DashboardModel.build_shopping(raw_state, {
    item_rows = 10, status_filter = "purchased", clock_24h = true,
})
assert(purchased_24h.shopping.groups[1].items[1].completed ~= purchased_row.completed,
    "the purchase stamp must honour ui_clock_24h (row cache must key on it)")
assert(patatas.meta:find("Bought ", 1, true) == nil,
    "pending rows must not show a purchase stamp")

local purchased_model = DashboardModel.build_shopping(raw_state, {
    item_rows = 10, status_filter = "purchased",
})
assert(#purchased_model.shopping.groups == 1
    and purchased_model.shopping.groups[1].label == "Purchased", "purchased filter wrong")
local due_model = DashboardModel.build_shopping(raw_state, { item_rows = 10, status_filter = "due_soon" })
assert(due_model.shopping.visible_count == 1
    and due_model.shopping.groups[1].items[1].id == "a1", "due_soon filter failed")
local overdue_model = DashboardModel.build_shopping(raw_state, { item_rows = 10, status_filter = "overdue" })
assert(overdue_model.shopping.visible_count == 1
    and overdue_model.shopping.groups[1].items[1].meta:find("Overdue ", 1, true),
    "overdue filter/label failed")
local filtered_model = DashboardModel.build_shopping(raw_state, {
    item_rows = 10, status_filter = "all", tag_filter = "frescos",
})
assert(filtered_model.shopping.visible_count == 3
    and #filtered_model.shopping.groups == 2, "tag filter must keep only that aisle (+purchased)")
local window_model = DashboardModel.build_shopping(raw_state, {
    item_rows = 2, item_offset = 1, shopping_page = 2, shopping_pages = 3,
    status_filter = "all",
})
assert(window_model.shopping.page == 2 and window_model.shopping.pages == 3
    and #window_model.shopping.groups >= 1,
    "the body window must slice by cursor, not by the fixed page grid")
local paged_model = DashboardModel.build_shopping(raw_state, { item_rows = 2, status_filter = "all" })
assert(paged_model.shopping.pages == 3 and #paged_model.shopping.groups <= 2,
    "pagination must page items")
local empty_model = DashboardModel.build_shopping({
    shopping = { payload = { counts = {}, totals = {}, items = {} } },
}, {})
assert(empty_model.shopping.empty == "No open items.",
    "empty state wrong: " .. tostring(empty_model.shopping.empty))

-- -- View ----------------------------------------------------------------------

local config = {
    get = function(_, key)
        local values = {
            ui_clock_24h = false, show_battery = true, show_network = true,
            refresh_budget_s = 20, ui_font_scale = 1.0, shopping_due_soon_days = 3,
            shopping_timezone = "", shopping_ttl_minutes = 5, shopping_enabled = true,
        }
        return values[key]
    end,
}
local actions = {
    dispatch = function(_, id, ctx) table.insert(dispatched, { id = id, ctx = ctx }); return true end,
}
local view = ShoppingView:new{ config = config, paths = {}, actions = actions, plugin_dir = PLUGIN }

view:show({ allow_network = false })
assert(shown == 1 and captured_shell and captured_shell.title == "SHOPPING", "shopping shell missing")
assert(dirty_calls[#dirty_calls].widget == view.widget
    and dirty_calls[#dirty_calls].mode == "full", "opening must use one full refresh")
local repaints_before = #dirty_calls
local updates_before = body_updates
view:show({ state = view.last_state, allow_network = false })
assert(#dirty_calls == repaints_before and body_updates == updates_before,
    "an unchanged refresh must not repaint the screen")
assert(captured_shell.body.fits == true, "shopping body must fit without scrolling")
assert(captured_shell.body.model.shopping.groups[1].label == "#frescos",
    "shell must render the aisle groups")
assert(type(captured_shell.body.getCropRegion) == "function", "crop region missing")
assert(captured_shell.body.dialog and captured_shell.body.show_parent, "dialog wiring missing")

local nav_cells = {}
for _, input in ipairs(inputs) do
    if input.name then nav_cells[#nav_cells + 1] = input end
end
assert(#nav_cells == 3, "expected 3 tabs, got " .. tostring(#nav_cells))
local dispatched_before = #dispatched
nav_cells[3]:onTapNavCell()
assert(#dispatched == dispatched_before, "the active tab must not dispatch anything")
nav_cells[2]:onTapNavCell()
assert(dispatched[#dispatched].id == "nav" and dispatched[#dispatched].ctx.tab == "todos"
    and dispatched[#dispatched].ctx.from == "shopping", "nav to todos failed")

local function icon(name)
    for _, widget in ipairs(tap_icons) do
        if widget.icon == name then return widget end
        if type(widget.file) == "string" and widget.file:find("/" .. name .. ".svg", 1, true) then
            return widget
        end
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
assert(refresh and type(refresh.on_tap) == "function", "refresh icon missing in SHOPPING header")
refresh:onTapIcon()
assert(dispatched[#dispatched].id == "refresh"
    and dispatched[#dispatched].ctx.source == "shopping", "refresh must dispatch from shopping")

local more = nil
for _, widget in ipairs(tap_icons) do
    if type(widget.file) == "string" and widget.file:find("more.svg", 1, true) then
        more = widget
        break
    end
end
assert(more and type(more.on_tap) == "function", "more icon missing")
more:onTapIcon()
assert(#button_dialogs == 1 and #button_dialogs[1].buttons == 4,
    "the more menu must offer checkout, bulk add, clear and cancel")
assert(button_dialogs[1].buttons[1][1].text == "Mark all open as purchased"
    and button_dialogs[1].buttons[4][1].text == "Cancel", "more menu labels wrong")

-- Checkout of the listed open items.
button_dialogs[1].buttons[1][1].callback()
assert(confirms[#confirms] and confirms[#confirms].text:find("4", 1, true),
    "checkout must confirm the open count")
confirms[#confirms].ok_callback()
assert(writes[#writes - 1].kind == "checkout" or writes[#writes].kind == "checkout",
    "checkout not dispatched")
local checkout_write
for i = #writes, 1, -1 do
    if writes[i].kind == "checkout" then checkout_write = writes[i] break end
end
assert(checkout_write and #checkout_write.ids == 4 and checkout_write.purchased == true,
    "checkout must send every open id")

-- Clear purchased.
more:onTapIcon()
button_dialogs[#button_dialogs].buttons[3][1].callback()
assert(confirms[#confirms].text:find("1", 1, true), "clear must confirm the purchased count")
confirms[#confirms].ok_callback()
local cleared = false
for i = #writes, 1, -1 do
    if writes[i].kind == "clear" then cleared = true break end
end
assert(cleared, "clear purchased not dispatched")

-- Bulk add (one item per line).
more:onTapIcon()
button_dialogs[#button_dialogs].buttons[2][1].callback()
local bulk_dialog = dialogs[#dialogs]
assert(bulk_dialog and #bulk_dialog.fields == 1 and bulk_dialog.fields[1].allow_newline == true,
    "bulk add dialog must be a single multiline field")
bulk_dialog.fields[1].text = "Leche #frescos\nPan\n\nHuevos"
bulk_dialog.buttons[1][2].callback()
local bulk_write
for i = #writes, 1, -1 do
    if writes[i].kind == "bulk_create" then bulk_write = writes[i] break end
end
assert(bulk_write and #bulk_write.items == 3 and bulk_write.items[2].text == "Pan",
    "bulk add must send one item per non-empty line")
assert(notices[#notices] == "Items added.", "bulk add notice missing")

-- Status and aisle chips re-fit the rows (the filtered set can be shorter or
-- taller), so the body is rebuilt once inside the same shell and repainted
-- regionally instead of a full-screen refresh.
local updates_before = body_updates
local repaints_before = #dirty_calls
local regions_before = #region_updates
local shells_before = shown
chip("Purchased: 1"):onTapChip()
assert(captured_shell.body.model.shopping.active_status == "purchased"
    and #captured_shell.body.model.shopping.groups == 1, "purchased chip failed")
assert(shown == shells_before and body_updates == updates_before + 1,
    "a filter change must re-fit the rows without reopening the shell")
assert(#region_updates == regions_before,
    "a re-fit rebuilds the body instead of swapping the chips/card sections")
assert(#dirty_calls > repaints_before and dirty_calls[#dirty_calls].mode == "ui"
    and dirty_calls[#dirty_calls].region ~= nil,
    "filter changes must use a regional ui refresh, never a full repaint")
chip("Open: 4"):onTapChip()
local frescos = chip("#frescos: 2")
assert(frescos and type(frescos.on_tap) == "function", "aisle chip missing")
assert(frescos.on_hold == nil, "shopping chips must not offer a Markdown long press")
frescos:onTapChip()
assert(captured_shell.body.model.shopping.active_tag == "frescos", "aisle chip must filter")
-- Creating inside an aisle filter seeds the Tags field with that aisle; the
-- item name, quantity and price stay empty.
local dialogs_before_seed = #dialogs
view:add_item()
local seeded_dialog = dialogs[dialogs_before_seed + 1]
assert(seeded_dialog and seeded_dialog:getFields()[4] == "frescos",
    "creating inside #frescos must prefill the Tags field")
local seeded_fields = seeded_dialog:getFields()
assert(seeded_fields[1] == "" and seeded_fields[2] == "" and seeded_fields[3] == "",
    "a new item must not seed name, quantity or price")
view.tag_filter = "__untagged__"
view:add_item()
assert(dialogs[#dialogs]:getFields()[4] == "",
    "the untagged pseudo-filter must not seed an aisle")
view.tag_filter = "frescos"
chip("No filter: 4"):onTapChip()
assert(captured_shell.body.model.shopping.active_tag == "", "No filter must clear the aisle")
view:add_item()
assert(dialogs[#dialogs]:getFields()[4] == "",
    "No filter must leave the Tags field empty")

-- Add: five fields, due presets, note modal and create payload.
icon("plus"):onTapIcon()
local add_dialog = dialogs[#dialogs]
assert(add_dialog and #add_dialog.fields == 5, "add modal must have five fields")
assert(add_dialog.fields[2].hint == "2 kg or 2", "quantity hint missing")
assert(add_dialog.fields[5].hint == "YYYY-MM-DD", "due date field must document its format")
assert(#add_dialog.buttons[1] == 3 and add_dialog.buttons[1][2].text == "Note…",
    "note button missing")
local due_row = add_dialog.buttons[2]
assert(#due_row == 5, "quick due presets and picker buttons missing")
due_row[1].callback()
assert(add_dialog:getFields()[5] == due_date(0), "Today preset must write a canonical date")
due_row[3].callback()
assert(add_dialog:getFields()[5] == due_date(7), "+1 week preset must write a canonical date")
due_row[4].callback()
local picker = datepickers[#datepickers]
assert(picker and picker.year and picker.month and picker.day, "date picker must open")
picker.callback({ year = 2027, month = 2, day = 3 })
assert(add_dialog:getFields()[5] == "2027-02-03", "picker must write a canonical due date")
due_row[5].callback()
assert(add_dialog:getFields()[5] == "", "Clear must empty the due date")

add_dialog.buttons[1][2].callback()
local note_dialog = dialogs[#dialogs]
assert(note_dialog ~= add_dialog and #note_dialog.fields == 1
    and note_dialog.fields[1].allow_newline == true, "note modal missing")
note_dialog.fields[1].text = "En la panadería"
note_dialog.buttons[1][2].callback()
assert(notices[#notices] == "Note saved.", "note modal must confirm the save")

add_dialog.fields[1].text = "Pan de molde #frescos"
add_dialog.fields[2].text = "3 rebanadas"
add_dialog.fields[3].text = "1,50"
add_dialog.fields[4].text = "frescos urgente"
add_dialog.fields[5].text = today_due
add_dialog.buttons[1][3].callback()
local create_write
for i = #writes, 1, -1 do
    if writes[i].kind == "create" then create_write = writes[i] break end
end
assert(create_write, "create not dispatched")
assert(create_write.fields.text == "Pan de molde #frescos", "create text wrong")
assert(create_write.fields.quantity == 3 and create_write.fields.unit == "rebanadas",
    "quantity/unit not parsed")
assert(create_write.fields.price_minor == 150, "price not parsed to minor units")
assert(create_write.fields.tags[1] == "frescos" and create_write.fields.tags[2] == "urgente",
    "create tags missing")
assert(create_write.fields.details == "En la panadería", "note must be attached to the create")
assert(create_write.fields.due_date == today_due, "create due date missing")
assert(notices[#notices] == "Item added.", "create notice missing")
assert(applied >= 1, "write must apply locally")
assert(#scheduled >= 1, "write must defer one refresh")
local before_auto = #dispatched
scheduled[#scheduled]()
assert(#dispatched == before_auto + 1 and dispatched[#dispatched].id == "refresh"
    and dispatched[#dispatched].ctx.source == "shopping"
    and dispatched[#dispatched].ctx.auto == true, "write must auto-refresh the counters")

-- Toggle purchased from the checkbox.
local function checkbox_for(checked)
    for _, input in ipairs(inputs) do
        if input.onTapCheckbox and input.checked == checked then return input end
    end
    return nil
end
local checkbox = checkbox_for(false)
assert(checkbox and checkbox.dimen.w >= 96, "open-item checkbox missing")
checkbox:onTapCheckbox()
local toggle_write
for i = #writes, 1, -1 do
    if writes[i].kind == "toggle" then toggle_write = writes[i] break end
end
assert(toggle_write and toggle_write.purchased == true, "toggle failed")

-- Read path: the row body opens the read-only view; the pencil opens the
-- five-field editor. Only the diff is sent by the editor.
local rows = {}
for _, input in ipairs(inputs) do
    if input.is_row then rows[#rows + 1] = input end
end
assert(#rows >= 3, "item rows missing")
for _, widget in ipairs(tap_icons) do
    assert(not (type(widget.file) == "string" and widget.file:find("eye.svg", 1, true)),
        "rows must not ship a per-row details icon (the row opens the view)")
end
local edit_icons = {}
for _, widget in ipairs(tap_icons) do
    if type(widget.file) == "string" and widget.file:find("/edit.svg", 1, true) then
        edit_icons[#edit_icons + 1] = widget
    end
end
assert(#edit_icons == #rows, "exactly one pencil per item row")
local dialogs_before_view = #dialogs
local views_before_view = #viewers
rows[1]:onTapRow()
assert(#dialogs == dialogs_before_view, "tapping a row must not open the editor")
assert(#viewers == views_before_view + 1, "tapping a row must open the read-only view")
local viewed = viewers[#viewers]
assert(viewed.title == "Patatas", "the view must carry the item title")
assert(viewed.text:find(viewed.title, 1, true) == 1,
    "the item view body must start with the full title (the window bar truncates it)")
assert(viewed.text:find("Status: Pending", 1, true) ~= nil, "the item view must show the status")
assert(viewed.text:find("Aisle: #frescos", 1, true) ~= nil, "the item view must show the aisle")
assert(viewed.text:find("2 kg", 1, true) ~= nil, "the item view must show the quantity")
assert(viewed.text:find("Las de bolsa", 1, true) ~= nil, "the item view must show the full note")

-- The read-only view of a purchased item shows when it was bought.
view:view_item(purchased_row)
assert(viewers[#viewers].text:find(purchased_row.completed, 1, true) ~= nil,
    "the item view must show when it was bought")

-- An item without notes opens the same view with a placeholder.
local function latest_rows()
    local model = captured_shell.body.model.shopping
    local flat = {}
    for _, group in ipairs(model.groups or {}) do
        for _, item in ipairs(group.items or {}) do flat[#flat + 1] = item end
    end
    local out = {}
    for index = #inputs, 1, -1 do
        if inputs[index].is_row then
            table.insert(out, 1, inputs[index])
            if #out == #flat then break end
        end
    end
    return out, flat
end
local current_rows, current_items = latest_rows()
for index, item in ipairs(current_items) do
    if tostring(item.details or "") == "" then
        current_rows[index]:onTapRow()
        assert(viewers[#viewers].title == item.title, "the empty-note view must identify the item")
        assert(viewers[#viewers].text:find("No notes.", 1, true) ~= nil,
            "the item view must render a placeholder when there are no notes")
        break
    end
end

icon("edit"):onTapIcon()
local edit_dialog = dialogs[#dialogs]
assert(edit_dialog.fields[1].text == "Patatas", "edit modal must be prefilled")
assert(edit_dialog.fields[2].text == "2 kg", "quantity/unit not prefilled")
assert(edit_dialog.fields[3].text == "2.40", "price not prefilled")
assert(edit_dialog.fields[4].text == "frescos", "tags not prefilled")
assert(edit_dialog.fields[5].text == today_due, "due date not prefilled")
edit_dialog.fields[1].text = "Patatas nuevas"
edit_dialog.fields[2].text = "3 kg"
edit_dialog.fields[3].text = ""
edit_dialog.buttons[1][3].callback()
local update_write
for i = #writes, 1, -1 do
    if writes[i].kind == "update" then update_write = writes[i] break end
end
assert(update_write and update_write.patch.text == "Patatas nuevas", "rename failed")
assert(update_write.patch.tags[1] == "frescos", "text changes must resend tags")
assert(update_write.patch.quantity == 3 and update_write.patch.unit == nil,
    "quantity change missing (unchanged unit must not be resent)")
assert(update_write.patch.price_minor == "", "clearing the price must send an empty value")
assert(update_write.patch.due_date == nil, "unchanged due date must not be resent")

local del = icon("delete")
assert(del and del.dimen.w >= 96, "delete button missing")
del:onTapIcon()
assert(confirms[#confirms] and type(confirms[#confirms].ok_callback) == "function",
    "delete confirmation missing")
confirms[#confirms].ok_callback()
local deleted = false
for i = #writes, 1, -1 do
    if writes[i].kind == "delete" then deleted = true break end
end
assert(deleted, "delete failed")

view:handle_link("kh:settings")
assert(dispatched[#dispatched].id == "settings", "settings link failed")
view:handle_link("kh:refresh")
assert(dispatched[#dispatched].id == "refresh"
    and dispatched[#dispatched].ctx.source == "shopping", "refresh source wrong")
assert(view:handle_link("kh:shopping:tagdoc:casa") == false,
    "shopping must not expose a Markdown document link")

local function has_text(node, needle, seen)
    if type(node) ~= "table" or seen[node] then return false end
    seen[node] = true
    if type(node.text) == "string" and node.text:find(needle, 1, true) then return true end
    for _, child in pairs(node) do
        if has_text(child, needle, seen) then return true end
    end
    return false
end
assert(has_text(captured_shell.body, captured_shell.body.model.shopping.totals_line, {}),
    "SHOPPING card must render the totals line")
assert(has_text(captured_shell.body, "Patatas", {}), "item rows missing from the card")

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

local ShoppingBody = dofile(PLUGIN .. "ui/shopping_body.lua")
local small_body = ShoppingBody.build(model, config, 600, 800, {
    show_parent = {}, plugin_dir = PLUGIN,
    on_status = function() end, on_tag = function() end, on_nav = function() end,
})
assert(small_body and small_body.dimen.h == 800
    and #small_body.model.shopping.status_chips == 5,
    "shopping body must build at small scale")

-- A screen with room for more rows must grow past the default six.
local many_items = {}
for index = 1, 12 do
    many_items[index] = {
        id = "m" .. tostring(index), title = "Item " .. tostring(index),
        tags = { "pasillo" }, quantity = 1, purchased = false, revision = 1,
    }
end
local many_state = {
    time = "14:00", battery = "Battery: 90%", network = "Network: connected",
    shopping = {
        status = "ok", line = "SHOPPING", fetched_at = os.time(),
        payload = {
            currency_mode = "server",
            counts = { open = 12, purchased = 0, total = 12 },
            totals = { currency = "MXN", open_minor = 0, purchased_minor = 0,
                       total_minor = 0, unpriced_open = 12 },
            tags = {}, truncated = false, items = many_items,
        },
    },
}
local function many_model(rows, worst_case, offset, page, pages)
    return DashboardModel.build_shopping(many_state, {
        item_rows = rows, item_offset = offset, shopping_page = page,
        shopping_pages = pages, status_filter = "open", worst_case = worst_case,
    })
end
local grown_callbacks = {
    show_parent = {}, plugin_dir = PLUGIN, page = 1,
    on_status = function() end, on_tag = function() end, on_nav = function() end,
    model_for = many_model,
    model_window = function(offset, count, page, pages)
        return many_model(count, false, offset, page, pages)
    end,
}
local grown_body = ShoppingBody.build(many_model(6), config, SCREEN_W, SCREEN_H - 100,
    grown_callbacks)
assert(grown_body.fits == true, "a list with room for more rows must fit without scrolling")
assert(grown_body.rows > 6,
    "the page must grow past the default six rows, got " .. tostring(grown_body.rows))
assert(grown_body.filler == nil or (grown_body.filler.width or 0) <= 0,
    "the grown page must absorb the whole viewport")
assert(grown_body.card and grown_body.card.fill_info == nil, "the grown card must be filled")
assert(grown_body.pagination and #grown_body.pagination.breaks >= 2,
    "twelve short rows must pack into more than one page")

-- The view turns pages through the packed breaks: the shell is reused, the
-- card is swapped in place and no layout is re-measured.
local paged_view = ShoppingView:new{ config = config, paths = {}, actions = actions, plugin_dir = PLUGIN }
paged_view:show({ state = many_state, allow_network = false })
assert(paged_view.model.shopping.pages == #paged_view._pagination.breaks
    and paged_view.model.shopping.pages >= 2, "the view must use the packed page count")
local first_id = paged_view.model.shopping.groups[1].items[1].id
local regions_before_turn = #region_updates
local probes_before_turn = captured_shell.body.probes
paged_view:_page_by(1)
assert(paged_view.shopping_page == 2 and paged_view.model.shopping.page == 2,
    "a page turn must advance the packed cursor")
assert(paged_view.model.shopping.groups[1].items[1].id ~= first_id,
    "the second packed page must start after the first page's items")
assert(#region_updates == regions_before_turn + 1,
    "a page turn must repaint only the swapped card")
assert(captured_shell.body.probes == probes_before_turn,
    "a page turn must reuse the cached breaks without measuring")

-- The filler is a single block before the divider + pager: rows keep their
-- natural spacing and nothing is inserted between them.
local ShoppingCard = require("ui/widget/shopping_card")
local group_block = {
    { tag = "header" }, { tag = "row1" }, { tag = "divider" }, { tag = "row2" },
    getSize = function() return { w = 10, h = 100 } end,
}
local shop_content = { group_block, getSize = function() return { w = 10, h = 100 } end }
local shop_card = {
    fill_info = { border = 1, padding = 2, has_pager = false },
    [1] = shop_content,
}
ShoppingCard.apply_fill(shop_card, 160)
assert(#group_block == 4, "the fill must not touch the item rows")
assert(#shop_content == 2 and shop_content[2].width == 54,
    "the leftover must stay in one bottom block")
assert(shop_card.fill_info == nil, "apply_fill must consume its info")

print("OK shopping UI smoke: groups=4 chips=11 rows=" .. tostring(#rows)
    .. " grown=" .. tostring(grown_body.rows) .. " writes=" .. tostring(#writes))
