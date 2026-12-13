-- Replay the notification/interaction ordering using the same hooks as main.lua.
return function(t)
    local helpers=require("UEHelpers")
    local savedRoster,oldList=helpers.GetAllPlayerStates,FindAllOf
    local savedTime,tm=os.time,200
    os.time=function() return tm end
    local roster={t.me,t.partner}
    helpers.GetAllPlayerStates=function() return roster end
    local function obj(id,cls,path,props)
        local o=t.valid(props or {})
        o.id=id
        function o:IsA(c) return c==cls end
        function o:GetFullName() return cls.." "..path end
        function o:GetWorld() return t.world end
        return o
    end
    local function ctrl(p)
        local c=obj(30+p.id,"/Script/Engine.Controller","pc",{PlayerState=p})
        function c:HasAuthority() return true end
        return c
    end
    local function goal(i)
        local path=i==1 and require("StorySignalsGoals")["/Game/Data/DatabankEntry/DA_DataBankEntry_StayInside_QuartzChip"] or ("/Game/Goals/Goal_"..i..".Goal_"..i)
        return obj(40+i,"/Script/UWEStoryGoals.UWEStoryGoal",path)
    end
    local ga,gb=goal(1),goal(2)
    local chip="/Game/Blueprints/NarrativeBPs/BP_Nrtv_QuartzChip.BP_Nrtv_QuartzChip_C"
    local box="/Game/Blueprints/NarrativeBPs/Scannables/GoldenPathLocations/Graveyard_BlackBoxSite/BP_Blackbox_Clickable_01a.BP_Blackbox_Clickable_01a_C"
    local function item(g,which)
        return obj(100+g.id,which or chip,"/Game/Test.Level:Item",{["StoryGoal to unlock"]=g,StoryGoal=g})
    end
    local function card(g,player)
        local v=t.vm(player,4,"audio")
        local a=v.DataAsset:Get()
        a.UnlockingRequirements=obj(32,"/Script/UWEStoryGoals.UWERequiredStoryGoalRule","required",{RequiredStoryGoalRef=g})
        return v
    end
    local function feed(key,...)
        local h=assert(t.calls[key],key)
        local args={}
        for i=1,select("#",...) do args[i]=t.param(select(i,...)) end
        assert(h.before(table.unpack(args))==nil)
        if h.after then assert(h.after(table.unpack(args))==nil) end
    end
    local function pickup(g,p,other,which)
        feed((which or chip)..":InteractServer",item(g,which),ctrl(p),ctrl(other or p))
    end
    local function bank(g,actor)
        feed("/Script/UWEDatabank.UWEDatabankWorldSubsystem:OnStoryGoalUnlocked",{},g,actor or t.me)
    end
    local function step() for _=1,4 do t.flush() end end
    local function reset()
        step();t.travel()
        t.render(t.vm(t.me,0));t.unmodified()
        step()
    end
    local function status(key)
        local ar={s=""}
        function ar:Log(msg) self.s=self.s..msg end
        t.cmds[key or "ss_trace"](nil,{},ar)
        assert(not ar.s:find("test-other",1,true))
        return ar.s
    end
    local function check(code)
        local report=status()
        assert(report:find("source="..code,1,true),report)
    end
    reset()
    local v=card(ga)
    local x=v.DataAsset:Get()
    function FindAllOf(n)
        if n=="UWEDatabankEntry" then return {x} end
        if n=="BP_Nrtv_QuartzChip_C" then return {item(ga),item(gb)} end
        if n=="BP_Blackbox_Clickable_01a_C" then return {} end
        return oldList(n)
    end
    assert(status():find("loaded=2 linked=1",1,true),status())
    FindAllOf=oldList
    -- Host sees HUD first. World goal and BP post-hook follow later.
    t.render(v);t.unmodified();bank(ga);pickup(ga,t.partner);step()
    t.styled("test-other");check("chip");assert(status("ss_status"):find("remote/chip",1,true))
    t.clear();t.render(card(ga));step();t.unmodified()
    -- Two different players and goals in reverse order, including self.
    reset();pickup(ga,t.partner);pickup(gb,t.me);bank(gb);bank(ga)
    t.render(card(gb));step();t.unmodified()
    t.render(card(ga));step();t.styled("test-other");check("chip")
    reset();pickup(gb,t.partner,nil,box);bank(gb);t.render(card(gb));step()
    t.styled("test-other");check("box")
    reset();pickup(ga,t.partner);bank(ga);v=card(ga)
    v.DataAsset={path="/Game/Data/DatabankEntry/DA_DataBankEntry_StayInside_QuartzChip.DA_DataBankEntry_StayInside_QuartzChip"}
    t.render(v);step();t.styled("test-other");check("chip")
    assert(status():find("rule=catalog",1,true))
    -- A receiver, a wrong goal, an unconfirmed interaction, and a complex rule
    -- cannot identify a finder by themselves.
    reset();bank(ga,t.partner);t.render(card(ga));step();t.unmodified();check("no-instigator")
    reset();pickup(gb,t.partner);bank(gb);t.render(card(ga));step();t.unmodified()
    reset();pickup(ga,t.partner);t.render(card(ga));step();t.unmodified()
    reset();pickup(ga,t.partner);bank(ga);v=card(ga)
    v.DataAsset:Get().UnlockingRequirements=obj(60,"/Script/UWEStoryGoals.UWEStoryGoalRuleOr","either",{Rules={ga,gb}})
    t.render(v);step();t.unmodified()
    -- Different controller and pawn, and competing interactors on the same item.
    reset();pickup(ga,t.partner,t.me);bank(ga);t.render(card(ga));step();t.unmodified();check("source-conflict")
    reset();pickup(ga,t.partner);bank(ga);t.render(card(ga));pickup(ga,t.me);step();t.unmodified();check("source-conflict")
    reset();pickup(ga,t.partner);bank(ga);roster={t.me};t.render(card(ga));step();t.unmodified();check("sender-unavailable")
    roster={t.me,t.partner}
    reset();pickup(ga,t.partner);bank(ga);tm=tm+14;t.render(card(ga));step();t.unmodified()
    reset();pickup(ga,t.partner);bank(ga);t.travel();t.render(card(ga));step();t.unmodified()
    -- Raw data with an author, stripped view model, late direct overrides.
    local client="/Script/UWENotifications.UWENotificationComponent:ClientNotify"
    reset();feed(client,{},card(ga,t.partner));t.render(card(ga));step();t.styled("test-other");check("payload")
    reset();feed(client,{},card(ga,t.partner));t.render(card(ga,t.me));step();t.unmodified();check("vm")
    reset();feed(client,{},card(ga,t.partner));t.render(card(ga));t.event("OnExpired");step();t.unmodified()
    reset();v=card(ga);v.Instigator={path="/Game/L.L:PersistentLevel.TestState_124"}
    function t.partner:GetFullName() return "PlayerState /Game/L.L:PersistentLevel.TestState_124" end
    t.render(v);step();t.styled("test-other");check("vm")
    reset();v=card(ga);v.Instigator={path="/Game/L.L:PersistentLevel.TestState_12"}
    pickup(ga,t.partner);bank(ga);t.render(v);step();t.unmodified();check("unresolved-reference")
    -- The command-component owner is only eligible together with the exact unlock.
    local rpc="/Script/UWEStoryGoals.UWEStoryGoalCommandComponent:UnlockWorldStoryGoal"
    local component={GetOwner=function() return ctrl(t.partner) end}
    reset();feed(rpc,component,ga);t.render(card(ga));step();t.unmodified()
    bank(ga);step();t.styled("test-other");check("request")
    reset();t.cmds.ss_test();t.render(card(ga));step();t.styled("Dreamer")
    assert(status():find("No story notification yet",1,true))
    reset();os.time=savedTime;helpers.GetAllPlayerStates=savedRoster
    print("PASS co-op | matched goals, late interaction, reordering, conflict, departure, expiry, payload, RPC, full path, inventory, preview")
end
