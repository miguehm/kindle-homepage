-- SPDX-License-Identifier: MIT
local M = {}

local MAP = {
    offline = "Offline. Turn on WiFi and refresh.",
    timeout = "Network timeout. Showing cached data if available.",
    network = "Network error. Showing cached data if available.",
    http_401 = "Invalid or expired token. Check HN settings.",
    http_404 = "Article not available on the server.",
    http_503 = "hnmd server is starting, try again in a few minutes.",
    http_other = "Service unavailable. Try again later.",
    parse = "Data error. Try refreshing.",
    too_large = "Response too large. Try refreshing later.",
    incomplete = "Download incomplete. Try again.",
    no_content = "No article content for this item.",
    warming_up = "Article is still being prepared. Try again shortly.",
    offline_no_local = "Offline and no local copy. Turn on WiFi to download.",
    budget_exceeded = "Refresh budget exceeded. Showing cached data.",
    configure_location = "Set weather location in settings.",
    no_markdown = "No markdown available for this item.",
    content_unavailable = "Content unavailable.",
    corrupted_file = "Content file is unavailable or corrupted.",
    not_found = "Content not found.",
    downloading = "Downloading article…",
    path_invalid = "Use an absolute path such as /mnt/us/My Docs. Paths with '..' are not allowed.",
    path_saved = "Custom content folder saved.",
    path_reset = "Custom content folder cleared. Using the default location.",
    coming_soon = "Coming soon.",
    todos_empty = "No tasks yet. Add one with +.",
    todos_created = "Task added.",
    todos_updated = "Task updated.",
    todos_moved = "Task moved.",
    todos_deleted = "Task deleted.",
    todos_has_children = "Task has subtasks; delete them first.",
    todos_no_subtasks = "Task has no subtasks.",
    todos_invalid_parent = "Choose a valid top-level parent.",
    todos_no_parent = "No other top-level tasks.",
    todos_invalid_position = "Invalid order position.",
    todos_child_limit = "A task can have at most 100 subtasks.",
    todos_unsupported_schema = "TODO contract changed. Update the plugin or server.",
    todos_move_failed = "Could not move the task. Try again.",
    todos_write_forbidden = "Writes are disabled on the server.",
    todos_invalid_text = "Enter a task description.",
    todos_invalid_tags = "Invalid tag. Use letters, numbers, '-' or '_' (max 10).",
    todos_invalid_due_date = "Invalid due date. Use YYYY-MM-DD.",
    todos_no_changes = "No changes.",
    todos_write_failed = "Could not save the task. Try again.",
    todos_revision_conflict = "Task changed elsewhere. List refreshed — please repeat.",
    todos_precondition_required = "Task data was stale. List refreshed — please repeat.",
    todos_invalid_timezone = "Invalid timezone. Use an IANA name such as Europe/Madrid.",
    todos_invalid_due_days = "Due soon window must be 1–30 days.",
    todos_invalid_details = "Details must be at most 1000 bytes.",
    todos_invalid_field = "Invalid task field. Check the value and try again.",
    todos_details_saved = "Task details saved.",
    todos_details_invalid = "Details must be at most 1000 bytes.",
    todos_unavailable = "TODO'S unavailable.",
    shopping_unavailable = "SHOPPING unavailable.",
    shopping_empty = "No items yet. Add one with +.",
    shopping_created = "Item added.",
    shopping_bulk_created = "Items added.",
    shopping_updated = "Item updated.",
    shopping_note_saved = "Note saved.",
    shopping_deleted = "Item deleted.",
    shopping_checked_out = "Listed items marked as purchased.",
    shopping_cleared = "Purchased items cleared.",
    shopping_write_failed = "Could not save the item. Try again.",
    shopping_revision_conflict = "Item changed elsewhere. List refreshed — please repeat.",
    shopping_precondition_required = "Item data was stale. List refreshed — please repeat.",
    shopping_write_forbidden = "Shopping writes are disabled on the server.",
    shopping_invalid_text = "Enter an item name.",
    shopping_invalid_tags = "Invalid tag. Use letters, numbers, '-' or '_' (max 10).",
    shopping_invalid_due_date = "Invalid due date. Use YYYY-MM-DD.",
    shopping_invalid_quantity = "Quantity must be between 0.001 and 9999 (max 3 decimals).",
    shopping_invalid_unit = "Unit must be 1-16 lowercase letters or digits.",
    shopping_invalid_price = "Price must be between 0 and 1,000,000.",
    shopping_invalid_details = "Details must be at most 1000 bytes.",
    shopping_no_changes = "No changes.",
    settings_unavailable = "Open Kindle Home settings from the dashboard gear.",
    path_unwritable = "Folder saved, but it could not be created. Check the path and permissions.",
}

function M.for_kind(kind, fallback)
    if type(kind) ~= "string" or kind == "" then
        return fallback
    end
    return MAP[kind] or fallback
end

function M.refresh_result(kind)
    return M.for_kind(kind, "Refresh issue. Showing cached data if available.")
end

function M.weather(kind, status)
    if status == "configure_location" then return MAP.configure_location end
    if kind == "offline" or kind == "timeout" or kind == "network" then return MAP[kind] end
    if kind == "http_other" or kind == "http_503" then return MAP.http_other end
    if kind == "parse" or kind == "too_large" then return MAP[kind] end
    if kind == "budget_exceeded" then return MAP.budget_exceeded end
    if status == "error" then return "Weather unavailable." end
    if status == "stale" then return "Showing cached weather." end
    return nil
end

function M.hn(kind, status, has_cache)
    if kind == "http_401" then return MAP.http_401 end
    if kind == "http_503" then return MAP.http_503 end
    if kind == "offline" or kind == "timeout" or kind == "network" then
        return has_cache and "Offline or network error. Showing cached HN." or "Offline or network error. Turn on WiFi and refresh."
    end
    if kind == "parse" or kind == "too_large" then return MAP[kind] end
    if kind == "budget_exceeded" then return MAP.budget_exceeded end
    if status == "stale" then return "Showing cached HN data." end
    if status == "error" then return "HN unavailable." end
    return nil
end

function M.todos(kind, status, has_cache)
    if kind == "http_401" then return MAP.http_401 end
    if kind == "http_503" then return MAP.http_503 end
    if kind == "unsupported_schema" then return MAP.todos_unsupported_schema end
    if kind == "offline" or kind == "timeout" or kind == "network" then
        return has_cache and "Offline or network error. Showing cached TODO'S."
            or "Offline or network error. Turn on WiFi and refresh."
    end
    if kind == "parse" or kind == "too_large" then return MAP[kind] end
    if kind == "budget_exceeded" then return MAP.budget_exceeded end
    if status == "stale" then return "Showing cached TODO'S." end
    if status == "error" then return MAP.todos_unavailable end
    return nil
end

function M.shopping(kind, status, has_cache)
    if kind == "http_401" then return MAP.http_401 end
    if kind == "http_503" then return MAP.http_503 end
    if kind == "offline" or kind == "timeout" or kind == "network" then
        return has_cache and "Offline or network error. Showing cached SHOPPING."
            or "Offline or network error. Turn on WiFi and refresh."
    end
    if kind == "parse" or kind == "too_large" then return MAP[kind] end
    if kind == "budget_exceeded" then return MAP.budget_exceeded end
    if status == "stale" then return "Showing cached SHOPPING." end
    if status == "error" then return MAP.shopping_unavailable end
    return nil
end

function M.shopping_write(res)
    if not res or res.ok then return nil end
    if res.error_kind == "http_401" then return MAP.http_401 end
    if res.error_kind == "revision_conflict" then return MAP.shopping_revision_conflict end
    if res.error_kind == "precondition_required" or res.error_kind == "missing_revision" then
        return MAP.shopping_precondition_required
    end
    if res.error_kind == "forbidden" or res.status == 403 then return MAP.shopping_write_forbidden end
    if res.error_kind == "invalid_tags" then return MAP.shopping_invalid_tags end
    if res.error_kind == "invalid_due_date" then return MAP.shopping_invalid_due_date end
    if res.error_kind == "invalid_quantity" then return MAP.shopping_invalid_quantity end
    if res.error_kind == "invalid_unit" then return MAP.shopping_invalid_unit end
    if res.error_kind == "invalid_price" then return MAP.shopping_invalid_price end
    if res.error_kind == "invalid_details" then return MAP.shopping_invalid_details end
    if res.error_kind == "invalid_field" then return MAP.todos_invalid_field end
    if res.status == 400 or res.error_kind == "invalid_text" then return MAP.shopping_invalid_text end
    if res.status == 413 then return MAP.too_large end
    if res.status == 404 then return MAP.not_found end
    if res.error_kind == "http_503" then return MAP.http_503 end
    if res.error_kind == "method_not_allowed" then return MAP.http_other end
    if res.error_kind == "timeout" or res.error_kind == "network" then return MAP.shopping_write_failed end
    if res.error_kind == "parse" then return MAP.parse end
    return MAP.shopping_write_failed
end

function M.todos_write(res)
    if not res or res.ok then return nil end
    if res.error_kind == "http_401" then return MAP.http_401 end
    if res.error_kind == "revision_conflict" then return MAP.todos_revision_conflict end
    if res.error_kind == "precondition_required" or res.error_kind == "missing_revision" then
        return MAP.todos_precondition_required
    end
    if res.error_kind == "forbidden" or res.status == 403 then return MAP.todos_write_forbidden end
    if res.error_kind == "has_children" or res.status == 409 then return MAP.todos_has_children end
    if type(res.message) == "string" and res.message:find("subtask limit", 1, true) then
        return MAP.todos_child_limit
    end
    if res.error_kind == "invalid_parent" then return MAP.todos_invalid_parent end
    if res.error_kind == "invalid_position" then return MAP.todos_invalid_position end
    if res.error_kind == "invalid_sort" then return MAP.todos_invalid_position end
    if res.error_kind == "invalid_tags" then return MAP.todos_invalid_tags end
    if res.error_kind == "invalid_due_date" then return MAP.todos_invalid_due_date end
    if res.error_kind == "invalid_timezone" then return MAP.todos_invalid_timezone end
    if res.error_kind == "invalid_due_days" then return MAP.todos_invalid_due_days end
    if res.error_kind == "invalid_details" then return MAP.todos_invalid_details end
    if res.error_kind == "invalid_field" then return MAP.todos_invalid_field end
    if res.status == 400 or res.error_kind == "invalid_text" then return MAP.todos_invalid_text end
    if res.status == 413 then return MAP.too_large end
    if res.status == 404 then return MAP.not_found end
    if res.error_kind == "http_503" then return MAP.http_503 end
    if res.error_kind == "method_not_allowed" then return MAP.http_other end
    if res.error_kind == "timeout" or res.error_kind == "network" then return MAP.todos_write_failed end
    if res.error_kind == "parse" then return MAP.parse end
    return MAP.todos_write_failed
end

function M.reading(kind)
    return MAP[kind] or MAP.content_unavailable
end

return M
