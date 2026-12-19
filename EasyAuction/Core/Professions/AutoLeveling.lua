-- Adapter for the installed DungeonsForeverProf solver. The recipe catalog and
-- search implementation stay in that addon.
local _, ns = ...
local E, L = ns.ProfessionEngine, ns.L
local C_AddOns, C_Timer, C_Spell = C_AddOns, C_Timer, C_Spell
local CAP, FRAME_MS = 300, 5
local SOLVER_CPU_MS = 24000
local OPTIMIZATION_SECONDS = 2
local clock = debugprofilestop
local A = {}
E.AutoLeveling = A

local active
local completed = {}

local function empty(reason, pending)
    return { ok = false, guide = true, routeMode = "auto", reason = reason, pending = pending,
        steps = {}, materials = {}, totals = { cost = 0, unpriced = 0, crafts = 0 } }
end

local function provider(cachedOnly)
    local df = rawget(_G, "DF_NS")
    local solver = df and df.ProfRouteSolver
    if not solver and not cachedOnly then
        local load = C_AddOns and C_AddOns.LoadAddOn or _G.LoadAddOn
        E.Call(load, "DungeonsForeverProf")
        df = rawget(_G, "DF_NS")
        solver = df and df.ProfRouteSolver
    end
    if type(solver) == "table" and type(solver.NewJob) == "function" and type(solver.Run) == "function" then
        return df, solver
    end
end

local function itemKey(itemID)
    return { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
end

local function note(from, to, text)
    return { from = from, to = to, name = text, note = true }
end

local function stepName(spell, itemID)
    return (spell and E.Call(C_Spell and C_Spell.GetSpellName, spell))
        or (itemID and E.ItemName(itemID))
        or string.format(L["施法技能 %s"], tostring(spell))
end

local function convertSteps(guide, result, df, slug)
    local formulaNames = {}
    for _, formula in ipairs(result.formulas or {}) do
        if formula.id and not formula.known then
            for _, recipe in ipairs(formula.recipes or {}) do
                if recipe.profession == slug then formulaNames[recipe.spell] = E.ItemName(formula.id) end
            end
        end
    end
    local economy = df.ProfEconomy
    for _, row in ipairs(result.executionSteps or {}) do
        local from, to, spell, count = row[1], row[2], row[3], row[4]
        local itemID = row.item or (row.recipe and row.recipe.item)
        local step
        if row.kind == "essence_conversion" then
            local name = string.format(L["将 %s ×%d 转化为 %s ×%d"], E.ItemName(row.sourceItem),
                row.sourceCount, E.ItemName(row.targetItem), row.targetCount)
            step = note(from, to, name)
        elseif row.kind == "specialization_quest" then
            local name = row.quest and (row.quest.name or row.quest.title)
            step = note(from, to, name or string.format(L["完成专业专精任务 %s"], tostring(row.questID or "")))
        elseif row.checkpoint then
            step = note(from, to, string.format(L["通过采集将技能提升到 %d"], to))
        elseif spell and spell > 0 and count and count > 0 then
            local record, _, learned = E.RecipeData(spell, E.character)
            if not record then learned = E.Call(economy and economy.Known, spell) == true end
            local cost = not row.unpriced and row.cost or nil
            step = { from = from, to = to, count = count, owner = E.character, skillLineID = guide.skillLineID,
                recipeID = record and record.recipeID, spellID = spell, itemID = itemID,
                itemKey = itemID and itemKey(itemID), learned = learned,
                name = record and record.name or stepName(spell, itemID),
                -- Item rows resolve their own texture in the shared item widget.
                icon = not itemID and E.Call(C_Spell and C_Spell.GetSpellTexture, spell) or nil,
                tier = record and record.skillUp, cost = cost, unitCost = cost and cost / count,
                partialCost = row.unpriced and row.cost and row.cost > 0 and row.cost or nil,
                kind = (row.tool or row.role == "material") and "prepare" or nil }
            if row.recipe and row.recipe.mats then
                step.materials = {}
                for _, material in ipairs(row.recipe.mats) do
                    step.materials[#step.materials + 1] = { itemID = material[1], quantity = material[2] }
                end
            end
            if formulaNames[spell] then
                step.text = string.format(L["需获得配方：%s"], formulaNames[spell])
            end
        end
        if step then guide.steps[#guide.steps + 1] = step end
    end
end

local function convertMaterials(guide, result)
    local remaining, unpriced = {}, {}
    local function add(row, count)
        local id = row.id
        if not id or not count or count <= 0 then return end
        local held = E.Inventory.Owned(id)
        local available = remaining[id] or held
        local missing = math.max(0, count - available)
        local bundle = row.bundleSize or 1
        missing = math.min(count, math.ceil(missing / bundle) * bundle)
        remaining[id] = available - (count - missing)
        if missing == 0 then return end
        local cost, unitCost
        if row.unpriced or row.cost == nil then
            unpriced[id] = true
        else
            unitCost = row.cost / count
            cost = unitCost * missing
            guide.totals.cost = guide.totals.cost + cost
        end
        guide.materials[#guide.materials + 1] = { itemID = id, itemKey = itemKey(id), name = E.ItemName(id),
            shortfall = missing, have = held, unitCost = unitCost, cost = cost,
            source = row.source == "ah" and "auction" or row.source }
    end
    for _, row in ipairs(result.mats or {}) do add(row, row.count) end
    for _, row in ipairs(result.formulas or {}) do
        if not row.known and (row.source == "ah" or row.source == "vendor") then
            add(row, row.bundleSize or row.count or 1)
        end
    end
    for _ in pairs(unpriced) do guide.totals.unpriced = guide.totals.unpriced + 1 end
end

local function diagnostic(result, df)
    local economy = df.ProfEconomy
    for _, list in ipairs({ result.blockingDiagnostics or {}, result.diagnostics or {} }) do
        for _, entry in ipairs(list) do
            local code = type(entry) == "table" and entry.code or entry
            if ns.AuctionatorCompat and (code == "formulaAuctionSupplyUnknown" or code == "formulaAuctionSupplyInsufficient") then
                return L["缺少已确认的图纸在售数量。"]
            end
            local message = E.Call(economy and economy.DiagnosticText, entry)
            if type(message) == "string" and message ~= "" and message ~= code then return message end
        end
    end
end

local function translate(request, info, result)
    if type(result) ~= "table" or result.planVersion ~= 2 or result.status == "error" then
        return empty(L["自动路线计算失败。"])
    end
    local resultReason = diagnostic(result, request.df)
    local covered = result.plannedTo or request.start
    local guide = { ok = false, guide = true, routeMode = "auto", source = "DungeonsForeverProf",
        skillLineID = info.professionID or info.skillLineID, profession = info.name or request.entry.label,
        skill = request.start, maxSkill = request.maxSkill, target = request.target, covered = covered,
        steps = {}, materials = {}, totals = { cost = 0, unpriced = 0, crafts = result.crafts or 0 } }
    convertSteps(guide, result, request.df, request.slug)
    guide.ok = result.targetReached == true or #guide.steps > 0
    if not guide.ok then
        guide.reason = resultReason or (result.searchTermination == "cpu_limit" and L["自动路线计算超时。"])
            or L["当前技能没有可用的自动路线。"]
        return guide
    end
    if result.targetReached ~= true then
        guide.reason = string.format(L["自动路线仅规划至技能 %d。"], covered)
        if resultReason then guide.reason = guide.reason .. " " .. resultReason end
    elseif result.completeCost == false then
        guide.reason = L["已规划到目标技能，部分费用待确认。"]
    end
    if guide.maxSkill > 0 and guide.maxSkill < covered then
        table.insert(guide.steps, 1, note(guide.maxSkill, guide.maxSkill, L["达到技能上限前，请向训练师学习下一等级。"]))
    end
    convertMaterials(guide, result)
    return guide
end

local function buildGuide(request, info)
    return E.Call(translate, request, info, request.result)
        or empty(L["自动路线计算失败。"])
end

local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do result[key] = value end
    return result
end

local function withSavedQuotes(snapshot, route)
    local api = rawget(_G, "EasyAuctionAPI")
    if not (api and api.GetRecord and snapshot and snapshot.auctionPriceInputs) then return nil end
    local now = E.Now()
    local oldest = now - (E.Call(route and route.MaxAuctionSupplyAgeSeconds) or 172800)
    local supplemented
    for id in pairs(snapshot.auctionPriceInputs) do
        if not snapshot.prices[id] and not (snapshot.nonAuctionable and snapshot.nonAuctionable[id]) then
            local record = api.GetRecord(id)
            if not record then
                local key = E.Call(E.Economics and E.Economics.ResolveItemKey, id)
                if key and (key.itemLevel ~= 0 or key.itemSuffix ~= 0) then record = api.GetRecord(key) end
            end
            local price = record and record.price
            local updated = record and record.updated
            if record and record.bookStatus ~= "empty" and type(price) == "number" and price > 0 and price < math.huge
                and type(updated) == "number" and updated > 0 and updated >= oldest and updated <= now then
                if not supplemented then
                    supplemented = copy(snapshot)
                    supplemented.prices = copy(snapshot.prices)
                    supplemented.auctionPriceInputs = copy(snapshot.auctionPriceInputs)
                    supplemented.priceObservedAt = copy(snapshot.priceObservedAt)
                end
                supplemented.prices[id], supplemented.auctionPriceInputs[id] = price, price
                supplemented.priceObservedAt[id] = updated
            end
        end
    end
    return supplemented
end

local function coverage(result)
    if not result or result.status == "error" then return 0 end
    return result.targetReached == true and math.huge or result.plannedTo or 0
end

local function completeRoute(result, target)
    return result and result.planVersion == 2 and result.status ~= "error" and result.targetReached == true
        and (result.plannedTo or 0) >= target and #(result.executionSteps or {}) > 0
end

local function runFrame(solver, job)
    local started = clock and clock()
    local seen = job.result
    for _ = 1, 32 do
        local remaining = started and FRAME_MS - (clock() - started) or FRAME_MS
        if remaining <= 0 then return false end
        if E.Call(solver.Run, job, remaining, true) ~= false then return true end
        -- The solver yields on work checkpoints as well as at the time limit.
        -- Keep the rest of this frame's budget available to the same job.
        if not clock or job.result ~= seen then return false end
    end
    return false
end

local function currentGuide(request, info)
    if request.result and request.revision ~= E.revision then
        local guide = buildGuide(request, info)
        if request.pending then
            if not guide.ok then return request.guide end
            guide.pending = true
            if completeRoute(request.result, request.target) then
                guide.reason = L["已找到完整路线，正在优化费用…"]
            elseif guide.covered < request.target then
                guide.reason = string.format(L["已规划至技能 %d，仍在计算…"], guide.covered)
            end
        end
        request.guide, request.revision = guide, E.revision
    end
    return request.guide
end

function A.Cancel()
    active = nil
end

-- Cache reads can render multiple professions without interrupting the active solver.
function A.Get(entry, info, target, cachedOnly, ifIdle)
    target = target or CAP
    local skill = info and tonumber(info.skillLevel)
    if not skill or skill < 1 then
        if cachedOnly then return nil end
        if not ifIdle then A.Cancel() end
        return empty(L["获取当前专业技能后才能自动计算路线。"])
    end
    local start, maxSkill = math.floor(skill), tonumber(info.maxSkillLevel) or 0
    if start >= target then
        if not cachedOnly and not ifIdle then A.Cancel() end
        local guide = empty(string.format(L["已达到目标技能 %d。"], target))
        guide.ok, guide.skill, guide.maxSkill, guide.target, guide.covered = true, start, maxSkill, target, start
        guide.profession, guide.skillLineID = info.name or entry.label, info.professionID or info.skillLineID
        return guide
    end
    if not (C_Timer and C_Timer.After) then
        if cachedOnly then return nil end
        return empty(L["此客户端无法运行专业路线求解器。"])
    end
    local df, solver = provider(cachedOnly)
    if not solver then
        if cachedOnly then return nil end
        return empty(L["自动计算需启用 DungeonsForever 和 DungeonsForeverProf。"])
    end
    -- Opening a recipe reruns the harvest. Its timestamp describes a read,
    -- while the profession's skill, cap and market quotes drive the route.
    local identity = table.concat({ E.character, start, maxSkill, target, tostring(solver) }, ":")
    local priceRevision = ns.Prices and ns.Prices.Revision() or 0
    local key = identity .. ":" .. priceRevision
    local saved = completed[entry.key]
    if saved and saved.key == key then
        if not cachedOnly and not ifIdle then A.Cancel() end
        -- Recalculate purchase shortfalls when bag, bank or mail stock changes.
        return currentGuide(saved, info)
    end
    if active and active.entry.key == entry.key and active.identity == identity then return currentGuide(active, info) end
    if cachedOnly or (ifIdle and active) then return nil end

    local request = { key = key, identity = identity, entry = entry, df = df,
        slug = entry.key == "first_aid" and "first-aid" or entry.key, start = start, maxSkill = maxSkill,
        target = target, pending = true, guide = empty(L["正在计算冲级路线…"], true) }
    request.guide.target = target
    active = request
    local job, seenResult, originalResult, completePreview, retried
    local route = df.ProfRouteAuto
    local function newJob(snapshot)
        return E.Call(solver.NewJob, request.slug, { start = start, target = target,
            scheme = "cheapest", cpuLimitMs = SOLVER_CPU_MS, postFeasibleCpuMs = 400,
            allowSecondaryLeveling = false, considerAuctionSupply = false, autoCraftTools = true,
            recoveryEnabled = false, allowLimitedFormulas = false, allowBindOnPickupFormulas = false,
            allowCurrencyFormulas = false, snapshot = snapshot, anytime = snapshot and true or nil })
    end
    local function notify()
        if ns.Emit then ns.Emit("professions:changed", E.revision) end
    end
    local function finish(result)
        if active ~= request then return end
        request.result, request.pending = result, nil
        completed[entry.key], active = request, nil
        request.guide, request.revision = buildGuide(request, info), E.revision
        notify()
    end
    local function advance()
        if active ~= request then return end
        if not job then
            E.Call(route and route.ResetPrices)
            job = newJob()
        end
        if job and not runFrame(solver, job) then
            local preview = job.result
            local updated
            if preview and preview ~= seenResult then
                seenResult = preview
                local complete = completeRoute(preview, target)
                if complete then
                    if not completePreview then
                        -- Bound the visible optimization wait even at low frame rates.
                        C_Timer.After(OPTIMIZATION_SECONDS, function() finish(completePreview) end)
                    end
                    completePreview = preview
                end
                if complete or (not completePreview and #(preview.executionSteps or {}) > 0
                    and (not request.result or (preview.plannedTo or start) >= (request.result.plannedTo or start))) then
                    request.result, request.revision = preview, nil
                    local previous = request.guide
                    updated = currentGuide(request, info) ~= previous
                end
            end
            C_Timer.After(0, advance)
            if updated then notify() end
            return
        end
        local result = job and job.result
        if completePreview and not completeRoute(result, target) then result = completePreview end
        if not retried and job and coverage(result) < target then
            -- Native Auctionator can hide fresh EasyAuction quotes from the solver.
            -- Retry with the same recipe snapshot and the additional observed prices.
            local snapshot = E.Call(withSavedQuotes, job.snap, route)
            local retry = snapshot and newJob(snapshot)
            if retry then
                job, seenResult, originalResult, retried = retry, nil, result, true
                C_Timer.After(0, advance)
                return
            end
        end
        if coverage(originalResult) > coverage(result) then result = originalResult end
        finish(result)
    end
    C_Timer.After(0, advance)
    return request.guide
end
