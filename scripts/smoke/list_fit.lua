-- SPDX-License-Identifier: MIT
-- Smoke test: list page packing (Lua 5.1). Pure arithmetic, no widgets.
local PLUGIN = (arg and arg[1] or ".") .. "/"

local ListFit = dofile(PLUGIN .. "lib/render/list_fit.lua")

assert(ListFit.PREFERRED_ROWS == 6 and ListFit.HARD_CAP == 24,
    "list fit constants changed unexpectedly")
assert(ListFit.ceiling(484, 48) == 10, "ceiling must bound by the 48dp touch slot")
assert(ListFit.ceiling(120, 48) == 2, "short viewports must lower the ceiling")
assert(ListFit.ceiling(5000, 48) == ListFit.HARD_CAP,
    "the hard cap must bound the search")
assert(ListFit.ceiling(484, 0) == ListFit.HARD_CAP,
    "a zero row height must degrade to 1 and hit the hard cap, not divide by zero")

-- Build a measure that sums the heights of the rows in [offset, offset+count).
local function measure_for(heights, budget)
    return function(offset, count)
        local total = 0
        for index = offset + 1, offset + count do
            total = total + (heights[index] or 0)
        end
        return total <= budget
    end
end

local function assert_covers(pages, total, label)
    assert(pages and #pages > 0, label .. ": expected pages, got nil")
    local cursor = 0
    for _, page in ipairs(pages) do
        assert(page.offset == cursor, label .. ": page cursor must be contiguous")
        assert(page.count > 0, label .. ": empty page")
        cursor = cursor + page.count
    end
    assert(cursor == total, label .. ": pages must cover every row exactly once")
end

-- Twenty short rows: ten per page on a 484dp budget.
local short = {}
for index = 1, 20 do short[index] = 48 end
local short_pages = ListFit.paginate(measure_for(short, 484), 20, 6, 24)
assert_covers(short_pages, 20, "short rows")
assert(#short_pages == 2 and short_pages[1].count == 10 and short_pages[2].count == 10,
    "short rows must pack ten per page, not the preferred six")

-- Tall rows (details): four per page.
local tall = {}
for index = 1, 9 do tall[index] = 105 end
local tall_pages = ListFit.paginate(measure_for(tall, 484), 9, 6, 24)
assert_covers(tall_pages, 9, "tall rows")
assert(tall_pages[1].count == 4 and tall_pages[3].count == 1,
    "tall rows must pack four per page and leave a one-row last page")

-- Mixed heights: the first page pays for the three tall rows, later pages pack
-- ten short rows. This is the case the old worst-case probe underfilled.
local mixed = {}
for index = 1, 20 do mixed[index] = (index <= 3) and 105 or 48 end
local mixed_pages = ListFit.paginate(measure_for(mixed, 484), 20, 6, 24)
assert_covers(mixed_pages, 20, "mixed rows")
assert(mixed_pages[1].count == 6,
    "three tall + three short rows must fill the first page, got " .. tostring(mixed_pages[1].count))
assert(mixed_pages[2].count == 10,
    "the next page has only short rows and must pack ten, got " .. tostring(mixed_pages[2].count))

-- A short list fits on one page and has no pager.
local few = { 48, 48, 48 }
local few_pages = ListFit.paginate(measure_for(few, 484), 3, 6, 24)
assert(#few_pages == 1 and few_pages[1].offset == 0 and few_pages[1].count == 3,
    "a short list must fit on a single page")

-- A single row taller than the budget means native scrolling.
local huge = { 600, 48 }
assert(ListFit.paginate(measure_for(huge, 484), 2, 6, 24) == nil,
    "a row taller than the card must return nil for the scroll fallback")

-- Empty list and page clamping.
assert(#ListFit.paginate(measure_for({}, 484), 0, 6, 24) == 0,
    "an empty list must have no pages")
local entry, page = ListFit.page_at(short_pages, 99)
assert(entry == short_pages[#short_pages] and page == #short_pages,
    "page_at must clamp to the last packed page")
local none, zero = ListFit.page_at({}, 1)
assert(none == nil and zero == 0, "page_at must report no page for an empty list")

print("OK list fit smoke: short=10 tall=4 mixed=6/10 pages=" .. tostring(#short_pages))
