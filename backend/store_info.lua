-- Steam store details for managed shortcuts, cached on disk.
local logger = require("logger")
local fs = require("fs")
local utils = require("utils")
local cjson = require("json")
local millennium = require("millennium")
local constants = require("constants")
local helpers = require("helpers")
local steam_store = require("steam_store")
local sync = require("sync")
local vdf = require("vdf")

local MAX_AGE_SECONDS = 7 * 24 * 60 * 60
local MAX_SCREENSHOTS = 8

local function cache_dir()
    return fs.join(millennium.steam_path(), "millennium", "config", "uwp-library-sync")
end

local function cache_path()
    return fs.join(cache_dir(), "store_info.json")
end

local function load_cache()
    local path = cache_path()
    if not fs.exists(path) then return {} end
    local ok, decoded = pcall(cjson.decode, utils.read_file(path) or "")
    return ok and type(decoded) == "table" and decoded or {}
end

local function save_cache(cache)
    if not fs.exists(cache_dir()) then
        fs.create_directories(cache_dir())
    end
    local ok, err = utils.write_file(cache_path(), cjson.encode(cache))
    if not ok then
        logger:error("store info: could not save cache: " .. tostring(err))
    end
end

local function text(value)
    return type(value) == "string" and value or ""
end

local function string_list(values, field)
    local out = {}
    for _, value in ipairs(type(values) == "table" and values or {}) do
        local s = value
        if field then
            s = type(value) == "table" and value[field] or nil
        end
        if type(s) == "string" and s ~= "" then
            out[#out + 1] = s
        end
    end
    return out
end

local function get_reviews(steam_appid)
    -- Reviews are a bonus: the rest of the panel is still worth showing without them.
    local ok, item = pcall(steam_store.get_item, steam_appid, "include_reviews")
    local reviews = ok and item and item.reviews
    local summary = type(reviews) == "table" and reviews.summary_filtered
    if type(summary) ~= "table" or type(summary.review_score_label) ~= "string" then
        return nil
    end
    return {
        label = summary.review_score_label,
        count = tonumber(summary.review_count) or 0,
        percent = tonumber(summary.percent_positive) or 0,
    }
end

local function fetch(name)
    local steam_appid = steam_store.find_appid(name)
    if not steam_appid then
        return { found = false }
    end
    local details = steam_store.get_details(steam_appid)
    if not details then
        return { found = false }
    end

    local screenshots = {}
    for _, shot in ipairs(type(details.screenshots) == "table" and details.screenshots or {}) do
        if #screenshots >= MAX_SCREENSHOTS then break end
        if type(shot.path_thumbnail) == "string" and type(shot.path_full) == "string" then
            screenshots[#screenshots + 1] = { thumbnail = shot.path_thumbnail, full = shot.path_full }
        end
    end

    local release = type(details.release_date) == "table" and details.release_date or {}
    return {
        found = true,
        steam_appid = steam_appid,
        description = text(details.short_description),
        developers = string_list(details.developers),
        publishers = string_list(details.publishers),
        genres = string_list(details.genres, "description"),
        release_date = text(release.date),
        reviews = get_reviews(steam_appid),
        screenshots = screenshots,
    }
end

local function managed_name(shortcut_id)
    local doc = vdf.parse_shortcuts_vdf(sync.shortcuts_vdf_path())
    for _, shortcut in ipairs(doc.shortcuts or {}) do
        if string.format("%.0f", shortcut.appid or 0) == shortcut_id
            and helpers.parse_managed_aumid_from_shortcut(shortcut, constants.PLUGIN_TAG) then
            return shortcut.appname
        end
    end
    return nil
end

-- Returns { found = false } for shortcuts this plugin doesn't manage or can't match.
local function get(shortcut_id)
    local name = managed_name(shortcut_id)
    if not name then
        return { found = false }
    end

    local cache = load_cache()
    local cached = cache[name]
    if type(cached) ~= "table" or type(cached.info) ~= "table" then
        cached = nil
    end
    if cached and os.time() - (tonumber(cached.fetched_at) or 0) < MAX_AGE_SECONDS then
        return cached.info
    end

    local ok, info = pcall(fetch, name)
    if not ok then
        logger:error("store info: " .. name .. ": " .. tostring(info))
        return cached and cached.info or { found = false }
    end

    cache[name] = { fetched_at = os.time(), info = info }
    save_cache(cache)
    return info
end

return {
    get = get,
}
