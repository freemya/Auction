-- Adapted from AuctionScout 0.5.0 by ecoecoeco; embedded in EasyAuction.
-- AuctionScout window: the upgrade list, its filters, the scan overlay and auction house hooks.
local ADDON, host = ...
local ns = host.GearAssistant
local Widgets = host.Widgets
local L = ns.L
local say, coin, opt = ns.say, ns.coin, ns.opt

local ROWS, ROW_H, W, EXTRA_FILTER_H = 16, 22, 800, 28
local C = Widgets.color
local GOOD, WARN, BAD, DIM = "|cff5fe07a", "|cffffcf4d", "|cffff5a5a", "|cff94949e"

---------------------------------------------------------------- small drawing helpers
local function tex(parent, layer, role, alpha)
  return Widgets.ThemeTexture(parent:CreateTexture(nil, layer), role, alpha)
end

local function border(f, c)
  f.edges = {}
  local function edge(p1, p2, vertical)
    local t = tex(f, "BORDER", c)
    t:SetPoint(p1); t:SetPoint(p2)
    if vertical then t:SetWidth(1) else t:SetHeight(1) end
    f.edges[#f.edges + 1] = t
  end
  edge("TOPLEFT", "TOPRIGHT"); edge("BOTTOMLEFT", "BOTTOMRIGHT")
  edge("TOPLEFT", "BOTTOMLEFT", true); edge("TOPRIGHT", "BOTTOMRIGHT", true)
end
local function borderColor(f, c, alpha)
  for _, t in ipairs(f.edges or {}) do t:SetColorTexture(c[1], c[2], c[3], alpha or 1) end
end

local function label(parent, size, color, justify)
  local fs = Widgets.Text(parent, "", 0, 0, size, color)
  fs:ClearAllPoints()
  fs:SetJustifyH(justify or "LEFT")
  pcall(function() fs:SetWordWrap(false) end)
  return fs
end

local function button(parent, w, h, text, style)
  local b = Widgets.Button(parent, text or "", 0, 0, w, nil, style == "primary", h)
  b:ClearAllPoints()
  b.text = b.label
  b.text:SetFont(STANDARD_TEXT_FONT, 11, "")
  b.style = style
  function b.paint()
    local primary = b.style == "primary" and not b.off
    if b.__EAThemeActive == primary and b.__EAThemeDisabled == (b.off == true) then return end
    Widgets.SetButtonState(b, primary, b.off)
  end
  return b
end

---------------------------------------------------------------- popup menu (used by every dropdown)
-- checked may be a function for live multiselect state; checkbox and color are optional.
local menu
local function closeMenu()
  if menu then menu:Hide(); menu.catcher:Hide(); menu.owner = nil end
end
local function updateMenuChecks()
  for i = 1, menu.count do
    local row = menu.rows[i]
    local checked = row.checked
    if type(checked) == "function" then checked = checked() end
    if row.checkbox then
      row.mark:Hide()
      if checked then row.check:Show() else row.check:Hide() end
    elseif checked then row.mark:Show() else row.mark:Hide() end
  end
end
local function layoutMenuRows()
  for i, row in ipairs(menu.rows) do
    if i > menu.offset and i <= math.min(menu.count, menu.offset + menu.visibleRows) then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", 1, -menu.padding - (i - menu.offset - 1) * menu.rowHeight)
      row:Show()
    else row:Hide() end
  end
end
local function openMenu(owner, items, onPick, keepOpen, footer)
  if menu and menu.owner == owner then closeMenu(); return end
  if not menu then
    menu = CreateFrame("Frame", "EasyAuctionGearMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true); menu:SetClampedToScreen(true)
    tex(menu, "BACKGROUND", "panel"):SetAllPoints()
    border(menu, "line")
    menu.rows = {}
    -- an invisible full-screen button underneath: clicking anywhere else closes the menu
    menu.catcher = CreateFrame("Button", nil, UIParent)
    menu.catcher:SetAllPoints(UIParent)
    menu.catcher:SetFrameStrata("FULLSCREEN")
    pcall(function() menu.catcher:RegisterForClicks("AnyUp") end)
    menu.catcher:SetScript("OnClick", closeMenu)
    menu:EnableMouseWheel(true)
    menu:SetScript("OnMouseWheel", function(_, delta)
      menu.offset = math.max(0, math.min(menu.count - menu.visibleRows, menu.offset - delta * 3))
      layoutMenuRows()
    end)
    menu.scrollHint = label(menu, 9, C.muted, "RIGHT")
    menu.scrollHint:SetPoint("BOTTOMRIGHT", -6, 3)
  end
  local rowHeight, padding = keepOpen and 18 or 20, keepOpen and 3 or 4
  local width = keepOpen and 96 or math.max(owner:GetWidth() or 0, 150)
  for i, it in ipairs(items) do
    local row = menu.rows[i]
    if not row then
      row = CreateFrame("Button", nil, menu)
      row.hl = tex(row, "BACKGROUND", "stripe", 0.08)
      row.hl:SetAllPoints(); row.hl:Hide()
      row.mark = tex(row, "ARTWORK", "accent")
      row.mark:SetSize(6, 6); row.mark:SetPoint("LEFT", 8, 0)
      row.text = label(row, 11, C.text, "LEFT")
      row.text:SetPoint("LEFT", 22, 0)
      row:SetScript("OnEnter", function(self) if not self.header then self.hl:Show() end end)
      row:SetScript("OnLeave", function(self) self.hl:Hide() end)
      row:SetScript("OnClick", function(self)
        if self.header then return end
        local pick, value = menu.onPick, self.value
        local keepOpen = menu.keepOpen
        if not keepOpen then closeMenu() end
        if pick then pick(value) end
        if keepOpen then updateMenuChecks() end
      end)
      menu.rows[i] = row
    end
    row.header, row.value, row.checked, row.checkbox = it.header, it.value, it.checked, it.checkbox
    row:SetHeight(rowHeight)
    if it.checkbox and not row.box then
      row.box = CreateFrame("Frame", nil, row)
      row.box:SetSize(12, 12); row.box:SetPoint("LEFT", 5, 0)
      tex(row.box, "BACKGROUND", "input"):SetAllPoints()
      border(row.box, "line")
      row.check = row.box:CreateTexture(nil, "OVERLAY")
      row.check:SetAllPoints()
      row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    end
    if row.box then
      if it.checkbox then row.box:Show() else row.box:Hide() end
    end
    row.text:SetText(it.text)
    local c = it.color or (it.header and C.muted or C.text)
    row.text:SetTextColor(c[1], c[2], c[3])
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 1, -padding - (i - 1) * rowHeight)
    row:Show()
    width = math.max(width, (row.text:GetStringWidth() or 0) + 36)
  end
  for i = #items + 1, #menu.rows do menu.rows[i]:Hide() end
  menu.count, menu.visibleRows, menu.offset = #items, math.min(#items, 12), 0
  menu.rowHeight, menu.padding = rowHeight, padding
  local scrolling = #items > menu.visibleRows
  local height = menu.visibleRows * rowHeight + padding * 2 + (scrolling and 14 or 0)
  if menu.footer then menu.footer:Hide() end
  if footer then
    menu.footer = footer(menu)
    menu.footer:ClearAllPoints(); menu.footer:SetPoint("TOPLEFT", 0, -height)
    menu.footer:Show()
    width, height = math.max(width, menu.footer:GetWidth()), height + menu.footer:GetHeight()
  end
  for i = 1, #items do menu.rows[i]:SetWidth(width - 2) end
  menu:SetSize(width, height)
  menu.scrollHint:SetText(scrolling and L["Scroll for more"] or "")
  if scrolling then menu.scrollHint:Show() else menu.scrollHint:Hide() end
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  menu.onPick, menu.owner, menu.keepOpen = onPick, owner, keepOpen
  layoutMenuRows()
  updateMenuChecks()
  menu.catcher:Show(); menu:Show()
end

-- A dropdown: a button showing "Prefix: current", opening a menu of choices.
-- Choices: { value, short, long, checked, color }; multiselect get() supplies a summary.
local function dropdown(parent, w, prefix, choices, get, set, multiple, footer)
  local b = button(parent, w, 22)
  b.text:SetJustifyH("LEFT")
  b.text:ClearAllPoints(); b.text:SetPoint("LEFT", 8, 0); b.text:SetWidth(w - 24)
  local arrow = label(b, 9, C.muted, "RIGHT")
  arrow:SetPoint("RIGHT", -6, 0); arrow:SetText("v")
  function b.update()
    local cur, short = get(), nil
    if multiple then short = cur
    else
      for _, c in ipairs(choices()) do if c[1] == cur then short = c[2] end end
      if short == nil and type(cur) == "string" then short = cur end
    end
    b.text:SetText(prefix .. ": |cffffffff" .. (short or tostring(cur)) .. "|r")
  end
  b:SetScript("OnClick", function()
    local items, cur = {}, get()
    for _, c in ipairs(choices()) do
      items[#items + 1] = { text = c[3] or c[2], value = c[1],
        checked = multiple and c[4] or (c[1] == cur), checkbox = multiple, color = c[5] }
    end
    openMenu(b, items, function(v) set(v); b.update() end, multiple, footer)
  end)
  b.update()
  return b
end

---------------------------------------------------------------- ratings: Pawn or built in
local function hasPawn()
  return PawnGetItemData and PawnGetSingleValueFromItem and PawnGetAllScalesEx and PawnGetItemDataForInventorySlot and true or false
end

local function ratingMode()
  local v = ns.char().rating
  if v == "pawn" and hasPawn() then return "pawn" end
  if v and v ~= "pawn" and ns.score.find(v) then return v end
  if v == nil and hasPawn() then return "pawn" end
  return ns.score.default()
end
local function ratingName()
  local m = ratingMode()
  if m == "pawn" then return "Pawn" end
  if m == "custom" then return L["custom weights"] end
  local p = ns.score.find(m)
  return L["built in, "] .. (p and p.name or m)
end

-- Pawn ratings: Pawn's stat weights, AuctionScout's comparison.
-- Pawn is asked what each item is worth under each of your scales; the comparison with what you
-- wear is done here. (Asking Pawn "is this an upgrade?" thousands of times in a row is unreliable:
-- it re-reads your worn gear on every call, and when one of those reads fails it answers as if
-- that slot were empty.) What you wear is read from Pawn once per run, and nothing is rated until
-- Pawn can read all of it.
local pawnWorn      -- { scales = { name, ... }, [scale name] = { [slot] = { value, loc } } }
local pawnBlind = {}   -- worn items Pawn never managed to read this session: don't wait for them again

local function pawnPrepare(force)
  local scales = {}
  for _, sc in ipairs(PawnGetAllScalesEx() or {}) do
    if sc.IsVisible then scales[#scales + 1] = sc.Name end
  end
  local w = { scales = scales }
  for _, name in ipairs(scales) do w[name] = {} end
  for slot = 1, 18 do
    local link = slot ~= 4 and GetInventoryItemLink("player", slot)
    if link then
      local _, _, _, loc = ns.InfoInstant(link)
      local item = PawnGetItemDataForInventorySlot(slot, true)       -- true: ignore enchants, as Pawn does
      if not item then
        if not force and not pawnBlind[link] then return false end   -- Pawn can't read it yet: wait
        pawnBlind[link] = true
      end
      for _, name in ipairs(scales) do
        local value = math.huge                                      -- unreadable after waiting: let nothing beat it
        if item then
          local v, plain = PawnGetSingleValueFromItem(item, name)
          value = plain or v or 0
          if PawnNeverShowUpgradesFor and item.ID and PawnNeverShowUpgradesFor[item.ID] then value = math.huge end
        end
        w[name][slot] = { value = value, loc = loc }
      end
    end
  end
  pawnWorn = w
  return true
end

local function pawnUpgrade(link, loc)
  local ok, item = pcall(PawnGetItemData, link)
  if not ok then return nil, "err" end
  if not item then return nil, "wait" end
  if loc == "INVTYPE_TRINKET" then return 0 end                      -- Pawn doesn't rate trinkets
  local okA, fits = pcall(PawnIsArmorBestTypeForPlayer, item)        -- Pawn's rule on armour types for your class
  if okA and fits == false then return 0 end
  local oneHand = loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND" or loc == "INVTYPE_WEAPONOFFHAND"
    or loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE"
  local best = 0
  for _, name in ipairs(pawnWorn.scales) do
    local opt = PawnCommon and PawnCommon.Scales and PawnCommon.Scales[name]     -- the scale's own "don't show" settings
    local hidden = opt and ((opt.DoNotShow1HUpgrades and oneHand) or (opt.DoNotShow2HUpgrades and loc == "INVTYPE_2HWEAPON"))
    if not hidden then
      local okV, v, plain = pcall(PawnGetSingleValueFromItem, item, name)
      if not okV then return nil, "err" end
      local pct = ns.score.compare(plain or v or 0, loc, pawnWorn[name], 1.005, true)
      if pct > best then best = pct end
    end
  end
  return best
end

---------------------------------------------------------------- checking stored gear for upgrades
local SLOT_ORDER = {}
for i, loc in ipairs({ "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_CLOAK", "INVTYPE_CHEST", "INVTYPE_ROBE",
  "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_WAIST", "INVTYPE_LEGS", "INVTYPE_FEET", "INVTYPE_FINGER", "INVTYPE_TRINKET",
  "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPON", "INVTYPE_WEAPONOFFHAND", "INVTYPE_HOLDABLE", "INVTYPE_SHIELD",
  "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC" }) do SLOT_ORDER[loc] = i end
local function slotName(loc)
  local n = loc and _G[loc]
  return (type(n) == "string" and n ~= "") and n or L["Other"]
end
local SLOT_COLORS = {
  INVTYPE_HEAD = "|cffffd166", INVTYPE_NECK = "|cffffe6a7", INVTYPE_SHOULDER = "|cffc9a0ff",
  INVTYPE_CLOAK = "|cff65d9ef", INVTYPE_CHEST = "|cff86b6ff", INVTYPE_WRIST = "|cffe9a4d4",
  INVTYPE_HAND = "|cfff0b080", INVTYPE_WAIST = "|cffc9c274", INVTYPE_LEGS = "|cff91d17a",
  INVTYPE_FEET = "|cff61cfb0", INVTYPE_FINGER = "|cffffb5d0", INVTYPE_TRINKET = "|cffe2b5ff",
  INVTYPE_2HWEAPON = "|cffff9866", INVTYPE_WEAPON = "|cffffc07a", INVTYPE_WEAPONMAINHAND = "|cffffaa80",
  INVTYPE_WEAPONOFFHAND = "|cfff0aaae", INVTYPE_HOLDABLE = "|cffb0c8f0", INVTYPE_SHIELD = "|cffa7c4d8",
  INVTYPE_RANGED = "|cffef8faa", INVTYPE_THROWN = "|cfff0b2a0", INVTYPE_RELIC = "|cffb3a0ee",
}
SLOT_COLORS.INVTYPE_ROBE, SLOT_COLORS.INVTYPE_RANGEDRIGHT = SLOT_COLORS.INVTYPE_CHEST, SLOT_COLORS.INVTYPE_RANGED

local gear = { results = {}, view = {}, queue = {}, retry = {}, cache = {}, pos = 1, ts = -1, sort = "net", offset = 0,
  note = "", stats = {}, unusable = 0, total = 0 }
local frame, rows, scanB, statusL, statusR, checkBar = nil, {}, nil, nil, nil, nil
local scrollbar, columnHeader
local weaponFilter, placeWindow
local placeTips
local toolbar = {}
local CHECK_MS, PREPARE_MS = 5, 4
local preparation, viewWork, prepareRequested, viewDirty = nil, nil, false, true
local prepareFirstPage, paintRows, rememberFirstPage, restoreResults, refresh
local previewRows, firstPage, ratingSource, viewSource
local firstWork, firstRetryAt, lastViewSize
local packedResults, packing, restored
local deadline
local function checkpoint()
  if debugprofilestop() >= deadline then coroutine.yield() end
end

local function refilter()
  gear.offset = 0
  viewWork, viewDirty, lastViewSize = nil, true, nil
  firstWork, firstRetryAt = nil, nil
  refresh()
end

local function levelLimits(playerLevel)
  local minimum, maximum = EasyAuctionGearDB.minLevel, EasyAuctionGearDB.maxLevel
  if minimum == nil and maximum == nil and opt("myLevel", true) then maximum = playerLevel end
  return minimum, maximum
end

local function layoutList(extra)
  local shift = extra and EXTRA_FILTER_H or 0
  if gear.listShift == shift then return end
  gear.listShift = shift
  frame:SetHeight(88 + shift + ROWS * ROW_H + 26)
  columnHeader:ClearAllPoints(); columnHeader:SetPoint("TOPLEFT", 8, -66 - shift)
  scrollbar:ClearAllPoints(); scrollbar:SetPoint("TOPRIGHT", -5, -88 - shift)
  for index, row in ipairs(rows) do
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 8, -88 - shift - (index - 1) * ROW_H)
  end
  placeWindow()
end

-- Native sort stays fast for short lists. Sorting runs in bounded chunks for
-- larger lists, so a completed cache does not cause a second long pause.
local function sortRows(list, compare, pause)
  local count, chunk = #list, 128
  if not pause or count <= chunk then table.sort(list, compare); return list end
  local run = {}
  for start = 1, count, chunk do
    local last = math.min(count, start + chunk - 1)
    for index = start, last do run[index - start + 1] = list[index] end
    for index = last - start + 2, #run do run[index] = nil end
    table.sort(run, compare)
    for index = start, last do list[index] = run[index - start + 1] end
    pause()
  end
  local output = {}
  while chunk < count do
    for start = 1, count, chunk * 2 do
      local middle = math.min(count + 1, start + chunk)
      local last = math.min(count, middle + chunk - 1)
      local left, right = start, middle
      for index = start, last do
        if right > last or (left < middle and not compare(list[right], list[left])) then
          output[index], left = list[left], left + 1
        else
          output[index], right = list[right], right + 1
        end
        if index % 32 == 0 then pause() end
      end
    end
    list, output = output, list
    chunk = chunk * 2
  end
  return list
end
local compareDone

local function ratedRow(e, c, slot)
  return { id = e.id, itemKey = e.itemKey, link = e.link, name = c.name, pct = c.pct, icon = c.icon,
    price = e.price, sell = c.sell, net = e.price - c.sell, lvl = c.lvl, count = e.count or 1,
    slot = slot, slotOrder = SLOT_ORDER[c.loc] or 99, slotColor = SLOT_COLORS[c.loc] or DIM,
    reason = c.reason, quality = c.quality, stats = c.stats,
    weaponType = c.weaponType, weaponTypeName = c.weaponTypeName }
end

-- Keep a bounded, session-only copy of completed results for quick reopening.
-- The full derived price index and object tables can still be released on hide.
local CELL, RESULT_LIMIT = "\031", 4 * 1024 * 1024
local RESULT_PATTERN = string.rep("([^" .. CELL .. "]*)" .. CELL, 14) .. "(.*)"
local function packResult(r, loc)
  local stats = {}
  for key, value in pairs(r.stats or {}) do stats[#stats + 1] = string.format("%s=%.17g;", key, value) end
  local key = r.itemKey and host.Store.Key(r.itemKey)
  return table.concat({ r.id, key or "", r.link:find("%[.-%]") and "" or r.name, string.format("%.17g", r.pct), r.icon or "",
    string.format("%.17g", r.price), r.sell, r.lvl, r.count, loc, r.reason or "", r.quality or "",
    r.weaponType or "", r.weaponTypeName or "", table.concat(stats) }, CELL)
end

local function unpackResult(encoded, link)
  local id, key, name, pct, icon, price, sell, level, count, loc, reason, quality, weapon, subtype, raw =
    encoded:match(RESULT_PATTERN)
  local itemKey
  if key ~= "" then
    local _, ilvl, suffix, species = key:match("^(%d+):(%d+):(%d+):(%d+)$")
    itemKey = { itemID = tonumber(id), itemLevel = tonumber(ilvl), itemSuffix = tonumber(suffix), battlePetSpeciesID = tonumber(species) }
  end
  local stats = {}
  for k, v in raw:gmatch("([%w_]+)=([^;]+);") do stats[k] = tonumber(v) end
  return ratedRow({ id = tonumber(id), itemKey = itemKey, link = link, price = tonumber(price), count = tonumber(count) },
    { name = name ~= "" and name or link:match("%[(.-)%]"), pct = tonumber(pct), icon = icon ~= "" and (tonumber(icon) or icon) or nil,
      sell = tonumber(sell), lvl = tonumber(level), loc = loc, reason = reason ~= "" and reason or nil,
      quality = tonumber(quality), stats = stats, weaponType = tonumber(weapon), weaponTypeName = subtype ~= "" and subtype or nil },
    slotName(loc))
end

-- Add one rated item to the per-slot counts and, if it is an upgrade, to the results.
-- c is what was worked out for this exact link: { loc, pct, err, reason, name, icon, sell, lvl, quality }
local function record(e, c)
  local sn = slotName(c.loc)
  local st = gear.stats[sn]
  if not st then st = { checked = 0, upgrade = 0, unusable = 0, errors = 0 }; gear.stats[sn] = st end
  st.checked = st.checked + 1
  if c.err then st.errors = st.errors + 1; return end
  if not c.pct or c.pct <= 0 then return end
  if c.reason then gear.unusable = gear.unusable + 1; st.unusable = st.unusable + 1 else st.upgrade = st.upgrade + 1 end
  viewDirty = true
  local row = ratedRow(e, c, sn)
  gear.results[#gear.results + 1] = row
  if packing then
    local encoded = packResult(row, c.loc)
    packing.bytes = packing.bytes + #encoded + #row.link + 72
    if packing.bytes <= RESULT_LIMIT then
      local index = #packing.rows + 1
      packing.rows[index], packing.links[index] = encoded, row.link
    else packing = nil end
  end
end

local function todoCount() return math.max(0, #gear.queue - gear.pos + 1) + #gear.retry end

local function checkStart(data, pause, source)
  viewWork, viewDirty = nil, true
  lastViewSize = nil
  gear.results, gear.queue, gear.retry = {}, {}, {}
  gear.pos, gear.note, gear.unusable, gear.stats, gear.dirtyAt, gear.total, gear.skipped = 1, "", 0, {}, nil, 0, 0
  gear.readyBy, gear.waiting, gear.pawnReady, gear.pawnBy = nil, false, false, nil
  pawnWorn = nil
  ns.score.strict = true
  -- ratings already worked out stay valid until your gear, level or rating source changes
  local mode, changed = ratingMode(), gear.changed
  gear.changed = nil
  if mode ~= gear.mode or gear.stale then
    gear.cache = {}; gear.stale = nil
  elseif changed then
    -- only the slots you changed: forget those ratings and keep the rest
    for key, c in pairs(gear.cache) do
      if changed[c.loc] then gear.cache[key] = nil end
      if pause then pause() end
    end
  end
  gear.mode = mode
  ratingSource = source
  packedResults, restored = nil, nil
  packing = source and source.snapshot and mode ~= "pawn" and { bytes = 0, rows = {}, links = {} } or nil
  ns.score.reset()
  if not data then
    gear.version, gear.priceSource = nil, nil
    gear.ts = 0
    gear.note = L["No prices yet. Open the auction house and press Scan now."]
    return
  end
  gear.ts, gear.version, gear.priceSource = data.ts or 0, data.version, data.source
  if source then source.timestamp, source.priceSource = gear.ts, gear.priceSource end
  local money, level = GetMoney(), UnitLevel("player") or 60
  local later = {}
  for _, v in pairs(data.items) do
    if pause then pause() end
    local e = { id = v.id, itemKey = v.itemKey, link = v.link, price = v.min, count = v.n, tries = 0 }
    local c = gear.cache[v.link]
    if ns.isGear(v.id) == false then
      -- shirts, tabards and the like saved by an older version: nothing to rate
    elseif ns.neverWear(v.id) then
      gear.skipped = gear.skipped + 1
    elseif c then
      record(e, c)
    else
      -- Rate affordable, level-appropriate gear first. Each published list is
      -- already sorted, so the rating queue only needs these two groups.
      local queue = v.min <= money and (v.lvl or 0) <= level and gear.queue or later
      queue[#queue + 1] = e
    end
  end
  for _, entry in ipairs(later) do
    if pause then pause() end
    gear.queue[#gear.queue + 1] = entry
  end
  gear.total = #gear.queue
end

local function requestPreparation()
  prepareRequested = true
end

local function rememberStorage(job)
  job.market, job.snapshot, job.revision, job.deals = ns.storageState()
end

local function storageMatches(state, ignoreQuotes)
  local market, snapshot, revision, deals = ns.storageState()
  if state.rawRevision and not ignoreQuotes then revision = host.Prices.Revision() end
  return state.market == market and state.snapshot == snapshot and state.deals == deals
    and (ignoreQuotes or (state.rawRevision or state.revision) == revision)
    and not (state.hadSnapshot and not snapshot) and not (state.hadDeals and not deals)
end

local function discardPreview()
  firstWork, firstRetryAt = nil, nil
  if not previewRows then return end
  previewRows, gear.view = nil, {}
  paintRows()
end

local function stepPreparation()
  local job = preparation
  -- A quote can arrive while the gear list is being built. Let this pass
  -- finish and reconcile the quote on the next pass.
  if job and not storageMatches(job, true) then
    preparation, job, prepareRequested = nil, nil, true
    gear.ts = -1
    discardPreview()
  end
  if not job and prepareRequested then
    if firstPage and previewRows == firstPage.items and not storageMatches(firstPage.storage) then discardPreview() end
    prepareRequested = false
    job = {}
    rememberStorage(job)
    job.thread = coroutine.create(function()
      if restored and storageMatches(restored) and not gear.stale and not gear.changed and gear.mode == ratingMode() then return end
      if gear.ts < 0 and restoreResults(job) then return end
      ns.ImportAuctionScout(checkpoint)
      rememberStorage(job)
      local data = ns.stored(checkpoint)
      local ratingChanged = (gear.stale or gear.changed) and (not gear.dirtyAt or GetTime() >= gear.dirtyAt)
      if gear.ts < 0 or ratingChanged or gear.mode ~= ratingMode()
        or (data and ((data.ts or 0) ~= gear.ts or data.version ~= gear.version))
        or (not data and (gear.ts ~= 0 or gear.version ~= nil)) then
        checkStart(data, checkpoint, job)
      end
    end)
    preparation = job
  end
  if not job then return false end
  deadline = debugprofilestop() + PREPARE_MS
  local ok, err = coroutine.resume(job.thread)
  if not ok then preparation = nil; error(err) end
  if coroutine.status(job.thread) == "dead" then
    preparation, job.thread = nil, nil
    if not storageMatches(job) then prepareRequested = true end
    if restored and ratingSource == job then refresh() end
  end
  return preparation ~= nil or debugprofilestop() >= deadline
end

local function checkOne(e, mode, preview)
  local name, _, quality, _, minLevel, _, subType, _, equipLoc, icon, sell, classID, subClassID = ns.GetInfoFull(e.link)
  if not name then return nil end
  if classID == nil or subClassID == nil then
    local _, _, instantType, _, _, instantClass, instantSubClass = ns.InfoInstant(e.link)
    classID, subClassID, subType = classID or instantClass, subClassID or instantSubClass, subType or instantType
  end
  local pct, err, lines, rawStats
  if mode == "pawn" then
    pct, err = pawnUpgrade(e.link, equipLoc)
    if err == "wait" then return nil end
  else
    rawStats = ns.score.cachedStats(e.link)
    if not rawStats then
      lines = ns.readTooltip(e.link)
      if #lines < 2 then return nil end
      local complete
      rawStats, complete = ns.score.stats(e.link, lines)
      if not complete then return nil end
      if next(rawStats) then ns.score.storeStats(e.link, rawStats) end
    end
    pct = ns.score.upgrade(mode, e.link, equipLoc, lines, rawStats)
    if pct == nil then return nil end        -- the worn item it replaces isn't loaded yet
  end
  local c = { loc = equipLoc, pct = pct or 0, err = (err == "err") or nil, name = e.link:match("%[(.-)%]") or name,
    icon = icon, sell = sell or 0, lvl = minLevel or 0, quality = quality }
  if classID == 2 and type(subClassID) == "number" then
    c.weaponType, c.weaponTypeName = subClassID, subType or L["Other"]
  end
  if c.pct > 0 then
    lines = lines or ns.readTooltip(e.link)
    if #lines < 2 then return nil end
    c.reason = ns.unusableReason(lines)
    c.stats = rawStats or ns.score.stats(e.link, lines)
    if equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT"
      or equipLoc == "INVTYPE_THROWN" or equipLoc == "INVTYPE_RELIC" then
      local displayStats = {}
      for key, value in pairs(c.stats) do displayStats[key] = value end
      displayStats.rdps, displayStats.dps = displayStats.dps, nil
      c.stats = displayStats
    end
  end
  local cmp = gear.compare
  if not preview and cmp and mode == "pawn" and not c.err then
    lines = lines or ns.readTooltip(e.link)
    if #lines > 0 and not ns.unusableReason(lines) then
      local row, complete = { e.link, c.pct }, true
      for i, p in ipairs(cmp.presets) do
        row[2 + i] = ns.score.upgrade(p.key, e.link, equipLoc, lines)
        if row[2 + i] == nil then complete = false end
      end
      if complete then cmp.rows[#cmp.rows + 1] = row end
    end
  end
  return c
end

-- Rates gear for a few milliseconds, then yields until the next frame.
local function checkStep()
  if gear.pos > #gear.queue then
    if #gear.retry > 0 then
      if GetTime() < (gear.retryAt or 0) then return end
      gear.queue, gear.retry, gear.pos = gear.retry, {}, 1      -- items the game hadn't loaded a second ago
    else
      if gear.pos > 1 then gear.queue, gear.pos = {}, 1 end
      if gear.compare then compareDone() end
      return
    end
  end
  -- Never treat unloaded worn gear as an empty/zero-score slot, even after a timeout.
  gear.waiting = false
  if not ns.score.ready() then
    gear.waiting = true
    return
  else
    ns.score.strict = true
  end
  -- Pawn ratings: read what you wear from Pawn once, waiting (up to 8 s) until it can read all of it
  if gear.mode == "pawn" and not gear.pawnReady then
    gear.pawnBy = gear.pawnBy or (GetTime() + 8)
    local late = GetTime() >= gear.pawnBy
    local ok, ready = pcall(pawnPrepare, late)
    if not ok then
      if not late then gear.waiting = true; return end
      pawnWorn = { scales = {} }                    -- Pawn isn't answering at all: rate nothing rather than rate wrongly
      gear.note = L["Pawn isn't answering. Choose a built-in rating in Options."]
    elseif not ready then
      gear.waiting = true
      return
    end
    gear.pawnReady = true
    if pawnWorn and #pawnWorn.scales == 0 and gear.note == "" then
      gear.note = L["Pawn has no scales switched on for this character. Turn one on in Pawn, or choose a built-in rating in Options."]
    end
  end
  local stop = debugprofilestop() + CHECK_MS
  repeat
    local e = gear.queue[gear.pos]
    if not e then return end
    gear.pos = gear.pos + 1
    local c = checkOne(e, gear.mode)
    if c then
      gear.cache[e.link] = c
      record(e, c)
    else
      e.tries = e.tries + 1
      if e.tries < 10 then                       -- a fresh install has a lot of item data to load
        if #gear.retry == 0 then gear.retryAt = GetTime() + 1 end
        gear.retry[#gear.retry + 1] = e
      end
    end
  until debugprofilestop() > stop
end

-- /auctionscout compare: rate everything with Pawn and with each built-in preset for your class,
-- and report how they agree. Only gear you can equip is compared.
local function pctText(p)
  if p >= 50 then return L["empty slot"] end
  if p <= 0 then return L["not an upgrade"] end
  return string.format("+%.1f%%", p * 100)
end
-- how alike two orderings are: 1 = identical order, 0 = unrelated, -1 = opposite
local function rankMatch(pairsList)
  local n = #pairsList
  if n < 5 then return nil end
  local function ranks(col)
    local idx = {}
    for i = 1, n do idx[i] = i end
    table.sort(idx, function(a, b)
      if pairsList[a][col] ~= pairsList[b][col] then return pairsList[a][col] < pairsList[b][col] end
      return a < b
    end)
    local r = {}
    for pos, i in ipairs(idx) do r[i] = pos end
    return r
  end
  local ra, rb, sum = ranks(1), ranks(2), 0
  for i = 1, n do sum = sum + (ra[i] - rb[i]) ^ 2 end
  return 1 - 6 * sum / (n * (n * n - 1))
end
function compareDone()
  local cmp = gear.compare
  gear.compare = nil
  local n = #cmp.rows
  if n == 0 then say(L["nothing to compare. Scan the auction house first."]); return end
  say(string.format(L["compared %d pieces of gear you can equip: Pawn against each built-in preset."], n))
  print(L["   (ranking: 1.00 = same order as Pawn, 0 = unrelated)"])
  local bestCol, bestScore
  for i, p in ipairs(cmp.presets) do
    local col = 2 + i
    local both, pawnOnly, ownOnly, neither, list = 0, 0, 0, 0, {}
    for _, r in ipairs(cmp.rows) do
      local pw, own = r[2], r[col]
      if pw > 0 and own > 0 then
        both = both + 1
        if pw < 50 and own < 50 then list[#list + 1] = { pw, own } end
      elseif pw > 0 then pawnOnly = pawnOnly + 1
      elseif own > 0 then ownOnly = ownOnly + 1
      else neither = neither + 1 end
    end
    local same, rm = (both + neither) / n, rankMatch(list)
    print(string.format(L["   %s: same verdict %d%%, only Pawn %d, only built-in %d, ranking %s"], p.name,
      math.floor(same * 100 + 0.5), pawnOnly, ownOnly, rm and string.format("%.2f", rm) or L["n/a"]))
    local sc = same + (rm or 0) * 0.001
    if not bestScore or sc > bestScore then bestCol, bestScore, cmp.best = col, sc, p.name end
  end
  table.sort(cmp.rows, function(a, b)
    local da, db = math.abs(math.min(a[2], 1) - math.min(a[bestCol], 1)), math.abs(math.min(b[2], 1) - math.min(b[bestCol], 1))
    if da ~= db then return da > db end
    return a[1] < b[1]
  end)
  print(string.format(L["   Biggest disagreements with %s (Pawn / built-in):"], cmp.best))
  for i = 1, math.min(6, n) do
    local r = cmp.rows[i]
    print(string.format("   %s  %s / %s", r[1], pctText(r[2]), pctText(r[bestCol])))
  end
end
local function compareStart()
  if not hasPawn() then say(L["the comparison needs Pawn installed."]); return end
  if ratingMode() ~= "pawn" then say(L["set Options > Upgrade ratings to Pawn first, then run this again."]); return end
  gear.compare = { presets = ns.score.presets(), rows = {} }
  gear.stale = true
  gear.stale = true
  requestPreparation()
  say(string.format(L["comparing %d pieces of gear. Keep the AuctionScout window open; results print here when it finishes."], gear.total))
end

local function qualitySelected(quality)
  return quality ~= nil and quality >= 1 and quality <= 4
    and (EasyAuctionGearDB.qualities == nil or EasyAuctionGearDB.qualities[quality] == true)
end
local function matchesAttributes(stats)
  local selected = EasyAuctionGearDB.attributes
  if not selected or not next(selected) then return true end
  local any = EasyAuctionGearDB.attributeAny
  for key, enabled in pairs(selected) do
    if enabled then
      local present = stats and (stats[key] or 0) > 0
      if any and present then return true end
      if not any and not present then return false end
    end
  end
  return not any
end

local function buildView(pause, results)
  results = results or gear.results
  local view = {}
  local money, level = GetMoney(), UnitLevel("player") or 60
  local showUnusable, afford = opt("showUnusable", false), opt("afford", true)
  local minimum, maximum = levelLimits(level)
  local weapon, slot, mode = gear.weaponType, gear.slotFilter, gear.sort
  for index = 1, #results do
    if pause then pause() end
    local r = results[index]
    if (not r.reason or showUnusable)
      and not (afford and r.price > money)
      and (not minimum or r.lvl >= minimum) and (not maximum or r.lvl <= maximum)
      and qualitySelected(r.quality)
      and matchesAttributes(r.stats)
      and (weapon == nil or r.weaponType == weapon)
      and (not slot or r.slot == slot) then
      view[#view + 1] = r
    end
  end
  return sortRows(view, function(a, b)
    -- Match the displayed free-cost group instead of ordering by hidden negative values.
    local costA, costB = math.max(a.net, 0), math.max(b.net, 0)
    if mode == "pct" then
      if a.pct ~= b.pct then return a.pct > b.pct end
    elseif mode == "value" then
      local va, vb = a.pct / math.max(costA, 1), b.pct / math.max(costB, 1)
      if va ~= vb then return va > vb end
    else
      if costA ~= costB then return costA < costB end
    end
    if costA ~= costB then return costA < costB end
    if a.pct ~= b.pct then return a.pct > b.pct end
    if a.lvl ~= b.lvl then return a.lvl < b.lvl end
    if a.id ~= b.id then return a.id < b.id end
    if a.name ~= b.name then return a.name < b.name end
    return (a.link or "") < (b.link or "")
  end, pause)
end

-- slots that currently have at least one upgrade, in paper-doll order
local function slotChoices()
  local order, list = {}, {}
  for _, r in ipairs(gear.results) do
    local sn = tostring(r.slot or L["Other"])
    if not order[sn] then order[sn] = { tonumber(r.slotOrder) or 99, 0, r.slotColor or DIM }; list[#list + 1] = sn end
    order[sn][2] = order[sn][2] + 1
  end
  table.sort(list, function(x, y)
    if order[x][1] ~= order[y][1] then return order[x][1] < order[y][1] end
    return x < y
  end)
  local out = { { "all", L["All"], L["All slots"] } }
  for _, sn in ipairs(list) do
    local text = order[sn][3] .. sn .. "|r"
    out[#out + 1] = { sn, text, string.format("%s  (%d)", text, order[sn][2]) }
  end
  return out
end

local function weaponChoices()
  local types, ids = {}, {}
  if gear.slotFilter then
    for _, r in ipairs(gear.results) do
      if r.slot == gear.slotFilter and r.weaponType ~= nil then
        local entry = types[r.weaponType]
        if not entry then
          entry = { name = r.weaponTypeName, count = 0 }
          types[r.weaponType] = entry
          ids[#ids + 1] = r.weaponType
        end
        entry.count = entry.count + 1
      end
    end
  end
  table.sort(ids)
  local choices = { { "all", L["All"], L["All weapon types"] } }
  for _, id in ipairs(ids) do
    choices[#choices + 1] = { id, types[id].name, string.format("%s  (%d)", types[id].name, types[id].count) }
  end
  return choices
end

local function updateWeaponFilter()
  if not weaponFilter then return end
  local choices = weaponChoices()
  if #choices > 1 then
    local valid = gear.weaponType == nil
    for _, choice in ipairs(choices) do if choice[1] == gear.weaponType then valid = true end end
    if not valid then gear.weaponType = nil end
    weaponFilter.update()
    weaponFilter:Show()
    layoutList(true)
  else
    gear.weaponType = nil
    weaponFilter:Hide()
    layoutList(false)
  end
end

local function qualityCount()
  local count = 0
  for quality = 1, 4 do if qualitySelected(quality) then count = count + 1 end end
  return count
end

local function qualitySummary()
  local count = qualityCount()
  return count == 4 and L["All"] or count == 0 and L["None selected"] or string.format(L["%d selected"], count)
end

local function toggleQuality(quality)
  if quality == "all" then
    EasyAuctionGearDB.qualities = qualityCount() == 4 and {} or nil
  else
    if EasyAuctionGearDB.qualities == nil then EasyAuctionGearDB.qualities = { true, true, true, true } end
    EasyAuctionGearDB.qualities[quality] = not EasyAuctionGearDB.qualities[quality] or nil
    if qualityCount() == 4 then EasyAuctionGearDB.qualities = nil end
  end
end

local function qualityChoices()
  local out = { { "all", L["All"], L["All qualities"], function() return qualityCount() == 4 end } }
  local colors = { { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 } }
  for quality, name in ipairs({ "Common", "Uncommon", "Rare", "Epic" }) do
    local q = quality
    local text = _G["ITEM_QUALITY" .. quality .. "_DESC"] or L[name]
    local native = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local color = native and { native.r, native.g, native.b } or colors[quality]
    out[#out + 1] = { quality, text, text, function() return qualitySelected(q) end, color }
  end
  return out
end

-- Shared short labels and colors for the result column and attribute menu.
local ATTRIBUTE_STYLE = {
  str = { L["STR"], "ff7777" }, agi = { L["AGI"], "9fe870" }, sta = { L["STA"], "ffd166" },
  int = { L["INT"], "79c7ff" }, spi = { L["SPI"], "c9a0ff" }, armor = { L["ARM"], "afbdcc" },
  dps = { L["MDPS"], "ffad70" }, rdps = { L["RDPS"], "f2a070" },
  ap = { L["AP"], "ff9c70" }, rap = { L["RAP"], "e9b17b" },
  hit = { L["HIT"], "77d9c6" }, crit = { L["CRIT"], "ff9090" },
  def = { L["DEF"], "b9cced" }, dodge = { L["DODGE"], "8fdec6" }, parry = { L["PARRY"], "d3b1ec" },
  block = { L["BLOCK"], "e8cf91" }, blockvalue = { L["BV"], "d9bd86" },
  sp = { L["SP"], "b5a2ff" }, heal = { L["HEAL"], "68e2b2" },
  fire = { L["FIRE"], "ff8a65" }, frost = { L["FROST"], "83d9ff" }, arcane = { L["ARC"], "d3a0ff" },
  shadow = { L["SHADOW"], "bd95e6" }, nature = { L["NATURE"], "8ddc93" }, holy = { L["HOLY"], "ffe6a1" },
  spellhit = { L["SH"], "80cfff" }, spellcrit = { L["SCRIT"], "d0a0ed" },
  mp5 = { L["MP5"], "78b7ff" }, hp5 = { L["HP5"], "7ee1ab" },
}
for _, style in pairs(ATTRIBUTE_STYLE) do
  local r, g, b = style[2]:match("(%x%x)(%x%x)(%x%x)")
  style.color = { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 }
  style.prefix = "|cff" .. style[2]
end

local function setAttributeText(fs, stats)
  local parts = {}
  for _, stat in ipairs(ns.score.STATS) do
    local key = stat[1]
    if key ~= "dps" and key ~= "rdps" and key ~= "armor" and stats and (stats[key] or 0) > 0 then
      local style = ATTRIBUTE_STYLE[key]
      parts[#parts + 1] = style.prefix .. style[1] .. "|r"
    end
  end
  local total = #parts
  fs:SetText(total > 0 and table.concat(parts) or (DIM .. L["none"] .. "|r"))
  while #parts > 1 and fs:GetStringWidth() > fs:GetWidth() do
    table.remove(parts)
    fs:SetText(table.concat(parts) .. DIM .. "+" .. (total - #parts) .. "|r")
  end
end

local function attributeCount()
  local count = 0
  for _, stat in ipairs(ns.score.STATS) do
    if EasyAuctionGearDB.attributes and EasyAuctionGearDB.attributes[stat[1]] then count = count + 1 end
  end
  return count
end
local function attributeSummary()
  local count = attributeCount()
  return count == 0 and L["Any"] or string.format(L["%d selected"], count)
end
local function toggleAttribute(key)
  if key == "clear" then EasyAuctionGearDB.attributes = nil
  elseif key == "match:all" then EasyAuctionGearDB.attributeAny = false
  elseif key == "match:any" then EasyAuctionGearDB.attributeAny = true
  else
    EasyAuctionGearDB.attributes = EasyAuctionGearDB.attributes or {}
    EasyAuctionGearDB.attributes[key] = not EasyAuctionGearDB.attributes[key] or nil
    if not next(EasyAuctionGearDB.attributes) then EasyAuctionGearDB.attributes = nil end
  end
end
local function attributeChoices()
  local out = {
    { "clear", L["Any attributes"], L["Any attributes"], function() return attributeCount() == 0 end },
    { "match:all", L["Match all selected attributes"], L["Match all selected attributes"], function() return not EasyAuctionGearDB.attributeAny end },
    { "match:any", L["Match any selected attribute"], L["Match any selected attribute"], function() return EasyAuctionGearDB.attributeAny end },
  }
  for _, stat in ipairs(ns.score.STATS) do
    local key = stat[1]
    out[#out + 1] = { key, stat[2], stat[2], function() return EasyAuctionGearDB.attributes and EasyAuctionGearDB.attributes[key] end,
      ATTRIBUTE_STYLE[key].color }
  end
  return out
end

---------------------------------------------------------------- auction house search
local function searchAH(item)
  if host.GearAssistantPurchase then host.GearAssistantPurchase.Open(item, frame:GetParent()) end
end

local function maxOffset()
  return math.max(0, #gear.view - ROWS)
end

local function scrollTo(offset)
  offset = math.max(0, math.min(maxOffset(), math.floor(offset + 0.5)))
  if offset == gear.offset then return end
  gear.offset = offset
  paintRows()
end

local function scrollWheel(_, delta)
  scrollTo(gear.offset - delta * 3)
end

local function createScrollbar(parent)
  local slider = CreateFrame("Slider", nil, parent)
  slider:SetSize(12, ROWS * ROW_H)
  slider:SetOrientation("VERTICAL")
  slider:SetValueStep(1)
  slider:EnableMouse(true)
  slider:EnableMouseWheel(true)
  slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
  slider.thumb = Widgets.ThemeTexture(slider:GetThumbTexture(), "gold", 0.78)
  tex(slider, "BACKGROUND", "line", 0.42):SetAllPoints()
  slider:SetScript("OnMouseWheel", scrollWheel)
  slider:SetScript("OnValueChanged", function(self, value)
    if not self.syncing then scrollTo(value) end
  end)
  slider:Hide()
  return slider
end

local function syncScrollbar(limit)
  if scrollbar.limit ~= limit then
    scrollbar.limit = limit
    scrollbar.syncing = true
    scrollbar:SetMinMaxValues(0, math.max(1, limit))
    scrollbar.thumb:SetSize(10, math.max(20, math.floor(ROWS * ROW_H * ROWS / (ROWS + limit))))
    scrollbar:SetShown(limit > 0)
  end
  if scrollbar:GetValue() ~= gear.offset then
    scrollbar.syncing = true
    scrollbar:SetValue(gear.offset)
  end
  scrollbar.syncing = nil
end

---------------------------------------------------------------- refresh
paintRows = function()
  if not frame or not frame:IsShown() then return end
  local playerLevel = UnitLevel("player") or 60
  local limit = maxOffset()
  gear.offset = math.max(0, math.min(gear.offset, limit))
  syncScrollbar(limit)
  for i = 1, ROWS do
    local row, r = rows[i], gear.view[gear.offset + i]
    if row.data ~= r or row.playerLevel ~= playerLevel or #gear.results <= 128 then
      row.data, row.playerLevel = r, playerLevel
      if r then
        if r.icon then row.icon:SetTexture(r.icon); row.icon:Show() else row.icon:Hide() end
        row.name:SetText(r.link)
        row.slot:SetText(r.reason and (BAD .. r.reason .. "|r") or ((r.slotColor or DIM) .. r.slot .. "|r"))
        row.level:SetText(string.format("%s%d|r", r.lvl <= playerLevel and GOOD or BAD, r.lvl))
        setAttributeText(row.attrs, r.stats)
        row.up:SetText(r.pct >= 50 and (GOOD .. L["empty slot|r"])
          or (r.pct == ns.score.ZERO_WORN) and (GOOD .. L["worn scores 0|r"])
          or string.format("%s+%.1f%%|r", GOOD, r.pct * 100))
        row.buy:SetText(coin(r.price))
        row.net:SetText(r.net <= 0 and (GOOD .. L["free|r"]) or coin(r.net))
        row:Show()
      else
        row:Hide()
      end
    end
  end
end

local function publishView(view)
  if not previewRows or todoCount() == 0 or #view >= #gear.view then
    gear.view, viewSource, previewRows = view, ratingSource, nil
    gear.viewTotal, gear.viewUnusable = #gear.results, gear.unusable
    if todoCount() == 0 and viewSource then rememberFirstPage(true) end
  end
end

refresh = function()
  if not frame or not frame:IsShown() then return end
  local money, level = GetMoney(), UnitLevel("player")
  if gear.viewMoney ~= money or gear.viewLevel ~= level then
    viewWork, viewDirty = nil, true
    lastViewSize = nil
    gear.viewMoney, gear.viewLevel = money, level
  end
  if previewRows and viewDirty then gear.view = buildView(nil, previewRows) end
  local count, todo = #gear.results, todoCount()
  local showProgress = not lastViewSize or count <= 128 or count >= lastViewSize * 2 or todo == 0
  if gear.ts >= 0 and not preparation and (viewDirty or count <= 128) and showProgress and not viewWork then
    updateWeaponFilter()
    toolbar[2].update()
    viewDirty, lastViewSize = false, count
    if count <= 128 then
      publishView(buildView())
    else
      viewWork = coroutine.create(function() return buildView(checkpoint) end)
    end
  end
  paintRows()
  -- scan button
  local left = ns.cooldownLeft()
  if ns.scan then
    local p = ns.scanProgress()
    scanB.off, scanB.style = true, nil
    if ns.scan.backfill then
      scanB.text:SetText(string.format(L["Loading %d"], ns.scanLeft()))
    else
      scanB.text:SetText(p and string.format(L["Scanning %d%%"], math.floor(p * 100)) or L["Scanning..."])
    end
  elseif left > 0 then
    scanB.off, scanB.style = true, nil
    scanB.text:SetText(string.format(L["Scan in %d:%02d"], math.floor(left / 60), left % 60))
  elseif ns.atAH then
    scanB.off, scanB.style = false, "primary"
    scanB.text:SetText(L["Scan now"])
  else
    scanB.off, scanB.style = true, nil
    scanB.text:SetText(L["Scan (at AH)"])
  end
  scanB.paint()
  -- footer
  if previewRows and #gear.view > 0 then
    statusL:SetText(host.L["已显示缓存装备，正在整理完整列表…"])
    statusR:SetText("")
  elseif #gear.view == 0 and (gear.ts < 0 or preparation) then
    statusL:SetText(host.L["正在准备装备列表…"])
    statusR:SetText("")
  elseif gear.note ~= "" then
    statusL:SetText(WARN .. gear.note .. "|r")
    statusR:SetText("")
  else
    local total, unusable = gear.viewTotal or #gear.results, gear.viewUnusable or gear.unusable
    local remaining = not preparation and todo or 0
    statusL:SetText(string.format(L["|cffffffff%d|r shown of %d upgrades%s%s"], #gear.view, total,
      unusable > 0 and string.format(L["  %s(%d you can't equip yet)|r"], DIM, unusable) or "",
      (remaining > 0 and gear.waiting) and string.format(L["   %swaiting for your equipped gear to load...|r"], WARN)
        or remaining > 0 and string.format(L["   %srating %d more...|r"], WARN, remaining) or ""))
    statusR:SetText("")
  end
  local source = viewSource or ratingSource
  if not previewRows and source and source.timestamp and source.timestamp > 0 and gear.note == "" then
    local age = math.max(0, math.floor((time() - source.timestamp) / 60))
    local format = source.priceSource == "easyauction" and host.L["%s评分：%s   EA 缓存：%d 分钟前|r"]
      or L["%sRatings: %s   Prices: %d min old|r"]
    statusR:SetText(string.format(format, DIM, ratingName(), age))
  end
  local total = gear.total or 0
  if todo > 0 and total > 0 then
    checkBar:SetWidth(math.max(1, (W - 2) * math.min(1, (total - todo) / total)))
    checkBar:Show()
  else
    checkBar:Hide()
  end
end

-- Rate a small batch from the saved snapshot while the full price merge is pending.
-- These rows are only a preview. The normal merge still owns prices and counts.
prepareFirstPage = function(job)
  local snapshot = ns.previewMarket(job.market, job.snapshot)
  if not snapshot or type(snapshot.items) ~= "table" then return end
  if gear.stale or gear.changed then ns.score.reset() end
  if not ns.score.ready() then return true end
  local mode = ratingMode()
  if mode == "pawn" then
    local ok, ready = pcall(pawnPrepare, false)
    if not ok or not ready then return true end
  end
  local visited, rated, candidates, view = 0, 0, {}, {}
  local money, level = GetMoney(), UnitLevel("player") or 60
  local afford = opt("afford", true)
  local minimum, maximum = levelLimits(level)
  for _, raw in pairs(snapshot.items) do
    checkpoint()
    visited = visited + 1
    local v = ns.DecodeStoredRow(raw)
    local id = type(v) == "table" and type(v.link) == "string" and tonumber(v.link:match("item:(%d+)"))
    local required = id and id == v.id and v.lvl
    if id and type(v.min) == "number" and v.min > 0 and (not afford or v.min <= money)
      and (not required or required == 0 or (not minimum or required >= minimum) and (not maximum or required <= maximum))
      and ns.isGear(id) and not ns.neverWear(id) then
      local e = { id = id, itemKey = id == v.id and v.itemKey or nil, link = v.link, price = v.min, count = v.n }
      local c = checkOne(e, mode, true)
      rated = rated + 1
      if c and not c.err and c.pct > 0 then
        candidates[#candidates + 1] = ratedRow(e, c, slotName(c.loc))
      end
      if rated % ROWS == 0 then
        view = buildView(nil, candidates)
        if #view >= ROWS then break end
      end
    end
    if rated >= ROWS * 8 or visited >= ROWS * 32 then break end
  end
  view = buildView(nil, candidates)
  if #view == 0 then return true end
  if not storageMatches(job, true) or ratingMode() ~= mode then return end
  for i = #view, ROWS + 1, -1 do view[i] = nil end
  previewRows, gear.view, viewSource = view, view, nil
  refresh()
end

local function stepFirstPage()
  if #gear.view > 0 or viewSource then firstWork = nil; return false end
  if firstRetryAt and GetTime() < firstRetryAt then return false end
  if not firstWork then
    local job = {}
    rememberStorage(job)
    firstWork = coroutine.create(function() return prepareFirstPage(job) end)
  end
  deadline = debugprofilestop() + PREPARE_MS
  local ok, retry = coroutine.resume(firstWork)
  if not ok then firstWork = nil; error(retry) end
  if coroutine.status(firstWork) == "dead" then
    firstWork, firstRetryAt = nil, retry and GetTime() + 0.25 or math.huge
  end
  return debugprofilestop() >= deadline
end

local function ratingSignature(mode)
  if mode == "pawn" then return end
  local parts = { mode, tostring(UnitLevel("player")), GetLocale() }
  for slot = 1, 18 do
    if slot ~= 4 then
      local link = GetInventoryItemLink("player", slot)
      if not link and GetInventoryItemID and GetInventoryItemID("player", slot) then return end
      parts[#parts + 1] = link or ""
    end
  end
  if mode == "custom" then
    local weights = {}
    for key, value in pairs(ns.char().custom or {}) do weights[#weights + 1] = key .. "=" .. tostring(value) end
    table.sort(weights)
    parts[#parts + 1] = table.concat(weights, ",")
  end
  return table.concat(parts, "\n")
end

local function savedFirstPage()
  local saved = ns.char().gearPreview
  if type(saved) ~= "table" or saved.version ~= 1 or type(saved.rows) ~= "table" or type(saved.rating) ~= "string" then return end
  local market, snapshot = ns.storageState()
  if not snapshot or not snapshot.ts or snapshot.ts ~= saved.ts or snapshot.auctions ~= saved.auctions
    or market ~= saved.market or ratingSignature(ratingMode()) ~= saved.rating then return end
  local items = {}
  for i = 1, math.min(#saved.rows, ROWS) do
    local row = saved.rows[i]
    if type(row) ~= "table" or type(row.link) ~= "string" or type(row.slot) ~= "string"
      or type(row.name) ~= "string" or type(row.price) ~= "number" or type(row.net) ~= "number"
      or type(row.lvl) ~= "number" or type(row.pct) ~= "number" then return end
    items[i] = row
  end
  return #items > 0 and items or nil
end

restoreResults = function(job)
  local cached = packedResults
  if not cached then return false end
  if gear.stale or gear.changed or not storageMatches(cached.storage)
    or ratingSignature(ratingMode()) ~= cached.signature then
    packedResults = nil
    return false
  end
  local results = {}
  for index, encoded in ipairs(cached.rows) do
    checkpoint()
    results[index] = unpackResult(encoded, cached.links[index])
  end
  gear.results, gear.stats = results, cached.stats
  gear.mode, gear.ts, gear.version, gear.priceSource = cached.mode, cached.ts, cached.version, cached.source
  gear.unusable, gear.skipped = cached.unusable, cached.skipped
  job.timestamp, job.priceSource = gear.ts, gear.priceSource
  ratingSource, restored, viewDirty, lastViewSize = job, cached.storage, true, nil
  return true
end

rememberFirstPage = function(persist)
  if not viewSource or #gear.view == 0 or gear.stale or gear.changed or not storageMatches(viewSource) then return end
  local items = {}
  for i = 1, math.min(ROWS, #gear.view) do items[i] = gear.view[i] end
  -- The small page must not keep a replaced market snapshot or auction book alive.
  local storage = setmetatable({}, { __mode = "v" })
  rememberStorage(storage)
  storage.hadSnapshot, storage.hadDeals = storage.snapshot ~= nil, storage.deals ~= nil
  storage.rawRevision = host.Prices and host.Prices.Revision and host.Prices.Revision()
  firstPage = { items = items, storage = storage, mode = gear.mode }
  if persist and storage.snapshot and storage.snapshot.ts then
    local signature = ratingSignature(gear.mode)
    if signature then
      ns.char().gearPreview = { version = 1, market = storage.market, ts = storage.snapshot.ts,
        auctions = storage.snapshot.auctions, rating = signature, rows = items }
      if packing then
        packedResults = { storage = storage, signature = signature, rows = packing.rows, links = packing.links, stats = gear.stats,
          mode = gear.mode, ts = gear.ts, version = gear.version, source = gear.priceSource,
          unusable = gear.unusable, skipped = gear.skipped }
        packing = nil
      end
    end
  end
end

---------------------------------------------------------------- window
placeWindow = function()
  if not frame then return end
  local parent = frame:GetParent()
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  frame:SetScale(math.min(1, parent:GetWidth() / W, parent:GetHeight() / frame:GetHeight()))
end

---------------------------------------------------------------- custom weights editor
local editor
local function fillEditor(w)
  for _, box in ipairs(editor.boxes) do
    local v = w and w[box.key]
    box:SetText(v and string.format("%g", v) or "")
  end
end

local function editBox(parent, w, h)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetSize(w, h)
  tex(e, "BACKGROUND", "input"):SetAllPoints()
  border(e, "line")
  pcall(function() e:SetFontObject(GameFontHighlightSmall) end)
  pcall(function() e:SetFont(STANDARD_TEXT_FONT, 11, "") end)
  pcall(function() e:SetAutoFocus(false); e:SetMaxLetters(7); e:SetJustifyH("RIGHT"); e:SetTextInsets(5, 5, 0, 0) end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEditFocusGained", function(self) borderColor(self, C.accent); pcall(self.HighlightText, self) end)
  e:SetScript("OnEditFocusLost", function(self) borderColor(self, C.line); pcall(self.HighlightText, self, 0, 0) end)
  return e
end

local function saveCustom()
  local w, any = {}, false
  for _, box in ipairs(editor.boxes) do
    local n = tonumber((tostring(box:GetText() or ""):gsub(",", "."):gsub("%s", "")))
    if n and n ~= 0 then w[box.key] = n; any = true end
  end
  if not any then say(L["enter a weight for at least one stat first."]); return end
  local c = ns.char()
  c.custom, c.rating = w, "custom"
  ns.score.reset()
  discardPreview()
  gear.stale = true; requestPreparation(); refresh()
  editor:Hide()
  say(L["custom weights saved and in use."])
end

local function openEditor()
  if not editor then
    local stats = ns.score.STATS
    local perCol = math.ceil(#stats / 2)
    local EW, EH = 540, 30 + 62 + perCol * 24 + 46
    editor = CreateFrame("Frame", "EasyAuctionGearCustomFrame", UIParent)
    if UISpecialFrames then table.insert(UISpecialFrames, "EasyAuctionGearCustomFrame") end
    editor:SetSize(EW, EH); editor:SetPoint("CENTER", 0, 20)
    editor:SetFrameStrata("DIALOG")
    editor:SetMovable(true); editor:EnableMouse(true); editor:SetClampedToScreen(true)
    editor:RegisterForDrag("LeftButton")
    editor:SetScript("OnDragStart", function(self) closeMenu(); self:StartMoving() end)
    editor:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    editor:SetScript("OnHide", closeMenu)
    tex(editor, "BACKGROUND", "bg"):SetAllPoints()
    border(editor, "line")
    local bar = tex(editor, "ARTWORK", "panel")
    bar:SetPoint("TOPLEFT", 1, -1); bar:SetPoint("TOPRIGHT", -1, -1); bar:SetHeight(29)
    local line = tex(editor, "ARTWORK", "accent", 0.55)
    line:SetPoint("TOPLEFT", 1, -30); line:SetPoint("TOPRIGHT", -1, -30); line:SetHeight(1)
    local title = label(editor, 14, C.accent)
    title:SetPoint("TOPLEFT", 12, -8); title:SetText(host.L["装备助手：自定义权重"])
    local close = button(editor, 22, 20, "x")
    close:SetPoint("TOPRIGHT", -5, -5)
    close:SetScript("OnClick", function() editor:Hide() end)

    local hint = label(editor, 11, C.muted)
    hint:SetPoint("TOPLEFT", 14, -40)
    hint:SetText(L["What one point of each stat is worth to you. Leave a box empty to ignore that stat."])
    local copyB = button(editor, 170, 22, L["Start from a preset  v"])
    copyB:SetPoint("TOPLEFT", 12, -60)
    copyB:SetScript("OnClick", function()
      local items = {}
      for _, p in ipairs(ns.score.presets()) do items[#items + 1] = { text = p.name, value = p.key } end
      items[#items + 1] = { text = L["Clear every box"], value = "clear" }
      openMenu(copyB, items, function(key)
        local p = key ~= "clear" and ns.score.find(key)
        fillEditor(p and p.w or nil)
      end)
    end)
    local scale = label(editor, 11, C.muted)
    scale:SetPoint("LEFT", copyB, "RIGHT", 10, 0)
    scale:SetText(L["Only ratios matter: a 2 counts double a 1."])

    editor.boxes = {}
    for i, st in ipairs(stats) do
      local col, rowi = (i > perCol) and 1 or 0, (i - 1) % perCol
      local x, y = 14 + col * 264, -92 - rowi * 24
      local name = label(editor, 12, C.text)
      name:SetPoint("TOPLEFT", x, y - 4); name:SetWidth(176); name:SetText(st[2])
      local box = editBox(editor, 62, 20)
      box:SetPoint("TOPLEFT", x + 180, y)
      box.key = st[1]
      box:SetScript("OnTabPressed", function()
        local nextBox = editor.boxes[i % #stats + 1]
        if nextBox then pcall(nextBox.SetFocus, nextBox) end
      end)
      editor.boxes[i] = box
    end

    local save = button(editor, 130, 24, L["Save and use"], "primary")
    save:SetPoint("BOTTOMRIGHT", -12, 12)
    save:SetScript("OnClick", saveCustom)
    local cancel = button(editor, 90, 24, L["Cancel"])
    cancel:SetPoint("RIGHT", save, "LEFT", -6, 0)
    cancel:SetScript("OnClick", function() editor:Hide() end)
  end
  -- start from your saved custom weights, else from whichever built-in preset fits you now
  local start = ns.score.custom()
  if not start then
    local mode = ratingMode()
    local p = ns.score.find(mode ~= "pawn" and mode or ns.score.default()) or ns.score.find(ns.score.default())
    start = p and p.w
  end
  fillEditor(start)
  editor:Show()
end

local function optionsMenu(owner)
  local items = {
    { text = L["Rate everything again"], value = "rerate" },
    { header = true, text = L["Upgrade ratings"] },
  }
  local mode = ratingMode()
  if hasPawn() then items[#items + 1] = { text = L["Pawn (your own scales)"], value = "rate:pawn", checked = (mode == "pawn") } end
  for _, p in ipairs(ns.score.presets()) do
    items[#items + 1] = { text = p.name, value = "rate:" .. p.key, checked = (mode == p.key) }
  end
  items[#items + 1] = { text = L["Custom weights..."], value = "editCustom", checked = (mode == "custom") }
  openMenu(owner, items, function(v)
    if v == "rerate" then
      ns.score.clearStatsCache()
      ns.char().gearPreview = nil
      firstPage = nil
      discardPreview()
      gear.stale = true; requestPreparation(); refresh()
    elseif v == "editCustom" then
      openEditor()                       -- L["Save and use"] in the editor switches to them
    elseif type(v) == "string" and v:sub(1, 5) == "rate:" then
      ns.char().rating = v:sub(6)
      discardPreview()
      gear.stale = true; requestPreparation(); refresh()
    end
  end)
end

function ns.GetTooltipRow(owner)
  if owner and owner == gear.hover then return owner.data end
end

-- Puts the item tooltip and the game's "Equipped" comparison tooltips beside the window, level
-- with the hovered row, all on one side so none of them covers the list. Measured in screen pixels
-- every frame, so it holds for any UI scale, any tooltip scale and however wide other addons make
-- the tooltips. The side with room for all of them wins; right is preferred.
function placeTips(row)
  local tip = GameTooltip
  if not (tip and frame and tip:IsShown()) then return end
  local function scale(f) return (f.GetEffectiveScale and f:GetEffectiveScale()) or 1 end
  local shops = {}
  for i = 1, 2 do
    local st = _G["ShoppingTooltip" .. i]
    if st and st:IsShown() then shops[#shops + 1] = st end
  end
  local gap = 14 * scale(tip)
  local total = (tip:GetWidth() or 0) * scale(tip) + gap
  for _, st in ipairs(shops) do total = total + (st:GetWidth() or 0) * scale(st) + 2 * scale(st) end
  local fs = scale(frame)
  local room = {
    left = (frame:GetLeft() or 0) * fs,
    right = (UIParent:GetWidth() or 0) * scale(UIParent) - (frame:GetRight() or 0) * fs,
  }
  local side = gear.tipSide
  if not (side and room[side] >= total) then      -- keep the current side while it still fits (no flip-flopping)
    if room.right >= total then side = "right"
    elseif room.left >= total then side = "left"
    else side = (room.right >= room.left) and "right" or "left" end
  end
  gear.tipSide = side
  local from, to, dx = "TOPLEFT", "TOPRIGHT", 1
  if side == "left" then from, to, dx = "TOPRIGHT", "TOPLEFT", -1 end
  tip:ClearAllPoints()
  tip:SetPoint(from, row, to, 14 * dx, 0)
  local prev = tip
  for _, st in ipairs(shops) do                    -- comparison tooltips continue outward, away from the list
    st:ClearAllPoints()
    st:SetPoint(from, prev, to, 2 * dx, 0)
    prev = st
  end
end

local function showPage()
  if firstPage and not gear.stale and not gear.changed
    and storageMatches(firstPage.storage) and firstPage.mode == ratingMode() then
    previewRows = firstPage.items
  else
    firstPage = nil
    previewRows = savedFirstPage()
  end
  requestPreparation()
  refresh()
end

local function hidePage()
  closeMenu()
  rememberFirstPage()
  previewRows, ratingSource, viewSource = nil, nil, nil
  firstWork, firstRetryAt, lastViewSize = nil, nil, nil
  packing, restored = nil, nil
  preparation, viewWork, prepareRequested, viewDirty = nil, nil, false, true
  gear.results, gear.view, gear.queue, gear.retry, gear.cache, gear.stats = {}, {}, {}, {}, {}, {}
  gear.ts, gear.version, gear.priceSource, gear.compare = -1, nil, nil, nil
  gear.pos, gear.total, gear.offset, gear.note = 1, 0, 0, ""
  gear.viewMoney, gear.viewLevel, gear.unusable, gear.skipped = nil, nil, 0, 0
  gear.viewTotal, gear.viewUnusable = nil, nil
  gear.stale, gear.changed, gear.dirtyAt = nil, nil, nil
  gear.hover, pawnWorn = nil, nil
  for _, row in ipairs(rows) do
    row.data, row.playerLevel = nil, nil
    row.name:SetText("")
    row:Hide()
  end
  ns.score.reset()
  ns.score.clearStatsCache()
  if ns.ReleaseCachedPrices then ns.ReleaseCachedPrices() end
  ns.ReleaseStorage()
  if GameTooltip then GameTooltip:Hide() end
  if editor then editor:Hide() end
  if host.GearAssistantPurchase then host.GearAssistantPurchase.Hide() end
end

local function levelSelection()
  local minimum, maximum = EasyAuctionGearDB.minLevel, EasyAuctionGearDB.maxLevel
  if minimum and maximum then return string.format("%d–%d", minimum, maximum) end
  if minimum then return "≥" .. minimum end
  if maximum then return "≤" .. maximum end
  return opt("myLevel", true)
end

local function saveLevelFilter(myLevel, minimum, maximum)
  EasyAuctionGearDB.myLevel = myLevel
  EasyAuctionGearDB.minLevel, EasyAuctionGearDB.maxLevel = minimum, maximum
  refilter()
end

local function readLevel(box)
  local text = box:GetText():match("^%s*(.-)%s*$")
  if text == "" then return nil, true end
  local value = text:match("^%d+$") and tonumber(text)
  return value, value and value <= 999
end

local function levelFields(parent)
  local footer = parent.levelFields
  if not footer then
    footer = CreateFrame("Frame", nil, parent)
    footer:SetSize(254, 90)
    Widgets.Text(footer, L["Min. level"], 8, -5, 11, C.muted)
    Widgets.Text(footer, L["Max. level"], 129, -5, 11, C.muted)
    footer.minimum = Widgets.Edit(footer, 8, -22, 112, "")
    footer.maximum = Widgets.Edit(footer, 129, -22, 112, "")
    footer.message = Widgets.Text(footer, "", 8, -73, 10, C.danger, 238)
    local function apply()
      local minimum, validMin = readLevel(footer.minimum)
      local maximum, validMax = readLevel(footer.maximum)
      if not validMin or not validMax then
        footer.message:SetText(L["Enter whole levels from 0 to 999."])
      elseif minimum and maximum and minimum > maximum then
        footer.message:SetText(L["Minimum level cannot exceed maximum."])
      else
        local control = parent.owner
        closeMenu()
        saveLevelFilter(false, minimum, maximum)
        control.update()
      end
    end
    Widgets.Text(footer, L["Leave blank for no limit"], 8, -57, 10, C.muted)
    Widgets.Button(footer, L["Apply"], 163, -51, 78, apply, true, 20)
    for _, box in ipairs({ footer.minimum, footer.maximum }) do
      box:SetMaxLetters(12)
      box:SetScript("OnEnterPressed", apply)
      box:SetScript("OnEscapePressed", closeMenu)
    end
    footer:SetScript("OnHide", function()
      footer.minimum:ClearFocus(); footer.maximum:ClearFocus()
    end)
    parent.levelFields = footer
  end
  footer.minimum:SetText(tostring(EasyAuctionGearDB.minLevel or ""))
  footer.maximum:SetText(tostring(EasyAuctionGearDB.maxLevel or ""))
  footer.message:SetText("")
  return footer
end

local function createFilters()
  local x = 8
  local function add(width, prefix, choices, get, set, multiple, extra, footer)
    local d = dropdown(frame, width, prefix, choices, get, function(v)
      set(v); refilter()
    end, multiple, footer)
    d:SetPoint("TOPLEFT", extra or x, extra and -37 - EXTRA_FILTER_H or -37)
    if not extra then x = x + width + 4 end
    toolbar[#toolbar + 1] = d
    return d
  end
  add(106, L["Sort"], function() return {
      { "net", L["Net cost"], L["Lowest net cost (buyout minus vendor value)"] },
      { "pct", L["Upgrade"], L["Biggest upgrade"] },
      { "value", L["Per gold"], L["Most upgrade per gold of net cost"] } } end,
    function() return gear.sort end, function(v) gear.sort = v end)
  local slotX = x
  add(112, L["Slot"], slotChoices,
    function() return gear.slotFilter or "all" end,
    function(v) gear.slotFilter = (v ~= "all") and v or nil; gear.weaponType = nil end)
  add(110, L["Level"], function() return {
      { true, L["Up to "] .. (UnitLevel("player") or L["mine"]), L["Only gear I can wear at my level"] },
      { false, L["Any"], L["Any level (plan ahead)"] } } end,
    levelSelection, function(v)
      EasyAuctionGearDB.myLevel = v
      EasyAuctionGearDB.minLevel, EasyAuctionGearDB.maxLevel = nil, nil
    end, nil, nil, levelFields)
  add(99, L["Price"], function() return {
      { true, L["Affordable"], L["Only what I can afford right now"] },
      { false, L["Any"], L["Any price"] } } end,
    function() return opt("afford", true) end, function(v) EasyAuctionGearDB.afford = v end)
  add(107, L["Show"], function() return {
      { false, L["Usable now"], L["Only gear I can equip now"] },
      { true, L["Everything"], L["Also gear I can't equip yet (shows why)"] } } end,
    function() return opt("showUnusable", false) end, function(v) EasyAuctionGearDB.showUnusable = v end)
  add(108, L["Quality"], qualityChoices, qualitySummary, toggleQuality, true)
  add(118, L["Attributes"], attributeChoices, attributeSummary, toggleAttribute, true)
  weaponFilter = add(180, L["Weapon type"], weaponChoices,
    function() return gear.weaponType or "all" end,
    function(v) gear.weaponType = (v ~= "all") and v or nil end, nil, slotX)
  weaponFilter:Hide()
end

local function create(parent)
  frame = CreateFrame("Frame", "EasyAuctionGearPage", parent, "BackdropTemplate")
  frame:SetWidth(W)
  frame:EnableMouse(true)
  frame:SetScript("OnShow", showPage)
  frame:SetScript("OnHide", hidePage)

  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", scrollWheel)
  frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  Widgets.ThemeBackdrop(frame, "bg", "line")

  -- title bar
  local bar = tex(frame, "ARTWORK", "panel")
  bar:SetPoint("TOPLEFT", 1, -1); bar:SetPoint("TOPRIGHT", -1, -1); bar:SetHeight(29)
  local line = tex(frame, "ARTWORK", "accent", 0.55)
  line:SetPoint("TOPLEFT", 1, -30); line:SetPoint("TOPRIGHT", -1, -30); line:SetHeight(1)
  local title = label(frame, 14, C.accent)
  title:SetPoint("TOPLEFT", 54, -8); title:SetText(host.L["装备助手"])
  local sub = label(frame, 11, C.muted)
  sub:SetPoint("LEFT", title, "RIGHT", 10, -1); sub:SetText(L["gear upgrades on the auction house, by real cost"])
  local optB = button(frame, 74, 20, L["Options"])
  optB:SetPoint("TOPRIGHT", -8, -5)

  optB:SetScript("OnClick", function() optionsMenu(optB) end)

  scanB = button(frame, 110, 20, L["Scan now"], "primary")
  scanB:SetPoint("RIGHT", optB, "LEFT", -8, 0)
  scanB:SetScript("OnClick", function() if not scanB.off then ns.startScan() end end)
  createFilters()

  -- column headers
  local COLS = { { "name", 26, 212, "LEFT", L["Item"] }, { "slot", 244, 70, "LEFT", L["Slot"] },
    { "level", 320, 54, "CENTER", L["Req. level"] }, { "attrs", 380, 144, "LEFT", L["Attributes"] },
    { "up", 530, 70, "RIGHT", L["Upgrade"] }, { "buy", 606, 84, "RIGHT", L["Buyout"] }, { "net", 696, 74, "RIGHT", L["Net cost"] } }
  local head = CreateFrame("Frame", nil, frame)
  columnHeader = head
  head:SetSize(W - 28, 20)
  local hline = tex(head, "ARTWORK", "line")
  hline:SetPoint("BOTTOMLEFT"); hline:SetPoint("BOTTOMRIGHT"); hline:SetHeight(1)
  for _, c in ipairs(COLS) do
    local fs = label(head, 11, C.muted, c[4])
    fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3]); fs:SetText(c[5])
  end

  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(W - 28, ROW_H)
    if i % 2 == 0 then tex(row, "BACKGROUND", "stripe", 0.025):SetAllPoints() end
    tex(row, "HIGHLIGHT", "accent", 0.10):SetAllPoints()
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", scrollWheel)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 4, 0)
    pcall(function() row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end)
    for _, c in ipairs(COLS) do
      local fs = label(row, 12, C.text, c[4])
      fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3])
      row[c[1]] = fs
    end
    row:SetScript("OnClick", function(self)
      local r = self.data
      if type(r) ~= "table" then return end
      if IsShiftKeyDown and IsShiftKeyDown() then
        local done = pcall(function() return ChatFrameUtil.InsertLink(r.link) end)
        if not done then pcall(function() ChatEdit_InsertLink(r.link) end) end
      else
        searchAH(r)
      end
    end)
    row:SetScript("OnEnter", function(self)
      if type(self.data) == "table" and GameTooltip then
        pcall(function()
          GameTooltip:SetOwner(self, "ANCHOR_NONE")
          GameTooltip:ClearAllPoints()
          GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 14, 0)
          gear.hover, gear.tipSide = self, nil
          GameTooltip:SetHyperlink(self.data.link)
          GameTooltip:Show()
          placeTips(self)
        end)
      end
    end)
    row:SetScript("OnLeave", function() gear.hover = nil; if GameTooltip then GameTooltip:Hide() end end)
    rows[i] = row
  end
  scrollbar = createScrollbar(frame)
  layoutList(false)

  -- footer
  local fline = tex(frame, "ARTWORK", "line")
  fline:SetPoint("BOTTOMLEFT", 1, 25); fline:SetPoint("BOTTOMRIGHT", -1, 25); fline:SetHeight(1)
  checkBar = tex(frame, "OVERLAY", "accent", 0.9)
  checkBar:SetPoint("BOTTOMLEFT", 1, 25); checkBar:SetHeight(2); checkBar:Hide()
  statusL = label(frame, 11, C.text, "LEFT")
  statusL:SetPoint("BOTTOMLEFT", 10, 8); statusL:SetWidth(W * 0.55 - 16)
  statusR = label(frame, 11, C.muted, "RIGHT")
  statusR:SetPoint("BOTTOMRIGHT", -10, 8); statusR:SetWidth(W * 0.45 - 16)

  local acc = 0
  frame:SetScript("OnUpdate", function(_, elapsed)
    if gear.hover then pcall(placeTips, gear.hover) end
    if not stepFirstPage() and not stepPreparation() then
      if viewWork then
        deadline = debugprofilestop() + PREPARE_MS
        local ok, view = coroutine.resume(viewWork)
        if not ok then viewWork = nil; error(view) end
        if coroutine.status(viewWork) == "dead" then
          publishView(view)
          viewWork = nil
          paintRows()
        end
      else
        checkStep()
      end
    end
    acc = acc + elapsed
    if acc >= (#gear.view == 0 and 0.1 or 0.5) then
      acc = 0
      if gear.dirtyAt and GetTime() > gear.dirtyAt then gear.dirtyAt = nil; requestPreparation() end
      -- External prices can be updated by other tabs or by live searches.
      if not preparation then requestPreparation() end
      refresh()
    end
  end)
  frame:Hide()
end

function ns.Create(parent)
  if not frame then create(parent) end
  placeWindow()
  return frame
end

function ns.Refresh()
  if not frame or not frame:IsShown() then return end
  requestPreparation()
  if gear.ts < 0 then
    for _, d in ipairs(toolbar) do d.update() end
    refresh()
  end
end

function ns.Layout() placeWindow() end
local function showWindow() host.UI.Open("gear") end
local function toggleWindow() showWindow() end

---------------------------------------------------------------- scan overlay on the auction house
-- While a scan runs, cover the auction house so nothing is clicked mid-scan, and show progress.
local shield
local function updateShield()
  local ah = ns.ahFrame()
  if not ns.scan or ns.scan.quiet or not ah or not ah:IsShown() then      -- a background read doesn't cover the auction house
    if shield then shield:Hide() end
    return
  end
  if not shield then
    shield = CreateFrame("Frame", nil, ah)
    shield:SetPoint("TOPLEFT", ah, "TOPLEFT", 6, -26)        -- leave the title bar and close button free
    shield:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -6, 6)
    shield:SetFrameStrata("DIALOG")
    pcall(function() shield:SetFrameLevel(ah:GetFrameLevel() + 30) end)
    shield:EnableMouse(true)
    shield:EnableMouseWheel(true)
    shield:SetScript("OnMouseWheel", function() end)
    tex(shield, "BACKGROUND", "bg", 0.86):SetAllPoints()
    shield.title = label(shield, 18, C.accent, "CENTER")
    shield.title:SetPoint("CENTER", 0, 44); shield.title:SetText(host.L["装备助手正在扫描拍卖行"])
    shield.sub = label(shield, 12, C.text, "CENTER")
    shield.sub:SetPoint("CENTER", 0, 16)
    shield.track = CreateFrame("Frame", nil, shield)
    shield.track:SetSize(360, 10); shield.track:SetPoint("CENTER", 0, -10)
    tex(shield.track, "BACKGROUND", "input"):SetAllPoints()
    border(shield.track, "line")
    shield.fill = tex(shield.track, "ARTWORK", "accent")
    shield.fill:SetPoint("TOPLEFT", 1, -1); shield.fill:SetPoint("BOTTOMLEFT", 1, 1); shield.fill:SetWidth(1)
    shield.note = label(shield, 11, C.muted, "CENTER")
    shield.note:SetPoint("CENTER", 0, -34)
    shield.note:SetText(L["The auction house is locked for a few seconds so the scan isn't interrupted."])
    shield.cancel = button(shield, 120, 24, L["Cancel scan"])
    shield.cancel:SetPoint("CENTER", 0, -68)
    shield.cancel:SetScript("OnClick", function() ns.cancelScan() end)
  end
  local sc, p = ns.scan, ns.scanProgress()
  if not p then
    local secs = math.floor(GetTime() - (sc.clock or GetTime()))
    if sc.state == "queued" then
      shield.sub:SetText(L["Waiting for another auction house request to finish..."])
    else
      shield.sub:SetText(string.format(L["Waiting for the auction house to send its listings... %d s (it can take a minute)"], secs))
    end
    shield.fill:SetWidth(1)
  else
    if sc.state == "reading" then
      shield.sub:SetText(string.format(L["Reading auctions: %d of %d"], sc.index, sc.total))
    else
      shield.sub:SetText(string.format(L["Finishing up: %d listings still loading"], ns.scanLeft()))
    end
    shield.fill:SetWidth(math.max(1, 358 * p))
  end
  shield:Show()
end

ns.on("ah", function(shown)
  if not shown then
    closeMenu()
    if shield then shield:Hide() end
    if host.GearAssistantPurchase then host.GearAssistantPurchase.Hide() end
  end
  refresh()
end)

ns.on("scan", function() updateShield(); refresh() end)
ns.on("scanTick", updateShield)
ns.on("prices", function()
  firstWork, firstRetryAt = nil, nil
  requestPreparation()
end)
-- An item is only ever compared with what you wear in its own slot (both rings, both trinkets, and
-- everything held in the hands count as one group each). So when one slot changes, only the gear
-- that goes in that slot is rated again; every other rating is still right.
local HANDS = { "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPON", "INVTYPE_WEAPONOFFHAND", "INVTYPE_HOLDABLE", "INVTYPE_SHIELD" }
local SLOT_LOCS = {
  [1] = { "INVTYPE_HEAD" }, [2] = { "INVTYPE_NECK" }, [3] = { "INVTYPE_SHOULDER" }, [5] = { "INVTYPE_CHEST", "INVTYPE_ROBE" },
  [6] = { "INVTYPE_WAIST" }, [7] = { "INVTYPE_LEGS" }, [8] = { "INVTYPE_FEET" }, [9] = { "INVTYPE_WRIST" }, [10] = { "INVTYPE_HAND" },
  [11] = { "INVTYPE_FINGER" }, [12] = { "INVTYPE_FINGER" }, [13] = { "INVTYPE_TRINKET" }, [14] = { "INVTYPE_TRINKET" },
  [15] = { "INVTYPE_CLOAK" }, [16] = HANDS, [17] = HANDS,
  [18] = { "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC" },
}
ns.on("equipment", function(slot)
  if slot == nil then
    gear.stale = true                              -- level up: rate everything again
  elseif SLOT_LOCS[slot] then
    gear.changed = gear.changed or {}
    for _, loc in ipairs(SLOT_LOCS[slot]) do gear.changed[loc] = true end
  else
    return                                         -- shirt or tabard: nothing to re-rate
  end
  firstPage = nil
  packedResults = nil
  discardPreview()
  gear.dirtyAt = GetTime() + 2                     -- shortly after, so a whole outfit swap is handled in one go
end)



---------------------------------------------------------------- commands
ns.Command = function(msg)
  msg = (msg or ""):lower()
  if msg == "scan" then
    ns.startScan()
  elseif msg == "reset" then
    EasyAuctionGearDB.pos = nil
    if frame then placeWindow() end
    say(L["window position reset."])
  elseif msg == "debug" then
    say(L["ratings: "] .. ratingName() .. L[". By slot (checked / upgrade / upgrade but can't equip / errors):"])
    local names = {}
    for sn in pairs(gear.stats) do names[#names + 1] = sn end
    table.sort(names)
    for _, sn in ipairs(names) do
      local st = gear.stats[sn]
      print(string.format("   %s: %d / %d / %d / %d", sn, st.checked, st.upgrade, st.unusable, st.errors))
    end
    print(string.format(L["   still to rate: %d.   Left out (armour your class can never wear): %d"], todoCount(), gear.skipped or 0))
    print(L["   last scan: "] .. tostring(ns.lastScanNote))
    local pts, names = ns.score.talentPoints()
    local parts = {}
    for i, n in ipairs(pts or {}) do parts[i] = string.format("%s %d", names and names[i] or (L["tree "] .. i), n) end
    print(string.format(L["   talent points read: %s.   Preset picked from them: %s"], pts and table.concat(parts, " / ") or L["none"],
      (ns.score.find(ns.score.pickDefault()) or {}).name or "?"))
  elseif msg == "pawn" then
    if not hasPawn() then say(L["Pawn isn't installed."]); return end
    say(L["the first rows of the list, next to Pawn's own verdict on each:"])
    for i = 1, math.min(6, #gear.view) do
      local r = gear.view[i]
      local parts = {}
      pcall(function()
        for _, u in pairs(PawnIsItemAnUpgrade(PawnGetItemData(r.link)) or {}) do
          parts[#parts + 1] = string.format("%s %s", tostring(u.LocalizedScaleName or u.ScaleName),
            u.PercentUpgrade >= 100 and L["nothing to compare with"] or string.format("+%.1f%%", u.PercentUpgrade * 100))
        end
      end)
      print(string.format(L["   %s (%s): listed %s. Pawn: %s"], r.link, r.slot,
        r.pct >= 50 and L["empty slot"] or r.pct == ns.score.ZERO_WORN and L["worn scores 0"] or string.format("+%.1f%%", r.pct * 100),
        #parts > 0 and table.concat(parts, "; ") or L["not an upgrade"]))
    end
    if pawnWorn then print(L["   Pawn scales in use: "] .. (#pawnWorn.scales > 0 and table.concat(pawnWorn.scales, ", ") or L["none"])) end
  elseif msg == "worn" then
    local mode = ratingMode()
    if mode == "pawn" then mode = ns.score.default() end
    local p = ns.score.find(mode)
    say(string.format(L["what you are wearing scores, under %s:"], p and p.name or mode))
    for slot = 1, 18 do
      if slot ~= 4 then
        local link, value = ns.score.worn(mode, slot)
        if link then
          print(string.format("   %s  %.1f%s", link, value, value <= 0 and L["   |cffffcf4d(none of its stats count for this preset)|r"] or ""))
        end
      end
    end
  elseif msg == "custom" then
    openEditor()
  elseif msg == "compare" then
    if not frame or not frame:IsShown() then showWindow(false) end
    compareStart()
  else
    toggleWindow()
  end
end

ns.test = { gear = gear, checkStart = function() preparation, prepareRequested = nil, false; checkStart(ns.stored()) end, openEditor = openEditor, saveCustom = saveCustom, editor = function() return editor end, todo = todoCount, showWindow = showWindow, buildView = function() gear.view, viewSource = buildView(), nil; return gear.view end, ratingMode = ratingMode, pawnWorn = function() return pawnWorn end }
