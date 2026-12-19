local _, ns = ...
local SavedMarkets = {}
ns.SavedMarkets = SavedMarkets

local BLOCK_BYTES = 48 * 1024
local MAX_DEPTH = 32
local FORMAT = "EasyAuctionMarket1"
local COMPRESSED_FORMAT = "EasyAuctionMarket2"
-- Codes are positional. Append new keys so existing saves keep their meanings.
local dictionary = {
    "itemKey", "itemID", "itemLevel", "itemSuffix", "battlePetSpeciesID",
    "key", "name", "link", "h", "history", "updated", "seen", "source", "scans",
    "last", "min", "max", "market", "quantity", "listingCount", "bookQuantity",
    "bookUpdated", "bookStatus", "isCommodity", "classID", "subclassID", "timestamp",
    "time", "items", "t", "m", "q", "median", "minUnit", "maxUnit", "q1", "q3",
    "lowWhisker", "highWhisker", "lowFence", "highFence", "outliers", "spread",
    "buyout", "unit", "vendor", "resale", "best", "profit", "cost",
}
local keyCodes = {}
for index, key in ipairs(dictionary) do keyCodes[key] = "k" .. string.char(32 + index) end

function SavedMarkets.IsPacked(data)
    return type(data) == "table" and (data.format == FORMAT or data.format == COMPRESSED_FORMAT)
end

local function finite(value)
    return value and value == value and math.abs(value) < math.huge
end

-- WoW compiles the entire SavedVariables file as one Lua chunk. Save the
-- growing market data as bounded strings to keep it out of the constant pool.
local function encodeBlock(api, raw)
    local compressed = api.CompressString(raw)
    local encoded = compressed and api.EncodeBase64(compressed)
    if type(encoded) == "string" and #encoded < #raw then return "D" .. encoded end
    return "R" .. raw
end

local function pack(data, checkpoint)
    if type(data) ~= "table" or SavedMarkets.IsPacked(data) or next(data) == nil then return data end

    local api = C_EncodingUtil
    local compress = api and api.CompressString and api.EncodeBase64 and api.DecodeBase64 and api.DecompressString
    local format = compress and COMPRESSED_FORMAT or FORMAT

    local blocks, parts, size, ancestors = {}, {}, 0, {}
    local function writeBlock(raw)
        if compress then
            local ok, encoded = pcall(encodeBlock, api, raw)
            raw = ok and encoded or ("R" .. raw)
        end
        blocks[#blocks + 1] = raw
        if checkpoint then checkpoint() end
    end
    local function flush()
        if size == 0 then return end
        writeBlock(table.concat(parts))
        parts, size = {}, 0
    end
    local function append(value)
        if size + #value > BLOCK_BYTES then flush() end
        local position = 1
        while #value - position + 1 > BLOCK_BYTES do
            writeBlock(value:sub(position, position + BLOCK_BYTES - 1))
            position = position + BLOCK_BYTES
        end
        if position > 1 then value = value:sub(position) end
        parts[#parts + 1] = value
        size = size + #value
    end
    local function orderedKeys(value)
        local keys = {}
        for key in pairs(value) do
            if type(key) ~= "string" and type(key) ~= "number" then return end
            keys[#keys + 1] = key
            if checkpoint then checkpoint() end
        end
        table.sort(keys, function(left, right)
            local a, b = type(left), type(right)
            return a == b and left < right or a < b
        end)
        return keys
    end
    local function encode(value, depth, isKey)
        if checkpoint then checkpoint() end
        local kind = type(value)
        if kind == "string" then
            local code = compress and isKey and keyCodes[value]
            if code then
                append(code)
            else
                append("s" .. #value .. ":")
                if value ~= "" then append(value) end
            end
        elseif kind == "number" and finite(value) then
            append(string.format("n%.17g:", value))
        elseif kind == "boolean" then
            append(value and "t" or "f")
        elseif kind == "table" and depth <= MAX_DEPTH and not ancestors[value] then
            ancestors[value] = true
            append("{")
            local keys = compress and depth <= 2 and orderedKeys(value)
            if keys then
                for _, key in ipairs(keys) do
                    if not encode(key, depth + 1, true) or not encode(value[key], depth + 1) then return false end
                end
            else
                for key, child in pairs(value) do
                    if type(key) == "table" or not encode(key, depth + 1, true) or not encode(child, depth + 1) then
                        return false
                    end
                end
            end
            append("}")
            ancestors[value] = nil
        else
            return false
        end
        return true
    end

    if not encode(data, 1) then return data end
    flush()
    return {format = format, blocks = blocks}
end

local function restore(data)
    if not SavedMarkets.IsPacked(data) then return data end
    local blocks = data.blocks
    local compressed = data.format == COMPRESSED_FORMAT
    local function invalid()
        error("EasyAuction: invalid saved market data", 0)
    end
    if type(blocks) ~= "table" then invalid() end

    local index, position, block = 0, 1, ""
    local function advance()
        if position <= #block then return true end
        index = index + 1
        if index > #blocks then return false end
        block, position = blocks[index], 1
        if type(block) ~= "string" or #block == 0 or #block > BLOCK_BYTES + 1 then invalid() end
        if compressed then
            local marker, payload = block:sub(1, 1), block:sub(2)
            if marker == "R" then
                block = payload
            elseif marker == "D" then
                local api = C_EncodingUtil
                if not api or not api.DecodeBase64 or not api.DecompressString then
                    error("EasyAuction: saved auction data requires client compression support", 0)
                end
                local input = api.DecodeBase64(payload)
                block = input and api.DecompressString(input)
            else
                invalid()
            end
        end
        if type(block) ~= "string" or #block == 0 or #block > BLOCK_BYTES then invalid() end
        return true
    end
    local function readPayload(length)
        if length == 0 then return "" end
        if not advance() then invalid() end
        local available = #block - position + 1
        if length <= available then
            local value = block:sub(position, position + length - 1)
            position = position + length
            return value
        end
        local parts = {}
        repeat
            local count = math.min(length, #block - position + 1)
            parts[#parts + 1] = block:sub(position, position + count - 1)
            position, length = position + count, length - count
        until length == 0 or not advance()
        if length ~= 0 then invalid() end
        return table.concat(parts)
    end
    local function decode(depth)
        if not advance() then invalid() end
        local kind = block:sub(position, position)
        position = position + 1
        if kind == "k" and compressed then
            local code = block:byte(position)
            local key = code and dictionary[code - 32]
            if not key then invalid() end
            position = position + 1
            return key
        elseif kind == "s" or kind == "n" then
            local ending = block:find(":", position, true)
            if not ending then invalid() end
            local value = tonumber(block:sub(position, ending - 1))
            if not finite(value) then invalid() end
            position = ending + 1
            if kind == "n" then return value end
            if value < 0 or value ~= math.floor(value) or value > #blocks * BLOCK_BYTES then invalid() end
            return readPayload(value)
        elseif kind == "t" then
            return true
        elseif kind == "f" then
            return false
        elseif kind == "{" and depth <= MAX_DEPTH then
            local result = {}
            while advance() do
                if block:sub(position, position) == "}" then
                    position = position + 1
                    return result
                end
                local key = decode(depth + 1)
                if type(key) == "table" or result[key] ~= nil then invalid() end
                result[key] = decode(depth + 1)
            end
        end
        invalid()
    end

    local result = decode(1)
    if type(result) ~= "table" or advance() then invalid() end
    return result
end

local function copy(value)
    local out = {}
    for key, child in pairs(value) do out[key] = child end
    return out
end

local tracked = setmetatable({}, {__mode="k"})
local jobs, head, tail, scheduled = {}, 1, 0, false
local sliceEnds

local function state(parent)
    local fields = tracked[parent]
    if not fields then
        fields = {}
        tracked[parent] = fields
    end
    return fields
end

function SavedMarkets.GetField(parent, field, remember)
    local current = parent[field]
    local fields = tracked[parent]
    local entry = fields and fields[field]
    if entry and entry.job then fields[field] = nil end
    if not SavedMarkets.IsPacked(current) then return current end

    local value = restore(current)
    parent[field] = value
    if remember then state(parent)[field] = {data=value, packed=current} end
    return value
end

function SavedMarkets.MarkDirty(parent, field)
    local fields = tracked[parent]
    if fields then fields[field] = nil end
end

function SavedMarkets.FieldIdentity(parent, field)
    local value = parent[field]
    local fields = tracked[parent]
    local entry = fields and fields[field]
    if entry and entry.data == value and entry.packed then return entry.packed end
    return value
end

local function packedValue(parent, field)
    return pack(SavedMarkets.FieldIdentity(parent, field))
end

local function runJobs()
    scheduled = false
    local timer = debugprofilestop
    sliceEnds = timer and (timer() + 2)
    while head <= tail do
        local job = jobs[head]
        if tracked[job.parent][job.field] == job and job.parent[job.field] == job.data then
            local ok, packed = coroutine.resume(job.job)
            if ok and coroutine.status(job.job) ~= "dead" then break end
            if ok then job.parent[job.field] = packed end
        end
        if tracked[job.parent][job.field] == job then tracked[job.parent][job.field] = nil end
        jobs[head], head = nil, head + 1
        if not timer or timer() >= sliceEnds then break end
    end
    if head > tail then
        head, tail = 1, 0
    else
        scheduled = true
        C_Timer.After(0, runJobs)
    end
end

function SavedMarkets.ReleaseField(parent, field)
    local current = parent[field]
    if type(current) ~= "table" or SavedMarkets.IsPacked(current) or next(current) == nil then return end
    local fields = state(parent)
    local entry = fields[field]
    if entry and entry.data == current then
        if entry.packed then
            parent[field], fields[field] = entry.packed, nil
        end
        return
    end
    if not C_Timer or not C_Timer.After then
        parent[field] = pack(current)
        return
    end

    local steps = 0
    local job = {parent=parent, field=field, data=current}
    job.job = coroutine.create(function()
        return pack(current, function()
            steps = steps + 1
            if steps < 256 then return end
            steps = 0
            if not sliceEnds or debugprofilestop() >= sliceEnds then coroutine.yield() end
        end)
    end)
    fields[field] = job
    tail = tail + 1
    jobs[tail] = job
    if not scheduled then
        scheduled = true
        C_Timer.After(0, runJobs)
    end
end

local dealFields = {"current", "previous", "daily", "distributions"}
SavedMarkets.DealFields = dealFields

-- Keep market and snapshot metadata visible. Pack independent datasets so
-- startup and single-item users can leave unrelated datasets encoded.
function SavedMarkets.Pack(auction, gear)
    if type(auction) == "table" and type(auction.scopes) == "table" and not SavedMarkets.IsPacked(auction.scopes) then
        local stored, scopes = copy(auction), copy(auction.scopes)
        for key, scope in pairs(scopes) do
            if type(scope) == "table" then
                local saved = copy(scope)
                saved.items = packedValue(scope, "items")
                saved.identityArchive = packedValue(scope, "identityArchive")
                local deals = scope.auctionDeals
                if type(deals) == "table" and not SavedMarkets.IsPacked(deals) then
                    saved.auctionDeals = copy(deals)
                    for _, field in ipairs(dealFields) do
                        saved.auctionDeals[field] = packedValue(deals, field)
                    end
                end
                scopes[key] = saved
            end
        end
        stored.scopes, auction = scopes, stored
    end
    if type(gear) == "table" and type(gear.markets) == "table" and not SavedMarkets.IsPacked(gear.markets) then
        local stored, markets = copy(gear), copy(gear.markets)
        for key, market in pairs(markets) do
            if type(market) == "table" then
                local saved = copy(market)
                saved.items = packedValue(market, "items")
                markets[key] = saved
            end
        end
        stored.markets, gear = markets, stored
    end
    return auction, gear
end

-- The first version stored entire collections in one stream. Read that stream
-- once during migration; later saves can open one dataset at a time.
function SavedMarkets.Restore(auction, gear)
    if type(auction) == "table" and SavedMarkets.IsPacked(auction.scopes) then
        auction = copy(auction)
        auction.scopes = restore(auction.scopes)
    end
    if type(gear) == "table" then
        if SavedMarkets.IsPacked(gear.markets) or SavedMarkets.IsPacked(gear.auctionScoutImport) then
            gear = copy(gear)
            gear.markets, gear.auctionScoutImport = restore(gear.markets), restore(gear.auctionScoutImport)
        end
    end
    return auction, gear
end

function SavedMarkets.CompactColdMarkets(auction, gear, activeScope)
    for key, scope in pairs(auction.scopes or {}) do
        if type(scope) == "table" then
            if key ~= activeScope then SavedMarkets.ReleaseField(scope, "items") end
            SavedMarkets.ReleaseField(scope, "identityArchive")
            local deals = scope.auctionDeals
            if type(deals) == "table" then
                for _, field in ipairs(dealFields) do SavedMarkets.ReleaseField(deals, field) end
            end
        end
    end
    if type(gear) == "table" and type(gear.markets) == "table" then
        for _, market in pairs(gear.markets) do
            if type(market) == "table" then SavedMarkets.ReleaseField(market, "items") end
        end
    end
end
