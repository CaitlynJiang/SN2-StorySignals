-- Co-op attribution for build 142521. Only primitive snapshots survive a hook.
-- The receiving actor may be GameState or the reader. It is never a finder.
local M={}
local catalog=require("StorySignalsGoals")
local indexed={}
for _,goal in pairs(catalog) do indexed[goal]=true end
local ENGINE="/Script/Engine."
local GOALS="/Script/UWEStoryGoals."
local chip="/Game/Blueprints/NarrativeBPs/BP_Nrtv_QuartzChip.BP_Nrtv_QuartzChip_C"
local blackbox="/Game/Blueprints/NarrativeBPs/Scannables/GoldenPathLocations/Graveyard_BlackBoxSite/BP_Blackbox_Clickable_01a.BP_Blackbox_Clickable_01a_C"
local pickups={{chip,"StoryGoal to unlock","chip"},{blackbox,"StoryGoal","box"}}
local function now() return os.time() end
local function unwrap(x) return x:get() end
local function isa(o,name) return o:IsA(name) end
local function world(o) return o:GetWorld():GetAddress() end
local function displayKey(o) return o:GetFullName():match("^[^ ]+ (.+)$") end
local function owner(o) return o:GetOwner() end
local function member(o,field) return o[field] end
function M.new(api)
    local alive,try,addr=api.alive,api.try,api.addr
    local goals,notices,trace,seq={},{},"No story notification yet.",0
    local bound,observed,bindPending={},{},false
    local function reset()
        goals,notices,trace,seq={},{},"No story notification yet.",0
    end
    local function is(o,name) return alive(o) and try(isa,o,name)==true end
    local function ps(o)
        if is(o,ENGINE.."PlayerState") then return o end
        if is(o,ENGINE.."Controller") or is(o,ENGINE.."Pawn") then
            local p=try(member,o,"PlayerState")
            if is(p,ENGINE.."PlayerState") then return p end
        end
    end
    local function role(o)
        if not alive(o) then return "none" end
        if is(o,ENGINE.."GameStateBase") then return "world" end
        if is(o,ENGINE.."PlayerState") then return "state" end
        if is(o,ENGINE.."Controller") then return "controller" end
        if is(o,ENGINE.."Pawn") then return "pawn" end
        return "other"
    end
    local function token(p)
        if not is(p,ENGINE.."PlayerState") then return end
        local id=p.PlayerId
        local w=try(world,p)
        if w and type(id)=="number" and id>=0 then
            return tostring(w).."/"..tostring(addr(p)).."/"..tostring(id)
        end
    end
    local function live(which,me)
        if not which then return end
        if token(me)==which then return me end
        local w=try(world,me)
        if not w then return end
        for _,p in ipairs(try(api.helpers.GetAllPlayerStates) or {}) do
            if token(p)==which and try(world,p)==w then return p end
        end
    end
    local function goalKey(g)
        if not is(g,GOALS.."UWEStoryGoal") then return end
        local path=try(displayKey,g)
        if path and path:sub(1,1)=="/" then return path end
    end
    local function entryGoal(asset,path)
        if not alive(asset) then
            -- UE4SS may expose the soft asset path but no loaded entry.
            if catalog[path] then return catalog[path],"catalog" end
            return nil,"no-asset"
        end
        if not is(asset,"/Script/UWEDatabank.UWEDatabankEntry") then return nil,"wrong-asset" end
        local rule=asset.UnlockingRequirements
        -- A single operand wrapper is equivalent to its operand. Never choose
        -- one branch of an OR, a counter or a negated condition.
        for _=1,3 do
            if not (is(rule,GOALS.."UWEStoryGoalRuleAnd") or is(rule,GOALS.."UWEStoryGoalRuleOr")) then break end
            local list=rule.Rules
            if not list or #list~=1 then break end
            rule=list[1]
        end
        if not is(rule,GOALS.."UWERequiredStoryGoalRule") then
            return nil,alive(rule) and "compound" or "none"
        end
        local key=goalKey(rule.RequiredStoryGoalRef)
        return key,key and "exact" or "missing"
    end
    local function read(soft)
        if soft==nil then return nil,"nil" end
        local p=api.deref(soft)
        if alive(p) then return p,"object" end
        if is(soft,ENGINE.."PlayerState") then return soft,"direct" end
        local ok,path=pcall(function()
            local value=api.helpers.GetKismetSystemLibrary():Conv_SoftObjectReferenceToString(soft)
            if value==nil then return nil end
            if type(value)=="string" then return value end
            return value:ToString()
        end)
        if not ok or type(path)~="string" then return nil,"unreadable" end
        if path=="" or path=="None" then return nil,"empty" end
        -- Never load soft objects. Match the entire path against the live roster.
        for _,x in ipairs(try(api.helpers.GetAllPlayerStates) or {}) do
            if is(x,ENGINE.."PlayerState") and try(displayKey,x)==path then return x,"path" end
        end
        return nil,"unresolved"
    end
    -- Time only expires observations. It cannot select a person. Keys must match.
    local function row(t,k,create)
        if not k then return end
        local tm=now()
        local r=t[k]
        if r and (tm<r.at or tm-r.at>12) then t[k]=nil;r=nil end
        if create and not r then
            local n=0
            for id,v in pairs(t) do
                if tm<v.at or tm-v.at>12 then t[id]=nil else n=n+1 end
            end
            if n>=64 then return end
            r={at=tm}; t[k]=r
        end
        return r
    end
    local function offer(r,p,via)
        local id=token(p)
        if not r or not id then return end
        if r.actor and r.actor~=id then r.conflict=true end
        if not r.actor or via=="chip" or via=="box" then r.via=via end
        r.actor=id
    end
    local function note(msg)
        if api.config.diagnostics then api.log("probe "..msg) end
    end
    local function side()
        local gs=try(api.helpers.GetGameStateBase)
        if alive(gs) then
            local authority=try(function() return gs:HasAuthority() end)
            if authority==true then return "host/solo" end
            if authority==false then return "client" end
        end
        return "unknown"
    end
    local function keytag(key)
        return key and api.hash(key):sub(-7) or "-"
    end
    local function observedGoal(_,goal,receiver,stage)
        local key=goalKey(try(unwrap,goal))
        local r=row(goals,key,true)
        if not r then return end
        local a=try(unwrap,receiver)
        r[stage]=role(a)
        if stage=="bank" or stage=="pda" then r.unlocked=true end
        note(stage.." goal="..keytag(key).." target="..r[stage])
    end
    local function request(context,goal,actor,stage)
        local g=goalKey(try(unwrap,goal))
        local r=row(goals,g,true)
        if not r then return end
        local obj=try(unwrap,context)
        local o=actor and obj or try(owner,obj)
        local p=ps(o)
        r.request=stage
        -- Only an authority-side request can corroborate a world unlock.
        if p and try(function() return o:HasAuthority() end)==true then
            offer(r,p,"request")
        end
        note(stage.." goal="..keytag(g).." sender="..role(o))
    end
    local function interact(kind,field,event,ctx,ctrl,pawn)
        local item=try(unwrap,ctx)
        if not alive(item) then return end
        local g=goalKey(try(member,item,field))
        local r=row(goals,g,true)
        if not r then note(kind.." "..event.." goal=missing");return end
        local c,b=ps(try(unwrap,ctrl)),ps(try(unwrap,pawn))
        local a=c or b
        r.touch=kind.."/"..event
        if c and b and addr(c)~=addr(b) then r.conflict=true end
        if a and try(world,item) and try(world,item)==try(world,a) and event~="InteractClient" then
            offer(r,a,kind)
        end
        note(r.touch.." goal="..keytag(g).." controller="..(c and "yes" or "no").." pawn="..(b and "yes" or "no"))
        api.sweep()
    end
    local function notice(stage,data)
        local n=try(unwrap,data)
        if not n or tonumber(n.Type)~=4 then return end
        local asset=api.deref(n.DataAsset)
        local path=api.assetPath(n.DataAsset,asset)
        if not path or not api.story[path] then return end
        local r=row(notices,path,true)
        if not r then return end
        local p,reason=read(n.Instigator)
        r[stage]=reason
        if p then offer(r,p,"payload") end
        note(stage.." entry="..keytag(path).." inst="..reason)
    end
    local function protect(tag,fn,...)
        if not pcall(fn,...) then api.warn("source-"..tag,"Probe unavailable at "..tag) end
    end
    local function before(stage,param)
        protect(stage,notice,stage,param)
    end
    local function bindPickups()
        for _,spec in ipairs(pickups) do
            local path,field,kind=table.unpack(spec)
            for _,event in ipairs({"Interact","InteractServer","InteractClient"}) do
                local full=path..":"..event
                if not bound[full] then
                    bound[full]=api.hook(full,function(ctx,ctrl,pawn)
                        protect(kind,interact,kind,field,event,ctx,ctrl,pawn)
                    end)
                end
            end
        end
    end
    local function bind()
        bindPickups()
        for _,spec in ipairs(pickups) do
            local path=spec[1]
            if not observed[path] and type(NotifyOnNewObject)=="function" then
                observed[path]=pcall(NotifyOnNewObject,path,function()
                    if bindPending or bound[path..":InteractServer"] then return end
                    bindPending=true
                    ExecuteInGameThread(function() bindPending=false;bindPickups() end)
                end)
            end
        end
        for _,def in ipairs({
            {"/Script/UWEDatabank.UWEDatabankWorldSubsystem:OnStoryGoalUnlocked","bank"},
            {"/Script/Subnautica2.SN2DatabankViewModel:OnStoryGoalUnlocked","pda"},
            {GOALS.."UWEStoryGoalsWorldSubsystem:UnlockStoryGoal","init"}
        }) do
            local stage=def[2]
            api.hook(def[1],function(ctx,g,receiver)
                protect(stage,observedGoal,ctx,g,receiver,stage)
            end,function() if stage=="bank" or stage=="pda" then api.sweep() end end)
        end
        for _,def in ipairs({
            {GOALS.."UWEStoryGoalCommandComponent:UnlockWorldStoryGoal","world-rpc",false},
            {"/Script/Subnautica2.SN2BaseCharacter:UnlockStoryGoalOnServer","pawn-rpc",true},
            {"/Script/Subnautica2.SN2GameStateCommandComponent:ServerUnlockStoryGoal","game-rpc",false}
        }) do
            local stage,actor=def[2],def[3]
            api.hook(def[1],function(ctx,g) protect(stage,request,ctx,g,actor,stage) end)
        end
        if type(RegisterLoadMapPreHook)=="function" then
            pcall(RegisterLoadMapPreHook,function() reset() end)
        end
    end
    local function resolve(vm,state,path,asset,me)
        local direct,why=read(vm.Instigator)
        local goal,rule=entryGoal(asset,path)
        local g,n=row(goals,goal),row(notices,path)
        local source,code
        local function finish(p,status)
            if api.config.diagnostics then
                local report=("#%d %s entry=%s vm=%s payload=%s/%s/%s"):format(state.id,side(),keytag(path),why,
                    n and n.client or "-",n and n.show or "-",n and n.start or "-")
                local flow=("goal=%s rule=%s bank=%s pda=%s"):format(keytag(goal),rule,
                    g and g.bank or "-",g and g.pda or "-")
                local who=p and (addr(p)==addr(me) and "self" or "peer") or "-"
                local route=("interaction=%s request=%s source=%s who=%s"):format(g and g.touch or "-",g and g.request or "-",status,who)
                local msg=report.."\n"..flow.."\n"..route
                if state.id>=seq then trace,seq=msg,state.id end
                if state.sourceReport~=msg then
                    state.sourceReport=msg
                    note((msg:gsub("\n"," ")))
                end
            end
            return p,status
        end
        if api.relay then
            local ok,p,origin=pcall(api.relay.resolve,path,state,me)
            if ok and origin then
                if p and direct and addr(p)~=addr(direct) then return finish(nil,"source-conflict") end
                return finish(p,origin)
            end
        end
        if direct then
            if not is(direct,ENGINE.."PlayerState") then return finish(nil,"not-player") end
            if try(world,direct)~=try(world,me) then return finish(nil,"world-changed") end
            return finish(direct,"vm")
        end
        if why=="unresolved" then return finish(nil,"unresolved-reference") end
        if (g and g.conflict) or (n and n.conflict) or (g and n and g.actor and n.actor and g.actor~=n.actor) then
            return finish(nil,"source-conflict")
        end
        if n and n.actor and (not n.used or n.used==state.id) then source,code=n.actor,"payload"
        elseif g and g.actor and g.unlocked and (not g.used or g.used==state.id) then source,code=g.actor,g.via end
        if not source then return finish(nil,"no-instigator") end
        local player=live(source,me)
        if not player then return finish(nil,"sender-unavailable") end
        -- Require an unambiguous match after the current synchronous callbacks.
        if state.checkedSource~=source then
            state.checkedSource=source
            state.sourceDeferred=false
            api.sweep()
            return finish(nil,"checking-"..code)
        end
        if not state.sourceDeferred then
            return finish(nil,"checking-"..code)
        end
        if n then n.used=state.id end
        if g then g.used=state.id end
        return finish(player,code)
    end
    -- Manual readiness check. Only walk loaded objects when asked.
    local function inventory()
        local actors,matches=0,0
        for _,spec in ipairs(pickups) do
            for _,item in ipairs(try(FindAllOf,spec[1]:match("%.([^%.]+)$")) or {}) do
                if alive(item) and not item:GetFullName():find("Default__",1,true) then
                    local key=goalKey(try(member,item,spec[2]))
                    if key then
                        actors=actors+1
                        if indexed[key] then matches=matches+1 end
                    end
                end
            end
        end
        return ("loaded=%d linked=%d"):format(actors,matches)
    end
    local function report()
        bindPickups()
        local function state(path) return bound[path..":InteractServer"] and "yes" or "no" end
        return "chip="..state(chip).." box="..state(blackbox).." "..(try(inventory) or "linked=?").."\n"..trace
    end
    return {bind=bind,refresh=bindPickups,before=before,resolve=resolve,report=report,reset=reset}
end
return M
