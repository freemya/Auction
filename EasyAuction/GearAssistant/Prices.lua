-- Read-only bridge from current-market caches to exact equipment variants.
-- A numeric auction key may contain many Forever bonus-ID affixes.
local _, host = ...
local ns = host.GearAssistant
local EMPTY = {}
local previous, result, version
version = 0

local function number(value)
  value = tonumber(value)
  return value and value == value and math.abs(value) ~= math.huge and value or nil
end

local function stamp(row, fallback)
  return math.max(number(row.bookUpdated) or 0, number(row.seen) or 0,
    number(row.updated) or 0, number(row.timestamp) or 0, number(fallback) or 0)
end

local function fields(link)
  if type(link) ~= "string" then return end
  local payload = link:match("item:([^|]+)")
  if not payload then return end
  local out = {}
  for field in (payload .. ":"):gmatch("([^:]*):") do out[#out + 1] = field end
  if not number(out[1]) then return end
  return out
end

local function hasBonuses(linkFields)
  return (number(linkFields[13]) or 0) ~= 0
end

local function variant(link)
  local api = host.AuctionDealsPurchase
  return api and api.EquipmentFingerprint and api.EquipmentFingerprint(link) or ns.gearKey(link)
end

local function identity(row, fallback, items, currentItems, linkFields)
  local key = row.itemKey or fallback
  local encoded = host.Store and host.Store.Key and host.Store.Key(key)
  if encoded then
    local id, level, suffix, species = encoded:match("^(%d+):(%d+):(%d+):(%d+)$")
    if id then return encoded, {itemID=tonumber(id),itemLevel=tonumber(level),
      itemSuffix=tonumber(suffix),battlePetSpeciesID=tonumber(species)} end
  end
  local f = linkFields or fields(row.link)
  if not f then return end
  local id, suffix, level = number(f[1]), number(f[7]) or 0
  if C_Item and C_Item.GetDetailedItemLevelInfo then
    local ok, value = pcall(C_Item.GetDetailedItemLevelInfo, row.link)
    if ok then level = number(value) end
  end
  if not level and ns.GetInfoFull then
    local ok, _, _, _, value = pcall(ns.GetInfoFull, row.link)
    if ok then level = number(value) end
  end
  level = level and level >= 0 and math.floor(level) or 0
  key = {itemID=id,itemLevel=level,itemSuffix=suffix,battlePetSpeciesID=0}
  encoded = host.Store and host.Store.Key and host.Store.Key(key)
  local base, zero = encoded
  if encoded and level ~= 0 and not currentItems[encoded] then
    zero = table.concat({id,0,suffix,0}, ":")
    if not items[encoded] and (items[zero] or currentItems[zero]) then key.itemLevel, encoded = 0, zero end
  end
  return encoded or table.concat({id,level,suffix,0}, ":"), key, base, zero
end

local function metadataLink(row, key)
  if not ns.GetInfoFull then return end
  local suffix = key.itemSuffix
  local query = suffix ~= 0 and ("item:"..key.itemID..":0:0:0:0:0:"..suffix) or key.itemID
  local ok, name, link = pcall(ns.GetInfoFull, query)
  if not ok or not fields(link) then return end
  -- A name with a random affix cannot turn a base-item link into that affix.
  if suffix == 0 and name ~= row.name then return end
  local f = fields(link)
  if number(f[1]) ~= key.itemID or (number(f[7]) or 0) ~= suffix then return end
  return link
end

local function priceContext()
  local prices = host.Prices
  local items = prices and prices.GetItems and prices.GetItems() or EMPTY
  local revision = prices and prices.Revision and prices.Revision() or 0
  return items, revision
end

local function sameContext(own, marketIdentity, items, currentIdentity)
  return previous and previous.market == marketIdentity and previous.items == items and previous.current == currentIdentity
    and previous.own == own and previous.ownItems == (own and own.items) and previous.ownStamp == (own and own.ts)
end

local function relevantChanges(changed, state)
  if not changed then return true end
  for key in pairs(changed) do
    local watch = state.watch
    if not watch then return true end
    local row = state.items[key]
    if watch.presence[key] ~= nil and watch.presence[key] ~= (row ~= nil and row ~= false) then
      local zero = watch.zeroAlias[key]
      if not zero or watch.presence[zero] or state.items[zero] or state.currentItems[zero] then return true end
    end
    if watch.links[key] or watch.summaries[key] then return true end
    if type(row) == "table" then
      if type(row.link) == "string" then return true end
      local encoded = host.Store and host.Store.Key and host.Store.Key(row.itemKey)
      if encoded and watch.summaries[encoded] then return true end
    end
  end
  return false
end

local function effectiveRevision(revision)
  if previous.revision ~= revision then
    local changes = host.Prices and host.Prices.ChangesSince
    if previous.token ~= previous.builtAt or relevantChanges(changes and changes(previous.revision), previous) then
      previous.token = revision
    end
    previous.revision = revision
  end
  return previous.token
end

-- Ignore unrelated quote and metadata changes for a completed authoritative index.
-- Changes to the index's actual input tables still invalidate the merged result.
function ns.priceRevision(own, marketIdentity)
  local items, revision = priceContext()
  if previous and sameContext(own, marketIdentity, items, ns.dealSnapshot(true)) then return effectiveRevision(revision) end
  return revision
end

function ns.cachedPrices(own, marketIdentity, checkpoint)
  local items, revision = priceContext()
  local hasIdentity = host.Store and host.Store.GetAuctionDealsCurrentIdentity
  local currentIdentity = ns.dealSnapshot(true)
  local ownItems = own and own.items
  local authoritative = own and type(own.auctions) == "number"
  if sameContext(own, marketIdentity, items, currentIdentity) and effectiveRevision(revision) == previous.builtAt then
    return result
  end
  local current = currentIdentity
  if hasIdentity then current = currentIdentity and ns.dealSnapshot() end
  local watch = authoritative and {presence={}, zeroAlias={}, links={}, summaries={}}
  local currentItems = current and current.items or EMPTY
  local inputs = {market=marketIdentity,items=items,revision=revision,current=currentIdentity,token=revision,builtAt=revision,watch=watch,
    own=own,ownItems=ownItems,ownStamp=own and own.ts,currentItems=currentItems}
  local chosen, buckets, ownIDs = {}, {}, {}
  local oldestOwn = authoritative and math.huge or -math.huge
  local function remember(row, fallback, observed, priority, price, quantity, count, link)
    link = link or row.link
    local f = fields(link)
    if not f then return end
    local encoded, key, base, zero = identity(row, fallback, items, currentItems, f)
    if not encoded or key.battlePetSpeciesID ~= 0 or number(f[1]) ~= key.itemID
      or ns.isGear(key.itemID) == false then return end
    local canonical = variant(link)
    if not canonical then return end
    local old = chosen[canonical]
    if old and old.priority == 1 and priority > 1 and old.encoded ~= encoded then return end
    if old and (old.observed > observed or (old.observed == observed and old.priority > priority)) then return end
    local empty = row.bookStatus == "empty" or number(quantity) == 0
      or number(row.quantity) == 0 or number(row.bookQuantity) == 0
    price = number(price)
    if not empty and (not price or price <= 0) then return end
    if old and old.encoded ~= encoded then
      local oldBucket = buckets[old.encoded]
      oldBucket.entries[canonical], oldBucket.count = nil, oldBucket.count - 1
    end
    local bucket = buckets[encoded]
    if not bucket then bucket={entries={},count=0}; buckets[encoded]=bucket end
    if not bucket.entries[canonical] then bucket.count = bucket.count + 1 end
    bucket.entries[canonical] = true
    chosen[canonical] = {encoded=encoded,key=key,link=link,lvl=row.lvl,observed=observed,
      priority=priority,empty=empty,price=price,count=number(count) or number(quantity) or 1,bonuses=hasBonuses(f)}
    if priority == 1 then
      oldestOwn = math.min(oldestOwn, observed)
      if watch then
        -- Legacy snapshots infer an auction level from the item link and may
        -- fall back to a level-zero key according to which keys exist.
        if zero then
          watch.presence[base], watch.presence[zero] = not not items[base], not not items[zero]
          watch.zeroAlias[base] = zero
        end
      else
        ownIDs[key.itemID]=true
      end
    end
  end
  for _, savedRow in pairs(ownItems or EMPTY) do
    if checkpoint then checkpoint() end
    local row = ns.DecodeStoredRow(savedRow)
    if type(row) == "table" then remember(row,nil,stamp(row,own.ts),1,row.min,row.quantity,row.n) end
  end
  local function bucketInfo(encoded)
    local bucket = buckets[encoded]
    if not bucket then return 0 end
    return bucket.count, bucket.count == 1 and chosen[next(bucket.entries)]
  end
  for key, row in pairs(currentItems) do
    if checkpoint then checkpoint() end
    local observed = type(row) == "table" and stamp(row, current.time)
    if observed and observed >= oldestOwn then
      local encoded = identity(row,key,items,currentItems)
      local count = encoded and bucketInfo(encoded) or 0
      -- A full-scan aggregate's minimum cannot price every affix within its key.
      if count <= 1 and (not authoritative or (fields(row.link) and chosen[variant(row.link)])) then
        remember(row,key,observed,2,row.minUnit or row.min,row.quantity,row.listingCount)
      end
    end
  end
  if watch then
    for encoded, bucket in pairs(buckets) do
      if checkpoint then checkpoint() end
      if bucket.count == 1 and not chosen[next(bucket.entries)].bonuses then watch.summaries[encoded] = true end
    end
  end
  for key, row in pairs(items) do
    if checkpoint then checkpoint() end
    local observed = type(row) == "table" and stamp(row)
    if watch and observed and type(row.link) == "string" then watch.links[key] = true end
    -- A strictly older observation cannot replace any member of a complete
    -- gear snapshot, though its key may still have affected level aliasing.
    if observed and observed >= oldestOwn then
      local encoded, identityKey = identity(row,key,items,currentItems)
      if encoded and identityKey.battlePetSpeciesID == 0 then
        local count, known = bucketInfo(encoded)
        local link = row.link
        if not fields(link) then
          if count == 1 then
            -- A base-key query cannot report absence or a price for all bonus
            -- variants. Only explicit instance links are precise enough here.
            if not known.bonuses then link=known.link end
          elseif count == 0 and not authoritative and (not ownIDs[identityKey.itemID] or identityKey.itemSuffix ~= 0) then
            link=metadataLink(row,identityKey)
          end
        end
        if fields(link) and (not authoritative or chosen[variant(link)]) then
          local price = row.min or ((row.bookStatus == nil or row.bookStatus == "legacy") and row.last)
          remember(row,key,observed,3,price,row.bookQuantity or row.quantity,row.listingCount,link)
        end
      end
    end
  end
  local combined, timestamp, usedHost, total = {}, 0, false, 0
  for canonical, entry in pairs(chosen) do
    if checkpoint then checkpoint() end
    timestamp=math.max(timestamp,entry.observed); total=total+1
    usedHost=usedHost or entry.priority>1
    if not entry.empty then
      local key=buckets[entry.encoded].count>1 and (entry.encoded.."|"..canonical) or entry.encoded
      combined[key]={id=entry.key.itemID,itemKey=entry.key,link=entry.link,
        min=entry.price,n=entry.count,lvl=entry.lvl,timestamp=entry.observed}
    end
  end
  previous = inputs
  version = version + 1
  result=(total>0 or own) and {ts=timestamp,items=combined,
    source=usedHost and "easyauction" or (own and own.source or "EasyAuctionGear"),version=version} or nil
  return result
end

function ns.ReleaseCachedPrices()
  previous, result = nil, nil
end
