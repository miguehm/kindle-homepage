-- SPDX-License-Identifier: MIT
-- Smoke test: absolute completion stamps for done/purchased rows (Lua 5.1).
local PLUGIN = (arg and arg[1] or ".") .. "/"
local DashboardModel = dofile(PLUGIN .. "lib/dashboard_model.lua")

-- Round-trip through the device's local zone: os.time reads the fields as
-- local, the ISO is its UTC form and the formatter converts it back, so the
-- expected label does not depend on the machine's timezone.
local function local_iso(fields)
    return os.date("!%Y-%m-%dT%H:%M:%SZ", os.time(fields))
end
local function local_now(fields)
    return os.time(fields)
end

local iso = local_iso{ year = 2026, month = 6, day = 15, hour = 14, min = 5, sec = 0 }
local now = local_now{ year = 2026, month = 6, day = 20, hour = 9, min = 0, sec = 0 }

local stamp_12h = DashboardModel.format_completed_at(iso, { clock_24h = false }, now)
assert(stamp_12h == "15 Jun, 2:05 PM", "12h completion stamp wrong: " .. tostring(stamp_12h))
local stamp_24h = DashboardModel.format_completed_at(iso, { clock_24h = true }, now)
assert(stamp_24h == "15 Jun, 14:05", "24h completion stamp wrong: " .. tostring(stamp_24h))

-- A completion from a previous year keeps the year, so an old Done/Purchased
-- row cannot be mistaken for this year; the current year stays out (the row is
-- a single clipped line).
local older = local_iso{ year = 2025, month = 12, day = 31, hour = 23, min = 30, sec = 0 }
assert(DashboardModel.format_completed_at(older, { clock_24h = true }, now) == "31 Dec 2025, 23:30",
    "an older completion must carry its year")
assert(DashboardModel.format_completed_at(iso, { clock_24h = true }, now) == "15 Jun, 14:05",
    "the current year must stay out of the stamp")

-- Missing or malformed values never produce a stamp.
assert(DashboardModel.format_completed_at(nil, { clock_24h = true }, now) == nil,
    "a nil completion value must not render")
for _, value in ipairs({ "", "not-a-date", "2026-06-15", "15/06/2026 14:05" }) do
    assert(DashboardModel.format_completed_at(value, { clock_24h = true }, now) == nil,
        "invalid completion value must not render: " .. tostring(value))
end

-- RFC3339 offsets are converted to the device zone, the same way the hero clock
-- and the due-date presets work.
local offset_iso = "2026-06-15T14:05:00+02:00"
local offset_stamp = DashboardModel.format_completed_at(offset_iso, { clock_24h = true }, now)
assert(offset_stamp ~= nil, "an RFC3339 offset must parse")
local parsed = DashboardModel.parse_time(offset_iso)
assert(offset_stamp:find(os.date("%H:%M", parsed), 1, true) ~= nil,
    "an RFC3339 offset must be converted to the device zone")

print("OK completion time smoke: 12h/24h, year rule, offsets and invalid values")
