-- SPDX-License-Identifier: MIT
-- Client-generated ids for idempotent creation (hnmd 1.5.0+).
--
-- Tasks and shopping items both accept a client `id`: if the response is lost,
-- a manual retry returns the stored object instead of creating a duplicate.
local Id = {}

math.randomseed((tonumber(os.time()) or 1) + math.floor((os.clock() or 0) * 1000))

local function pair(n)
    return string.format("%04x%04x", math.floor(n / 65536) % 65536, n % 65536)
end

-- 16 hex chars; stays inside the server's ^[A-Za-z0-9_-]{1,64}$ pattern.
function Id.new_id()
    local t = tonumber(os.time()) or 0
    local r = math.random(0, 2147483647)
    return pair(t) .. pair(r)
end

return Id
