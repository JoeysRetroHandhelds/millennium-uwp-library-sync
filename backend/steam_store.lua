-- Public Steam store lookups. None of these need an account or API key.
local http = require("http")
local utils = require("utils")
local cjson = require("json")

local SEARCH_URL = "https://store.steampowered.com/api/storesearch/?l=english&cc=US&term="
local ITEMS_URL = "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json="
local DETAILS_URL = "https://store.steampowered.com/api/appdetails?l=english&cc=US&appids="
local REQUEST_TIMEOUT = 10

-- Steam's search finds nothing when the title still has a platform suffix.
local function strip_platform(name)
    local s = tostring(name or ""):lower()
    s = s:gsub("%s*%(windows%)%s*$", ""):gsub("%s*%(pc%)%s*$", "")
    return (s:gsub("[%s%-:]+windows edition%s*$", ""):gsub("%s+for windows%s*1?[01]?%s*$", ""))
end

local function normalize_name(name)
    return (strip_platform(name):gsub("[^a-z0-9]", ""))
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

-- Only an exact title match counts, so a game never gets another game's data.
local function find_appid(name)
    local wanted = normalize_name(name)
    if wanted == "" then return nil end

    local result = get_json(SEARCH_URL .. utils.url_encode(strip_platform(name)))
    if type(result.items) ~= "table" then return nil end
    for _, item in ipairs(result.items) do
        if item.type == "app" and normalize_name(item.name) == wanted then
            return tonumber(item.id)
        end
    end
    return nil
end

-- `include` names one GetItems section, such as "include_assets" or "include_reviews".
local function get_item(steam_appid, include)
    local query = string.format(
        '{"ids":[{"appid":%d}],"context":{"language":"english","country_code":"US"},"data_request":{"%s":true}}',
        steam_appid, include)
    local result = get_json(ITEMS_URL .. utils.url_encode(query))
    local items = type(result.response) == "table" and result.response.store_items
    local item = type(items) == "table" and items[1]
    return type(item) == "table" and item or nil
end

local function get_details(steam_appid)
    local id = string.format("%d", steam_appid)
    local entry = get_json(DETAILS_URL .. id)[id]
    if type(entry) == "table" and entry.success == true and type(entry.data) == "table" then
        return entry.data
    end
    return nil
end

return {
    find_appid = find_appid,
    get_item = get_item,
    get_details = get_details,
}
