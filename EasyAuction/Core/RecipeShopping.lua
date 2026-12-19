-- Manual recipe purchases are independent of Blizzard's recipe tracking state.
local addonName, ns = ... -- luacheck: ignore addonName
local type, tonumber, pairs, ipairs = type, tonumber, pairs, ipairs
local floor, format = math.floor, string.format
local L = ns.L
local Shopping = {}; ns.RecipeShopping = Shopping
local MAX_INTEGER = 9007199254740991

local function integer(value, minimum)
    value = tonumber(value)
    if not value or value ~= value or value < minimum or value > MAX_INTEGER or floor(value) ~= value then return nil end
    return value
end

local function copy(entry)
    local result = {}
    for key, value in pairs(entry) do result[key] = value end
    return result
end

---Creates an independent list, or adds required materials to a permanent list.
---mode: temporary/new/existing; target: optional temporary name/new name/list ID.
---Returns the list on success, or nil and a localized error. No auction UI needed.
function Shopping.Create(recipeID, isRecraft, crafts, mode, target)
    local Store = ns.Store
    if ns.resetting or not Store or not Store.GetDB() then return nil, L["价格库尚未初始化"] end
    crafts = integer(crafts, 1)
    if not crafts or crafts > 9999 then return nil, L["制作次数必须为 1 至 9999 的整数"] end
    recipeID = integer(recipeID, 1)
    if not recipeID or not ns.RecipeTracker then return nil, L["配方材料数据无效"] end
    if mode ~= "temporary" and mode ~= "new" and mode ~= "existing" then
        return nil, L["请选择采购清单类型"]
    end
    local list
    if mode == "existing" then
        list = Store.GetList(integer(target, 1))
        -- Tracking-owned lists disappear on untracking even in older databases
        -- where the temporary flag was not set.
        if not list or list.temporary or list.recipe then return nil, L["请选择有效的永久清单"] end
        if ns.Market and ns.Market.IsShoppingListPurchaseActive(list) then
            return nil, L["清单正在采购，请完成或取消后再添加"]
        end
    elseif mode == "new" and (type(target) ~= "string" or not target:match("%S")) then
        return nil, L["请输入清单名称"]
    end

    local recipe = ns.RecipeTracker.BuildRecipe(recipeID, isRecraft == true, true)
    if type(recipe) ~= "table" or type(recipe.materials) ~= "table" then
        return nil, L["配方材料数据无效"]
    end
    local materials, byKey = {}, {}
    for _, material in ipairs(recipe.materials) do
        if type(material) ~= "table" then return nil, L["配方材料数据无效"] end
        if material.includeInRestock ~= false then
            local key = Store.Key(material.itemKey or material.itemID)
            local quantity = integer(material.quantity or material.qty, 1)
            quantity = quantity and integer(quantity * crafts, 1)
            if not key or not quantity then return nil, L["配方材料数据无效"] end
            local row = byKey[key]
            if row then
                row.quantity = integer(row.quantity + quantity, 1)
                if not row.quantity then return nil, L["配方材料数据无效"] end
            else
                row = { key = key, quantity = quantity, name = material.name }
                materials[#materials + 1], byKey[key] = row, row
            end
        end
    end
    if #materials == 0 then return nil, L["此配方没有可加入清单的必需材料"] end

    -- Preflight the whole merge, so one invalid/overflowing row cannot partly add.
    for _, row in ipairs(materials) do
        local current = list and list.items[row.key]
        if current then
            local quantity = integer(current.quantity, 0)
            row.quantity = quantity and integer(quantity + row.quantity, 1)
            if not row.quantity or (current.maxUnitPrice ~= nil and not integer(current.maxUnitPrice, 0)) then
                return nil, L["配方材料数据无效"]
            end
            row.current, row.before = current, copy(current)
            row.name, row.cap = current.name or row.name, current.maxUnitPrice
        end
    end

    local created = list == nil
    if created then
        local name = target
        if mode == "temporary" and (type(name) ~= "string" or not name:match("%S")) then
            name = format(L["制作：%s"], recipe.name or recipeID)
        end
        list = Store.CreateList(name, mode == "temporary")
        if not list then return nil, L["无法创建购物清单"] end
    end
    for _, row in ipairs(materials) do
        if not Store.SetListItem(list.id, row.key, row.name, row.quantity, row.cap) then
            if created then Store.DeleteList(list.id)
            else
                for _, restore in ipairs(materials) do
                    if restore.current then
                        for key in pairs(restore.current) do restore.current[key] = nil end
                        for key, value in pairs(restore.before) do restore.current[key] = value end
                    end
                    list.items[restore.key] = restore.current
                end
            end
            return nil, L["无法生成配方材料购物清单"]
        end
    end
    if ns.Emit then ns.Emit("professions:changed")
    elseif ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
    return list
end
