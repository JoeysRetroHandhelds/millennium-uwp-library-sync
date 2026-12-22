-- Fetches official Steam library artwork for managed shortcuts whose game is also sold on Steam.
local logger = require("logger")
local fs = require("fs")
local http = require("http")
local utils = require("utils")
local cjson = require("json")
local millennium = require("millennium")
local constants = require("constants")
local helpers = require("helpers")

local SEARCH_URL = "https://store.steampowered.com/api/storesearch/?l=english&cc=US&term="
local ITEMS_URL = "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json="
local ASSET_URL = "https://shared.fastly.steamstatic.com/store_item_assets/"
local CHECKED_KEY = "artwork_checked"
local RECHECK_SECONDS = 7 * 24 * 60 * 60
local REQUEST_TIMEOUT = 10

-- Steam's file name suffix for each image, and the store assets that can fill it, best first.
local IMAGES = {
    { suffix = "p", assets = { "library_capsule_2x", "library_capsule" } },
    { suffix = "_hero", assets = { "library_hero_2x", "library_hero" } },
    { suffix = "", assets = { "header_2x", "header" } },
    { suffix = "_logo", assets = { "logo_2x", "logo" }, fallback = "logo.png" },
}

local function normalize_name(name)
    local s = tostring(name or ""):lower()
    s = s:gsub("%s*%(windows%)%s*$", ""):gsub("%s*%(pc%)%s*$", "")
    s = s:gsub("[%s%-:]+windows edition%s*$", ""):gsub("%s+for windows%s*1?[01]?%s*$", "")
    return (s:gsub("[^a-z0-9]", ""))
end

local function get_json(url)
    local response, err = http.get(url, { timeout = REQUEST_TIMEOUT })
    if not response then
        error("request failed: " .. tostring(err))
    end
    if response.status ~= 200 then
        error("request returned HTTP " .. tostring(response.status))
    end
    return cjson.decode(response.body)
end

-- Only an exact title match counts, so a game never gets another game's art.
local function find_steam_appid(name)
    local wanted = normalize_name(name)
    if wanted == "" then return nil end

    local result = get_json(SEARCH_URL .. utils.url_encode(name))
    if type(result.items) ~= "table" then return nil end
    for _, item in ipairs(result.items) do
        if item.type == "app" and normalize_name(item.name) == wanted then
            return tonumber(item.id)
        end
    end
    return nil
end

local function get_assets(steam_appid)
    local query = string.format(
        '{"ids":[{"appid":%d}],"context":{"language":"english","country_code":"US"},"data_request":{"include_assets":true}}',
        steam_appid)
    local result = get_json(ITEMS_URL .. utils.url_encode(query))
    local items = type(result.response) == "table" and result.response.store_items
    local item = type(items) == "table" and items[1]
    local assets = type(item) == "table" and item.assets
    if type(assets) == "table" and type(assets.asset_url_format) == "string" then
        return assets
    end
    return nil
end

local function asset_url(assets, filename)
    local before, after = assets.asset_url_format:match("^(.-)%${FILENAME}(.*)$")
    if not before then return nil end
    return ASSET_URL .. before .. filename .. after
end

local function image_extension(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local head = file:read(4) or ""
    file:close()
    if head:sub(1, 3) == "\255\216\255" then return ".jpg" end
    if head == "\137PNG" then return ".png" end
    return nil
end

local function existing_images(grid_dir)
    local found = {}
    for _, entry in ipairs(fs.list(grid_dir) or {}) do
        if entry.is_file then
            found[fs.stem(entry.path):lower()] = true
        end
    end
    return found
end

local function save_image(url, grid_dir, stem)
    local tmp_path = fs.join(grid_dir, stem .. ".uwpsync.tmp")
    local result, err = http.download(url, tmp_path)
    local extension = result and result.status == 200 and image_extension(tmp_path)
    if not extension then
        if fs.exists(tmp_path) then fs.remove(tmp_path) end
        logger:info("artwork: skipped " .. url .. " (" .. tostring(err or (result and result.status)) .. ")")
        return false
    end

    local ok, rename_err = fs.rename(tmp_path, fs.join(grid_dir, stem .. extension))
    if not ok then
        fs.remove(tmp_path)
        error("could not save artwork: " .. tostring(rename_err))
    end
    return true
end

local function fetch_for_shortcut(shortcut, grid_dir, images)
    local stem = string.format("%.0f", shortcut.appid)
    local missing = {}
    for _, image in ipairs(IMAGES) do
        if not images[stem .. image.suffix] then
            missing[#missing + 1] = image
        end
    end
    if #missing == 0 then return 0 end

    local steam_appid = find_steam_appid(shortcut.appname)
    if not steam_appid then
        logger:info("artwork: no Steam match for " .. shortcut.appname)
        return 0
    end
    local assets = get_assets(steam_appid)
    if not assets then return 0 end

    local saved = 0
    for _, image in ipairs(missing) do
        local filename = image.fallback
        for _, key in ipairs(image.assets) do
            if type(assets[key]) == "string" and assets[key] ~= "" then
                filename = assets[key]
                break
            end
        end
        local url = filename and asset_url(assets, filename)
        if url and save_image(url, grid_dir, stem .. image.suffix) then
            saved = saved + 1
        end
    end
    logger:info("artwork: saved " .. saved .. " images for " .. shortcut.appname)
    return saved
end

local function load_checked()
    local raw = millennium.config.get(CHECKED_KEY)
    if type(raw) == "string" and raw ~= "" then
        local ok, decoded = pcall(cjson.decode, raw)
        if ok and type(decoded) == "table" then return decoded end
    end
    return {}
end

-- Adds missing artwork only; images already in the grid folder are never replaced.
local function fetch_missing(shortcuts, config_dir)
    local grid_dir = fs.join(config_dir, "grid")
    if not fs.exists(grid_dir) then
        fs.create_directories(grid_dir)
    end

    local images = existing_images(grid_dir)
    local checked = load_checked()
    local now = os.time()
    local checked_changed = false

    for _, shortcut in ipairs(shortcuts or {}) do
        local aumid = helpers.parse_managed_aumid_from_shortcut(shortcut, constants.PLUGIN_TAG)
        if aumid and (shortcut.appid or 0) > 0 then
            local key = string.format("%.0f", shortcut.appid)
            if now - (tonumber(checked[key]) or 0) > RECHECK_SECONDS then
                local ok, err = pcall(fetch_for_shortcut, shortcut, grid_dir, images)
                if ok then
                    checked[key] = now
                    checked_changed = true
                else
                    -- Most likely offline: stop here and try again on the next sync.
                    logger:error("artwork: " .. tostring(shortcut.appname) .. ": " .. tostring(err))
                    break
                end
            end
        end
    end

    if checked_changed then
        millennium.config.set(CHECKED_KEY, cjson.encode(checked))
    end
end

return {
    fetch_missing = fetch_missing,
}
