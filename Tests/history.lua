-- Run directly from the package root or via Tests/mock.lua. Keep the fake
-- filesystem and UE globals local to this module, even on assertion failures.
package.path="StorySignals/Scripts/?.lua;"..package.path
local world = {host=true, id=1}
function world:GetAddress() return self.id end
function world:GetFullName() return "GameState.Mock" end
function world:HasAuthority() return self.host end
local context = {}
local function setSave(active, collection)
    local function guid(n) return {A=n,B=2,C=3,D=4} end
    context.ActiveSave = active and {MetaData={SaveId=guid(active)}}
    context.SaveGameCollection = collection and {ContainerInfo={SaveId=guid(collection)}}
end
local library = {GetGameInstanceSubsystem=function() return {SaveContext=context} end}
local disk = ""
local function open(path, mode)
    assert(path:match("StorySignals%.local%.tsv$"))
    assert(mode=="rb" or mode=="ab")
    return {
        seek=function(_,whence) return whence=="end" and #disk or 0 end,
        lines=function() return disk:gmatch("[^\n]+") end,
        write=function(self,...)
            assert(mode=="ab")
            disk=disk..table.concat({...})
            return self
        end,
        close=function() return true end,
    }
end
local env = setmetatable({
    io={open=open},
    StaticFindObject=function() return library end,
}, {__index=_G})
local history = assert(loadfile("StorySignals/Scripts/StorySignalsHistory.lua","t",env))()
local function player(name, id)
    return {name=name, ClientSessionInfo={SonarPlayerId="private-"..name},
            GetAddress=function() return id end,
            GetPlayerName=function(self) return self.name end,
            tint={R=1,G=0,B=0,A=1}}
end
local first, second = player("First",101), player("Second",102)
local api = {
    config={rememberBylines=true}, story={early=true, known=true, uncertain=true, later=true},
    alive=function(obj) return obj~=nil end,
    addr=function(obj) return obj:GetAddress() end,
    try=function(fn,...) local ok,r=pcall(fn,...); if ok then return r end end,
    helpers={GetGameStateBase=function() return world end,
             GetAllPlayerStates=function() return {first,second} end},
    text=function(s) return s end,
    playerTint=function(p) return p.tint,"suit" end,
    warn=function(_,msg) error(msg) end,
}

-- A previously saved byline wins over a competing unlock during loading.
setSave(1,1)
local h = history.new(api)
assert(h.record("known",first))
local initial = disk
assert(initial:find("First") and not initial:find("private-"))
world.id=2
setSave(nil,nil)
assert(h.record("known",second) and h.record("early",second))
assert(disk==initial and h.lookup("early").name=="Second")
setSave(1,1)
assert(h.lookup("known").name=="First", "loading must not replace a saved author")
local early = assert(h.lookup("early"), "a late save ID lost the pending author")
assert(early.name=="Second")
assert(h.record("early",first))
second.tint={R=0,G=1,B=0,A=1}
local row,source = h.lookup("early")
assert(row.name=="Second" and row.tint.G==1 and source=="online",
       "a late save ID broke identity matching")

-- Keep the exact same GameState while the save IDs disagree.
local prior = disk
setSave(1,2)
assert(not h.lookup("known"), "stale host history exposed with mismatched IDs")
h.record("uncertain",second)
assert(disk==prior, "unverified discovery written to the old save")
setSave(1,1)
assert(h.lookup("known").name=="First")
assert(h.record("later",first) and disk:find("later"), "disk storage did not resume")
setSave(2,2)
assert(not h.lookup("known") and not h.lookup("early") and not h.lookup("later"))

-- A joining guest can still see the host save pointer and reuse its address.
setSave(1,1)
assert(h.lookup("known").name=="First")
prior=disk
world.host=false
assert(not h.lookup("known"), "guest read host bylines")
assert(h.record("known",second) and h.lookup("known").name=="Second")
assert(disk==prior)
world.host=true
assert(h.lookup("known").name=="First" and not disk:find("private-"))
-- Partial metadata can only be promoted into the same save. Conflicting
-- metadata is never evidence of either destination, even on first load.
for _,pair in ipairs({{nil,5},{6,7}}) do
    world.id=world.id+1
    setSave(pair[1],pair[2])
    prior=disk
    assert(h.record("uncertain",first))
    setSave(6,6)
    assert(not h.lookup("uncertain") and disk==prior)
end
world.id=world.id+1
setSave(nil,8)
assert(h.record("early",second))
setSave(8,8)
assert(h.lookup("early").name=="Second")
local saved=history.new(api)
assert(saved.lookup("early").name=="Second")
-- The provider and platform can resolve before Sonar and the name.
local info=first.ClientSessionInfo
info.SonarPlayerId=nil
info.SonarProvider,info.PlatformUniqueId="mock","private-platform"
first.name=""
assert(not saved.record("known",first))
info.SonarPlayerId,first.name="private-First","Restored"
assert(saved.lookup("known").name=="Restored" and not disk:find("private-"))
-- Experimental bylines must not be appended or recovered on a fresh instance.
setSave(10,10)
prior=disk
local experiment=history.new(api)
assert(experiment.record("known",first,{sessionOnly=true}))
assert(experiment.lookup("known").name=="Restored" and prior==disk)
assert(not history.new(api).lookup("known"))
setSave(8,8)
-- Disabling persistence must still isolate two saves on the same GameState.
api.config.rememberBylines=false
prior=disk
local memory=history.new(api)
assert(not memory.lookup("known"))
assert(memory.record("known",first))
setSave(9,9)
assert(not memory.lookup("known") and disk==prior)
print("PASS history | late save, first author, recolor, mismatched IDs, save and role isolation")
