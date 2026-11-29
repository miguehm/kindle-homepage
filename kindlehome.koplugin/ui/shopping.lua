-- SPDX-License-Identifier: MIT
-- SHOPPING view: the shopping list rendered from the hnmd JSON index.
--
-- Contract 1.9.0 is JSON-only (the Markdown document and /shopping/top were
-- retired), so this view is the only representation: it groups pending items
-- by aisle, keeps the totals from the server and offers the same write
-- semantics as TODO'S (If-Match with the stored revision, idempotent creates,
-- bulk checkout and clear-purchased without If-Match).
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local TextViewer = require("ui/widget/textviewer")
local _ = require("gettext")

local DashboardModel = require("lib/dashboard_model")
local Logger = require("lib/logger")
local ListFit = require("lib/render/list_fit")
local Messages = require("ui/messages")
local Refresh = require("lib/refresh")
local Shopping = require("lib/shopping")
local ShoppingState = require("lib/shopping_state")
local ShoppingBody = require("ui/shopping_body")
local Shell = require("ui/shell")
local Status = require("lib/status")
local UiSignature = require("lib/ui_signature")
local DashboardHeader = require("ui/widget/dashboard_header")

local ShoppingView = {}

local MAX_DETAILS_BYTES = 1000
local MAX_BULK_ITEMS = 100

local function trim(value)
    return tostring(value or ""):match("^%s*(.-)%s*$") or ""
end

local function same_list(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then return false end
    local in_a, in_b = {}, {}
    for _, value in ipairs(a) do in_a[value] = true end
    for _, value in ipairs(b) do in_b[value] = true end
    for value in pairs(in_a) do if not in_b[value] then return false end end
    for value in pairs(in_b) do if not in_a[value] then return false end end
    return true
end

-- Deadlines are canonical YYYY-MM-DD. With shopping_timezone configured the
-- server interprets them in that zone, so presets follow the device's local
-- day (the Kindle clock must be set to the same zone); otherwise both sides
-- use UTC.
local function due_uses_local(config)
    return (config and config:get("shopping_timezone") or "") ~= ""
end

local function due_from_offset(config, days)
    return os.date(due_uses_local(config) and "%Y-%m-%d" or "!%Y-%m-%d",
        os.time() + days * 86400)
end

local function due_parts(value, config)
    local y, m, d = tostring(value or ""):match("^(%d+)%-(%d+)%-(%d+)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if y and m and d and y >= 1 and m >= 1 and m <= 12 and d >= 1 and d <= 31 then
        return y, m, d
    end
    local now = os.date(due_uses_local(config) and "*t" or "!*t")
    return now.year, now.month, now.day
end

-- "2 kg" / "2,5kg" / "2" -> quantity, unit. "" means "not provided".
local function split_quantity(value)
    local raw = trim(value)
    if raw == "" then return nil, nil end
    local qty_text, unit = raw:match("^([%d%s%.,]+)(.*)$")
    if not qty_text then return nil, nil, "invalid_quantity" end
    local quantity, err = Shopping.parse_quantity(qty_text)
    if err then return nil, nil, err end
    unit = trim(unit):lower()
    if unit == "" then return quantity, nil end
    if not Shopping.valid_unit(unit) then return nil, nil, "invalid_unit" end
    return quantity, unit
end

local function quantity_input(item)
    if not item or item.quantity == nil then return "" end
    return Shopping.format_quantity(item.quantity, item.unit)
end

-- Plain decimal without a currency symbol: the field is edited as text and
-- must stay parseable for any server currency (the symbol is display-only).
local function price_input(item)
    if not item or item.price_minor == nil then return "" end
    local minor = math.max(0, math.floor((tonumber(item.price_minor) or 0) + 0.5))
    return tostring(math.floor(minor / 100)) .. "." .. string.format("%02d", minor % 100)
end

function ShoppingView:new(opts)
    opts = opts or {}
    local ok_dt, DateTimeWidget = pcall(function() return require("ui/widget/datetimewidget") end)
    if not ok_dt then
        Logger.warn("shopping_view", "datetime_widget_unavailable", { err = tostring(DateTimeWidget) })
        DateTimeWidget = nil
    end
    local o = {
        config = opts.config,
        paths = opts.paths,
        actions = opts.actions,
        plugin_dir = opts.plugin_dir,
        widget = nil,
        shopping_page = 1,
        item_index = {},
        tag_index = {},
        tag_filter = nil,
        status_filter = "open",
        last_state = nil,
        refreshing = false,
        _refresh_scheduled = false,
        datetime_widget = DateTimeWidget,
    }
    setmetatable(o, self)
    self.__index = self
    return o
end

function ShoppingView:is_online()
    local ok, conn = pcall(function() return NetworkMgr:isConnected() end)
    return ok and conn and true or false
end

function ShoppingView:_index_payload(payload)
    self.item_index = {}
    self.tag_index = {}
    payload = payload or {}
    for _, item in ipairs(payload.items or {}) do
        if item.id then self.item_index[tostring(item.id)] = item end
    end
    for _, entry in ipairs(payload.tags or {}) do
        if entry.tag then self.tag_index[tostring(entry.tag)] = entry end
    end
end

function ShoppingView:show_notice(text)
    if not text or text == "" then return end
    UIManager:show(InfoMessage:new{ text = text, timeout = 4 })
end

function ShoppingView:load_sources(opts)
    local budget = opts.budget
        or Refresh.new_budget(self.config and self.config:get("refresh_budget_s") or 20)
    local allow_network = opts.allow_network
    if allow_network == nil then allow_network = self:is_online() end
    local ok_all, shopping = pcall(ShoppingState.load, self.config, self.paths, {
        allow_network = allow_network, budget = budget,
    })
    if not ok_all then
        Logger.err("shopping_view", "load_exception", { source = "shopping" })
        shopping = { status = "error", line = "SHOPPING unavailable.", error_kind = "exception" }
    end
    return shopping
end

function ShoppingView:build_state(opts)
    opts = opts or {}
    local date_str, time_str = Status.clock()
    local shopping = self:load_sources(opts)
    local state = {
        date = date_str,
        time = time_str,
        battery = Status.battery(self.config),
        network = Status.network(self.config),
        shopping = shopping,
        refreshed_at = shopping and shopping.fetched_at or nil,
        refreshing = opts.refreshing == true,
        show_battery = (not self.config) or self.config:get("show_battery"),
        show_network = (not self.config) or self.config:get("show_network"),
    }
    self.last_state = state
    local payload = shopping and shopping.payload or {}
    self:_index_payload(payload)
    Logger.info("shopping_view", "state_built", {
        shopping = shopping and shopping.status or "nil",
        items = #(payload.items or {}),
        tags = #(payload.tags or {}),
    })
    return state
end

function ShoppingView:_pick_due_date(dialog, set_due)
    local DateTimeWidget = self.datetime_widget
    if not DateTimeWidget then return end
    local fields = type(dialog.getFields) == "function" and dialog:getFields() or {}
    local year, month, day = due_parts(fields[5], self.config)
    local picker
    local function restore_keyboard()
        if type(dialog.onShowKeyboard) == "function" then dialog:onShowKeyboard() end
    end
    picker = DateTimeWidget:new{
        year = year,
        month = month,
        day = day,
        title_text = _("Set due date"),
        ok_text = _("Set"),
        extra_text = _("Clear"),
        extra_callback = function()
            set_due("")
            if picker and type(picker.onClose) == "function" then picker:onClose() end
            restore_keyboard()
        end,
        callback = function(value)
            set_due(string.format("%04d-%02d-%02d", value.year, value.month, value.day))
            restore_keyboard()
        end,
    }
    UIManager:show(picker)
end

-- Optional free-form note. Kept out of the item dialog so five visible fields
-- still fit above the keyboard on a Paperwhite.
function ShoppingView:_edit_note(current, on_save)
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Note"),
        fields = {
            {
                description = _("Note (optional)"),
                text = current or "",
                hint = _("Notes"),
                allow_newline = true,
            },
        },
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function() UIManager:close(dialog) end,
                },
                {
                    text = _("Save"),
                    is_enter_default = true,
                    callback = function()
                        local value = tostring((dialog:getFields() or {})[1] or "")
                        if #value > MAX_DETAILS_BYTES then
                            self:show_notice(Messages.for_kind("shopping_invalid_details"))
                            return
                        end
                        on_save(value)
                        UIManager:close(dialog)
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    if type(dialog.onShowKeyboard) == "function" then dialog:onShowKeyboard() end
    return dialog
end

-- fields: { text, tags, details, due_date, quantity, unit, price_minor }
-- `initial_tags` (optional) seeds the Tags field on create, when there is no
-- item yet; editing keeps the item's own tags.
function ShoppingView:prompt_item(title, item, on_save, initial_tags)
    item = item or {}
    local details_value = tostring(item.details or "")
    local dialog
    local function set_due(value)
        value = value or ""
        if dialog.input_fields and dialog.input_fields[5]
                and type(dialog.input_fields[5].setText) == "function" then
            dialog.input_fields[5]:setText(value)
        end
        dialog.fields[5].text = value
    end
    local due_row = {
        { text = _("Today"), callback = function() set_due(due_from_offset(self.config, 0)) end },
        { text = _("Tomorrow"), callback = function() set_due(due_from_offset(self.config, 1)) end },
        { text = _("+1 week"), callback = function() set_due(due_from_offset(self.config, 7)) end },
    }
    if self.datetime_widget then
        table.insert(due_row, { text = _("Pick…"), callback = function()
            self:_pick_due_date(dialog, set_due)
        end })
    end
    table.insert(due_row, { text = _("Clear"), callback = function() set_due("") end })

    local function save()
        local fields = dialog:getFields() or {}
        local text = trim(fields[1])
        local qty_raw = tostring(fields[2] or "")
        local price_raw = trim(fields[3])
        local tags_raw = tostring(fields[4] or "")
        local due = trim(fields[5])

        local quantity, unit, qty_err = split_quantity(qty_raw)
        if qty_err then
            self:show_notice(Messages.for_kind("shopping_" .. qty_err))
            return
        end
        local price = nil
        if price_raw ~= "" then
            local price_err
            price, price_err = Shopping.parse_price(price_raw)
            if price_err then
                self:show_notice(Messages.for_kind("shopping_invalid_price"))
                return
            end
        end
        local tags, tag_err = Shopping.parse_tags(tags_raw)
        if tag_err then
            self:show_notice(Messages.for_kind("shopping_invalid_tags"))
            return
        end
        if not Shopping.valid_due_date(due) then
            self:show_notice(Messages.for_kind("shopping_invalid_due_date"))
            return
        end
        local ok, msg = on_save({
            text = text,
            tags = tags,
            details = details_value,
            due_date = due,
            quantity = quantity,
            unit = unit,
            price_minor = price,
        })
        if ok == false then
            self:show_notice(msg)
            return
        end
        UIManager:close(dialog)
        if msg then self:show_notice(msg) end
    end

    local buttons = {
        {
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(dialog) end,
            },
            {
                text = _("Note…"),
                callback = function()
                    self:_edit_note(details_value, function(value)
                        details_value = value
                        self:show_notice(Messages.for_kind("shopping_note_saved"))
                    end)
                end,
            },
            {
                text = _("Save"),
                is_enter_default = true,
                callback = save,
            },
        },
    }
    table.insert(buttons, due_row)

    dialog = MultiInputDialog:new{
        title = title,
        fields = {
            {
                description = _("Item"),
                text = item.title or "",
                hint = _("Item name"),
            },
            {
                description = _("Quantity (optional)"),
                text = quantity_input(item),
                hint = _("2 kg or 2"),
            },
            {
                description = _("Price total (optional)"),
                text = price_input(item),
                hint = _("2.40"),
            },
            {
                description = _("Tags (optional)"),
                text = initial_tags or table.concat(item.tags or {}, " "),
                hint = _("Space or comma separated; #optional"),
            },
            {
                description = _("Due date (optional)"),
                text = item.due_date or "",
                hint = _("YYYY-MM-DD"),
            },
        },
        buttons = buttons,
    }
    UIManager:show(dialog)
    if type(dialog.onShowKeyboard) == "function" then dialog:onShowKeyboard() end
    return dialog
end

function ShoppingView:get_item(id)
    return self.item_index and self.item_index[tostring(id)] or nil
end

-- Apply the server response to the payload the user is looking at, so the
-- write is visible immediately and survives a failing next refresh. Counters
-- and totals receive deterministic deltas; due_soon/overdue stay authoritative
-- from the server and are replaced by the deferred refresh.
function ShoppingView:_apply_local(mutation)
    local state = self.last_state
    if not state or not state.shopping or not mutation then return end
    local merged = Shopping.merge_payload(state.shopping.payload, mutation)
    state.shopping.payload = merged
    state.shopping.line = string.format("SHOPPING — %d open, %d purchased",
        merged.counts.open or 0, merged.counts.purchased or 0)
    state.shopping.status = "ok"
    state.shopping.stale = false
    state.shopping.error_kind = nil
    state.shopping.message = nil
    state.shopping.fetched_at = os.time()
    state.refreshed_at = os.time()
    self:_index_payload(merged)
    if self.paths then pcall(ShoppingState.apply, self.paths, merged) end
end

function ShoppingView:schedule_refresh_after_write()
    if self._refresh_scheduled then return end
    self._refresh_scheduled = true
    local function run()
        self._refresh_scheduled = false
        if type(Refresh.is_in_progress) == "function" and Refresh.is_in_progress() then return end
        if not self:is_online() then return end
        Logger.info("shopping_view", "auto_refresh", { online = true })
        if self.actions then
            self.actions:dispatch("refresh", {
                source = "shopping", shopping = self, auto = true, allow_network = true,
            })
        else
            local ok, err = pcall(function() self:refresh({ allow_network = true }) end)
            if not ok then Logger.warn("shopping_view", "auto_refresh_failed", { err = tostring(err) }) end
        end
    end
    if type(UIManager.scheduleIn) == "function" then
        UIManager:scheduleIn(0.2, run)
    else
        run()
    end
end

function ShoppingView:apply_write(run, success_key, mutation, success_text)
    local ok, res = pcall(run)
    if not ok then
        Logger.err("shopping_view", "write_exception")
        self:show_notice(Messages.for_kind("shopping_write_failed"))
        return false
    end
    if not res.ok then
        self:show_notice(Messages.shopping_write(res))
        if res.error_kind == "revision_conflict" or res.error_kind == "precondition_required"
                or res.error_kind == "missing_revision" then
            -- Never silently overwrite a change made on another device: drop
            -- the stale local copy, reload from the server and ask the user to
            -- repeat the action with the fresh revision.
            Logger.warn("shopping_view", "write_conflict", {
                kind = res.error_kind, status = res.status, current_revision = res.current_revision,
            })
            if self.paths then pcall(ShoppingState.invalidate, self.paths) end
            self:refresh({ allow_network = true })
        elseif res.partial and (res.updated_count or 0) > 0 then
            -- A chunked checkout applied part of the list before failing.
            if self.paths then pcall(ShoppingState.invalidate, self.paths) end
            self:refresh({ allow_network = true })
        end
        return false
    end
    if mutation then
        if res.item then mutation.item = res.item end
        if res.result then
            mutation.updated = res.result.updated
            mutation.result = res.result
        end
        if res.items then mutation.items = res.items end
        self:_apply_local(mutation)
    end
    self:show_notice(success_text or Messages.for_kind(success_key))
    self:show({ state = self.last_state, allow_network = false })
    if mutation then self:schedule_refresh_after_write() end
    return true
end

-- A new item is born in the aisle the user is looking at: with "#frescos"
-- filtered the Tags field starts as "frescos"; "No filter" and the "Untagged"
-- pseudo-filter leave it empty.
function ShoppingView:_new_item_tags()
    return DashboardModel.filter_tag_seed(self.tag_filter, Shopping.parse_tags)
end

function ShoppingView:add_item()
    self:prompt_item(_("New item"), nil, function(fields)
        if fields.text == "" then return false, Messages.for_kind("shopping_invalid_text") end
        return self:apply_write(function()
            return Shopping.create(self.config, fields)
        end, "shopping_created", { kind = "create" }), nil
    end, self:_new_item_tags())
end

function ShoppingView:edit_item(id)
    local item = self:get_item(id)
    if not item then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    self:prompt_item(_("Edit item"), item, function(fields)
        if fields.text == "" then return false, Messages.for_kind("shopping_invalid_text") end
        local patch = {}
        if fields.text ~= tostring(item.title or "") then patch.text = fields.text end
        -- Always resend tags alongside text: the server must never reparse a
        -- title without an explicit tag list and drop the item's aisles.
        if patch.text ~= nil or not same_list(fields.tags, item.tags) then
            patch.tags = fields.tags
        end
        if fields.details ~= tostring(item.details or "") then patch.details = fields.details end
        if (fields.due_date or "") ~= tostring(item.due_date or "") then
            patch.due_date = fields.due_date or ""
        end
        local quantity = fields.quantity or 1
        if quantity ~= (tonumber(item.quantity) or 1) then patch.quantity = quantity end
        if (fields.unit or "") ~= (item.unit or "") then patch.unit = fields.unit or "" end
        if fields.price_minor ~= item.price_minor then
            patch.price_minor = fields.price_minor ~= nil and fields.price_minor or ""
        end
        if next(patch) == nil then
            return true, Messages.for_kind("shopping_no_changes")
        end
        return self:apply_write(function()
            return Shopping.update(self.config, id, patch, { revision = item.revision })
        end, "shopping_updated", { kind = "update" }), nil
    end)
end

function ShoppingView:toggle_item(id)
    local item = self:get_item(id)
    if not item then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local target = not (item.purchased and true or false)
    self:apply_write(function()
        return Shopping.set_purchased(self.config, id, target, { revision = item.revision })
    end, "shopping_updated", { kind = "toggle", id = id, item = item, purchased = target })
end

function ShoppingView:delete_item(id)
    local item = self:get_item(id)
    if not item then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local confirm
    confirm = ConfirmBox:new{
        text = _("Delete this item?"),
        ok_text = _("Delete"),
        cancel_text = _("Cancel"),
        ok_callback = function()
            UIManager:close(confirm)
            self:apply_write(function()
                return Shopping.delete_item(self.config, id, { revision = item.revision })
            end, "shopping_deleted", { kind = "delete", id = id, item = item })
        end,
    }
    UIManager:show(confirm)
end

-- Read-only view opened by tapping a row. Always renders something: the full
-- title (the window title bar truncates long ones), status, aisle (pending
-- items), the same meta line the row shows and the full note (or "No notes.").
-- Editing stays behind the pencil icon.
function ShoppingView:view_item(row)
    if type(row) ~= "table" or not row.id then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local title = tostring(row.title or "")
    if title == "" then title = _("Item") end
    local lines = { title, "" }
    table.insert(lines, row.purchased and _("Status: Purchased") or _("Status: Pending"))
    if not row.purchased then
        local group = tostring(row.group_label or "")
        if group ~= "" then table.insert(lines, string.format(_("Aisle: %s"), group)) end
    end
    local meta = tostring(row.meta or "")
    if meta ~= "" then table.insert(lines, meta) end
    table.insert(lines, "")
    local details = tostring(row.details or "")
    table.insert(lines, details ~= "" and details or _("No notes."))
    UIManager:show(TextViewer:new{
        title = title,
        text = table.concat(lines, "\n"),
    })
end

function ShoppingView:_open_items()
    local state = self.last_state
    local payload = state and state.shopping and state.shopping.payload or {}
    local ids = {}
    for _, item in ipairs(payload.items or {}) do
        if not item.purchased then table.insert(ids, item.id) end
    end
    return ids
end

function ShoppingView:checkout_open()
    local ids = self:_open_items()
    if #ids == 0 then
        self:show_notice(Messages.for_kind("shopping_empty"))
        return
    end
    local confirm
    confirm = ConfirmBox:new{
        text = string.format(_("Mark %d open item(s) as purchased?"), #ids),
        ok_text = _("Mark purchased"),
        cancel_text = _("Cancel"),
        ok_callback = function()
            UIManager:close(confirm)
            self:apply_write(function()
                return Shopping.checkout(self.config, ids, true)
            end, "shopping_checked_out", { kind = "checkout", purchased = true })
        end,
    }
    UIManager:show(confirm)
end

function ShoppingView:clear_purchased()
    local state = self.last_state
    local counts = state and state.shopping and state.shopping.payload
        and state.shopping.payload.counts or {}
    local count = tonumber(counts.purchased) or 0
    if count == 0 then
        self:show_notice(_("No purchased items."))
        return
    end
    local confirm
    confirm = ConfirmBox:new{
        text = string.format(_("Delete %d purchased item(s)?"), count),
        ok_text = _("Delete"),
        cancel_text = _("Cancel"),
        ok_callback = function()
            UIManager:close(confirm)
            self:apply_write(function()
                return Shopping.clear_purchased(self.config)
            end, "shopping_cleared", { kind = "clear" })
        end,
    }
    UIManager:show(confirm)
end

-- One item per line; hashtags are parsed by the server, so a pasted list works.
function ShoppingView:add_several()
    local dialog
    dialog = MultiInputDialog:new{
        title = _("Add items"),
        fields = {
            {
                description = _("One item per line"),
                text = "",
                hint = _("Milk #frescos"),
                allow_newline = true,
            },
        },
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function() UIManager:close(dialog) end,
                },
                {
                    text = _("Add"),
                    is_enter_default = true,
                    callback = function()
                        local raw = tostring((dialog:getFields() or {})[1] or "")
                        local items = {}
                        for line in raw:gmatch("[^\r\n]+") do
                            local text = trim(line)
                            if text ~= "" and #items < MAX_BULK_ITEMS then
                                items[#items + 1] = { text = text }
                            end
                        end
                        if #items == 0 then
                            self:show_notice(Messages.for_kind("shopping_invalid_text"))
                            return
                        end
                        UIManager:close(dialog)
                        self:apply_write(function()
                            return Shopping.bulk_create(self.config, items)
                        end, "shopping_bulk_created", { kind = "bulk_create" })
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    if type(dialog.onShowKeyboard) == "function" then dialog:onShowKeyboard() end
    return dialog
end

function ShoppingView:show_actions()
    local dialog
    dialog = ButtonDialog:new{
        title = _("SHOPPING actions"),
        buttons = {
            {
                {
                    text = _("Mark all open as purchased"),
                    callback = function() UIManager:close(dialog); self:checkout_open() end,
                },
            },
            {
                {
                    text = _("Add several items…"),
                    callback = function() UIManager:close(dialog); self:add_several() end,
                },
            },
            {
                {
                    text = _("Clear purchased"),
                    callback = function() UIManager:close(dialog); self:clear_purchased() end,
                },
            },
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function() UIManager:close(dialog) end,
                },
            },
        },
    }
    UIManager:show(dialog)
    return dialog
end

function ShoppingView:set_tag_filter(tag)
    tag = tostring(tag or "")
    if tag == "all" then tag = "" end
    self.tag_filter = tag ~= "" and tag or nil
    self.shopping_page = 1
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

function ShoppingView:set_status_filter(status)
    status = tostring(status or "open")
    if status ~= "open" and status ~= "purchased" and status ~= "all"
            and status ~= "due_soon" and status ~= "overdue" then
        status = "open"
    end
    self.status_filter = status
    self.shopping_page = 1
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

function ShoppingView:handle_link(uri)
    uri = tostring(uri or "")
    if uri == "kh:refresh" then
        if self.actions then
            self.actions:dispatch("refresh", { source = "shopping", shopping = self, user_initiated = true })
        else
            self:refresh({ allow_network = false, reset_page = true })
        end
        return true
    elseif uri == "kh:close" then
        if self.actions then
            self.actions:dispatch("close", { source = "shopping", shopping = self })
        else
            self:close()
        end
        return true
    elseif uri == "kh:settings" then
        if self.actions then
            self.actions:dispatch("settings", { source = "shopping", shopping = self })
        end
        return true
    end

    local tab = uri:match("^kh:nav:(.+)$")
    if tab then
        if tab == "shopping" then return true end
        if self.actions then
            self.actions:dispatch("nav", { from = "shopping", tab = tab })
        else
            self:show_notice(Messages.for_kind("coming_soon", "Coming soon."))
        end
        return true
    end

    local cmd, arg = uri:match("^kh:shopping:([%w_%-]+):?([%w_%-]*)$")
    if cmd == "add" then self:add_item(); return true end
    if cmd == "actions" then self:show_actions(); return true end
    if cmd == "toggle" and arg ~= "" then self:toggle_item(arg); return true end
    if cmd == "edit" and arg ~= "" then self:edit_item(arg); return true end
    if cmd == "delete" and arg ~= "" then self:delete_item(arg); return true end
    if cmd == "tag" and arg ~= "" then self:set_tag_filter(arg); return true end
    if cmd == "status" and arg ~= "" then self:set_status_filter(arg); return true end

    Logger.warn("shopping_view", "unknown_link", { uri = uri })
    return false
end

function ShoppingView:_teardown()
    local widget = self.widget
    if not widget then return end
    self.widget = nil
    widget._closing = true
    widget.on_close = nil
    widget.on_back = nil
    pcall(function() UIManager:close(widget) end)
end

function ShoppingView:set_shopping_page(page)
    local n = tonumber(page) or 1
    if n < 1 then n = 1 end
    self.shopping_page = n
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

function ShoppingView:set_refreshing(refreshing)
    self.refreshing = refreshing and true or false
    if not self.widget or not self.last_state then return end
    local state = {}
    for k, v in pairs(self.last_state) do state[k] = v end
    state.refreshing = self.refreshing
    self:show({ state = state, allow_network = false })
end

function ShoppingView:_shell_close()
    self.widget = nil
    if self.actions then
        self.actions:dispatch("close", { source = "shopping", shopping = self })
    end
end

-- Model for the current state. `rows` is the item count the body packed for
-- the current page (nil before the first layout); `offset` is its 0-based
-- cursor in the filtered list and `pages` the packed page count. Without them
-- the model falls back to the fixed page_size grid used by the smokes.
function ShoppingView:_build_model(rows, offset, page, pages)
    local clock_24h = self.config and self.config:get("ui_clock_24h") == true
    return DashboardModel.build_shopping(self.last_state, {
        now = os.time(),
        clock_24h = clock_24h,
        item_rows = rows,
        item_offset = offset,
        shopping_page = page or self.shopping_page,
        shopping_pages = pages,
        tag_filter = self.tag_filter,
        status_filter = self.status_filter,
        due_days = self.config and self.config:get("shopping_due_soon_days") or nil,
        use_local = due_uses_local(self.config),
    })
end

-- As with the dashboard and TODO'S, signatures cover the painted (formatted)
-- model per section, so unchanged refreshes cost no screen update and a page
-- turn swaps only the card. A filter change also changes the fitted row count,
-- so it rebuilds the body once in place (regional "ui" refresh, never "full").
function ShoppingView:_section_signatures(model)
    local shopping = model.shopping or {}
    local card = {}
    for k, v in pairs(shopping) do
        if k ~= "tags" and k ~= "status_chips" then card[k] = v end
    end
    return {
        hint = model.hint or "",
        filters = UiSignature.of({ tags = shopping.tags, status = shopping.status_chips }),
        card = UiSignature.of(card),
        layout = table.concat({ shopping.total or 0, shopping.visible_count or 0,
            shopping.longest or 0, shopping.rows_digest or 0,
            shopping.active_tag or "", shopping.active_status or "",
            shopping.message and 1 or 0, shopping.truncated and 1 or 0,
            shopping.partial and 1 or 0 }, ":"),
        nav = UiSignature.of(model.nav),
    }
end

function ShoppingView:_signature(sections)
    return UiSignature.of(sections)
end

function ShoppingView:_record_paint()
    self._painted_sections = self:_section_signatures(self.model)
    self._painted_signature = self:_signature(self._painted_sections)
end

function ShoppingView:_state_for_show(opts)
    local state
    if opts.state then
        state = {}
        for k, v in pairs(opts.state) do state[k] = v end
    elseif opts.reuse_state and self.last_state then
        -- Returning from another tab: only the clock line can have changed.
        state = {}
        for k, v in pairs(self.last_state) do state[k] = v end
        state.date, state.time = Status.clock()
        state.refresh_hint = nil
    else
        state = self:build_state(opts)
    end
    if opts.refreshing ~= nil then state.refreshing = opts.refreshing == true end
    self.refreshing = state.refreshing == true
    if opts.refresh_hint then state.refresh_hint = opts.refresh_hint end
    self.last_state = state
    return state
end

-- The model clamps an out-of-range page after a payload change; mirror it in
-- the view after both a full rebuild and an in-place body swap.
function ShoppingView:_sync_page(model)
    local shopping_model = model and model.shopping
    if shopping_model and shopping_model.page then
        self.shopping_page = shopping_model.page
    end
end

function ShoppingView:_page_by(delta)
    local pages = self.model and self.model.shopping and self.model.shopping.pages or 0
    if pages < 2 then return end
    self:set_shopping_page(((self.shopping_page - 1 + delta) % pages) + 1)
end

function ShoppingView:_body_callbacks(parent)
    return {
        show_parent = parent,
        plugin_dir = self.plugin_dir,
        page = self.shopping_page,
        pagination = self._pagination,
        model_for = function(rows) return self:_build_model(rows) end,
        model_window = function(offset, count, page, pages)
            return self:_build_model(count, offset, page, pages)
        end,
        on_refresh = function() self:handle_link("kh:refresh") end,
        on_add = function() self:handle_link("kh:shopping:add") end,
        on_more = function() self:handle_link("kh:shopping:actions") end,
        on_toggle = function(id) self:handle_link("kh:shopping:toggle:" .. id) end,
        on_edit = function(id) self:handle_link("kh:shopping:edit:" .. id) end,
        on_delete = function(id) self:handle_link("kh:shopping:delete:" .. id) end,
        on_view = function(row) self:view_item(row) end,
        on_tag = function(tag) self:handle_link("kh:shopping:tag:" .. tag) end,
        on_status = function(status) self:handle_link("kh:shopping:status:" .. status) end,
        on_nav = function(name) self:handle_link("kh:nav:" .. name) end,
        on_next_page = function() self:_page_by(1) end,
        on_prev_page = function() self:_page_by(-1) end,
    }
end

function ShoppingView:_update_sections(model, sections)
    local painted = self._painted_sections
    local body = self.widget and self.widget.body
    if not painted or not body or body.scroll or type(body.replace_section) ~= "function" then
        return false
    end
    if sections.hint ~= painted.hint or sections.nav ~= painted.nav
            or sections.layout ~= painted.layout then
        return false
    end
    local callbacks = self:_body_callbacks(self.widget)
    local regions = {}
    if sections.filters ~= painted.filters then
        local filters = ShoppingBody.build_filters(model, self.config, body.content_width, callbacks)
        local region = body:replace_section("filters", filters)
        if not region then return false end
        regions[#regions + 1] = region
    end
    if sections.card ~= painted.card then
        local old = body:section("card")
        if not old then return false end
        local card = ShoppingBody.build_card(model, self.config, body.content_width, callbacks,
            old:getSize().h)
        local region = body:replace_section("card", card)
        if not region then return false end
        regions[#regions + 1] = region
    end
    body.model = model
    if model.shopping then
        local page_items = 0
        for _, group in ipairs(model.shopping.groups or {}) do
            page_items = page_items + #(group.items or {})
        end
        body.rows = page_items
        body.page_number = model.shopping.page or 1
    end
    self.model = model
    if #regions > 0 then self.widget:update_regions(regions) end
    return true
end

function ShoppingView:_shell_options()
    return {
        title = "SHOPPING",
        config = self.config,
        on_close = function() self:_shell_close() end,
        on_layout_change = function()
            self:show({ state = self.last_state, allow_network = false, force_full = true })
        end,
        header_factory = function(width, parent)
            return DashboardHeader:new{
                title = "SHOPPING",
                config = self.config,
                plugin_dir = self.plugin_dir,
                show_parent = parent,
                on_settings = function() self:handle_link("kh:settings") end,
                on_close = function() self:handle_link("kh:close") end,
            }
        end,
        body_factory = function(width, height, parent)
            local callbacks = self:_body_callbacks(parent)
            local body = ShoppingBody.build(self.model, self.config, width, height, callbacks)
            self._pagination = body.pagination
            self._rows = body.rows
            self.model = body.model or self.model
            return body
        end,
    }
end

-- Model for the requested page: the packed cursor when the body has already
-- measured this layout, else a provisional fixed-grid slice that the first
-- body build will replace with the real packing.
function ShoppingView:_model_for_page(page)
    local pagination = self._pagination
    local breaks = pagination and pagination.breaks
    if breaks and #breaks > 0 then
        local entry, clamped = ListFit.page_at(breaks, page)
        if entry then
            return self:_build_model(entry.count, entry.offset, clamped, #breaks)
        end
    end
    return self:_build_model(self._rows)
end

function ShoppingView:show(opts)
    opts = opts or {}
    self:_state_for_show(opts)
    if opts.force_full then
        self._pagination = nil
        self._rows = nil
    end
    local model = self:_model_for_page(self.shopping_page)
    local sections = self:_section_signatures(model)
    local signature = self:_signature(sections)

    if self.widget and not opts.force_full and not opts.shell then
        if self._painted_signature == signature then return end
        if not self:_update_sections(model, sections) then
            self.model = model
            self.widget:update_body()
        end
        self:_sync_page(self.model)
        self:_record_paint()
        return
    end

    self.model = model
    local shell_opts = self:_shell_options()
    if opts.shell and opts.shell:swap_content(shell_opts) then
        self.widget = opts.shell
    else
        if opts.shell then
            -- The handed-over Shell could not be reused: close it quietly.
            self.widget = opts.shell
        end
        self:_teardown()
        self.widget = Shell:new(shell_opts)
        self.widget:show()
    end
    self:_sync_page(self.model)
    self:_record_paint()
    Logger.info("shopping_view", "shown", {
        items = self.model.shopping and self.model.shopping.total or 0,
        groups = self.model.shopping and #(self.model.shopping.groups or {}) or 0,
        filter = self.model.shopping and self.model.shopping.active_tag or nil,
        status = self.model.shopping and self.model.shopping.active_status or nil,
        rows = self.model.shopping and self.model.shopping.page_size or nil,
        native = true,
    })
end

-- Hand the open Shell to another view (tab switch) without closing it.
function ShoppingView:release()
    local widget = self.widget
    self.widget = nil
    return widget
end

function ShoppingView:refresh(opts)
    opts = opts or {}
    if opts.reset_page then self.shopping_page = 1 end
    Logger.info("shopping_view", "refresh", { allow_network = opts.allow_network })
    self:show(opts)
end

function ShoppingView:close()
    self:_teardown()
    Logger.info("shopping_view", "closed")
end

return ShoppingView
