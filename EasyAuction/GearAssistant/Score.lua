-- Integrated from AuctionScout by ecoecoeco; original scoring and cache algorithms preserved.
-- AuctionScout built-in upgrade ratings, used when Pawn isn't installed (or when you choose them).
-- An item's score is the sum of its stats times a weight per stat. "Upgrade %" compares that
-- score with what you have equipped in the same slot. There is a preset per talent tree, plus
-- your own Custom weights. AuctionScout uses Pawn's scales instead when Pawn is installed.
local ADDON, addonNS = ...
local ns = addonNS.GearAssistant
local L = ns.L
local score = {}
ns.score = score

local GetStats = (C_Item and C_Item.GetItemStats) or GetItemStats

-- weights: primary stats per point, armor per point, dps per weapon damage-per-second,
-- hit/crit/dodge/parry/block per 1%, def per skill point, mp5/hp5 per point.
-- "sp" is spell damage that works for every school; fire/frost/arcane/shadow/nature/holy are the
-- school-only kind ("+10 Frost Spell Damage"). tab = the talent tree the preset belongs to.
-- The weights are leveling estimates, not simulated; Custom weights (Options) lets you set your own.
local PRESETS = {
  WARRIOR = {
    { key = "warrior_arms", tab = 1, first = true, name = "Warrior: Arms", w = { str = 1, agi = 0.55, sta = 0.45, ap = 0.45, hit = 9, crit = 11, dps = 4.5, armor = 0.005, rdps = 0.05 } },
    { key = "warrior_fury", tab = 2, name = "Warrior: Fury", w = { str = 1, agi = 0.6, sta = 0.4, ap = 0.45, hit = 10, crit = 12, dps = 4, armor = 0.005, rdps = 0.05 } },
    { key = "warrior_tank", tab = 3, name = "Warrior: Protection", w = { sta = 1, str = 0.55, agi = 0.5, armor = 0.03, def = 1.1,
      dodge = 10, parry = 10, block = 5, blockvalue = 0.15, ap = 0.2, hit = 7, crit = 4, dps = 2, rdps = 0.05 } },
  },
  PALADIN = {
    { key = "paladin_holy", tab = 1, name = "Paladin: Holy", w = { int = 1, heal = 0.8, sp = 0.4, holy = 0.2, spi = 0.3, sta = 0.4, mp5 = 2, spellcrit = 9, armor = 0.003 } },
    { key = "paladin_tank", tab = 2, name = "Paladin: Protection", w = { sta = 1, str = 0.5, agi = 0.4, int = 0.3, armor = 0.03, def = 1.1, dodge = 10, parry = 10,
      block = 5, blockvalue = 0.15, sp = 0.3, holy = 0.3, hit = 6, dps = 1.5 } },
    { key = "paladin_ret", tab = 3, first = true, name = "Paladin: Retribution", w = { str = 1, agi = 0.5, sta = 0.5, int = 0.3, ap = 0.45, sp = 0.3, holy = 0.3, hit = 9, crit = 11, dps = 3.5, armor = 0.005 } },
  },
  HUNTER = {
    { key = "hunter_bm", tab = 1, first = true, name = "Hunter: Beast Mastery", w = { agi = 1, sta = 0.45, int = 0.2, ap = 0.45, rap = 0.45, hit = 10, crit = 11, rdps = 4, dps = 0.4, armor = 0.005 } },
    { key = "hunter_mm", tab = 2, name = "Hunter: Marksmanship", w = { agi = 1, sta = 0.4, int = 0.25, ap = 0.45, rap = 0.5, hit = 11, crit = 12, rdps = 4.5, dps = 0.3, armor = 0.005 } },
    { key = "hunter_sv", tab = 3, name = "Hunter: Survival", w = { agi = 1.1, sta = 0.5, int = 0.2, ap = 0.4, rap = 0.4, hit = 11, crit = 12, rdps = 3.5, dps = 0.6, armor = 0.005 } },
  },
  ROGUE = {
    { key = "rogue_assassination", tab = 1, name = "Rogue: Assassination", w = { agi = 1, str = 0.5, sta = 0.4, ap = 0.45, hit = 10, crit = 13, dps = 4, armor = 0.005, rdps = 0.05 } },
    { key = "rogue_combat", tab = 2, first = true, name = "Rogue: Combat", w = { agi = 1, str = 0.55, sta = 0.4, ap = 0.45, hit = 12, crit = 11, dps = 4.5, armor = 0.005, rdps = 0.05 } },
    { key = "rogue_subtlety", tab = 3, name = "Rogue: Subtlety", w = { agi = 1.05, str = 0.5, sta = 0.45, ap = 0.45, hit = 10, crit = 12, dps = 3.5, armor = 0.005, rdps = 0.05 } },
  },
  PRIEST = {
    { key = "priest_disc", tab = 1, name = "Priest: Discipline", w = { heal = 1, sp = 0.2, int = 0.8, spi = 0.5, sta = 0.35, mp5 = 2.5, spellcrit = 5, armor = 0.003 } },
    { key = "priest_holy", tab = 2, name = "Priest: Holy", w = { heal = 1, sp = 0.15, holy = 0.15, int = 0.65, spi = 0.7, sta = 0.3, mp5 = 2.5, spellcrit = 5, armor = 0.003 } },
    { key = "priest_shadow", tab = 3, first = true, name = "Priest: Shadow", w = { sp = 1, shadow = 1, int = 0.5, spi = 0.4, sta = 0.4, spellcrit = 6, spellhit = 12, armor = 0.003 } },
  },
  SHAMAN = {
    { key = "shaman_ele", tab = 1, name = "Shaman: Elemental", w = { sp = 1, nature = 1, fire = 0.3, int = 0.6, sta = 0.4, spi = 0.15, mp5 = 2, spellcrit = 9, spellhit = 10, armor = 0.003 } },
    { key = "shaman_enh", tab = 2, first = true, name = "Shaman: Enhancement", w = { str = 1, agi = 0.6, sta = 0.5, int = 0.3, ap = 0.45, hit = 9, crit = 11, dps = 3.5, armor = 0.005 } },
    { key = "shaman_resto", tab = 3, name = "Shaman: Restoration", w = { heal = 1, sp = 0.15, int = 0.7, sta = 0.4, spi = 0.3, mp5 = 2.5, spellcrit = 6, armor = 0.003 } },
  },
  MAGE = {
    { key = "mage_arcane", tab = 1, name = "Mage: Arcane", w = { sp = 1, arcane = 1, int = 0.7, sta = 0.35, spi = 0.25, mp5 = 1.5, spellcrit = 9, spellhit = 12, armor = 0.003 } },
    { key = "mage_fire", tab = 2, name = "Mage: Fire", w = { sp = 1, fire = 1, int = 0.55, sta = 0.4, spi = 0.2, mp5 = 1.5, spellcrit = 11, spellhit = 12, armor = 0.003 } },
    { key = "mage_frost", tab = 3, first = true, name = "Mage: Frost", w = { sp = 1, frost = 1, int = 0.6, sta = 0.45, spi = 0.2, mp5 = 1.5, spellcrit = 8, spellhit = 12, armor = 0.003 } },
  },
  WARLOCK = {
    { key = "warlock_affliction", tab = 1, first = true, name = "Warlock: Affliction", w = { sp = 1, shadow = 1, sta = 0.6, int = 0.4, spi = 0.15, spellcrit = 4, spellhit = 12, armor = 0.003 } },
    { key = "warlock_demonology", tab = 2, name = "Warlock: Demonology", w = { sp = 1, shadow = 0.9, fire = 0.5, sta = 0.75, int = 0.45, spi = 0.1, spellcrit = 6, spellhit = 12, armor = 0.003 } },
    { key = "warlock_destruction", tab = 3, name = "Warlock: Destruction", w = { sp = 1, shadow = 0.8, fire = 0.8, sta = 0.55, int = 0.4, spi = 0.1, spellcrit = 10, spellhit = 12, armor = 0.003 } },
  },
  DRUID = {
    { key = "druid_balance", tab = 1, name = "Druid: Balance", w = { sp = 1, nature = 0.7, arcane = 0.7, int = 0.6, sta = 0.4, spi = 0.3, mp5 = 1.5, spellcrit = 9, spellhit = 10, armor = 0.003 } },
    { key = "druid_cat", tab = 2, first = true, name = "Druid: Feral (cat)", w = { str = 1, agi = 0.9, sta = 0.5, int = 0.2, ap = 0.45, hit = 9, crit = 11, armor = 0.005 } },
    { key = "druid_bear", tab = 2, name = "Druid: Feral (bear tank)", w = { sta = 1, agi = 0.6, str = 0.5, armor = 0.04, def = 1, dodge = 10, ap = 0.2, hit = 6 } },
    { key = "druid_resto", tab = 3, name = "Druid: Restoration", w = { heal = 1, sp = 0.15, int = 0.7, spi = 0.5, sta = 0.4, mp5 = 2.5, armor = 0.003 } },
  },
}

for _, presets in pairs(PRESETS) do
  for _, preset in ipairs(presets) do
    preset.treeWord = (preset.name:match(": (%a+)") or ""):lower()
    preset.name = L[preset.name]
  end
end

-- every stat a weight can be given for, in the order the Custom weights editor shows them
score.STATS = {
  { "str", L["Strength"] }, { "agi", L["Agility"] }, { "sta", L["Stamina"] }, { "int", L["Intellect"] }, { "spi", L["Spirit"] },
  { "armor", L["Armor"] }, { "dps", L["Melee weapon DPS"] }, { "rdps", L["Ranged weapon DPS"] },
  { "ap", L["Attack power"] }, { "rap", L["Ranged attack power"] }, { "hit", L["Hit %"] }, { "crit", L["Crit %"] },
  { "def", L["Defense"] }, { "dodge", L["Dodge %"] }, { "parry", L["Parry %"] }, { "block", L["Block %"] }, { "blockvalue", L["Block value"] },
  { "sp", L["Spell damage (all schools)"] }, { "heal", L["Healing"] },
  { "fire", L["Fire damage"] }, { "frost", L["Frost damage"] }, { "arcane", L["Arcane damage"] },
  { "shadow", L["Shadow damage"] }, { "nature", L["Nature damage"] }, { "holy", L["Holy damage"] },
  { "spellhit", L["Spell hit %"] }, { "spellcrit", L["Spell crit %"] }, { "mp5", L["Mana per 5 sec"] }, { "hp5", L["Health per 5 sec"] },
}

-- Bump this schema whenever tooltip parsing/stat semantics change.
local STATS_CACHE_VERSION, STATS_CACHE_TTL, STATS_CACHE_LIMIT = 2, 86400, 20000
local cacheHits, cacheMisses, itemStatsCache, activeContext = 0, 0, nil, nil
local function cacheContext()
  if not (GetBuildInfo and GetLocale and UnitLevel and UnitClass and GetRealmName and time) then return nil end
  local version, build, date, interface = GetBuildInfo()
  local _, class = UnitClass("player")
  local level = UnitLevel("player")
  local locale, realm = GetLocale(), GetRealmName()
  if type(version) ~= "string" or version == "" or type(build) ~= "string" or build == ""
    or type(date) ~= "string" or date == "" or type(interface) ~= "number" or interface <= 0
    or type(class) ~= "string" or class == "" or type(level) ~= "number" or level <= 0
    or type(locale) ~= "string" or locale == "" or type(realm) ~= "string" or realm == "" then return nil end
  return table.concat({ version, build, date, tostring(interface), locale, class, tostring(level), realm }, "|")
end
local function statsCache()
  activeContext = activeContext or cacheContext()
  if not activeContext then return nil end
  local context = activeContext
  local cache = itemStatsCache
  if type(cache) ~= "table" or cache.version ~= STATS_CACHE_VERSION or cache.context ~= context
    or type(cache.entries) ~= "table" or type(cache.count) ~= "number" then
    cache = { version = STATS_CACHE_VERSION, context = context, entries = {}, count = 0 }
    itemStatsCache = cache
  end
  return cache
end
local function statsKey(link)
  if type(link) ~= "string" or link:find("%[%]") then return nil end
  return link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)$")
end
local function copyStats(stats)
  if type(stats) ~= "table" then return nil end
  local out = {}
  for key, value in pairs(stats) do
    if type(key) ~= "string" or type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return nil end
    out[key] = value
  end
  return out
end
function score.cachedStats(link)
  local cache, key = statsCache(), statsKey(link)
  local entry = cache and key and cache.entries[key]
  if type(entry) == "table" and type(entry.at) == "number" and time() >= entry.at
    and time() - entry.at < STATS_CACHE_TTL then
    local stats = copyStats(entry.stats)
    if stats then cacheHits = cacheHits + 1; return stats end
  end
  if entry then cache.entries[key] = nil; cache.count = math.max(0, cache.count - 1) end
  cacheMisses = cacheMisses + 1
end
function score.storeStats(link, stats)
  local cache, key, copy = statsCache(), statsKey(link), copyStats(stats)
  if not cache or not key or not copy then return false end
  if not cache.entries[key] then
    if cache.count >= STATS_CACHE_LIMIT and (not cache.pruneAt or time() >= cache.pruneAt) then
      local now = time()
      cache.pruneAt = now + 300
      for oldKey, entry in pairs(cache.entries) do
        if type(entry) ~= "table" or type(entry.at) ~= "number" or entry.at > now or now - entry.at >= STATS_CACHE_TTL then
          cache.entries[oldKey] = nil
          cache.count = math.max(0, cache.count - 1)
        end
      end
    end
    if cache.count >= STATS_CACHE_LIMIT then return false end
    cache.count = cache.count + 1
  end
  cache.entries[key] = { stats = copy, at = time() }
  return true
end
function score.clearStatsCache()
  itemStatsCache, activeContext = nil, nil
  cacheHits, cacheMisses = 0, 0
end
function score.cacheInfo()
  local cache = statsCache()
  return { hits = cacheHits, misses = cacheMisses, count = cache and cache.count or 0 }
end

local function playerClass() local _, c = UnitClass("player"); return c end

function score.presets() return PRESETS[playerClass()] or PRESETS.WARRIOR end
function score.custom()
  local c = ns.char()
  return (type(c.custom) == "table" and next(c.custom)) and c.custom or nil
end
function score.find(key)
  if key == "custom" then
    local w = score.custom()
    return w and { key = "custom", name = L["Custom weights"], w = w } or nil
  end
  for _, p in ipairs(score.presets()) do if p.key == key then return p end end
end

-- WoW Forever runs talents on the trait system: each talent tree is a "group" of one trait tree,
-- and the points spent in it are that group's spent currency. Returns points and tree names in
-- the order the talent window shows them, or nil on clients without this system.
local function traitPoints()
  local out, names
  pcall(function()
    local configID = C_ClassTalents.GetActiveConfigID()
    local treeID = C_Traits.GetConfigInfo(configID).treeIDs[1]
    local groups = {}
    for _, g in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID)) do groups[#groups + 1] = g end
    table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
    local ids = {}
    for n, g in ipairs(groups) do ids[n] = g.groupID end
    local spent = {}
    for _, e in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or {}) do   -- trees with nothing spent are left out
      local total = 0
      for _, c in ipairs(e.currencyInfos or {}) do total = total + (c.spent or 0) end
      spent[e.traitNodeGroupID] = total
    end
    out, names = {}, {}
    for n, g in ipairs(groups) do out[n] = spent[g.groupID] or 0; names[n] = g.displayName end
  end)
  return out, names
end

-- Talent points spent in each tree (and the trees' names when known), or nil if nothing is spent
-- or this client doesn't say.
local function talentPoints()
  local out, names = traitPoints()
  if out then
    for _, n in ipairs(out) do if n > 0 then return out, names end end
  end
  out = {}
  local any = false
  for i = 1, 3 do
    local pts
    -- other current clients: specId, name, description, icon, role, primaryStat, pointsSpent
    pcall(function() pts = select(7, C_SpecializationInfo.GetSpecializationInfo(i)) end)
    if type(pts) ~= "number" then
      -- older clients: name, icon, points; or id, name, description, icon, points
      pcall(function()
        local r = { GetTalentTabInfo(i) }
        pts = (type(r[1]) == "number" and type(r[2]) == "string") and r[5] or r[3]
      end)
    end
    if type(pts) == "number" then out[i] = pts; if pts > 0 then any = true end end
  end
  return any and out or nil
end
score.talentPoints = talentPoints

-- A sensible starting preset: the tree you have most talent points in; a tank preset if you are
-- holding a shield and that is one of your options; otherwise the usual leveling spec.
local defaultKey, defaultAt
function score.default()
  local now = GetTime and GetTime() or 0
  if defaultKey and defaultAt and now - defaultAt < 5 and score.find(defaultKey) then return defaultKey end
  defaultKey, defaultAt = score.pickDefault(), now
  return defaultKey
end
function score.pickDefault()
  local list = score.presets()
  local pts, names = talentPoints()
  local bestTab, best
  if pts then
    for tab = 1, #pts do
      local n = pts[tab]
      if n and n > 0 and (not best or n > best) then bestTab, best = tab, n end
    end
  end
  if bestTab then
    -- match on the tree's name when the game gives one ("Shadow Magic" -> Priest: Shadow), else on its position
    local treeName = names and type(names[bestTab]) == "string" and names[bestTab]:lower()
    if treeName then
      for _, p in ipairs(list) do
        local word = (p.name:match(": ([^ %(]+)") or ""):gsub("（.*$", ""):lower()
        if (word ~= "" and treeName:find(word, 1, true))
          or (p.treeWord ~= "" and treeName:find(p.treeWord, 1, true)) then return p.key end
      end
    end
    for _, p in ipairs(list) do if p.tab == bestTab then return p.key end end
  end
  local holdingShield = false
  pcall(function()
    local link = GetInventoryItemLink("player", 17)
    if link then local _, _, _, loc = ns.InfoInstant(link); holdingShield = (loc == "INVTYPE_SHIELD") end
  end)
  if holdingShield then
    for _, p in ipairs(list) do if p.key:find("tank") then return p.key end end
  end
  for _, p in ipairs(list) do if p.first then return p.key end end
  return list[1].key
end

---------------------------------------------------------------- reading an item's stats
-- Two sources, merged by taking the larger value per stat (so nothing is counted twice):
--  1. the game's own stat table for the item (works in every language),
--  2. Localized tooltip text, including effects the stat table can leave out.
local KEYMAP = {
  ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
  ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", RESISTANCE0_NAME = "armor",
  ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps", ITEM_MOD_ATTACK_POWER_SHORT = "ap", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "rap",
  ITEM_MOD_SPELL_POWER_SHORT = "sp", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "sp", ITEM_MOD_SPELL_HEALING_DONE_SHORT = "heal",
  ITEM_MOD_HOLY_SPELL_DAMAGE_DONE_SHORT = "holy",
  ITEM_MOD_BLOCK_VALUE_SHORT = "blockvalue", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
  ITEM_MOD_HEALTH_REGEN_SHORT = "hp5",
}

local primary
local function primaryNames()
  if not primary then
    primary = {}
    local names = { str = SPELL_STAT1_NAME or "Strength", agi = SPELL_STAT2_NAME or "Agility", sta = SPELL_STAT3_NAME or "Stamina",
      int = SPELL_STAT4_NAME or "Intellect", spi = SPELL_STAT5_NAME or "Spirit" }
    for k, n in pairs(names) do primary[n:lower()] = k end
  end
  return primary
end

local SCHOOLS = { fire = "fire", frost = "frost", arcane = "arcane", shadow = "shadow", nature = "nature", holy = "holy",
  ["火焰"] = "fire", ["冰霜"] = "frost", ["奥术"] = "arcane", ["奧術"] = "arcane", ["秘法"] = "arcane",
  ["暗影"] = "shadow", ["自然"] = "nature", ["神圣"] = "holy", ["神聖"] = "holy" }

local function schoolDamage(text)
  local amount, school = text:match("^%+(%d+) (%a+) spell damage")
  if amount then return school, amount end
  school, amount = text:match("damage done by (%a+) spells and effects by up to (%d+)")
  if amount then return school, amount end
  if text:find("法术", 1, true) then
    amount, school = text:match("^%+(%d+)%s*(.-)%s*法术伤害")
    if amount then return school, amount end
    school, amount = text:match("使%s*(.-)%s*法术和效果所造成的伤害提高最多%s*(%d+)")
    if amount then return school, amount end
    return text:match("提高%s*(.-)%s*法术和效果所造成的伤害，最多%s*(%d+)")
  elseif text:find("法術", 1, true) then
    amount, school = text:match("^%+(%d+)%s*(.-)%s*法術傷害")
    if amount then return school, amount end
    school, amount = text:match("使%s*(.-)%s*法術.-效果所造成的傷害提高最多%s*(%d+)")
    if amount then return school, amount end
    return text:match("提高%s*(.-)%s*法術.-效果所造成的傷害，最多%s*(%d+)")
  end
end

-- { lowercase pattern, stat [, second stat] }; first match on a line wins, so specific ones come first
local EFFECTS = {
  { "^%+(%d+) healing spells", "heal" }, { "^%+(%d+) spell damage and healing", "sp", "heal" },
  { "^%+(%d+) damage and healing spells", "sp", "heal" }, { "^%+(%d+) spell damage", "sp", "heal" },
  { "ranged attack power by (%d+)", "rap" }, { "%+(%d+) ranged attack power", "rap" },
  { "attack power by (%d+)", "ap" }, { "%+(%d+) attack power", "ap" },
  { "healing done by spells and effects by up to (%d+)", "heal" },
  { "damage and healing done by magical spells and effects by up to (%d+)", "sp", "heal" },
  { "%+(%d+) spell power", "sp", "heal" }, { "spell power by (%d+)", "sp", "heal" },
  { "chance to hit with spells by (%d+)%%", "spellhit" }, { "chance to hit by (%d+)%%", "hit" },
  { "critical strike with spells by (%d+)%%", "spellcrit" }, { "critical strike by (%d+)%%", "crit" },
  { "(%d+) mana per 5 sec", "mp5" }, { "(%d+) health per 5 sec", "hp5" },
  { "defense %+(%d+)", "def" }, { "defense by (%d+)", "def" },
  { "chance to dodge an attack by (%d+)%%", "dodge" }, { "chance to parry an attack by (%d+)%%", "parry" },
  { "chance to block attacks with a shield by (%d+)%%", "block" }, { "block value of your shield by (%d+)", "blockvalue" },
  { "^(%d+) block$", "blockvalue" }, { "^(%d+) armor$", "armor" },
  -- Specific spell/ranged effects precede the corresponding general effects.
  { "远程攻击强度提高%s*(%d+)", "rap" }, { "^%+(%d+)%s*远程攻击强度", "rap" },
  { "攻击强度提高%s*(%d+)", "ap" }, { "^%+(%d+)%s*攻击强度", "ap" },
  { "所有法术和魔法效果所造成的伤害和治疗效果，最多%s*(%d+)", "sp", "heal" },
  { "治疗效果提高最多%s*(%d+)", "heal" },
  { "法术强度提高%s*(%d+)", "sp", "heal" }, { "^%+(%d+)%s*法术强度", "sp", "heal" },
  { "^%+(%d+)%s*法术伤害和治疗", "sp", "heal" }, { "^%+(%d+)%s*法术伤害", "sp", "heal" },
  { "^%+(%d+)%s*治疗", "heal" },
  { "法术击中敌人的几率提高%s*(%d+)%%", "spellhit" },
  { "法术命中率提高%s*(%d+)%%", "spellhit" },
  { "法术造成爆击的几率提高%s*(%d+)%%", "spellcrit" },
  { "法术造成致命一击的几率提高%s*(%d+)%%", "spellcrit" },
  { "击中目标的几率提高%s*(%d+)%%", "hit" },
  { "造成爆击的几率提高%s*(%d+)%%", "crit" }, { "造成致命一击的几率提高%s*(%d+)%%", "crit" },
  { "每%s*5%s*秒恢复%s*(%d+)%s*点法力值", "mp5" }, { "每%s*5%s*秒回复%s*(%d+)%s*点法力值", "mp5" },
  { "每%s*5%s*秒恢复%s*(%d+)%s*点生命值", "hp5" }, { "每%s*5%s*秒回复%s*(%d+)%s*点生命值", "hp5" },
  { "防御技能提高%s*(%d+)", "def" }, { "防御技能%s*%+(%d+)", "def" },
  { "躲闪攻击的几率提高%s*(%d+)%%", "dodge" }, { "招架攻击的几率提高%s*(%d+)%%", "parry" },
  { "用盾牌格挡攻击的几率提高%s*(%d+)%%", "block" }, { "盾牌格挡值提高%s*(%d+)", "blockvalue" },
  { "^(%d+)%s*点格挡$", "blockvalue" }, { "^(%d+)%s*格挡$", "blockvalue" },
  { "^(%d+)%s*点护甲$", "armor" }, { "^(%d+)%s*护甲$", "armor" },
}

function score.stats(link, lines)
  local st = {}
  local complete = false
  local function put(k, v) if v and (not st[k] or v > st[k]) then st[k] = v end end
  pcall(function()
    local t = GetStats(link)
    if type(t) == "table" then
      complete = true
      for key, v in pairs(t) do
        local k = KEYMAP[key]
        if k and type(v) == "number" then put(k, v) end
      end
    end
  end)
  local names = primaryNames()
  for _, ln in ipairs(lines or {}) do
    local text = ln[1]:lower()
    -- skip temporary effects and set bonuses: they are not always-on stats
    if not (text:find("^use:") or text:find("^chance on hit")
      or (text:find("^%(") and not text:find("^%([%d%.]+ damage per second%)") and not text:find("^%(每秒伤害"))
      or text:find("^使用：") or text:find("^使用:") or text:find("^击中时可能") or text:find("^擊中時可能")
      or (text:find("^（") and not text:find("^（每秒伤害"))
      or text:find(" for %d+ sec") or text:find(" for %d+ min") or text:find("持续%s*%d+%s*秒")
      or text:find("持续%s*%d+%s*分钟") or text:find("持續%s*%d+%s*秒")
      or text:find("持續%s*%d+%s*分鐘")) then
      local n, what = text:match("^%+(%d+)%s*(.-)%s*$")
      if n and names[what] then
        put(names[what], tonumber(n))
      else
        local dps = text:match("%(([%d%.]+) damage per second%)")
          or text:match("每秒伤害%s*([%d%.]+)") or text:match("([%d%.]+)%s*每秒伤害")
        local school, schoolAmount = schoolDamage(text)
        local healUp, dmgUp = text:match("healing done by up to (%d+) and damage done by up to (%d+)")
        if not healUp then
          healUp, dmgUp = text:match("治疗效果提高最多%s*(%d+)%s*点，法术伤害提高最多%s*(%d+)")
        end
        if dps then
          put("dps", tonumber(dps))
        elseif healUp then
          put("heal", tonumber(healUp)); put("sp", tonumber(dmgUp))
        elseif schoolAmount and SCHOOLS[school] then
          put(SCHOOLS[school], tonumber(schoolAmount))
        else
          for _, e in ipairs(EFFECTS) do
            local v = text:match(e[1])
            if v then
              put(e[2], tonumber(v))
              if e[3] then put(e[3], tonumber(v)) end
              break
            end
          end
        end
      end
    end
  end
  return st, complete
end

local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true }

function score.value(stats, w, loc)
  local total = 0
  for k, v in pairs(stats) do
    local wk = w[k]
    if k == "dps" then wk = RANGED[loc] and (w.rdps or 0) or (w.dps or 0) end
    if wk then total = total + v * wk end
  end
  return total
end

---------------------------------------------------------------- comparing with what you wear
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CLOAK = { 15 }, INVTYPE_CHEST = { 5 },
  INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
  INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}

local worn = {}   -- preset key -> slot -> { link, loc, value }
local allLoaded = false
score.strict = true   -- while true, nothing is compared with a worn item the game hasn't loaded yet
function score.reset()
  worn = {}
  allLoaded = false
  defaultKey, defaultAt, activeContext = nil, nil, nil
end

-- True once the game has loaded every item you are wearing. Just after logging in it may not have,
-- and an unloaded item reads as having no stats, which would make everything look like an upgrade.
function score.ready()
  if allLoaded then return true end
  for slot = 1, 18 do
    local id = GetInventoryItemID and GetInventoryItemID("player", slot)
    local link = GetInventoryItemLink("player", slot)
    if (id or link) and (not link or link:find("%[%]") or not ns.GetInfoFull(link)) then
      if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
      return false
    end
  end
  allLoaded = true
  return true
end

local function wornSlot(slot, preset)
  local link = GetInventoryItemLink("player", slot)
  if not link then return nil end
  local mine = worn[preset.key]
  if not mine then mine = {}; worn[preset.key] = mine end
  local c = mine[slot]
  if c and c.link == link then return c end
  local _, _, _, loc = ns.InfoInstant(link)
  local lines = ns.readTooltip(link)
  c = { link = link, loc = loc, value = score.value(score.stats(link, lines), preset.w, loc) }
  if score.strict and (link:find("%[%]") or #lines < 2) then
    c.pending = true                 -- not loaded yet: use nothing from it and don't remember it
    return c
  end
  mine[slot] = c
  return c
end

-- what one equipped item is worth under a preset: link, value (nil if the slot is empty)
function score.worn(presetKey, slot)
  local preset = score.find(presetKey)
  local c = preset and wornSlot(slot, preset)
  if c then return c.link, c.value end
end

local EMPTY = 100   -- same convention Pawn uses for "nothing equipped there"
score.ZERO_WORN = 9.99   -- returned when what you wear in that slot is worth nothing under the preset

-- Returns the fraction by which `link` beats what you wear (0.25 = 25% better), 100 for an empty
-- slot, 0 when it is not an upgrade, or nil when the worn item it would replace isn't loaded yet.
function score.upgrade(presetKey, link, loc, lines, stats)
  local preset = score.find(presetKey)
  if not preset then return 0 end
  local new = score.value(stats or score.stats(link, lines), preset.w, loc)
  if new <= 0 then return 0 end
  local old
  local main, off = wornSlot(16, preset), wornSlot(17, preset)
  if (main and main.pending) or (off and off.pending) then return nil end
  local mainIsTwoHand = main and main.loc == "INVTYPE_2HWEAPON"
  if loc == "INVTYPE_2HWEAPON" then
    if not main then return EMPTY end
    old = main.value + (off and off.value or 0)           -- a two-hander replaces both hands
  elseif loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_WEAPONOFFHAND" then
    if mainIsTwoHand then return 0 end                    -- can't hold it alongside a two-hander
    if not off then return EMPTY end
    old = off.value
  elseif loc == "INVTYPE_WEAPON" then
    if not main then return EMPTY end
    old = main.value
    local offIsWeapon = off and (off.loc == "INVTYPE_WEAPON" or off.loc == "INVTYPE_WEAPONOFFHAND")
    if offIsWeapon and off.value < old then old = off.value end   -- dual wielding: could replace the weaker one
  else
    local slots = SLOTS[loc]
    if not slots then return 0 end
    for _, s in ipairs(slots) do
      local w = wornSlot(s, preset)
      if not w then return EMPTY end
      if w.pending then return nil end
      if not old or w.value < old then old = w.value end
    end
  end
  if new <= old then return 0 end
  if old <= 0 then return score.ZERO_WORN end
  return math.min((new - old) / old, 9.98)
end

-- The same slot rules for any way of valuing items. `new` is the candidate's value and
-- worn[slot] = { value = ..., loc = ... } (nil where nothing is worn). Returns 0 when it is not an
-- upgrade, the fraction it is better by, EMPTY for an empty slot, or ZERO_WORN when what you wear
-- there is worth nothing. `margin` (1.005 = half a percent) is how much better it must be to count.
-- strictHands = Pawn's rule: no two-handers while you hold a one-hander, and the reverse.
function score.compare(new, loc, worn, margin, strictHands)
  if not new or new <= 0 then return 0 end
  local old
  local main, off = worn[16], worn[17]
  local mainIsTwoHand = main and main.loc == "INVTYPE_2HWEAPON"
  if loc == "INVTYPE_2HWEAPON" then
    if not main then return EMPTY end
    if strictHands and not mainIsTwoHand then return 0 end
    old = main.value + (off and off.value or 0)           -- a two-hander replaces both hands
  elseif loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" or loc == "INVTYPE_WEAPONOFFHAND" then
    if mainIsTwoHand then return 0 end                    -- can't hold it alongside a two-hander
    if not off then return EMPTY end
    old = off.value
  elseif loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND" then
    if not main then return EMPTY end
    if strictHands and mainIsTwoHand then return 0 end
    old = main.value
    local offIsWeapon = off and (off.loc == "INVTYPE_WEAPON" or off.loc == "INVTYPE_WEAPONOFFHAND")
    if loc == "INVTYPE_WEAPON" and offIsWeapon and off.value < old then old = off.value end   -- dual wielding: could replace the weaker one
  else
    local slots = SLOTS[loc]
    if not slots then return 0 end
    for _, s in ipairs(slots) do
      local w = worn[s]
      if not w then return EMPTY end
      if not old or w.value < old then old = w.value end
    end
  end
  if new <= old * (margin or 1) then return 0 end
  if old <= 0 then return score.ZERO_WORN end
  return math.min((new - old) / old, 9.98)
end
