-- Forever character identities use the ruleset and the complete character name.
local _, ns = ...
local E = ns.ProfessionEngine
local rulesets = {
    pvp = "PvP", pve = "PvE", normal = "PvE", rp = "RP", rppvp = "RP-PvP", hardcore = "Hardcore",
    ["普通"] = "PvE", ["角色扮演"] = "RP", ["角色扮演pvp"] = "RP-PvP",
    ["专家模式"] = "Hardcore", ["硬核"] = "Hardcore",
}

local function storedRuleset(realm)
    if type(realm) ~= "string" then return nil end
    local compact = realm:lower():gsub("[%s_%-]", "")
    local suffix = compact:match("^%a+%d+realm%d+(.+)$") or compact:match("^realm%d+(.+)$")
    return rulesets[suffix or compact:gsub("^classicbeta", "")]
end

local function splitKey(key)
    if type(key) ~= "string" then return nil end
    for separator in key:gmatch("()%-") do
        local realm = key:sub(separator + 1)
        if storedRuleset(realm) then return key:sub(1, separator - 1), realm end
    end
    return key:match("^(.-)%-(.+)$")
end

local function liveRuleset(realm)
    local rules = Enum and Enum.GameRule
    local active = C_GameRules and C_GameRules.IsGameRuleActive
    if rules and active then
        local hardcore = rules.HardcoreRuleset and E.Call(active, rules.HardcoreRuleset)
        local pvp = rules.PvPRuleset and E.Call(active, rules.PvPRuleset)
        local rp = rules.RPRuleset and E.Call(active, rules.RPRuleset)
        if hardcore == true then return "Hardcore" end
        if rp == true and pvp == true then return "RP-PvP" end
        if rp == true then return "RP" end
        if pvp == true then return "PvP" end
        if hardcore == false and pvp == false and rp == false then return "PvE" end
    end
    return storedRuleset(realm)
end

function E.ForeverIdentity()
    if IsLoggedIn and not IsLoggedIn() then return nil end
    local first, surname = (UnitNameUnmodified or UnitName)("player")
    if type(first) ~= "string" or first == "" or first == UNKNOWNOBJECT then return nil end
    local legacyName = UnitName("player")
    local realm = GetRealmName()
    local ruleset = liveRuleset(realm)
    if not ruleset then return nil end
    local name = first
    if type(surname) == "string" and surname ~= "" then
        local constants = Constants and Constants.CharacterNameSeparatorConsts
        local suffix = (constants and constants.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
        if name:sub(-#suffix) == suffix then first = name:sub(1, -#suffix - 1)
        else name = name .. suffix end
    end
    return { name = name, first = first, legacyName = legacyName, ruleset = ruleset }
end

local function displayRealm(ruleset)
    return ruleset == "RP-PvP" and "RP" or ruleset
end

function E.ResolveCharacterKey(key)
    if ns.clientVersion ~= "1.60.1" or not E.db then return key end
    local name, realm = splitKey(key)
    local ruleset = storedRuleset(realm)
    if not ruleset then return key end
    local normalized = name .. "-" .. ruleset
    local aliases = E.db.foreverCharacterAliases
    return aliases and aliases[normalized] or normalized
end

local snapshotFields = {
    { "inventoryAt", "inventory", "gold" }, { "bankAt", "bank" },
    { "mailAt", "mail", "mailSeen", "saleMailSeen", "saleLegacyAt" },
    { "postedAt", "posted", "saleListings" },
}

local function mergeRecords(group)
    local merged, snapshots, recipes, skills = {}, {}, {}, {}
    local skillOrder = {}
    local function collect(list, learned, stamp)
        for id, recipe in pairs(list or {}) do
            local at = type(recipe) == "table" and tonumber(recipe.cachedAt) or stamp
            local old = recipes[id]
            if not old or at > old.at or (at == old.at and learned and not old.learned) then
                recipes[id] = { recipe = recipe, at = at, learned = learned }
            end
        end
    end
    for _, record in ipairs(group) do
        for key, value in pairs(record) do
            if merged[key] == nil then merged[key] = value end
        end
        for _, fields in ipairs(snapshotFields) do
            local stamp, payload = fields[1], fields[2]
            local winner = snapshots[stamp]
            if record[payload] and (not winner or (tonumber(record[stamp]) or 0) > (tonumber(winner[stamp]) or 0)) then
                snapshots[stamp] = record
            end
        end
        local at = tonumber(record.recipesCachedAt) or 0
        if at > (tonumber(merged.recipesCachedAt) or 0) then merged.recipesCachedAt = at end
        collect(record.recipes, true, at)
        collect(record.learnable, false, at)
        for _, skill in pairs(record.professions or {}) do
            local id = type(skill) == "table" and (skill.skillLineID or skill.professionID or skill.name) or skill
            if id then
                local old = skills[id]
                if not old then skillOrder[#skillOrder + 1] = id end
                if not old or at > old.at then skills[id] = { skill = skill, at = at } end
            end
        end
    end
    for _, fields in ipairs(snapshotFields) do
        local winner = snapshots[fields[1]]
        if winner then
            for _, field in ipairs(fields) do merged[field] = winner[field] end
        end
    end
    merged.recipes, merged.learnable, merged.professions = {}, {}, {}
    for id, entry in pairs(recipes) do
        local list = entry.learned and merged.recipes or merged.learnable
        list[id] = entry.recipe
    end
    for index, id in ipairs(skillOrder) do merged.professions[index] = skills[id].skill end
    return merged
end

local function migrateReferences(root, db, moved)
    local function resolve(key)
        return moved[key] or E.ResolveCharacterKey(key)
    end
    for _, entry in ipairs(db.queue) do
        entry.character = resolve(entry.character or entry.characterKey)
        entry.characterKey = nil
    end
    for _, entry in ipairs(db.sales) do entry.character = resolve(entry.character) end
    for _, entry in ipairs(db.purchases) do entry.character = resolve(entry.character) end
    for _, scope in pairs(root.scopes or {}) do
        for _, list in pairs(scope.lists or {}) do
            local source = list.professionSource
            if type(source) == "string" then
                local owner = source:match("^professions:(.+)$")
                local levelOwner, skill = source:match("^levelup:(.+):([^:]+)$")
                if owner then list.professionSource = "professions:" .. resolve(owner)
                elseif levelOwner then list.professionSource = "levelup:" .. resolve(levelOwner) .. ":" .. skill end
            end
        end
    end
end

function E.BindForeverCharacters(root, identity)
    local db = E.db
    local key = identity.name .. "-" .. identity.ruleset
    db.foreverCharacterAliases = type(db.foreverCharacterAliases) == "table" and db.foreverCharacterAliases or {}
    local aliases = db.foreverCharacterAliases
    key = aliases[key] or key
    local function rememberLegacy(name)
        if type(name) ~= "string" or name == "" or name == identity.name then return end
        local legacy = name .. "-" .. identity.ruleset
        aliases[legacy] = aliases[legacy] or key
    end
    rememberLegacy(identity.first)
    rememberLegacy(identity.legacyName)

    local oldKeys, groups, moved = {}, {}, {}
    for oldKey in pairs(db.characters) do
        if type(oldKey) == "string" then oldKeys[#oldKeys + 1] = oldKey end
    end
    table.sort(oldKeys)
    for _, oldKey in ipairs(oldKeys) do
        local record = db.characters[oldKey]
        local oldName, oldRealm = splitKey(oldKey)
        local ruleset = type(record) == "table" and (storedRuleset(record.ruleset)
            or storedRuleset(oldRealm) or storedRuleset(record.realm))
        local name = oldName or (type(record) == "table" and record.name)
        if name and ruleset then
            local normalized = name .. "-" .. ruleset
            local target = aliases[normalized] or normalized
            local group = groups[target]
            if not group then group = {}; groups[target] = group end
            if oldKey == target then table.insert(group, 1, record) else group[#group + 1] = record end
            if oldKey ~= target then
                moved[oldKey] = target
                db.characters[oldKey] = nil
            end
        end
    end
    for target, group in pairs(groups) do
        local name, ruleset = splitKey(target)
        local record = #group == 1 and group[1] or mergeRecords(group)
        record.name, record.realm, record.ruleset = name, displayRealm(ruleset), ruleset
        db.characters[target] = record
    end
    if db.version ~= 2 or next(moved) then migrateReferences(root, db, moved) end
    db.version = 2
    local name = splitKey(key)
    return key, name, displayRealm(identity.ruleset), identity.ruleset
end
