#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Structural invariants for kindlehome.koplugin (cheap regression guards).
set -euo pipefail

cd "$(dirname "$0")/.."

fail=0

# 1) Scrolling repaints must target the top-level Shell (the widget in
#    _window_stack); UIManager:setDirty on a nested widget only flashes.
#    The dashboard fits one screen and uses ScrollableContainer only as a
#    measured fallback; the article fallback uses the plugin-local paginated
#    pager; KOReader's ScrollHtmlWidget is banned.
for field in dialog show_parent; do
    if ! grep -q "self\.body\.$field = self" kindlehome.koplugin/ui/shell.lua; then
        echo "FAIL: Shell must wire self.body.$field = self (top-level repaint target)"
        fail=1
    fi
done
if grep -rn '\.dialog[[:space:]]*=' --include='*.lua' \
        kindlehome.koplugin/ui/dashboard.lua kindlehome.koplugin/ui/article_view.lua >/dev/null; then
    echo "FAIL: body widgets must not self-assign dialog; Shell wires it to itself"
    fail=1
fi
if ! grep -q 'bb:paintRect(x, y, w, h, Blitbuffer.COLOR_WHITE)' kindlehome.koplugin/ui/shell.lua; then
    echo "FAIL: Shell must paint an opaque full-screen background (stale pixels in title area)"
    fail=1
fi
if ! grep -q 'show_parent = self' kindlehome.koplugin/ui/shell.lua; then
    echo "FAIL: TitleBar must use the Shell as repaint target"
    fail=1
fi
if grep -n 'ScrollHtmlWidget\|dashboard_html\|DashboardHtml' kindlehome.koplugin/ui/dashboard.lua >/dev/null; then
    echo "FAIL: dashboard must use the native body, not HTML/ScrollHtmlWidget"
    fail=1
fi
if ! grep -q 'fits = measured_root:getSize().h <= viewport_h' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard_body must measure content before deciding to scroll"
    fail=1
fi
if ! grep -q 'if not chosen then' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard_body must keep native scroll as a last-resort fallback"
    fail=1
fi
if ! grep -q 'ScrollableContainer:new{' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard_body must keep native scroll as measured fallback"
    fail=1
fi
if ! grep -q 'body.fits = scroll == nil' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard_body must expose the fit/no-scroll state"
    fail=1
fi
if ! grep -q 'local DEFAULT_PAGE_SIZE = 4' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'local function measure(page_size)' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'while lo <= hi do' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'body.page_size = chosen_size' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'body.probes = probes' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard_body must measure a configurable preferred size and degrade to fit before scrolling"
    fail=1
fi
if ! grep -q 'HorizontalGroup:new{ align = "top" }' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'HorizontalSpan:new{ width = Theme.margin(config) }' kindlehome.koplugin/ui/dashboard_body.lua \
        || ! grep -q 'VerticalSpan:new{ width = math.max(0, viewport_h - row:getSize().h) }' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard content must be top-left anchored with symmetric margins"
    fail=1
fi
if grep -q 'viewport = LeftContainer' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: LeftContainer would vertically center the dashboard content"
    fail=1
fi
if grep -q 'Last refreshed' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: Last refreshed must live in the stories header, not as a body section"
    fail=1
fi
if ! grep -q 'local PAGE_SIZE = 4' kindlehome.koplugin/lib/dashboard_model.lua; then
    echo "FAIL: Top Stories must prefer 4 items per page"
    fail=1
fi
if ! grep -q 'redundant_notice' kindlehome.koplugin/lib/dashboard_model.lua; then
    echo "FAIL: global hint must suppress duplicated per-source notices"
    fail=1
fi
if [ -e kindlehome.koplugin/lib/render/dashboard_html.lua ]; then
    echo "FAIL: dead lib/render/dashboard_html.lua must be removed"
    fail=1
fi
if grep -rn 'ScrollHtmlWidget' --include='*.lua' kindlehome.koplugin >/dev/null; then
    echo "FAIL: ScrollHtmlWidget must not be used (native scroll bodies only)"
    fail=1
fi
if ! grep -q 'HtmlBoxWidget' kindlehome.koplugin/ui/article_html_pager.lua \
        || ! grep -q 'VerticalScrollBar' kindlehome.koplugin/ui/article_html_pager.lua; then
    echo "FAIL: article pager must use HtmlBoxWidget + VerticalScrollBar"
    fail=1
fi
if grep -q '<img' kindlehome.koplugin/lib/render/md_to_html.lua; then
    echo "FAIL: Markdown images must not be embedded as <img>"
    fail=1
fi
if ! grep -q 'sanitize_href(url)' kindlehome.koplugin/lib/render/md_to_html.lua; then
    echo "FAIL: Markdown image URLs must pass through the href sanitizer"
    fail=1
fi

# 2) KOReader has no ui/elements/menu_items module; menus must be registered
#    from addToMainMenu(menu_items).
if grep -rn 'ui/elements/menu_items' --include='*.lua' kindlehome.koplugin >/dev/null; then
    echo "FAIL: ui/elements/menu_items does not exist in KOReader"
    fail=1
fi

# 3) Article bodies are streamed to disk (e-ink devices have very little free
#    RAM): the hnmd client must use the file sink, not the in-memory getter.
if ! grep -q 'Http\.get_to_file' kindlehome.koplugin/lib/hnmd.lua; then
    echo "FAIL: lib/hnmd.lua must download article bodies via Http.get_to_file"
    fail=1
fi

# 4) UI code never performs HTTP or filesystem deletion directly.
if grep -rn 'Http\.get' --include='*.lua' kindlehome.koplugin/ui >/dev/null; then
    echo "FAIL: ui/ must not call Http directly (go through hnmd/article_store)"
    fail=1
fi
if grep -rn 'os\.remove\|os\.rename' --include='*.lua' kindlehome.koplugin/ui >/dev/null; then
    echo "FAIL: ui/ must not delete/rename files directly"
    fail=1
fi

# 5) Inside article_store, cleanup only touches ".tmp" paths and marked derived HTML.
bad_fs=$(grep -n 'os\.remove\|os\.rename' kindlehome.koplugin/lib/article_store.lua \
    | grep -v 'tmp' | grep -v 'ephemeral cleanup: derived HTML only' || true)
if [ -n "$bad_fs" ]; then
    echo "FAIL: article_store may only remove/rename .tmp paths:"
    echo "$bad_fs"
    fail=1
fi

# 6) The custom content folder must be sanitized in config and resolved only
#    through paths.lua (never hard-coded in the UI layer).
if ! grep -q 'custom_content_dir' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'sanitize_custom_dir' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'custom_content_dir' kindlehome.koplugin/lib/paths.lua; then
    echo "FAIL: custom content folder must be sanitized in config and resolved in paths.lua"
    fail=1
fi
if grep -rn '"/mnt/us/documents"' --include='*.lua' kindlehome.koplugin/ui >/dev/null; then
    echo "FAIL: UI must not hard-code the content root; go through paths.lua"
    fail=1
fi
if ! grep -q 'require("ui/widget/pathchooser")' kindlehome.koplugin/ui/menus.lua \
        || ! grep -q 'reset_custom_content_dir' kindlehome.koplugin/ui/menus.lua; then
    echo "FAIL: custom content folder must use the native PathChooser and offer Reset"
    fail=1
fi

# 7) Paperwhite redesign: modular native widgets, sharp edges and monochrome
#    icon assets must stay present so the dashboard cannot silently fall back
#    to the old stacked-card layout.
for widget in dashboard_header bottom_nav hero_weather stories_card battery_glyph tap_icon tap_row design_text; do
    if [ ! -f "kindlehome.koplugin/ui/widget/$widget.lua" ]; then
        echo "FAIL: missing dashboard widget ui/widget/$widget.lua"
        fail=1
    fi
done
if ! grep -q 'DashboardHeader' kindlehome.koplugin/ui/dashboard.lua \
    || ! grep -q 'BottomNav' kindlehome.koplugin/ui/dashboard_body.lua \
    || ! grep -q 'HeroWeather' kindlehome.koplugin/ui/dashboard_body.lua \
    || ! grep -q 'StoriesCard' kindlehome.koplugin/ui/dashboard_body.lua \
    || ! grep -q 'BodyWrapper' kindlehome.koplugin/ui/dashboard_body.lua \
    || ! grep -q 'function BodyWrapper:getCropRegion' kindlehome.koplugin/ui/widget/body_wrapper.lua; then
    echo "FAIL: dashboard must wire the custom header, fixed nav, hero, stories and crop region"
    fail=1
fi
if [ ! -d kindlehome.koplugin/assets/icons/weather ] || [ ! -d kindlehome.koplugin/assets/icons/nav ] \
    || [ ! -d kindlehome.koplugin/assets/icons/action ]; then
    echo "FAIL: monochrome icon asset directories are missing"
    fail=1
fi
if grep -rn 'radius[[:space:]]*=' --include='*.lua' \
        kindlehome.koplugin/ui/widget/dashboard_header.lua \
        kindlehome.koplugin/ui/widget/bottom_nav.lua \
        kindlehome.koplugin/ui/widget/hero_weather.lua \
        kindlehome.koplugin/ui/widget/stories_card.lua \
        kindlehome.koplugin/ui/dashboard_body.lua >/dev/null; then
    echo "FAIL: dashboard widgets must keep sharp (0px) corners"
    fail=1
fi
if ! grep -q 'ui_clock_24h' kindlehome.koplugin/lib/config.lua; then
    echo "FAIL: 12/24h clock setting missing from config"
    fail=1
fi
if ! grep -q 'Widget:extend' kindlehome.koplugin/ui/widget/battery_glyph.lua; then
    echo "FAIL: battery glyph must be a real Widget (it receives touch events)"
    fail=1
fi
if ! grep -q 'CenterContainer:new{' kindlehome.koplugin/ui/widget/dashboard_header.lua \
    || ! grep -q 'max_width = title_limit' kindlehome.koplugin/ui/widget/dashboard_header.lua; then
    echo "FAIL: dashboard header must center its row vertically and bound the title"
    fail=1
fi
header_margins=$(grep -c 'HorizontalSpan:new{ width = margin }' kindlehome.koplugin/ui/widget/dashboard_header.lua || true)
if [ "${header_margins:-0}" -lt 2 ]; then
    echo "FAIL: dashboard header must use symmetric leading and trailing margins"
    fail=1
fi
if ! grep -q 'Theme.icon_file(self.plugin_dir, "header", "settings"' kindlehome.koplugin/ui/widget/dashboard_header.lua \
    || ! grep -q 'Theme.icon_file(self.plugin_dir, "header", "close"' kindlehome.koplugin/ui/widget/dashboard_header.lua; then
    echo "FAIL: dashboard header icons must use the normalized header assets"
    fail=1
fi
for icon in settings.svg close.svg; do
    if [ ! -f "kindlehome.koplugin/assets/icons/header/$icon" ]; then
        echo "FAIL: missing header icon asset header/$icon"
        fail=1
    fi
done
if ! grep -q 'function StoriesCard.apply_fill' kindlehome.koplugin/ui/widget/stories_card.lua \
    || ! grep -q 'fill_height' kindlehome.koplugin/ui/widget/stories_card.lua; then
    echo "FAIL: stories card must support a fixed fill height with a bottom-anchored pager"
    fail=1
fi
if ! grep -q 'StoriesCard.apply_fill(card' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: dashboard body must give the leftover viewport height to the stories card"
    fail=1
fi

if ! grep -q 'callback = function() main_instance:onKindlehomeShowDashboard() end' \
        kindlehome.koplugin/ui/menus.lua \
    || grep -A4 'menu_items.kindlehome = {' kindlehome.koplugin/ui/menus.lua \
        | grep -q 'sub_item_table'; then
    echo "FAIL: Tools entry must open the dashboard directly (no settings submenu)"
    fail=1
fi
if ! grep -q 'require("ui/widget/touchmenu")' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'function Menus:settings_items' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'function Menus:show_settings' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'Menus:show_settings(self)' kindlehome.koplugin/main.lua; then
    echo "FAIL: settings must be a TouchMenu opened from the dashboard"
    fail=1
fi
if ! grep -q 'tab_item_table = { items }' kindlehome.koplugin/ui/menus.lua \
    || grep -q 'item_table = Menus:settings_items' kindlehome.koplugin/ui/menus.lua; then
    echo "FAIL: TouchMenu tab must be the settings array itself (no nested item_table)"
    fail=1
fi
if [ -f kindlehome.koplugin/ui/widget/modal_panel.lua ] \
    || grep -Eq 'modal_panel|FrameContainer|getWidth\(\) \* 0\.8' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'require("ui/widget/container/centercontainer")' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'CenterContainer:new' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'covers_header = true' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'ignore = "height"' kindlehome.koplugin/ui/menus.lua \
    || ! grep -q 'width = screen:getWidth()' kindlehome.koplugin/ui/menus.lua \
    || grep -q 'TapCloseAllMenus = nil' kindlehome.koplugin/ui/menus.lua; then
    echo "FAIL: settings must be a native full-screen TouchMenu in a CenterContainer"
    fail=1
fi
if ! grep -q 'alpha = self.alpha' kindlehome.koplugin/ui/widget/tap_icon.lua \
    || ! grep -q 'alpha = true' kindlehome.koplugin/ui/widget/pager.lua \
    || ! grep -q 'alpha = self.active' kindlehome.koplugin/ui/widget/bottom_nav.lua; then
    echo "FAIL: inverse icon assets must keep alpha or they flatten to white and vanish"
    fail=1
fi
for icon in prev.svg prev-inverse.svg next.svg next-inverse.svg; do
    if [ ! -f "kindlehome.koplugin/assets/icons/action/$icon" ]; then
        echo "FAIL: missing pager icon asset action/$icon"
        fail=1
    fi
done
if ! grep -q 'on_prev_page' kindlehome.koplugin/ui/widget/stories_card.lua \
    || ! grep -q 'on_prev_page' kindlehome.koplugin/ui/dashboard.lua \
    || ! grep -q 'set_refreshing(true)' kindlehome.koplugin/main.lua \
    || ! grep -q 'function Dashboard:set_refreshing' kindlehome.koplugin/ui/dashboard.lua \
    || ! grep -q 'refreshing = state.refreshing == true' kindlehome.koplugin/lib/dashboard_model.lua \
    || ! grep -q 'hero.refreshing' kindlehome.koplugin/ui/widget/hero_weather.lua; then
    echo "FAIL: previous-page control and visible refresh feedback must stay wired"
    fail=1
fi

# 8) Top Stories rows are configurable (1-10, default 4) and the page persists
#    across restarts; only explicit user refreshes reset it.
if [ ! -f kindlehome.koplugin/lib/ui_state.lua ] \
        || ! grep -q 'atomic_write' kindlehome.koplugin/lib/ui_state.lua \
        || ! grep -q 'ui_state' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'get_hn_page' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'set_hn_page' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'hn_items_per_page' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'hn_items_per_page' kindlehome.koplugin/ui/menus.lua \
        || ! grep -q 'reset_hn_page' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'reset_page' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'reset_page' kindlehome.koplugin/main.lua \
        || ! grep -q 'reset_page = false' kindlehome.koplugin/main.lua; then
    echo "FAIL: Top Stories rows must be configurable and the page must persist; only explicit refreshes reset it"
    fail=1
fi

# 9) Derived article HTML is ephemeral: cached outside the content folder,
#    removed on reader/fallback close, and legacy adjacent .html is migrated.
if ! grep -q 'ephemeral_articles_dir' kindlehome.koplugin/lib/paths.lua \
        || ! grep -q 'cache_dir' kindlehome.koplugin/lib/paths.lua \
        || ! grep -q 'remove_ephemeral' kindlehome.koplugin/lib/article_store.lua \
        || ! grep -q 'cleanup_legacy_html' kindlehome.koplugin/lib/article_store.lua \
        || ! grep -q 'on_cleanup' kindlehome.koplugin/ui/article_view.lua \
        || ! grep -q 'on_cleanup' kindlehome.koplugin/ui/dashboard.lua; then
    echo "FAIL: derived article HTML must be ephemeral (cache render, close cleanup, legacy migration)"
    fail=1
fi

# 10) TODO'S module: JSON read + local tag filter, writes via lib/todos only,
#     on-demand per-tag Markdown via the native article chain.
if ! grep -q 'function Http.post_json' kindlehome.koplugin/lib/http.lua \
        || ! grep -q 'function Http.patch_json' kindlehome.koplugin/lib/http.lua \
        || ! grep -q 'function Http.delete' kindlehome.koplugin/lib/http.lua \
        || ! grep -q 'function Todos.fetch_index' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'function TodosState.invalidate' kindlehome.koplugin/lib/todos_state.lua \
        || ! grep -q 'todos_ttl_minutes' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'dispatch("nav"' kindlehome.koplugin/ui/dashboard.lua \
        || ! grep -q 'ui/todos.lua' kindlehome.koplugin/main.lua \
        || ! grep -q 'kh:todos:tagdoc:' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'force = true' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'cre.render.reload' kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'allow_newline = true' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'multiinputdialog' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'function TagChips.build' kindlehome.koplugin/ui/widget/tag_chips.lua \
        || ! grep -q 'function TagChips.build_status' kindlehome.koplugin/ui/widget/tag_chips.lua \
        || ! grep -q 'kh:todos:status:' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'status_filter' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'function Todos.merge_payload' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'function TodosState.apply' kindlehome.koplugin/lib/todos_state.lua \
        || ! grep -q 'json_options' kindlehome.koplugin/lib/http.lua; then
    echo "FAIL: TODO'S module wiring incomplete"
    fail=1
fi
if ! grep -q 'Todos.API_VERSION = 2' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'function Todos.move' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'function Todos.order_items' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'cache_schema_mismatch' kindlehome.koplugin/lib/todos_state.lua \
        || ! grep -q 'parent_id' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'Theme.space.gutter' kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'on_more' kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'function TodosView:open_subtasks' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'Open subtasks (%d)' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'scope_parent' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'todos.scoped' kindlehome.koplugin/ui/todos_body.lua \
        || ! grep -q 'todos_has_children' kindlehome.koplugin/ui/messages.lua \
        || [ ! -f kindlehome.koplugin/assets/icons/action/more.svg ]; then
    echo "FAIL: TODO 2.0 hierarchy/move/progress contract incomplete"
    fail=1
fi
if ! grep -q 'Theme.icon_file(callbacks.plugin_dir, "action", "refresh")' \
        kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'Theme.icon_file(plugin_dir, "action", "refresh")' \
        kindlehome.koplugin/ui/widget/stories_card.lua \
        || [ ! -f kindlehome.koplugin/assets/icons/action/refresh.svg ]; then
    echo "FAIL: refresh control must use the two-arrow cycle asset in TODO'S and Top Stories"
    fail=1
fi
if ! grep -q 'TodosCard.apply_fill(card' kindlehome.koplugin/ui/todos_body.lua \
        || ! grep -q 'function TodosCard.apply_fill' kindlehome.koplugin/ui/widget/todos_card.lua; then
    echo "FAIL: TODO'S card must absorb the leftover viewport height"
    fail=1
fi
if ! grep -q 'ui/widget/datetimewidget' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q '_("Today")' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q '_("Tomorrow")' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q '_("+1 week")' kindlehome.koplugin/ui/todos.lua; then
    echo "FAIL: due date presets and native picker must stay wired"
    fail=1
fi
if ! grep -q 'todos_due_soon_days' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'due_date' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'due_soon' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'Due date (optional)' kindlehome.koplugin/ui/todos.lua; then
    echo "FAIL: TODO'S deadline support (config, client, model and modal) incomplete"
    fail=1
fi
# Server counters stay authoritative: a local merge must not recompute due
# counters, and writes must trigger a deferred, non-intrusive refresh.
if ! grep -q 'counts.due_soon and counts.overdue keep the server' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'schedule_refresh_after_write' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'ctx.auto == true' kindlehome.koplugin/main.lua \
        || ! grep -q 'clock_line' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'model.clock_line' kindlehome.koplugin/ui/widget/todos_card.lua; then
    echo "FAIL: TODO'S writes must refresh from the server and show the small clock/date line"
    fail=1
fi
if ! grep -q 'chip.label .. ": "' kindlehome.koplugin/ui/widget/tag_chips.lua; then
    echo "FAIL: filter chips must show a colon before the count"
    fail=1
fi
if [ -f kindlehome.koplugin/assets/icons/action/eye.svg ] \
        || [ ! -f kindlehome.koplugin/assets/icons/action/plus.svg ] \
        || grep -q '"action", "eye"' \
            kindlehome.koplugin/ui/widget/todos_card.lua \
            kindlehome.koplugin/ui/widget/shopping_card.lua \
        || grep -q 'show_details' \
            kindlehome.koplugin/ui/todos.lua \
            kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'function() callbacks.on_view(task) end' \
            kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'function() callbacks.on_view(item) end' \
            kindlehome.koplugin/ui/widget/shopping_card.lua \
        || ! grep -q 'callbacks.on_edit(task.id)' kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'callbacks.on_edit(item.id)' kindlehome.koplugin/ui/widget/shopping_card.lua \
        || ! grep -q 'function TodosView:view_task' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'function ShoppingView:view_item' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'No notes\.' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'No notes\.' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'Theme.icon_file(callbacks.plugin_dir, "action", "plus")' \
            kindlehome.koplugin/ui/widget/todos_card.lua \
        || ! grep -q 'HoldChip' kindlehome.koplugin/ui/widget/tag_chips.lua; then
    echo "FAIL: TODO'S/SHOPPING row actions (row=read-only view, pencil=editor, no per-row eye) or long-press tag Markdown opener are missing"
    fail=1
fi
if grep -q 'book.opened' kindlehome.koplugin/ui/widget/tag_chips.lua; then
    echo "FAIL: tag filter chips must not render a book icon"
    fail=1
fi
# A new task/item is created inside the active tag/aisle filter; the "Untagged"
# pseudo-filter ("__untagged__", rejected by the server's tag pattern) and
# "No filter" leave the Tags field empty.
if ! grep -q 'function DashboardModel.filter_tag_seed' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'DashboardModel.filter_tag_seed(self.tag_filter, Todos.parse_tags)' \
            kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'DashboardModel.filter_tag_seed(self.tag_filter, Shopping.parse_tags)' \
            kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'self:_new_task_tags()' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q 'self:_new_item_tags()' kindlehome.koplugin/ui/shopping.lua; then
    echo "FAIL: creating inside a tag/aisle filter must seed the Tags field (Untagged excluded)"
    fail=1
fi
if grep -rn 'Http\.' --include='*.lua' kindlehome.koplugin/ui >/dev/null; then
    echo "FAIL: ui/ must not call Http directly (go through lib/todos or article_store)"
    fail=1
fi

# hnmd 1.5.0 contract: every task write needs If-Match, conditional reads keep
# local content on 304, gzip is never negotiated and pagination is bounded.
if ! grep -q 'if-match' kindlehome.koplugin/lib/http.lua \
        || ! grep -q 'if_match_for' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'revision = task.revision' kindlehome.koplugin/ui/todos.lua; then
    echo "FAIL: task writes must send If-Match with the stored revision"
    fail=1
fi
if ! grep -q 'accept-encoding.*identity' kindlehome.koplugin/lib/http.lua; then
    echo "FAIL: gzip must not be negotiated (no inflate path on Kindle)"
    fail=1
fi
if ! grep -q 'not_modified' kindlehome.koplugin/lib/http.lua \
        || ! grep -q 'fetch_res.not_modified' kindlehome.koplugin/lib/refresh.lua \
        || ! grep -q 'opts.etag' kindlehome.koplugin/lib/hnmd.lua; then
    echo "FAIL: 304 revalidation must preserve cached payloads"
    fail=1
fi
if ! grep -q 'next_offset' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'MAX_PAGES' kindlehome.koplugin/lib/todos.lua \
        || ! grep -q 'payload.partial' kindlehome.koplugin/lib/dashboard_model.lua; then
    echo "FAIL: /todos pagination must be bounded and reported to the UI"
    fail=1
fi
if ! grep -q 'todos_timezone' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'edit_todos_timezone' kindlehome.koplugin/ui/menus.lua \
        || ! grep -q 'fetch_status' kindlehome.koplugin/lib/hnmd.lua; then
    echo "FAIL: timezone and /status support must be wired"
    fail=1
fi

# 11) Minimum screen updates: state changes that keep the layout must reuse
#     the open Shell and repaint only the body region with a non-flashing "ui"
#     refresh. Identical renders cost nothing, every 8th update is promoted to
#     "full" for e-ink ghosting, and only explicit refreshes show the indicator.
if ! grep -q 'UI_UPDATES_BEFORE_FULL = 8' kindlehome.koplugin/ui/shell.lua \
        || ! grep -q 'function Shell:_adopt_body' kindlehome.koplugin/ui/shell.lua \
        || ! grep -q 'function Shell:update_body' kindlehome.koplugin/ui/shell.lua \
        || ! grep -q 'UIManager:setDirty(self, "ui", region)' kindlehome.koplugin/ui/shell.lua; then
    echo "FAIL: Shell must swap bodies in place with a regional ui refresh and periodic full"
    fail=1
fi
for view in dashboard todos shopping; do
    if ! grep -q 'UiSignature' "kindlehome.koplugin/ui/$view.lua" \
            || ! grep -q '_painted_signature' "kindlehome.koplugin/ui/$view.lua" \
            || ! grep -q 'force_full' "kindlehome.koplugin/ui/$view.lua"; then
        echo "FAIL: $view must dedupe identical renders and reserve full rebuilds for layout changes"
        fail=1
    fi
done
if ! grep -q 'show_indicator' kindlehome.koplugin/main.lua \
        || ! grep -q 'indicator = false' kindlehome.koplugin/main.lua; then
    echo "FAIL: only explicit refreshes may paint the Updating indicator"
    fail=1
fi

# 12) On device (LuaJIT) Blitbuffer colors are FFI cdata: `color ~= nil` or
#     `color == nil` runs the cdata __eq metamethod and raises. Test colors by
#     truthiness instead.
if grep -rnE '(background|color|fgcolor|bgcolor)[[:space:]]*[~=]=[[:space:]]*nil' --include='*.lua' \
        kindlehome.koplugin/ui kindlehome.koplugin/lib >/dev/null; then
    echo "FAIL: never compare a Blitbuffer color with nil (cdata __eq raises on device)"
    fail=1
fi

# 13) SHOPPING module: JSON-only since hnmd contract 1.9.0 (/shopping.md,
#     /shopping/tags/{tag}.md and /shopping/top were retired), aisle grouping
#     in the native card, and the same write semantics as TODO'S.
if ! grep -q 'function Shopping.fetch_index' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'function Shopping.merge_payload' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'function Shopping.checkout' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'function Shopping.clear_purchased' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'function Shopping.bulk_create' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'if_match_for' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'function ShoppingState.apply' kindlehome.koplugin/lib/shopping_state.lua \
        || ! grep -q 'shopping_ttl_minutes' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'shopping_timezone' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'shopping_due_soon_days' kindlehome.koplugin/lib/config.lua \
        || ! grep -q 'function DashboardModel.build_shopping' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'function ShoppingCard.apply_fill' kindlehome.koplugin/ui/widget/shopping_card.lua \
        || ! grep -q 'kh:shopping:' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'ButtonDialog' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'function ShoppingView:apply_write' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'revision = item.revision' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'getShopping' kindlehome.koplugin/main.lua \
        || ! grep -q 'ShoppingCard.apply_fill(card' kindlehome.koplugin/ui/shopping_body.lua; then
    echo "FAIL: SHOPPING module wiring incomplete"
    fail=1
fi
if ! grep -q 'shopping = "SHOPPING"' kindlehome.koplugin/ui/widget/bottom_nav.lua \
        || ! grep -q '{ "dashboard", "todos", "shopping" }' kindlehome.koplugin/lib/dashboard_model.lua \
        || [ ! -f kindlehome.koplugin/assets/icons/nav/shopping.svg ] \
        || [ ! -f kindlehome.koplugin/assets/icons/nav/shopping-inverse.svg ] \
        || [ ! -f kindlehome.koplugin/assets/icons/action/more.svg ] \
        || ! grep -q 'Theme.icon_file(plugin_dir, "action", "more")' kindlehome.koplugin/ui/widget/shopping_card.lua; then
    echo "FAIL: the STORE placeholder must be replaced by the SHOPPING tab"
    fail=1
fi
# The backend retired these routes in 1.9.0: the client must never call them.
# Only quoted request paths count; the module comments may name the removed
# routes while documenting the migration.
if grep -rnE '"/shopping\.md|"/shopping/top|"/v1/shopping\.md|shopping%.[mM][dD]"' \
        --include='*.lua' kindlehome.koplugin >/dev/null; then
    echo "FAIL: shopping is JSON-only (1.9.0 removed /shopping.md, /shopping/top)"
    fail=1
fi
if grep -rn '"dashboard", "todos", "store"' --include='*.lua' kindlehome.koplugin >/dev/null; then
    echo "FAIL: the store placeholder tab must be gone"
    fail=1
fi
if grep -q 'article_store\|article_view\|Hnmd.download_article' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'items' kindlehome.koplugin/ui/widget/shopping_card.lua; then
    echo "FAIL: SHOPPING must render from the JSON index (no document chain)"
    fail=1
fi
# The server owns the currency (MXN since 1.9.0): it is read from responses,
# never sent (additionalProperties: false) and never defaulted to EUR locally.
if ! grep -q 'MXN = "\$"' kindlehome.koplugin/lib/dashboard_model.lua \
        || grep -q 'or "EUR"' kindlehome.koplugin/lib/shopping.lua \
        || grep -q 'body.currency' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'currency_mode = "server"' kindlehome.koplugin/lib/shopping.lua \
        || ! grep -q 'currency_cache_ok' kindlehome.koplugin/lib/shopping_state.lua \
        || ! grep -q 'price_minor' kindlehome.koplugin/lib/shopping.lua; then
    echo "FAIL: shopping currency must come from the server response (MXN, read-only)"
    fail=1
fi

# 14) List cards (TODO'S and SHOPPING) pack each page by real height: the body
#     walks a cursor and measures the rows that page will paint, so short rows
#     fit more items than the preferred count and the leftover stays under one
#     row. A local `MAX_ROWS`/`page_size > 10` cap is what left a hole where
#     another row would fit; spreading that hole between rows is also banned.
if ! grep -q 'function ListFit.paginate' kindlehome.koplugin/lib/render/list_fit.lua \
        || ! grep -q 'function ListFit.page_at' kindlehome.koplugin/lib/render/list_fit.lua \
        || ! grep -q 'function ListFit.ceiling' kindlehome.koplugin/lib/render/list_fit.lua \
        || ! grep -q 'ListFit.paginate(measure' kindlehome.koplugin/ui/todos_body.lua \
        || ! grep -q 'ListFit.paginate(measure' kindlehome.koplugin/ui/shopping_body.lua \
        || ! grep -q 'model_window' kindlehome.koplugin/ui/todos_body.lua \
        || ! grep -q 'model_window' kindlehome.koplugin/ui/shopping_body.lua \
        || ! grep -q 'ListFit.HARD_CAP' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'ListFit.DASHBOARD_CAP' kindlehome.koplugin/ui/dashboard_body.lua; then
    echo "FAIL: list pages must be packed by real height through lib/render/list_fit.lua"
    fail=1
fi
if grep -nE 'local (DEFAULT_ROWS|MAX_ROWS)[[:space:]]*=' kindlehome.koplugin/ui/todos_body.lua \
        kindlehome.koplugin/ui/shopping_body.lua >/dev/null; then
    echo "FAIL: no local row caps in the list bodies; use lib/render/list_fit.lua"
    fail=1
fi
# The body owns the cursor and the model must accept it, otherwise the pager
# cannot page through a packed list.
if ! grep -q 'task_offset' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'item_offset' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'todos_pages' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'shopping_pages' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'rows_digest' kindlehome.koplugin/lib/dashboard_model.lua; then
    echo "FAIL: the model must accept the packed cursor and expose a row digest"
    fail=1
fi
# Nothing is inserted between rows: the leftover is one block before the pager.
if grep -q 'full_page' kindlehome.koplugin/ui/widget/todos_card.lua \
        kindlehome.koplugin/ui/widget/shopping_card.lua \
        || grep -q 'slot.container' kindlehome.koplugin/ui/widget/todos_card.lua \
        kindlehome.koplugin/ui/widget/shopping_card.lua; then
    echo "FAIL: list cards must not spread the leftover between rows"
    fail=1
fi
if ! grep -q '_pagination' kindlehome.koplugin/ui/todos.lua \
        || ! grep -q '_pagination' kindlehome.koplugin/ui/shopping.lua \
        || ! grep -q 'body.pagination' kindlehome.koplugin/ui/todos_body.lua \
        || ! grep -q 'body.pagination' kindlehome.koplugin/ui/shopping_body.lua; then
    echo "FAIL: packed page breaks must be cached between bodies and views"
    fail=1
fi

# 15) Completed rows show when: one shared absolute stamp in the model, led by
#     "Done"/"Bought" so `line_fit` never clips it first, and no date-only
#     helper or per-row icon creeping back in.
if ! grep -q 'function DashboardModel.format_completed_at' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'Done " .. completed' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'Bought " .. completed' kindlehome.koplugin/lib/dashboard_model.lua \
        || ! grep -q 'use_24h' kindlehome.koplugin/lib/dashboard_model.lua; then
    echo "FAIL: completed rows must show an absolute Done/Bought stamp honouring the 12/24h setting"
    fail=1
fi
if grep -nE 'shop_day|"action", "(done|completed|bought)"' \
        kindlehome.koplugin/lib/dashboard_model.lua \
        kindlehome.koplugin/ui/widget/todos_card.lua \
        kindlehome.koplugin/ui/widget/shopping_card.lua >/dev/null; then
    echo "FAIL: completion info must stay text in the meta line, not a date-only helper or a new icon"
    fail=1
fi

# 16) Release packaging reads the version from _meta.lua and the notes from
#     CHANGELOG.md, so both must agree before a tag can publish.
version=$(sed -n 's/.*version = "\([^"]*\)".*/\1/p' kindlehome.koplugin/_meta.lua | head -1)
if [ -z "$version" ] || ! grep -q "^## \[$version\]" CHANGELOG.md; then
    echo "FAIL: _meta.lua version ($version) must have a matching CHANGELOG.md entry"
    fail=1
fi

if [ "$fail" -eq 0 ]; then
    echo "OK: plugin invariants (native scroll bodies, opaque shell, top-level repaint target, menu registration, streamed downloads, safe content root, sharp dashboard widgets, in-dashboard settings, visible pager icons, configurable Top Stories rows and persistent page, ephemeral article HTML, safe image links, todos writes, nav, refresh and row actions, filter-seeded creates, If-Match/304/identity/pagination, minimum screen updates, viewport-fitted list pages, no cdata nil comparisons)"
fi
exit "$fail"
