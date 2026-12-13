-- Local, append-only attribution cache. No game save, network or account writes.
-- One row per (host save, exact entry package). The file contains display names.
local M={}
local src=debug and debug.getinfo and debug.getinfo(1,"S").source or ""
local dir=src:match("^@(.+[/\\])StorySignalsHistory%.lua$")
if not dir and package and package.searchpath then
    local file=package.searchpath("StorySignalsHistory",package.path)
    dir=file and file:match("^(.+[/\\])StorySignalsHistory%.lua$")
end
local filename=dir and (dir.."StorySignals.local.tsv")

local identity=require("StorySignalsIdentity")
local clean,digest=identity.cleanName,identity.digest
local function guid(id)
    local out={}
    for _,k in ipairs({"A","B","C","D"}) do
        if type(id[k])~="number" then return nil end
        out[#out+1]=string.format("%08x",id[k] & 0xffffffff)
    end
    local key=table.concat(out)
    if not key:match("^0+$") and not key:match("^f+$") then return key end
end
local function loadCache(path,scope,catalog,entries)
    local f=io.open(path,"rb")
    if not f then return end
    local ok=pcall(function()
        if f:seek("end")>4194304 then error("cache too large") end
        f:seek("set",0)
        for line in f:lines() do
            local world,asset,id,r,g,b,name=line:match(
                "^S1\t(%x+)\t([^\t]+)\t([%x%-]+)\t(%d+)\t(%d+)\t(%d+)\t([^\t]+)$")
            if world==scope and catalog[asset] and not entries[asset] and clean(name)
               and (#id==16 or id=="-") and tonumber(r)<=65535 and tonumber(g)<=65535
               and tonumber(b)<=65535 then
                entries[asset]={name=clean(name),id=id,tint={R=r/65535,G=g/65535,B=b/65535,A=1}}
            end
        end
    end)
    f:close()
    return ok
end
local function append(path,scope,asset,record)
    local c=record.tint
    local function q(x) return math.floor(0.5+math.max(0,math.min(1,x))*65535) end
    local line=table.concat({"S1",scope,asset,record.id,q(c.R),q(c.G),q(c.B),record.name},"\t")
    local f=io.open(path,"ab")
    if not f then return false end
    local n=f:seek("end")
    local wrote=n and n<4194304 and f:write(line,"\n")
    return f:close() and wrote~=nil and wrote~=false
end
function M.new(api)
    local alive,try,helpers=api.alive,api.try,api.helpers
    local world,active,confirmed
    local function saveKey(gs)
        local lib=StaticFindObject("/Script/Engine.Default__SubsystemBlueprintLibrary")
        local cls=StaticFindObject("/Script/UWESaveSystem.UWESaveGameSubsystem")
        if not alive(lib) or not alive(cls) then return end
        local sub=lib:GetGameInstanceSubsystem(gs,cls)
        if not alive(sub) then return end
        local ctx=sub.SaveContext
        local save,collection=ctx.ActiveSave,ctx.SaveGameCollection
        local a=alive(save) and guid(save.MetaData.SaveId)
        local b=alive(collection) and guid(collection.ContainerInfo.SaveId)
        if a and b and a~=b then return nil,nil,true end
        if a and (not alive(collection) or a==b) then return digest("world/"..a) end
        -- A partial hint restricts promotion but never authorizes a disk read.
        if a or b then return nil,digest("world/"..(a or b)) end
    end
    local function bucket(scope)
        return {scope=scope,token={},entries={},pending={},total=0,storage="session"}
    end
    local function playerId(ps,scope,platformOnly)
        return try(identity.playerId,ps,api.text,scope,platformOnly)
    end
    local function matches(ps,id,scope)
        -- The platform ID can replicate before the preferred Sonar ID.
        return id==playerId(ps,scope) or id==playerId(ps,scope,true)
    end
    local function playerName(ps) return clean(api.text(ps:GetPlayerName())) end
    local function online(id,scope)
        if not id or id=="-" then return end
        local match
        for _,ps in ipairs(try(helpers.GetAllPlayerStates) or {}) do
            if alive(ps) and matches(ps,id,scope) then
                if match then return end
                match=ps
            end
        end
        return match
    end
    local function add(b,asset,row)
        b.entries[asset],b.total=row,b.total+1
        if not row.sessionOnly and b.storage=="save" and not try(append,filename,b.scope,asset,row) then
            b.storage="session"
            api.warn("local-history","Cannot append local cache. Keeping new bylines in memory.")
        end
    end
    local function openSave(key,early)
        local b=bucket(key)
        if api.config.rememberBylines and filename and io and io.open then
            local ok,loaded=pcall(loadCache,filename,key,api.story,b.entries)
            if ok and loaded~=false then b.storage="save" end
            for _ in pairs(b.entries) do b.total=b.total+1 end
        end
        -- Disk wins. Only carry observations from this host's initial load.
        -- Never write a session digest as a persistent player identifier.
        if early then
            b.token=early.token
            for asset,row in pairs(early.entries) do
                if not b.entries[asset] then
                    local ps=online(row.id,early.scope)
                    local id=ps and playerId(ps,key) or "-"
                    add(b,asset,{name=row.name,tint=row.tint,id=id,sessionOnly=row.sessionOnly})
                end
            end
            for asset,p in pairs(early.pending) do
                if not b.entries[asset] then b.pending[asset]=p end
            end
        end
        return b
    end
    local function selectWorld()
        local gs=helpers.GetGameStateBase()
        if not alive(gs) then return end
        local host=try(function() return gs:HasAuthority() end)
        if type(host)~="boolean" then return end
        -- Guest save metadata can belong to a previous solo game.
        local key=tostring(gs:GetAddress()).."/"..gs:GetFullName()..(host and "/host" or "/guest")
        if key~=world then world,active,confirmed=key,nil,nil end
        local verified,hint,conflict
        if host then
            local ok
            ok,verified,hint,conflict=pcall(saveKey,gs)
            if not ok then verified,conflict=nil,true end
        end
        conflict=conflict==true
        if verified then
            if not confirmed or verified~=confirmed.scope then
                local early=not confirmed and active
                if early and (early.conflict or (early.hint and early.hint~=verified)) then early=nil end
                confirmed=openSave(verified,early)
            end
            active=confirmed
        else
            -- Quarantine a transition. No old bylines are visible here and
            -- nothing collected between verified saves can leak into either.
            if not active or active==confirmed or active.conflict~=conflict
                or (hint and active.hint and hint~=active.hint) then
                active=bucket(digest("session/"..key))
                active.conflict=conflict
                active.loading=host and not confirmed and not conflict and api.config.rememberBylines
            end
            active.hint=hint or active.hint
        end
        return active
    end
    local function finish(b,asset,ps,name,sessionOnly)
        local id=playerId(ps,b.scope) or "-"
        b.pending[asset]=nil
        add(b,asset,{name=name,id=id,tint=api.playerTint(ps),sessionOnly=sessionOnly})
    end
    local function record(asset,player,ticket)
        if not api.story[asset] or not alive(player) then return false end
        local b=selectWorld()
        if not b then return false end
        -- A late callback must not replay an old HUD event into a different save.
        if ticket then
            if ticket.token and ticket.token~=b.token then ticket.stale=true;return false end
            ticket.token=b.token
        end
        if b.entries[asset] then return true end
        local pending=b.pending[asset]
        if pending and not matches(player,pending.id,pending.scope) then return false end
        local name=try(playerName,player)
        if not name then
            -- A stable source can outlive the HUD card. No UObject, guessed
            -- name or numeric player slot is kept for the late replication.
            local id=playerId(player,b.scope)
            if id and not pending then b.pending[asset]={scope=b.scope,id=id,sessionOnly=ticket and ticket.sessionOnly} end
            return false
        end
        finish(b,asset,player,name,(ticket and ticket.sessionOnly) or (pending and pending.sessionOnly))
        return true
    end
    local function refresh()
        local b=selectWorld()
        if not b then return end
        for asset,p in pairs(b.pending) do
            local ps=online(p.id,p.scope)
            local name=ps and try(playerName,ps)
            if name then finish(b,asset,ps,name,p.sessionOnly) end
        end
        return b
    end
    local function lookup(asset)
        if not api.story[asset] then return nil,"untracked" end
        local b=refresh()
        if not b then return nil,"untracked" end
        local row=b.entries[asset]
        if not row then return nil,"unknown" end
        local match=online(row.id,b.scope)
        if not match then return row,"snapshot" end
        local tint,source=api.playerTint(match)
        return {name=try(playerName,match) or row.name,
                tint=source=="suit" and tint or row.tint},"online"
    end
    local function hasPending() return active and next(active.pending)~=nil end
    local function loading() return active and active.loading and (active.total>0 or hasPending()) end
    local function status()
        if not active then return "history=idle entries=0" end
        return "history="..active.storage.." entries="..active.total
    end
    return {record=record,lookup=lookup,status=status,refresh=refresh,hasPending=hasPending,loading=loading}
end
return M
