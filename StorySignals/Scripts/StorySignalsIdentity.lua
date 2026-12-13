-- Use the same display-name rules on the HUD, in the PDA and in the local cache.
local M={}
function M.cleanName(name)
    if type(name)~="string" then return end
    name=name:gsub("%c"," "):match("^%s*(.-)%s*$")
    if name=="" or name=="??" or name=="{Instigator}" then return end
    if #name>160 then return end
    if utf8 and not utf8.len(name) then return end
    return name
end
local function token(s)
    if type(s)~="string" then return nil end
    local compact=s:lower():gsub("[%s%-{}]","")
    if #compact<3 or compact:match("^0+$") or compact:match("^f+$") or
       compact=="none" or compact=="null" or compact=="unknown" or
       compact=="invalid" or compact=="offline" then return nil end
    return s
end

-- FNV-1a for scoped comparisons, not an authentication token or encryption.
function M.digest(s)
    local h=0xcbf29ce484222325
    for i=1,#s do h=(h ~ s:byte(i))*0x100000001b3 end
    return string.format("%016x",h)
end

-- Preserve the S1 cache format. Only scoped digests survive the callback.
function M.playerId(ps,text,scope,platformOnly)
    local info=ps.ClientSessionInfo
    if not platformOnly then
        local user=token(text(info.SonarPlayerId))
        if user then return M.digest(scope.."/sonar/"..user) end
    end
    local platform=token(text(info.PlatformUniqueId))
    local provider=token(text(info.SonarProvider))
    if platform and provider then return M.digest(scope.."/"..provider.."/"..platform) end
end
return M
