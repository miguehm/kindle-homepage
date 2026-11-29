-- SPDX-License-Identifier: MIT
-- Clock, battery and network strings shared by the dashboard, TODO'S and
-- SHOPPING views. Every read is pcall-guarded: these run while painting and
-- must never take the UI down when a platform call is missing.
local Device = require("device")
local NetworkMgr = require("ui/network/manager")

local Status = {}

function Status.clock()
    local ok_time, t = pcall(os.date, "*t")
    local ok_str, date_str = pcall(os.date, "%A, %B %d, %Y")
    local ok_hm, time_str = pcall(os.date, "%H:%M")
    if not (ok_time and t and ok_str and ok_hm) then
        return "Date unavailable", "Time unavailable"
    end
    return date_str, time_str
end

function Status.battery(config)
    if config and not config:get("show_battery") then return "Battery: hidden" end
    local ok, powerd = pcall(function() return Device:getPowerDevice() end)
    if not ok or not powerd then return "Battery: unavailable" end
    local parts = {}
    local ok_cap, cap = pcall(function() return powerd:getCapacity() end)
    if ok_cap and cap ~= nil then table.insert(parts, tostring(cap) .. "%") end
    local charging = nil
    if type(powerd.isCharging) == "function" then
        local ok_c, c = pcall(function() return powerd:isCharging() end)
        if ok_c then charging = c end
    elseif type(powerd.is_charging) == "function" then
        local ok_c, c = pcall(function() return powerd:is_charging() end)
        if ok_c then charging = c end
    end
    if charging == true then
        table.insert(parts, "charging")
    elseif charging == false and #parts > 0 then
        table.insert(parts, "not charging")
    end
    if #parts == 0 then return "Battery: unavailable" end
    return "Battery: " .. table.concat(parts, ", ")
end

function Status.network(config)
    if config and not config:get("show_network") then return "Network: hidden" end
    local connected = false
    local ok_conn, conn = pcall(function() return NetworkMgr:isConnected() end)
    if ok_conn then connected = conn and true or false end
    if not connected then return "Network: disconnected" end
    local ssid = nil
    local ok_info, info = pcall(function()
        if type(NetworkMgr.getNetworkInfo) == "function" then
            return NetworkMgr:getNetworkInfo()
        end
        if type(NetworkMgr.getCurrentNetwork) == "function" then
            return NetworkMgr:getCurrentNetwork()
        end
        return nil
    end)
    if ok_info and type(info) == "table" then
        ssid = info.ssid or info.SSID
    end
    if type(ssid) == "string" and ssid ~= "" then
        return "Network: connected (" .. ssid .. ")"
    end
    return "Network: connected"
end

return Status
