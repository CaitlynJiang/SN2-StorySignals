-- One endpoint in its own Lua VM. Tests/peers.py routes ONLY the explicit
-- events below. No gameplay objects or hook tables cross the VM boundary.
return function(t)
    local amHost=SS_SIM_SIDE=="host"
    local a,b=amHost and t.me or t.partner,amHost and t.partner or t.me
    a.name,b.name="Builder","Dreamer"
    a.PlayerId,b.PlayerId=401,402
    t.world.id=amHost and 301 or 302
    local helpers=require("UEHelpers")
    local state=t.valid({id=82,HasAuthority=function() return amHost end,
        GetFullName=function() return "GameState /Game/Test" end,
        IsA=function(_,cls) return cls=="/Script/Engine.GameStateBase" end})
    helpers.GetGameStateBase=function() return state end
    helpers.GetAllPlayerStates=function() return {a,b} end
    local entry="/Game/Data/DatabankEntry/DA_DataBankEntry_StayInside_QuartzChip"
    local goalPath=assert(require("StorySignalsGoals")[entry])
    local g=t.valid({id=240,GetFullName=function() return "UWEStoryGoal "..goalPath end,
        IsA=function(_,c) return c=="/Script/UWEStoryGoals.UWEStoryGoal" end})
    local function card(p)
        local v=t.vm(p,4,"audio")
        local asset=v.DataAsset:Get()
        function asset:GetFullName() return "UWEDatabankEntry "..entry..".DA_DataBankEntry_StayInside_QuartzChip" end
        asset.UnlockingRequirements=t.valid({RequiredStoryGoalRef=g,
            IsA=function(_,c) return c=="/Script/UWEStoryGoals.UWERequiredStoryGoalRule" end})
        return v
    end
    local function hook(k,...)
        local h=assert(t.calls[k],k)
        local args={}
        for i=1,select("#",...) do args[i]=t.param(select(i,...)) end
        h.before(table.unpack(args))
        if h.after then h.after(table.unpack(args)) end
    end
    local function trace()
        local ar={msg=""}
        function ar:Log(s) self.msg=self.msg.." "..s end
        t.cmds.ss_trace(nil,{},ar)
        return ar.msg
    end
    return function(evt,who)
        local ps=who=="host" and a or who=="client" and b or nil
        if evt=="pickup" then
            assert(amHost,"server-only event delivered to guest")
            local item=t.valid({["StoryGoal to unlock"]=g,GetWorld=function() return t.world end})
            local function actor(c)
                return t.valid({PlayerState=assert(ps),IsA=function(_,x) return x=="/Script/Engine."..c end})
            end
            hook("/Game/Blueprints/NarrativeBPs/BP_Nrtv_QuartzChip.BP_Nrtv_QuartzChip_C:InteractServer",
                item,actor("Controller"),actor("Pawn"))
        elseif evt=="bank" then
            hook("/Script/UWEDatabank.UWEDatabankWorldSubsystem:OnStoryGoalUnlocked",{},g,state)
        elseif evt=="payload" then
            hook("/Script/UWENotifications.UWENotificationComponent:ClientNotify",{},card(ps))
        elseif evt=="hud" then t.render(card(ps))
        elseif evt=="settle" then for _=1,4 do t.flush() end
        elseif evt=="result" then
            local report=trace()
            assert(report:find(amHost and "host/solo" or "client",1,true),report)
            return report:match("source=([^ ]+)"),report:match("who=([^ ]+)"),t.label.txt:ToString()
        else error(evt) end
    end
end
