-- SPDX-License-Identifier: MIT
-- Shared page-fitting policy for the paginated list cards (TODO'S and SHOPPING).
--
-- The cards are packed by real height: a page starts at a cursor and grows one
-- row at a time until the next row no longer fits the viewport budget. Short
-- rows pack tighter than tall ones, so every page shows as many items as it
-- can and the leftover is always smaller than one row. Nothing is inserted
-- between rows; the caller only bottom-anchors the pager.
--
-- `PREFERRED_ROWS` is the starting estimate (and the floor for a short page),
-- never a cap: sizing every list on a hard-coded six is what left the cards
-- half empty on screens where ten or more rows fit. The real ceiling comes
-- from the geometry (`ceiling`) and from the caller's measurement (`paginate`).
--
-- This module is intentionally dependency free so both the UI bodies (which
-- also pass a device-scaled minimum row height) and lib/dashboard_model.lua
-- can require it.

local ListFit = {}

ListFit.PREFERRED_ROWS = 6
-- Upper bound for a list page. Small enough that one measurement never lays
-- out an unreasonable amount of text on a Kindle, large enough that the
-- geometry, not this number, decides the page size.
ListFit.HARD_CAP = 24
-- Top Stories keeps its own documented cap: the dashboard degrades from the
-- configured preferred count down to 1 before it scrolls (see AGENTS.md).
ListFit.DASHBOARD_CAP = 10

local function clamp_int(value, lo, hi)
    local n = math.floor(tonumber(value) or lo)
    if n < lo then n = lo end
    if n > hi then n = hi end
    return n
end

-- Ceiling for the row search: the shortest possible row is the 48dp touch
-- slot, so `available_h / min_row_h` can never be exceeded by a real card.
-- `measure` still decides what actually fits; this only bounds the search.
function ListFit.ceiling(available_h, min_row_h, hard_cap)
    available_h = tonumber(available_h) or 0
    min_row_h = tonumber(min_row_h) or 0
    if min_row_h < 1 then min_row_h = 1 end
    if available_h < 0 then available_h = 0 end
    local cap = clamp_int(hard_cap or ListFit.HARD_CAP, 1, ListFit.HARD_CAP)
    local n = math.floor(available_h / min_row_h)
    if n < 1 then n = 1 end
    if n > cap then n = cap end
    return n
end

-- Largest `count` in [1, start] that fits at `offset`, or nil when even one
-- row does not fit. `measure(offset, count)` must be monotonic: a taller page
-- never measures shorter, which holds for the card builders. The search starts
-- at `start` (the previous page's count) and only probes one row up before a
-- binary search, so a page whose count is already maximal costs two measures.
local function fit_at(measure, offset, start, limit)
    if not measure(offset, start) then
        local lo, hi, best = 1, start - 1, nil
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            if measure(offset, mid) then
                best = mid
                lo = mid + 1
            else
                hi = mid - 1
            end
        end
        return best
    end
    if start >= limit or not measure(offset, start + 1) then
        return start
    end
    local lo, hi, best = start + 2, limit, start + 1
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if measure(offset, mid) then
            best = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return best
end

-- Pack `total` rows into pages. `measure(offset, count)` returns true when a
-- page with `count` rows starting at the 0-based `offset` fits. Returns an
-- array of `{ offset, count }` (1-based page order), or nil when even a single
-- row does not fit and the caller must fall back to native scrolling.
function ListFit.paginate(measure, total, preferred, hard_cap)
    total = math.floor(tonumber(total) or 0)
    if total < 0 then total = 0 end
    if total == 0 then return {} end
    local cap = clamp_int(hard_cap or ListFit.HARD_CAP, 1, ListFit.HARD_CAP)
    -- A list that fits on one page has no pager, so its card is shorter than
    -- the same rows split across pages. Check that case first: without it the
    -- pager height could hide a valid single-page solution.
    if total <= cap and measure(0, total) then
        return { { offset = 0, count = total } }
    end
    local guess = clamp_int(preferred or 1, 1, cap)
    local pages = {}
    local offset = 0
    while offset < total do
        local limit = total - offset
        if limit > cap then limit = cap end
        local start = guess
        if start > limit then start = limit end
        local count = fit_at(measure, offset, start, limit)
        if not count then return nil end
        pages[#pages + 1] = { offset = offset, count = count }
        offset = offset + count
        guess = count
    end
    return pages
end

-- Entry for a 1-based page number, clamped to the packed pages. Returns
-- `entry, page` or `nil, 0` for an empty list.
function ListFit.page_at(pages, page)
    if not pages or #pages == 0 then return nil, 0 end
    local n = clamp_int(page or 1, 1, #pages)
    return pages[n], n
end

return ListFit
