-- SPDX-License-Identifier: MIT
local Cache = require("lib/cache")
local Logger = require("lib/logger")
local Messages = require("ui/messages")
local Refresh = require("lib/refresh")
local Shopping = require("lib/shopping")

local ShoppingState = {}

local function build_line(payload, is_stale)
    local counts = payload and payload.counts or {}
    local line = string.format("SHOPPING — %d open, %d purchased",
        counts.open or 0, counts.purchased or 0)
    if is_stale then line = line .. " (stale)" end
    return line
end

local function finish(res, source)
    local env = res.envelope
    local payload = env and env.payload or nil
    local is_stale = res.stale or (env and env.status == "stale") or false
    local err_kind = res.error_kind or (env and env.error and env.error.kind) or nil
    local fetched_at = env and env.fetched_at or nil

    if payload and type(payload) == "table" then
        return {
            status = is_stale and "stale" or "ok",
            line = build_line(payload, is_stale),
            payload = payload,
            fetched_at = fetched_at,
            stale = is_stale,
            error_kind = err_kind,
            from_cache = res.from_cache,
            message = is_stale and Messages.shopping(err_kind) or nil,
        }
    end

    local msg = Messages.shopping(err_kind, "error")
    Logger.warn("shopping_state", "unavailable", { source = source, kind = err_kind })
    return {
        status = "error",
        line = msg,
        message = msg,
        payload = nil,
        fetched_at = fetched_at,
        stale = is_stale,
        error_kind = err_kind,
        from_cache = res.from_cache,
    }
end

-- The amount is only meaningful in the currency the server used when the
-- payload was produced. hnmd 1.9.0 fixed it to MXN and reinterprets stored
-- price_minor values without conversion, so a cache written before the
-- `currency_mode` marker (or with a different/stale code) must be dropped and
-- refetched instead of being shown with the wrong symbol.
local function currency_cache_ok(payload)
    if type(payload) ~= "table" then return false end
    if payload.currency_mode ~= "server" then return false end
    local totals = payload.totals
    local code = type(totals) == "table" and totals.currency or nil
    if type(code) ~= "string" or not code:match("^[A-Z][A-Z][A-Z]$") then return false end
    for _, item in ipairs(payload.items or {}) do
        local item_code = item.currency
        if item_code ~= nil and item_code ~= "" and item_code ~= code then return false end
    end
    return true
end

local function ttl_seconds(config)
    return math.max(60, (tonumber(config:get("shopping_ttl_minutes")) or 5) * 60)
end

function ShoppingState.load(config, paths, opts)
    opts = opts or {}
    if config and config:get("shopping_enabled") == false then
        return { status = "disabled", line = "SHOPPING: disabled", payload = nil }
    end
    local cache = Cache:new(paths)
    local cached = cache:read("shopping.json")
    if cached and not currency_cache_ok(cached.payload) then
        Logger.warn("shopping_state", "currency_cache_dropped", {
            mode = tostring(cached.payload and cached.payload.currency_mode),
        })
        cache:remove("shopping.json")
    end
    local res = Refresh.load_source(cache, {
        name = "shopping.json",
        ttl_seconds = ttl_seconds(config),
        source = "shopping",
        allow_network = opts.allow_network ~= false,
        budget = opts.budget,
        fetch_fn = function(cached)
            return Shopping.fetch_index(config, {
                status = "all",
                due_days = config and config:get("shopping_due_soon_days") or nil,
                etag = cached and cached.etag or nil,
            })
        end,
    })
    return finish(res, "shopping")
end

-- Persist a locally merged payload after a successful write. ttl_seconds = 0
-- means the next load refreshes from the server when online, while offline
-- clients keep the merged payload as a stale fallback.
function ShoppingState.apply(paths, payload)
    if not paths or type(payload) ~= "table" then return false end
    local cache = Cache:new(paths)
    local ok = cache:write("shopping.json", {
        fetched_at = os.time(),
        ttl_seconds = 0,
        source = "shopping",
        status = "ok",
        payload = payload,
    })
    if not ok then
        Logger.warn("shopping_state", "apply_write_failed", { source = "shopping" })
    end
    return ok
end

function ShoppingState.invalidate(paths)
    local cache = Cache:new(paths)
    for _, name in ipairs({ "shopping.json" }) do
        local env = cache:read(name)
        if env then
            cache:write(name, {
                fetched_at = 0,
                ttl_seconds = 0,
                source = env.source or name,
                status = "stale",
                error = { kind = "invalidated", detail = "local_write" },
                payload = env.payload,
            })
        end
    end
end

return ShoppingState
