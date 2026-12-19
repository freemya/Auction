-- luacheck: read globals CreateFrame GetMoneyString BreakUpLargeNumbers GameTooltip date C_Spell C_Item
local _, ns=...
local W,L=ns.Widgets,ns.L
local C=W.color
local Insights={}
ns.AuctionDealsInsights=Insights

local WIDTH,LIST_ROWS=754,5
local EMPTY={}
local emptyModel=ns.AuctionDealsTrends and ns.AuctionDealsTrends.Build() or EMPTY
local format,min,max,floor=string.format,math.min,math.max,math.floor
local function Number(value) return BreakUpLargeNumbers and BreakUpLargeNumbers(value) or tostring(value) end
local function Percent(value) return value and format("%+.1f%%",value*100) or "—" end
local function Money(value) return value and GetMoneyString(floor(value+.5),true) or "—" end
local function Estimate(cost,partial)
    if cost==nil then return L["无价格"] end
    return (partial and "≥ " or "")..Money(cost)
end

local function ItemName(itemID)
    return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
        or format(L["物品 %s"],tostring(itemID))
end
local function Delta(label,value)
    label:SetText(Percent(value))
    W.SetTextRole(label,value and value>0 and "bull" or value and value<0 and "bear" or "muted")
end

local function Cell(parent,text,x,y,width,align,role)
    local label=W.Text(parent,text,x,y,11,C[role or "text"],width)
    label:SetJustifyH(align or "LEFT")
    return label
end

local function Panel(parent,title,x,y,width,height)
    local panel=W.Surface(parent,x,y,width,height,"button")
    W.Text(panel,L[title],9,-8,13,C.gold,width-18)
    return panel
end

local function Line(panel,y,width)
    local line=panel:CreateTexture(nil,"BORDER")
    line:SetPoint("TOPLEFT",9,y)
    line:SetSize(width-18,1)
    W.ThemeTexture(line,"line",.25)
    return line
end

local function RouteStepName(step)
    if type(step.note)=="string" then
        local engine=ns.ProfessionEngine
        local guides=engine and engine.Guides
        return guides and guides.NoteText and guides.NoteText(step.note) or L["指引提示"]
    end
    if step.note then return step.name or L["指引提示"] end
    local name=step.spellID and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(step.spellID)
    local id=step.itemID or step.outputItemID
    return name or (id and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
        or step.name or format(L["配方 %s"],tostring(step.spellID or id or ""))
end

local function CreateRouteDetail(parent,wheel)
    local width=WIDTH-24
    local costX,countX=width-164,width-255
    local panel=W.Surface(parent,12,0,width,1,"input")
    local rows={}
    local header={Cell(panel,L["技能区间"],9,-7,85,nil,"muted"),Cell(panel,L["配方"],108,-7,countX-118,nil,"muted"),
        Cell(panel,L["次数"],countX,-7,75,"RIGHT","muted"),Cell(panel,"",costX,-7,155,"RIGHT","muted")}
    local rule=Line(panel,-24,width)
    local note=Cell(panel,"",9,-7,width-18,nil,"muted")
    panel:EnableMouseWheel(true); panel:SetScript("OnMouseWheel",wheel)

    function panel:Render(steps,message,stepCosts,auto)
        steps=steps or EMPTY
        local hasSteps=#steps>0
        header[4]:SetText(L[auto and "步骤成本" or "材料成本"])
        for _,cell in ipairs(header) do cell:SetShown(hasSteps) end
        rule:SetShown(hasSteps)
        for n,step in ipairs(steps) do
            local row=rows[n]
            if not row then
                row=W.ListRow(panel,4,-25-(n-1)*20,width-8,20)
                row.range=Cell(row,"",5,-4,88,nil,"muted")
                row.icon=W.Icon(row,104,-1,18)
                row.icon:EnableMouse(false)
                row.name=Cell(row,"",128,-4,countX-141)
                row.name:SetWordWrap(false)
                row.count=Cell(row,"",countX-4,-4,75,"RIGHT")
                row.cost=Cell(row,"",costX-4,-4,155,"RIGHT")
                row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",wheel)
                row:SetScript("OnEnter",function(button)
                    local data,breakdown=button.data,button.breakdown
                    if not data or (not data.text and not data.materials and not breakdown) then return end
                    GameTooltip:SetOwner(button,"ANCHOR_RIGHT")
                    GameTooltip:SetText(RouteStepName(data))
                    if data.text then GameTooltip:AddLine(data.text,1,1,1,true) end
                    for _,reagent in ipairs(breakdown and breakdown.materials or data.materials or EMPTY) do
                        local quantity=breakdown and reagent.quantity or reagent.quantity*data.count
                        local detail="× "..Number(quantity)
                        if breakdown then
                            if reagent.reused>0 then detail=detail.." · "..format(L["已复用 %d"],reagent.reused) end
                            detail=detail.." · "..Estimate(reagent.cost)
                        end
                        GameTooltip:AddDoubleLine(ItemName(reagent.itemID),detail)
                    end
                    GameTooltip:Show()
                end)
                row:SetScript("OnLeave",function() GameTooltip:Hide() end)
                rows[n]=row
            end
            local breakdown=stepCosts and stepCosts[n]
            row.data,row.breakdown=step,breakdown
            row:SetShown(true)
            local preparation=step.preparation or step.kind=="prepare"
            local itemID=not step.note and (step.outputItemID or step.itemID)
            local spellID=not step.note and step.spellID
            if itemID then
                row.icon:SetEntry(step.itemKey and step or {itemKey={itemID=itemID,itemLevel=0,itemSuffix=0,battlePetSpeciesID=0}})
            elseif spellID then
                row.icon:SetSpell({spellID=spellID,icon=step.icon or
                    (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID))})
            else row.icon.entry=nil end
            local hasIcon=not not (itemID or spellID)
            row.icon:SetShown(hasIcon)
            row.range:SetText(step.from==step.to and tostring(step.from) or format("%d–%d",step.from,step.to))
            row.name:ClearAllPoints(); row.name:SetPoint("TOPLEFT",hasIcon and 128 or 104,-4)
            row.name:SetText(preparation and (L["备料"].." · "..RouteStepName(step)) or RouteStepName(step))
            W.SetTextRole(row.name,step.note and "muted" or preparation and "gold" or "text")
            if itemID and row.icon.qualityColor then row.name:SetTextColor(unpack(row.icon.qualityColor)) end
            row.count:SetText(step.count and step.count>0 and ("× "..Number(step.count)) or "—")
            local cost=breakdown and breakdown.cost or (auto and (step.cost or step.partialCost) or nil)
            local partial=breakdown and breakdown.unpriced>0 or (auto and step.partialCost~=nil)
            row.cost:SetText(step.note and "—" or Estimate(cost,partial))
            W.SetTextRole(row.cost,cost and "text" or "muted")
        end
        for n=#steps+1,#rows do
            local row=rows[n]
            row.data,row.breakdown,row.icon.entry=nil,nil,nil
            row:SetShown(false)
        end
        local height=hasSteps and 25+#steps*20 or 0
        note:ClearAllPoints(); note:SetPoint("TOPLEFT",9,-height-6)
        note:SetText(message or ""); note:SetShown(message~=nil)
        self:SetHeight(height+(message and 24 or 4))
        return self:GetHeight()
    end
    panel:Hide()
    return panel
end

local function ReadAutoGuides(state,entries,service,target)
    if not service or not service.GetLevelUpGuide then return end
    if state.autoTarget~=target then state.autoUnavailable=nil end
    state.autoTarget=target
    local pending,nextEntry
    for _,entry in ipairs(entries) do
        local guide=service.GetLevelUpGuide({guideKey=entry.key,routeMode="auto",target=target,cachedOnly=true})
        if guide and guide.routeMode=="auto" then
            entry.guide=guide
            pending=pending or guide.pending
        elseif not nextEntry or state.expandedProfession==entry.key then
            nextEntry=entry
        end
    end
    if nextEntry and not pending and not state.autoUnavailable then
        local guide=service.GetLevelUpGuide({guideKey=nextEntry.key,routeMode="auto",target=target,ifIdle=true})
        if guide then
            if guide.routeMode=="auto" then nextEntry.guide=guide end
            if not guide.ok and not guide.pending then state.autoUnavailable=guide end
        end
    end
end

local function Graph(plot,points)
    local lines=plot.indexLines
    for _,line in ipairs(lines) do line:Hide() end
    local ready=#points>=2 and plot.CreateLine~=nil
    plot.high:SetShown(ready); plot.low:SetShown(ready); plot.baseline:SetShown(ready)
    plot.first:SetText(ready and date("%m-%d",points[1].time) or "")
    plot.last:SetText(ready and date("%m-%d",points[#points].time) or "")
    if not ready then return end
    local low,high=100,100
    for _,point in ipairs(points) do low,high=min(low,point.index),max(high,point.index) end
    local margin=max(2,(high-low)*.12)
    low,high=low-margin,high+margin
    local first,last=points[1].day,points[#points].day
    local function Height(value)
        return 6+(plot:GetHeight()-12)*(value-low)/(high-low)
    end
    local function Point(point)
        return 43+(plot:GetWidth()-49)*(point.day-first)/max(1,last-first),Height(point.index)
    end
    plot.high:SetText(format("%.0f",high)); plot.low:SetText(format("%.0f",low))
    plot.baseline:ClearAllPoints()
    plot.baseline:SetPoint("BOTTOMLEFT",plot,"BOTTOMLEFT",43,Height(100))
    local x,y=Point(points[1])
    for index=2,#points do
        local line=lines[index-1]
        if not line then
            line=plot:CreateLine(nil,"ARTWORK")
            line:SetThickness(2)
            lines[index-1]=line
        end
        local nextX,nextY=Point(points[index])
        line:SetColorTexture(unpack(C.gold))
        line:SetStartPoint("BOTTOMLEFT",plot,x,y)
        line:SetEndPoint("BOTTOMLEFT",plot,nextX,nextY)
        line:Show()
        x,y=nextX,nextY
    end
end

function Insights.Create(parent,wheel,openItem)
    local state={sector=nil, page=1}
    local breadth=Panel(parent,"市场涨跌面",0,-31,WIDTH,90)
    local summary=Cell(breadth,"",9,-33,WIDTH-18)
    local activity=Cell(breadth,"",9,-55,WIDTH-18,nil,"muted")
    local breadthBar=CreateFrame("Frame",nil,breadth)
    breadthBar:SetPoint("TOPLEFT",9,-74); breadthBar:SetSize(262,5)
    local bar={}
    for index,role in ipairs({"bull","bear","muted"}) do
        bar[index]=breadthBar:CreateTexture(nil,"ARTWORK")
        W.ThemeTexture(bar[index],role,1)
    end

    local sectors=Panel(parent,"原料板块",0,-133,386,241)
    Cell(sectors,L["在售"],174,-33,47,"RIGHT","muted")
    Cell(sectors,L["比上次"],227,-33,66,"RIGHT","muted")
    Cell(sectors,L["周对比"],299,-33,74,"RIGHT","muted")
    Line(sectors,-50,386)
    local chart=Panel(parent,"板块指数",398,-133,356,241)
    local indexName=Cell(chart,"",9,-32,346)
    local indexRange=Cell(chart,"",9,-51,338,nil,"muted")
    local curve=CreateFrame("Frame",nil,chart)
    curve:SetPoint("TOPLEFT",9,-75); curve:SetSize(338,120)
    curve.indexLines={}
    curve.high=Cell(curve,"",0,-2,36,"RIGHT","muted")
    curve.low=Cell(curve,"",0,-109,36,"RIGHT","muted")
    curve.first=Cell(curve,"",43,-120,54,nil,"muted")
    curve.last=Cell(curve,"",278,-120,54,"RIGHT","muted")
    curve.baseline=curve:CreateTexture(nil,"BORDER")
    curve.baseline:SetSize(289,1)
    W.ThemeTexture(curve.baseline,"line",.55)
    local curveEmpty=Cell(chart,"",9,-93,338,nil,"muted")
    local sample=Cell(chart,"",9,-217,338,nil,"muted")
    local sectorRows={}
    for n=1,8 do
        local row=W.ListRow(sectors,6,-51-(n-1)*22,374,22,function(button)
            if not button.data or state.sector==button.data.key then return end
            state.sector,state.page=button.data.key,1
            state:Refresh(state.report)
        end)
        row.name=Cell(row,"",4,-5,160)
        row.count=Cell(row,"",168,-5,47,"RIGHT")
        row.last=Cell(row,"",221,-5,66,"RIGHT")
        row.week=Cell(row,"",293,-5,74,"RIGHT")
        row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",wheel)
        row:SetScript("OnEnter",function(button)
            local entry=button.data
            if not entry then return end
            GameTooltip:SetOwner(button,"ANCHOR_RIGHT")
            GameTooltip:SetText(L[entry.label])
            GameTooltip:AddDoubleLine(L["比上次"],format(L["%s · %s 种可比"],Percent(entry.lastChange),
                Number(entry.lastCount or 0)))
            if entry.weekDays and entry.weekTime then
                GameTooltip:AddDoubleLine(format(L["距今 %d 日 · %s"],entry.weekDays,date("%m-%d",entry.weekTime)),
                    format(L["%s · %s 种可比"],Percent(entry.weekChange),Number(entry.weekCount or 0)))
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        sectorRows[n]=row
    end

    local material=Panel(parent,"板块材料",0,-386,WIDTH,220)
    local materialTitle=Cell(material,"",122,-10,465,nil,"muted")
    local materialEmpty=Cell(material,L["当前板块暂无在售快照。"],9,-64,WIDTH-18,nil,"muted")
    local columns={{"物品",9,270},{"指导价",284,103},{"价格区间",394,149},{"挂单 / 数量",548,109},{"比上次",664,80}}
    for index,column in ipairs(columns) do
        Cell(material,L[column[1]],column[2],-36,column[3],index==1 and "LEFT" or "RIGHT","muted")
    end
    Line(material,-53,WIDTH)
    local materialRows={}
    for n=1,LIST_ROWS do
        local row=W.ListRow(material,5,-54-(n-1)*26,WIDTH-10,26,function(button)
            if button.data then openItem(button.data) end
        end)
        row.icon=W.Icon(row,4,-2,22,function()
            if row.data then openItem(row.data) end
        end)
        row.cells={Cell(row,"",32,-7,244)}
        for index=2,#columns do
            local column=columns[index]
            row.cells[index]=Cell(row,"",column[2]-5,-7,column[3],"RIGHT")
        end
        row:SetScript("OnEnter",function(button) if button.data then W.Tooltip(button,button.data) end end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",wheel)
        row.icon:EnableMouseWheel(true); row.icon:SetScript("OnMouseWheel",wheel)
        materialRows[n]=row
    end
    local pageLabel=Cell(material,"",9,-195,330,nil,"muted")
    local function Page(delta)
        state.page=state.page+delta
        state:Refresh(state.report)
    end
    local back=W.Button(material,"‹",682,-190,28,function() Page(-1) end,false,22)
    local forward=W.Button(material,"›",715,-190,28,function() Page(1) end,false,22)

    local profession=Panel(parent,"专业冲级材料",0,-618,WIDTH,240)
    local costService=ns.AuctionDealsProfessionCosts
    local routeSelector
    if costService then
        local routes={
            {value="fixed2",text=L["路线1"]},
            {value="wuxian",text=L["路线2"]},
            {value="wuxian_no_patterns",text=L["路线3"]},
        }
        if ns.clientVersion=="1.60.1" then
            routes[#routes+1]={value="auto",text=L["自动计算路线"]}
        end
        routeSelector=W.Dropdown(profession,WIDTH-214,-5,204,routes,function(mode)
            if costService.SetRouteMode(mode) then
                state.autoUnavailable=nil
                ns.AuctionDealsView.Refresh()
            end
        end)
    end
    local professionNote=Cell(profession,"",9,-29,WIDTH-18,nil,"muted")
    local coverageHeading=Cell(profession,L["材料覆盖"],208,-48,116,"RIGHT","muted")
    Cell(profession,L["本次估价"],328,-48,147,"RIGHT","muted")
    local deltaHeading=Cell(profession,L["可比差价"],480,-48,131,"RIGHT","muted")
    local impactHeading=Cell(profession,L["主要影响"],619,-48,124,"RIGHT","muted")
    Line(profession,-64,WIDTH)
    local routeDetail=CreateRouteDetail(profession,wheel)
    local professionRows={}
    for n=1,10 do
        local row=W.ListRow(profession,6,-65-(n-1)*22,WIDTH-12,22,function(button)
            local entry=button.data
            if not entry or (entry.routeMode~="auto" and not entry.steps) then return end
            if state.expandedProfession==entry.key then state.expandedProfession=nil
            else
                state.expandedProfession=entry.key
                state.autoUnavailable=nil
            end
            GameTooltip:Hide()
            ns.AuctionDealsView.Refresh()
        end)
        row.arrow=Cell(row,"",4,-5,14,nil,"gold")
        row.name=Cell(row,"",19,-5,181)
        row.coverage=Cell(row,"",202,-5,116,"RIGHT","muted")
        row.total=Cell(row,"",322,-5,147,"RIGHT")
        row.delta=Cell(row,"",474,-5,131,"RIGHT")
        row.contribution=Cell(row,"",613,-5,124,"RIGHT","muted")
        row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",wheel)
        row:SetScript("OnEnter",function(button)
            local entry=button.data
            if not entry then return end
            GameTooltip:SetOwner(button,"ANCHOR_RIGHT")
            GameTooltip:SetText(entry.name)
            if entry.routeName then GameTooltip:AddLine(entry.routeName,1,.82,0) end
            for _,reagent in ipairs(button.shortfalls or EMPTY) do
                GameTooltip:AddDoubleLine(reagent.name,format(L["缺 x%d"],reagent.quantity).." · "
                    ..Estimate(reagent.cost,reagent.partial))
            end
            if button.guide and button.guide.reason then GameTooltip:AddLine(button.guide.reason,1,1,1,true) end
            if entry.source then GameTooltip:AddLine(entry.source,.65,.72,.72,true) end
            if entry.routeMode=="wuxian_no_patterns" then
                GameTooltip:AddLine(L["免图样仅表示配方没有关联图样物品，仍需满足学习条件。"],1,1,1,true)
            end
            if entry.routeComplete==false then
                GameTooltip:AddLine(L["路线缺段，仅估价已有步骤。"],1,.82,0,true)
                for _,gap in ipairs(entry.gaps) do
                    GameTooltip:AddDoubleLine(L["技能缺口"],format("%d–%d",gap.from,gap.to))
                end
                GameTooltip:AddLine(format(L["已估价 %d / %d 种"],entry.priced,entry.totalMaterials))
            end
            for i=1,min(4,#(entry.contributors or EMPTY)) do
                local part=entry.contributors[i]
                local value=part.change
                if value then
                    GameTooltip:AddDoubleLine((part.name or tostring(part.itemID)).." × "..Number(part.quantity),
                        (value<0 and "−" or "+")..Money(math.abs(value)))
                end
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave",function() GameTooltip:Hide() end)
        professionRows[n]=row
    end

    local moves=Panel(parent,"异动材料",0,0,WIDTH,144)
    local moveNote=Cell(moves,"",9,-32,WIDTH-18,nil,"muted")
    local moveRows={}
    for n=1,4 do
        local row=W.ListRow(moves,6,-49-(n-1)*22,WIDTH-12,22,function(button)
            if button.data then openItem(button.data) end
        end)
        row.name=Cell(row,"",4,-5,312)
        row.reference=Cell(row,"",321,-5,285,"RIGHT","muted")
        row.delta=Cell(row,"",612,-5,124,"RIGHT")
        row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",wheel)
        moveRows[n]=row
    end
    if ns.Style then
        ns.Style:OnTheme(function(palette)
            if palette.key~="blizzard" then return end
            for _,panel in ipairs({breadth,sectors,chart,material,profession,moves}) do
                panel:SetBackdropColor(.104,.112,.13,1)
                panel:SetBackdropBorderColor(.20,.208,.23,1)
            end
        end)
    end

    function state:Refresh(report)
        self.report=report
        local model=report and report.insights or emptyModel
        local stats=report and report.overview
        local market=model.market or EMPTY
        local hasTrend=stats and stats.marketChange~=nil
        summary:SetText(hasTrend and format(L["市场基准 %s · %s 种上涨、%s 种下跌、%s 种持平"],
            Percent(stats.marketChange),Number(stats.priceUp),Number(stats.priceDown),Number(stats.priceFlat))
            or L["累计两次完整扫描后查看涨跌。"])
        activity:SetText(hasTrend and format(L["可比 %s 种 · 典型波动 %s · 挂单 %s · 在售数量 %s"],
            Number(market.compared or stats.matched or 0),Percent(market.typicalMove),
            Percent(market.listingChange),Percent(market.quantityChange)) or "")
        local total=hasTrend and (stats.matched or 0) or 0
        breadthBar:SetShown(total>0)
        if total>0 then
            local counts={stats.priceUp,stats.priceDown,stats.priceFlat}
            local used,left=0,0
            for n,segment in ipairs(bar) do
                used=used+counts[n]
                local right=floor(used*262/total+.5)
                segment:ClearAllPoints(); segment:SetPoint("TOPLEFT",left,0)
                segment:SetSize(max(1,right-left),5); segment:SetShown(right>left)
                left=right
            end
        end

        local data=model.sectors or EMPTY
        local selected
        for _,entry in ipairs(data) do if entry.key==self.sector then selected=entry; break end end
        if not selected then
            for _,entry in ipairs(data) do if entry.count>0 then selected=entry; break end end
            selected=selected or data[1]
            self.sector=selected and selected.key
        end
        local items=selected and selected.items or EMPTY
        for n,row in ipairs(sectorRows) do
            local entry=data[n]
            row:SetShown(entry~=nil); row.data=entry
            if entry then
                row.name:SetText(L[entry.label]); row.count:SetText(report and Number(entry.count) or "—")
                Delta(row.last,entry.lastChange); Delta(row.week,entry.weekChange)
                W.StyleListRow(row,entry==selected,n%2==0)
            end
        end
        local points=selected and selected.series or EMPTY
        local indexValue=selected and selected.index and format("%.1f",selected.index) or "—"
        indexName:SetText(selected and (L[selected.label].." · "..indexValue) or "—")
        local weekLabel=L["周对比 —"]
        if selected and selected.weekDays and selected.weekChange then
            weekLabel=format(L["%d 日 %s"],selected.weekDays,Percent(selected.weekChange))
        end
        indexRange:SetText(selected and format(L["比上次 %s · %s"],Percent(selected.lastChange),weekLabel) or "")
        curveEmpty:SetText(L["需要至少两天的可比材料价格。"])
        curveEmpty:SetShown(#points<2)
        sample:SetText(selected and selected.baseTime and format(L["%s = 100 · 固定篮子 %s 种"],
            date("%m-%d",selected.baseTime),Number(selected.indexCount or 0)) or "")
        Graph(curve,points)

        self.page=min(max(1,self.page),max(1,math.ceil(#items/LIST_ROWS)))
        local first=(self.page-1)*LIST_ROWS+1
        materialTitle:SetText(selected and L[selected.label] or "")
        materialEmpty:SetShown(#items==0)
        for n,row in ipairs(materialRows) do
            local item=items[first+n-1]
            row:SetShown(item~=nil); row.data=item
            if item then
                row.icon:SetEntry(item)
                row.cells[1]:SetText(item.name or tostring(item.itemKey.itemID))
                row.cells[2]:SetText(Money(item.median))
                row.cells[3]:SetText(item.q1 and item.q3 and (Money(item.q1).." – "..Money(item.q3)) or "—")
                row.cells[4]:SetText(Number(item.listingCount).." / "..Number(item.quantity))
                Delta(row.cells[5],item.lastChange)
            else row.icon.entry=nil end
        end
        pageLabel:SetText(#items>0 and format(L["%d–%d / %d"],first,min(first+LIST_ROWS-1,#items),#items) or "")
        local footerY=58+max(1,min(#items-first+1,LIST_ROWS))*26
        pageLabel:ClearAllPoints(); pageLabel:SetPoint("TOPLEFT",9,-footerY-4)
        back:ClearAllPoints(); back:SetPoint("TOPLEFT",682,-footerY)
        forward:ClearAllPoints(); forward:SetPoint("TOPLEFT",715,-footerY)
        material:SetHeight(footerY+(#items>0 and 28 or 4))
        W.Enabled(back,self.page>1); W.Enabled(forward,first+LIST_ROWS<=#items)
        back:SetShown(#items>LIST_ROWS); forward:SetShown(#items>LIST_ROWS)

        local mode=costService and costService.GetRouteMode()
        local auto=mode=="auto"
        local service=ns.Professions
        local costs=report and report.professionCosts or EMPTY
        if routeSelector then routeSelector:SetValue(mode) end
        coverageHeading:SetText(L[auto and "材料缺口" or "材料覆盖"])
        deltaHeading:SetShown(not auto); impactHeading:SetShown(not auto)
        if auto then
            local assistant=ns.ProfessionAssistant
            local options=assistant and assistant.Options and assistant.Options("levelup") or EMPTY
            local target=tonumber(options.target)
            if target~=150 and target~=225 and target~=300 then target=300 end
            costs={}
            for _,entry in ipairs(service and service.GuideProfessions and service.GuideProfessions() or EMPTY) do
                if entry.skillLevel and entry.skillLevel>0 then
                    costs[#costs+1]={key=entry.key,name=entry.label,firstSkill=entry.skillLevel,target=target,
                        routeMode="auto",routeName=L["自动计算路线"]}
                end
            end
            ReadAutoGuides(self,costs,service,target)
            professionNote:SetText(#costs>0 and format(L["当前角色 · 目标 %d · 点击专业展开路线"],target)
                or L["暂无专业记录"])
        else
            professionNote:SetText(#costs>0 and L["固定路线全套材料 · 差价只比较两次都有价的材料"]
                or L["暂无可估价的专业材料路线。"])
        end
        local professionHeight,expanded=65,false
        for n,row in ipairs(professionRows) do
            local entry=costs[n]
            row:SetShown(entry~=nil); row.data,row.guide,row.shortfalls=entry,nil,nil
            if entry then
                row:ClearAllPoints(); row:SetPoint("TOPLEFT",6,-professionHeight)
                professionHeight=professionHeight+22
                local expandable=auto or entry.steps and #entry.steps>0
                local open=expandable and self.expandedProfession==entry.key
                row.arrow:SetText(expandable and (open and "−" or "+") or "")
                W.StyleListRow(row,open,nil)
                row.name:SetText(format(auto and "%s  %d → %d" or "%s  %d–%d",entry.name,entry.firstSkill,entry.target))
                if auto then
                    row.guide=entry.guide or self.autoUnavailable
                    local guide=row.guide
                    local totals=guide and guide.ok and guide.totals
                    local shortfalls,byItem={},{}
                    for _,reagent in ipairs(totals and guide.materials or EMPTY) do
                        if (reagent.shortfall or 0)>0 then
                            local missing=byItem[reagent.itemID]
                            if not missing then
                                missing={name=reagent.name or ItemName(reagent.itemID),quantity=0}
                                shortfalls[#shortfalls+1],byItem[reagent.itemID]=missing,missing
                            end
                            missing.quantity=missing.quantity+reagent.shortfall
                            if reagent.cost==nil then missing.partial=true
                            else missing.cost=(missing.cost or 0)+reagent.cost end
                        end
                    end
                    row.shortfalls=shortfalls
                    row.coverage:SetText(totals and format(L["缺口 %d 项"],#shortfalls) or "—")
                    local unpriced=totals and (totals.unpriced or 0)>0
                    local cost=totals and totals.cost or nil
                    if unpriced and cost==0 then cost=nil end
                    local partial=unpriced or (totals and guide.covered and guide.covered<entry.target)
                    local estimate=totals and Estimate(cost,partial)
                    row.total:SetText(estimate or L[not guide and "待计算" or guide.pending and "计算中" or "路线不可用"])
                    W.SetTextRole(row.total,cost and "text" or "muted")
                else
                    row.coverage:SetText(entry.routeComplete==false and format(L["路线缺 %d 段"],#entry.gaps)
                        or format(L["已估价 %d / %d 种"],entry.priced,entry.totalMaterials))
                    row.total:SetText(entry.total and ((entry.complete and "" or "≥ ")..Money(entry.total)) or "—")
                    W.SetTextRole(row.total,"text")
                end
                local change=entry.change
                row.delta:SetText(auto and "" or change and ((change<0 and "−" or "+")..Money(math.abs(change))) or "—")
                W.SetTextRole(row.delta,change and change>0 and "bear" or change and change<0 and "bull" or "muted")
                local top=(entry.contributors or EMPTY)[1]
                row.contribution:SetText(top and top.name or "")
                if open then
                    local guide=row.guide
                    local message=auto and (guide and (guide.reason or guide.pending and L["正在计算冲级路线…"])
                        or not guide and L["待计算"])
                    local stepCosts=not auto and costService and costService.GetStepCosts and costService.GetStepCosts(entry)
                    routeDetail:ClearAllPoints(); routeDetail:SetPoint("TOPLEFT",12,-professionHeight)
                    professionHeight=professionHeight+routeDetail:Render(guide and guide.steps or entry.steps,message or nil,
                        stepCosts or nil,auto)+4
                    expanded=true
                end
            end
        end
        routeDetail:SetShown(expanded)
        if not expanded then routeDetail:Render() end
        professionHeight=professionHeight+5
        local professionY=386+material:GetHeight()+12
        profession:ClearAllPoints(); profession:SetPoint("TOPLEFT",0,-professionY)
        profession:SetHeight(professionHeight)

        local signals=model.materialMoves or EMPTY
        local low,high=signals.low or EMPTY,signals.high or EMPTY
        local count,lowIndex,highIndex=0,1,1
        for n,row in ipairs(moveRows) do
            local item
            if low[lowIndex] and (n%2==1 or not high[highIndex]) then
                item=low[lowIndex]
                lowIndex=lowIndex+1
            else
                item=high[highIndex]
                highIndex=highIndex+1
            end
            row:SetShown(item~=nil); row.data=item
            row:ClearAllPoints(); row:SetPoint("TOPLEFT",6,-49-count*22)
            if item then
                count=count+1
                row.name:SetText(item.name or tostring(item.itemKey.itemID))
                row.reference:SetText(format(L["指导价 %s · 参考 %s"],Money(item.median),Money(item.referencePrice)))
                Delta(row.delta,item.priceVsReference)
            end
        end
        moveNote:SetText(count>0 and format(L["低于参考区间 %d 种 · 高于参考区间 %d 种"],#low,#high)
            or L["暂无可显示的材料异动。"])
        local movesY=professionY+professionHeight+12
        moves:ClearAllPoints(); moves:SetPoint("TOPLEFT",0,-movesY); moves:SetHeight(54+count*22)
        return movesY+63+count*22
    end
    function state:Clear()
        self.report=nil
        routeDetail:Render(); routeDetail:Hide()
        for _,rows in ipairs({sectorRows,materialRows,professionRows,moveRows}) do
            for _,row in ipairs(rows) do
                row.data,row.guide,row.shortfalls=nil,nil,nil
                if row.icon then row.icon.entry=nil end
            end
        end
    end
    return state
end
