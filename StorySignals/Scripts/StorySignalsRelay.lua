-- One-way, session-only, fixed-format client messages. No commands or names.
local M={}
local RPC="/Script/Engine.PlayerController:ClientMessage"
local PREFIX="SS23|"
local function world(a) return a:GetWorld():GetAddress() end
local function localPC(pc) return pc:IsLocalPlayerController() end
local function playerID(ps) return ps.PlayerId end
local function validId(id)
    return type(id)=="number" and id>=0 and id<=2147483647 and id%1==0
end
function M.new(api)
    local alive,try,addr=api.alive,api.try,api.addr
    local keys={}
    for path in pairs(api.story) do
        local key=api.hash(path)
        assert(not keys[key],"ambiguous entry key")
        keys[key]=path
    end
    local bound=false
    local stamp,epoch,pending,sent,tx,rx,lastPing,seq,lastError
    local function reset()
        epoch=(epoch or 0)+1
        stamp,pending,sent,tx,rx,lastPing,seq,lastError=nil,{},{},0,0,"none",0,"none"
    end
    reset()
    local function context()
        local gs=try(api.helpers.GetGameStateBase)
        if not alive(gs) then return end
        local host=try(function() return gs:HasAuthority() end)
        local w=try(world,gs)
        if host==nil or not w or w==0 then return end
        local id=tostring(w).."/"..tostring(addr(gs)).."/"..tostring(host)
        if id~=stamp then reset();stamp=id end
        return host,w
    end
    local function players() return try(api.helpers.GetAllPlayerStates) or {} end
    local function find(id,w)
        local one
        for _,p in ipairs(players()) do
            if alive(p) and try(world,p)==w and try(playerID,p)==id then
                if one and addr(one)~=addr(p) then return end
                one=p
            end
        end
        return one
    end
    local function send(msg,w)
        local seen,n,err={},0,0
        local function visit(pc)
            if not alive(pc) or try(world,pc)~=w or try(localPC,pc)~=false then return end
            local k=addr(pc)
            if seen[k] then return end
            local p=pc.PlayerState
            if not alive(p) or not validId(p.PlayerId) then return end
            local current=find(p.PlayerId,w)
            if not current or addr(current)~=addr(p) then return end
            seen[k]=true
            local ok=pcall(function() pc:ClientMessage(msg,FName("Event"),0.0) end)
            if ok then n=n+1 else err=err+1 end
        end
        for _,p in ipairs(players()) do
            if alive(p) then try(function() visit(p:GetOwner()) end) end
        end
        for _,cls in ipairs({"BP_SN2PlayerController_C","PlayerController"}) do
            for _,pc in ipairs(try(FindAllOf,cls) or {}) do try(visit,pc) end
        end
        tx=tx+n
        lastError=err>0 and "call-failed" or (n==0 and "no-peer" or "none")
        return n
    end
    local function ping()
        local host,w=context()
        if host~=true then return "Host only. Joiners use ss_net." end
        seq=seq+1
        local n=send(PREFIX.."P|"..seq,w)
        return ("ping=%d attempted=%d error=%s | check ss_net on guest"):format(seq,n,lastError)
    end
    local function publish(path,p,me)
        local host,w=context()
        if not host or not api.story[path] or try(world,me)~=w or try(world,p)~=w then return end
        local id=p.PlayerId
        if not validId(id) then return end
        local current=find(id,w)
        if not current or addr(current)~=addr(p) then return end
        local t=os.time()
        if sent[path] and t-sent[path]<30 then return end
        local key=api.hash(path)
        local n=send(PREFIX.."D|"..key.."|"..string.format("%d",id),w)
        if n>0 then sent[path]=t end
        api.log("relay entry="..key:sub(-7).." attempted="..n.." error="..lastError)
    end
    local function receive(ctx,param)
        local msg=api.text(param:get())
        if type(msg)~="string" or #msg>40 or msg:sub(1,#PREFIX)~=PREFIX then return end
        local host,w=context()
        local pc=ctx:get()
        if host~=false or not alive(pc) or try(localPC,pc)~=true or try(world,pc)~=w then return end
        local pingNo=msg:match("^SS23|P|(%d+)$")
        if pingNo and #pingNo<=9 then
            lastPing=pingNo;rx=rx+1;api.log("Received host ping="..lastPing)
            return
        end
        local key,raw=msg:match("^SS23|D|(%x+)|(%d+)$")
        if not key or #key~=16 or not keys[key] or #raw>10 then return end
        local id=tonumber(raw)
        if not validId(id) then return end
        local path=keys[key]
        local t=os.time()
        local old=pending[path]
        if old and t>=old.t and t-old.t<=30 then
            if old.id~=id then old.conflict=true;lastError="conflict" end
            return
        end
        local p=find(id,w)
        pending[path]={id=id,t=t,player=p and addr(p)}
        rx=rx+1
        api.log("received entry="..key:sub(-7).." roster="..(p and "ready" or "pending"))
        api.sweep()
        if not p then
            local tag=epoch
            for _,delay in ipairs({350,1100,2400}) do
                ExecuteWithDelay(delay,function()
                    ExecuteInGameThread(function() if tag==epoch then api.sweep() end end)
                end)
            end
        end
    end
    local function resolve(path,state,me)
        local host,w=context()
        if host~=false or try(world,me)~=w then return end
        local r=pending[path]
        if not r or (r.used and r.used~=state.id) then return end
        local age=os.time()-r.t
        if age<0 or age>30 then pending[path]=nil;return end
        if r.conflict then return nil,"relay-conflict" end
        local p=find(r.id,w)
        if not p or (r.player and r.player~=addr(p)) then return nil,"relay-waiting" end
        r.used=state.id;r.player=addr(p)
        return p,"relay"
    end
    local function bind()
        if bound then return end
        bound=api.hook(RPC,function(ctx,param)
            if not pcall(receive,ctx,param) then api.warn("net-recv","ClientMessage reader unavailable") end
        end)
        if bound and type(RegisterLoadMapPreHook)=="function" then
            pcall(RegisterLoadMapPreHook,function() reset() end)
        end
    end
    local function status()
        local host=context()
        return ("role=%s hook=%s attempted=%d received=%d ping=%s error=%s"):format(
            host==nil and "unknown" or (host and "host/solo" or "client"),bound and "yes" or "no",tx,rx,lastPing,lastError)
    end
    return {bind=bind,publish=publish,resolve=resolve,ping=ping,status=status}
end
return M
