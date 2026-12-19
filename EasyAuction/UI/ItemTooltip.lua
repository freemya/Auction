-- luacheck: ignore addonName
local addonName, ns = ...
local TooltipDataProcessor, Enum = TooltipDataProcessor, Enum
local C_Item, C_AuctionHouse, GetMoneyString = C_Item, C_AuctionHouse, GetMoneyString
local issecretvalue, canaccesstable = issecretvalue, canaccesstable
local type, tonumber, tostring, select, pairs, setmetatable = type, tonumber, tostring, select, pairs, setmetatable
local floor = math.floor
local L = ns.L
local T = {}; ns.ItemTooltip = T
local registered
local visibleItems=setmetatable({}, {__mode="k"})
local marketAtVendor=setmetatable({}, {__mode="k"})
local visibleRecipes=setmetatable({}, {__mode="k"})
local defaultGold, defaultMuted, defaultTip = {0.95, 0.78, 0.25}, {0.66, 0.70, 0.72}, {0.82, 0.92, 0.86}

local function readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function moneyText(amount, gold)
    local price=GetMoneyString(amount,true)
    if type(price)=="string" and price:find("|cff",1,true) then
        price=price:gsub("|cff%x%x%x%x%x%x",string.format("|cff%02X%02X%02X",
            floor(gold[1]*255+0.5),floor(gold[2]*255+0.5),floor(gold[3]*255+0.5)))
    end
    return price
end

local function tooltipColors()
    local muted, tip, accent, gold
    if ns.Style and ns.Style.TooltipColors then
        muted, tip, accent, gold = select(2, ns.Style:TooltipColors())
    end
    return accent or defaultGold, gold or defaultGold, muted or defaultMuted, tip or defaultTip
end

local function addPriceLine(tooltip, label, value, accent, color, indent)
    local index=ns.clientVersion=="1.60.1" and tooltip.NumLines and tooltip:NumLines()+1
    tooltip:AddDoubleLine((indent or "") .. "» " .. label, value,
        accent[1], accent[2], accent[3], color[1], color[2], color[3])
    if not index or not tooltip.GetName then return end
    local name=tooltip:GetName()
    local bodyFont=_G.GameTooltipText
    if not name or not bodyFont or not bodyFont.GetFont then return end
    local font,size,flags=bodyFont:GetFont()
    if not font or not size then return end
    -- Tooltip lines are pooled. A slot previously used by another addon may
    -- retain its large font; reset only the two strings we just populated.
    local left,right=_G[name.."TextLeft"..index],_G[name.."TextRight"..index]
    if left and left.SetFont then left:SetFont(font,size,flags) end
    if right and right.SetFont then right:SetFont(font,size,flags) end
end

-- Consume only the structured vendor SellPrice line. Merchant purchase and
-- repair-cost lines are separate and must retain their native amounts.
function T.VendorPrice(tooltip)
    local db=ns.Store.GetDB()
    if not db or not db.settings or db.settings.itemTooltip~=true or tooltip.isShopping then return end
    if not tooltip.GetPrimaryTooltipData or not tooltip.GetItem or not C_Item or not C_Item.GetItemInfo then return end
    local data=tooltip:GetPrimaryTooltipData()
    if not readable(data) or type(data)~="table" or (canaccesstable and not canaccesstable(data)) then return end
    if not readable(data.id) or type(data.id)~="number" then return end
    local processing=tooltip.GetProcessingTooltipInfo and tooltip:GetProcessingTooltipInfo()
    if processing and processing.tooltipData~=data then return end
    local link=select(2,tooltip:GetItem())
    if not readable(link) then return end
    local price=select(11,C_Item.GetItemInfo(link or data.id))
    if not readable(price) or type(price)~="number" or price<=0 then return end
    local accent, gold = tooltipColors()
    addPriceLine(tooltip, L["卖店价"], moneyText(price, gold), accent, gold)
    -- Keep our price block together before inventory/other addon post-calls.
    marketAtVendor[tooltip]=nil
    if T.Append(tooltip,data) then marketAtVendor[tooltip]=data end
    return true
end

-- Match the price database's auction identity, never another quality ID or item level.
local function itemKey(link, override)
    if not readable(link) or type(link)~="string" then return override end
    local payload=link:match("item:([^|]+)")
    if not payload then return override end
    local fields={}
    for part in (payload..":"):gmatch("([^:]*):") do fields[#fields+1]=part end
    local id=tonumber(fields[1])
    if not id or id<=0 then return override end
    local forever=ns.clientVersion=="1.60.1"
    local suffix=tonumber(fields[7]) or 0
    -- The auction key omits bonus IDs and the factor of scaled suffixes.
    local exact=forever and (suffix<0 or (tonumber(fields[13]) or 0)>0)
    if override then return override, exact end
    local key={itemID=id,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
    local info=C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
    if forever and (not info or not readable(info.isCommodity)
        or type(info.isCommodity)~="boolean") then return end
    if info and readable(info.isCommodity) and info.isCommodity then return key end
    if not C_Item or not C_Item.GetItemInfoInstant then return end
    local classID=select(6,C_Item.GetItemInfoInstant(link))
    if not readable(classID) or not classID then return end
    -- Caged pets require a species identity; an item:82800 link is insufficient.
    if id==82800 then return end
    key.itemSuffix=suffix
    -- Forever non-equipment listings also carry their actual level (recipe
    -- 6344 is keyed at level 17). Retail retains its existing identity rules.
    if forever or classID==2 or classID==4 then
        local level=C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
        if not readable(level) or type(level)~="number" or level<0 or (not forever and level==0) then return end
        key.itemLevel=level
    end
    return key, exact
end

local function equipmentFingerprint(link)
    local purchase=ns.AuctionDealsPurchase
    if purchase and readable(link) then return purchase.EquipmentFingerprint(link) end
end

local function variantPrice(encoded, link)
    local market=ns.Market
    local quote=market.open and market.quotes[encoded]
    if not quote or quote.isCommodity~=false or type(quote.rows)~="table" or type(quote.timestamp)~="number" then return end
    local age=ns.Now()-quote.timestamp
    if age<0 or age>30 then return end
    local fingerprint=equipmentFingerprint(link)
    if not fingerprint then return end
    local price, quantity=nil, 0
    for _, row in ipairs(quote.rows) do
        local unit, count=row.unitPrice, row.quantity
        if type(unit)=="number" and unit>0 and type(count)=="number" and count>0
            and equipmentFingerprint(row.itemLink)==fingerprint then
            if not price or unit<price then price=unit end
            quantity=quantity+count
        end
    end
    return price, quantity
end

local function recordedPrice(encoded)
    local entry=ns.Store.GetItems()[encoded]
    if not entry or not entry.last or entry.last<=0 then return end
    local quantity=entry.quantity
    if entry.bookStatus=="empty" then quantity=0
    elseif quantity==nil and entry.bookStatus=="fresh" then
        quantity=entry.bookQuantity
    end
    if quantity==nil and entry.updated and entry.h then
        local bucket=ns.Prices.GetHour(entry,floor(entry.updated/3600))
        if bucket and bucket[3]==entry.last then quantity=bucket[6] end
    end
    return entry.last, quantity
end

function T.Append(tooltip, data)
    local db=ns.Store.GetDB()
    if not db or not db.settings or db.settings.itemTooltip~=true then return end
    if not readable(data) or type(data)~="table" or (canaccesstable and not canaccesstable(data)) then return end
    if not readable(data.id) or type(data.id)~="number" then return end
    if not tooltip.GetItem or not tooltip.GetPrimaryTooltipData then return end
    -- Ignore appended reagent/embedded tooltips; each rebuild clears and adds one line.
    if tooltip:GetPrimaryTooltipData()~=data then return end
    local record
    if ns.Prices and ns.Prices.Revision then
        record={data=data,revision=ns.Prices.Revision()}
        visibleItems[tooltip]=record
    end
    local link=select(2,tooltip:GetItem())
    local owner=tooltip.GetOwner and tooltip:GetOwner()
    if not readable(owner) then return end
    local gear=ns.GearAssistant
    local row=gear and gear.GetTooltipRow and gear.GetTooltipRow(owner)
    local amount, quantity
    if row and row.id==data.id and readable(link) then
        local fingerprint=row.link~=link and equipmentFingerprint(link)
        if row.link==link or (fingerprint and fingerprint==equipmentFingerprint(row.link)) then
            amount, quantity=row.price, row.count
        end
    end
    if not amount then
        -- SetItemKey tooltips can supply a key even without an instance link.
        local override=owner and type(owner._easyAuctionKey)=="table" and owner._easyAuctionKey or nil
        local key, exact=itemKey(link, override and override.itemID==data.id and override or nil)
        if not key and ns.clientVersion~="1.60.1" then
            key={itemID=data.id,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}
        end
        if not key or key.itemID~=data.id then return end
        local encoded=ns.Store.Key(key)
        if not encoded then return end
        if exact then
            if record then record.variantKey=encoded end
            amount, quantity=variantPrice(encoded,link)
        else
            amount, quantity=recordedPrice(encoded)
        end
    end
    if not amount or amount<=0 then return end
    local accent, gold, muted, tip = tooltipColors()
    local label=L["拍卖价"]
    if db.settings.itemTooltipNetPrice~=false then
        amount=ns.Market.EstimateSaleProceeds(amount,ns.ProfessionSettings.Get("auctionCut"))
        label=L["拍卖价（税后）"]
    end
    -- GetMoneyString 内嵌白色高亮色码，替换为主题金色让金额跟随主题；离线桩无色码时保持原文。
    local price=moneyText(amount,gold)
    local count=tonumber(quantity)
    local valueColor=count and count>0 and tip or (count==0 and {0.95,0.45,0.42} or muted)
    addPriceLine(tooltip, label, price, accent, gold)
    addPriceLine(tooltip, L["在售数"], tostring(quantity or "—"), accent, valueColor)
    if record then record.market=true end
    return true
end

local function addRecipeTotal(tooltip, result, accent, gold, muted)
    if result.cost then
        addPriceLine(tooltip, L["制造成本"], moneyText(result.cost, gold), accent, gold)
        return
    end
    local subtotal
    for _, material in ipairs(result.materials) do
        if material.total then subtotal = (subtotal or 0) + material.total end
    end
    if subtotal then
        local value = ("(%s)  ≥ %s"):format(L["部分缺价"], moneyText(floor(subtotal), gold))
        addPriceLine(tooltip, L["制造成本"], value, accent, gold)
    else
        addPriceLine(tooltip, L["制造成本"], L["缺价"], accent, muted)
    end
end

local function appendRecipeItemCost(tooltip, data)
    if ns.clientVersion ~= "1.60.1" or not ns.ForeverRecipeItems or not ns.NativeRecipeCosts
        or (tooltip.IsForbidden and tooltip:IsForbidden()) or not tooltip.GetPrimaryTooltipData then return end
    if not readable(data) or type(data) ~= "table" or (canaccesstable and not canaccesstable(data))
        or not readable(data.id) or type(data.id) ~= "number" or not ns.ForeverRecipeItems[data.id] then return end
    local primary = tooltip:GetPrimaryTooltipData()
    if not readable(primary) or primary ~= data then return end
    local processing = tooltip.GetProcessingTooltipInfo and tooltip:GetProcessingTooltipInfo()
    if processing and (not readable(processing.tooltipData) or processing.tooltipData ~= data) then return end

    local record = visibleItems[tooltip]
    if not record or record.data ~= data then record = {data = data} end
    record.recipe, record.materials = true, nil
    visibleItems[tooltip] = record
    if not ns.ProfessionEngine.Setting("showNativeCraftCost", true) then return end
    local result = ns.NativeRecipeCosts.ForItem(data.id)
    if not result or #result.materials == 0 then return end
    record.revision, record.materials = ns.Prices.Revision(), result.materials
    addRecipeTotal(tooltip, result, tooltipColors())
end

local function appendRecipeCost(tooltip, link, record)
    if not readable(link) or type(link) ~= "string" then return end
    local payload = link:match("|H([^|]+)|h") or link
    local kind, id, suffix = payload:match("^(%a+):(%d+)(.*)$")
    if (kind ~= "enchant" and kind ~= "spell") or (suffix ~= "" and suffix:sub(1, 1) ~= ":") then return end

    local engine = ns.ProfessionEngine
    record.recipe = true
    visibleRecipes[tooltip] = record
    if not engine.Setting("showNativeCraftCost", true) then return end
    local result = ns.NativeRecipeCosts.ForLink(tonumber(id))
    if not result or #result.materials == 0 then visibleRecipes[tooltip] = nil; return end

    record.revision, record.materials = ns.Prices.Revision(), result.materials
    local accent, gold, muted = tooltipColors()
    addRecipeTotal(tooltip, result, accent, gold, muted)
    if engine.Setting("showNativeReagentCosts", true) then
        for _, material in ipairs(result.materials) do
            local name = material.itemID and engine.ItemName(material.itemID) or L["未定价材料"]
            local value = material.total and moneyText(floor(material.total + 0.5), gold) or L["缺价"]
            addPriceLine(tooltip, ("%s ×%d"):format(name, material.quantity), value,
                accent, material.total and gold or muted, "  ")
        end
    end
end

local function recipeTooltipPostCall(tooltip, data)
    if (tooltip ~= _G.ItemRefTooltip and tooltip ~= _G.GameTooltip) or not tooltip.GetPrimaryTooltipInfo
        or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    local info = tooltip:GetPrimaryTooltipInfo()
    if not readable(info) or type(info) ~= "table" or (canaccesstable and not canaccesstable(info))
        or not readable(info.tooltipData) or not readable(data) or info.tooltipData ~= data then return end
    visibleRecipes[tooltip] = nil
    if not readable(info.getterName) or info.getterName ~= "GetHyperlink" then return end
    local args = info.getterArgs
    if not readable(args) or type(args) ~= "table" or (canaccesstable and not canaccesstable(args)) then return end
    appendRecipeCost(tooltip, args[1], {data = data})
end

local function recipeHyperlinkSet(tooltip, link)
    -- Some hover tooltip builds only expose the link passed to the setter.
    -- The structured post-call can already have appended costs during that same call.
    if visibleRecipes[tooltip] or (tooltip.IsForbidden and tooltip:IsForbidden()) or tooltip:NumLines() == 0 then return end
    local owner = tooltip:GetOwner()
    if not readable(owner) then return end
    appendRecipeCost(tooltip, link, {hoverLink = link, owner = owner})
end

local function refreshTooltip(tooltip, record, event, itemID, revision)
    if (tooltip.IsForbidden and tooltip:IsForbidden()) or not tooltip.IsShown or not tooltip:IsShown() then return end
    if record.hoverLink then
        local owner = tooltip:GetOwner()
        if not readable(owner) or owner ~= record.owner then return end
    else
        if not tooltip.RefreshDataNextUpdate then return end
        local data = tooltip:GetPrimaryTooltipData()
        if not readable(data) or data ~= record.data then return end
    end
    local marketSettingsChanged = record.market and (event == "settings:item-tooltip-net-price"
        or event == "professions:import" or (event == "professions:settings" and (not itemID or itemID == "auctionCut")))
    local changed = (record.revision and record.revision ~= revision) or marketSettingsChanged
        or (record.recipe and (event == "professions:settings" or event == "professions:import"))
        or (record.variantKey and event == "market:search" and type(itemID)=="table"
            and ns.Store.Key(itemID.itemKey)==record.variantKey)
    if not changed and record.materials and event == "ITEM_DATA_LOAD_RESULT" and C_Item and C_Item.IsItemDataCachedByID
        and readable(itemID) and type(itemID) == "number" and C_Item.IsItemDataCachedByID(itemID) then
        for _, material in ipairs(record.materials) do
            if material.itemID == itemID then
                changed = true
                break
            end
        end
    end
    if changed then
        if record.revision then record.revision = revision end
        if record.hoverLink then
            tooltip:SetHyperlink(record.hoverLink)
            if tooltip:NumLines() > 0 then tooltip:Show() end
        else
            tooltip:RefreshDataNextUpdate()
        end
    end
end

function T.Refresh(event, data)
    if not ns.Prices or not ns.Prices.Revision then return end
    local revision=ns.Prices.Revision()
    for tooltip, record in pairs(visibleRecipes) do
        refreshTooltip(tooltip, record, event, data, revision)
    end
    for tooltip, record in pairs(visibleItems) do
        refreshTooltip(tooltip, record, event, data, revision)
    end
end

function T.Init()
    if registered or not TooltipDataProcessor or not TooltipDataProcessor.AddTooltipPostCall
        or not Enum or not Enum.TooltipDataType then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,function(tooltip,data)
        if marketAtVendor[tooltip]==data then
            -- Consume per build, even when a refresh reuses the same data table.
            marketAtVendor[tooltip]=nil
        else
            T.Append(tooltip,data)
        end
        appendRecipeItemCost(tooltip, data)
    end)
    if TooltipDataProcessor.AddLinePreCall and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice then
        TooltipDataProcessor.AddLinePreCall(Enum.TooltipDataLineType.SellPrice,T.VendorPrice)
    end
    if ns.clientVersion == "1.60.1" and ns.NativeRecipeCosts and TooltipDataProcessor.AllTypes then
        TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, recipeTooltipPostCall)
        local hover = _G.GameTooltip
        if hover and hover.SetHyperlink then
            hover:HookScript("OnTooltipCleared", function(tooltip) visibleRecipes[tooltip] = nil end)
            hooksecurefunc(hover, "SetHyperlink", recipeHyperlinkSet)
        end
    end
    registered=true
end
