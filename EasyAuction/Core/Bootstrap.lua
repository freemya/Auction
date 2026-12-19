local addonName, ns = ...
local CreateFrame, GetTime, GetServerTime = CreateFrame, GetTime, GetServerTime
local GetRealmName, GetCurrentRegion = GetRealmName, GetCurrentRegion
local GetBuildInfo = GetBuildInfo
local time, date, tostring, type, pairs, ipairs = time, date, tostring, type, pairs, ipairs
local C_Timer, C_AddOns, print = C_Timer, C_AddOns, print
local collectgarbage = collectgarbage
local L = ns.L

ns.Now = GetServerTime or time
ns.Date = date
ns.name = addonName
ns.version = "20261208.2"
_G.EasyAuction12 = ns
local refreshPending
local auctionGCGeneration = 0
function ns.Emit(event, data)
    ns.lastEvent, ns.lastData = event, data
    if ns.NativeRecipeCostsUI then ns.NativeRecipeCostsUI.OnChange(event) end
    if (event == "professions:settings" or event == "professions:import") and ns.RecipeShoppingUI then
        ns.RecipeShoppingUI.RefreshVisibility()
    end
    if ns.MerchantFavorView and ns.MerchantFavorView.Invalidate then ns.MerchantFavorView.Invalidate(event, data) end
    if event == "market:error" then ns.lastError = data end
    if ns.ItemTooltip and ns.ItemTooltip.Refresh then ns.ItemTooltip.Refresh(event, data) end
    if type(ns.AuctionatorCompat) == "table" and ns.AuctionatorCompat.Flush then
        ns.AuctionatorCompat.Flush()
    end
    if ns.UI and ns.UI.OnMarketEvent then ns.UI.OnMarketEvent(event, data) end
    if ns.UI and not refreshPending then
        refreshPending = true
        C_Timer.After(0, function()
            refreshPending = nil
            ns.UI.Refresh()
        end)
    end
end

function ns.Snapshot()
    local count = 0
    if ns.Store then
        for key in pairs(ns.Store.GetItems()) do
            if key then count = count + 1 end
        end
    end
    return { version = ns.version, ready = ns.ready == true, items = count,
        market = ns.Market and ns.Market.Snapshot(),
        ui = ns.UI and ns.UI.Snapshot(), uptime = GetTime() }
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("TRACKED_RECIPE_UPDATE")
for _, event in ipairs({"QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "UPDATE_FACTION", "CURRENCY_DISPLAY_UPDATE", "PLAYER_LEVEL_UP"}) do
    events:RegisterEvent(event)
end
for _, event in ipairs({"BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED"}) do
    pcall(events.RegisterEvent, events, event)
end
local reagentBankEvent = "PLAYERREAGENTBANKSLOTS_CHANGED"
if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid(reagentBankEvent) then
    events:RegisterEvent(reagentBankEvent)
end
for index, event in ipairs({
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED",
    "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASED",
    "COMMODITY_PURCHASE_FAILED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PRICE_UNAVAILABLE", "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_HOUSE_AUCTION_CREATED",
    "AUCTION_HOUSE_POST_ERROR", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "ITEM_DATA_LOAD_RESULT", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
    "AUCTION_MULTISELL_START", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
    "OWNED_AUCTIONS_UPDATED", "AUCTION_CANCELED", "AUCTION_HOUSE_NEW_BID_RECEIVED",
}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(self, event, ...)
    local arg = ...
    if event == "ADDON_LOADED" and arg == addonName then
        _G.EasyAuctionDB12, _G.EasyAuctionGearDB = ns.SavedMarkets.Restore(_G.EasyAuctionDB12, _G.EasyAuctionGearDB)
        if type(_G.EasyAuctionDB12) ~= "table" then _G.EasyAuctionDB12 = {} end
        local scope = tostring(GetCurrentRegion()) .. ":" .. GetRealmName()
        -- 拍卖行情按服务器+阵营隔离；同服务器同阵营的角色共用同一份数据。
        local faction = UnitFactionGroup and UnitFactionGroup("player") -- luacheck: globals UnitFactionGroup
        scope = scope .. ":" .. (type(faction) == "string" and faction ~= "" and faction or "Neutral")
        local buildInfo = type(GetBuildInfo) == "function" and { GetBuildInfo() } or {}
        ns.clientVersion = ns.Presets and ns.Presets.ResolveVersion(buildInfo[1], buildInfo[4])
        if ns.clientVersion == "1.60.1" then
            scope = scope .. ":1.60.1"
        end
        ns.Store.Init(_G.EasyAuctionDB12, scope, tostring(GetCurrentRegion()) .. ":" .. GetRealmName())
        local db = ns.Store.GetDB()
        db.uiPalette = ns.Style and ns.Style:NormalizePaletteKey(db.uiPalette) or db.uiPalette
        if ns.Style then ns.Style:ApplyTheme() end
        if ns.Presets then ns.Presets.Init(buildInfo[1], buildInfo[4]) end
        if ns.ProfessionSettings then ns.ProfessionSettings.Init() end
        if ns.Professions then ns.Professions.Init() end
        -- UI.Open builds the workbench on first use; background services stay headless.
        if ns.Minimap then ns.Minimap.Init() end
        if ns.ItemTooltip then ns.ItemTooltip.Init() end
        if ns.RecipeTracker and ns.RecipeTracker.Init then ns.RecipeTracker.Init() end
        if ns.ProfessionEnhancements then ns.ProfessionEnhancements.Init() end
        if ns.Professions and ns.Professions.Events then
            for index, professionEvent in ipairs(ns.Professions.Events) do
                pcall(self.RegisterEvent, self, professionEvent)
            end
        end
        pcall(self.RegisterEvent, self, "AUCTION_HOUSE_SHOW_NOTIFICATION")
        pcall(self.RegisterEvent, self, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
        pcall(self.RegisterEvent, self, "CHAT_MSG_SYSTEM")
        ns.ready = true
        if ns.Prices and ns.Prices.ScheduleCompaction then ns.Prices.ScheduleCompaction() end
        ns.SavedMarkets.CompactColdMarkets(db, _G.EasyAuctionGearDB, scope)
    elseif event == "PLAYER_LOGOUT" then
        if ns.ready then
            _G.EasyAuctionDB12, _G.EasyAuctionGearDB = ns.SavedMarkets.Pack(_G.EasyAuctionDB12, _G.EasyAuctionGearDB)
        end
    elseif ns.ready then
        local collectAfterClose = event == "AUCTION_HOUSE_CLOSED" and ns.open == true
        if event == "AUCTION_HOUSE_SHOW" then
            auctionGCGeneration = auctionGCGeneration + 1
            ns.UI.Close()
            ns.open = true
        elseif event == "AUCTION_HOUSE_CLOSED" then
            ns.open = false
            ns.UI.Close()
        end
        if event == "ITEM_DATA_LOAD_RESULT" and ns.ViewModel and ns.ViewModel.InvalidateItem then
            ns.ViewModel.InvalidateItem(arg)
        end
        if event == "ITEM_DATA_LOAD_RESULT" and ns.Prices and ns.Prices.RepairLegacyScanItem then
            ns.Prices.RepairLegacyScanItem(arg)
        end
        ns.Market.OnEvent(event, ...)
        if ns.AuctionCancel then ns.AuctionCancel.OnEvent(event, ...) end
        if ns.RecipeTracker and ns.RecipeTracker.OnEvent then ns.RecipeTracker.OnEvent(event, ...) end
        if ns.Professions then ns.Professions.OnEvent(event, ...) end
        if ns.ProfessionPosting then ns.ProfessionPosting.OnEvent(event, ...) end
        if ns.ProfessionEnhancements then ns.ProfessionEnhancements.OnEvent(event, ...) end
        if event == "AUCTION_HOUSE_SHOW" then
            C_Timer.After(0, function()
                if not ns.open then return end
                if ns.Prices and ns.Prices.RepairLegacyScanItems then ns.Prices.RepairLegacyScanItems() end
                ns.UI.Open("buy")
                if ns.ProfessionSettings and ns.ProfessionSettings.Get("autoScan")
                    and ns.Prices and ns.Prices.NeedsScan and ns.Prices.NeedsScan(
                        ns.ProfessionSettings.Get("staleAfterSeconds")) then ns.Market.Scan() end
            end)
        end
        ns.Emit(event, arg)
        if collectAfterClose then
            auctionGCGeneration = auctionGCGeneration + 1
            local generation = auctionGCGeneration
            -- Run once after close handlers release transient data and queued UI work.
            -- Reopening invalidates this request, including rapid open/close cycles.
            C_Timer.After(0.2, function()
                if generation == auctionGCGeneration and not ns.open then
                    collectgarbage("collect")
                end
            end)
        end
    end
end)

SLASH_EASYAUCTION121 = "/ea"
SLASH_EASYAUCTION122 = "/easyauction"
SlashCmdList.EASYAUCTION12 = function(command)
    if not ns.ready then print(L["EasyAuction 尚未初始化"]); return end
    if command == "debug" then
        print("EasyAuction", ns.version, ns.clientVersion, L["已加载"], C_AddOns.IsAddOnLoaded(addonName))
        local details=ns.Market and ns.Market.PurchaseDiagnostics and ns.Market.PurchaseDiagnostics()
        if details and details~="" then
            for line in details:gmatch("[^\n]+") do print(line) end
        end
    elseif command == "gear" and ns.GearAssistant then
        ns.UI.Open("gear")
    elseif command == "favor" then
        ns.UI.Open("merchant")
    elseif command == "deals" and ns.AuctionDeals and ns.AuctionDeals.IsEnabled() then
        ns.UI.Open("deals")
    elseif command == "price" or command == "prices" then
        ns.UI.Open("price")
    else
        ns.UI.Open()
    end
end
