-- Reuse the Trade Bureau's navigation, list surfaces and purchasing controller.
local _, ns = ...
local W, L = ns.Widgets, ns.L
local V = {}
ns.DarkmoonView = V
local function money(value)
    return value ~= nil and GetMoneyString(math.ceil(value),true) or "—"
end
local function unitMoney(value)
    if value == nil then return "—" end
    if value < 1 then return string.format("%.2f 铜",value) end
    return (value ~= math.floor(value) and "≈ " or "")..money(value)
end
local function method(route) return route and route.method == "craft" and "自制" or "直购" end
local function ticketIcon()
    local currency=C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(515)
    local icon=currency and tonumber(currency.iconFileID)
    return icon and icon>0 and (" |T"..icon..":15:15:0:0|t") or "票"
end
local function position(control,parent,x,y)
    control:ClearAllPoints(); control:SetPoint("TOPLEFT",parent,"TOPLEFT",x,y)
end

function V.Tooltip(row,owner,routeKey)
    local item=row.data
    if not item then return end
    GameTooltip:SetOwner(owner,"ANCHOR_NONE")
    GameTooltip:ClearAllPoints(); GameTooltip:SetPoint("TOPLEFT",row,"BOTTOMLEFT",32,-2)
    GameTooltip:SetText(item.name,1,1,1)
    GameTooltip:AddDoubleLine("每组兑换",string.format("%d个 → %d%s",item.entry.quantity,item.reward,ticketIcon()),1,1,1,0.4,1,0.6)
    local route=routeKey and item[routeKey] or item.route
    local planCost=item.planCost
    if routeKey then planCost=routeKey=="craftRoute" and item.craftPlanCost or item.buyPlanCost end
    if route then
        GameTooltip:AddDoubleLine("计划交付",string.format("%d 个 → %d 票",item.quantity*item.entry.quantity,item.quantity*item.reward),1,1,1,0.4,1,0.6)
        GameTooltip:AddDoubleLine(method(route).."补购",planCost==0 and "无需购买" or money(planCost),1,1,1,1,0.82,0.4)
    end
    local note=item.reason or (item.recipe and not item.craftable and
        (item.recipeState=="unknown" and "配方待读取，请先打开专业窗口。" or "未学配方，自制价仅供参考。"))
        or (item.reputationEstimated and item.maxGroups and ("声望限额：约可换 "..item.maxGroups*item.reward.." 票"))
    if note then GameTooltip:AddLine(note,1,0.7,0.2,true) end
    if item.shortfall and item.shortfall>0 then
        GameTooltip:AddDoubleLine("距目标还差",item.shortfall.." 票",1,1,1,1,0.7,0.2)
    end
    GameTooltip:Show()
end

local function choice(page,row,key,x,routeKey)
    if row[key] then position(row[key],row,x,0); row[key]:SetSize(76,34); return row[key] end
    local control=CreateFrame("Button",nil,row)
    control:SetPoint("TOPLEFT",row,"TOPLEFT",x,0); control:SetSize(76,34)
    control:SetScript("OnClick",function()
        local item=row.data
        local route=item and item[routeKey]
        if not route then return end
        local selected={}
        for k,v in pairs(item) do selected[k]=v end
        selected.route=route
        page:SelectPurchase(selected)
    end)
    control:SetScript("OnEnter",function() V.Tooltip(row,control,routeKey) end)
    control:SetScript("OnLeave",function() GameTooltip:Hide() end)
    control:EnableMouseWheel(true)
    control:SetScript("OnMouseWheel",function(_,delta)
        GameTooltip:Hide(); page.number=page.number+(delta>0 and -1 or 1); page:Render()
    end)
    row[key]=control
    return control
end

function V.Render(page)
    local result=page.result
    if not result then return end
    page.summary:Hide()
    if not page.ticketTotalHeading then page.ticketTotalHeading=W.Text(page,"",562,-76,12,W.color.gold,98) end
    page.ticketTotalHeading:Show()
    local labels={itemHeading={20,"兑换物","LEFT",184},costHeading={214,"成品 / 组","RIGHT",76},
        materialHeading={296,"自制 / 组","RIGHT",76},rewardHeading={378,"兑换比例","CENTER",90},
        unitHeading={474,"每票成本","RIGHT",82},ticketTotalHeading={562,"采购总费","RIGHT",98},
        purchaseHeading={666,"采购建议","RIGHT",108}}
    for key,spec in pairs(labels) do
        page[key]:SetText(L[spec[2]]); page[key]:SetJustifyH(spec[3]); page[key]:SetWidth(spec[4]); position(page[key],page,spec[1],-76)
    end
    local ticket=ticketIcon()
    local rows=result.rows or {}
    local pages=math.max(1,math.ceil(#rows/9))
    page.number=math.max(1,math.min(pages,page.number))
    page.pagination:SetText(page.number.." / "..pages)
    W.Enabled(page.previous,page.number>1); W.Enabled(page.next,page.number<pages)
    page.empty:SetShown(#rows==0)
    page.empty:SetText(result.code=="INVALID_TARGET" and "请输入 0–42000 的计划新增奖券。"
        or result.code=="INVALID_BONUS" and "请输入 0–10% 的实际声望加成。" or "暂无可用兑换物。")
    for index,row in ipairs(page.rows) do
        local item=rows[(page.number-1)*9+index]
        row.data=item; position(row,page,12,-99-(index-1)*36); row:SetShown(item~=nil)
        row.tagTop:Hide(); row.tagBottom:Hide()
        W.StyleListRow(row,item and item.entry.id==page.selectedID)
        local recommended=item and item.recommended and item.reached==true or false
        row.recommendationFill:SetShown(recommended)
        row.recommendationMark:SetShown(recommended)
        for _,control in ipairs({row.cost,row.materialCost,row.unit,row.purchase,row.owned}) do control:SetJustifyH("RIGHT") end
        row.reward:SetJustifyH("CENTER")
        if not row.ticketTotal then row.ticketTotal=W.Text(row,"",550,-9,12,W.color.gold,98) end
        row.ticketTotal:Show(); row.ticketTotal:SetJustifyH("RIGHT")
        if not row.recipeStatus then row.recipeStatus=W.Text(row,"",284,-18,11,W.color.warning,76) end
        row.recipeStatus:Hide(); row.recipeStatus:SetJustifyH("RIGHT")
        local columns={cost={202,76},materialCost={284,76},reward={366,90},unit={462,82},purchase={654,108},owned={654,108}}
        for key,spec in pairs(columns) do position(row[key],row,spec[1],key=="purchase" and -1 or key=="owned" and -18 or -9); row[key]:SetWidth(spec[2]) end
        row.name:SetWidth(156); row.detail:SetWidth(156)
        if item then
            local quote=result.prices[item.entry.id]
            local meta=row.icon:SetEntry({itemKey=quote and quote.itemKey or {itemID=item.entry.id},name=item.name})
            local name=item.name
            if meta and meta.qualityKnown and C_Item and C_Item.GetItemQualityColor then
                local r,g,b=C_Item.GetItemQualityColor(meta.quality)
                if r and g and b then name=string.format("|cff%02x%02x%02x%s|r",r*255,g*255,b*255,name) end
            end
            if recommended then name="|cff65df91推荐·|r"..name end
            row.name:SetText(name); row.materialIcon:Hide()
            position(row.detail,row,38,-18)
            local note=item.reason or (item.route and (item.planCost==0 and "使用已有物品" or item.route.method=="craft" and "材料自制" or "成品直购"))
            if item.maxGroups and not item.reason then
                note="声望限额约"..item.maxGroups*item.reward.."票"
            end
            position(row.name,row,38,note and -1 or -9)
            row.detail:SetText(note or "")
            row.cost:SetText(money(item.directCost))
            local craftPrice=money(item.craftCost)
            if not item.craftable then craftPrice="|cffaaaaaa"..craftPrice.."|r" end
            row.materialCost:SetText(item.recipe and craftPrice or "—")
            if item.recipe and not item.craftable then
                position(row.materialCost,row,284,-1)
                row.recipeStatus:SetText(item.recipeState=="unknown" and "|cffffaa33配方待读取|r" or "|cffffaa33未学配方|r")
                row.recipeStatus:Show()
            end
            row.reward:SetText(string.format("%d个 → %d%s",item.entry.quantity,item.reward,ticket))
            row.unit:SetText(unitMoney(item.unitCost))
            local received=item.quantity*item.reward
            local required=item.quantity*item.entry.quantity
            local needed=math.max(0,required-(item.inventory and item.inventory.total or 0))
            local action=item.planCost==0 and "用已有" or item.route and item.route.method=="craft" and "制作" or "购买"
            local quantity=item.planCost==0 and required or needed
            if action=="制作" and item.recipe and item.recipe.quantity then quantity=math.ceil(needed/item.recipe.quantity)*item.recipe.quantity end
            local suggestion=string.format("%s %d个",action,quantity)
            if recommended then suggestion="|cff65df91"..suggestion.."|r" end
            row.purchase:SetText(item.route and suggestion or "—")
            row.owned:SetText(item.route and ((item.reached==false and "|cffffaa33声望限额：约" or "可得 ")..received.."票|r") or "")
            row.ticketTotal:SetText(item.route and money(item.planCost) or "—")
            choice(page,row,"directChoice",202,"buyRoute"):SetShown(item.buyRoute~=nil)
            choice(page,row,"craftChoice",284,"craftRoute"):SetShown(item.craftRoute~=nil)
        end
    end
end

function V.Refresh(page,immediate)
    local target=tonumber(page.target:GetText())
    if not target or target~=math.floor(target) or target<0 or target>42000 then target=nil end
    local bonus=tonumber(page.bonus:GetText())
    if not bonus or bonus~=math.floor(bonus) or bonus<0 or bonus>10 then bonus=nil end
    local revision=ns.Prices and ns.Prices.Revision and ns.Prices.Revision() or 0
    local key="tickets:"..tostring(target)..":"..tostring(bonus)..":"..revision
    if not page.dirty and page.cacheKey==key then return end
    if not immediate then
        if page.pendingKey~=key then page.pendingKey=key; page:Invalidate(true) end
        return
    end
    page.revisionToken=99999999999999999999999999999
    page.dirty,page.cacheKey,page.pendingKey=false,key,nil
    if bonus then ns.MerchantFavor.Runtime.repBonus=bonus end
    local reputation=ns.Darkmoon.Reputation and ns.Darkmoon.Reputation()
    local balance="当前奖券："..tostring(ns.Darkmoon.CountTickets() or "—")
    if reputation and reputation.current~=nil then balance=balance.." · 暗月声望："..reputation.current end
    page.balance:SetText(balance)
    page.result=bonus and ns.Darkmoon.Build(target) or {code="INVALID_BONUS",rows={},prices={}}
    local best=page.result.partial or page.result.recommended
    page.footer:SetText(target==0 and "目标为 0，无需采购。" or page.result.partialRecommendation and best
        and string.format("当前方案可换 %d 票，距目标还差 %d 票",best.quantity*best.reward,best.shortfall or 0)
        or "点击方案采购 · 点击费用可选择直购或自制")
    page:Render()
end
