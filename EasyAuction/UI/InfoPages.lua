local addonName, ns = ...
local CreateFrame, GetBuildInfo, C_AddOns = CreateFrame, GetBuildInfo, C_AddOns
local tostring, type, pairs, ipairs, unpack = tostring, type, pairs, ipairs, unpack
local L=ns.L
local W=ns.Widgets; local C=W.color
local P={}; ns.InfoPages=P
local media="Interface\\AddOns\\"..addonName.."\\media\\"

local function section(parent,title,x,y,width,height)
    local panel=W.Surface(parent,x,y,width,height,"panel")
    W.Text(panel,title,18,-18,14,C.gold)
    local rule=panel:CreateTexture(nil,"ARTWORK")
    W.ThemeTexture(rule,"line",0.85); rule:SetPoint("TOPLEFT",18,-46); rule:SetSize(width-36,1)
    return panel
end

local function createWindowScale(row, ui)
    local limits=ui.AuctionWindowScale
    local field=W.Edit(row,520,-5,56,"")
    field:SetSize(56,24); field:SetNumeric(true); field:SetMaxLetters(3); field:SetJustifyH("CENTER")
    W.Text(row,"%",580,-10,11,C.muted)
    local slider=CreateFrame("Slider",nil,row)
    slider:SetPoint("TOPLEFT",258,-5); slider:SetSize(224,24)
    slider:SetOrientation("HORIZONTAL"); slider:EnableMouse(true)
    slider:SetMinMaxValues(limits.min,limits.max); slider:SetValueStep(1); slider:SetObeyStepOnDrag(true)
    local track=slider:CreateTexture(nil,"BACKGROUND")
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(4)
    W.ThemeTexture(track,"line",1)
    slider:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb=slider:GetThumbTexture()
    thumb:SetSize(12,18); W.ThemeTexture(thumb,"gold",1)

    local function refresh()
        local value=ui.GetAuctionWindowScale()
        slider:SetValue(value); field:SetText(tostring(value))
    end
    local function apply(value)
        ui.SetAuctionWindowScale(value)
        refresh()
    end
    local minus=W.Button(row,"-",224,-5,28,function()
        apply(ui.GetAuctionWindowScale()-limits.step)
    end,false,24)
    local plus=W.Button(row,"+",488,-5,28,function()
        apply(ui.GetAuctionWindowScale()+limits.step)
    end,false,24)
    local function release(self,button)
        if button~="LeftButton" or not self:IsEventRegistered("GLOBAL_MOUSE_UP") then return end
        self:UnregisterEvent("GLOBAL_MOUSE_UP")
        apply(self:GetValue())
    end
    slider:SetScript("OnValueChanged",function(_,value)
        field:SetText(tostring(math.floor(value+0.5)))
    end)
    slider:SetScript("OnMouseDown",function(self,button)
        if button=="LeftButton" then self:RegisterEvent("GLOBAL_MOUSE_UP") end
    end)
    slider:SetScript("OnMouseUp",release)
    slider:SetScript("OnEvent",function(self,_,button) release(self,button) end)
    slider:SetScript("OnHide",function(self) self:UnregisterEvent("GLOBAL_MOUSE_UP") end)
    field:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    field:SetScript("OnEscapePressed",function(self) refresh(); self:ClearFocus() end)
    field:HookScript("OnEditFocusLost",function(self) apply(tonumber(self:GetText())) end)
    local help=L["拖动后松开鼠标应用，也可用加减按钮或输入百分比。"]
    for _,control in ipairs({minus,slider,plus,field}) do W.Hint(control,L["拍卖行窗口比例"],help) end
    refresh()
    return refresh
end

function P.CreateGeneralSettings(parent,controls,settings,ui)
    local view=ns.ProfessionSettingsView
    local page=view.CreatePage(parent)
    local rowHeight=view.RowHeight
    local display=view.AddGroup(page,L["价格显示"],4*rowHeight)

    local row=view.AddRow(display,1,L["自动展开价格详情"])
    controls.autoDetails=W.Checkbox(row,L["开启"],226,-8,132,settings().autoDetails~=false,function(checked)
        settings().autoDetails=checked
        if not checked then ui.detailOpen=false; ui.Layout() end
        ui.Refresh()
    end)
    row=view.AddRow(display,2,L["历史范围"])
    controls.historyDays=W.Button(row,"",224,-6,136,function()
        local days=({[1]=7,[7]=30,[30]=1})[settings().historyDays] or 1
        settings().historyDays=days; ui.days=days; ui.Refresh()
    end,false,22)
    local tooltipHelp=L["鼠标提示显示最近采样的单价与在售数量"]
    row=view.AddRow(display,3,L["物品鼠标提示"],tooltipHelp)
    controls.itemTooltip=W.Checkbox(row,L["开启"],226,-8,132,settings().itemTooltip==true,function(checked)
        settings().itemTooltip=checked; ui.Refresh()
    end)
    W.Hint(controls.itemTooltip,L["物品鼠标提示"],tooltipHelp)
    local posting=ns.ProfessionSettings
    local costHelp=L["显示每次制造所需材料的总成本。"]
    row=view.AddRow(display,4,L["显示制造成本"],costHelp)
    local craftCost=W.Checkbox(row,L["开启"],226,-8,132,posting.Get("showNativeCraftCost"),function(checked)
        posting.Set("showNativeCraftCost",checked)
    end)
    W.Hint(craftCost,L["显示制造成本"],costHelp)

    local netPriceHelp=L["鼠标提示中的拍卖价按专业助手设置的手续费率扣费。"]
    row=view.AddRow(display,5,L["税后价格"],netPriceHelp)
    local tooltipNetPrice=W.Checkbox(row,L["开启"],226,-8,132,settings().itemTooltipNetPrice~=false,function(checked)
        settings().itemTooltipNetPrice=checked
        if ns.Emit then ns.Emit("settings:item-tooltip-net-price") end
    end)
    W.Hint(tooltipNetPrice,L["税后价格"],netPriceHelp)

    row=view.AddRow(display,6,L["界面主题"])
    local themeOptions
    if ns.Style and ns.Style.PaletteOrder and ns.Style.Palettes then
        themeOptions={}
        for _,key in ipairs(ns.Style.PaletteOrder) do
            local palette=ns.Style.Palettes[key]
            if palette then themeOptions[#themeOptions+1]={value=key,text=palette.name,palette=palette} end
        end
    end
    if themeOptions and #themeOptions>0 then
        controls.theme=W.Dropdown(row,224,-6,136,themeOptions,function(key)
            if ns.Style then ns.Style:SetPalette(key) end
        end,{height=22,swatch=function(option)
            if option.value=="class" and ns.Style and ns.Style.ClassColor then
                local r,g,b=ns.Style:ClassColor()
                if r then return {r,g,b} end
            end
            return option.palette and option.palette.accent
        end})
        controls.theme:SetValue(ns.Style:Palette().key)
    else
        controls.theme=W.Button(row,"",224,-6,136,function()
            if ns.Style then ns.Style:CyclePalette() end
            ui.Refresh()
        end,false,22)
    end
    row=view.AddRow(display,7,L["闪购列表字号"])
    controls.searchRowSize=W.Dropdown(row,224,-6,136,{
        {value="compact",text=L["紧凑（8 行）"]},
        {value="normal",text=L["标准（6 行）"]},
        {value="large",text=L["大字（5 行）"]},
    },ui.SetSearchRowSize,{height=22})
    controls.searchRowSize:SetValue(settings().searchRowSize)

    local window=view.AddGroup(page,L["窗口显示"],rowHeight)
    row=view.AddRow(window,1,L["拍卖行窗口比例"],nil,true)
    local refreshScale=createWindowScale(row,ui)

    local sale=view.AddGroup(page,L["出售偏好"],3*rowHeight)
    row=view.AddRow(sale,1,L["上架时长"])
    controls.defaultDuration=W.Button(row,"",224,-6,136,function()
        local options=posting.PostDurationOptions
        local value=posting.Get("postDuration")%#options+1
        posting.Set("postDuration",value)
        controls.durationValue=value
        ui.Refresh()
    end,false,22)
    local undercutHelp=L["开启后，按最低在售价减去设定金额出售"]
    row=view.AddRow(sale,2,L["自动压价"],undercutHelp)
    controls.undercut=W.Checkbox(row,L["开启"],226,-8,132,settings().undercut==true,function(checked)
        settings().undercut=checked; ui.Refresh()
    end)
    W.Hint(controls.undercut,L["自动压价"],undercutHelp)
    row=view.AddRow(sale,3)
    W.Text(row,L["压价金额"],8,-10,11,C.text,158)
    controls.undercutAmount=W.MoneyEdit(row,180,-3,180,settings().undercutAmount)
    for _,field in pairs(controls.undercutAmount.fields) do
        field:HookScript("OnEditFocusLost",ui.CommitUndercut)
    end
    if ns.AuctionCancel then
        local cancel=ns.AuctionCancel
        local label=L["允许排在前方的物品数"]
        local help=L["竞争物品超过此数量时标记为被压价。设为 0 时，前面有任何竞争物品就会标记。"]
        row=view.AddRow(sale,4,label,help)
        local ahead=W.Edit(row,282,-5,78,tostring(cancel.NormalizeThreshold(settings().undercutItemsAhead)))
        ahead:SetSize(78,24); ahead:SetNumeric(true); ahead:SetMaxLetters(8); ahead:SetJustifyH("CENTER")
        ahead:SetScript("OnEnterPressed",ahead.ClearFocus)
        ahead:SetScript("OnEscapePressed",function(self)
            self:SetText(tostring(cancel.NormalizeThreshold(settings().undercutItemsAhead)))
            self:ClearFocus()
        end)
        ahead:SetScript("OnEditFocusLost",function(self)
            local value=cancel.NormalizeThreshold(self:GetText())
            if cancel.NormalizeThreshold(settings().undercutItemsAhead)~=value then
                settings().undercutItemsAhead=value
                cancel.ClearChecks()
            end
            self:SetText(tostring(value))
        end)
        W.Hint(ahead,label,help)
    end
    local lowPriceHelp=L["以异常低的价格上架时，先弹出确认框。"]
    row=view.AddRow(sale,5,L["确认低价上架"],lowPriceHelp)
    local lowPrice=W.Checkbox(row,L["开启"],226,-8,132,
        settings().confirmLowPrice~=false,function(checked) settings().confirmLowPrice=checked end)
    W.Hint(lowPrice,L["确认低价上架"],lowPriceHelp)

    page.message:SetTextColor(unpack(C.danger))
    page.resetButton=W.Button(page,L["重置插件…"],616,-400,150,function()
        page.message:SetText("")
        ns.Reset.Request(function(reason) page.message:SetText(reason) end)
    end,false,22)
    page.message:SetWidth(578)
    page.resetButton:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",
        edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    W.ThemeBackdrop(page.resetButton,"dangerBg","danger")
    W.Hint(page.resetButton,L["重置整个插件"],L["清除所有价格、清单与设置。点击后需再次确认。"])
    function page:ApplyTheme()
        if W.IsBlizzardTheme and W.IsBlizzardTheme() then
            W.SetButtonState(page.resetButton,false,false)
            return
        end
        page.resetButton:SetBackdropColor(C.dangerBg[1],C.dangerBg[2],C.dangerBg[3],1)
        page.resetButton:SetBackdropBorderColor(C.danger[1],C.danger[2],C.danger[3],1)
        page.resetButton.label:SetTextColor(C.danger[1],C.danger[2],C.danger[3],1)
    end
    function page:Refresh()
        craftCost:SetChecked(posting.Get("showNativeCraftCost"))
        tooltipNetPrice:SetChecked(settings().itemTooltipNetPrice~=false)
        refreshScale()
    end
    page:ApplyTheme()
    page:SetScript("OnShow",page.Refresh)
    page:SetScript("OnHide",function() ns.Reset.Dismiss() end)
    return page
end

function P.CreateSettings(parent,controls,settings,ui)
    local page=CreateFrame("Frame",nil,parent); page:SetAllPoints()
    local body=CreateFrame("Frame",nil,page)
    body:SetPoint("TOPLEFT",0,-34); body:SetPoint("BOTTOMRIGHT")
    local general=P.CreateGeneralSettings(body,controls,settings,ui)
    local professional=ns.ProfessionSettingsView and ns.ProfessionSettingsView.Create(body)
    local nativeProfession=ns.ProfessionSettingsView and ns.ProfessionSettingsView.Create(body,{"nativeProfession"})
    local data=ns.ProfessionSettingsView and ns.ProfessionSettingsView.CreateData(body)
    local pages={general,professional,nativeProfession,data}; local buttons={}
    page.general,page.professional,page.nativeProfession,page.data=general,professional,nativeProfession,data
    function page:Select(index)
        for position,child in ipairs(pages) do child:SetShown(position==index) end
        for position,button in ipairs(buttons) do
            W.SetButtonState(button,position==index,false)
        end
        self.active=index
        local selected=pages[index]
        if selected and selected.Refresh then selected:Refresh() end
    end
    for index,label in ipairs({L["通用设置"],L["专业助手设置"],L["专业页面设置"],L["数据管理"]}) do
        buttons[index]=W.Tab(page,label,52+(index-1)*154,-4,146,function() page:Select(index) end)
    end
    function page:ApplyTheme()
        for position,button in ipairs(buttons) do W.SetButtonState(button,position==self.active,false) end
        if self.general and self.general.ApplyTheme then self.general:ApplyTheme() end
        if self.professional and self.professional.Refresh then self.professional:Refresh() end
        if self.nativeProfession and self.nativeProfession.Refresh then self.nativeProfession:Refresh() end
        if self.data and self.data.Refresh then self.data:Refresh() end
    end
    page:Select(1)
    return page
end

function P.ApplyTheme()
    if ns.UI and ns.UI.GetSettingsPage then
        local page=ns.UI.GetSettingsPage()
        if page and page.ApplyTheme then page:ApplyTheme() end
    end
end

function P.VersionInfo()
    local build=type(GetBuildInfo)=="function" and {GetBuildInfo()} or {}
    local version=C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName,"Version")
    return {game=build[1] or L["未知"],build=build[2] or L["未知"],interface=build[4] or L["未知"],
        addon=version or ns.version or L["未知"],author="黑科研[童]"}
end

local function copyDialog(page)
    local dialog=W.Surface(page,160,-164,470,136)
    dialog:SetFrameLevel(page:GetFrameLevel()+30); dialog:EnableMouse(true)
    dialog.title=W.Text(dialog,"",16,-16,14,C.gold,388)
    dialog.edit=W.Edit(dialog,16,-48,438,""); dialog.edit:SetMaxLetters(512)
    W.Text(dialog,L["Ctrl+C 复制 · 在浏览器或 QQ 中使用"],16,-94,11,C.muted,410)
    W.Button(dialog,"×",428,-8,30,function() dialog:Hide() end)
    dialog.edit:SetScript("OnEscapePressed",function() dialog:Hide() end)
    dialog.edit:SetScript("OnEnterPressed",function() dialog:Hide() end)
    dialog:SetScript("OnHide",function() dialog.edit:ClearFocus() end)
    dialog:Hide()
    return dialog
end

function P.CreateAbout(parent)
    local page=CreateFrame("Frame",nil,parent); page:SetAllPoints()
    local version=P.VersionInfo()
    page.logo=page:CreateTexture(nil,"ARTWORK")
    page.logo:SetTexture(media.."HekLab-ui.png")
    page.logo:SetTexCoord(0,400/512,0,180/256)
    page.logo:SetPoint("TOPLEFT",24,-24); page.logo:SetSize(240,108)
    W.Text(page,"EasyAuction",292,-28,23,C.text)
    W.Text(page,version.author,294,-63,13,C.gold)
    W.Text(page,(L["插件 %s"]):format(tostring(version.addon)),294,-90,11,C.muted,450)
    W.Text(page,(L["魔兽世界 %s  ·  Build %s  ·  Interface %s"]):format(
        tostring(version.game),tostring(version.build),tostring(version.interface)),294,-111,11,C.muted,450)
    local sponsors=section(page,L["支持榜"],24,-162,360,168)
    W.Text(sponsors,"FollenFang",18,-68,16,C.text)
    W.Text(sponsors,L["感谢支持"],18,-112,11,C.muted,324)
    local thanks=section(page,L["特别鸣谢"],402,-162,364,168)
    W.Text(thanks,L["开发工具支持  ·  FollenFang"],18,-91,11,C.muted,328)
    page.copyDialog=copyDialog(page)
    local function showLink(title,value)
        local dialog=page.copyDialog
        dialog.title:SetText(title); dialog.edit:SetText(value)
        dialog:Show(); dialog.edit:SetFocus(); dialog.edit:HighlightText()
    end
    page.toolkitLink=CreateFrame("Button",nil,thanks)
    page.toolkitLink:SetPoint("TOPLEFT",18,-56); page.toolkitLink:SetSize(225,26)
    page.toolkitLink.label=W.Text(page.toolkitLink,"Lychee Dev Toolkit",0,-5,15,C.text,225)
    page.toolkitLink:SetScript("OnClick",function()
        showLink("Lychee Dev Toolkit","https://github.com/Follen/Lychee-Dev")
    end)
    W.Hint(page.toolkitLink,"Lychee Dev Toolkit",L["点击名称复制工具项目地址"])
    page.toolkitLink:HookScript("OnEnter",function() page.toolkitLink.label:SetTextColor(unpack(C.accent)) end)
    page.toolkitLink:HookScript("OnLeave",function() page.toolkitLink.label:SetTextColor(unpack(C.text)) end)
    W.Text(page,L["保持联系"],24,-359,11,C.muted)
    page.links={}
    local links={
        {id="github",label="GitHub",value="https://github.com/JovenCalme/EasyAuction"},
        {id="discord",label="Discord",value="https://discord.gg/2tAa8yg24"},
        {id="qq",label="QQGroup",value="1033067960"},
        {id="paypal",label="PayPal"},
    }
    for index,link in ipairs(links) do
        local button=W.Button(page,link.label,24+(index-1)*124,-385,112,function()
            if link.value then showLink(link.id=="qq" and L["QQ群"] or link.label,link.value) end
        end)
        W.ButtonIcon(button,media.."about-"..link.id..".tga")
        button.icon:SetTexCoord(0,1,0,1)
        W.Hint(button,link.label,link.value and L["点击复制"] or L["赞助入口暂未开放"])
        W.Enabled(button,link.value~=nil); page.links[link.id]=button
    end
    W.Text(page,L["用心做工具，让游戏更轻松"],540,-397,11,C.muted,226)
    page:SetScript("OnHide",function() page.copyDialog:Hide() end)
    return page
end
