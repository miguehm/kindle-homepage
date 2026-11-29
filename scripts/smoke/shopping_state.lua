-- SPDX-License-Identifier: MIT
-- Smoke test: shopping cache-first state (Lua 5.1): JSON-only index, ETag/304
-- revalidation, TTL, invalidation, stale fallback and the disabled guard.
local PLUGIN = (arg and arg[1] or ".") .. "/"

package.preload["lib/logger"] = function()
    return { info = function() end, warn = function() end, err = function() end }
end

local JSON_NULL = setmetatable({}, { __tostring = function() return "null" end })
package.preload["rapidjson"] = function()
    return { null = JSON_NULL, encode = function() return "{}" end, decode = function() return {} end }
end

local calls = {}
local failure = nil
local not_modified = false
package.preload["lib/http"] = function()
    local function respond(url, opts)
        table.insert(calls, { url = url, opts = opts })
        if failure then return failure end
        if not_modified and opts.if_none_match then
            return { ok = true, status = 304, not_modified = true,
                     headers = { etag = 'W/"shop-1"' } }
        end
        return {
            ok = true, status = 200,
            headers = { etag = 'W/"shop-1"', ["content-type"] = "application/json" },
            json = {
                schema_version = 1,
                generated_at = "2026-11-28T10:00:00Z",
                filter = { tag = nil, status = "all", due_days = 3 },
                counts = { open = 2, purchased = 1, total = 3, due_soon = 0, overdue = 0 },
                totals = { currency = "MXN", open_minor = 340, purchased_minor = 110,
                           total_minor = 450, unpriced_open = 1 },
                tags = { { tag = "frescos", open = 1, purchased = 1, total = 2,
                           due_soon = 0, overdue = 0 } },
                offset = 0, limit = 500, returned_count = 2, truncated = false,
                has_more = false, next_offset = nil,
                items = {
                    { id = "a1", title = "Patatas", tags = { "frescos" }, quantity = 2,
                      unit = "kg", price_minor = 240, purchased = false, revision = 1 },
                    { id = "b2", title = "Pilas", tags = {}, quantity = 1, purchased = false,
                      revision = 1 },
                },
            },
        }
    end
    return { get_json = respond }
end

local store = {}
local Cache = {}
function Cache:new(paths)
    local o = setmetatable({}, self)
    self.__index = self
    o.store = store
    return o
end
function Cache:read(name)
    local env = store[name]
    if not env then return nil, "missing" end
    return env
end
function Cache:is_expired(env, now)
    return (env.fetched_at + env.ttl_seconds) <= (now or os.time())
end
function Cache:write(name, opts)
    store[name] = {
        schema_version = 2,
        fetched_at = opts.fetched_at or os.time(),
        ttl_seconds = opts.ttl_seconds or 0,
        source = opts.source or name,
        status = opts.status or "ok",
        error = opts.error,
        etag = opts.etag,
        payload = opts.payload,
    }
    return true
end
function Cache:remove(name)
    store[name] = nil
    return true
end
function Cache:mark_stale(env, kind, detail)
    env.status = "stale"
    env.error = { kind = kind or "unknown", detail = detail }
    return env
end
package.preload["lib/cache"] = function() return Cache end

local Refresh = dofile(PLUGIN .. "lib/refresh.lua")
package.preload["lib/refresh"] = function() return Refresh end

local ShoppingState = dofile(PLUGIN .. "lib/shopping_state.lua")

local values = {
    hnmd_base_url = "https://example.com/v1",
    hnmd_api_key = "",
    http_timeout_s = 6,
    http_max_bytes = 262144,
    shopping_enabled = true,
    shopping_ttl_minutes = 5,
    shopping_due_soon_days = 3,
    shopping_timezone = "",
    refresh_budget_s = 20,
}
local config = { get = function(_, key) return values[key] end }
local paths = {}

local first = ShoppingState.load(config, paths, { allow_network = true })
assert(first.status == "ok" and first.payload.counts.open == 2, "first load failed")
assert(#calls == 1 and calls[1].url
    == "https://example.com/v1/shopping?status=all&limit=500&offset=0&due_days=3",
    "shopping index URL wrong: " .. tostring(calls[1] and calls[1].url))
assert(store["shopping.json"].etag == 'W/"shop-1"', "weak ETag must be cached")
assert(store["shopping.json"].payload.currency_mode == "server",
    "the cached payload must mark its currency as server-owned")
assert(type(first.fetched_at) == "number", "fetched_at missing")

calls = {}
local cached = ShoppingState.load(config, paths, { allow_network = true })
assert(cached.status == "ok" and cached.from_cache == true, "cache hit failed")
assert(#calls == 0, "a fresh cache must not hit the network")

-- Expired cache: the stored ETag is revalidated and a 304 keeps the payload.
store["shopping.json"].fetched_at = 0
store["shopping.json"].ttl_seconds = 0
not_modified = true
local revalidated = ShoppingState.load(config, paths, { allow_network = true })
assert(revalidated.status == "ok" and revalidated.stale == false,
    "304 must keep the cached list usable")
assert(revalidated.payload.counts.open == 2, "304 must keep the cached payload")
assert(calls[1].opts.if_none_match == 'W/"shop-1"', "If-None-Match must use the cached ETag")
assert(store["shopping.json"].payload ~= nil, "304 must not drop the cached payload")
not_modified = false

ShoppingState.invalidate(paths)
assert(store["shopping.json"].status == "stale" and store["shopping.json"].fetched_at == 0,
    "invalidate failed")

assert(ShoppingState.apply(paths, first.payload) == true, "local apply failed")
assert(store["shopping.json"].status == "ok" and store["shopping.json"].ttl_seconds == 0,
    "local apply must write a fresh but immediately refreshable envelope")
assert(store["shopping.json"].payload.counts.open == 2, "local apply lost the payload")

calls = {}
failure = { ok = false, status = 401, error_kind = "http_401", body = "{}" }
local stale = ShoppingState.load(config, paths, { allow_network = true })
assert(stale.status == "stale" and stale.stale == true, "stale fallback failed")
assert(stale.payload and stale.payload.counts.open == 2, "stale payload lost")
assert(stale.error_kind == "http_401", "stale error kind lost")
assert(stale.message and stale.message ~= "", "stale message missing")

-- A cache written before the currency marker (or with a foreign currency) is
-- dropped and refetched; amounts are never shown with the wrong symbol.
local function seed(payload)
    store["shopping.json"] = {
        schema_version = 2,
        fetched_at = os.time(),
        ttl_seconds = 3600,
        source = "shopping",
        status = "ok",
        etag = 'W/"legacy"',
        payload = payload,
    }
end
local legacy_payload = {
    schema_version = 1,
    counts = { open = 1, purchased = 0, total = 1, due_soon = 0, overdue = 0 },
    totals = { currency = "EUR", open_minor = 100, purchased_minor = 0,
               total_minor = 100, unpriced_open = 0 },
    items = { { id = "old", title = "Viejo", tags = {}, quantity = 1,
                price_minor = 100, currency = "EUR", purchased = false, revision = 1 } },
}
seed(legacy_payload)
calls = {}
failure = nil
local refreshed = ShoppingState.load(config, paths, { allow_network = true })
assert(#calls == 1, "a legacy currency cache must be discarded and refetched")
assert(refreshed.payload.totals.currency == "MXN"
    and refreshed.payload.currency_mode == "server",
    "the refetched payload must use the server currency")
assert(store["shopping.json"].payload.currency_mode == "server",
    "the cache must be rewritten with the server currency")

seed(legacy_payload)
calls = {}
local offline_legacy = ShoppingState.load(config, paths, { allow_network = false })
assert(offline_legacy.status == "error" and offline_legacy.payload == nil,
    "an incompatible cache must not be shown offline")
assert(#calls == 0, "offline must not try the network")

values.shopping_enabled = false
local disabled = ShoppingState.load(config, paths, { allow_network = true })
assert(disabled.status == "disabled", "disabled guard failed")

assert(store["shopping_top.json"] == nil, "shopping must not use a /shopping/top cache")

print("OK shopping state smoke: cache hit, ETag/304, legacy currency drop, stale, disabled")
