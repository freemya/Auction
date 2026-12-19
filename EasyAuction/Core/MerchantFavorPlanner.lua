local _, ns = ...

ns.MerchantFavor = ns.MerchantFavor or {}
local Planner = {}
ns.MerchantFavor.Planner = Planner

local MAX_INTEGER = 9007199254740991

local function Integer(value, minimum, maximum)
    return type(value) == "number" and value == value and value >= minimum
        and value <= maximum and value == math.floor(value)
end

local function Failure(code, message)
    return { ok = false, code = code, message = message }
end

local function Array(value)
    if type(value) ~= "table" then return false end
    local count = 0
    for key in pairs(value) do
        if not Integer(key, 1, #value) then return false end
        count = count + 1
    end
    return count == #value
end

local function GCD(a, b)
    while b ~= 0 do a, b = b, a % b end
    return a
end

local function Validate(routes, target, options)
    if type(options) ~= "table" then
        return Failure("INVALID_OPTIONS", "计算选项必须是表。")
    end
    local maximum = options.maxTarget
    if maximum == nil then maximum = 42000 end
    if not Integer(maximum, 1, 1000000) or not Integer(target, 0, maximum) then
        return Failure("INVALID_TARGET", "目标点数必须是允许范围内的非负整数。")
    end
    if options.rewardCap ~= nil and not Integer(options.rewardCap, 0, MAX_INTEGER) then
        return Failure("INVALID_CAP", "奖励上限必须是非负整数。")
    end
    if options.maxStates ~= nil and not Integer(options.maxStates, 1, 200000) then
        return Failure("INVALID_BUDGET", "计算状态上限必须在 1 到 200000 之间。")
    end
    if not Array(routes) then
        return Failure("INVALID_ROUTES", "交付方案必须是连续数组。")
    end
    local ids, divisor, largest = {}, 0, 0
    for _, route in ipairs(routes) do
        if type(route) ~= "table" then
            return Failure("INVALID_ROUTE", "交付方案格式无效。")
        end
        local id = route.id
        if not ((type(id) == "string" and id ~= "") or Integer(id, 1, MAX_INTEGER)) then
            return Failure("INVALID_ROUTE_ID", "交付方案需要唯一编号。")
        end
        if ids[id] then
            return Failure("DUPLICATE_ROUTE", "交付方案编号重复，无法保证每日次数限制。")
        end
        ids[id] = true
        if not Integer(route.reward, 1, maximum) or not Integer(route.cost, 0, MAX_INTEGER) then
            return Failure("INVALID_PRICE_OR_REWARD", "奖励必须是正整数，成本必须是非负整数。")
        end
        if route.limit ~= nil and route.limit ~= 1 then
            return Failure("INVALID_LIMIT", "交付次数仅支持不限次或每日一次。")
        end
        if (route.ownedCount ~= nil and not Integer(route.ownedCount, 0, MAX_INTEGER))
            or (route.ownedCount and route.ownedCount > 0
                and (not Integer(route.ownedCost, 0, route.cost))) then
            return Failure("INVALID_STOCK", "已有交付物数量或补充材料成本无效。")
        end
        if route.buyUnavailable ~= nil and type(route.buyUnavailable) ~= "boolean" then
            return Failure("INVALID_STOCK", "交付物购买状态无效。")
        end
        if not Array(route.items) then
            return Failure("INVALID_ITEMS", "采购物品必须是连续数组。")
        end
        for _, item in ipairs(route.items) do
            if type(item) ~= "table" or not Integer(item.itemID, 1, MAX_INTEGER)
                or not Integer(item.quantity, 1, MAX_INTEGER)
                or (item.itemName ~= nil and type(item.itemName) ~= "string") then
                return Failure("INVALID_ITEM", "采购物品编号、数量或名称无效。")
            end
        end
        divisor = GCD(divisor, route.reward)
        largest = math.max(largest, route.reward)
    end
    return nil, divisor, largest
end

local function Assemble(node, routes, target, reason)
    local quantities, owned, costs = {}, {}, {}
    local result = {
        ok = true, reached = node.reward >= target, reward = node.reward,
        cost = node.cost, turnins = node.turnins, target = target, lines = {}, items = {},
    }
    if not result.reached then result.reason = reason or "INSUFFICIENT_ROUTES" end
    while node.routeIndex do
        local index = node.routeIndex
        quantities[index] = (quantities[index] or 0) + node.quantity
        owned[index] = (owned[index] or 0) + (node.owned and node.quantity or 0)
        costs[index] = (costs[index] or 0) + node.cost - node.previous.cost
        node = node.previous
    end
    local byItem = {}
    for index, route in ipairs(routes) do
        local quantity = quantities[index]
        if quantity then
            result.lines[#result.lines + 1] = { route = route, quantity = quantity,
                ownedQuantity = owned[index], buyQuantity = quantity - owned[index], cost = costs[index] }
            for _, item in ipairs(route.items) do
                local entry = byItem[item.itemID]
                if not entry then
                    entry = { itemID = item.itemID, itemName = item.itemName, quantity = 0 }
                    byItem[item.itemID] = entry
                    result.items[#result.items + 1] = entry
                end
                local total = entry.quantity + item.quantity * quantity
                if total > MAX_INTEGER then
                    return Failure("QUANTITY_OVERFLOW", "采购数量超出安全计算范围。")
                end
                entry.quantity = total
            end
        end
    end
    table.sort(result.items, function(a, b) return a.itemID < b.itemID end)
    return result
end

-- 已有交付物按有限份数免去购买价；填充材料仍按固定单价估算。
function Planner.Solve(routes, target, options)
    if options == nil then options = {} end
    local failure, divisor, largest = Validate(routes, target, options)
    if failure then return failure end
    local zero = { cost = 0, reward = 0, turnins = 0 }
    if target == 0 then return Assemble(zero, routes, target) end
    if #routes == 0 then return Assemble(zero, routes, target, "NO_ROUTES") end

    -- 最优结果无需超过目标加一个最大单次奖励：再多就能删去一次交付。
    local upper = target + largest - 1
    if options.rewardCap then upper = math.min(upper, options.rewardCap) end
    local steps = math.floor(upper / divisor)
    if steps + 1 > (options.maxStates or 100000) then
        return Failure("STATE_LIMIT", "目标过大，请缩小本次计划。")
    end
    local best = { [0] = zero }
    local function addGroup(routeIndex, route, quantity, unitCost, owned, unlimited)
        local rewardSteps = route.reward / divisor * quantity
        local first, last, direction = rewardSteps, steps, 1
        if not unlimited then first, last, direction = steps, rewardSteps, -1 end
        for current = first, last, direction do
            local previous = best[current - rewardSteps]
            if previous then
                local cost, turnins = previous.cost + unitCost * quantity, previous.turnins + quantity
                if cost > MAX_INTEGER then
                    return Failure("COST_OVERFLOW", "总成本超出安全计算范围。")
                end
                local existing = best[current]
                if not existing or cost < existing.cost
                    or (cost == existing.cost and turnins < existing.turnins) then
                    -- 前驱节点从不修改，限次方案不会因后续覆盖而在回溯时重复。
                    best[current] = {
                        cost = cost, reward = current * divisor, turnins = turnins,
                        routeIndex = routeIndex, previous = previous, quantity = quantity, owned = owned,
                    }
                end
            end
        end
    end
    for routeIndex, route in ipairs(routes) do
        local owned = math.min(route.ownedCount or 0, math.floor(upper / route.reward))
        if route.limit == 1 then
            -- 同一文书有库存时只保留较便宜的一次，购买与库存不能各交一次。
            local groupError
            if owned > 0 then groupError = addGroup(routeIndex, route, 1, route.ownedCost, true, false)
            elseif not route.buyUnavailable then groupError = addGroup(routeIndex, route, 1, route.cost, false, false) end
            if groupError then return groupError end
        else
            -- 二进制分组，每组倒序更新，避免库存被无限复用。
            local group = 1
            while owned > 0 do
                local quantity = math.min(group, owned)
                local groupError = addGroup(routeIndex, route, quantity, route.ownedCost, true, false)
                if groupError then return groupError end
                owned, group = owned - quantity, group * 2
            end
            if not route.buyUnavailable then
                local groupError = addGroup(routeIndex, route, 1, route.cost, false, true)
                if groupError then return groupError end
            end
        end
    end

    local selected
    for current = math.ceil(target / divisor), steps do
        local node = best[current]
        if node and (not selected or node.cost < selected.cost
            or (node.cost == selected.cost and node.reward < selected.reward)
            or (node.cost == selected.cost and node.reward == selected.reward
                and node.turnins < selected.turnins)) then
            selected = node
        end
    end
    if selected then return Assemble(selected, routes, target) end
    -- 日限或奖励上限不足时，明确返回本次最多可取得的奖励，不冒称达标。
    for current = steps, 0, -1 do
        if best[current] then
            local reason = options.rewardCap and options.rewardCap < target and "REWARD_CAP"
                or "INSUFFICIENT_ROUTES"
            return Assemble(best[current], routes, target, reason)
        end
    end
end

return Planner
