-- CEMEH HUB v1 | Permanent display label. Keep v1 across all future edits.
local body=[====[
local buildReload,previousJoin,carriedSettings,reportBoot=...
-- CEMEH HUB | MM2
-- Client script. Optional executor APIs are detected at runtime.
-- MM2 map and voting UI layouts may change; see status labels.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local player = Players.LocalPlayer
if not player then error("LocalPlayer unavailable") end
local playerGui = player:WaitForChild("PlayerGui", 15)
if not playerGui then error("PlayerGui timeout") end

local CFG = {
    PauseMs = 1000, MaxPauseMs = 5000,
    FloorClearance = 0.65, MaxFloorThickness = 6, TurnRate = 15,
    VoteCycles = 3,
    -- Approximate preferences, normalized names without spaces.
    SingleLevel = {office2=true,office3=true,workplace=true},
    LargeMaps = {factory=true,milbase=true,militarybase=true,hotel=true,hotel2=true,
        researchfacility=true,biolab=true,logcabin=true},
    BagThreshold = 50, AboveHeight = 35, SearchInterval = 0.35, TouchTimeout = 0.9,
    TouchInterval = 0.25
}
local state = {
    grab=false, sheriff = false, combat = false, farm = false, above = false, afk = true, vote = true,
    season=1, tint=0, alpha=12, silent=false,aimlock=false,fireKey="Q",esp=false,names=false,autoReset=false, fast=false, under=false, speed=10, autoPause = false, pauseMs = CFG.PauseMs, cycles = CFG.VoteCycles
}
local alive = true
local connections = {}
local function bind(signal, fn)
    local connection = signal:Connect(fn)
    table.insert(connections, connection)
    return connection
end
local function optional(name)
    local envs = {}
    pcall(function() if getgenv then table.insert(envs, getgenv()) end end)
    pcall(function() if getfenv then table.insert(envs, getfenv()) end end)
    for _, env in ipairs(envs) do
        local ok, fn = pcall(function() return env[name] end)
        if ok and type(fn) == "function" then return fn end
    end
end

-- Save only user choices, never live round, player positions or connection state.
local prefs={keys={"farm","above","afk","vote","combat","sheriff"}}
prefs.path="CemehHub_"..tostring(game.PlaceId).."_"..tostring(player.UserId)..".json"
function prefs.storage()
    prefs.read=optional("readfile") or (type(readfile)=="function" and readfile)
    prefs.write=optional("writefile") or (type(writefile)=="function" and writefile)
end
prefs.storage()
prefs.queue=optional("queue_on_teleport") or optional("queueonteleport")
prefs.msg="Save current controls for the next launch."
prefs.http=game:GetService("HttpService")
function prefs.decode(raw)
    if type(raw)~="string" or #raw>4096 then return end
    local ok,p=pcall(function() return prefs.http:JSONDecode(raw) end)
    if not ok or type(p)~="table" or p.version~=1 or p.owner~=player.UserId or p.place~=game.PlaceId then return end
    for _,k in ipairs(prefs.keys) do if type(p[k])~="boolean" then return end end
    local function valid(n,lo,hi)
        return type(n)=="number" and n>=lo and n<=hi and n%1==0
    end
    if not valid(p.pauseMs,0,CFG.MaxPauseMs) or not valid(p.cycles,1,20) then return end
    if p.userId~=nil and (not valid(p.userId,1,9007199254740991) or type(p.username)~="string"
        or #p.username>32 or not p.username:match("^[%w_]+$")) then return end
    return p
end
function prefs.load(imported)
    local raw=imported or carriedSettings
    local p=prefs.decode(raw)
    if imported and not p then return false end
    if not p and prefs.read then
        local ok,bytes=pcall(prefs.read,prefs.path)
        if ok then
            raw=bytes
            p=prefs.decode(bytes)
            if not p then prefs.msg="Invalid settings file. Defaults loaded." end
        end
    end
    if not p then return end
    for _,k in ipairs(prefs.keys) do state[k]=p[k] end
    for key,bounds in pairs({season={1,4},tint={0,7},alpha={0,60}}) do
        local n=p[key]
        if type(n)=="number" and n%1==0 and n>=bounds[1] and n<=bounds[2] then state[key]=n end
    end
    state.combat=p.combat==true or p.after50==true
    state.autoReset=p.autoReset==true
    state.grab=p.grab==true
    state.fast=p.fast==true and not state.farm
    state.under=p.under==true and not state.fast and not state.farm
    state.silent=p.silent==true
    state.aimlock=p.aimlock==true
    if type(p.fireKey)=="string" and p.fireKey:match("^[A-Z]$") then state.fireKey=p.fireKey end
    state.esp=p.esp==true
    state.names=state.esp and p.names==true
    if type(p.speed)=="number" and p.speed>=10 and p.speed<=32 then state.speed=math.floor(p.speed) end
    state.autoPause=p.autoPause==true
    state.pauseMs,state.cycles=p.pauseMs,p.cycles
    prefs.userId,prefs.username=p.userId,p.username
    prefs.raw=raw
    prefs.msg="Saved settings restored."
    return true
end
prefs.load()

-- 1. GUI parent and cleanup of a previous launch
local parents = {playerGui}
pcall(function() table.insert(parents, game:GetService("CoreGui")) end)
local getHiddenGui = optional("gethui")
if getHiddenGui then
    pcall(function() table.insert(parents, getHiddenGui()) end)
end
for _, parent in ipairs(parents) do
    pcall(function()
        for _, name in ipairs({"CemehMM2", "MM2DeltaFarmGui", "MM2AutoFarm"}) do
            local old = parent:FindFirstChild(name)
            if old then old:Destroy() end
        end
    end)
end

local gui = Instance.new("ScreenGui")
gui.Name = "CemehMM2"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
for i = 1, #parents do
    local ok = pcall(function() gui.Parent = parents[i] end)
    if ok and gui.Parent then break end
end
if not gui.Parent then gui:Destroy(); error("Cannot attach ScreenGui") end

-- 2. Black dashboard. All controls are local, no remote UI libraries.
local C={black=Color3.fromRGB(10,10,10),card=Color3.fromRGB(21,21,22),
    line=Color3.fromRGB(48,48,50),ink=Color3.fromRGB(245,245,245),
    dim=Color3.fromRGB(174,174,180),field=Color3.fromRGB(36,36,38)}
local ui={cards={},chips={},swatches={},tabs={},icons={},tweens={},accent=C.ink}
do
    local rgb=Color3.fromRGB
    ui.seasons={
        {"Winter","❄",rgb(9,18,35),rgb(25,40,62),rgb(103,217,255)},
        {"Spring","✿",rgb(23,17,34),rgb(51,34,60),rgb(253,160,202)},
        {"Summer","☀",rgb(6,27,30),rgb(16,51,54),rgb(80,233,188)},
        {"Autumn","✦",rgb(31,19,15),rgb(59,37,29),rgb(255,169,95)}
    }
    ui.colors={rgb(101,214,255),rgb(102,233,182),rgb(255,200,98),rgb(255,139,112),
        rgb(255,148,193),rgb(185,157,255),rgb(242,246,255)}
    C.ink=rgb(241,246,254)
    C.dim=rgb(181,192,209)
    C.line=rgb(64,77,96)
    C.field=rgb(44,55,73)
end
local px=UDim2.fromOffset
local function make(class,parent,props)
    local o=Instance.new(class)
    for k,v in pairs(props or {}) do o[k]=v end
    o.Parent=parent
    return o
end
local function rounded(o,r,edge)
    make("UICorner",o,{CornerRadius=UDim.new(0,r)})
    if edge then make("UIStroke",o,{Color=C.line,Thickness=1,ApplyStrokeMode=Enum.ApplyStrokeMode.Border}) end
    return o
end
local function box(parent,x,y,w,h,color)
    return make("Frame",parent,{Position=px(x,y),Size=px(w,h),BackgroundColor3=color or C.black,
        BorderSizePixel=0,BackgroundTransparency=color and 0 or 1})
end
local function text(parent,s,x,y,w,h,n,bold,color)
    return make("TextLabel",parent,{Text=s,Position=px(x,y),Size=px(w,h),BackgroundTransparency=1,
        Font=bold and Enum.Font.GothamBold or Enum.Font.Gotham,TextSize=n or 14,
        TextColor3=color or C.ink,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd})
end
local function button(parent,s,x,y,w,h,light)
    return rounded(make("TextButton",parent,{Text=s,Position=px(x,y),Size=px(w,h),BorderSizePixel=0,
        BackgroundColor3=light and C.ink or C.field,TextColor3=light and C.black or C.ink,
        Font=Enum.Font.GothamBold,TextSize=14,AutoButtonColor=true}),9)
end
local canvas=box(gui,0,0,0,0)
canvas.Size=UDim2.fromScale(1,1)
local panel=rounded(box(canvas,0,0,690,394,C.black),17,true)
panel.Visible=false
panel.Active=true
local floating=button(canvas,"HUB",10,92,60,42,false)
floating.Visible=false
ui.side=rounded(box(panel,0,0,158,480,C.card),16)
ui.brand=text(panel,"CEMEH",19,13,102,34,19,true)
ui.mark=text(panel,"",116,13,36,34,23,true)
ui.motif=text(panel,"",0,12,78,32,16,true)
ui.motif.TextXAlignment=Enum.TextXAlignment.Center
ui.motif.TextTransparency=0.25
ui.divider=box(panel,158,14,1,450,C.line)
ui.divider.BackgroundTransparency=0.56
ui.footer=text(panel,"",18,0,128,24,13,true)
ui.user=text(panel,"@"..(player.Name or "Player"),18,0,127,22,12,false,C.dim)
local title=text(panel,"Main",178,8,225,46,17,true)
title.Active=true
local hide=button(panel,"–",636,12,38,38)
local scroll=make("ScrollingFrame",panel,{BackgroundTransparency=1,BorderSizePixel=0,
    Position=px(12,103),Size=UDim2.new(1,-24,1,-115),CanvasSize=px(0,0),
    ScrollBarThickness=3,ScrollBarImageColor3=C.dim,ScrollingDirection=Enum.ScrollingDirection.Y})
local function card(name,h)
    local c=rounded(box(scroll,0,0,319,h,C.card),12,true)
    table.insert(ui.cards,c)
    text(c,name,16,7,285,32,16,true)
    box(c,16,43,287,1,C.line).BackgroundTransparency=0.55
    return c
end
local farm=card("Auto Farm",365)
local above=card("Above Map",113)
local voting=card("Map Voting",268)
local client=card("Session",114)
ui.reportCard=card("Discord Webhook",224)
ui.reportCard.Position=px(4,645)
local sheriffCard=card("Sheriff",421)
local combatCard=card("Murderer",180)
local protectCard=card("Murderer · Whitelist",180)
local tabMain=button(panel,"Main",16,60,91,33)
local tabRole=button(panel,"Abilities",115,60,116,33)
local tabServer=button(panel,"Server",239,60,96,33)
ui.tab=button(panel,"Hub",0,0,70,33)
ui.espTab=button(panel,"ESP",0,0,64,33)
ui.espCard=card("Player ESP",222)
ui.espCard.Position=px(4,3)
box(sheriffCard,16,196,287,1,C.line).BackgroundTransparency=0.55
ui.aim=box(sheriffCard,0,151,319,269)
ui.tabs={tabMain,tabRole,ui.espTab,tabServer,ui.tab}
for i,t in ipairs(ui.tabs) do
    ui.icons[i]=text(t,({"◇","◎","◉","≡","⚙"})[i],12,0,26,38,18,true)
end
ui.editor=card("Appearance",353)
local servers=card("Servers",198)
local settingsCard=card("Settings",290)
local joinSmall=button(servers,"Join Small Server",16,56,287,38,true)
joinSmall.Name="JoinSmallServer"
local manual=button(servers,"Rejoin Current Server",16,102,287,38)
local saveSettings=button(settingsCard,"Save Settings",16,55,287,38,true)
local unload=button(settingsCard,"Unload Hub",16,240,287,38)
local saveStatus=text(settingsCard,prefs.msg,16,96,287,48,12,false,C.dim)
saveStatus.TextWrapped=true
saveStatus.TextTruncate=Enum.TextTruncate.None
ui.code=rounded(make("TextBox",settingsCard,{Position=px(16,147),Size=px(287,36),BackgroundColor3=C.field,
    TextColor3=C.ink,PlaceholderColor3=C.dim,Text="",PlaceholderText="Settings code · copy or paste",TextSize=12,
    ClearTextOnFocus=false,ClipsDescendants=true,BorderSizePixel=0,Font=Enum.Font.Gotham}),8)
ui.copy=button(settingsCard,"Copy code",16,192,139,36)
ui.import=button(settingsCard,"Apply code",163,192,140,36)
local page="Main"
function ui.nav()
    for i,t in ipairs(ui.tabs) do
        local active=t.Text==page
        t.BackgroundColor3=ui.accent
        t.BackgroundTransparency=active and 0.84 or 1
        t.TextColor3=active and ui.accent or C.dim
        ui.icons[i].TextColor3=t.TextColor3
    end
    title.Text=ui.wide and page or "CEMEH   /   "..page
end
local function showTab(name)
    if ui.closePicker then ui.closePicker() end
    page=name
    local groups={
        Main={{farm,above,voting},788},
        ESP={{ui.espCard},235},
        Abilities={{combatCard,protectCard,sheriffCard},824},
        Server={{servers,settingsCard,client,ui.reportCard},883},
        Hub={{ui.editor},366}
    }
    for key,group in pairs(groups) do
        for _,item in ipairs(group[1]) do item.Visible=key==page end
    end
    ui.nav()
    scroll.CanvasSize=px(0,groups[name][2])
    scroll.CanvasPosition=Vector2.zero
end
bind(ui.espTab.Activated,function() showTab("ESP") end)
bind(ui.tab.Activated,function() showTab("Hub") end)
bind(tabMain.Activated,function() showTab("Main") end)
bind(tabRole.Activated,function() showTab("Abilities") end)
bind(tabServer.Activated,function() showTab("Server") end)
showTab("Main")
local combatStatus=text(combatCard,"Auto attack: off",16,88,287,42,13,false,C.dim)
combatStatus.TextWrapped=true
combatStatus.TextTruncate=Enum.TextTruncate.None
ui.combatHint=text(combatCard,"Whitelist is last · requires 50 coins",16,135,288,30,12,false,C.dim)
local prevPlayer=button(protectCard,"‹",14,57,37,37)
local nextPlayer=button(protectCard,"›",268,57,37,37)
local choice=text(protectCard,"Random",53,57,213,37,14,true)
choice.TextXAlignment=Enum.TextXAlignment.Center
local protectedLabel=text(protectCard,"One random survivor per round",16,101,289,31,12,false,C.dim)
local randomButton=button(protectCard,"Use random",15,133,289,34)
local selectedId,selectedName,sparedId
local function selectProtected(id,name)
    selectedId,selectedName,sparedId=id,name,nil
    choice.Text=name and ("@"..name) or "Random"
    protectedLabel.Text=name and "Protected until 50 coins" or "One random player until 50 coins"
end
selectProtected(prefs.userId,prefs.username)
local function savePrefs()
    if prefs.saving then return end
    prefs.saving=true
    local p={version=1,owner=player.UserId,place=game.PlaceId,season=state.season,tint=state.tint,alpha=state.alpha,autoReset=state.autoReset,silent=state.silent,aimlock=state.aimlock,fireKey=state.fireKey,esp=state.esp,names=state.names,grab=state.grab,fast=state.fast,under=state.under,speed=state.speed,pauseMs=state.manualMs,autoPause=state.autoPause,
        cycles=state.cycles,userId=selectedId,username=selectedName}
    for _,k in ipairs(prefs.keys) do p[k]=state[k] end
    prefs.storage()
    local ok,raw=pcall(function() return prefs.http:JSONEncode(p) end)
    local status="Could not save settings."
    if ok and prefs.decode(raw) then
        prefs.raw=raw
        ui.code.Text=raw
        local verified=false
        if prefs.write and prefs.read then
            local wrote,result=pcall(prefs.write,prefs.path,raw)
            if wrote and result~=false then
                for attempt=1,3 do
                    local readOK,bytes=pcall(prefs.read,prefs.path)
                    if readOK and type(bytes)=="string" and bytes:match("^%s*(.-)%s*$")==raw then
                        verified=true
                        break
                    end
                    if attempt<3 and task.wait then task.wait(0.1) end
                end
            end
        end
        if verified then
            status="Saved on this device. Restores at launch."
        elseif prefs.queue then
            status="Teleport only · copy code for manual restart."
        else
            status="File not verified · copy the settings code."
        end
    end
    prefs.saving=false
    saveStatus.Text=status
    ui.note.Text=status
end
bind(saveSettings.Activated,savePrefs)
bind(ui.copy.Activated,function()
    savePrefs()
    if not prefs.raw then return end
    local copy=optional("setclipboard") or setclipboard
    local ok,result=pcall(copy,prefs.raw)
    saveStatus.Text=ok and result~=false and "Settings code copied." or "Select and copy the code in the field."
end)

local function shiftPlayer(dir)
    local list={}
    for _,p in ipairs(Players:GetPlayers()) do
        if p~=player then table.insert(list,p) end
    end
    table.sort(list,function(a,b) return a.Name:lower()<b.Name:lower() end)
    local current=0
    for i,v in ipairs(list) do if v.UserId==selectedId then current=i end end
    local pick=list[(current+dir)%(#list+1)]
    selectProtected(pick and pick.UserId,pick and pick.Name)
end
bind(prevPlayer.Activated,function() shiftPlayer(-1) end)
bind(nextPlayer.Activated,function() shiftPlayer(1) end)
bind(randomButton.Activated,function() selectProtected(nil,nil) end)

local toggles={}
local onToggle
function ui.animate(obj,props,smooth)
    if ui.tweens[obj] then ui.tweens[obj]:Cancel(); ui.tweens[obj]=nil end
    if smooth and TweenInfo then
        local tw=game:GetService("TweenService"):Create(obj,TweenInfo.new(0.17,Enum.EasingStyle.Quad,Enum.EasingDirection.Out),props)
        ui.tweens[obj]=tw
        tw:Play()
    else
        for k,v in pairs(props) do obj[k]=v end
    end
end
local function redraw(smooth)
    for key,pair in pairs(toggles) do
        local on=state[key]
        ui.animate(pair[1],{BackgroundColor3=on and ui.accent or C.line},smooth)
        ui.animate(pair[2],{Position=px(on and 22 or 3,3),BackgroundColor3=on and C.ink or C.dim},smooth)
    end
end
local function toggle(parent,key,name,y)
    local hit=button(parent,"",12,y,295,37)
    hit.BackgroundTransparency=1
    text(hit,name,4,0,234,37,14)
    local track=rounded(box(hit,249,7,43,24,C.line),12)
    local knob=rounded(box(track,3,3,18,18,C.dim),9)
    toggles[key]={track,knob}
    bind(hit.Activated,function() if onToggle then onToggle(key); redraw(true) end end)
    return hit
end
toggle(sheriffCard,"grab","Auto Grab Gun",47)
ui.grabStatus=text(sheriffCard,state.grab and "Waiting for dropped gun" or "Pickup off",16,84,286,24,12,false,C.dim)
toggle(sheriffCard,"sheriff","Auto shoot after 50 coins",109)
local sheriffStatus=text(sheriffCard,"Sheriff: off",16,148,286,45,13,false,C.dim)
sheriffStatus.TextWrapped=true
sheriffStatus.TextTruncate=Enum.TextTruncate.None
toggle(combatCard,"combat","Teleport + Auto attack",47)
toggle(farm,"farm","Underfloor TP",48)
toggle(farm,"fast","Autofarm",85)
toggle(farm,"under","Underfloor Autofarm",122)
toggle(ui.aim,"silent","Silent Aim",48)
toggle(ui.aim,"aimlock","Aimlock",85)
text(ui.aim,"Silent shot key",16,129,158,38,14)
ui.keyButton=button(ui.aim,state.fireKey,199,129,104,38)
ui.fire=button(ui.aim,"Fire",16,177,287,38)
ui.aimStatus=text(ui.aim,"Equip Gun · target is the Murderer",16,220,287,43,12,false,C.dim)
ui.aimStatus.TextWrapped=true
ui.aimStatus.TextTruncate=Enum.TextTruncate.None
toggle(ui.espCard,"esp","Highlight players",48)
toggle(ui.espCard,"names","Show names",85)
ui.roleColors={Innocent=Color3.fromRGB(92,232,145),Murderer=Color3.fromRGB(255,84,95),Sheriff=Color3.fromRGB(77,165,255)}
for i,role in ipairs({"Innocent","Murderer","Sheriff"}) do
    local x=15+(i-1)*98
    rounded(box(ui.espCard,x,141,9,9,ui.roleColors[role]),5)
    text(ui.espCard,role,x+14,130,82,30,13)
end
ui.espStatus=text(ui.espCard,"ESP: off",16,169,288,36,12,false,C.dim)
local autoRow=toggle(farm,"autoPause","Auto Pause",159)
local fastHint=text(farm,"Upright glide",16,159,286,37,14)
local autoInfo=text(farm,"",16,196,288,22,12,false,C.dim)
toggle(farm,"autoReset","Auto Reset after 50 coins",320)
toggle(above,"above","Platform above map / lobby",47)
toggle(voting,"vote","Auto Map Vote + Reset",47)
toggle(client,"afk","Anti-AFK",47)
text(above,"Lobby / 50 coins ↑   Round start ↓",16,82,290,20,12,false,C.dim)
local reconnectStatus=text(client,"Auto Rejoin: checking",16,82,290,20,12,false,C.dim)
local farmStatus=text(farm,"Farm: off",16,288,288,28,12,false,C.dim)
local voteStatus=text(voting,state.vote and "Vote: waiting for map choice" or "Vote: off",16,161,288,24,12,false,C.dim)
local mapChoice=text(voting,"12 allowed maps · single floor first",16,186,290,72,12,false,C.dim)
mapChoice.TextWrapped=true
mapChoice.TextTruncate=Enum.TextTruncate.None
local sliderTitle=text(farm,"Teleport pause",16,220,180,29,14)
local pause=text(farm,"",206,220,96,29,14,true)
pause.Position=px(238,220)
pause.Size=px(65,29)
pause.TextXAlignment=Enum.TextXAlignment.Center
pause.BackgroundTransparency=0.28
pause.BackgroundColor3=C.field
rounded(pause,7)
local slider=button(farm,"",12,249,294,34)
slider.BackgroundTransparency=1
local rail=rounded(box(slider,7,15,280,4,C.line),2)
local fill=rounded(box(rail,0,0,0,4,C.ink),2)
local dot=rounded(box(rail,-7,-5,14,14,C.ink),7)
local function setPause(ms)
    state.pauseMs=math.clamp(math.floor(ms/100+0.5)*100,0,CFG.MaxPauseMs)
    autoRow.Visible=not (state.fast or state.under)
    fastHint.Visible=(state.fast or state.under)
    fastHint.Text=state.under and "Horizontal glide below the floor" or "Flight · half above floor"
    sliderTitle.Text=(state.fast or state.under) and "Speed  (10–32)" or "Teleport pause"
    local f=(state.fast or state.under) and (state.speed-10)/22 or state.pauseMs/CFG.MaxPauseMs
    fill.Size=UDim2.new(f,0,1,0)
    dot.Position=UDim2.new(f,-7,0,-5)
    pause.Text=(state.fast or state.under) and tostring(state.speed) or string.format("%.1f s",state.pauseMs/1000)
end
state.manualMs=state.pauseMs
setPause(state.pauseMs)
local scale=make("UIScale",panel,{Scale=1})
local function layout()
    local v=canvas.AbsoluteSize
    if v.X<1 or v.Y<1 then return end
    local wide=v.X>=500 and v.Y>=320
    ui.wide=wide
    local w=wide and 512 or 352
    local k=math.clamp((v.X-12)/w,0.1,1)
    local h=math.clamp((v.Y-12)/k,175,wide and 495 or 720)
    scale.Scale=k
    panel.Size=px(w,h)
    panel.Position=px((v.X-w*k)/2,(v.Y-h*k)/2)
    for _,obj in ipairs({ui.brand,ui.mark,ui.side,ui.divider}) do obj.Visible=wide end
    ui.side.Size=px(158,h)
    ui.divider.Size=px(1,h-28)
    ui.footer.Visible=wide and h>=357
    ui.user.Visible=ui.footer.Visible
    ui.footer.Position=px(18,h-65)
    ui.user.Position=px(18,h-40)
    for i,t in ipairs(ui.tabs) do
        local widths={63,76,52,67,58}
        local left={10,77,157,213,284}
        t.Size=wide and px(138,38) or px(widths[i],34)
        t.Position=wide and px(10,58+(i-1)*math.min(44,(h-100)/4)) or px(left[i],54)
        t.TextSize=wide and 14 or 11
        ui.icons[i].Visible=wide
    end
    title.Position=px(wide and 178 or 16,6)
    title.Size=px(wide and 187 or 196,44)
    ui.motif.Position=px(w-137,12)
    hide.Position=px(w-52,10)
    scroll.Position=px(wide and 171 or 12,wide and 60 or 98)
    scroll.Size=px(332,h-(wide and 72 or 110))
    servers.Position=px(4,3)
    settingsCard.Position=px(4,214)
    farm.Position=px(4,3)
    above.Position=px(4,381)
    voting.Position=px(4,507)
    client.Position=px(4,518)
    sheriffCard.Position=px(4,389)
    combatCard.Position=px(4,3)
    protectCard.Position=px(4,196)
    ui.editor.Position=px(4,3)
    showTab(page)
    scroll.CanvasPosition=Vector2.zero
    floating.Position=px(10,math.min(92,math.max(0,v.Y-44)))
end
bind(canvas:GetPropertyChangedSignal("AbsoluteSize"),layout)
layout()
local function gesture(handle,fn,click)
    local active,start,moved
    bind(handle.InputBegan,function(i)
        if active or (i.UserInputType~=Enum.UserInputType.MouseButton1 and i.UserInputType~=Enum.UserInputType.Touch) then return end
        active,start,moved=i,i.Position,false
        fn(i.Position,Vector3.zero,true)
    end)
    bind(Input.InputChanged,function(i)
        if not active then return end
        if active.UserInputType==Enum.UserInputType.Touch then
            if i~=active then return end
        elseif i.UserInputType~=Enum.UserInputType.MouseMovement then return end
        local delta=i.Position-start
        if delta.Magnitude>5 then moved=true end
        fn(i.Position,delta,false)
    end)
    bind(Input.InputEnded,function(i)
        if i~=active then return end
        active=nil
        if click and not moved then click() end
    end)
end
local function drag(handle,obj,click)
    local base
    gesture(handle,function(_,delta,first)
        if first then base=obj.AbsolutePosition-canvas.AbsolutePosition; return end
        local room=canvas.AbsoluteSize-obj.AbsoluteSize
        obj.Position=px(math.clamp(base.X+delta.X,0,math.max(0,room.X)),
            math.clamp(base.Y+delta.Y,0,math.max(0,room.Y)))
    end,click)
end
local ready=false
local function refreshInput()
    floating.Visible=ready and (not Input.KeyboardEnabled or (Input.TouchEnabled and not Input.MouseEnabled))
end
bind(Input:GetPropertyChangedSignal("KeyboardEnabled"),refreshInput)
bind(Input:GetPropertyChangedSignal("MouseEnabled"),refreshInput)
bind(Input:GetPropertyChangedSignal("TouchEnabled"),refreshInput)
bind(Input.InputBegan,function(input,processed)
    if not ready or not alive or processed or not Input.KeyboardEnabled then return end
    if ui.aimInput and ui.aimInput(input) then return end
    if input.KeyCode==Enum.KeyCode.LeftControl or input.KeyCode==Enum.KeyCode.RightControl then
        if not Input:GetFocusedTextBox() then panel.Visible=not panel.Visible end
    end
end)
drag(title,panel)
ui.motif.Active=true
drag(ui.motif,panel)
drag(floating,floating,function() panel.Visible=not panel.Visible end)
bind(hide.Activated,function() panel.Visible=false end)
do
    text(voting,"Vote cycles",16,88,170,28,14)
    local value=text(voting,"",238,88,65,28,14,true)
    value.TextXAlignment=Enum.TextXAlignment.Center
    value.BackgroundTransparency=0.28
    value.BackgroundColor3=C.field
    rounded(value,7)
    local handle=button(voting,"",12,119,295,37)
    handle.Name="VoteCycles"
    handle.BackgroundTransparency=1
    local rail=rounded(box(handle,8,16,279,4,C.line),2)
    rail.Name="VoteRail"
    ui.voteFill=rounded(box(rail,0,0,0,4,C.ink),2)
    local knob=rounded(box(rail,0,-5,14,14,C.ink),7)
    local function display()
        local f=(state.cycles-1)/19
        value.Text=tostring(state.cycles)
        ui.voteFill.Size=UDim2.new(f,0,1,0)
        knob.Position=UDim2.new(f,-7,0,-5)
    end
    ui.showCycles=display
    gesture(handle,function(pos)
        local f=math.clamp((pos.X-rail.AbsolutePosition.X)/math.max(1,rail.AbsoluteSize.X),0,1)
        state.cycles=1+math.floor(f*19+0.5)
        display()
    end)
    display()
end
gesture(slider,function(pos)
    if (state.fast or state.under) then
        local f=math.clamp((pos.X-rail.AbsolutePosition.X)/math.max(1,rail.AbsoluteSize.X),0,1)
        state.speed=10+math.floor(f*22+0.5)
        setPause(state.manualMs)
        return
    end
    if state.autoPause and state.farm then return end
    setPause((pos.X-rail.AbsolutePosition.X)/math.max(1,rail.AbsoluteSize.X)*CFG.MaxPauseMs)
    state.manualMs=state.pauseMs
end)
-- Hub appearance. Change only visual properties, keeping controls and gameplay state intact.
do
    local host=ui.editor
    text(host,"Season",16,48,150,24,13,true)
    for i,season in ipairs(ui.seasons) do
        local b=button(host,season[1],16+(i-1)*73,76,68,36)
        b.TextSize=12
        ui.chips[i]=b
        bind(b.Activated,function()
            state.season=i
            state.tint=0
            ui.apply()
        end)
    end
    text(host,"Accent color",16,119,130,25,13,true)
    local seasonal=button(host,"Season color",194,118,109,26)
    seasonal.TextSize=12
    bind(seasonal.Activated,function() state.tint=0;ui.apply() end)
    for i,color in ipairs(ui.colors) do
        local sw=button(host,"",16+(i-1)*42,151,34,32)
        sw.BackgroundColor3=color
        sw.TextColor3=C.black
        ui.swatches[i]=sw
        bind(sw.Activated,function() state.tint=i;ui.apply() end)
    end
    text(host,"Transparency",16,191,177,26,13,true)
    local value=text(host,"",243,191,60,26,14,true)
    value.TextXAlignment=Enum.TextXAlignment.Right
    local handle=button(host,"",12,218,295,34)
    handle.Name="TransparencySlider"
    handle.BackgroundTransparency=1
    local line=rounded(box(handle,8,15,279,4,C.line),2)
    line.Name="TransparencyRail"
    local progress=rounded(box(line,0,0,0,4,C.ink),2)
    local thumb=rounded(box(line,0,-5,14,14,C.ink),7)
    local reset=button(host,"Reset style",16,260,116,38)
    local save=button(host,"Save changes",141,260,162,38,true)
    save.Name="SaveAppearance"
    ui.note=text(host,"Changes preview instantly.",16,302,287,46,12,false,C.dim)
    ui.note.TextWrapped=true
    ui.note.TextTruncate=Enum.TextTruncate.None
    bind(save.Activated,savePrefs)
    bind(reset.Activated,function()
        state.season,state.tint,state.alpha=1,0,12
        ui.apply()
    end)
    local function transparency()
        local f=state.alpha/60
        value.Text=tostring(state.alpha).."%"
        progress.Size=UDim2.new(f,0,1,0)
        thumb.Position=UDim2.new(f,-7,0,-5)
        panel.BackgroundTransparency=state.alpha/100
        ui.side.BackgroundTransparency=0.32+state.alpha/110
        for _,c in ipairs(ui.cards) do c.BackgroundTransparency=0.16+state.alpha/100 end
    end
    gesture(handle,function(pos)
        local f=(pos.X-line.AbsolutePosition.X)/math.max(1,line.AbsoluteSize.X)
        state.alpha=math.floor(math.clamp(f,0,1)*60+0.5)
        transparency()
        ui.note.Text="Save changes to keep this style."
    end)
    function ui.apply()
        local theme=ui.seasons[state.season]
        ui.accent=ui.colors[state.tint] or theme[5]
        panel.BackgroundColor3=theme[3]
        ui.side.BackgroundColor3=theme[4]
        for _,c in ipairs(ui.cards) do c.BackgroundColor3=theme[4] end
        ui.mark.Text=theme[2]
        ui.motif.Text=theme[2].."  "..theme[2].."  "..theme[2]
        ui.motif.TextColor3=ui.accent
        ui.footer.Text=theme[1].."   /   v1"
        ui.mark.TextColor3=ui.accent
        ui.footer.TextColor3=ui.accent
        value.TextColor3=ui.accent
        pause.TextColor3=ui.accent
        scroll.ScrollBarImageColor3=ui.accent
        for _,o in ipairs({progress,fill,ui.voteFill,save,saveSettings,joinSmall,floating}) do o.BackgroundColor3=ui.accent end
        floating.TextColor3=C.black
        for i,b in ipairs(ui.chips) do
            b.BackgroundColor3=i==state.season and ui.accent or C.field
            b.TextColor3=i==state.season and C.black or C.ink
        end
        seasonal.TextColor3=state.tint==0 and ui.accent or C.dim
        for i,sw in ipairs(ui.swatches) do sw.Text=i==state.tint and "✓" or "" end
        ui.note.Text="Save changes to keep this style."
        transparency()
        ui.nav()
        redraw()
    end
    ui.apply()
    ui.note.Text="Choose a season, then customize the accent."
end

local serverStatus=text(servers,"Server: ready",16,147,286,43,12,false,C.dim)
serverStatus.TextWrapped=true
serverStatus.TextTruncate=Enum.TextTruncate.None

local function report(message)
    serverStatus.Text=message
    print("CEMEH v1 | "..message)
end
local teleport=game:GetService("TeleportService")
local currentJob=game.JobId
local placeId=game.PlaceId
local queueFn=prefs.queue
local reloadQueued=false
local function prepareReload()
    if reloadQueued then return end
    if not queueFn then
        warn("CEMEH v1: automatic reload unavailable")
        return
    end
    local ok,result=pcall(function()
        return queueFn(buildReload(placeId,os.time(),prefs.raw))
    end)
    reloadQueued=ok and result~=false
    if not reloadQueued then
        warn("CEMEH v1: reload queue rejected",result)
        saveStatus.Text="Auto reload unavailable. Launch manually."
    end
end
local triedReturn=false
local reconnect={attempt=0,active=false,departing=false}
local retryReturn
local transitioning=false
local serial=0
local joiningJob
local function resetJoin(message,terminal)
    serial=serial+1
    transitioning=false
    joiningJob=nil
    report(message)
    local id=serial
    joinSmall.Text=message
    if reconnect.active then
        if not terminal and reconnect.attempt<3 then
            local delaySeconds=reconnect.attempt==1 and 3 or 7
            reconnectStatus.Text="Rejoin retry in "..delaySeconds.."s"
            task.delay(delaySeconds,function()
                if alive and serial==id and reconnect.active and not transitioning then retryReturn() end
            end)
        else
            reconnect.active=false
            reconnectStatus.Text="Rejoin stopped / "..reconnect.attempt.." attempts"
        end
    end
    task.delay(4,function()
        if alive and serial==id then joinSmall.Text="Join Small Server" end
    end)
end
local function beginJoin(message)
    serial=serial+1
    local id=serial
    transitioning=true
    report(message)
    joinSmall.Text=message
    reconnect.departing=false
    local timeout=reconnect.active and 8 or 20
    task.delay(timeout,function()
        if alive and serial==id and transitioning and not reconnect.departing then
            resetJoin("No transfer after "..timeout.."s / retry")
        end
    end)
    return id
end
pcall(function()
    bind(player.OnTeleport,function(status)
        if not transitioning or not joiningJob then return end
        local stage=tostring(status):match("[^.]+$") or "unknown"
        report("Teleport: "..stage)
        if stage=="InProgress" then reconnect.departing=true end
        if stage=="Failed" then
            local ticket=serial
            task.delay(0.3,function()
                if alive and transitioning and serial==ticket and joiningJob then resetJoin("Teleport failed / check F9") end
            end)
        end
    end)
end)
local function sendToJob(id,job,anyServer,ts,p)
    ts=ts or teleport
    p=p or player
    if not alive or serial~=id or not transitioning then return end
    joiningJob=job
    local ok,err=pcall(function()
        if anyServer then
            ts:Teleport(placeId,p)
        else
            ts:TeleportToPlaceInstance(placeId,job,p)
        end
    end)
    if not ok and alive and serial==id then
        warn("CEMEH HUB: teleport",err)
        local why=string.lower(tostring(err))
        local denied=why:find("unauthorized",1,true) or why:find("not authorized",1,true)
            or why:find("restricted",1,true) or why:find("permission",1,true) or why:find("banned",1,true)
        resetJoin("Teleport failed: "..tostring(err):sub(1,56),denied)
    end
end
bind(teleport.TeleportInitFailed,function(who,result,reason)
    if who~=player or not transitioning or not joiningJob then return end
    local code=tostring(result):match("[^.]+$") or "unknown"
    warn("CEMEH v1 | "..code.." | "..tostring(reason))
    local unavailableJob=code=="GameEnded" or code=="GameNotFound" or code=="GameFull"
    resetJoin("Teleport: "..code,code=="Unauthorized" or code=="Flooded"
        or code=="IsTeleporting" or (unavailableJob and not reconnect.active))
end)
bind(manual.Activated,function()
    if transitioning or reconnect.active then return end
    local ts = game:GetService("TeleportService")
    local p = game:GetService("Players").LocalPlayer
    if not p or game.JobId=="" then report("No current server ID"); return end
    prepareReload()
    sendToJob(beginJoin("Rejoining..."),game.JobId,false,ts,p)
end)
-- Join Small Server: use the first entry exactly as returned.
bind(joinSmall.Activated,function()
    if transitioning or reconnect.active then return end
    local ticket=beginJoin("Joining...")
    joiningJob="first-public"
    local ok,found=pcall(function()
        local http = game:GetService("HttpService")
        local tp = game:GetService("TeleportService")
        local url = "https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100"
        local list = http:JSONDecode(game:HttpGet(url))
        if not alive or serial~=ticket then return false end
        if list.data[1] then prepareReload() end
        if list.data[1] then tp:TeleportToPlaceInstance(game.PlaceId, list.data[1].id) end
        return list.data[1]~=nil
    end)
    if not alive or serial~=ticket then return end
    if not ok then
        warn("CEMEH v1: join failed",found)
        resetJoin("Join failed / check F9")
    elseif not found then
        resetJoin("No public servers found")
    end
end)

-- Watch both error changes and prompts created after this script starts.
local function disconnectCode(message)
    local msg=string.lower(tostring(message or ""))
    if msg:find("banned",1,true) or msg:find("moderation",1,true)
        or msg:find("заблок",1,true) or msg:find("забан",1,true)
        or msg:find("Забан",1,true) or msg:find("Заблок",1,true) then return false end
    local code=msg:match("error%s*code%s*[:%-]?%s*(%d+)")
        or msg:match("Код ошибки%s*[:%-]?%s*(%d+)") or msg:match("код ошибки%s*[:%-]?%s*(%d+)")
        or msg:match("^%s*(%d+)%s*$")
    if code then return code=="267" or code=="277" end
    return msg:find("lost connection to the game server",1,true)~=nil
        or msg:find("you were kicked from this experience",1,true)~=nil
        or msg:find("you have been kicked",1,true)~=nil
        or msg:find("Вас исключили из",1,true)~=nil
        or msg:find("вас исключили из",1,true)~=nil
        or msg:find("потеряно соединение с сервером",1,true)~=nil
        or msg:find("Потеряно соединение с сервером",1,true)~=nil
        or msg:find("%f[%d]277%f[%D]")~=nil or msg:find("%f[%d]267%f[%D]")~=nil
end
-- Try the original server first, then standard place matchmaking.
retryReturn=function()
    if not alive or not reconnect.active or transitioning then return end
    if game.JobId~=currentJob or game.PlaceId~=placeId or reconnect.attempt>=3 then
        reconnect.active=false
        return
    end
    reconnect.attempt=reconnect.attempt+1
    local anyServer=currentJob=="" or reconnect.attempt>1
    local label=(anyServer and "Place " or "Same server ")..reconnect.attempt.."/3"
    reconnectStatus.Text=label
    local id=beginJoin(label)
    sendToJob(id,currentJob,anyServer)
end
-- Opt-in session notifications. Never serialize the webhook or raw disconnect text.
function ui.installReports()
    local host=ui.reportCard
    local input=rounded(make("TextBox",host,{Position=px(16,55),Size=px(287,38),
        BackgroundColor3=C.field,TextColor3=C.ink,PlaceholderColor3=C.dim,
        PlaceholderText="Paste Discord webhook URL",Text="",ClearTextOnFocus=false,
        TextSize=13,Font=Enum.Font.Gotham,BorderSizePixel=0,ClipsDescendants=true}),8)
    local start=button(host,"Start reports",16,103,138,36,true)
    local stop=button(host,"Stop & clear",163,103,140,36)
    local status=text(host,"Off · session only",16,147,287,40,12,false,C.dim)
    status.TextWrapped=true
    status.TextTruncate=Enum.TextTruncate.None
    text(host,"60 s + disconnects · player & server ID",16,189,287,23,12,false,C.dim)
    local requestFn=optional("request") or optional("http_request")
    local lastRound,lastCount,current
    local path="CemehCollected_"..tostring(game.PlaceId).."_"..tostring(player.UserId)..".txt"
    local function number(n)
        local s=tostring(math.floor(n+0.5))
        return (s:reverse():gsub("(%d%d%d)","%1,"):reverse():gsub("^,",""))
    end
    local function persist(s)
        if not s or not s.dirty or not s.saved then return end
        local total=s.base+s.total
        local ok=pcall(function()
            prefs.write(path,tostring(total))
            assert(tonumber(prefs.read(path))==total)
        end)
        s.saved=ok
        s.dirty=ok and s.base+s.total~=total
    end
    local function clear()
        local old=current
        current=nil
        ui.reporting=false
        input.Text=""
        input.PlaceholderText="Paste Discord webhook URL"
        status.Text="Off · session only"
        persist(old)
    end
    ui.clearReports=clear
    bind(stop.Activated,clear)
    local function reason(message)
        local m=tostring(message or ""):lower()
        if m:find("invalid position",1,true) then return "Invalid position" end
        if m:find("277",1,true) or m:find("lost connection",1,true) then return "Connection lost" end
        if m:find("267",1,true) or m:find("kick",1,true) then return "Disconnected by server" end
        return "Unknown"
    end
    local function level(record)
        local function stat(key)
            local stats=player:FindFirstChild("leaderstats")
            local o=stats and stats:FindFirstChild(key)
            local v=record and record[key] or player:GetAttribute(key)
            if not v and o and o:IsA("ValueBase") then v=o.Value end
            return v
        end
        local n=tonumber(stat("Level"))
        local p=stat("Prestige")
        local roman={"I","II","III","IV","V","VI","VII","VIII","IX","X"}
        local rank=roman[tonumber(p)] or (type(p)=="string" and p:match("^[IVX]+$"))
        if n then return tostring(n)..(rank and (" · "..rank) or "") end
    end
    local function observeSnow(s)
        local v=ui.snowSource
        if not v or not v:IsDescendantOf(playerGui) then return end
        local raw=v.Text:gsub("<.->",""):gsub("[%s,]","")
        if not raw:match("^%d+$") then return end
        local count=tonumber(raw)
        if s.balance and count>s.balance then s.snow=s.snow+count-s.balance end
        s.balance=count
    end
    local function send(s,kind,message)
        if not alive or current~=s then return end
        observeSnow(s)
        local disconnected=kind=="Disconnected"
        local runtime=math.max(0,math.floor(os.clock()-s.started))
        local snapshot=s.total
        local rate=runtime>0 and snapshot*3600/runtime or 0
        local details="**Player** `"..player.Name.."`\n**Server** `"..(currentJob~="" and currentJob:sub(1,8) or "Unknown").."`"
        if disconnected then details=details.."\n**Reason** "..reason(message) end
        local fields={}
        local function field(name,value)
            fields[#fields+1]={name=name,value=tostring(value or "—"),inline=false}
        end
        field("🎒 Session collected","+"..number(snapshot))
        field("📈 Per hour","~"..number(rate))
        field("🆕 Since last report","+"..number(snapshot-s.sent))
        field("❄️ Snow tokens / session",s.balance and ("+"..number(s.snow)))
        field("🏆 All-time collected",s.saved and number(s.base+snapshot))
        field("⏱️ Runtime",string.format("%dh %02dm %02ds",math.floor(runtime/3600),math.floor(runtime/60)%60,runtime%60))
        field("📍 Status",disconnected and "Disconnected" or farmStatus.Text)
        field("👥 Players",#Players:GetPlayers())
        field("🎭 Role",s.role)
        field("⭐ Level",s.level)
        local snow="https://cdn.jsdelivr.net/gh/twitter/twemoji@14.0.2/assets/72x72/2744.png"
        local embed={author={name="CEMEH HUB / MURDER MYSTERY 2",icon_url=snow},thumbnail={url=snow},
            title=kind,description=details,color=disconnected and 0xE85448 or 0x51E4F2,fields=fields}
        task.spawn(function()
            if current~=s or not alive then return end
            local ok,code=pcall(function()
                local result=requestFn({Url=s.url.."?wait=true",Method="POST",
                    Headers={["Content-Type"]="application/json"},
                    Body=prefs.http:JSONEncode({embeds={embed},allowed_mentions={parse={}}})})
                return tonumber(result.StatusCode or result.Status)
            end)
            if not alive or current~=s then return end
            if ok and code and code>=200 and code<300 then
                s.sent=math.max(s.sent,snapshot)
                status.Text="Active · delivered · total +"..number(s.total)
            elseif code==401 or code==403 or code==404 then
                clear()
                status.Text="Webhook rejected · check URL and permissions"
            else
                status.Text="Delivery failed"..(ok and code and (" · HTTP "..code) or "").." · next report in 60 s"
            end
        end)
    end
    bind(start.Activated,function()
        local url=input.Text:match("^%s*(.-)%s*$")
        input.Text=""
        if current then status.Text="Already active · stop before replacing";return end
        if not url:match("^https://discord%.com/api/webhooks/%d+/[%w_%.%-]+$") then
            status.Text="Use https://discord.com/api/webhooks/…";return
        end
        if not requestFn then status.Text="HTTP requests unavailable";return end
        prefs.storage()
        local saved=prefs.read and prefs.write and true or false
        local base=0
        if saved then
            local ok,v=pcall(prefs.read,path)
            if ok and v then
                if tostring(v):match("^%d+$") then base=tonumber(v) else saved=false end
            end
        end
        local now=os.clock()
        current={url=url,round=lastRound,last=lastCount,started=now,due=now+60,total=0,sent=0,
            base=base,saved=saved,snow=0,flush=now+15}
        ui.reporting=true
        local ok,l=pcall(level,ui.reportRecord)
        if ok then current.level=l end
        current.role=ui.reportRecord and ui.reportRecord.Role
        input.PlaceholderText="Webhook configured · session only"
        status.Text="Sending start notice…"
        send(current,"Reports started")
    end)
    function ui.reportCoins(round,count,record)
        lastRound,lastCount=round,count
        ui.reportRecord=record
        local s=current
        if not s then return end
        if not round then s.round=nil;s.last=nil;s.role="Lobby";persist(s);return end
        if record then
            s.role=record.Role
            local ok,l=pcall(level,record)
            if ok and l then s.level=l end
        end
        if s.round~=round then s.round=round;s.last=0 end
        if s.last and count>s.last then
            s.total=s.total+count-s.last
            s.dirty=true
        end
        s.last=count
    end
    function ui.reportDisconnect(message)
        if current then send(current,"Disconnected",message);persist(current) end
    end
    function ui.reportTick(now)
        local s=current
        if not s or now<(s.check or 0) then return end
        s.check=now+0.5
        if (not ui.snowSource or not ui.snowSource:IsDescendantOf(playerGui)) and now>=(s.scanDue or 0) then
            s.scanDue=now+3
            if ui.readSnowBalance then pcall(ui.readSnowBalance) end
        end
        observeSnow(s)
        if now>=s.flush then s.flush=now+15;persist(s) end
        if now<s.due then return end
        s.due=now+60
        send(s,"Farm report")
    end
    bind(RunService.Heartbeat,function()
        if alive and current then ui.reportTick(os.clock()) end
    end)
end
ui.installReports()

local function onDisconnect(message)
    if not alive or triedReturn or not disconnectCode(message) then return end
    if reconnect.departing and transitioning then return end
    ui.reportDisconnect(message)
    if previousJoin and os.time()-previousJoin<30 then
        triedReturn=true
        reconnectStatus.Text="Rejoin paused: repeated disconnect"
        return
    end
    triedReturn=true
    if transitioning then
        -- Invalidate outstanding list lookups and their timers.
        serial=serial+1
        joiningJob=nil
        transitioning=false
    end
    reconnect.active=true
    print("CEMEH v1: disconnect detected")
    prepareReload()
    retryReturn()
end
local guiService=game:GetService("GuiService")
local hasSignal=pcall(function()
    bind(guiService.ErrorMessageChanged,function(message)
        if type(message)=="string" and #message>0 then onDisconnect(message) end
    end)
end)
local core
pcall(function() core=game:GetService("CoreGui") end)
local function checkPrompt()
    if not core then return end
    local prompts=core:FindFirstChild("RobloxPromptGui")
    if not prompts then return false end
    local dialog=prompts:FindFirstChild("ErrorPrompt",true) or prompts:FindFirstChild("DisconnectPrompt",true)
    if not dialog or (dialog:IsA("GuiObject") and not dialog.Visible) then return true end
    local parts={}
    for _,obj in ipairs(dialog:GetDescendants()) do
        if obj:IsA("TextLabel") and obj.Visible then table.insert(parts,obj.Text) end
    end
    onDisconnect(table.concat(parts," "))
    return true
end
-- Read new prompt text as soon as it is attached, even if the poll is late.
pcall(function()
    if not core then return end
    bind(core.DescendantAdded,function(obj)
        if obj.Name=="ErrorPrompt" or obj.Name=="DisconnectPrompt" or obj.Name=="ErrorMessage" then
            task.defer(function() if alive and not triedReturn then pcall(checkPrompt) end end)
        end
    end)
end)
local function checkError()
    local msg=guiService:GetErrorMessage()
    if msg and msg~="" then onDisconnect(msg) end
end
local function checkCode()
    local code=guiService:GetErrorCode()
    if typeof(code)=="EnumItem" then code=code.Value end
    if tonumber(code)==277 then onDisconnect("277") end
    if tonumber(code)==267 then
        local ok,m=pcall(function() return guiService:GetErrorMessage() end)
        if ok and m and m~="" then onDisconnect(tostring(m).." 267") end
    end
end
local function watchDisconnect()
    if not alive or triedReturn then return end
    local canRead,promptReady=pcall(checkPrompt)
    local canQuery=pcall(checkError)
    local canCode=pcall(checkCode)
    if not triedReturn then
        reconnectStatus.Text=(hasSignal or canQuery or canCode or (canRead and promptReady)) and
            (queueFn and "Auto Rejoin: ready / reload supported" or "Auto Rejoin: ready / no reload API")
            or "Auto Rejoin: error UI unavailable"
        task.delay(0.4,watchDisconnect)
    end
end
task.defer(watchDisconnect)

-- 3. Character lifecycle and reversible movement state
local container, map, target, platform, session
local ignored = setmetatable({}, {__mode="k"})
local cache = {}
local scanAt, arrivedAt, touchAt = 0, nil, 0
local function character()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if char and char.Parent and hum and hum.Health > 0 and root and root:IsA("BasePart") then
        return char,hum,root
    end
end
-- Cosmetic walk cycle only. Movement and collisions remain controlled by the glide.
function ui.releaseStride(owner)
    local track=owner.stride
    owner.stride=nil
    if track then
        pcall(function() track:Stop(0) end)
        pcall(function() track:Destroy() end)
    end
end
function ui.glideStride(owner,moving,now)
    if not moving and not owner.stride then return end
    if not owner.stride and now<(owner.retryStride or 0) then return end
    local ok=pcall(function()
        local track=owner.stride
        if not moving then
            if track.IsPlaying then track:Stop(0.12) end
            return
        end
        if not track then
            owner.retryStride=now+2
            local animate=owner.char:FindFirstChild("Animate")
            local animator=owner.hum:FindFirstChildOfClass("Animator")
            if not animator then return end
            local clip
            if animate then
                for _,name in ipairs({"walk","Walk","run","Run"}) do
                    local group=animate:FindFirstChild(name)
                    if group then
                        local item=group:IsA("Animation") and group or group:FindFirstChildWhichIsA("Animation",true)
                        if item and item.AnimationId~="" then clip=item;break end
                    end
                end
            end
            if not clip then
                for _,t in ipairs(animator:GetPlayingAnimationTracks()) do
                    local a=t.Animation
                    if a and a.Name:lower():find("walk",1,true) then clip=a;break end
                end
            end
            if not clip then return end
            track=animator:LoadAnimation(clip)
            owner.stride=track
            track.Looped=true
            track.Priority=Enum.AnimationPriority.Movement
        end
        local rate=math.clamp(state.speed/16,0.8,1.65)
        if not track.IsPlaying then track:Play(0.12,1,rate)
        elseif owner.strideRate~=rate then track:AdjustSpeed(rate) end
        owner.strideRate=rate
    end)
    if not ok then
        ui.releaseStride(owner)
        owner.retryStride=now+2
    end
end
local function stopMovement(restore)
    target, arrivedAt = nil,nil
    if session then
        local old = session
        ui.releaseStride(old)
        session = nil
        if player.Character == old.char and old.root.Parent and old.hum.Health > 0 then
            if restore and old.safe.Position.Y > workspace.FallenPartsDestroyHeight+15 then
                pcall(function() old.char:PivotTo(old.safe) end)
            end
            old.root.AssemblyLinearVelocity = Vector3.zero
            old.root.AssemblyAngularVelocity = Vector3.zero
            old.hum.AutoRotate = old.autoRotate
            old.hum.PlatformStand = old.platformStand
            if old.mode=="farm" and not old.platformStand then
                pcall(function() old.hum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            end
        end
        for part, collision in pairs(old.collisions) do
            if part.Parent then pcall(function() part.CanCollide = collision end) end
        end
    end
    if platform then platform:Destroy(); platform = nil end
end
local function beginMovement(char,hum,root,mode)
    if session and (session.char ~= char or session.mode ~= mode) then stopMovement(false) end
    if not session then
        session = {
            char=char,hum=hum,root=root,mode=mode,
            safe=char:GetPivot(),autoRotate=hum.AutoRotate,
            platformStand=hum.PlatformStand,collisions={},
            pivotOffset=root.CFrame:ToObjectSpace(char:GetPivot()),
            yaw=math.atan2(root.CFrame.LookVector.X,root.CFrame.LookVector.Z)
        }
        return true
    end
    return false
end
local function noclip()
    for _,p in ipairs(session.char:GetDescendants()) do
        if p:IsA("BasePart") then
            if session.collisions[p] == nil then session.collisions[p] = p.CanCollide end
            if p.CanCollide then p.CanCollide = false end
        end
    end
end
local function moveRoot(char,root,position)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    -- Preserve the current character facing direction and model pivot offset.
    char:PivotTo(char:GetPivot() + (position-root.Position))
end
-- Horizontal pose: the local head axis points along the route,
-- with the front of the character facing up toward the floor.
local function moveFlat(char,root,position,direction,dt,snap)
    local horizontal=Vector3.new(direction.X,0,direction.Z)
    if horizontal.Magnitude>0.05 then
        local desired=math.atan2(horizontal.X,horizontal.Z)
        local angle=(desired-session.yaw+math.pi)%(2*math.pi)-math.pi
        session.yaw=session.yaw+angle*(snap and 1 or (1-math.exp(-CFG.TurnRate*math.min(dt,0.1))))
    end
    local heading=Vector3.new(math.sin(session.yaw),0,math.cos(session.yaw))
    local back=Vector3.new(0,-1,0)
    local right=heading:Cross(back)
    local pose=CFrame.fromMatrix(position,right,heading,back)
    root.AssemblyLinearVelocity=Vector3.zero
    root.AssemblyAngularVelocity=Vector3.zero
    char:PivotTo(pose*session.pivotOffset)
    root.AssemblyLinearVelocity=Vector3.zero
    root.AssemblyAngularVelocity=Vector3.zero
end

-- A missing floor is never a safe destination. Exclude avatars and the local platform.
local function farmGoal(anchor,params,root,fast,char)
    local hit=workspace:Raycast(anchor+Vector3.new(0,0.25,0),Vector3.new(0,-5,0),params)
    if not hit or hit.Normal.Y<0.6 or hit.Position.Y<=workspace.FallenPartsDestroyHeight+18 then return end
    local y=hit.Position.Y
    if fast then
        -- The floor crosses the torso at the avatar root.
        return Vector3.new(anchor.X,y,anchor.Z)
    end
    local part=hit.Instance
    if not part or not part:IsA("BasePart") or hit.Normal.Y<0.95 then return end
    local up=math.abs(part.CFrame.UpVector.Y)
    if up<0.95 or part.Size.Y>CFG.MaxFloorThickness then return end
    local underside=y-part.Size.Y/up-math.max(0.8,root.Size.Z*0.5+CFG.FloorClearance)
    if underside<=workspace.FallenPartsDestroyHeight+15 or anchor.Y-underside>10 then return end
    return Vector3.new(anchor.X,underside,anchor.Z)
end

local function findContainer()
    if container and container:IsDescendantOf(workspace) then return container end
    local direct = workspace:FindFirstChild("CoinContainer")
    if direct then return direct end
    return workspace:FindFirstChild("CoinContainer",true)
end
-- Above Map uses the round bag, never the count of pickup attempts.
local bag={epoch=0}
-- The latch survives character replacement and settings changes.
local resetContainer=nil
-- Count confirmed gains relative to the first reading of each run.
local cycle={}
local function updateCycle(count,now)
    local enabled=state.autoPause and state.farm
    if not enabled or not count then
        cycle.last,cycle.progress,cycle.due=nil,0,0
        setPause(state.manualMs)
        autoInfo.Text=(state.fast or state.under) and "Continuous movement · no TP pause" or enabled and "Waiting for bag · manual pause" or
            (state.autoPause and "Ready · enable Underfloor TP" or "3 coins at 1 s, then 1 at 3 s")
        return
    end
    if cycle.last==nil or count<cycle.last then
        cycle.progress,cycle.due=0,0
    elseif count==cycle.last then
        return
    else
        cycle.progress=(cycle.progress+count-cycle.last)%4
        cycle.due=cycle.progress==3 and now+3 or 0
    end
    cycle.last=count
    if cycle.progress==3 then
        target,arrivedAt=nil,nil
        setPause(3000)
        autoInfo.Text="3/3 · next coin resets pause to 1 s"
    else
        setPause(1000)
        autoInfo.Text=("1 s · %d/3 coins · then 3 s pause"):format(cycle.progress)
    end
end
local function resetBag()
    updateCycle(nil,0)
    bag={epoch=bag.epoch+1, nextPoll=0, full=false}
end
resetBag()
local function pollBag(now,char)
    if not container or not container:IsDescendantOf(workspace) or (bag.full and not state.above and not state.combat and not state.sheriff and not state.grab and not state.esp and not state.aimlock and not state.silent)
        or bag.busy or now<bag.nextPoll then return end
    local snapshot=bag
    local active=container
    snapshot.nextPoll=now+((state.autoPause and state.farm) and 0.4 or 1)
    snapshot.busy=true
    task.spawn(function()
        local ok,count,roles=pcall(function()
            local remote=game:GetService("ReplicatedStorage"):FindFirstChild("GetPlayerData",true)
            if not remote or not remote:IsA("RemoteFunction") then return nil end
            local data=remote:InvokeServer()
            local role=type(data)=="table" and data[player.Name]
            return type(role)=="table" and tonumber(role.Coins) or nil,data
        end)
        snapshot.busy=false
        if not alive or bag~=snapshot or char~=player.Character or active~=container
            or not active:IsDescendantOf(workspace) then return end
        snapshot.roles=ok and type(roles)=="table" and roles or nil
        snapshot.updated=os.clock()
        if ok and count and count>=0 then
            updateCycle(count,os.clock())
            ui.reportCoins(active,count,snapshot.roles and snapshot.roles[player.Name])
            snapshot.count=count
            snapshot.full=count>=CFG.BagThreshold
        else
            updateCycle(nil,0)
            snapshot.count=nil
            snapshot.nextPoll=os.clock()+3
        end
    end)
end
local combat={due=0,active=false,nextUse=0}
local function resetCombatRound()
    combat={due=0,active=false,nextUse=0}
end
local function scanCoins(now)
    local nextContainer = findContainer()
    if nextContainer ~= container then
        sparedId=nil
        resetCombatRound()
        if nextContainer and nextContainer~=resetContainer then resetContainer=nil end
        resetBag()
        ui.enteredMap=nil
        ui.entryDue=0
        if not (state.above and session and session.lobby and nextContainer) then
            stopMovement(false)
        end
        container = nextContainer
        if not container then ui.reportCoins(nil,nil) end
        map = container and container:FindFirstAncestorOfClass("Model")
        table.clear(ignored)
    end
    table.clear(cache)
    if not container then return end
    for _,item in ipairs(container:GetDescendants()) do
        if item.Name == "Coin_Server" then
            local part = item:IsA("BasePart") and item or item:FindFirstChildWhichIsA("BasePart",true)
            if part and part:IsA("BasePart") then
                table.insert(cache,part)
            end
        end
    end
end
local function validCoin(p,now)
    if not (p and container and p.Parent and p:IsDescendantOf(container)) then return false end
    if ignored[p] and ignored[p] > now then return false end
    return true
end
local function nearest(pos,now,fast)
    local best,dist = nil,math.huge
    for _,p in ipairs(cache) do
        if validCoin(p,now) then
            local delta=p.Position-pos
            local d=delta.Magnitude
            if d<dist and (not fast or d<=120) then
                best,dist=p,d
            end
        end
    end
    return best
end

-- Check a bounded number of nearby targets before each move.
function ui.farmTarget(pos,now,char,root,fast)
    local params
    for attempt=1,4 do
        local p=nearest(pos,now,fast)
        if not p then return end
        if not params then
            params=RaycastParams.new()
            params.FilterType=Enum.RaycastFilterType.Exclude
            params.IgnoreWater=true
            params.RespectCanCollide=true
            local skip={container,char}
            if platform then table.insert(skip,platform) end
            for _,other in ipairs(Players:GetPlayers()) do
                if other.Character and other.Character~=char then table.insert(skip,other.Character) end
            end
            params.FilterDescendantsInstances=skip
        end
        local goal=farmGoal(p.Position,params,root,fast and not state.under,char)
        if goal then return p,goal end
        ignored[p]=now+2
    end
end

-- 4. Autofarm, Underfloor Autofarm and Underfloor TP
local touchInterest = optional("firetouchinterest")
local function farmStep(dt,now,char,hum,root)
    if not container or not container:IsDescendantOf(workspace) then
        stopMovement(false); farmStatus.Text="Farm: waiting for round"; return
    end
    if (state.fast or state.under) then
        -- Do not steer back to an obsolete position after a respawn or correction.
        local pos=root.Position
        if session and session.mode=="farm" and session.hold then
            local drift=(pos-session.hold).Magnitude
            if drift<=0.45 then
                pos=session.hold
            elseif drift>4 then
                target,arrivedAt=nil,nil
                session.goal=nil
                session.safe=char:GetPivot()
            end
        end
        if not validCoin(target,now) or not session or not session.goal
            or (target.Position-session.anchor).Magnitude>2.5 then
            if validCoin(target,now) then ignored[target]=now+2 end
            target,arrivedAt=nil,nil
            local candidate,goal=ui.farmTarget(pos,now,char,root,true)
            if candidate then
                if beginMovement(char,hum,root,"farm") then
                    local look=root.CFrame.LookVector
                    local flat=Vector3.new(look.X,0,look.Z)
                    session.facing=flat.Magnitude>0.01 and flat.Unit or Vector3.new(0,0,-1)
                end
                target=candidate
                session.anchor,session.goal=candidate.Position,goal
                session.bestDistance=(goal-pos).Magnitude
                session.deadline=now+3
            end
        end
        if not session or session.mode~="farm" then
            farmStatus.Text="Autofarm: waiting for nearby coins"
            return
        end
        hum.AutoRotate=false
        hum.PlatformStand=true
        noclip()
        local beforeStep=pos
        local coin=target
        if coin and now>session.deadline then
            ignored[coin]=now+3
            target,arrivedAt,coin=nil,nil,nil
        end
        -- Carry the unused distance into the next leg, with a bounded amount of work.
        local remaining=state.speed*math.clamp(dt,0,0.06)
        for leg=1,4 do
            if not coin then break end
            local delta=session.goal-pos
            local distance=delta.Magnitude
            session.direction=delta
            if distance<session.bestDistance-0.25 then
                session.bestDistance=distance
                session.deadline=now+3
            end
            if distance>remaining then
                pos=pos+delta*(remaining/distance)
                arrivedAt=nil
                break
            end
            pos=session.goal
            remaining=remaining-distance
            if not arrivedAt then arrivedAt,touchAt=now,now-CFG.TouchInterval-0.001 end
            if state.under then break end
            -- Pass through the pickup point even when a frame spans two coins.
            char:PivotTo(CFrame.lookAt(pos,pos+session.facing)*session.pivotOffset)
            if touchInterest then
                pcall(function()
                    touchInterest(root,coin,0)
                    touchInterest(root,coin,1)
                end)
            end
            ignored[coin]=now+1
            local nextCoin,nextGoal=ui.farmTarget(pos,now,char,root,true)
            target,coin=nextCoin,nextCoin
            if not nextCoin then break end
            arrivedAt=nil
            session.anchor,session.goal=nextCoin.Position,nextGoal
            session.bestDistance=(nextGoal-pos).Magnitude
            session.deadline=now+3
            if remaining<=0.00001 then break end
        end
        session.hold=pos
        root.AssemblyLinearVelocity=Vector3.zero
        root.AssemblyAngularVelocity=Vector3.zero
        if state.under then
            moveFlat(char,root,pos,session.direction or session.facing,dt,false)
        else
            char:PivotTo(CFrame.lookAt(pos,pos+session.facing)*session.pivotOffset)
            ui.glideStride(session,(pos-beforeStep).Magnitude>0.0001,now)
        end
        farmStatus.Text=coin and (state.fast and "Autofarm: flying" or "Autofarm: moving") or "Autofarm: waiting for nearby coins"
        if state.under and coin and arrivedAt then
            farmStatus.Text="Autofarm: collecting"
            if touchInterest and now-touchAt>=CFG.TouchInterval then
                touchAt=now
                pcall(function()
                    touchInterest(root,coin,0)
                    touchInterest(root,coin,1)
                end)
            end
            if now-arrivedAt>=0.35 then
                ignored[coin]=now+3
                target,arrivedAt=nil,nil
            end
        end
        return
    end
    if session and session.mode=="farm" and session.hold and (root.Position-session.hold).Magnitude>4 then
        -- A server correction invalidates the previous hold, including during cooldown.
        if target then ignored[target]=now+2 end
        stopMovement(false)
        farmStatus.Text="Farm: checking position"
        return
    end
    local goal
    if validCoin(target,now) and session and session.anchor and arrivedAt
        and (target.Position-session.anchor).Magnitude<=2.5 then
        goal=session.hold
    else
        if validCoin(target,now) then ignored[target]=now+2 end
        target,arrivedAt=nil,nil
        if now>=cycle.due and (not session or not session.lastJump or now-session.lastJump >= state.pauseMs/1000) then
            -- Measure from the previous coin, not the underside of its floor.
            local origin=session and session.anchor or root.Position
            target,goal=ui.farmTarget(origin,now,char,root,false)
        end
    end
    if not target then
        -- Stay at the last valid underfloor position during short coin respawns,
        -- rather than travelling back to the original position on every pause.
        if session and session.mode=="farm" and session.char==char and session.hold
            and session.hold.Y>workspace.FallenPartsDestroyHeight+15 then
            noclip()
            hum.PlatformStand=true
            moveFlat(char,root,session.hold,Vector3.zero,dt,false)
        else
            stopMovement(true)
        end
        farmStatus.Text=(now<cycle.due or session and session.lastJump and now-session.lastJump < state.pauseMs/1000)
            and "Farm: teleport pause" or "Farm: waiting for coins"
        return
    end
    local coin = target
    beginMovement(char,hum,root,"farm")
    hum.AutoRotate=false
    hum.PlatformStand=true
    noclip()

    -- One direct jump per target. Hold the pose while waiting for pickup.
    if not arrivedAt then
        moveFlat(char,root,goal,goal-root.Position,dt,true)
        session.anchor=coin.Position
        session.lastJump=now
        session.hold=goal
        arrivedAt=now
        touchAt=now-CFG.TouchInterval-0.001
    else
        moveFlat(char,root,goal,Vector3.zero,dt,false)
        session.hold=goal
    end
    if touchInterest and now-touchAt >= CFG.TouchInterval then
        touchAt=now
        pcall(function()
            touchInterest(root,coin,0)
            touchInterest(root,coin,1)
        end)
    end
    farmStatus.Text=touchInterest and "Farm: TP / pickup attempt" or "Farm: TP / waiting for contact"
    if now-arrivedAt > CFG.TouchTimeout then
        ignored[coin]=now+6
        target=nil
        arrivedAt=nil
        farmStatus.Text="Farm: coin unconfirmed; next"
    end
end

-- 5. Keep the lobby platform independent of the round and bag.
local function aboveStep(char,hum,root,lobby)
    local zone=lobby and workspace:FindFirstChild("Lobby") or nil
    if lobby then ui.enteredMap=nil else zone=map end
    if session and session.mode=="above" and (session.lobby~=lobby or session.char~=char) then
        stopMovement(false)
    end
    local landing
    if not platform or not platform.Parent then
        local y=root.Position.Y+CFG.AboveHeight
        if zone and zone:IsA("Model") then
            local ok,cf,size=pcall(function() return zone:GetBoundingBox() end)
            if ok then y=math.max(y,cf.Position.Y+size.Y/2+CFG.AboveHeight) end
        end
        if y-root.Position.Y>1500 then farmStatus.Text="Above: invalid map bounds"; return end
        local pos=Vector3.new(root.Position.X,y,root.Position.Z)
        -- Create the landing surface before changing the character's pose.
        local pad=make("Part",workspace,{
            Name="CemehLocalPlatform", Size=Vector3.new(24,1,24),
            CFrame=CFrame.new(pos), Anchored=true,CanCollide=true,CanTouch=false,
            Transparency=0.65,Color=C.black,Material=Enum.Material.SmoothPlastic
        })
        local saved=session and session.safe
        if session and session.mode=="farm" then stopMovement(false) end
        platform=pad
        beginMovement(char,hum,root,"above")
        session.lobby=lobby
        if saved then session.safe=saved end
        landing=true
    end
    local rel=root.Position-platform.Position
    if landing or rel.Y<0 or math.abs(rel.X)>11 or math.abs(rel.Z)>11 then
        local height=math.max(3,hum.HipHeight+root.Size.Y/2)+platform.Size.Y/2+0.2
        local goal=platform.Position+Vector3.new(0,height,0)
        hum.PlatformStand=false
        root.AssemblyLinearVelocity=Vector3.zero
        root.AssemblyAngularVelocity=Vector3.zero
        char:PivotTo(CFrame.new(goal)*root.CFrame:ToObjectSpace(char:GetPivot()))
    end
    farmStatus.Text=lobby and "Above lobby · waiting for round" or (state.farm or state.fast or state.under) and "Above: 50 coins / platform" or "Above: platform active"
end

-- Use a floor below a map spawn, or below a live coin if spawn markers are absent.
function ui.mapLanding(char,hum,root)
    local params=RaycastParams.new()
    params.FilterType=Enum.RaycastFilterType.Exclude
    params.RespectCanCollide=true
    local exclude={char,container}
    if platform then table.insert(exclude,platform) end
    for _,p in ipairs(Players:GetPlayers()) do
        if p.Character then table.insert(exclude,p.Character) end
    end
    params.FilterDescendantsInstances=exclude
    local lift=math.max(3,hum.HipHeight+root.Size.Y/2)+0.4
    local function floorAt(part)
        local origin=part.Position+Vector3.new(0,1,0)
        local hit=workspace:Raycast(origin,Vector3.new(0,-14,0),params)
        if not hit or hit.Normal.Y<0.7 or hit.Position.Y<=workspace.FallenPartsDestroyHeight+16 then return end
        local foot=hit.Position+Vector3.new(0,0.2,0)
        if workspace:Raycast(foot,Vector3.new(0,lift+2,0),params) then return end
        return hit.Position+Vector3.new(0,lift,0)
    end
    local spawns=map and map:FindFirstChild("Spawns",true)
    if spawns then
        for _,part in ipairs(spawns:GetDescendants()) do
            if part:IsA("BasePart") then
                local dest=floorAt(part)
                if dest then return dest end
            end
        end
    end
    for i=1,math.min(16,#cache) do
        local part=cache[i]
        if part.Parent and part:IsDescendantOf(container) then
            local dest=floorAt(part)
            if dest then return dest end
        end
    end
end
function ui.aboveRound(now,char,hum,root)
    if not state.above or not container then return false end
    if bag.full or (session and session.mode=="above" and not session.lobby and session.fullMap==container) then
        aboveStep(char,hum,root,false)
        if session then session.fullMap=container end
        return true
    end
    if ui.enteredMap==container then return false end
    if now<(ui.entryDue or 0) then return true end
    ui.entryDue=now+0.3
    local record=bag.roles and bag.roles[player.Name]
    if not record and ui.roundFlag(now)~=true and (#cache==0 or bag.busy) then
        farmStatus.Text="Above: waiting for round"
        return true
    end
    local dest=ui.mapLanding(char,hum,root)
    if not dest then
        farmStatus.Text="Above: waiting for a safe landing"
        return true
    end
    if session then stopMovement(false) end
    moveRoot(char,root,dest)
    ui.enteredMap=container
    farmStatus.Text="Above: on map"
    return true
end

-- 6. Anti-AFK (optional compatibility)
local virtualUser
pcall(function() virtualUser=game:GetService("VirtualUser") end)
bind(player.Idled,function()
    if not alive or not state.afk or not virtualUser then return end
    local ok=pcall(function()
        virtualUser:CaptureController()
        virtualUser:ClickButton2(Vector2.new(0,0))
    end)
    if not ok then
        warn("CEMEH HUB: Anti-AFK API unavailable")
    end
end)

-- 7. Lobby pad voting with a bounded reset loop.
local function normalized(o)
    return (o.Name:lower():gsub("[%s_%-]",""))
end
-- Resolve the current lobby each time. Never reuse coordinates from another vote.
function ui.voteArea()
    local lobby=workspace:FindFirstChild("Lobby")
    if not lobby then return nil end
    for _,key in ipairs({"MapVote","MapVoting","Voting","VotePads","MapSelection","VotingArea","MapVotingArea","MapVotes","VotingPads"}) do
        local area=lobby:FindFirstChild(key,true)
        if area then return area end
    end
    return lobby
end
-- Use world-space dimensions for rotated plates. Board labels can live on a
-- SurfaceGui, separate from the touch part in a neighbouring lobby model.
function ui.votePads(area,origin,options)
    local found,seen={},{}
    local keys={votingpad=true,pad=true,votepad=true,votepart=true,plate=true,voteplate=true,
        button=true,trigger=true,touchpart=true,touch=true,votebutton=true,vote=true,mapvote=true,
        hitbox=true,votingplate=true,mapvotepad=true,mapbutton=true,votetrigger=true}
    local tags={map=true,slot=true,option=true,mapboard=true,board=true,screen=true,mapoption=true,[""]=true}
    local function inspect(part,near)
        if seen[part] or not part:IsA("BasePart") or not part.CanTouch then return end
        seen[part]=true
        local cf,size=part.CFrame,part.Size
        local height,width,depth=size.Y,size.X,size.Z
        if cf.RightVector and math.abs(cf.RightVector.Y)>.9 then
            height,width=size.X,size.Y
        elseif cf.LookVector and math.abs(cf.LookVector.Y)>.9 then
            height,depth=size.Z,size.Y
        elseif math.abs(cf.UpVector.Y)<.75 then return end
        if math.min(width,depth)<1 then return end
        local base=normalized(part):gsub("%d+$","")
        local touch=part:FindFirstChildOfClass("TouchTransmitter")~=nil
        local slot,node,explicit=nil,part,false
        while node and node~=area and node~=workspace do
            local name=normalized(node)
            local prefix,num=name:match("^(%a*)([123])$")
            local attr=tonumber(node:GetAttribute("Slot") or node:GetAttribute("MapSlot"))
            if attr and attr>=1 and attr<=3 and attr%1==0 then slot=slot or attr;explicit=true end
            if num and (keys[prefix] or tags[prefix]) then slot=slot or tonumber(num) end
            if name:find("vote",1,true) or name:find("voting",1,true) or name:match("^map[123]$") then explicit=true end
            node=node.Parent
        end
        local flat=height<=math.min(width,depth)
        local direct=part:GetAttribute("MapName")
        local named=keys[base] or tags[base] and slot
        local localPad=slot and flat and height<=2 and math.max(width,depth)<=16 and (explicit or area and not near and normalized(area)~="lobby")
        if not (named or touch or localPad or direct) then return end
        if not flat and not (touch and keys[base]) then return end
        if not slot and not direct then
            local best,second=math.huge,math.huge
            for i,opt in pairs(options) do
                local board=opt.board
                if board and board~=part then
                    local v=board.Position-part.Position
                    local d=math.sqrt(v.X*v.X+v.Z*v.Z)
                    if v.Y>=-1 and v.Y<=12 then
                        if d<best then second,best,slot=best,d,i elseif d<second then second=d end
                    end
                end
            end
            if best>7 or second-best<1 or not (touch or keys[base]) then return end
        end
        local d=(part.Position-origin).Magnitude
        if d<=350 then
            table.insert(found,{part=part,slot=slot,dist=d,height=height,
                quality=(touch and 4 or 0)+(keys[base] and 2 or 0)+(flat and 1 or 0)})
        end
    end
    if area then for _,p in ipairs(area:GetDescendants()) do inspect(p,false) end end
    if workspace.GetPartBoundsInRadius then
        for _,opt in pairs(options) do
            if opt.board then
                for _,p in ipairs(workspace:GetPartBoundsInRadius(opt.board.Position,13)) do
                    if p.Anchored then inspect(p,true) end
                end
            end
        end
    end
    return found
end
-- A permanent pad is not evidence that the server is accepting votes.
local function shown(obj)
    local p=obj
    while p and p~=workspace and p~=playerGui do
        if p:IsA("LayerCollector") and not p.Enabled then return false end
        if p:IsA("GuiObject") and not p.Visible then return false end
        p=p.Parent
    end
    return p~=nil
end
-- Editable name-based estimates. Explicit floor/size metadata takes priority.
local function mapKey(value)
    local clean=tostring(value):lower():gsub("<.->","")
    clean=clean:gsub("%s*votes?%s*:%s*%d+%s*$",""):gsub("%s*%(%s*%d+%s*%)%s*$","")
    local key=clean:gsub("[^%w]","")
    if key=="militarybase" then return "milbase" end
    return key
end
-- Only a full normalized match can authorize a vote.
CFG.VoteMaps={}
for _,title in ipairs({"Bank 2","Bio Lab","Factory","Hospital 3","Hotel 2","House 2",
    "Mansion 2","Mil Base","Office 3","Police Station","Research Facility","Workplace"}) do
    CFG.VoteMaps[mapKey(title)]=title
end
local function mapRank(label,floors,size)
    local key=mapKey(label)
    local single=tonumber(floors)==1 or (not tonumber(floors) and CFG.SingleLevel[key])
    local category=mapKey(size or "")
    local huge=category=="huge" or category=="large" or category=="verylarge" or category=="xl"
    if single then return 2 end
    if huge or (category=="" and CFG.LargeMaps[key]) then return 1 end
    return 0
end
local function readOptions(area)
    if not area or not shown(area) then return nil end
    local options,ambiguous={},{}
    for _,obj in ipairs(area:GetDescendants()) do
        local key=normalized(obj)
        local raw,visible
        if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and obj.TextTransparency<1 and shown(obj) then
            raw=obj.Text
            visible=true
        elseif obj:IsA("StringValue") and (key=="mapname" or key=="map" or key=="maptitle") then
            raw=obj.Value
        elseif obj.GetAttribute then
            raw=obj:GetAttribute("MapName")
        end
        if type(raw)=="string" then
            raw=raw:gsub("<.->",""):match("^%s*(.-)%s*$")
            raw=raw:gsub("%s*%(%s*%d+%s*%)%s*$",""):gsub("%s*%d+%s+[Vv][Oo][Tt][Ee][Ss]?%s*$","")
            local clean=mapKey(raw)
            local named=key=="mapname" or key=="maptitle" or key=="map" or key:match("^mapname[123]$")
                or key:match("^map[123]$") or not visible or CFG.VoteMaps[clean]
            if named and clean:find("%a") and clean~="loading" and clean~="waiting" and clean~="mapname"
                and not clean:match("^map[123]$") then
                local node,slot,floors,size,board=obj
                while node and node~=area do
                    if node:IsA("BasePart") then board=board or node end
                    if node:IsA("SurfaceGui") or node:IsA("BillboardGui") then
                        local a=node.Adornee
                        if a and a:IsA("BasePart") then board=board or a end
                    end
                    local tag=normalized(node)
                    local prefix,digit=tag:match("^(%a*)([123])$")
                    if digit and (prefix=="" or prefix=="map" or prefix=="mapname" or prefix=="vote"
                        or prefix=="votepad" or prefix=="pad" or prefix=="slot" or prefix=="option"
                        or prefix=="mapvote" or prefix=="board" or prefix=="screen" or prefix=="mapboard"
                        or prefix=="votingpad" or prefix=="votebutton" or prefix=="mapoption") then
                        slot=slot or tonumber(digit)
                    end
                    local ix=tonumber(node:GetAttribute("MapSlot") or node:GetAttribute("Slot"))
                    if ix and ix>=1 and ix<=3 and ix%1==0 then slot=slot or ix end
                    floors=floors or node:GetAttribute("FloorCount") or node:GetAttribute("Floors")
                    size=size or node:GetAttribute("MapSize") or node:GetAttribute("SizeCategory")
                    node=node.Parent
                end
                if slot then
                    local old=options[slot]
                    if old and mapKey(old.name)~=clean then ambiguous[slot]=true end
                    options[slot]={board=board or (old and old.board),name=raw,floors=floors or (old and old.floors),size=size or (old and old.size),
                        visible=visible or (old and old.visible)}
                end
            end
        end
    end
    for i in pairs(ambiguous) do options[i]=nil end
    return options,ambiguous
end
function ui.pickVote(root,requiredPad)
    local area=ui.voteArea()
    local options,conflict={},{}
    local function merge(source)
        local list,ambiguous=readOptions(source)
        if not list then return end
        for i in pairs(ambiguous) do conflict[i]=true end
        for i,o in pairs(list) do
            if options[i] and mapKey(options[i].name)~=mapKey(o.name) then conflict[i]=true end
            options[i]=options[i] or o
            options[i].board=options[i].board or o.board
        end
    end
    merge(area)
    for _,key in ipairs({"MapVoting","MapVote","MapSelection","VotingFrame"}) do
        merge(playerGui:FindFirstChild(key,true))
    end
    local candidates=ui.votePads(area,root.Position,options)
    local best,score
    local labels={}
    -- Reconcile every numbered pad before ranking to avoid conflicting selections.
    for _,c in ipairs(candidates) do
        local direct=c.part:GetAttribute("MapName")
        if c.slot and type(direct)=="string" and mapKey(direct)~="" then
            local previous=options[c.slot]
            if previous and mapKey(previous.name)~=mapKey(direct) then conflict[c.slot]=true end
            options[c.slot]=previous or {name=direct}
        end
    end
    for i=1,3 do
        local o=options[i]
        if conflict[i] then labels[i]="!" elseif o then labels[i]=CFG.VoteMaps[mapKey(o.name)] or "-" else labels[i]="?" end
    end
    for _,c in ipairs(candidates) do
        local opt=options[c.slot]
        local direct=c.part:GetAttribute("MapName")
        local key=mapKey((opt and opt.name) or direct or "")
        local title=CFG.VoteMaps[key]
        if title and c.slot and not conflict[c.slot] then labels[c.slot]=title end
        if title and not conflict[c.slot] and (not opt or mapKey(opt.name)==key)
            and (not requiredPad or requiredPad==c.part) then
            local rank=mapRank(title,c.part:GetAttribute("FloorCount") or (opt and opt.floors),
                c.part:GetAttribute("MapSize") or (opt and opt.size))
            local value=rank*100+c.quality*2-c.dist/400
            if not score or value>score then
                c.title=title
                c.board=opt and opt.board
                best,score=c,value
            end
        end
    end
    ui.voteReason="No allowed map detected"
    for i=1,3 do
        if CFG.VoteMaps[mapKey(labels[i])] then
            ui.voteReason=#candidates==0 and "Map recognized · no pads found" or "Map recognized · pad not matched"
            break
        end
    end
    local rows={}
    for i=1,3 do
        local name=labels[i]
        if name=="!" then name="Conflicting labels" elseif name=="-" then name="Outside list" elseif name=="?" then name="Not read" end
        rows[i]=tostring(i).."   "..name
    end
    ui.voteRows=table.concat(rows,"\n")
    ui.padCount=#candidates
    ui.voteTrace="Pads: "..#candidates.." · "..table.concat(labels," / ")
    return best
end
local function choicesShown(area)
    if not area or not shown(area) then return false end
    local names,count={},0
    for _,obj in ipairs(area:GetDescendants()) do
        if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and obj.TextTransparency<1 and shown(obj) then
            local key=normalized(obj)
            local parent=normalized(obj.Parent)
            if key=="mapname" or key=="maptitle" or key=="map" or key:match("^mapname[123]$") or key:match("^map[123]$")
                or ((key=="name" or key=="title" or key=="textlabel") and parent:match("^map[123]$")) then
                local value=obj.Text:lower():gsub("%s+","")
                if #value>1 and value:find("%a") and not names[value] and value~="loading"
                    and value~="mapname" and value~="waiting" and not value:match("^map[123]$") then
                    names[value]=true
                    count=count+1
                    if count>=3 then return true end
                end
            end
        end
    end
    return false
end
local function votingOpen()
    local lobby=workspace:FindFirstChild("Lobby")
    local area=ui.voteArea()
    for _,source in ipairs({workspace,game:GetService("ReplicatedStorage"),lobby,area}) do
        for _,key in ipairs({"MapVotingActive","VotingActive","IsVoting","MapVoteActive"}) do
            local value=source:GetAttribute(key)
            if type(value)=="boolean" then return value,true end
            local flag=source:FindFirstChild(key)
            if flag and flag:IsA("BoolValue") then return flag.Value,true end
        end
    end
    local function hasVisibleChoice(list)
        for _,o in pairs(list or {}) do
            if o.visible and CFG.VoteMaps[mapKey(o.name)] then return true end
        end
        return false
    end
    for _,name in ipairs({"MapVoting","MapVote","MapSelection","VotingFrame"}) do
        local screen=playerGui:FindFirstChild(name,true)
        if choicesShown(screen) or hasVisibleChoice(readOptions(screen)) then return true,true end
    end
    if choicesShown(area) then return true,false end
    if area and normalized(area)~="lobby" and hasVisibleChoice(readOptions(area)) then return true,false end
    return false,false
end
local run=nil
local gate={nextCheck=0,finished=false}
local function finishVote(message)
    run=nil
    gate.finished=true
    voteStatus.Text=message
end
local function hasRound()
    local cc=workspace:FindFirstChild("CoinContainer",true)
    return cc and cc:FindFirstChild("Coin_Server",true)~=nil
end
local function voteStep(now)
    if not state.vote or now<gate.nextCheck then return end
    gate.nextCheck=now+(run and 0.1 or 0.35)
    if run and run.phase=="land" and now<run.due then gate.nextCheck=math.min(gate.nextCheck,run.due) end
    local open,explicit=votingOpen()
    local round=hasRound()
    -- Background coins are not authoritative during a confirmed voting phase.
    local waiting=round and not explicit
    if waiting and open then
        local own=bag.roles and bag.roles[player.Name]
        local fresh=type(own)=="table" and now-(bag.updated or 0)<=3
        local inLobby=fresh and (own.Dead or own.Killed or own.Role=="Lobby" or own.Role=="Spectator")
        -- A nearby recognized lobby pad can corroborate a visible board without a global flag.
        if not fresh and not session then
            local _,_,root=character()
            local pick=root and ui.pickVote(root)
            inLobby=pick and pick.dist<=35
        end
        waiting=not (inLobby or ui.farmPausedForVote() or (run and run.phase=="land" and run.characterMap==container))
    end
    if not open or waiting then
        gate.active=false
        gate.openAt=nil
        gate.closedAt=gate.closedAt or now
        if run and run.phase=="land" then
            finishVote("Voting closed · reset cancelled")
            gate.notice=now+3
        elseif run and run.phase=="respawn" then
            local newChar=character()
            if newChar and newChar~=run.previous then
                finishVote("Respawned · voting closed")
                gate.notice=now+3
            elseif now>=run.deadline then
                finishVote("Respawn timed out")
            end
        end
        if not run and now-gate.closedAt>=1 then gate.finished=false end
        mapChoice.Text=waiting and "Round active · voting paused" or "Waiting for voting signal or map labels"
        if not run and now>=(gate.notice or 0) then voteStatus.Text="Vote: waiting for map choice" end
        return
    end
    gate.closedAt=nil
    gate.active=true
    if gate.finished then return end
    if transitioning then
        voteStatus.Text="Vote: server transfer"
        return
    end
    if session and not session.lobby then stopMovement(true) end
    gate.openAt=gate.openAt or now
    if now-gate.openAt<0.3 then return end
    if not run then run={done=0,phase="ready",due=0}; gate.nextCheck=now+0.1 end
    local r=run
    if r.phase~="land" and now<r.due then return end
    r.limit=state.cycles
    if r.done>=r.limit then finishVote("Vote cycles complete");return end
    if r.phase~="land" then r.due=now+0.1 end
    local char,hum,root=character()
    if r.phase=="respawn" then
        if char and char~=r.previous then
            r.done=r.done+1
            if r.done>=r.limit then
                finishVote("Resets complete: "..r.done.."/"..r.limit); return
            end
            r.phase="ready"
        else
            if now>=r.deadline then finishVote("Reset or respawn timed out") end
            return
        end
    end
    if r.phase=="land" then
        if not char or char~=r.previous then finishVote("Vote stopped: character changed"); return end
        if not r.pad:IsDescendantOf(workspace) or not r.pad.CanTouch then
            finishVote("Vote closed / reset cancelled"); return
        end
        if now<r.due then return end
        local current=ui.pickVote(root,r.pad)
        if not current or current.title~=r.title or current.slot~=r.slot or current.board~=r.board then
            finishVote("Map changed / reset cancelled"); return
        end
        r.phase="respawn"
        r.deadline=now+20
        voteStatus.Text="Respawn · "..(r.done+1).."/"..r.limit
        hum.Health=0
        return
    end
    if not char or hum.PlatformStand then
        voteStatus.Text="Vote: waiting for character"; r.due=now+0.7; return
    end
    local candidate=ui.pickVote(root)
    if not candidate then
        voteStatus.Text=ui.voteReason
        mapChoice.Text="Pads: "..tostring(ui.padCount or 0).."\n"..ui.voteRows
        r.due=now+0.45
        return
    end
    r.slot,r.board=candidate.slot,candidate.board
    if session and session.lobby then stopMovement(true) end
    local pad=candidate.part
    local top=pad.Position+Vector3.new(0,candidate.height/2,0)
    r.characterMap=container
    r.pad,r.title=pad,candidate.title
    mapChoice.Text="Selected: "..candidate.title.."\n"..ui.voteRows
    r.previous=char
    r.height=math.max(3,hum.HipHeight+root.Size.Y/2)+0.1
    r.phase="land"
    moveRoot(char,root,top+Vector3.new(0,r.height,0))
    r.due=now+0.4
    voteStatus.Text="Reset in 0.4 s · "..(r.done+1).."/"..r.limit
end

-- Use the same round snapshot as the coin counter. No role data, no attack.
local function cancelPursuit()
    combat.focus=nil
    combat.lastSample=nil
    combat.active=false
end
local function roleAlive(record)
    return type(record)=="table" and type(record.Role)=="string" and
        record.Role~="Spectator" and record.Role~="Lobby" and not record.Dead and not record.Killed
end
-- Share role snapshots with the existing round monitor.
do
    local marks={}
    ui.nextESP=0
    local function remove(p)
        local m=marks[p]
        if not m then return end
        marks[p]=nil
        m.light:Destroy()
        if m.tag then m.tag:Destroy() end
    end
    function ui.clearESP()
        for p in pairs(marks) do remove(p) end
    end
    local function mark(p,model,anchor,color)
        local m=marks[p]
        if m and (m.model~=model or not m.light.Parent) then remove(p); m=nil end
        if not m then
            m={model=model,light=make("Highlight",model,{
                Name="CemehHighlight",Adornee=model,DepthMode=Enum.HighlightDepthMode.AlwaysOnTop,
                FillTransparency=0.66,OutlineTransparency=0.05
            })}
            marks[p]=m
        end
        m.light.FillColor=color
        m.light.OutlineColor=color
        if state.names then
            if not m.tag or not m.tag.Parent then
                m.tag=make("BillboardGui",model,{Name="CemehName",AlwaysOnTop=true,
                    Size=px(196,27),StudsOffsetWorldSpace=Vector3.new(0,1.65,0),LightInfluence=0})
                m.label=text(m.tag,p.Name,0,0,196,27,14,true,color)
                m.label.TextXAlignment=Enum.TextXAlignment.Center
                m.label.TextStrokeTransparency=0.15
            end
            m.tag.Adornee=anchor
            m.label.TextColor3=color
        elseif m.tag then
            m.tag:Destroy()
            m.tag=nil
        end
    end
    function ui.refreshESP(now)
        if not container or not container:IsDescendantOf(workspace) then
            ui.clearESP()
            ui.espStatus.Text="Waiting for a round"
            return
        end
        pollBag(now,player.Character)
        if not bag.roles or now-(bag.updated or 0)>4 then
            ui.clearESP()
            ui.espStatus.Text="Waiting for role data"
            return
        end
        local seen,count={},0
        for _,p in ipairs(Players:GetPlayers()) do
            local record=bag.roles[p.Name]
            local color=roleAlive(record) and ui.roleColors[record.Role]
            local model=p.Character
            if p~=player and color and model and model.Parent then
                local hum=model:FindFirstChildOfClass("Humanoid")
                local head=model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart")
                if hum and hum.Health>0 and head then
                    mark(p,model,head,color)
                    seen[p]=true
                    count=count+1
                end
            end
        end
        for p in pairs(marks) do if not seen[p] then remove(p) end end
        ui.espStatus.Text="Highlighted players: "..count
    end
    bind(RunService.Heartbeat,function()
        if not alive or not state.esp then return end
        local now=os.clock()
        if now<ui.nextESP then return end
        ui.nextESP=now+0.25
        local ok,err=pcall(ui.refreshESP,now)
        if not ok then
            ui.clearESP()
            ui.nextESP=now+3
            ui.espStatus.Text="ESP unavailable · retrying"
            warn("CEMEH ESP",err)
        end
    end)
end

local function splitRoster(roster)
    local keep=selectedId or sparedId
    local protected
    for _,p in ipairs(roster) do if p.UserId==keep then protected=p end end
    if not protected and sparedId then
        for _,p in ipairs(roster) do if p.UserId==sparedId then protected=p end end
    end
    if not protected and #roster>0 then
        protected=roster[math.random(1,#roster)]
    end
    sparedId=protected and protected.UserId
    local targets={}
    for _,p in ipairs(roster) do
        if p.UserId~=selectedId and p.UserId~=sparedId then table.insert(targets,p) end
    end
    return protected,targets
end
-- Release movement for the rest of this round, including after respawn.
local function finishPursuit(reason)
    cancelPursuit()
    combat.finished=true
    combatStatus.Text=reason.." · attack paused for round"
    scanAt=0
    return false
end
local function combatStep(now)
    if not state.combat or transitioning or not container or not container:IsDescendantOf(workspace) then
        cancelPursuit()
        combatStatus.Text=state.combat and "Waiting for a round" or "Auto attack: off"
        return false
    end
    if combat.finished then return false end
    local char,hum,root=character()
    if not char then cancelPursuit(); return false end
    pollBag(now,char)
    if now<combat.due then return combat.active end
    combat.due=now+0.12
    local roles=bag.roles
    local mine=roles and roles[player.Name]
    if not roleAlive(mine) or mine.Role~="Murderer" or now-(bag.updated or 0)>2 then
        cancelPursuit()
        combatStatus.Text=mine and "Waiting for Murderer role" or "Waiting for role data"
        return false
    end
    local pack=player:FindFirstChildOfClass("Backpack")
    local coins=tonumber(mine.Coins)
    local full=coins and coins>=CFG.BagThreshold
    if combat.waitForBag then
        if not full then return false end
        combat.waitForBag=nil
        combat.remaining=nil
        combat.focus=nil
    end
    local tool=char:FindFirstChild("Knife") or (pack and pack:FindFirstChild("Knife"))
    local roster={}
    for _,p in ipairs(Players:GetPlayers()) do
        if p~=player and roleAlive(roles[p.Name]) then table.insert(roster,p) end
    end
    local keep,targets=splitRoster(roster)
    local final=keep and #targets==0 and full
    if final then
        targets={keep}
        keep=nil
        protectedLabel.Text="50/50 · final opponent"
    elseif keep then
        protectedLabel.Text="Protected: @"..keep.Name
    else
        protectedLabel.Text="No active opponents"
    end
    local function liveRoot(p)
        local c=p and p.Character
        local h=c and c:FindFirstChildOfClass("Humanoid")
        if h and h.Health>0 then return c:FindFirstChild("HumanoidRootPart") end
    end
    -- Use round records to exclude eliminated players. Never follow a missing
    -- character into the lobby, and do not treat a tool activation as a kill.
    local safeRoot=liveRoot(keep)
    if #targets==0 then
        if not keep then return finishPursuit("No opponents") end
        cancelPursuit()
        combat.remaining=nil
        combatStatus.Text=coins and ("Last player · "..coins.."/50 coins") or "Waiting for coin count"
        return false
    end
    -- Repeated attempts, missing characters and tool cooldowns cannot extend the deadline.
    if not combat.remaining or #roster<combat.remaining then
        combat.remaining=#roster
        combat.deadline=now+6
    elseif now>=combat.deadline then
        if not full then
            cancelPursuit()
            combat.waitForBag=true
            combatStatus.Text="Stalled · resume attack at 50"
            return false
        end
        return finishPursuit("No progress for 6 s")
    end
    if keep and not safeRoot then
        cancelPursuit()
        combatStatus.Text="Waiting for spared player"
        return false
    end
    if not tool or not tool:IsA("Tool") then
        cancelPursuit(); combatStatus.Text="Murderer / waiting for Knife"; return false
    end
    if session or platform then stopMovement(true) end
    combat.active=true
    if tool.Parent~=char then
        hum:EquipTool(tool)
        combatStatus.Text="Equipping Knife"
        return true
    end
    if not tool.Enabled or now<combat.nextUse then return true end
    if combat.lastSample and bag.updated<=combat.lastSample then
        combatStatus.Text="Checking round status"
        return true
    end
    local chosen,other,best=nil,nil,math.huge
    for _,p in ipairs(targets) do
        local part=liveRoot(p)
        if part and (not safeRoot or (part.Position-safeRoot.Position).Magnitude>=13)
            and part.Position.Y>workspace.FallenPartsDestroyHeight+18 then
            local distance=(part.Position-root.Position).Magnitude
            if combat.focus==p.UserId or distance<best then
                chosen,other,best=p,part,distance
                if combat.focus==p.UserId then break end
            end
        end
    end
    if not chosen then
        combat.focus=nil
        combatStatus.Text="Waiting for a clear target"
        return true
    end
    if combat.focus~=chosen.UserId or best>3.8 then
        local behind=other.Position-other.CFrame.LookVector*2.6
        if safeRoot and (behind-safeRoot.Position).Magnitude<10 then return true end
        local pivotOffset=root.CFrame:ToObjectSpace(char:GetPivot())
        char:PivotTo(CFrame.lookAt(behind,other.Position)*pivotOffset)
        root.AssemblyLinearVelocity=Vector3.zero
        root.AssemblyAngularVelocity=Vector3.zero
        combat.focus=chosen.UserId
        combatStatus.Text="Teleport: @"..chosen.Name
        return true
    end
    if (not final and (chosen.UserId==selectedId or chosen.UserId==sparedId))
        or (safeRoot and (safeRoot.Position-root.Position).Magnitude<10) then return true end
    combat.lastSample=bag.updated
    combat.nextUse=now+0.65
    combatStatus.Text="Attempt: @"..chosen.Name
    tool:Activate()
    return true
end

-- Sheriff attempts use the equipped tool. The server decides hit registration.
local shot=nil
local sheriffDue=0
local function restoreShot()
    local s=shot
    shot=nil
    if not s then return end
    if s.fired and s.gun then pcall(function() s.gun:Deactivate() end) end
    if s.camera and workspace.CurrentCamera==s.camera and s.camera.CameraType==Enum.CameraType.Scriptable then
        pcall(function()
            s.camera.CFrame=s.view
            s.camera.CameraType=s.kind
        end)
    end
    if s.char==player.Character and s.root.Parent and s.hum.Health>0 then
        s.hum.AutoRotate=s.auto
        s.hum.PlatformStand=s.stand
        if s.mapRef==container and container and container:IsDescendantOf(workspace) then
            s.char:PivotTo(s.origin)
            s.root.AssemblyLinearVelocity=Vector3.zero
            s.root.AssemblyAngularVelocity=Vector3.zero
        end
    end
end
-- Pickup owns movement briefly. It never equips or fires the weapon.
function ui.grabStep(now)
    local active=shot and shot.pickup
    if not state.grab or transitioning or reconnect.active or not container
        or not container:IsDescendantOf(workspace) or (shot and not active) then
        if active then restoreShot() end
        return false
    end
    if not active and now<(ui.nextGrab or 0) then return false end
    local char,hum,root=character()
    if not char or (active and (shot.char~=char or shot.mapRef~=container)) then
        if active then restoreShot() end
        return false
    end
    local gun=ui.ownedGun()
    local received=gun and gun:IsA("Tool")
    if active then
        if received or now>=shot.timeout or not shot.pickup:IsDescendantOf(workspace) then
            restoreShot()
            ui.nextGrab=now+0.65
            if received then sheriffDue=0; bag.nextPoll=0 end
            ui.grabStatus.Text=received and "Gun picked up" or "Pickup not confirmed"
        end
        return true
    end
    ui.nextGrab=now+0.2
    if received then ui.grabStatus.Text="Gun in inventory"; return false end
    pollBag(now,char)
    local mine=bag.roles and bag.roles[player.Name]
    if not roleAlive(mine) or now-(bag.updated or 0)>3 or mine.Role=="Murderer" or mine.Role=="Sheriff" then
        ui.grabStatus.Text="Waiting for eligible role"
        return false
    end
    local item=(map and map:FindFirstChild("GunDrop",true)) or workspace:FindFirstChild("GunDrop",true)
    local part=item and (item:IsA("BasePart") and item or item:FindFirstChildWhichIsA("BasePart",true))
    if not part or part.Position.Y<=workspace.FallenPartsDestroyHeight+15 then
        ui.grabStatus.Text="Waiting for dropped gun"
        return false
    end
    shot={pickup=part,char=char,hum=hum,root=root,mapRef=container,origin=char:GetPivot(),
        auto=hum.AutoRotate,stand=hum.PlatformStand,timeout=now+0.45}
    ui.grabStatus.Text="Picking up gun…"
    moveRoot(char,root,part.Position+Vector3.new(0,1,0))
    return true
end
-- Recheck possession after pickup, equip, death and round changes.
function ui.ownedGun()
    local char=player.Character
    local pack=player:FindFirstChildOfClass("Backpack")
    local gun=char and char:FindFirstChild("Gun")
    if not gun or not gun:IsA("Tool") then gun=pack and pack:FindFirstChild("Gun") end
    return gun and gun:IsA("Tool") and gun or nil
end
local function sheriffTarget(now,manualAim)
    local roles=bag.roles
    local own=roles and roles[player.Name]
    if not own or now-(bag.updated or 0)>2 then return nil,"Waiting for role data" end
    if not roleAlive(own) or own.Role=="Murderer" then return nil,"Waiting for an active gun holder" end
    if not manualAim and own.Role~="Sheriff" then
        if not state.grab then return nil,"Waiting for Sheriff role" end
        if not ui.ownedGun() then return nil,"Waiting for dropped gun" end
    end
    local count=tonumber(own.Coins)
    if not manualAim and not count then return nil,"Bag count unavailable" end
    if not manualAim and count<CFG.BagThreshold then return nil,"Sheriff: "..count.."/50 coins" end
    local name
    for key,record in pairs(roles) do
        if type(record)=="table" and record.Role=="Murderer" then
            if record.Dead or record.Killed then return nil,"Murderer eliminated" end
            if name then return nil,"Waiting for a single target" end
            name=key
        end
    end
    if not name then return nil,"Waiting for Murderer data" end
    for _,p in ipairs(Players:GetPlayers()) do
        if p.Name==name and p~=player then
            local c=p.Character
            local h=c and c:FindFirstChildOfClass("Humanoid")
            local root=c and c:FindFirstChild("HumanoidRootPart")
            if h and h.Health>0 and root then return root,name end
        end
    end
    return nil,"Waiting for target / no confirmed hit"
end
-- Test floor, headroom and sight before leaving the platform.
function ui.shotPosition(char,hum,root,enemy,skip)
    local aim=enemy.Position
    local ray=RaycastParams.new()
    ray.FilterType=Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances={char,enemy.Parent}
    ray.RespectCanCollide=true
    local look=enemy.CFrame.LookVector
    local back=Vector3.new(-look.X,0,-look.Z)
    if back.Magnitude<0.01 then back=Vector3.new(0,0,1) else back=back.Unit end
    local side=Vector3.new(back.Z,0,-back.X)
    local lift=math.max(3,hum.HipHeight+root.Size.Y/2)+0.15
    for _,dir in ipairs({back,side,side*(-1),back*(-1)}) do
        local test=aim+dir*7
        local floor=workspace:Raycast(test+Vector3.new(0,1,0),Vector3.new(0,-8,0),ray)
        if floor and floor.Normal.Y>=0.75 and floor.Position.Y>workspace.FallenPartsDestroyHeight+16 then
            local pos=floor.Position+Vector3.new(0,lift,0)
            local eye=pos+Vector3.new(0,1.4,0)
            if (not skip or (skip-pos).Magnitude>3)
                and not workspace:Raycast(floor.Position+Vector3.new(0,0.2,0),Vector3.new(0,lift+2,0),ray)
                and not workspace:Raycast(pos,aim-pos,ray)
                and not workspace:Raycast(eye,aim-eye,ray) then return pos end
        end
    end
end
local function sheriffStep(now)
    if not state.sheriff or transitioning or reconnect.active or not container
        or not container:IsDescendantOf(workspace) then
        restoreShot()
        sheriffStatus.Text=state.sheriff and "Waiting for round" or "Sheriff: off"
        return false
    end
    local char,hum,root=character()
    if not char then restoreShot(); return false end
    pollBag(now,char)
    if not shot and now<sheriffDue then return false end
    local targetRoot,info=sheriffTarget(now)
    if not targetRoot then
        restoreShot()
        sheriffDue=now+0.25
        sheriffStatus.Text=info
        return false
    end
    if shot then
        local s=shot
        if s.char~=char or s.target~=targetRoot or s.mapRef~=container or now>s.timeout
            or workspace.CurrentCamera~=s.camera or s.camera.CameraType~=Enum.CameraType.Scriptable then
            restoreShot(); return true
        end
        if s.fired then
            if now>=s.backAt then restoreShot() end
            return true
        end
        if s.gun.Parent~=char or not s.gun.Enabled then restoreShot(); return true end
        local aim=targetRoot.Position
        if (root.Position-s.position).Magnitude>2.5 then
            sheriffStatus.Text="Position changed · returned"
            restoreShot(); return true
        end
        if now<s.fireAt then
            s.camera.CFrame=CFrame.lookAt(root.Position+Vector3.new(0,1.4,0),aim)
            return true
        end
        if (aim-root.Position).Magnitude>16 or (aim-root.Position).Magnitude<1 then
            restoreShot(); return true
        end
        local ray=RaycastParams.new()
        ray.FilterType=Enum.RaycastFilterType.Exclude
        ray.FilterDescendantsInstances={char}
        local handle=s.gun:FindFirstChild("Handle")
        local from=handle and handle:IsA("BasePart") and handle.Position or root.Position
        local hit=workspace:Raycast(from,aim-from,ray)
        if hit and not hit.Instance:IsDescendantOf(targetRoot.Parent) then
            sheriffStatus.Text="Blocked / retrying"
            restoreShot(); return true
        end
        s.camera.CFrame=CFrame.lookAt(root.Position+Vector3.new(0,1.4,0),aim)
        s.fired=true
        s.backAt=now+0.18
        bag.lastShotSample=bag.updated
        sheriffDue=now+2.5
        bag.nextPoll=now+0.3
        sheriffStatus.Text="Shot attempted · checking role"
        s.gun:Activate()
        return true
    end
    if bag.lastShotSample and bag.updated<=bag.lastShotSample then return false end
    if state.above and (not session or session.mode~="above" or not platform or not platform.Parent) then
        return false
    end
    local gun=ui.ownedGun()
    if not gun or not gun:IsA("Tool") then
        sheriffStatus.Text="Waiting for Gun"; sheriffDue=now+0.5; return false
    end
    if gun.Parent~=char then hum:EquipTool(gun); sheriffDue=now+0.25; return false end
    local camera=workspace.CurrentCamera
    if not camera or camera.CameraType==Enum.CameraType.Scriptable or not gun.Enabled then return false end
    local aim=targetRoot.Position
    local last=bag.shotRoute
    if not last or last.target~=targetRoot or (aim-last.anchor).Magnitude>5 then
        last={anchor=aim,target=targetRoot,tries=0}
        bag.shotRoute=last
    end
    if last.tries>=2 then
        sheriffStatus.Text="Paused · waiting for target to move"
        sheriffDue=now+0.4
        return false
    end
    local pos=ui.shotPosition(char,hum,root,targetRoot,last.position)
    if not pos then
        sheriffStatus.Text="Waiting for a clear position"
        sheriffDue=now+0.5
        return false
    end
    last.tries=last.tries+1
    last.position=pos
    sheriffDue=now+2.5
    shot={char=char,hum=hum,root=root,origin=char:GetPivot(),auto=hum.AutoRotate,
        stand=hum.PlatformStand,camera=camera,view=camera.CFrame,kind=camera.CameraType,
        gun=gun,target=targetRoot,position=pos,mapRef=container,fireAt=now+0.16,timeout=now+1}
    hum.AutoRotate=false
    hum.PlatformStand=false
    camera.CameraType=Enum.CameraType.Scriptable
    local offset=root.CFrame:ToObjectSpace(char:GetPivot())
    char:PivotTo(CFrame.lookAt(pos,aim)*offset)
    root.AssemblyLinearVelocity=Vector3.zero
    root.AssemblyAngularVelocity=Vector3.zero
    camera.CFrame=CFrame.lookAt(pos+Vector3.new(0,1.4,0),aim)
    sheriffStatus.Text="Aiming at @"..info
    return true
end

-- Manual pistol controls. No remote calls or weapon changes.
function ui.mountAim()
    local picker=rounded(box(ui.aim,5,46,309,215,C.card),11,true)
    picker.Visible=false
    picker.Active=true
    picker.ZIndex=8
    text(picker,"Choose a letter",12,4,202,33,14,true)
    local cancel=button(picker,"×",266,5,33,30)
    local keys={}
    local nextShot=0
    local field=rounded(make("TextBox",picker,{Name="ShotKeyInput",Position=px(10,173),Size=px(289,34),
        BackgroundColor3=C.field,TextColor3=C.ink,PlaceholderColor3=C.dim,Text="",PlaceholderText="Type one letter · A–Z",
        TextSize=14,ClearTextOnFocus=true,BorderSizePixel=0,Font=Enum.Font.Gotham}),8)
    function ui.closePicker()
        picker.Visible=false
        if Input.GetFocusedTextBox and Input:GetFocusedTextBox()==field then field:ReleaseFocus(false) end
        field.Text=""
    end
    local function choose(letter)
        state.fireKey=letter
        ui.keyButton.Text=letter
        ui.closePicker()
        ui.aimStatus.Text="Shot key: "..letter.." · save in Server"
    end
    for i,row in ipairs({"QWERTYUIOP","ASDFGHJKL","ZXCVBNM"}) do
        for j=1,#row do
            local letter=row:sub(j,j)
            local b=button(picker,letter,10+(10-#row)*14.5+(j-1)*29,43+(i-1)*43,27,38)
            keys[letter]=b
            bind(b.Activated,function() choose(letter) end)
        end
    end
    local layout={}
    for i,code in utf8.codes("йцукенгшщзфывапролдячсмить") do
        local index=utf8.len(("йцукенгшщзфывапролдячсмить"):sub(1,i-1))+1
        layout[utf8.char(code)]=("QWERTYUIOPASDFGHJKLZXCVBNM"):sub(index,index)
        layout[utf8.char(code-32)]=layout[utf8.char(code)]
    end
    layout["і"]="S";layout["І"]="S"
    bind(field:GetPropertyChangedSignal("Text"),function()
        if not picker.Visible or field.Text=="" then return end
        local value=field.Text:match("^%s*(.-)%s*$")
        local letter=layout[value] or value:upper()
        if keys[letter] then choose(letter) else field.Text="" end
    end)
    bind(cancel.Activated,ui.closePicker)
    bind(ui.keyButton.Activated,function()
        for k,b in pairs(keys) do
            b.BackgroundColor3=k==state.fireKey and ui.accent or C.field
            b.TextColor3=k==state.fireKey and C.black or C.ink
        end
        picker.Visible=true
        field.Text=""
        if Input.KeyboardEnabled and field.CaptureFocus then field:CaptureFocus() end
    end)
    local function resolve(now)
        if shot or transitioning or reconnect.active then return nil,"Busy" end
        if not container or not container:IsDescendantOf(workspace) then return nil,"Waiting for a round" end
        local char=character()
        if not char then return nil,"Waiting for character" end
        pollBag(now,char)
        local gun=char:FindFirstChild("Gun")
        if not gun or not gun:IsA("Tool") then return nil,"Equip Gun" end
        local target,name=sheriffTarget(now,true)
        if not target then return nil,name end
        local cam=workspace.CurrentCamera
        if not cam or cam.CameraType==Enum.CameraType.Scriptable then return nil,"Camera busy" end
        -- Check the weapon's line of sight independently of the third-person camera.
        local handle=gun:FindFirstChild("Handle")
        local source=handle and handle:IsA("BasePart") and handle or char:FindFirstChild("Head")
        local origin=source and source.Position or cam.CFrame.Position
        local params=RaycastParams.new()
        params.FilterType=Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances={char}
        local model=target.Parent
        if not model then return nil,"Target lost" end
        local obstruction
        for _,key in ipairs({"HumanoidRootPart","UpperTorso","Torso","Head"}) do
            local part=key=="HumanoidRootPart" and target or model:FindFirstChild(key)
            if part and part:IsA("BasePart") then
                local pos=part.Position
                local delta=pos-origin
                if delta.Magnitude>=0.1 and (pos-cam.CFrame.Position).Magnitude>=0.1 then
                    local hit=workspace:Raycast(origin,delta,params)
                    if not hit or hit.Instance:IsDescendantOf(model) then
                        return gun,name,cam,pos,part
                    end
                    obstruction=obstruction or hit.Instance.Name
                end
            end
        end
        if obstruction then return nil,"Blocked by "..obstruction,nil,nil,target end
        return nil,"Target too close"
    end
    local holdUntil=0
    local function feedback(message)
        holdUntil=os.clock()+2.5
        ui.aimStatus.Text=message
    end
    local function attempt()
        if not alive or not ready or picker.Visible and panel.Visible then return end
        if not state.silent then feedback("Enable Silent Aim first"); return end
        local now=os.clock()
        if now<nextShot then return end
        local snapshot,owner,map=bag,player.Character,container
        local function cancelled()
            return not alive or not ready or not state.silent or snapshot~=bag or owner~=player.Character
                or container~=map or Input:GetFocusedTextBox() or (picker.Visible and panel.Visible)
        end
        local gun,name,cam,pos,part=resolve(now)
        if not gun and name=="Waiting for role data" and bag.busy then
            nextShot=now+0.8
            feedback("Reading role data…")
            repeat task.wait() until not snapshot.busy or cancelled() or os.clock()>=nextShot
            nextShot=0
            if cancelled() then return end
            gun,name,cam,pos,part=resolve(os.clock())
        end
        -- Retry only visibility, never repeat an activation.
        if not gun and part then
            local original=part.Parent
            nextShot=os.clock()+0.24
            feedback(name.." · checking again")
            for _=1,3 do
                task.wait(0.06)
                if cancelled() or os.clock()>nextShot then break end
                gun,name,cam,pos,part=resolve(os.clock())
                if gun or not part or part.Parent~=original then break end
            end
            nextShot=0
            if cancelled() then return end
            if part and part.Parent~=original then feedback("Target changed"); return end
        end
        if not gun then feedback(name); return end
        if not gun.Enabled then feedback("Gun not ready"); return end
        nextShot=os.clock()+0.35
        local view=cam.CFrame
        local ok=pcall(function()
            local aimed=CFrame.lookAt(view.Position,pos)
            if Input.MouseEnabled then
                local mouse=Input:GetMouseLocation()
                local ray=cam:ViewportPointToRay(mouse.X,mouse.Y)
                local localDir=view:VectorToObjectSpace(ray.Direction)
                aimed=aimed*CFrame.lookAt(Vector3.zero,localDir):Inverse()
            end
            cam.CFrame=aimed
            gun:Activate()
        end)
        local aimedView=cam.CFrame
        local function release()
            if workspace.CurrentCamera==cam and cam.CFrame==aimedView then cam.CFrame=view end
            if ok and gun.Deactivate then pcall(function() gun:Deactivate() end) end
        end
        if ok then task.defer(release) else release() end
        feedback(ok and "Shot attempted · @"..name or "Gun activation failed")
    end
    local firing=false
    local function fire()
        if firing then return end
        firing=true
        local ok,err=pcall(attempt)
        firing=false
        if not ok and alive then
            nextShot=0
            feedback("Shot error · see console")
            warn("CEMEH v1 | Fire",err)
        end
    end
    bind(ui.fire.Activated,fire)
    function ui.aimInput(input)
        if input.UserInputType~=Enum.UserInputType.Keyboard or Input:GetFocusedTextBox() then return false end
        local letter=input.KeyCode.Name
        if picker.Visible and panel.Visible then
            if keys[letter] then choose(letter); return true end
            if letter=="Escape" then ui.closePicker(); return true end
            return false
        end
        if state.silent and letter==state.fireKey then fire(); return true end
        return false
    end
    local checkAt=0
    local aimCam,aimPart
    local function update()
        if not alive or not ready or not state.aimlock or shot or transitioning or Input:GetFocusedTextBox() then
            aimPart=nil
            checkAt=0
            return
        end
        local now=os.clock()
        if now>=checkAt then
            checkAt=now+0.08
            local gun,name,cam,_,part=resolve(now)
            aimCam=cam
            aimPart=part
            if now>=holdUntil then ui.aimStatus.Text=gun and "Locked · @"..name or name end
        end
        if aimPart and aimPart.Parent and workspace.CurrentCamera==aimCam and aimCam.CameraType~=Enum.CameraType.Scriptable then
            local origin=aimCam.CFrame.Position
            if (aimPart.Position-origin).Magnitude>0.1 then aimCam.CFrame=CFrame.lookAt(origin,aimPart.Position) end
        end
    end
    bind(RunService.Heartbeat,function()
        if alive and state.silent and not transitioning and not reconnect.active and container then
            local char=character()
            if char and char:FindFirstChild("Gun") then pollBag(os.clock(),char) end
        end
    end)
    if RunService.RenderStepped then bind(RunService.RenderStepped,update) end
end
ui.mountAim()

-- Read the event currency for Discord only when the player opens the event page.
function ui.readSnowBalance()
    local function label(o)
        if (o:IsA("TextLabel") or o:IsA("TextButton")) and o.TextTransparency<1 then
            return (o.Text:gsub("<.->",""):lower():gsub("[%s,]",""))
        end
        return ""
    end
    for _,title in ipairs(playerGui:GetDescendants()) do
        if label(title)=="giftsgiven" and shown(title) then
            local screen=title:FindFirstAncestorOfClass("ScreenGui")
            if not screen then return end
            local icons,amount={},nil
            local items=screen:GetDescendants()
            for _,o in ipairs(items) do
                if o:IsA("ImageLabel") and o.Image~="" and o.ImageTransparency<1 and shown(o)
                    and o:FindFirstAncestorWhichIsA("GuiButton") then
                    icons[o.Image]=true
                end
            end
            for _,o in ipairs(items) do
                if o:IsA("ImageLabel") and icons[o.Image] and o.ImageTransparency<1 and shown(o)
                    and not o:FindFirstAncestorWhichIsA("GuiButton") then
                    for _,v in ipairs(o.Parent:GetChildren()) do
                        if label(v):match("^%d+$") and shown(v) then
                            if amount and amount~=v then return end
                            amount=v
                        end
                    end
                end
            end
            ui.snowSource=amount
            return
        end
    end
end

-- 8. Above follows lobby, map entry and full bag.
onToggle=function(key)
    state[key]=not state[key]
    if key=="grab" then
        if shot and shot.pickup then restoreShot() end
        ui.nextGrab=0
        scanAt=0
        bag.nextPoll=0
        ui.grabStatus.Text=state.grab and "Waiting for dropped gun" or "Pickup off"
        return
    end
    if key=="silent" or key=="aimlock" then
        scanAt=0
        bag.nextPoll=0
        ui.aimStatus.Text=(state.silent or state.aimlock) and "Equip Gun · waiting for target" or "Aim off"
        return
    end
    if key=="esp" or key=="names" then
        if state.names and key=="names" then state.esp=true end
        if not state.esp then state.names=false end
        ui.clearESP()
        ui.espStatus.Text=state.esp and "Waiting for role data" or "ESP: off"
        ui.nextESP=0
        scanAt=0
        return
    end
    if key=="fast" or key=="under" or key=="farm" then
        if state[key] then
            for _,mode in ipairs({"fast","under","farm"}) do
                if mode~=key then state[mode]=false end
            end
        end
        target,arrivedAt=nil,nil
        if session and session.mode=="farm" then stopMovement(true) end
        table.clear(ignored)
        key="farm"
    end
    if key=="combat" then sparedId=nil end
    if key=="sheriff" or key=="farm" or key=="above" or key=="combat" then restoreShot() end
    if key=="autoReset" then
        resetBag()
        scanAt=0
    elseif key=="autoPause" then
        updateCycle(nil,0)
        bag.nextPoll=0
    elseif key=="farm" or key=="above" then
        if key=="farm" and not state.above then resetBag() else bag.nextPoll=0 end
        if session and session.mode=="above" then
            if not state.above then stopMovement(true) end
        elseif not state.farm and not (state.fast or state.under) then
            stopMovement(true)
        end
        scanAt=0
    elseif key=="sheriff" then
        bag.shotRoute=nil
        sheriffDue=0
        bag.nextPoll=0
        scanAt=0
    elseif key=="combat" then
        resetCombatRound()
        bag.nextPoll=0
    elseif key=="vote" then
        run=nil
        gate={nextCheck=0,finished=false}
        voteStatus.Text=state.vote and "Vote: waiting for map choice" or "Vote: off"
    end
end
redraw()
-- Keep the farm selection independent of the character's lifetime.
do
    local blocked,watched,deathConnection
    local function detach()
        if deathConnection then deathConnection:Disconnect(); deathConnection=nil end
        watched=nil
    end
    local function pause()
        if not alive or not container or not container:IsDescendantOf(workspace) then return end
        if not (state.farm or state.fast or state.under or state.above) and not session then return end
        blocked=container
        restoreShot()
        cancelPursuit()
        stopMovement(false)
        resetBag()
        table.clear(ignored)
        farmStatus.Text="Farm paused · waiting for next round"
    end
    -- Explicit round flags override leftover coins during intermission.
    function ui.roundFlag(now)
        if now>=(ui.flagDue or 0) then
            ui.flagDue=now+0.2
            ui.roundActive=nil
            for _,source in ipairs({workspace,game:GetService("ReplicatedStorage")}) do
                for _,name in ipairs({"RoundActive","InRound","RoundInProgress"}) do
                    local flag=source:GetAttribute(name)
                    local item=source:FindFirstChild(name)
                    if item and item:IsA("BoolValue") then flag=item.Value end
                    if type(flag)=="boolean" then ui.roundActive=flag; return flag end
                end
            end
        end
        return ui.roundActive
    end
    function ui.waitForRound(now)
        local enabled=state.farm or state.fast or state.under
        if blocked and container and container~=blocked then
            blocked=nil
            detach()
        end
        if enabled or state.above then
            local active=ui.roundFlag(now)
            if active==false then ui.intermission=true; ui.enteredMap=nil end
            if active==true and ui.intermission then
                ui.intermission=nil
                blocked=nil
                resetContainer=nil
                resetBag()
                table.clear(ignored)
            end
            if not container or not container:IsDescendantOf(workspace) or active==false then
                detach()
                return true
            end
        end
        if (enabled or state.above) and blocked then
            farmStatus.Text="Farm paused · waiting for next round"
            return true
        end
        if not (enabled or state.above) or not container then detach(); return false end
        local char=player.Character
        local hum=char and char:FindFirstChildOfClass("Humanoid")
        if not hum then return false end
        if hum.Health<=0 then
            if watched==hum then pause() end
            return true
        end
        if watched~=hum then
            detach()
            watched=hum
            if hum.Died then
                deathConnection=hum.Died:Connect(function()
                    if watched==hum then pause() end
                end)
            end
        end
        pollBag(now,char)
        local record=bag.roles and bag.roles[player.Name]
        if type(record)=="table" and (record.Role=="Lobby" or record.Role=="Spectator") then
            return true
        end
        if type(record)=="table" and (record.Dead==true or record.Killed==true) then
            pause()
            return true
        end
        return false
    end
    function ui.farmPausedForVote()
        return container~=nil and (blocked==container or resetContainer==container)
    end
    ui.detachFarmWatch=detach
    bind(player.CharacterRemoving,function(old)
        if watched and old and watched.Parent==old then pause() end
        detach()
        restoreShot()
        cancelPursuit()
        resetBag()
        stopMovement(false)
    end)
end
bind(player.CharacterAdded,function()
    resetBag()
    stopMovement(false)
    scanAt=0; table.clear(ignored)
end)

-- Keep collisions off before physics, including frames with no target.
bind(RunService.PreSimulation,function()
    if alive and not shot and (state.farm or state.fast or state.under) and session and session.mode=="farm" and session.hold
        and session.char==player.Character and session.root.Parent and session.hum.Health>0
        and container and container:IsDescendantOf(workspace) then
        noclip()
        session.root.AssemblyLinearVelocity=Vector3.zero
        session.root.AssemblyAngularVelocity=Vector3.zero
    end
end)
-- Always on. Only restore a pose from the same character and physics step.
function ui.installGuard()
    local pivot,pos,body,lastY
    local function clear()
        pivot,pos,body,lastY=nil,nil,nil,nil
    end
    bind(player.CharacterRemoving,clear)
    bind(player.CharacterAdded,clear)
    local function inspect(after)
        if not alive then return end
        local char,hum,root=character()
        if not root or root.Anchored or hum.SeatPart or hum.Sit then clear(); return end
        if root~=body then clear(); body=root end
        local v=root.AssemblyLinearVelocity
        local limit=math.max(115,hum.WalkSpeed*3)
        local impulse=v.X*v.X+v.Z*v.Z>limit*limit or v.Y>120
            or (v.Y < -120 and lastY and lastY-v.Y>90)
        if impulse or root.AssemblyAngularVelocity.Magnitude>38 then
            if after and pivot and (root.Position-pos).Magnitude>0.8 then char:PivotTo(pivot) end
            if impulse then root.AssemblyLinearVelocity=Vector3.zero end
            root.AssemblyAngularVelocity=Vector3.zero
        end
        lastY=root.AssemblyLinearVelocity.Y
        if after then pivot=nil else pos=root.Position; pivot=char:GetPivot() end
    end
    bind(RunService.PreSimulation,function() inspect(false) end)
    bind(RunService.PostSimulation or RunService.Heartbeat,function() inspect(true) end)
end
ui.installGuard()

local function checkFullReset(now)
    if not state.autoReset or not container or transitioning or not container:IsDescendantOf(workspace) then return false end
    if resetContainer==container then
        farmStatus.Text="Reset done · waiting for next map"
        return true
    end
    local char,hum=character()
    if not char then return false end
    pollBag(now,char)
    if not bag.full or not bag.count or bag.count<CFG.BagThreshold then return false end
    if state.sheriff and ui.ownedGun() and sheriffTarget(now) then return false end
    if state.combat and not combat.finished then
        local mine=bag.roles and bag.roles[player.Name]
        if not mine or mine.Role=="Murderer" then return false end
    end
    resetContainer=container
    restoreShot()
    cancelPursuit()
    stopMovement(true)
    farmStatus.Text="50/50 · resetting"
    hum.Health=0
    return true
end
local lastError=0
bind(RunService.Heartbeat,function(dt)
    if not alive then return end
    if reconnect.active then restoreShot(); return end
    local now=os.clock()
    local ok,err=pcall(function()
        if (ui.reporting or state.silent or state.aimlock or state.esp or state.autoReset or state.farm or state.fast or state.under or state.above or state.combat or state.sheriff or state.grab) and now>=scanAt then
            scanAt=now+CFG.SearchInterval
            scanCoins(now)
            if ui.reporting and player.Character then pollBag(now,player.Character) end
        end
        -- Service voting even if farming has paused for death or a full bag.
        if state.vote then
            local voteOK,voteErr=pcall(voteStep,now)
            if not voteOK then
                gate.active=false
                gate.nextCheck=now+3
                finishVote("Vote error: see F9")
                warn("CEMEH v1 vote: "..tostring(voteErr))
            end
            if gate.active then
                if shot then restoreShot() end
                if state.above and ((gate.finished and not run) or (run and run.phase=="ready")) then
                    local char,hum,root=character()
                    if char then aboveStep(char,hum,root,true) end
                    return
                end
                if state.farm or state.fast or state.under then farmStatus.Text="Farm paused · map voting" end
                return
            end
        end
        if ui.waitForRound(now) then
            if shot then restoreShot() end
            ui.enteredMap=nil
            if session and session.mode=="farm" then stopMovement(false) end
            farmStatus.Text="Farm paused · waiting for next round"
            if state.above then
                local char,hum,root=character()
                if char then aboveStep(char,hum,root,true) end
            end
            return
        end
        if state.grab or (shot and shot.pickup) then
            local okGrab,busyGrab=pcall(ui.grabStep,now)
            if not okGrab then
                if shot and shot.pickup then restoreShot() end
                ui.nextGrab=now+2
                ui.grabStatus.Text="Pickup error · retrying"
                warn("CEMEH v1 Grab",busyGrab)
            elseif busyGrab then return end
        end
        local holdingAbove=false
        local mine=bag.roles and bag.roles[player.Name]
        local clearing=state.combat and bag.full and not combat.finished and roleAlive(mine) and mine.Role=="Murderer"
        if state.above and not clearing and not shot then
            local char,hum,root=character()
            if not char then return end
            if ui.aboveRound(now,char,hum,root) then
                if not bag.full or not state.sheriff then return end
                holdingAbove=true
            end
        end
        if session and session.lobby then
            -- A map spawn may already have moved the character away from the pad.
            local near=platform and (session.root.Position-platform.Position).Magnitude<16
            stopMovement(near)
        end
        if not state.above and not shot and checkFullReset(now) then return end
        local shotOK,busy=pcall(sheriffStep,now)
        if not shotOK then
            restoreShot()
            state.sheriff=false
            redraw()
            sheriffStatus.Text="Sheriff error / see F9"
            warn("CEMEH v1 Sheriff: "..tostring(busy))
        elseif busy then
            return
        end
        if holdingAbove or (state.above and bag.full and not clearing) then return end
        local roleActive=combatStep(now)
        if roleActive or (clearing and state.above) then
            farmStatus.Text="Farm paused / Murderer"
        elseif state.farm or state.fast or state.under or state.above then
            local char,hum,root=character()
            if char then
                if (state.above and (state.farm or state.fast or state.under)) or (state.autoPause and state.farm) then pollBag(now,char) end
                if state.above and not (state.farm or state.fast or state.under) then
                    farmStatus.Text="Above: on map · "..tostring(bag.count or "?").."/50"
                else
                    farmStep(dt,now,char,hum,root)
                    if state.above and container then
                        farmStatus.Text=bag.count and ("Above Map: "..bag.count.."/50")
                            or "Above Map: bag unavailable"
                    end
                end
            else stopMovement(false); farmStatus.Text="Waiting for character" end
        else
            if session or platform then stopMovement(true) end
            farmStatus.Text="Farm: off"
        end
    end)
    if not ok and now-lastError>2 then
        lastError=now
        restoreShot()
        stopMovement(true)
        cancelPursuit()
        state.combat=false
        state.autoReset=false
        state.farm=false; state.fast=false; state.under=false; state.above=false; resetBag()
        redraw()
        farmStatus.Text="Movement stopped: check F9"
        warn("CEMEH HUB:",err)
    end
end)

bind(ui.import.Activated,function()
    local raw=ui.code.Text:match("^%s*(.-)%s*$")
    if raw=="" or not prefs.load(raw) then saveStatus.Text="Invalid code or different account / place";return end
    restoreShot()
    cancelPursuit()
    stopMovement(true)
    ui.clearESP()
    resetCombatRound()
    run=nil
    gate={nextCheck=0,finished=false}
    scanAt=0
    selectProtected(prefs.userId,prefs.username)
    state.manualMs=state.pauseMs
    resetBag()
    ui.showCycles()
    ui.keyButton.Text=state.fireKey
    ui.apply()
    saveStatus.Text="Code applied. Save Settings to keep it."
end)
local function cleanup()
    if not alive then return end
    alive=false
    ready=false
    ui.clearReports()
    ui.detachFarmWatch()
    for _,tw in pairs(ui.tweens) do tw:Cancel() end
    serial=serial+1
    reconnect.active=false
    pcall(ui.clearESP)
    pcall(restoreShot)
    pcall(cancelPursuit)
    pcall(stopMovement,true)
    for _,c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    table.clear(connections)
end
-- The welcome screen owns its own blur and removes it on early shutdown.
local function welcome()
    local overlay=box(gui,0,0,0,0,C.black)
    overlay.Size=UDim2.fromScale(1,1)
    overlay.BackgroundTransparency=0.36
    overlay.ZIndex=20
    local greeting=text(overlay,"hey xx",0,0,0,0,36,true)
    greeting.Size=UDim2.fromScale(1,1)
    greeting.TextXAlignment=Enum.TextXAlignment.Center
    greeting.ZIndex=21
    local blur
    pcall(function()
        blur=make("BlurEffect",game:GetService("Lighting"),{Name="CemehIntroBlur",Size=22})
    end)
    local function clearBlur()
        if blur then blur:Destroy(); blur=nil end
    end
    bind(gui.Destroying,clearBlur)
    task.delay(1,function()
        clearBlur()
        if not alive or not gui.Parent then return end
        local ok,why=pcall(function()
            overlay:Destroy()
            layout()
            panel.Visible=true
            ready=true
            refreshInput()
        end)
        if reportBoot then reportBoot(ok,why) elseif not ok then warn(why) end
    end)
end
welcome()
bind(gui.Destroying,cleanup)
bind(unload.Activated,function()
    cleanup()
    gui:Destroy()
end)
print("CEMEH HUB | Black dashboard v1")

]====]
local boot=[=====[
local function launch()
    local compile=loadstring
    if type(compile)~="function" then
        error("CEMEH v1: loadstring unavailable")
    end
    local start,err=compile(body,"CEMEH v1")
    if not start then error(err) end
    local function build(place,issued,payload)
        return "if game.PlaceId~="..tostring(place).." or os.time()>"..tostring(issued+120).." then return end\n"
            .."if not game:IsLoaded() then game.Loaded:Wait() end\n"
            .."local body=[====[\n"..body.."]====]\n"
            .."local boot=["..string.rep("=",5).."[\n"..boot.."]"..string.rep("=",5).."]\n"
            .."local saved="..(payload and string.format("%q",payload) or "nil").."\n"
            .."local issued="..tostring(issued).."\n"..boot
    end
    return start(build,issued,saved,reportBoot)
end
return launch()
]=====]
local issued,saved=nil,nil
local banner,caption
local function reportBoot(ok,reason)
    if ok then
        if banner then banner:Destroy() end
        return
    end
    local message="CEMEH v1 | "..tostring(reason)
    warn(message)
    if caption then
        caption.Text=message
        task.delay(30,function() banner:Destroy() end)
    end
end
print("CEMEH v1 | Starting")
local function prepare()
    local players=game:GetService("Players")
    local deadline=os.clock()+15
    while not players.LocalPlayer and os.clock()<deadline do task.wait(0.1) end
    local p=players.LocalPlayer
    if not p then error("LocalPlayer timeout") end
    local parent=p:WaitForChild("PlayerGui",15)
    if not parent then error("PlayerGui timeout") end
    banner=Instance.new("ScreenGui")
    banner.Name="CemehStartup"
    banner.ResetOnSpawn=false
    banner.DisplayOrder=500
    banner.Parent=parent
    caption=Instance.new("TextLabel")
    caption.Size=UDim2.new(0.90,0,0,76)
    caption.Position=UDim2.new(0.05,0,0,8)
    caption.BackgroundColor3=Color3.fromRGB(14,16,22)
    caption.TextColor3=Color3.fromRGB(230,240,255)
    caption.TextWrapped=true
    caption.TextSize=15
    caption.Text="CEMEH v1 | Starting..."
    caption.Parent=banner
end
local function launch()
    local compile=loadstring
    if type(compile)~="function" then
        error("CEMEH v1: loadstring unavailable")
    end
    local start,err=compile(body,"CEMEH v1")
    if not start then error(err) end
    local function build(place,issued,payload)
        return "if game.PlaceId~="..tostring(place).." or os.time()>"..tostring(issued+120).." then return end\n"
            .."if not game:IsLoaded() then game.Loaded:Wait() end\n"
            .."local body=[====[\n"..body.."]====]\n"
            .."local boot=["..string.rep("=",5).."[\n"..boot.."]"..string.rep("=",5).."]\n"
            .."local saved="..(payload and string.format("%q",payload) or "nil").."\n"
            .."local issued="..tostring(issued).."\n"..boot
    end
    return start(build,issued,saved,reportBoot)
end
local ok,why=pcall(function()
    prepare()
    launch()
end)
if not ok then
    reportBoot(false,why)
    if not caption then
        pcall(function()
            game:GetService("StarterGui"):SetCore("SendNotification",{Title="CEMEH v1",Text=tostring(why),Duration=12})
        end)
    end
end
