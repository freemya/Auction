-- Integrated from AuctionScout by ecoecoeco; original scan and tooltip algorithms preserved.
-- AuctionScout: gear upgrades on the auction house, ranked by what they really cost.
-- Core.lua: saved prices, the full auction house scan, and tooltip reading.
local ADDON, addonNS = ...
local ns = addonNS.GearAssistant
local L = ns.L
EasyAuctionGearDB = EasyAuctionGearDB or {}
-- Preserve a supported choice from the earlier single-quality filter.
if EasyAuctionGearDB.qualities == nil and type(EasyAuctionGearDB.quality) == "number"
  and EasyAuctionGearDB.quality >= 1 and EasyAuctionGearDB.quality <= 4 then
  EasyAuctionGearDB.qualities = { [EasyAuctionGearDB.quality] = true }
end
EasyAuctionGearDB.quality = nil

ns.SCAN_CD = 900
ns.GetInfoFull = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local InfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
ns.InfoInstant = InfoInstant

function ns.say(text) print("|cfff2c75cEasyAuction 装备助手|r: " .. text) end
local say = ns.say

local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"

function ns.coin(c)
  c = math.floor(c + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%d%s %02d%s", g, GOLD_ICON, s, SILVER_ICON) end
  return string.format("%d%s %02d%s", s, SILVER_ICON, k, COPPER_ICON)
end

local function characterKey()
  return (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

local function marketKey()
  return (GetRealmName and GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "?")
end

local function copy(value, checkpoint)
  if type(value) ~= "table" then return value end
  local out = {}
  for key, item in pairs(value) do
    out[key] = copy(item, checkpoint)
    if checkpoint then checkpoint() end
  end
  return out
end

local rowFields = {id=true, min=true, n=true, lvl=true, link=true}
local function finite(value)
  return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Versioned prefix followed by four numeric fields and the complete hyperlink.
-- Keep the saved name key and let the link itself contain any delimiters.
local function encodeRow(id, minimum, count, level, link)
  return string.format("G1:%.17g:%.17g:%s:%s:%s", id, minimum,
    count and string.format("%.17g", count) or "",
    level and string.format("%.17g", level) or "", link)
end

local function encodeKnownRow(row)
  if type(row) ~= "table" or not finite(row.id) or not finite(row.min) or type(row.link) ~= "string"
    or (row.n ~= nil and not finite(row.n)) or (row.lvl ~= nil and not finite(row.lvl)) then return row end
  for key in pairs(row) do if not rowFields[key] then return row end end
  return encodeRow(row.id, row.min, row.n, row.lvl, row.link)
end

local function decodeFields(value)
  local id, minimum, count, level, link = value:match("^G1:([^:]+):([^:]+):([^:]*):([^:]*):(.*)$")
  if not link then return nil end
  id, minimum = tonumber(id), tonumber(minimum)
  if not finite(id) or not finite(minimum) then return nil end
  return id, minimum, tonumber(count), tonumber(level), link
end

function ns.DecodeStoredRow(value)
  if type(value) ~= "string" then return value end
  local id, minimum, count, level, link = decodeFields(value)
  if id then return {id=id, min=minimum, n=count, lvl=level, link=link} end
end

local function copyMarket(source, checkpoint)
  local snapshot = {}
  for key, value in pairs(source) do
    if key ~= "items" then snapshot[key] = copy(value, checkpoint) end
  end
  snapshot.items = {}
  for name, row in pairs(source.items) do
    snapshot.items[name] = copy(encodeKnownRow(row), checkpoint)
    if checkpoint then checkpoint() end
  end
  snapshot.rowFormat = 1
  return snapshot
end

local function openMarket(snapshot)
  local storage = addonNS.SavedMarkets
  if type(snapshot) == "table" and storage then storage.GetField(snapshot, "items", true) end
  return snapshot
end

local function compactSavedMarkets()
  local markets, pending = EasyAuctionGearDB.markets, {}
  local storage = addonNS.SavedMarkets
  for key, market in pairs(markets or {}) do
    if type(market) == "table" and type(market.items) == "table" and market.rowFormat == nil
      and not (storage and storage.IsPacked(market.items)) then
      pending[#pending + 1] = {key=key, snapshot=market, items=market.items}
    end
  end
  if #pending == 0 then return end

  local index, cursor = 1, nil
  local schedule = C_Timer and C_Timer.After
  local function step()
    if EasyAuctionGearDB.markets ~= markets then return end
    local processed = 0
    local stop = debugprofilestop and debugprofilestop() + 3
    while pending[index] do
      local job = pending[index]
      local name, row
      if markets[job.key] == job.snapshot and job.snapshot.items == job.items then
        name, row = next(job.items, cursor)
        if name == nil then job.snapshot.rowFormat = 1 end
      end
      if name ~= nil then
        -- Existing map keys stay stable for the equipment page's sliced iterator.
        job.items[name] = encodeKnownRow(row)
        cursor, processed = name, processed + 1
        if schedule and (processed >= 128
          or (stop and processed % 16 == 0 and debugprofilestop() >= stop)) then
          schedule(0, step)
          return
        end
      else
        pending[index] = nil
        index, cursor = index + 1, nil
      end
    end
  end
  if schedule then schedule(0, step) else step() end
end

-- Import the already-loaded standalone cache once. The private copy survives
-- disabling AuctionScout and never changes the standalone addon's settings.
local preferencesChar
local function scoutMarket(key, current)
  local source, imported = AuctionScoutDB, EasyAuctionGearDB.auctionScoutImport
  if type(source) ~= "table" or source == EasyAuctionGearDB
    or (imported and imported.markets and imported.markets[key]) then return end
  local original = source.markets and source.markets[key]
  if type(original) == "table" and type(original.items) == "table" then
    if not current or type(current.items) ~= "table" or (tonumber(current.ts) or 0) < (tonumber(original.ts) or 0) then
      return original, true
    end
    return nil, true
  end
end

function ns.previewMarket(key, current)
  return scoutMarket(key, current) or openMarket(current)
end

function ns.ImportAuctionScout(checkpoint, preferencesOnly)
  local source = AuctionScoutDB
  if type(source) ~= "table" or source == EasyAuctionGearDB then return false end
  local imported = EasyAuctionGearDB.auctionScoutImport
  if type(imported) ~= "table" then
    imported = {markets={},chars={}}
    EasyAuctionGearDB.auctionScoutImport = imported
  end
  if not imported.settings then
    for _, key in ipairs({"myLevel","afford","showUnusable","qualities","attributes","attributeAny"}) do
      if EasyAuctionGearDB[key] == nil then EasyAuctionGearDB[key] = copy(source[key]) end
    end
    imported.settings = true
  end
  local charKey = characterKey()
  if not imported.chars[charKey] then
    local original = source.chars and source.chars[charKey]
    if type(original) == "table" then
      EasyAuctionGearDB.chars = EasyAuctionGearDB.chars or {}
      local current = EasyAuctionGearDB.chars[charKey] or {}
      for key, value in pairs(original) do
        if key ~= "itemStatsCache" and current[key] == nil then current[key] = copy(value) end
      end
      EasyAuctionGearDB.chars[charKey] = current
      imported.chars[charKey] = true
    end
  end
  preferencesChar = charKey
  if preferencesOnly then return true end
  local key = marketKey()
  local current = EasyAuctionGearDB.markets and EasyAuctionGearDB.markets[key]
  local original, available = scoutMarket(key, current)
  if available then
    EasyAuctionGearDB.markets = EasyAuctionGearDB.markets or {}
    if original then
      local snapshot = copyMarket(original, checkpoint)
      current = EasyAuctionGearDB.markets[key]
      if not current or type(current.items) ~= "table" or (tonumber(current.ts) or 0) < (tonumber(snapshot.ts) or 0) then
        snapshot.source = "AuctionScout"
        EasyAuctionGearDB.markets[key] = snapshot
      end
    end
    imported.markets[key] = true
  end
  return true
end

function ns.opt(key, default)
  if preferencesChar == nil then ns.ImportAuctionScout(nil, true) end
  local v = EasyAuctionGearDB[key]
  if v == nil then return default end
  return v
end

-- settings that belong to one character (which ratings to use, custom weights)
function ns.char()
  local key = characterKey()
  if preferencesChar ~= key then ns.ImportAuctionScout(nil, true) end
  EasyAuctionGearDB.chars = EasyAuctionGearDB.chars or {}
  local c = EasyAuctionGearDB.chars[key]
  if not c then c = {}; EasyAuctionGearDB.chars[key] = c end
  return c
end

-- tiny callback hub so the window can react to scans without Core knowing about it
local hooks = {}
function ns.on(event, fn) hooks[event] = hooks[event] or {}; table.insert(hooks[event], fn) end
local function fire(event, ...)
  for _, fn in ipairs(hooks[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok then say(L["error in "] .. event .. ": " .. tostring(err)) end
  end
end

---------------------------------------------------------------- stored prices
-- One entry per distinct gear name ("Bracers of the Bear" and "Bracers of the Whale" are separate),
-- holding the cheapest buyout seen and that exact item's link. Kept per realm and faction.
function ns.dealSnapshot(identityOnly)
  local store = addonNS.Store
  if not store then return end
  if identityOnly and store.GetAuctionDealsCurrentIdentity then return store.GetAuctionDealsCurrentIdentity() end
  if store.GetAuctionDealsCurrent then return store.GetAuctionDealsCurrent() end
  local deals = store.GetAuctionDeals and store.GetAuctionDeals()
  return deals and deals.current
end

function ns.storageState()
  local key = marketKey()
  local snapshot = EasyAuctionGearDB.markets and EasyAuctionGearDB.markets[key]
  local prices = addonNS.Prices
  local deals = ns.dealSnapshot(true)
  local revision = ns.priceRevision and ns.priceRevision(snapshot, key)
  if revision == nil and prices and prices.Revision then revision = prices.Revision() end
  return key, snapshot, revision, deals
end

function ns.ReleaseStorage()
  local storage, store = addonNS.SavedMarkets, addonNS.Store
  local snapshot = EasyAuctionGearDB.markets and EasyAuctionGearDB.markets[marketKey()]
  if snapshot and storage and storage.ReleaseField then storage.ReleaseField(snapshot, "items") end
  if store and store.ReleaseAuctionDeals then store.ReleaseAuctionDeals() end
end

function ns.stored(checkpoint)
  ns.ImportAuctionScout(checkpoint)
  EasyAuctionGearDB.markets = EasyAuctionGearDB.markets or {}
  local key = marketKey()
  local own = openMarket(EasyAuctionGearDB.markets[key])
  if ns.cachedPrices then return ns.cachedPrices(own, key, checkpoint) end
  -- The core can also be loaded in isolation. Materialize a private readable
  -- snapshot there. The gameplay adapter processes one row at a time.
  if not own or type(own.items) ~= "table" then return own end
  local readable = {}
  for field, value in pairs(own) do readable[field] = value end
  readable.items = {}
  for name, row in pairs(own.items) do
    readable.items[name] = ns.DecodeStoredRow(row) or row
    if checkpoint then checkpoint() end
  end
  return readable
end

-- equip locations AuctionScout rates; shirts, tabards, bags and ammo are not gear upgrades
local WEARABLE = {}
for _, loc in ipairs({ "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_CLOAK", "INVTYPE_CHEST", "INVTYPE_ROBE",
  "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_WAIST", "INVTYPE_LEGS", "INVTYPE_FEET", "INVTYPE_FINGER", "INVTYPE_TRINKET",
  "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPON", "INVTYPE_WEAPONOFFHAND", "INVTYPE_HOLDABLE", "INVTYPE_SHIELD",
  "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC" }) do WEARABLE[loc] = true end

local gearIds = {}
local function isGear(id)
  local v = gearIds[id]
  if v == nil then
    local ok, _, _, _, equipLoc, _, classID = pcall(InfoInstant, id)
    if not ok or classID == nil or ((classID == 2 or classID == 4) and equipLoc == nil) then return nil end
    v = (classID == 2 or classID == 4) and WEARABLE[equipLoc] == true
    gearIds[id] = v
  end
  return v
end
ns.isGear = isGear

-- Armour a class can never wear, by item subclass (2 leather, 3 mail, 4 plate, 6 shield, 7 libram,
-- 8 idol, 9 totem). Left out of the list altogether: rating it only wastes time. Armour you can
-- train later (plate and mail at 40) and every weapon type still go through the normal check.
local NEVER = {
  PRIEST = { [2] = 1, [3] = 1, [4] = 1, [6] = 1, [7] = 1, [8] = 1, [9] = 1 },
  ROGUE = { [3] = 1, [4] = 1, [6] = 1, [7] = 1, [8] = 1, [9] = 1 },
  DRUID = { [3] = 1, [4] = 1, [6] = 1, [7] = 1, [9] = 1 },
  HUNTER = { [4] = 1, [6] = 1, [7] = 1, [8] = 1, [9] = 1 },
  SHAMAN = { [4] = 1, [7] = 1, [8] = 1 },
  WARRIOR = { [7] = 1, [8] = 1, [9] = 1 },
  PALADIN = { [8] = 1, [9] = 1 },
}
NEVER.MAGE, NEVER.WARLOCK = NEVER.PRIEST, NEVER.PRIEST
local neverIds, neverClass = {}, nil
function ns.neverWear(id)
  if neverClass == nil then
    local _, c = UnitClass("player")
    neverClass = NEVER[c] or false
  end
  if not neverClass then return false end
  local v = neverIds[id]
  if v == nil then
    local ok, _, _, _, equipLoc, _, classID, subID = pcall(InfoInstant, id)
    if not ok or classID == nil or (classID == 4 and (equipLoc == nil or subID == nil)) then return false end
    v = (classID == 4 and equipLoc ~= "INVTYPE_CLOAK" and neverClass[subID]) and true or false
    neverIds[id] = v
  end
  return v
end

-- The same item is listed under links that differ in details that don't change its stats: which
-- copy it is, and the level and spec of whoever linked it. Everything else in the link is kept
-- (enchant, random suffix, bonus IDs), plus the item's name, so two different "of the ..." versions
-- of one item can never be mistaken for each other.
function ns.gearKey(link)
  local str = link:match("|H(item:[^|]+)|h")
  if not str then return link end
  local f, n = {}, 0
  for part in (str .. ":"):gmatch("([^:]*):") do n = n + 1; f[n] = part end
  -- f[2] item, f[3] enchant, f[4..7] gems, f[8] suffix, f[9] unique id, f[10] link level, f[11] spec
  if n >= 9 then
    f[9] = ((tonumber(f[8]) or 0) < 0) and tostring((tonumber(f[9]) or 0) % 65536) or ""   -- scaled suffixes use part of it
  end
  if n >= 10 then f[10] = "" end
  if n >= 11 then f[11] = "" end
  return table.concat(f, ":", 1, n) .. "|" .. (link:match("%[(.-)%]") or "")
end

local function observe(into, base, order, index, itemID, name, link, unit)
  local key = link:match("%[(.-)%]") or name
  if not key or key == "" then return false end
  local previous = into[key] or (base and base[key])
  if not previous then
    -- required level, remembered so gear you can wear now is rated first
    local _, level = pcall(function() return select(5, ns.GetInfoFull(link)) end)
    into[key] = encodeRow(itemID, unit, 1, finite(level) and level or nil, link)
    order[key] = index
    return true
  end
  local id, minimum, count, level, storedLink = decodeFields(previous)
  if unit < minimum or (unit == minimum and index < order[key]) then
    if storedLink ~= link then
      local _, required = pcall(function() return select(5, ns.GetInfoFull(link)) end)
      id, level = itemID, finite(required) and required or nil
    end
    minimum, storedLink, order[key] = unit, link, index
  end
  into[key] = encodeRow(id, minimum, count + 1, level, storedLink)
  return false
end

---------------------------------------------------------------- full scan
ns.atAH = false
ns.scan = nil          -- nil, or the scan in progress
ns.WAIT = 90           -- seconds to wait for the auction house to answer a full-scan request
ns.lastScanNote = L["none this session"]

function ns.ahFrame() return AuctionHouseFrame or AuctionFrame end

-- The game allows one full scan per 15 minutes, whichever addon asks. Note every request, so the
-- Scan button shows the real cooldown even when another addon used the allowance.
pcall(function()
  hooksecurefunc(C_AuctionHouse, "ReplicateItems", function()
    local requested = time()
    EasyAuctionGearDB.lastScanRequest = requested
    local store = ns.host.Store
    local db = store and store.GetDB and store.GetDB()
    if db then db.lastReplicateRequestAt = requested end
  end)
end)

function ns.cooldownLeft()
  local last = EasyAuctionGearDB.lastScanRequest or 0
  local store = ns.host.Store
  local db = store and store.GetDB and store.GetDB()
  last = math.max(last, db and tonumber(db.lastReplicateRequestAt) or 0)
  -- AzerothCharts also records when it last scanned
  pcall(function()
    for _, m in pairs(GoldGazerDB.markets) do
      if type(m) == "table" and (m.lastScan or 0) > last then last = m.lastScan end
    end
  end)
  return math.max(0, ns.SCAN_CD - (time() - last))
end

local function endScan(message, note)
  ns.scan = nil
  if note then ns.lastScanNote = note end
  if message then say(message) end
  fire("scan")
end

local function newScan(state)
  return { state = state, started = time(), clock = GetTime(), items = {}, order = {}, found = 0, index = 0, total = 0, retry = {}, pass = 0 }
end

-- all auction house requests share one queue; a request sent while it is busy can simply be dropped
local function ahReady()
  local ready = true
  local market = ns.host.Market
  if market and ((market.IsBusy and market.IsBusy(true)) or (market.search and not market.search.done)
    or (market.browseState and not market.browseState.done and (market.browseState.active or market.browseState.pending))) then return false end
  pcall(function()
    if C_AuctionHouse.IsThrottledMessageSystemReady then ready = C_AuctionHouse.IsThrottledMessageSystemReady() and true or false end
  end)
  return ready
end

local function sendRequest(scan)
  scan.state, scan.started, scan.clock = "waiting", time(), GetTime()
  EasyAuctionGearDB.lastScanRequest = time()
  local ok, err = pcall(C_AuctionHouse.ReplicateItems)
  if not ok then endScan(L["the game refused the scan request: "] .. tostring(err), L["request refused"]) end
end

function ns.startScan()
  if ns.scan then return end
  if not ns.atAH then say(L["open the auction house first."]); return end
  if not (C_AuctionHouse and C_AuctionHouse.ReplicateItems) then
    say(L["this version of the game doesn't offer full auction house scans."]); return
  end
  local left = ns.cooldownLeft()
  if left > 0 then
    say(string.format(L["the game allows one full scan every 15 minutes. Ready in %d:%02d."], math.floor(left / 60), left % 60)); return
  end
  local purchase, market = ns.host.GearAssistantPurchase, ns.host.Market
  if purchase and purchase.CancelQuery then purchase.CancelQuery() end
  if market and ((market.IsBusy and market.IsBusy()) or (market.search and not market.search.done)
    or (market.browseState and not market.browseState.done and (market.browseState.active or market.browseState.pending))) then
    say(L["Wait for the current auction operation to finish before scanning."]); return
  end
  if ahReady() then
    ns.scan = newScan("waiting")
    sendRequest(ns.scan)
  else
    ns.scan = newScan("queued")      -- another request (often another addon's) is going through: send ours right after
  end
  fire("scan")
end

function ns.cancelScan()
  if ns.scan and not ns.scan.saved then endScan(L["scan cancelled. Your previous prices are kept."], L["cancelled"]) end
end

local function readOne(i)
  local scan = ns.scan
  local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID, hasAllInfo = C_AuctionHouse.GetReplicateItemInfo(i)
  if type(itemID) ~= "number" then return end
  if type(buyout) ~= "number" or buyout <= 0 or type(count) ~= "number" or count <= 0 then return end
  local wearable = isGear(itemID)
  if wearable == false then return end
  local link = C_AuctionHouse.GetReplicateItemLink(i)
  if wearable == nil or type(link) ~= "string" or not link:find("%[.-%]") or link:find("%[%]") then
    -- the game hasn't loaded this item yet: ask for it and come back
    if scan.state == "reading" then            -- first pass only: what kind of "not loaded" is it?
      if wearable == nil or type(link) ~= "string" then scan.noLink = (scan.noLink or 0) + 1 else scan.noName = (scan.noName or 0) + 1 end
    end
    scan.retry[#scan.retry + 1] = i
    scan.asked = scan.asked or {}
    if not scan.asked[itemID] then
      scan.asked[itemID] = true
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    end
    return
  end
  if scan.saved then scan.touched = true end   -- loaded in the background after the first save
  local into, base = scan.changes or scan.items, scan.changes and scan.items
  if observe(into, base, scan.order, i, itemID, name, link, buyout / count) then scan.found = scan.found + 1 end
end

-- listings still waiting for their item data
function ns.scanLeft()
  local scan = ns.scan
  if not scan then return 0 end
  local n = #scan.retry
  if scan.state == "retry" and scan.list then n = n + math.max(0, #scan.list - scan.listPos + 1) end
  return n
end

local lastRead        -- { total, at }: the listing set most recently read, so it isn't read twice
local function scanNote(scan)
  return string.format(L["answered after %d s, %d auctions, %d pieces of gear; not loaded at first: %d (no link %d, no name %d); never loaded: %d after %d extra passes%s"],
    scan.waited or 0, scan.total, scan.found, (scan.noLink or 0) + (scan.noName or 0), scan.noLink or 0, scan.noName or 0,
    ns.scanLeft(), scan.pass or 0, scan.other and L[" (another addon's scan, or a late answer)"] or "")
end

local function saveMarket(scan)
  EasyAuctionGearDB.markets = EasyAuctionGearDB.markets or {}
  local items = scan.items
  if scan.changes then
    -- Publish a new snapshot only after background item loading finishes.
    -- The UI may be walking the first snapshot across frames.
    items = {}
    for name, row in pairs(scan.items) do items[name] = row end
    for name, row in pairs(scan.changes) do items[name] = row end
  else
    scan.changes = {}
  end
  EasyAuctionGearDB.markets[marketKey()] = { ts = time(), items = items, auctions = scan.total, source = "EasyAuctionGear", rowFormat = 1 }
  fire("prices")
end

-- The first save. Everything that was readable straight away is in; the auction house is handed
-- back here. Listings whose item data is still loading are added afterwards, in the background.
local function firstSave(scan)
  scan.saved = true
  lastRead = { total = scan.total, at = GetTime() }
  local left = ns.scanLeft()
  if scan.found > 0 then
    scan.inMarket = true
    say(string.format(L["%s: %d different pieces of gear with a buyout%s."], scan.other and L["picked up a full scan"] or L["scan complete"], scan.found,
      left > 0 and string.format(L[". %d more listings are still loading and will be added as they arrive"], left) or ""))
    saveMarket(scan)
  end
  if left == 0 then
    if scan.found == 0 then
      endScan(L["the scan came back with no gear listings, so your previous prices are kept."], scanNote(scan))
    else
      endScan(nil, scanNote(scan))
    end
    return
  end
  scan.quiet, scan.backfill = true, true       -- carry on without covering the auction house
  scan.backStart, scan.progressAt, scan.lastLeft = GetTime(), GetTime(), left
  fire("scan")
end

-- End of the background loading: on finishing, stalling, or the auction house closing.
local function lastSave(scan, closed)
  local left = ns.scanLeft()
  local note = scanNote(scan)
  if scan.found == 0 then
    endScan(L["the game didn't load the item data for the listings in time, so nothing was saved and your previous prices are kept. The next scan should get further, since those items are loaded now."], note)
    return
  end
  local message
  if not closed then
    message = string.format(L["finished loading: %d different pieces of gear%s."], scan.found,
      left > 0 and string.format(L[" (%d listings never loaded)"], left) or "")
  end
  local refresh = scan.touched or not scan.inMarket
  endScan(message, note)
  if refresh then saveMarket(scan) end          -- new stamp, so the list picks up the additions
end

-- Runs every frame while a scan is active; reads rows for a few milliseconds, then yields.
local function scanStep()
  local scan = ns.scan
  if not scan then return end
  if scan.state == "queued" then
    if ahReady() then
      sendRequest(scan); fire("scan")
    elseif GetTime() - scan.clock > 30 then
      endScan(L["the auction house stayed busy with other requests, so no scan was started and nothing was used up. Try again in a moment."], L["auction house busy, not sent"])
    end
    return
  end
  if scan.state == "waiting" then
    if GetTime() - scan.clock > ns.WAIT then
      endScan(string.format(L["the auction house didn't answer within %d seconds. Either the 15-minute full-scan allowance had already been used (another addon's full scan counts), or the server is slow right now. If the answer still arrives while the auction house is open, it will be picked up."], ns.WAIT),
        string.format(L["no answer after %d s"], ns.WAIT))
    end
    return
  end
  if scan.state == "pause" then
    if GetTime() < scan.resumeAt then return end
    scan.state, scan.list, scan.listPos, scan.retry = "retry", scan.retry, 1, {}
    if scan.pass % 10 == 0 then scan.asked = nil end       -- ask again now and then, in case a request was dropped
  end
  local stop = debugprofilestop() + (scan.backfill and 3 or 6)
  if scan.state == "reading" then
    while scan.index < scan.total do
      pcall(readOne, scan.index)
      scan.index = scan.index + 1
      if scan.index % 50 == 0 and debugprofilestop() > stop then return end
    end
  elseif scan.state == "retry" then
    while scan.listPos <= #scan.list do
      pcall(readOne, scan.list[scan.listPos])
      scan.listPos = scan.listPos + 1
      if scan.listPos % 50 == 0 and debugprofilestop() > stop then return end
    end
    scan.list = nil
  end
  -- Finished a pass.
  local left, now = #scan.retry, GetTime()
  if not scan.saved then
    -- still covering the auction house: two quick extra passes catch what loads straight away
    if left > 0 and scan.pass < 2 then
      scan.pass = scan.pass + 1
      scan.state, scan.resumeAt = "pause", now + 1
      return
    end
    firstSave(scan)
    if ns.scan ~= scan then return end
  else
    if left < (scan.lastLeft or left + 1) then scan.progressAt = now end
    scan.lastLeft = left
  end
  -- Background loading: a pass every second for as long as more keeps arriving. Stops when all of
  -- it is in, when 20 seconds go by with nothing new, or after 10 minutes.
  if left > 0 and now - scan.progressAt < 20 and now - scan.backStart < 600 then
    scan.pass = scan.pass + 1
    scan.state, scan.resumeAt = "pause", now + 1
    return
  end
  lastSave(scan)
end

-- The auction house has sent a full listing set: ours, a late answer to ours, or another addon's.
local function onListings()
  local total = 0
  pcall(function() total = C_AuctionHouse.GetNumReplicateItems() or 0 end)
  local scan = ns.scan
  if scan and (scan.state == "waiting" or scan.state == "queued") then
    if total <= 0 then return end                  -- nothing in it yet: keep waiting
    scan.waited = math.floor(GetTime() - scan.clock)
    scan.total, scan.state, scan.index = total, "reading", 0
    fire("scan")
  elseif not scan and ns.atAH and total > 0 then
    if lastRead and lastRead.total == total and GetTime() - lastRead.at < 300 then return end   -- already read this one
    scan = newScan("reading")
    scan.total, scan.quiet, scan.other = total, true, true   -- read in the background, without covering the auction house
    ns.scan = scan
    fire("scan")
  end
end

-- 0..1 while reading, nil while waiting for the auction house to answer
function ns.scanProgress()
  local scan = ns.scan
  if not scan or scan.state == "waiting" or scan.state == "queued" or scan.total == 0 then return nil end
  if scan.state == "reading" then return scan.index / scan.total end
  return 1
end

---------------------------------------------------------------- tooltips
-- Every line of an item's tooltip as { text, r, g, b }.
local scanTip
function ns.readTooltip(link)
  local out = {}
  local function add(text, r, g, b) if text and text ~= "" then out[#out + 1] = { text, r, g, b } end end
  local done = pcall(function()
    local data = C_TooltipInfo.GetHyperlink(link)
    for _, ln in ipairs(data.lines) do
      local c = ln.leftColor
      add(ln.leftText, c and c.r, c and c.g, c and c.b)
      c = ln.rightColor
      add(ln.rightText, c and c.r, c and c.g, c and c.b)
    end
  end)
  if not done or #out == 0 then
    pcall(function()
      if not scanTip then scanTip = CreateFrame("GameTooltip", "EasyAuctionGearScanTooltip", nil, "GameTooltipTemplate") end
      scanTip:SetOwner(UIParent, "ANCHOR_NONE"); scanTip:ClearLines(); scanTip:SetHyperlink(link)
      for i = 1, scanTip:NumLines() do
        for _, side in ipairs({ "Left", "Right" }) do
          local fs = _G["EasyAuctionGearScanTooltipText" .. side .. i]
          if fs then
            local r, g, b = fs:GetTextColor()
            add(fs:GetText(), r, g, b)
          end
        end
      end
    end)
  end
  return out
end

-- The game marks requirements you don't meet (profession, class, untrained weapon or armour type,
-- reputation) in red. Any red line means "can't equip yet". Level has its own filter, so a red
-- level line is ignored here.
local levelPrefix = (ITEM_MIN_LEVEL or "Requires Level %d"):match("^(.-)%%d") or "Requires Level"
function ns.unusableReason(lines)
  for _, ln in ipairs(lines) do
    local text, r, g, b = ln[1], ln[2], ln[3], ln[4]
    if r and g and b and r > 0.9 and g < 0.3 and b < 0.3 and not text:find(levelPrefix, 1, true) then return text end
  end
end

---------------------------------------------------------------- events
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed)
  if ns.scan then scanStep(); fire("scanTick") end
end)
for _, ev in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_LOGIN",
  "SKILL_LINES_CHANGED", "UPDATE_FACTION", "PLAYER_TALENT_UPDATE" }) do
  pcall(driver.RegisterEvent, driver, ev)
end
driver:SetScript("OnEvent", function(_, ev, a1)
  if ev == "PLAYER_LOGIN" then
    -- Older releases saved derived tooltip data. Prices and preferences have independent storage.
    for _, character in pairs(EasyAuctionGearDB.chars or {}) do
      if type(character) == "table" then character.itemStatsCache = nil end
    end
    compactSavedMarkets()
    fire("login")
  elseif ev == "AUCTION_HOUSE_SHOW" then
    ns.atAH = true
    fire("ah", true)
  elseif ev == "AUCTION_HOUSE_CLOSED" then
    ns.atAH = false
    local scan = ns.scan
    if scan and scan.saved then
      lastSave(scan, true)                         -- keep whatever finished loading in the background
    elseif scan then
      endScan((not scan.quiet) and L["auction house closed, scan cancelled. Your previous prices are kept."] or nil, L["auction house closed mid-scan"])
    end
    fire("ah", false)
  elseif ev == "REPLICATE_ITEM_LIST_UPDATE" then
    onListings()
  elseif ev == "PLAYER_EQUIPMENT_CHANGED" then
    fire("equipment", type(a1) == "number" and a1 or nil)     -- which equipment slot changed
  elseif ev == "PLAYER_LEVEL_UP" or ev == "SKILL_LINES_CHANGED" or ev == "UPDATE_FACTION" or ev == "PLAYER_TALENT_UPDATE" then
    fire("equipment", nil)                                     -- everything is worth another look
  end
end)
