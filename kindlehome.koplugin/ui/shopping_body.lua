-- SPDX-License-Identifier: MIT
-- SHOPPING body: optional hint, filter chips (status + aisle) and the SHOPPING
-- card with the bottom nav fixed below. Same cost model as the dashboard and
-- TODO'S: chips are built once per body and only the card is rebuilt while
-- packing.
--
-- Pages are packed by real height: the body starts at a cursor, measures the
-- card with the rows that page will actually paint (including the real aisle
-- headers) and grows until the next row no longer fits. A page with short
-- titles or few aisles therefore shows more items than one with `details` or
-- many headers, and the leftover is always smaller than one row. The breaks
-- are cached by layout key, so page turns, clock ticks and refreshes that do
-- not change the geometry cost no measurement.
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local LeftContainer = require("ui/widget/container/leftcontainer")
local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")

local Theme = require("lib/render/theme")
local ListFit = require("lib/render/list_fit")
local BodyWrapper = require("ui/widget/body_wrapper")
local DesignText = require("ui/widget/design_text")
local NoticeBox = require("ui/widget/notice_box")
local BottomNav = require("ui/widget/bottom_nav")
local TagChips = require("ui/widget/tag_chips")
local ShoppingCard = require("ui/widget/shopping_card")

local ShoppingBody = {}

local function free(widget)
    if widget and type(widget.free) == "function" then widget:free() end
end

-- Status chips and aisle chips stacked as one "filters" section.
function ShoppingBody.build_filters(model, config, content_w, callbacks)
    if not model.shopping then return nil end
    local group = VerticalGroup:new{ align = "left" }
    local status_chips = TagChips.build_status(model.shopping, config, content_w, {
        on_status = callbacks.on_status,
        show_parent = callbacks.show_parent,
    })
    if status_chips then table.insert(group, status_chips) end
    local chips = TagChips.build(model.shopping, config, content_w, {
        on_tag = callbacks.on_tag,
        show_parent = callbacks.show_parent,
    })
    if chips then
        if #group > 0 then table.insert(group, DesignText.span(config, Theme.space.sm)) end
        table.insert(group, chips)
    end
    if #group == 0 then return nil end
    return group
end

function ShoppingBody.build_card(model, config, content_w, callbacks, fill_height)
    if not model.shopping then return nil end
    return ShoppingCard.build(model.shopping, config, content_w, callbacks, fill_height)
end

local function build_fixed(model, config, content_w, callbacks)
    local fixed = {}
    if model.hint then
        table.insert(fixed, { key = "hint", widget = NoticeBox.build(model.hint, content_w, config, {
            on_retry = callbacks.on_refresh, show_parent = callbacks.show_parent,
        }) })
    end
    local filters = ShoppingBody.build_filters(model, config, content_w, callbacks)
    if filters then table.insert(fixed, { key = "filters", widget = filters }) end
    return fixed
end

local function assemble(fixed, card, config)
    local root = VerticalGroup:new{ align = "left" }
    local gap = Theme.px(config, "section_gap")
    for _, section in ipairs(fixed) do
        if #root > 0 then table.insert(root, VerticalSpan:new{ width = gap }) end
        table.insert(root, section.widget)
    end
    if card then
        if #root > 0 then table.insert(root, VerticalSpan:new{ width = gap }) end
        table.insert(root, card)
    end
    return root
end

-- Everything that can change which rows fit a page. Equal keys reuse the
-- cached breaks without measuring.
local function layout_key(model, config, viewport_h, content_w, fixed)
    local shopping = model.shopping or {}
    local fixed_h = 0
    for _, section in ipairs(fixed) do fixed_h = fixed_h + section.widget:getSize().h end
    return table.concat({
        viewport_h, content_w, Theme.scale(config), fixed_h, #fixed,
        shopping.total or 0, shopping.visible_count or 0, shopping.longest or 0,
        shopping.rows_digest or 0,
        shopping.active_tag or "", shopping.active_status or "",
        shopping.message and 1 or 0, shopping.truncated and 1 or 0, shopping.partial and 1 or 0,
    }, ":")
end

-- Height available to the card: the viewport minus the nav, the fixed sections
-- and the section gaps that `assemble` inserts before each of them.
local function card_budget(viewport_h, fixed, config)
    local fixed_h = 0
    for _, section in ipairs(fixed) do fixed_h = fixed_h + section.widget:getSize().h end
    return viewport_h - fixed_h - #fixed * Theme.px(config, "section_gap")
end

function ShoppingBody.build(model, config, width, height, callbacks)
    callbacks = callbacks or {}
    local nav = BottomNav:new{
        tabs = model.nav and model.nav.tabs,
        active = model.nav and model.nav.active,
        config = config,
        plugin_dir = callbacks.plugin_dir,
        on_tab = callbacks.on_nav,
        show_parent = callbacks.show_parent,
    }
    local viewport_h = math.max(1, height - nav:getSize().h)
    local bar = ScrollableContainer:getScrollbarWidth()
    local margin = Theme.margin(config)
    local content_w = math.max(1, width - 2 * margin)
    local preferred = ListFit.PREFERRED_ROWS
    local fixed = build_fixed(model, config, content_w, callbacks)
    local key = layout_key(model, config, viewport_h, content_w, fixed)
    local total = tonumber(model.shopping and model.shopping.visible_count) or 0
    local budget_h = card_budget(viewport_h, fixed, config)
    -- The shortest possible row is the 48dp touch slot, so this bounds the
    -- search without measuring; `measure` decides what actually fits. The
    -- filtered item count is a second, exact bound: no page can show more.
    local ceiling = ListFit.ceiling(budget_h, Theme.hit_size(config))
    if total > 0 and total < ceiling then ceiling = total end
    if preferred > ceiling then preferred = ceiling end
    if preferred < 1 then preferred = 1 end

    local function window_model(offset, count, page, pages)
        if type(callbacks.model_window) == "function" then
            return callbacks.model_window(offset, count, page, pages) or model
        end
        if type(callbacks.model_for) == "function" then
            return callbacks.model_for(count) or model
        end
        return model
    end

    local probes = 0
    local function measure(offset, count)
        probes = probes + 1
        -- A page that does not hold every remaining row will show the pager,
        -- so charge its height during the measurement too.
        local pages = (total > count) and 2 or 1
        local measured = window_model(offset, count, 1, pages)
        local card = ShoppingBody.build_card(measured, config, content_w, callbacks)
        local fits = card ~= nil and card:getSize().h <= budget_h
        free(card)
        return fits
    end

    local cached = callbacks.pagination
    local pages
    if cached and cached.key == key and cached.breaks then
        pages = cached.breaks
    elseif total == 0 then
        pages = {}
    else
        pages = ListFit.paginate(measure, total, preferred, ceiling)
    end

    local scroll, filler, viewport, root, card, chosen_model, page, rows
    if not pages then
        -- Even one row is taller than the card: keep the native scroll fallback.
        content_w = math.max(1, width - bar - 2 * margin)
        rows = 1
        chosen_model = (type(callbacks.model_for) == "function")
            and callbacks.model_for(rows) or model
        page = chosen_model.shopping and chosen_model.shopping.page or 1
        for _, section in ipairs(fixed) do free(section.widget) end
        fixed = build_fixed(chosen_model, config, content_w, callbacks)
        card = ShoppingBody.build_card(chosen_model, config, content_w, callbacks)
        root = assemble(fixed, card, config)
    else
        local entry
        entry, page = ListFit.page_at(pages, callbacks.page or 1)
        if entry then
            rows = entry.count
            chosen_model = window_model(entry.offset, entry.count, page, #pages)
        else
            rows = 0
            page = 1
            chosen_model = window_model(0, 0, page, 0)
        end
        card = ShoppingBody.build_card(chosen_model, config, content_w, callbacks)
        root = assemble(fixed, card, config)
        if card then
            ShoppingCard.apply_fill(card, budget_h)
            if root.resetLayout then root:resetLayout() end
        end
    end
    local page_widget = LeftContainer:new{ dimen = Geom:new{ w = content_w, h = root:getSize().h }, root }
    local row = HorizontalGroup:new{ align = "top" }
    table.insert(row, HorizontalSpan:new{ width = Theme.margin(config) })
    table.insert(row, page_widget)
    if not pages then
        scroll = ScrollableContainer:new{
            dimen = Geom:new{ w = width, h = viewport_h },
            row,
        }
        scroll.dialog = callbacks.show_parent
        scroll.show_parent = callbacks.show_parent
        viewport = scroll
    else
        filler = VerticalSpan:new{ width = math.max(0, viewport_h - row:getSize().h) }
        viewport = row
    end

    local group = VerticalGroup:new{ align = "left" }
    table.insert(group, viewport)
    if filler then table.insert(group, filler) end
    table.insert(group, nav)

    local body = BodyWrapper:new{}
    body[1] = group
    body.dimen = Geom:new{ x = 0, y = 0, w = width, h = height }
    body.scroll = scroll
    body.viewport = viewport
    body.filler = filler
    body.nav = nav
    body.page = page_widget
    body.root = root
    body.card = card
    body.model = chosen_model
    body.rows = rows or 0
    body.page_number = page or 1
    body.pages = pages and #pages or 0
    body.probes = probes
    body.content_width = content_w
    body.fits = scroll == nil
    body.pagination = pages and { key = key, breaks = pages } or nil

    local y = 0
    for index, child in ipairs(root) do
        for _, section in ipairs(fixed) do
            if child == section.widget then body:track_section(section.key, root, index, margin, y) end
        end
        if child == card then body:track_section("card", root, index, margin, y) end
        y = y + child:getSize().h
    end
    if body.fits and chosen_model.shopping and (chosen_model.shopping.pages or 0) > 1 then
        body:enable_swipe(callbacks.on_next_page, callbacks.on_prev_page)
    end
    return body
end

return ShoppingBody
