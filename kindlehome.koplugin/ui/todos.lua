-- SPDX-License-Identifier: MIT
local Device = require("device")
local NetworkMgr = require("ui/network/manager")
local UIManager = require("ui/uimanager")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local InfoMessage = require("ui/widget/infomessage")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local TextViewer = require("ui/widget/textviewer")
local TouchMenu = require("ui/widget/touchmenu")
local _ = require("gettext")

local ArticleStore = require("lib/article_store")
local DashboardModel = require("lib/dashboard_model")
local Hnmd = require("lib/hnmd")
local Logger = require("lib/logger")
local ListFit = require("lib/render/list_fit")
local UiSignature = require("lib/ui_signature")
local Messages = require("ui/messages")
local Status = require("lib/status")
local Refresh = require("lib/refresh")
local Todos = require("lib/todos")
local TodosBody = require("ui/todos_body")
local TodosState = require("lib/todos_state")
local Shell = require("ui/shell")
local DashboardHeader = require("ui/widget/dashboard_header")

local TodosView = {}

local MAX_DETAILS_BYTES = 1000

local function details_error(details)
    if #tostring(details or "") > MAX_DETAILS_BYTES then
        return Messages.for_kind("todos_details_invalid")
    end
    return nil
end

local function due_error(due)
    if not Todos.valid_due_date(due) then
        return Messages.for_kind("todos_invalid_due_date")
    end
    return nil
end

-- Deadlines are canonical YYYY-MM-DD strings. With todos_timezone configured
-- the server interprets them in that zone, so presets follow the device's
-- local day (the Kindle clock must be set to the same zone). Without one both
-- sides use UTC.
local function due_uses_local(config)
    return (config and config:get("todos_timezone") or "") ~= ""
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

function TodosView:new(opts)
    opts = opts or {}
    local ok_dt, DateTimeWidget = pcall(function() return require("ui/widget/datetimewidget") end)
    if not ok_dt then
        Logger.warn("todos_view", "datetime_widget_unavailable", { err = tostring(DateTimeWidget) })
        DateTimeWidget = nil
    end
    local o = {
        config = opts.config,
        paths = opts.paths,
        actions = opts.actions,
        article_view = opts.article_view,
        plugin_dir = opts.plugin_dir,
        widget = nil,
        todos_page = 1,
        article_store = opts.paths and ArticleStore:new(opts.paths) or nil,
        task_index = {},
        tag_index = {},
        tag_filter = nil,
        status_filter = "open",
        scope_parent = nil,
        scope_title = nil,
        scope_return = nil,
        last_state = nil,
        refreshing = false,
        _refresh_scheduled = false,
        datetime_widget = DateTimeWidget,
    }
    setmetatable(o, self)
    self.__index = self
    return o
end

function TodosView:is_online()
    local ok, conn = pcall(function() return NetworkMgr:isConnected() end)
    return ok and conn and true or false
end

function TodosView:_index_payload(payload)
    self.task_index = {}
    self.tag_index = {}
    payload = payload or {}
    for _, task in ipairs(payload.items or {}) do
        if task.id then self.task_index[tostring(task.id)] = task end
    end
    for _, entry in ipairs(payload.tags or {}) do
        if entry.tag then self.tag_index[tostring(entry.tag)] = entry end
    end
end

function TodosView:_payload_items()
    local state = self.last_state
    local payload = state and state.todos and state.todos.payload
    return payload and payload.items or {}
end

function TodosView:_children_of(id)
    id = tostring(id or "")
    local out = {}
    for _, task in ipairs(self:_payload_items()) do
        if task.parent_id ~= nil and tostring(task.parent_id) == id then out[#out + 1] = task end
    end
    table.sort(out, function(a, b)
        local pa, pb = tonumber(a.position) or 0, tonumber(b.position) or 0
        if pa ~= pb then return pa < pb end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

function TodosView:_child_count(id)
    return #self:_children_of(id)
end

function TodosView:_siblings(task)
    local parent_id = task.parent_id
    local out = {}
    for _, candidate in ipairs(self:_payload_items()) do
        if (candidate.parent_id or nil) == (parent_id or nil) then out[#out + 1] = candidate end
    end
    table.sort(out, function(a, b)
        local pa, pb = tonumber(a.position) or 0, tonumber(b.position) or 0
        if pa ~= pb then return pa < pb end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

function TodosView:_root_count()
    local count = 0
    for _, task in ipairs(self:_payload_items()) do
        if task.parent_id == nil then count = count + 1 end
    end
    return count
end

function TodosView:show_notice(text)
    if not text or text == "" then return end
    UIManager:show(InfoMessage:new{ text = text, timeout = 4 })
end

function TodosView:load_sources(opts)
    local budget = opts.budget or Refresh.new_budget(self.config and self.config:get("refresh_budget_s") or 20)
    local allow_network = opts.allow_network
    if allow_network == nil then allow_network = self:is_online() end
    local ok_all, todos = pcall(TodosState.load, self.config, self.paths, {
        allow_network = allow_network, budget = budget,
    })
    if not ok_all then
        Logger.err("todos_view", "load_exception", { source = "todos" })
        todos = { status = "error", line = "TODO'S unavailable.", error_kind = "exception" }
    end
    return todos
end

function TodosView:build_state(opts)
    opts = opts or {}
    local date_str, time_str = Status.clock()
    local todos = self:load_sources(opts)
    local state = {
        date = date_str,
        time = time_str,
        battery = Status.battery(self.config),
        network = Status.network(self.config),
        todos = todos,
        refreshed_at = todos and todos.fetched_at or nil,
        refreshing = opts.refreshing == true,
        show_battery = (not self.config) or self.config:get("show_battery"),
        show_network = (not self.config) or self.config:get("show_network"),
    }
    self.last_state = state
    local payload = todos and todos.payload or {}
    self:_index_payload(payload)
    Logger.info("todos_view", "state_built", {
        todos = todos and todos.status or "nil",
        tasks = #(payload.items or {}),
        tags = #(payload.tags or {}),
    })
    return state
end

local function tags_to_input(tags)
    local parts = {}
    for _, tag in ipairs(tags or {}) do table.insert(parts, tostring(tag)) end
    return table.concat(parts, " ")
end

function TodosView:_pick_due_date(dialog, set_due)
    local DateTimeWidget = self.datetime_widget
    if not DateTimeWidget then return end
    local fields = type(dialog.getFields) == "function" and dialog:getFields() or {}
    local year, month, day = due_parts(fields[4], self.config)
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

function TodosView:prompt_task(title, initial_text, initial_tags, initial_details, initial_due, on_save)
    local dialog
    local function set_due(value)
        value = value or ""
        if dialog.input_fields and dialog.input_fields[4]
                and type(dialog.input_fields[4].setText) == "function" then
            dialog.input_fields[4]:setText(value)
        end
        dialog.fields[4].text = value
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
    local buttons = {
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
                    local fields = dialog:getFields() or {}
                    local text = tostring(fields[1] or ""):match("^%s*(.-)%s*$") or ""
                    local tags_input = tostring(fields[2] or "")
                    local details = tostring(fields[3] or "")
                    local due_input = tostring(fields[4] or ""):match("^%s*(.-)%s*$") or ""
                    local tags, tag_err = Todos.parse_tags(tags_input)
                    if tag_err then
                        self:show_notice(Messages.for_kind("todos_invalid_tags"))
                        return
                    end
                    local ok, msg = on_save(text, tags, details, due_input)
                    if ok == false then
                        self:show_notice(msg)
                        return
                    end
                    UIManager:close(dialog)
                    if msg then self:show_notice(msg) end
                end,
            },
        },
    }
    table.insert(buttons, due_row)
    dialog = MultiInputDialog:new{
        title = title,
        fields = {
            {
                description = _("Task"),
                text = initial_text or "",
                hint = _("Task text"),
            },
            {
                description = _("Tags (optional)"),
                text = initial_tags or "",
                hint = _("Space or comma separated; #optional"),
            },
            {
                description = _("Details (optional)"),
                text = initial_details or "",
                hint = _("Notes"),
                allow_newline = true,
            },
            {
                description = _("Due date (optional)"),
                text = initial_due or "",
                hint = _("YYYY-MM-DD"),
            },
        },
        buttons = buttons,
    }
    UIManager:show(dialog)
    if type(dialog.onShowKeyboard) == "function" then dialog:onShowKeyboard() end
    return dialog
end

-- Apply the server's response to the payload the user is looking at. This
-- keeps the write visible immediately and survives a failing next refresh;
-- a deferred refresh then replaces the counters with the server's values.
function TodosView:_apply_local(mutation, task)
    local state = self.last_state
    if not state or not state.todos then return end
    -- Counters from the server stay authoritative; merge_payload applies only
    -- deterministic deltas. The refresh scheduled after the write replaces
    -- due_soon/overdue with the server's real values.
    local merged = Todos.merge_payload(state.todos.payload, mutation.kind, task, mutation.id)
    state.todos.payload = merged
    state.todos.line = string.format("TODO'S — %d open, %d done",
        merged.counts.open or 0, merged.counts.done or 0)
    state.todos.status = "ok"
    state.todos.stale = false
    state.todos.error_kind = nil
    state.todos.message = nil
    state.todos.fetched_at = os.time()
    state.refreshed_at = os.time()
    self:_index_payload(merged)
    if self.paths then pcall(TodosState.apply, self.paths, merged) end
end

-- After a successful write, ask the server for the real global counters. The
-- call is deferred outside the input callback so the dialog closes first and
-- the blocking GET does not freeze it. Writes made in quick succession share
-- one refresh, and an in-flight refresh is left alone.
function TodosView:schedule_refresh_after_write()
    if self._refresh_scheduled then return end
    self._refresh_scheduled = true
    local function run()
        self._refresh_scheduled = false
        if type(Refresh.is_in_progress) == "function" and Refresh.is_in_progress() then return end
        if not self:is_online() then return end
        Logger.info("todos_view", "auto_refresh", { online = true })
        if self.actions then
            self.actions:dispatch("refresh", {
                source = "todos", todos = self, auto = true, allow_network = true,
            })
        else
            local ok, err = pcall(function() self:refresh({ allow_network = true }) end)
            if not ok then Logger.warn("todos_view", "auto_refresh_failed", { err = tostring(err) }) end
        end
    end
    if type(UIManager.scheduleIn) == "function" then
        UIManager:scheduleIn(0.2, run)
    else
        run()
    end
end

function TodosView:apply_write(run, success_key, mutation)
    local ok, res = pcall(run)
    if not ok then
        Logger.err("todos_view", "write_exception")
        self:show_notice(Messages.for_kind("todos_write_failed"))
        return false
    end
    if not res.ok then
        self:show_notice(Messages.todos_write(res))
        if res.error_kind == "revision_conflict" or res.error_kind == "precondition_required"
                or res.error_kind == "missing_revision" then
            -- Never silently overwrite a change made on another device: drop
            -- the stale local copy, reload from the server and ask the user to
            -- repeat the action with the fresh revision.
            Logger.warn("todos_view", "write_conflict", {
                kind = res.error_kind, status = res.status, current_revision = res.current_revision,
            })
            if self.paths then pcall(TodosState.invalidate, self.paths) end
            self:refresh({ allow_network = true })
        end
        return false
    end
    if mutation then self:_apply_local(mutation, res.task) end
    self:show_notice(Messages.for_kind(success_key))
    self:show({ state = self.last_state, allow_network = false })
    if mutation then self:schedule_refresh_after_write() end
    return true
end

-- A new task is born inside the tag the user is looking at: with "#dev"
-- filtered the Tags field starts as "dev"; "No filter" and the "Untagged"
-- pseudo-filter leave it empty.
function TodosView:_new_task_tags()
    return DashboardModel.filter_tag_seed(self.tag_filter, Todos.parse_tags)
end

function TodosView:add_task()
    if self.scope_parent then
        return self:add_subtask(self.scope_parent)
    end
    self:prompt_task(_("New task"), "", self:_new_task_tags(), "", "", function(text, tags, details, due)
        if text == "" then return false, Messages.for_kind("todos_invalid_text") end
        local err = details_error(details)
        if err then return false, err end
        local due_err = due_error(due)
        if due_err then return false, due_err end
        return self:apply_write(function()
            return Todos.create(self.config, text, tags, details, due)
        end, "todos_created", { kind = "create" }), nil
    end)
end

-- Subtask tags are a creation-time copy, not inheritance: start with the
-- parent's tags (primary context first), then append the active tag filter if
-- it still fits. The editor remains editable and clearing a tag prevents it
-- from being sent. The backend never infers tags from the parent.
function TodosView:_subtask_tags(parent)
    local out, seen = {}, {}
    local function add(tag)
        tag = tostring(tag or "")
        if tag == "" or seen[tag] or #out >= 10 then return end
        seen[tag] = true
        out[#out + 1] = tag
    end
    for _, tag in ipairs(parent and parent.tags or {}) do add(tag) end
    add(self:_new_task_tags())
    return out
end

function TodosView:add_subtask(parent_id)
    local parent = self:get_task(parent_id)
    if not parent then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local initial_tags = tags_to_input(self:_subtask_tags(parent))
    self:prompt_task(_("New subtask"), "", initial_tags, "", "", function(text, tags, details, due)
        if text == "" then return false, Messages.for_kind("todos_invalid_text") end
        local err = details_error(details)
        if err then return false, err end
        local due_err = due_error(due)
        if due_err then return false, due_err end
        return self:apply_write(function()
            return Todos.create(self.config, text, tags, details, due, { parent_id = parent_id })
        end, "todos_created", { kind = "create" }), nil
    end)
end

function TodosView:get_task(id)
    return self.task_index and self.task_index[tostring(id)] or nil
end

function TodosView:toggle_task(id)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local done = task.done and true or false
    self:apply_write(function()
        return Todos.update(self.config, id, { done = not done }, { revision = task.revision })
    end, "todos_updated", { kind = "update" })
end

function TodosView:rename_task(id)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    self:prompt_task(_("Edit task"), task.title or "", tags_to_input(task.tags),
        task.details or "", task.due_date or "", function(text, tags, details, due)
        if text == "" then return false, Messages.for_kind("todos_invalid_text") end
        local err = details_error(details)
        if err then return false, err end
        err = due_error(due)
        if err then return false, err end
        local patch = {}
        if text ~= tostring(task.title or "") then patch.text = text end
        local existing = {}
        for _, tag in ipairs(task.tags or {}) do table.insert(existing, tostring(tag)) end
        local same_tags = #existing == #tags
        if same_tags then
            local in_existing, in_new = {}, {}
            for _, tag in ipairs(existing) do in_existing[tag] = true end
            for _, tag in ipairs(tags) do in_new[tag] = true end
            for tag in pairs(in_existing) do
                if not in_new[tag] then same_tags = false break end
            end
            if same_tags then
                for tag in pairs(in_new) do
                    if not in_existing[tag] then same_tags = false break end
                end
            end
        end
        -- Always resend tags alongside text: the backend must never reparse a
        -- title without an explicit tag list and drop the task's tags.
        if patch.text ~= nil or not same_tags then patch.tags = tags end
        if details ~= tostring(task.details or "") then patch.details = details end
        if due ~= tostring(task.due_date or "") then patch.due_date = due end
        if next(patch) == nil then
            return true, Messages.for_kind("todos_no_changes")
        end
        return self:apply_write(function()
            return Todos.update(self.config, id, patch, { revision = task.revision })
        end, "todos_updated", { kind = "update" }), nil
    end)
end

function TodosView:delete_task(id)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    if math.max(tonumber(task.children_total) or 0, self:_child_count(id)) > 0 then
        self:show_notice(Messages.for_kind("todos_has_children"))
        return
    end
    local confirm
    confirm = ConfirmBox:new{
        text = _("Delete this task?"),
        ok_text = _("Delete"),
        cancel_text = _("Cancel"),
        ok_callback = function()
            UIManager:close(confirm)
            self:apply_write(function()
                return Todos.delete_task(self.config, id, { revision = task.revision })
            end, "todos_deleted", { kind = "delete", id = id })
        end,
    }
    UIManager:show(confirm)
end

function TodosView:move_task(id, parent_id, position)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    self:apply_write(function()
        return Todos.move(self.config, id, parent_id, position, { revision = task.revision })
    end, "todos_moved", { kind = "move", id = id })
end

function TodosView:move_task_by(id, delta)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local siblings = self:_siblings(task)
    local index
    for i, candidate in ipairs(siblings) do
        if candidate.id == task.id then index = i; break end
    end
    if not index then return end
    local target = index + delta
    if target < 1 or target > #siblings then
        self:show_notice(Messages.for_kind("todos_no_changes"))
        return
    end
    self:move_task(id, task.parent_id, target - 1)
end

function TodosView:choose_parent(id)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    if task.parent_id == nil and math.max(tonumber(task.children_total) or 0, self:_child_count(id)) > 0 then
        self:show_notice(Messages.for_kind("todos_has_children"))
        return
    end

    local items = {}
    for _, root in ipairs(self:_payload_items()) do
        if root.parent_id == nil and root.id ~= task.id and root.id ~= task.parent_id then
            items[#items + 1] = {
                text = root.title or root.id,
                callback = function()
                    self:move_task(id, root.id, self:_child_count(root.id))
                end,
            }
        end
    end
    if #items == 0 then
        self:show_notice(Messages.for_kind("todos_no_parent"))
        return
    end
    items.text = _("Move under…")
    items.icon = "appbar.menu"
    items[#items + 1] = {
        text = _("Cancel"),
        callback = function() end,
    }

    local container = CenterContainer:new{
        covers_header = true,
        ignore = "height",
        dimen = Device.screen:getSize(),
    }
    local menu = TouchMenu:new{
        width = Device.screen:getWidth(),
        tab_item_table = { items },
        show_parent = container,
    }
    menu.close_callback = function() UIManager:close(container) end
    container[1] = menu
    UIManager:show(container)
end

function TodosView:_header_title()
    if self.scope_parent and self.scope_title then
        return _("SUBTASKS") .. " — " .. tostring(self.scope_title)
    end
    return "TODO'S"
end

function TodosView:open_subtasks(parent_id)
    local parent = self:get_task(parent_id)
    if not parent then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    if self:_child_count(parent_id) == 0 then
        self:show_notice(Messages.for_kind("todos_no_subtasks"))
        return
    end
    if not self.scope_parent then
        self.scope_return = {
            tag_filter = self.tag_filter,
            status_filter = self.status_filter,
            todos_page = self.todos_page,
        }
    end
    self.scope_parent = parent_id
    self.scope_title = parent.title or parent.id
    self.tag_filter = nil
    self.status_filter = "all"
    self.todos_page = 1
    self:show({ state = self.last_state, allow_network = false, force_full = true })
end

function TodosView:close_subtasks()
    if not self.scope_parent then return end
    local ret = self.scope_return or {}
    self.scope_parent = nil
    self.scope_title = nil
    self.scope_return = nil
    self.tag_filter = ret.tag_filter
    self.status_filter = ret.status_filter or "open"
    self.todos_page = ret.todos_page or 1
    self:show({ state = self.last_state, allow_network = false, force_full = true })
end

function TodosView:show_task_actions(id)
    local task = self:get_task(id)
    if not task then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local siblings = self:_siblings(task)
    local index
    for i, candidate in ipairs(siblings) do
        if candidate.id == task.id then index = i; break end
    end

    local dialog
    local buttons = {}
    local function add(label, callback, enabled)
        buttons[#buttons + 1] = { {
            text = label,
            enabled = enabled ~= false,
            callback = function()
                UIManager:close(dialog)
                callback()
            end,
        } }
    end

    if task.parent_id == nil then
        local child_count = self:_child_count(id)
        if child_count > 0 then
            add(string.format(_("Open subtasks (%d)…"), child_count), function()
                self:open_subtasks(id)
            end)
        end
        add(_("Add subtask…"), function() self:add_subtask(id) end)
    end
    if #siblings > 1 then
        add(_("Move up"), function() self:move_task_by(id, -1) end,
            index ~= nil and index > 1)
        add(_("Move down"), function() self:move_task_by(id, 1) end,
            index ~= nil and index < #siblings)
    end
    if task.parent_id == nil then
        if math.max(tonumber(task.children_total) or 0, self:_child_count(id)) == 0 then
            add(_("Make subtask…"), function() self:choose_parent(id) end)
        end
    else
        add(_("Change parent…"), function() self:choose_parent(id) end)
        add(_("Make top-level"), function() self:move_task(id, nil, self:_root_count()) end)
    end
    add(_("Cancel"), function() end)

    dialog = ButtonDialog:new{
        title = _("Task actions"),
        buttons = buttons,
    }
    UIManager:show(dialog)
    return dialog
end

function TodosView:_article_meta(item)
    return {
        id = tostring(item.id or ""),
        title = tostring(item.title or "Todos"),
        source = "hnmd/todos",
        date = item.updated_at or os.date("%Y-%m-%d"),
        status = tostring(item.content_status or "ok"),
        hn_url = item.hn_url,
    }
end

function TodosView:_cleanup_html(html_path)
    if html_path and self.article_store and type(self.article_store.remove_ephemeral) == "function" then
        self.article_store:remove_ephemeral(html_path)
    end
end

function TodosView:_open_document(doc)
    if self.article_view and type(self.article_view.will_open_in_reader) == "function"
        and self.article_view:will_open_in_reader(doc) then
        self.widget = nil
    else
        self:_teardown()
    end
    if self.article_view then
        self.article_view:show(doc)
    else
        Logger.warn("todos_view", "no_article_view")
    end
end

function TodosView:_open_article(meta, item, md_path, html_path, status)
    local doc = {
        kind = "todo",
        origin = "todos",
        id = meta.id,
        title = meta.title,
        meta = meta,
        status = status or "ok",
        md_path = md_path,
        html_path = html_path,
        on_back = function() self:show({ allow_network = false }) end,
        on_close = function() self:show({ allow_network = false }) end,
        on_fallback = function() self:_teardown() end,
        on_cleanup = function() self:_cleanup_html(html_path) end,
    }
    if not doc.html_path then
        doc.md = self.article_store and self.article_store:load_md(md_path) or ""
    end
    self:_open_document(doc)
end

function TodosView:open_tag(tag)
    tag = tostring(tag or "")
    local entry = self.tag_index and self.tag_index[tag] or nil
    if not entry then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    if not (self.paths and self.article_store) then
        self:show_notice(Messages.for_kind("content_unavailable"))
        return
    end
    local base = Hnmd.base_url(self.config)
    if not base then
        self:show_notice(Messages.for_kind("bad_base_url", "Invalid base URL."))
        return
    end
    local status = self.status_filter or "open"
    if status ~= "open" and status ~= "done" and status ~= "due_soon" and status ~= "overdue" then
        status = "all"
    end
    local count_key, noun = "total", "tasks"
    if status == "open" then count_key, noun = "open", "open" end
    if status == "done" then count_key, noun = "done", "done" end
    if status == "due_soon" then count_key, noun = "due_soon", "due soon" end
    if status == "overdue" then count_key, noun = "overdue", "overdue" end
    local content_url = "/v1/todos/tags/" .. tag .. ".md?status=" .. status
    if status == "due_soon" and self.config then
        content_url = content_url .. "&due_days=" .. tostring(self.config:get("todos_due_soon_days"))
    end
    local tz = self.config and self.config:get("todos_timezone") or ""
    if type(tz) == "string" and tz ~= "" then
        content_url = content_url .. "&tz=" .. tostring(tz):gsub("([^%w%-_~%.])", function(c)
            return string.format("%%%02X", string.byte(c))
        end)
    end
    local item = {
        id = "todos-tag-" .. tag,
        title = "#" .. tag .. " (" .. tostring(tonumber(entry[count_key]) or 0) .. " " .. noun .. ")",
        hn_url = Hnmd.resolve_content_url(base, content_url) or (base .. content_url),
        content_status = "ok",
        content_url = content_url,
        updated_at = self.last_state and self.last_state.refreshed_at and
            os.date("%Y-%m-%dT%H:%M:%SZ", self.last_state.refreshed_at) or nil,
    }
    local meta = self:_article_meta(item)
    local md_path = self.paths:article_md_path(item)
    local notice = InfoMessage:new{ text = Messages.for_kind("downloading", "Downloading…") }
    UIManager:show(notice)
    pcall(function() UIManager:forceRePaint() end)
    local res = self.article_store:ensure_local(self.config, item, { force = true })
    pcall(function() UIManager:close(notice) end)
    if not res.ok then
        if res.md_path and self.article_store:is_local(res.md_path) then
            local stale_html = self.article_store:render_derived(res.md_path, item, false)
            self:_open_article(meta, item, res.md_path, stale_html, "stale")
        else
            self:show_notice(Messages.reading(res.error_kind))
        end
        return
    end
    self:_open_article(meta, item, res.md_path, res.html_path, "ok")
end

function TodosView:set_tag_filter(tag)
    if self.scope_parent then return end
    tag = tostring(tag or "")
    if tag == "all" then tag = "" end
    self.tag_filter = tag ~= "" and tag or nil
    self.todos_page = 1
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

function TodosView:set_status_filter(status)
    status = tostring(status or "open")
    if status ~= "open" and status ~= "done" and status ~= "all"
            and status ~= "due_soon" and status ~= "overdue" then status = "open" end
    self.status_filter = status
    self.todos_page = 1
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

-- Read-only view opened by tapping a row. Unlike the old note-only viewer it
-- always renders something: the full title (the window title bar truncates
-- long ones), status, the same meta line the row shows and the full note (or
-- "No notes."). Editing stays behind the pencil icon.
function TodosView:view_task(row)
    if type(row) ~= "table" or not row.id then
        self:show_notice(Messages.for_kind("not_found"))
        return
    end
    local title = tostring(row.title or "")
    if title == "" then title = _("Task") end
    local lines = { title, "" }
    table.insert(lines, row.done and _("Status: Done") or _("Status: Open"))
    local children = self:_children_of(row.id)
    local total = math.max(tonumber(row.children_total) or 0, #children)
    if total > 0 then
        local done = math.max(tonumber(row.children_done) or 0,
            (function()
                local n = 0
                for _, child in ipairs(children) do if child.done then n = n + 1 end end
                return n
            end)())
        table.insert(lines, string.format(_("Subtasks: %d/%d done"), done, total))
    end
    local meta = tostring(row.meta or "")
    if meta ~= "" and meta ~= "—" then table.insert(lines, meta) end
    table.insert(lines, "")
    local details = tostring(row.details or "")
    table.insert(lines, details ~= "" and details or _("No notes."))
    if #children > 0 then
        table.insert(lines, "")
        table.insert(lines, _("Subtasks"))
        for _, child in ipairs(children) do
            table.insert(lines, (child.done and "[x] " or "[ ] ") .. tostring(child.title or ""))
        end
    end
    UIManager:show(TextViewer:new{
        title = title,
        text = table.concat(lines, "\n"),
    })
end

function TodosView:handle_link(uri)
    uri = tostring(uri or "")
    if uri == "kh:refresh" then
        if self.actions then
            self.actions:dispatch("refresh", { source = "todos", todos = self, user_initiated = true })
        else
            self:refresh({ allow_network = false, reset_page = true })
        end
        return true
    elseif uri == "kh:close" then
        if self.actions then
            self.actions:dispatch("close", { source = "todos", todos = self })
        else
            self:close()
        end
        return true
    elseif uri == "kh:settings" then
        if self.actions then
            self.actions:dispatch("settings", { source = "todos", todos = self })
        end
        return true
    end

    local tab = uri:match("^kh:nav:(.+)$")
    if tab then
        if tab == "todos" then
            if self.scope_parent then self:close_subtasks() end
            return true
        end
        if self.actions then
            self.actions:dispatch("nav", { from = "todos", tab = tab })
        else
            self:show_notice(Messages.for_kind("coming_soon", "Coming soon."))
        end
        return true
    end

    local cmd, arg = uri:match("^kh:todos:([%w_%-]+):?([%w_%-]*)$")
    if cmd == "add" then self:add_task(); return true end
    if cmd == "toggle" and arg ~= "" then self:toggle_task(arg); return true end
    if cmd == "rename" and arg ~= "" then self:rename_task(arg); return true end
    if cmd == "more" and arg ~= "" then self:show_task_actions(arg); return true end
    if cmd == "subtasks" and arg ~= "" then self:open_subtasks(arg); return true end
    if cmd == "back" then self:close_subtasks(); return true end
    if cmd == "delete" and arg ~= "" then self:delete_task(arg); return true end
    if cmd == "tag" and arg ~= "" then self:set_tag_filter(arg); return true end
    if cmd == "status" and arg ~= "" then self:set_status_filter(arg); return true end
    if cmd == "tagdoc" and arg ~= "" then self:open_tag(arg); return true end

    Logger.warn("todos_view", "unknown_link", { uri = uri })
    return false
end

function TodosView:_teardown()
    local widget = self.widget
    if not widget then return end
    self.widget = nil
    widget._closing = true
    widget.on_close = nil
    widget.on_back = nil
    pcall(function() UIManager:close(widget) end)
end

function TodosView:set_todos_page(page)
    local n = tonumber(page) or 1
    if n < 1 then n = 1 end
    self.todos_page = n
    if self.last_state then
        self:show({ state = self.last_state, allow_network = false })
    end
end

function TodosView:set_refreshing(refreshing)
    self.refreshing = refreshing and true or false
    if not self.widget or not self.last_state then return end
    local state = {}
    for k, v in pairs(self.last_state) do state[k] = v end
    state.refreshing = self.refreshing
    self:show({ state = state, allow_network = false })
end

function TodosView:_shell_close()
    self.widget = nil
    if self.actions then
        self.actions:dispatch("close", { source = "todos", todos = self })
    end
end

-- Model for the current state. `rows` is the row count the body packed for the
-- current page (nil before the first layout); `offset` is its 0-based cursor in
-- the filtered list and `pages` the packed page count. Without them the model
-- falls back to the fixed page_size grid used by the smokes.
function TodosView:_build_model(rows, offset, page, pages)
    local clock_24h = self.config and self.config:get("ui_clock_24h") == true
    return DashboardModel.build_todos(self.last_state, {
        now = os.time(),
        clock_24h = clock_24h,
        task_rows = rows,
        task_offset = offset,
        todos_page = page or self.todos_page,
        todos_pages = pages,
        tag_filter = self.tag_filter,
        status_filter = self.status_filter,
        parent_id = self.scope_parent,
        scope_title = self.scope_title,
        due_days = self.config and self.config:get("todos_due_soon_days") or nil,
        use_local = due_uses_local(self.config),
        show_tags = (not self.config) or self.config:get("todos_include_tags") ~= false,
    })
end

-- As with the dashboard, signatures cover the painted (formatted) model per
-- section, so unchanged refreshes cost no screen update and a page turn swaps
-- only the card. A filter change also changes the fitted row count, so it
-- rebuilds the body once in place (regional "ui" refresh, never "full").
function TodosView:_section_signatures(model)
    local todos = model.todos or {}
    local card = {}
    for k, v in pairs(todos) do
        if k ~= "tags" and k ~= "status_chips" then card[k] = v end
    end
    return {
        hint = model.hint or "",
        filters = UiSignature.of({ tags = todos.tags, status = todos.status_chips }),
        card = UiSignature.of(card),
        layout = table.concat({ todos.total or 0, todos.visible_count or 0,
            todos.longest or 0, todos.rows_digest or 0,
            todos.active_tag or "", todos.active_status or "",
            todos.scoped and 1 or 0, todos.scope_title or "",
            todos.message and 1 or 0, todos.truncated and 1 or 0,
            todos.partial and 1 or 0 }, ":"),
        nav = UiSignature.of(model.nav),
    }
end

function TodosView:_signature(sections)
    return UiSignature.of(sections)
end

function TodosView:_record_paint()
    self._painted_sections = self:_section_signatures(self.model)
    self._painted_signature = self:_signature(self._painted_sections)
end

function TodosView:_state_for_show(opts)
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
function TodosView:_sync_page(model)
    local todos_model = model and model.todos
    if todos_model and todos_model.page then
        self.todos_page = todos_model.page
    end
end

function TodosView:_page_by(delta)
    local pages = self.model and self.model.todos and self.model.todos.pages or 0
    if pages < 2 then return end
    self:set_todos_page(((self.todos_page - 1 + delta) % pages) + 1)
end

function TodosView:_body_callbacks(parent)
    return {
        show_parent = parent,
        plugin_dir = self.plugin_dir,
        page = self.todos_page,
        pagination = self._pagination,
        model_for = function(rows) return self:_build_model(rows) end,
        model_window = function(offset, count, page, pages)
            return self:_build_model(count, offset, page, pages)
        end,
        on_refresh = function() self:handle_link("kh:refresh") end,
        on_add = function() self:handle_link("kh:todos:add") end,
        on_toggle = function(id) self:handle_link("kh:todos:toggle:" .. id) end,
        on_delete = function(id) self:handle_link("kh:todos:delete:" .. id) end,
        on_view = function(row) self:view_task(row) end,
        on_edit = function(id) self:handle_link("kh:todos:rename:" .. id) end,
        on_more = function(id) self:show_task_actions(id) end,
        on_back = self.scope_parent and function() self:close_subtasks() end or nil,
        on_tag = function(tag) self:handle_link("kh:todos:tag:" .. tag) end,
        on_status = function(status) self:handle_link("kh:todos:status:" .. status) end,
        on_tag_doc = function(tag) self:handle_link("kh:todos:tagdoc:" .. tag) end,
        on_nav = function(name) self:handle_link("kh:nav:" .. name) end,
        on_next_page = function() self:_page_by(1) end,
        on_prev_page = function() self:_page_by(-1) end,
    }
end

function TodosView:_update_sections(model, sections)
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
        local filters = TodosBody.build_filters(model, self.config, body.content_width, callbacks)
        local region = body:replace_section("filters", filters)
        if not region then return false end
        regions[#regions + 1] = region
    end
    if sections.card ~= painted.card then
        local old = body:section("card")
        if not old then return false end
        local card = TodosBody.build_card(model, self.config, body.content_width, callbacks,
            old:getSize().h)
        local region = body:replace_section("card", card)
        if not region then return false end
        regions[#regions + 1] = region
    end
    body.model = model
    body.rows = model.todos and #model.todos.items or 0
    body.page_number = model.todos and model.todos.page or 1
    self.model = model
    if #regions > 0 then self.widget:update_regions(regions) end
    return true
end

function TodosView:_shell_options()
    local title = self:_header_title()
    return {
        title = title,
        config = self.config,
        on_close = function() self:_shell_close() end,
        on_layout_change = function()
            self:show({ state = self.last_state, allow_network = false, force_full = true })
        end,
        header_factory = function(width, parent)
            return DashboardHeader:new{
                title = title,
                config = self.config,
                plugin_dir = self.plugin_dir,
                show_parent = parent,
                on_settings = function() self:handle_link("kh:settings") end,
                on_close = function() self:handle_link("kh:close") end,
            }
        end,
        body_factory = function(width, height, parent)
            local callbacks = self:_body_callbacks(parent)
            local body = TodosBody.build(self.model, self.config, width, height, callbacks)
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
function TodosView:_model_for_page(page)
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

function TodosView:show(opts)
    opts = opts or {}
    self:_state_for_show(opts)
    if opts.force_full then
        self._pagination = nil
        self._rows = nil
    end
    local model = self:_model_for_page(self.todos_page)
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
    Logger.info("todos_view", "shown", {
        tasks = self.model.todos and #self.model.todos.items or 0,
        tags = self.model.todos and #self.model.todos.tags or 0,
        filter = self.model.todos and self.model.todos.active_tag or nil,
        status = self.model.todos and self.model.todos.active_status or nil,
        rows = self.model.todos and self.model.todos.page_size or nil,
        native = true,
    })
end

-- Hand the open Shell to another view (tab switch) without closing it.
function TodosView:release()
    local widget = self.widget
    self.widget = nil
    return widget
end

function TodosView:refresh(opts)
    opts = opts or {}
    if opts.reset_page then self.todos_page = 1 end
    Logger.info("todos_view", "refresh", { allow_network = opts.allow_network })
    self:show(opts)
end

function TodosView:close()
    self:_teardown()
    Logger.info("todos_view", "closed")
end

return TodosView
