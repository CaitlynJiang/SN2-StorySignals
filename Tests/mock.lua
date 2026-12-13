-- Run under Lua 5.4 outside the game, from the packaged directory.
-- This exercises our callback wiring with test doubles, NOT UE4SS or the game.
package.path = "StorySignals/Scripts/?.lua;" .. package.path
local calls,cmds,notifies,timers={}, {}, {}, {}
local pretravel
function RegisterLoadMapPreHook(f) pretravel=f end
local allowBP=false
local function valid(x)
    x.IsValid=function(self) return not self.dead end
    x.GetAddress=function(self) return self.id end
    return x
end
local function ref(obj) return {Get=function() return obj end} end
local function param(x) return {get=function() return x end} end
function StaticFindObject(p)
    if not allowBP and p:find("/Game/",1,true) then return nil end
    return valid({})
end
function RegisterHook(p,b,a)
    assert(not calls[p], "hook registered twice")
    calls[p]={before=b,after=a}
    return 3,4
end
function ExecuteWithDelay(_,f) table.insert(timers,f) end
function ExecuteInGameThread(f) f() end
function NotifyOnNewObject(p,f) notifies[p]=f end
function RegisterConsoleCommandHandler(k,f) cmds[k]=f end
function FText(s) return {ToString=function() return s end} end
local sys={}
function sys:Conv_SoftObjectReferenceToObject(x) return x and x.kismet end
function sys:Conv_SoftObjectReferenceToString(x) return FText(x and x.path or "") end
package.preload.UEHelpers=function() return {
    GetKismetSystemLibrary=function() return sys end,
    GetGameStateBase=function() return nil end
} end
local world=valid({id=81})
local reads=0
local function ps(i,n,color)
    local p=valid({id=i,PlayerId=i,name=n,PlayerColor=color})
    function p:GetWorld() return world end
    function p:GetTeamMemberViewModel() reads=reads+1;return self.member end
    function p:GetPlayerName() return FText(self.name) end
    function p:GetPlayerColor() return self.PlayerColor end
    function p:IsA(t) return t=="/Script/Engine.PlayerState" or t=="/Script/Subnautica2.SN2PlayerState" end
    return p
end
local me=ps(12,"local",{R=245,G=130,B=40,A=255})
local pc=valid({PlayerState=me,IsLocalPlayerController=function() return true end})
local partner=ps(15,'test-other',{R=75,G=242,B=188,A=255})
local label=valid({id=17,ColorAndOpacity={ColorUseRule=0,SpecifiedColor={R=1,G=1,B=1,A=1}},txt=FText(""),vis=1})
function label:SetColorAndOpacity(x)
    if self.throw then self.throw=false;error("simulated binding error") end
    self.ColorAndOpacity=x
end
function label:GetText() return self.txt end
function label:SetText(t) self.txt=t end
function label:GetVisibility() return self.vis end
function label:SetVisibility(v) self.vis=v end
local w=valid({id=16,Instigator=label,RenderTransform={Translation={X=7,Y=20},Scale={X=1.2,Y=1.1}}})
w.RenderTransformPivot={X=0.5,Y=0.5}
function w:SetRenderTransformPivot(p) error('do not change the native pivot') end
function w:GetOwningPlayer() return pc end
function w:GetParent() return pc end
function w:IsVisible() return true end
function w:SetRenderScale(s) error('do not scale the HUD') end
function w:SetRenderTranslation(s) self.RenderTransform.Translation=s end
function FindAllOf(n) assert(n=='WBP_Notification_C'); return {w} end
local function flush()
    local work=timers;timers={}
    for _,f in ipairs(work) do f() end
end
local id=60
local function vm(player,kind,cat)
    id=id+1
    local a=valid({Dialogue=cat=='audio' and valid({}) or nil})
    function a:GetFullName()
        if cat=="audio" then return "UWEDatabankEntry /Game/Data/DatabankEntry/DA_Audiolog_Exodus1_DatabankEntry.DA_Audiolog_Exodus1_DatabankEntry" end
        return "UWEDatabankEntry /Game/Data/DatabankEntry/DA_AcidRaion_DatabankEntry.DA_AcidRaion_DatabankEntry"
    end
    if cat=="voiced-flora" then a.Dialogue=valid({}) end
    function a:IsA(t) return t=="/Script/UWEDatabank.UWEDatabankEntry" end
    local v=valid({id=id,Type=kind,Instigator=ref(player),DataAsset=ref(a)})
    if cat=='catalog' then v.DataAsset={path='/Game/Data/DatabankEntry/DA_Sophie1_IfYoureMe.DA_Sophie1_IfYoureMe'} end
    return v
end
local wp='/Game/Blueprints/UI/HUD/Notifications/WBP_Notification.WBP_Notification_C:'
local native='/Script/UWENotifications.UWENotificationSystemViewModel:OnNotificationStarted'
local function event(e,v)
    local h=assert(calls[wp..e]);assert(h.before(param(w),param(v))==nil)
end
local function render(v)
    w.ViewModel=v
    event('SetViewModel',v)
end
local function unmodified()
    assert(w.RenderTransformPivot.X==0.5)
    assert(w.RenderTransform.Translation.X==7 and w.RenderTransform.Translation.Y==20 and w.RenderTransform.Scale.X==1.2)
    assert(label.vis==1 and label.txt:ToString()=='' and label.ColorAndOpacity.SpecifiedColor.R==1)
end
local function styled(name)
    assert(w.RenderTransformPivot.X==0.5)
    assert(label.txt:ToString()==name)
    assert(label.vis==4)
    assert(w.RenderTransform.Translation.X==39 and w.RenderTransform.Translation.Y==20)
    assert(w.RenderTransform.Scale.X==1.2 and w.RenderTransform.Scale.Y==1.1)
end
local function clear()
    local shown=label.txt:ToString()
    event('OnExpired')
    styled(shown)
    render(vm(me,4,'audio'))
    unmodified()
end
dofile('StorySignals/Scripts/main.lua')
assert(calls[native] and not calls[wp..'SetViewModel'])
allowBP=true
assert(calls[native].before()==nil)
assert(calls[native].after()==nil)
if rawget(_G,"SS_SIM_SIDE") then
    return dofile("Tests/peer.lua")({
        calls=calls,cmds=cmds,valid=valid,param=param,me=me,partner=partner,
        vm=vm,render=render,flush=flush,world=world,label=label,event=event
    })
end
w.ViewModel=vm(partner,4,'audio');flush();styled("test-other")
assert(label.ColorAndOpacity.SpecifiedColor.G>label.ColorAndOpacity.SpecifiedColor.R)
event('UpdatePlayerState')
styled("test-other");clear()
render(vm(partner,4,'catalog'));styled("test-other")
render(vm(me,4,'audio'));unmodified()
render(vm(nil,4,'audio'));unmodified()
render(vm(partner,4,'flora'));unmodified()
render(vm(partner,4,'voiced-flora'));unmodified()
local missing=vm(partner,4,'audio');missing.DataAsset=nil;render(missing);unmodified()
for _,k in ipairs({0,1,2,3,5,6,7,8,9,10}) do render(vm(partner,k,'audio'));unmodified() end
local v=vm(partner,4,'audio');v.Instigator={kismet=partner}
render(v);styled("test-other");clear()
pc.dead=true;render(vm(partner,4,'audio'));unmodified();pc.dead=false
partner.PlayerColor={R=4,G=5,B=4,A=255};render(vm(partner,4,'audio'));styled('test-other')
assert(label.ColorAndOpacity.SpecifiedColor.R>0.36);clear()
partner.PlayerColor={R=0,G=0,B=0,A=0};render(vm(partner,4,'audio'));styled('test-other')
assert(label.ColorAndOpacity.SpecifiedColor.B==1);clear()
label.throw=true;render(vm(partner,4,'audio'));unmodified()
assert(cmds.ss_test());render(vm(me,3));unmodified()
render(vm(me,4,'flora'));styled('Dreamer');event('UpdatePlayerState');styled('Dreamer');clear()
render(vm(me,4,'audio'));unmodified()
cmds.ss_test();cmds.ss_cancel();render(vm(me,4,'audio'));unmodified()
local o=vm(nil,4,'audio');render(o);unmodified();o.Instigator=ref(partner);event('UpdatePlayerState');styled('test-other');clear()
-- Incomplete replication must leave the native card alone. A BP update or
-- name replication alone can complete attribution, without a distance re-read.
local function nameReplicated()
    calls["/Script/Engine.PlayerState:OnRep_PlayerName"].after()
    flush()
end
for _,empty in ipairs({"", "   ", "??", "{Instigator}"}) do
    partner.name=empty
    render(vm(partner,4,"audio"));unmodified()
    partner.name="test-other"
    if empty=="" then event("UpdatePlayerState") else nameReplicated() end
    styled("test-other");clear()
end
partner.name=""
render(vm(partner,4,"audio"));unmodified()
event("OnExpired");partner.name="test-other";nameReplicated();unmodified()
partner.name=""
render(vm(partner,4,"audio"))
calls["/Script/Engine.PlayerState:OnRep_PlayerName"].after()
partner.name="test-other"
render(vm(me,4,"audio"));flush();unmodified()
print("PASS HUD | late names, update and replication callbacks, expired and reused cards")
-- A single toast expires with no successor. Simulate the cooked template,
-- transient player loss and delayed updates while the BP can still draw.
label.txt=FText("{Instigator}");label.vis=4
cmds.ss_test()
local single=vm(nil,4,"audio")
render(single);styled("Dreamer")
event("OnExpired");styled("Dreamer")
cmds.ss_test(nil,{"128"})
event("UpdatePlayerState");calls[native].after();flush()
event("OnExpired");styled("Dreamer")
render(vm(me,4,"audio"));styled("Dreamer · 128 m")
event("OnExpired");styled("Dreamer · 128 m")
render(vm(me,4,"audio"));assert(label.txt:ToString()=="" and label.vis==4)
label.vis=1;unmodified()
-- Two widgets may be visible together while the first one is leaving.
local secondLabel=valid({id=917,txt=FText(""),vis=1,ColorAndOpacity=label.ColorAndOpacity})
setmetatable(secondLabel,{__index=label})
local second=valid({id=916,Instigator=secondLabel,ViewModel=vm(me,4,'audio'),
    RenderTransform={Translation={X=7,Y=20},Scale={X=1.2,Y=1.1}}})
setmetatable(second,{__index=w})
local normalList=FindAllOf
function FindAllOf(_) return {second,w} end
cmds.ss_test();render(vm(nil,4,'audio'));event("OnExpired")
calls[wp.."SetViewModel"].before(param(second),param(second.ViewModel))
calls[native].after();flush()
assert(secondLabel.vis==1 and secondLabel.txt:ToString()=="" and second.RenderTransform.Translation.X==7)
styled("Dreamer")
FindAllOf=normalList
render(vm(me,4,'audio'));unmodified()
-- A fresh name bound by the game must survive reuse.
render(vm(partner,4,'audio'));styled("test-other")
event("OnExpired");label.txt=FText("new vanilla name");render(vm(me,2))
assert(label.txt:ToString()=="new vanilla name" and label.vis==4)
label.txt=FText("");label.vis=1;unmodified()
assert(reads>0)
reads=0
-- Wrap a synthetic distance for one test only. Invalid requests never arm a test.
cmds.ss_test(nil,{"-7"});render(vm(me,4,"audio"));unmodified()
cmds.ss_test(nil,{"123"});cmds.ss_cancel();render(vm(me,4,"audio"));unmodified()
cmds.ss_test();render(vm(me,4,"audio"));styled("Dreamer");clear()
-- Real mode uses a single reading, gated on both identity and world.
local member=valid({World=world,PlayerId=partner.PlayerId,DistanceMeters=127.8,IsLocalPlayer=false})
partner.member=member
local report={}
function report:Log(s) self.value=s end
cmds.ss_status(nil,{},report)
assert(report.value:find("distance=on",1,true))
render(vm(me,4,"audio"));unmodified()
render(vm(nil,4,"audio"));unmodified()
render(vm(partner,4,"flora"));unmodified()
assert(reads==0)
local actual=vm(partner,4,'audio');render(actual);styled('test-other · 128 m')
member.DistanceMeters=201;actual.Instigator=ref(nil)
event('UpdatePlayerState');calls[native].after();flush()
styled('test-other · 128 m');assert(reads==1);clear()
local function noDistance()
    render(vm(partner,4,'audio'));styled("test-other");clear()
end
member.PlayerId=99;noDistance();member.PlayerId=partner.PlayerId
member.IsLocalPlayer=true;noDistance();member.IsLocalPlayer=false
member.World=valid({id=82});noDistance();member.World=world
for _,d in ipairs({0,-20,0/0,math.huge,"no data"}) do member.DistanceMeters=d;noDistance() end
member.DistanceMeters=200;member.dead=true;noDistance();member.dead=false
partner.member=nil;noDistance();partner.member=member
cmds.ss_distance(nil,{"off"});local n=reads;noDistance();assert(reads==n)
-- Approximate the two independent brushes read from the cooked widget tree.
local function cyan(a)
    return {SpecifiedColor={R=0.287441,G=0.863157,B=0.982251,A=a},ColorUseRule=0}
end
local gradient=valid({id=900,Brush={TintColor=cyan(1)},RenderOpacity=0.95})
function gradient:SetBrushTintColor(c) self.Brush.TintColor=c end
local rim={Color=cyan(0.5),Width=2}
local box=valid({id=901,Brush={OutlineSettings=rim,TintColor=cyan(0.3)},repaints=0})
function box:InvalidateLayoutAndVolatility() self.repaints=self.repaints+1 end
w.OutlineGradient=gradient;w.Container=box
local function checkFrame()
    local tint=label.ColorAndOpacity.SpecifiedColor
    for _,ch in ipairs({"R","G","B"}) do
        assert(gradient.Brush.TintColor.SpecifiedColor[ch]==tint[ch])
        assert(rim.Color.SpecifiedColor[ch]==tint[ch])
    end
    assert(rim.Width==3 and rim.Color.SpecifiedColor.A==0.90)
    assert(gradient.Brush.TintColor.SpecifiedColor.A==1 and gradient.RenderOpacity==0.95)
    assert(box.Brush.TintColor.SpecifiedColor.A==0.3)
end
local function originalFrame()
    assert(rim.Width==2 and rim.Color.SpecifiedColor.A==0.5)
    assert(gradient.Brush.TintColor.SpecifiedColor.R==0.287441)
    assert(rim.Color.SpecifiedColor.R==0.287441)
end
cmds.ss_test(nil,{"128"});render(vm(nil,4,"audio"));styled("Dreamer · 128 m");checkFrame()
assert(cmds.ss_status())
event("UpdatePlayerState");event("OnExpired");calls[native].after();flush()
checkFrame();assert(box.repaints==1)
render(vm(me,4,"audio"));unmodified();originalFrame();assert(box.repaints==2)
partner.PlayerColor={R=60,G=235,B=115,A=255}
render(vm(partner,4,"audio"));styled("test-other");checkFrame()
render(vm(partner,3,"audio"));unmodified();originalFrame()
-- Missing layers, failed setters and external edits must not break attribution.
w.Container=nil;render(vm(partner,4,"audio"));styled("test-other")
assert(gradient.Brush.TintColor.SpecifiedColor.G==label.ColorAndOpacity.SpecifiedColor.G)
clear();originalFrame();w.Container=box
local setter=gradient.SetBrushTintColor
gradient.SetBrushTintColor=function() error("unavailable") end
render(vm(partner,4,"audio"));styled("test-other");assert(rim.Width==3)
clear();originalFrame();gradient.SetBrushTintColor=setter
local cfg=require("StorySignalsConfig")
cfg.colorFrame=false;render(vm(partner,4,"audio"));styled("test-other");originalFrame()
clear();cfg.colorFrame=true
render(vm(partner,4,"audio"));checkFrame();event("OnExpired")
gradient.Brush.TintColor=cyan(0.2);rim.Width=5
render(vm(me,4,"audio"));unmodified()
assert(gradient.Brush.TintColor.SpecifiedColor.A==0.2 and rim.Width==5)
assert(cmds.ss_status())
dofile('Tests/source.lua')({
    calls=calls,cmds=cmds,valid=valid,ref=ref,param=param,pc=pc,ps=ps,me=me,partner=partner,
    vm=vm,render=render,flush=flush,event=event,unmodified=unmodified,styled=styled,clear=clear,
    travel=pretravel,world=world,w=w
})
dofile('Tests/history.lua')
local run=dofile('Tests/detail.lua')
run({calls=calls,cmds=cmds,valid=valid,ref=ref,param=param,pc=pc,ps=ps,me=me,partner=partner,
    vm=vm,render=render,flush=flush,event=event,unmodified=unmodified,wp=wp})
print("PASS | 11 types, native scale, fade alone, queued reuse, late callbacks, placeholder, identity, color, rollback, one-shot preview, distance, two frame layers, partial fallback and restore")
