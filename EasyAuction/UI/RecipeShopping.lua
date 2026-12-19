-- Manual recipe shopping stays available independently of the auction house.
local addonName, ns = ...
local CreateFrame, hooksecurefunc = CreateFrame, hooksecurefunc
local type, tonumber, ipairs, tostring = type, tonumber, ipairs, tostring
local format = string.format
local L, W = ns.L, ns.Widgets
local Shopping = {}
ns.RecipeShoppingUI = Shopping
local page, button, dialog, selected

local function closeDialog()
    if dialog then dialog:Hide() end
end

local function submit(mode)
    if not selected then return end
    local target = mode == "existing" and dialog.target:GetValue() or dialog.name:GetText()
    local list, reason = ns.RecipeShopping.Create(selected.recipeID, selected.isRecraft,
        tonumber(dialog.count:GetText()), mode, target)
    if not list then dialog.message:SetText(reason or L["无法生成配方材料购物清单"]); return end
    local message = format(L["已将配方材料加入清单：%s"], list.name)
    if print then print("|cff77bbddEasyAuction|r " .. message) end
    closeDialog()
end

local function buildDialog()
    dialog = W.Surface(page, 0, 0, 340, 386, "panel")
    dialog:ClearAllPoints(); dialog:SetPoint("CENTER", page.SchematicForm, "CENTER")
    dialog:SetFrameStrata("DIALOG"); dialog:SetFrameLevel(page:GetFrameLevel() + 30)
    dialog:SetClampedToScreen(true); dialog:EnableMouse(true)
    W.Text(dialog, L["配方采购清单"], 16, -16, 15, W.color.gold, 270)
    W.Button(dialog, "×", 300, -10, 28, closeDialog)
    dialog.recipe = W.Text(dialog, "", 16, -46, 13, W.color.text, 308)
    W.Text(dialog, L["制作次数"], 16, -80, 12, W.color.text)
    dialog.count = W.Edit(dialog, 112, -72, 80, "1")
    dialog.count:SetNumeric(true); dialog.count:SetMaxLetters(4)
    dialog.help = W.Text(dialog, L["按制作次数加入必需材料；品质材料默认选用最高品质。已有物品会在采购时扣除。"],
        16, -110, 11, W.color.muted, 308)
    dialog.help:SetWordWrap(true)
    dialog.temporary = W.Button(dialog, L["生成临时清单"], 16, -158, 308, function() submit("temporary") end)
    W.Hint(dialog.temporary, L["生成临时清单"], L["临时清单在重载界面或重新登录后清除；取消配方追踪不会删除此清单。"])
    dialog.name = W.Edit(dialog, 16, -198, 184, "")
    dialog.name:SetMaxLetters(80)
    dialog.new = W.Button(dialog, L["新建永久清单"], 208, -198, 116, function() submit("new") end)
    dialog.target = W.Dropdown(dialog, 16, -242, 184, {}, nil, {placeholder = L["选择永久清单"]})
    dialog.existing = W.Button(dialog, L["加入所选清单"], 208, -240, 116, function() submit("existing") end)
    dialog.message = W.Text(dialog, "", 16, -284, 11, W.color.gold, 308)
    dialog.message:SetWordWrap(true)
    local offline = W.Text(dialog, L["无需打开拍卖行即可建单；到拍卖行后可在购物清单中采购。"],
        16, -340, 11, W.color.muted, 308)
    offline:SetWordWrap(true)
    dialog:SetScript("OnHide", function()
        dialog.count:ClearFocus(); dialog.name:ClearFocus(); dialog.target.menu:Hide()
    end)
    for _, edit in ipairs({dialog.count, dialog.name}) do
        edit:SetScript("OnEscapePressed", closeDialog)
    end
    dialog:Hide()
end

local function enabledInSettings()
    return not ns.ProfessionSettings or ns.ProfessionSettings.Get("showNativeShoppingButton") ~= false
end

function Shopping.RefreshVisibility()
    if not button then return end
    local show = selected ~= nil and enabledInSettings()
    button:SetShown(show)
    if not show then closeDialog() end
end

function Shopping.Show()
    if not selected or not enabledInSettings() then return end
    if dialog and dialog:IsShown() then closeDialog(); return end
    if not dialog then buildDialog() end
    local recipe = ns.RecipeTracker.BuildRecipe(selected.recipeID, selected.isRecraft)
    if not recipe then return end
    dialog.recipe:SetText(recipe.name)
    dialog.count:SetText("1")
    dialog.name:SetText(format(L["制作：%s"], recipe.name or tostring(selected.recipeID)))
    dialog.message:SetText("")
    local options = {}
    for _, list in ipairs(ns.Store.GetLists()) do
        if not list.temporary and not list.recipe then options[#options + 1] = {value = list.id, text = list.name} end
    end
    local previous = dialog.target:GetValue()
    local target
    for _, option in ipairs(options) do if option.value == previous then target = previous end end
    dialog.target:SetOptions(options)
    dialog.target:SetValue(target or (options[1] and options[1].value))
    W.Enabled(dialog.existing, #options > 0)
    if #options == 0 then dialog.message:SetText(L["暂无永久清单，可先新建。"]) end
    dialog:Show()
end

function Shopping.Refresh(info, isRecraft)
    local id = type(info) == "table" and (info.recipeID or info.recipeSpellID)
    if isRecraft == nil then isRecraft = type(info) == "table" and info.isRecraft == true end
    if not selected or selected.recipeID ~= id or selected.isRecraft ~= isRecraft then closeDialog() end
    selected = id and {recipeID = id, isRecraft = isRecraft} or nil
    if button then
        Shopping.RefreshVisibility()
        local form = page.SchematicForm
        local quality = form.AllocateBestQualityCheckbox
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 14, quality and quality:IsShown() and 52 or 12)
        local recipe = selected and ns.RecipeTracker.BuildRecipe(id, isRecraft)
        W.Enabled(button, recipe ~= nil and #recipe.materials > 0)
    end
end

function Shopping.Install()
    if page then return true end
    local professions = _G.ProfessionsFrame
    local crafting = professions and professions.CraftingPage
    local form = crafting and crafting.SchematicForm
    if not form or type(form.Init) ~= "function" or type(form.GetRecipeInfo) ~= "function" then return false end
    page = crafting
    if ns.NativeRecipeCostsUI then ns.NativeRecipeCostsUI.Install(page) end
    button = W.Button(page.SchematicForm, L["采购材料"], 0, 0, 112, Shopping.Show, false, 24)
    button:ClearAllPoints(); button:SetPoint("BOTTOMLEFT", page.SchematicForm, "BOTTOMLEFT", 14, 12)
    W.Hint(button, L["配方采购清单"], L["生成临时清单，或新建、加入永久清单。无需打开拍卖行。"])
    page:HookScript("OnHide", closeDialog)
    local function refresh()
        local form = page.SchematicForm
        local transaction = type(form.GetTransaction) == "function" and form:GetTransaction()
        local recraft = transaction and transaction:IsRecraft()
        Shopping.Refresh(form:GetRecipeInfo(), recraft)
    end
    -- Init receives the effective recipe after Blizzard resolves learned ranks,
    -- and also runs when the schematic is cleared or enters recrafting.
    hooksecurefunc(form, "Init", refresh)
    page:HookScript("OnShow", refresh)
    refresh()
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:SetScript("OnEvent", function(_, event, name)
    if not ns.ready then return end
    if event == "TRADE_SKILL_SHOW" or name == addonName or name == "Blizzard_Professions" then Shopping.Install() end
end)
