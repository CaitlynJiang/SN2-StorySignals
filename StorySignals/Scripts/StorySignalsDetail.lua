-- A non-interactive, text-only credit inside the existing scrolling detail pane.
local PATH="/Game/Blueprints/UI/HUD/Databank/WBP_DatabankEntryDetail.WBP_DatabankEntryDetail_C"
local M={}
function M.new(api)
    local alive,try,addr=api.alive,api.try,api.addr
    local history=require("StorySignalsHistory").new(api)
    local preview,pending,hooked=false,false,false
    local result="idle"
    local rows={}
    local function same(a,b) return alive(a) and alive(b) and addr(a)==addr(b) end
    local function make(className,outer)
        local cls=StaticFindObject("/Script/UMG."..className)
        if not alive(cls) then error("class unavailable: "..className) end
        local obj=StaticConstructObject(cls,outer)
        if not alive(obj) then error("cannot create "..className) end
        return obj
    end
    -- Keep only addresses and slot indices, never UObjects, between callbacks.
    local function existing(w,panel)
        local info=rows[addr(w)]
        if not info or info.panel~=addr(panel) or info.index>=panel:GetChildrenCount() then return end
        local row=panel:GetChildAt(info.index)
        if alive(row) and addr(row)==info.row then return row end
    end
    local function newRow(w,panel,title,body)
        local outer=title:GetOuter()
        if not alive(outer) then return end
        local row=make("HorizontalBox",outer)
        row:SetVisibility(1) -- Collapsed until both labels and their values are ready.
        local caption,author=make("TextBlock",outer),make("TextBlock",outer)
        -- Keep the engine's default font if this build cannot marshal SlateFontInfo.
        try(function() caption:SetFont(body.Font);author:SetFont(body.Font) end)
        caption:SetText(FText("Discovered by"))
        caption:SetColorAndOpacity({SpecifiedColor={R=0.63,G=0.78,B=0.84,A=1},ColorUseRule=0})
        author:SetAutoWrapText(true)
        local left=row:AddChildToHorizontalBox(caption)
        local right=row:AddChildToHorizontalBox(author)
        if not alive(left) or not alive(right) then return end
        left:SetPadding({Left=0,Top=0,Right=6,Bottom=0})
        try(function() right:SetSize({SizeRule=1,Value=1}) end)
        local n=panel:GetChildrenCount()
        local insert=(n==3 and panel:GetChildIndex(title)==1 and panel:GetChildIndex(body)==2)
        if insert then
            -- Only move the final auto-sized, unpadded text block from build 142521.
            -- If the game changes that layout, leave the credit as a footer.
            insert=try(function()
                local s=body.Slot
                local p=s.Padding
                return p.Left==0 and p.Top==0 and p.Right==0 and p.Bottom==0
                   and s.Size.SizeRule==0 and s.HorizontalAlignment==0 and s.VerticalAlignment==0
            end)==true
        end
        local slot=panel:AddChildToVerticalBox(row)
        if not alive(slot) then return end
        -- UPanelWidget::AddChild reparents an existing child. The same body
        -- object keeps the MVVM binding, font, text, and event connections.
        if insert then
            try(function() panel:AddChildToVerticalBox(body) end)
            if not same(body:GetParent(),panel) then
                try(function() panel:RemoveChild(row) end)
                if not same(body:GetParent(),panel) then panel:AddChildToVerticalBox(body) end
                return
            end
        end
        local index=panel:GetChildIndex(row)
        if index<0 then return end
        local under=index<panel:GetChildIndex(body)
        rows[addr(w)]={panel=addr(panel),row=addr(row),index=index,position=under and "title" or "footer"}
        slot:SetPadding({Left=0,Top=under and 0 or 10,Right=0,Bottom=under and 9 or 0})
        return row
    end
    local function details(w,supplied,clear)
        if not alive(w) then return end
        local title,body=w.Title,w.DialogueContent
        if not alive(title) or not alive(body) then return end
        local panel=body:GetParent()
        if not alive(panel) then return end
        local row=existing(w,panel)
        if row then row:SetVisibility(1) end
        if clear then return end
        local me=api.owner(w)
        if not me then return end
        local vm=alive(supplied) and supplied or w.ViewModel
        if not alive(vm) or not alive(vm.Entry) then result="no-entry";return end
        local path=api.assetPath(nil,vm.Entry)
        if not path or not api.story[path] then result="other-entry";return end
        local credit,source
        if preview then
            credit,source={name="Dreamer",tint=api.playerTint(me)},"sample"
        else
            credit,source=history.lookup(path)
        end
        if not credit then result=source;return end
        if not row then
            if not same(title:GetParent(),panel) or not panel:IsA("/Script/UMG.VerticalBox") then
                result="layout-mismatch";return
            end
            row=newRow(w,panel,title,body)
        end
        if not alive(row) then result="row-unavailable";return end
        local author=row:GetChildAt(1)
        if not alive(author) then result="no-name-widget";return end
        author:SetText(FText(credit.name))
        author:SetColorAndOpacity({SpecifiedColor=credit.tint,ColorUseRule=0})
        row:SetVisibility(3) -- HitTestInvisible: scroll and clicks belong to the original PDA.
        result=source.."/"..rows[addr(w)].position
    end
    local function render(w,vm,clear)
        local ok,err=pcall(details,w,vm,clear)
        if not ok then
            result="ui-error"
            api.warn("pda-ui","PDA credit skipped: "..tostring(err))
        end
    end
    local bind
    local function schedule()
        if pending then return end
        pending=true
        ExecuteWithDelay(115,function()
            ExecuteInGameThread(function()
                pending=false
                bind()
                if history.hasPending() then try(history.refresh) end
                for _,w in ipairs(try(FindAllOf,"WBP_DatabankEntryDetail_C") or {}) do
                    if alive(w) and try(function() return w:IsVisible() end) then render(w) end
                end
            end)
        end)
    end
    local function noop() end
    local function changed()
        if next(rows) then schedule() end
    end
    bind=function()
        if not hooked then
            hooked=api.hook(PATH..":SetViewModel",function(self,param)
                local vm=try(function() return param:get() end)
                render(self:get(),vm,not alive(vm))
                if alive(vm) then schedule() end
            end)
        end
        api.hook(PATH..":Destruct",function(self) render(self:get(),nil,true) end)
        api.hook("/Script/Subnautica2.SN2DatabankEntryViewModel:SetIsSelected",noop,schedule)
        api.hook("/Script/Subnautica2.SN2PlayerState:OnRep_CustomizationSet",noop,changed)
    end
    local function nameChanged()
        if next(rows) or history.hasPending() then schedule() end
    end
    -- A first unlock may precede the host's save metadata. Give that initial
    -- load a bounded retry even if no more cards arrive and the PDA stays shut.
    local saveDelays={250,1000,3000}
    local checkingSave=false
    local function checkSave(i)
        if checkingSave or not saveDelays[i] or not history.loading() then return end
        checkingSave=true
        ExecuteWithDelay(saveDelays[i],function()
            ExecuteInGameThread(function()
                checkingSave=false
                if not history.loading() then return end
                try(history.refresh)
                if history.loading() then checkSave(i+1) else changed() end
            end)
        end)
    end
    local function record(asset,player,ticket)
        local ok,saved=pcall(history.record,asset,player,ticket)
        if not ok then api.warn("pda-save","PDA attribution unavailable for this world.");return false end
        checkSave(1)
        if saved and next(rows) then schedule() end
        return saved
    end
    local function status()
        return "PDA "..(preview and "TEST" or "live").." hook="..(hooked and "yes" or "pending")
            .." "..history.status().." last="..result
    end
    local function mode(arg)
        if arg=="test" or arg=="live" then
            preview=arg=="test"
            result="refreshing"
            schedule()
        elseif arg then return "Usage: ss_pda [test|live]" end
        return status()
    end
    local function cancel() if preview then mode("live") end end
    return {bind=bind,record=record,mode=mode,cancel=cancel,nameChanged=nameChanged}
end
return M
