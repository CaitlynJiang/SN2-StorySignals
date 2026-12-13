-- Story Signals 0.2.3 | Co-op test build for Subnautica 2.
-- Public interface only. Never loads soft assets, edits a save or consumes an event.
local helpers = require("UEHelpers")
local story = require("StorySignalsEntries")
local config = require("StorySignalsConfig")
local cleanName = require("StorySignalsIdentity").cleanName
local PATH = "/Game/Blueprints/UI/HUD/Notifications/WBP_Notification.WBP_Notification_C"
local SYSTEM = "/Script/UWENotifications.UWENotificationSystemViewModel:"
local PREFIX = "[StorySignals] "
local states, hooks, warned = {}, {}, {}
local detail,sources,relay
local armed, sweepPending, count = false, false, 0
local sampleMeters, showDistance = nil, config.showDistance == true
local lastEvent = "none"
local function log(s) print(PREFIX .. s .. "\n") end
local function warn(key, message)
    if not warned[key] then warned[key] = true; log(message) end
end
local function try(f, ...)
    local ok, x = pcall(f, ...)
    if ok then return x end
end
local function alive(x)
    if x == nil then return false end
    return try(function() return x:IsValid() end) == true
end
local function addr(x) return x:GetAddress() end
local function text(x)
    if type(x) == "string" then return x end
    return try(function() return x:ToString() end) or ""
end
local function deref(soft)
    if soft == nil then return nil end
    local obj = try(function() return soft:Get() end)
    if alive(obj) then return obj end
    obj = try(function() return helpers.GetKismetSystemLibrary():Conv_SoftObjectReferenceToObject(soft) end)
    if alive(obj) then return obj end
end
local function assetPath(soft, obj)
    if obj then
        local n = try(function() return obj:GetFullName() end)
        if n then return n:match("(/Game/[^%.:']+)") end
    end
    local value = try(function()
        return text(helpers.GetKismetSystemLibrary():Conv_SoftObjectReferenceToString(soft))
    end)
    if value then return value:match("(/Game/[^%.:']+)") end
end
local function isStory(vm)
    local asset = deref(vm.DataAsset)
    local path = assetPath(vm.DataAsset, asset)
    if path and story[path] then return true, "catalog", path, asset end
    -- Some flora and corals also have Dialogue. Audio alone is not a story flag.
    if path then return false, "other-entry" end
    return false, "no-entry"
end

-- GetPlayerColor returns an sRGB FColor. Slate expects FLinearColor.
local function linear(v)
    v = v / 255
    if v <= 0.04045 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
end
local function readRGB(c)
    if not c or not c.R or not c.G or not c.B or c.A == 0 then return nil end
    return {R=linear(c.R), G=linear(c.G), B=linear(c.B), A=1}
end
local function playerTint(ps)
    local color = try(function() return readRGB(ps:GetPlayerColor()) end)
               or try(function() return readRGB(ps.PlayerColor) end)
    if not color then return {R=0.69,G=0.55,B=1,A=1}, "fallback" end
    -- Preserve hue for dark suits by lifting the name toward white on the dark HUD.
    local y = color.R * 0.2126 + color.G * 0.7152 + color.B * 0.0722
    if y < 0.39 then
        local t = (0.39 - y) / (1 - y)
        for _, k in ipairs({"R","G","B"}) do color[k] = color[k] + (1-color[k])*t end
    end
    return color, "suit"
end
local function owner(widget)
    local pc = try(function() return widget:GetOwningPlayer() end)
    if not alive(pc) then return nil end
    if not try(function() return pc:IsLocalPlayerController() end) then return nil end
    local ps = pc.PlayerState
    if alive(ps) then return ps end
end
-- Single snapshot from the identified sender. Never infer a sender from distance.
local function memberDistance(player, me)
    if not player:IsA("/Script/Subnautica2.SN2PlayerState") then return end
    local member=player:GetTeamMemberViewModel()
    if not alive(member) or member.IsLocalPlayer~=false then return end
    local id=player.PlayerId
    if type(id)~="number" or id<0 or id==me.PlayerId or member.PlayerId~=id then return end
    local world=me:GetWorld()
    if not alive(world) or not alive(member.World) or addr(world)~=addr(member.World) then return end
    local meters=member.DistanceMeters
    if type(meters)=="number" and meters>=0.5 and meters<math.huge then
        return math.floor(meters+0.5)
    end
end
local function withDistance(name, meters)
    if meters then return name.." · "..meters.." m" end
    return name
end
local function resolve(widget, vm, state)
    local me = owner(widget)
    if state.test then
        local tint, typeName = playerTint(me)
        return {name=withDistance("Dreamer",state.sample), tint=tint}, "solo-test/" .. typeName
    end
    local eligible, reason, path, asset = isStory(vm)
    if not eligible then return nil, reason end
    if not me then return nil, "no-local-player" end
    local player, origin
    if sources then
        local ok,p,where=pcall(sources.resolve,vm,state,path,asset,me)
        if ok then player,origin=p,where
        else warn("attribution","Source probe unavailable. Using native field only.") end
    end
    if not origin then player,origin=deref(vm.Instigator),"vm" end
    if not player then return nil, origin=="vm" and "no-instigator" or origin end
    if origin~="vm" then reason=origin end
    if not try(function() return player:IsA("/Script/Engine.PlayerState") end) then
        return nil, "not-player"
    end
    -- A replication callback may arrive after the original notification has gone.
    -- Do not finish a pending name against a different player or entry.
    if state.waiting and (state.waiting~=addr(player) or state.entry~=path) then
        return nil, "source-changed"
    end
    if relay and not state.sent then
        state.sent=true
        local ok=pcall(relay.publish,path,player,me)
        if not ok then warn("relay-send","Relay unavailable, kept local attribution.") end
    end
    -- Use the notification's own source, never the recipient or the nearest diver.
    -- Self discoveries are credited in the PDA but keep the native HUD.
    if detail and not state.credited then
        -- Only the original VM path writes new credits to the local cache.
        state.ticket=state.ticket or {sessionOnly=origin~="vm"}
        state.credited=try(detail.record,path,player,state.ticket)==true
        if state.ticket.stale then return nil,"source-changed" end
    end
    local name = cleanName(text(try(function() return player:GetPlayerName() end)))
    if not name then
        state.waiting,state.entry=addr(player),path
        return nil, "waiting-for-name"
    end
    state.waiting=nil
    if addr(me) == addr(player) then return nil, "self" end
    local tint, typeName = playerTint(player)
    local meters, suffix=nil,""
    if showDistance then
        meters=try(memberDistance,player,me)
        suffix=meters and "/distance" or "/no-distance"
    end
    return {name=withDistance(name,meters),tint=tint}, "remote/" .. reason .. "/" .. typeName .. suffix
end

-- Keep snapshots in plain Lua values, never a live UObject or a callback parameter.
local function vec(v) return {X=v.X, Y=v.Y} end
local function copyColor(slate)
    local c = slate.SpecifiedColor
    return {SpecifiedColor={R=c.R,G=c.G,B=c.B,A=c.A},ColorUseRule=slate.ColorUseRule or 0}
end
-- The gradient and the rounded stroke are separate UImages. Work on instance
-- brushes only. Do not replace the shared texture or change the wash/fill.
local function matches(a,b)
    local x,y=a.SpecifiedColor,b.SpecifiedColor
    return math.abs(x.R-y.R)<0.0001 and math.abs(x.G-y.G)<0.0001
       and math.abs(x.B-y.B)<0.0001 and math.abs(x.A-y.A)<0.0001
end
local function frameColor(tint,alpha)
    return {SpecifiedColor={R=tint.R,G=tint.G,B=tint.B,A=alpha},ColorUseRule=0}
end
local function colorGradient(w,old,tint)
    local layer=w.OutlineGradient
    if not alive(layer) then return false end
    local original=copyColor(layer.Brush.TintColor)
    local desired=frameColor(tint,original.SpecifiedColor.A)
    old.gradient={id=addr(layer),initial=original,ours=desired}
    layer:SetBrushTintColor(desired)
    return matches(layer.Brush.TintColor,desired)
end
local function colorRim(w,old,tint)
    local box=w.Container
    if not alive(box) then return false end
    local settings=box.Brush.OutlineSettings
    -- A missing or invisible stroke may belong to another build.
    local width=settings.Width
    if type(width)~="number" or width<=0 then return false end
    local initial=copyColor(settings.Color)
    if initial.SpecifiedColor.A<=0 then return false end
    local desired=frameColor(tint,math.max(0.90,initial.SpecifiedColor.A))
    local target=math.max(width,3)
    old.rim={id=addr(box),initial=initial,ours=desired,width=width,target=target}
    settings.Color=desired
    settings.Width=target
    box:InvalidateLayoutAndVolatility()
    return matches(box.Brush.OutlineSettings.Color,desired) and box.Brush.OutlineSettings.Width==target
end
local function styleFrame(w,old,tint)
    if not config.colorFrame then return "" end
    if old.frameResult then return old.frameResult end
    local gradient=try(colorGradient,w,old,tint)
    local rim=try(colorRim,w,old,tint)
    old.frameResult=gradient and (rim and "/frame" or "/gradient") or (rim and "/rim" or "/name-only")
    return old.frameResult
end
local function restoreFrame(w,old)
    local g,r=old.gradient,old.rim
    if g then try(function()
        local layer=w.OutlineGradient
        if alive(layer) and addr(layer)==g.id and matches(layer.Brush.TintColor,g.ours) then
            layer:SetBrushTintColor(g.initial)
        end
    end) end
    if r then try(function()
        local box=w.Container
        if alive(box) and addr(box)==r.id then
            local settings=box.Brush.OutlineSettings
            if matches(settings.Color,r.ours) then settings.Color=r.initial end
            if settings.Width==r.target then settings.Width=r.width end
            box:InvalidateLayoutAndVolatility()
        end
    end) end
end
local function snapshot(w, label)
    return {
        pos=vec(w.RenderTransform.Translation),
        color=copyColor(label.ColorAndOpacity), visibility=label:GetVisibility(),
        text=text(label:GetText()), label=addr(label)
    }
end
local function restore(w, state, rollback)
    local old=state.old
    if not old then return end
    state.old=nil
    restoreFrame(w,old)
    local label=w.Instigator
    if alive(label) and addr(label)==old.label then
        try(function() label:SetColorAndOpacity(old.color) end)
        local current=text(label:GetText())
        local placeholder=current=="{Instigator}"
        local owned=old.changedText and current==old.shown
        if owned or placeholder then
            -- Rebinding can happen *after* BP populated the new card. Never copy
            -- text from a different item or expose the designer's template.
            local previous=rollback and old.text~="{Instigator}" and old.text or ""
            try(function() label:SetText(FText(previous)) end)
        end
        if (owned or placeholder or current=="") and old.changedVis and label:GetVisibility()==4 then
            try(function() label:SetVisibility(old.visibility) end)
        end
    end
    if old.appliedPos then
        try(function()
            local now=w.RenderTransform.Translation
            if now.X==old.appliedPos.X and now.Y==old.appliedPos.Y then
                w:SetRenderTranslation(old.pos)
            end
        end)
    end
end
local function apply(w, state, data)
    local label=w.Instigator
    if not alive(label) then return false end
    if not state.old then state.old=snapshot(w,label) end
    local old=state.old
    if text(label:GetText())~=data.name then
        old.changedText,old.shown=true,data.name
        label:SetText(FText(data.name))
    end
    if label:GetVisibility()==1 or label:GetVisibility()==2 then
        old.changedVis=true
        label:SetVisibility(4) -- ESlateVisibility::SelfHitTestInvisible
    end
    label:SetColorAndOpacity({SpecifiedColor=data.tint,ColorUseRule=0})
    if not old.appliedPos then
        local dx,dy=config.offsetX or 0,config.offsetY or 0
        if dx~=0 or dy~=0 then
            old.appliedPos={X=old.pos.X+dx,Y=old.pos.Y+dy}
            w:SetRenderTranslation(old.appliedPos)
        end
    end
    return true,styleFrame(w,old,data.tint)
end
local function trace(state, why)
    if state.last==why then return end
    state.last=why
    lastEvent="event="..state.id.." type="..state.kind.." result="..why
    if config.diagnostics then log(lastEvent) end
end
local function inspect(w, supplied, source)
    if not alive(w) then return end
    local key=addr(w)
    local state=states[key]
    if source=="expire" then
        -- OnExpired STARTS the exit animation. The outgoing widget is still
        -- visible. Leave it alone and ignore the delayed sweep during the fade.
        if state then state.expired=true end
        return
    end
    local vm=alive(supplied) and supplied or w.ViewModel
    if not alive(vm) then return end
    if source=="sweep" then
        if not alive(w:GetParent()) or not w:IsVisible() then return end
    end
    local vmKey=addr(vm)
    if state and state.expired and state.vm==vmKey then return end
    if state and state.vm~=vmKey then
        restore(w,state)
        states[key]=nil
        state=nil
    end
    if not state then
        local kind=tonumber(vm.Type)
        if not kind then warn("enum","Notification type unavailable. Kept original."); return end
        count=count+1
        state={vm=vmKey,id=count,kind=kind,test=(armed and kind==4)}
        if state.test then
            state.sample=sampleMeters
            armed,sampleMeters=false,nil
        end
        states[key]=state
        -- Bound stale IDs if a world closes without sending OnExpired.
        if count%64==0 then
            for k,v in pairs(states) do if count-v.id>48 then states[k]=nil end end
        end
    end
    if state.kind~=4 then trace(state,"vanilla"); return end
    if source=="sweep" and state.checkedSource then state.sourceDeferred=true end
    local style, reason=state.style,state.reason
    if not style then style,reason=resolve(w,vm,state) end
    if not style then
        trace(state,reason)
        return
    end
    local ok,applied,frame=pcall(apply,w,state,style)
    if not ok then
        restore(w,state,true)
        warn("style","Cannot style this build: "..tostring(applied))
        trace(state,"style-error")
    else
        if applied then state.style,state.reason=style,reason end
        trace(state,applied and (reason..frame) or "waiting-for-label")
    end
end

-- Widget events in this build are Blueprint functions. UE4SS calls our
-- callback after the BP event. Native functions below have explicit post-hooks.
local function safeInspect(w,vm,source)
    local ok,err=pcall(inspect,w,vm,source)
    if not ok then warn("inspect-"..source, source..": "..tostring(err)) end
end
local function hookOnce(path, before, after)
    if hooks[path] then return true end
    if not alive(try(StaticFindObject,path)) then return false end
    local ok, pre, post
    if after then ok,pre,post=pcall(RegisterHook,path,before,after)
    else ok,pre,post=pcall(RegisterHook,path,before) end
    if ok then hooks[path]={pre,post}; return true end
    warn(path,"Could not bind "..path..": "..tostring(pre))
    return false
end
if config.showByline then
    local ok,instance=pcall(function()
        return require("StorySignalsDetail").new({
            helpers=helpers,config=config,story=story,alive=alive,try=try,addr=addr,
            owner=owner,playerTint=playerTint,text=text,assetPath=assetPath,hook=hookOnce,warn=warn
        })
    end)
    if ok then detail=instance else warn("pda-load","PDA disabled: "..tostring(instance)) end
end
local function bindWidgets()
    if sources then try(sources.refresh) end
    hookOnce(PATH..":SetViewModel",function(self,param)
        safeInspect(self:get(),try(function() return param:get() end),"set")
    end)
    hookOnce(PATH..":UpdatePlayerState",function(self)
        safeInspect(self:get(),nil,"update")
    end)
    hookOnce(PATH..":OnExpired",function(self)
        safeInspect(self:get(),nil,"expire")
    end)
    if detail then try(detail.bind) end
end
local function sweep()
    sweepPending=false
    bindWidgets()
    local list=try(FindAllOf,"WBP_Notification_C") or {}
    for _,w in ipairs(list) do safeInspect(w,nil,"sweep") end
end
local function queueSweep()
    if sweepPending then return end
    sweepPending=true
    -- A single short deferred pass catches late MVVM binding. Nothing runs per frame.
    ExecuteWithDelay(85,function() ExecuteInGameThread(sweep) end)
end
local function noOverride() end
local function onPlayerName()
    -- Re-read the live widget on the game thread. Never retain an RPC parameter.
    for _,state in pairs(states) do
        if state.waiting and not state.expired then queueSweep(); break end
    end
    if detail then try(detail.nameChanged) end
end
local function onStart(stage)
    return function(_,data)
        bindWidgets()
        if sources then sources.before(stage,data) end
    end
end
local function onPost() queueSweep() end
local function bindSources()
    -- bootstrap is retried after 3.5 s. All hooks must share one evidence store.
    if sources then return end
    local ok,instance=pcall(function()
        return require("StorySignalsSource").new({
            relay=relay,helpers=helpers,story=story,config=config,alive=alive,try=try,addr=addr,
            deref=deref,assetPath=assetPath,hash=require("StorySignalsIdentity").digest,
            warn=warn,log=log,hook=hookOnce,sweep=queueSweep
        })
    end)
    if ok then
        sources=instance
        if not pcall(sources.bind) then warn("source-bind","Some co-op probes unavailable.") end
    else warn("source-load","Source module unavailable. Using native field only.") end
end
local function bootstrap()
    bindWidgets()
    if not relay then
        local ok,mod=pcall(function()
            return require("StorySignalsRelay").new({
                helpers=helpers,story=story,alive=alive,try=try,addr=addr,text=text,
                hash=require("StorySignalsIdentity").digest,hook=hookOnce,log=log,
                sweep=queueSweep,warn=warn
            })
        end)
        if ok then relay=mod else warn("net-load","Relay unavailable. Check StorySignalsRelay.lua") end
    end
    if relay then try(relay.bind) end
    bindSources()
    hookOnce("/Script/Engine.PlayerState:OnRep_PlayerName",noOverride,onPlayerName)
    hookOnce(SYSTEM.."OnNotificationStarted",onStart("start"),onPost)
    hookOnce(SYSTEM.."ShowNotification",onStart("show"),onPost)
    hookOnce("/Script/UWENotifications.UWENotificationComponent:ClientNotify",onStart("client"),onPost)
end
local function status()
    if sources then try(sources.refresh) end
    local num=0
    for _ in pairs(hooks) do num=num+1 end
    return "v0.2.3  hooks="..num.."  seen="..count.."  test="..(armed and "armed" or "off").."  distance="..(showDistance and "on" or "off").."  last="..lastEvent
end
local function command(name,run)
    local ok=pcall(RegisterConsoleCommandHandler,name,function(_,params,ar)
        local line=run(params or {})
        log(line)
        if ar then try(function()
            for part in line:gmatch("[^\r\n]+") do ar:Log(PREFIX..part) end
        end) end
        return true
    end)
    if not ok then warn("cmd-"..name,"Console command unavailable: "..name) end
end
command("ss_status",function() return status() end)
command("ss_net",function() return relay and relay.status() or "Relay unavailable." end)
command("ss_ping",function() return relay and relay.ping() or "Relay unavailable." end)
command("ss_players",function()
    local roster=helpers.GetAllPlayerStates() or {}
    local me
    for _,p in ipairs(roster) do
        if alive(p) and try(function() return p:GetTeamMemberViewModel().IsLocalPlayer end)==true then me=p;break end
    end
    if not me then
        local pc=try(helpers.GetPlayerController)
        if alive(pc) and pc:IsLocalPlayerController() then me=pc.PlayerState end
    end
    if not alive(me) then return "Local player not ready." end
    local lines={}
    for _,p in ipairs(roster) do
        if alive(p) then
            local self=addr(p)==addr(me)
            local m=not self and try(memberDistance,p,me)
            local name=cleanName(text(try(function() return p:GetPlayerName() end))) or "?"
            local c=try(function() return p:GetPlayerColor() end)
            local hex=try(function() return ("#%02X%02X%02X"):format(c.R,c.G,c.B) end)
            lines[#lines+1]=name.."  "..(hex or "?").."  "..(self and "self" or (m and m.." m" or "distance unknown"))
        end
    end
    return #lines>0 and table.concat(lines,"\n") or "Roster unavailable."
end)
command("ss_trace",function()
    if not sources then return "Source module unavailable." end
    if not config.diagnostics then return "Diagnostics disabled." end
    return sources.report()
end)
command("ss_test",function(params)
    local n=tonumber(params[1])
    if params[2] or (params[1] and (not n or n<1 or n>99999 or n%1~=0)) then
        return "Usage: ss_test [sample meters 1..99999]. Test state unchanged."
    end
    armed,sampleMeters=true,n and math.floor(n) or nil
    return "TEST armed: next DatabankUnlock only. Sample: "..withDistance("Dreamer",sampleMeters)..". ss_cancel disarms."
end)
command("ss_distance",function(params)
    local arg=params[1]
    if params[2] or (arg and arg~="on" and arg~="off") then return "Usage: ss_distance [on|off]" end
    if arg then showDistance=arg=="on" end
    return "Remote story distance: "..(showDistance and "on" or "off").." (this session)"
end)
command("ss_pda",function(args)
    if not detail then return "PDA bylines disabled. Check config and UE4SS.log." end
    return detail.mode(args[1])
end)
command("ss_cancel",function()
    armed,sampleMeters=false,nil
    if detail then detail.cancel() end
    return "Test disarmed."
end)
ExecuteInGameThread(function()
    bootstrap()
    log("Loaded "..status().." | ss_test, ss_cancel, ss_status, ss_distance, ss_pda, ss_trace, ss_ping, ss_net, ss_players")
end)
-- The notification BP may first be loaded after the game enters a world.
try(NotifyOnNewObject,"/Script/UWENotifications.UWENotificationViewModel",function()
    ExecuteInGameThread(function() bindWidgets(); queueSweep() end)
end)
ExecuteWithDelay(3500,function() ExecuteInGameThread(bootstrap) end)
