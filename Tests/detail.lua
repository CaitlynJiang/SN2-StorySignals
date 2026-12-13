-- Loaded by mock.lua. All cache operations in this test use a temporary file.
return function(t)
    local helpers=require("UEHelpers")
    local story=require("StorySignalsEntries")
    local valid,param=t.valid,t.param
    local me,partner=t.me,t.partner
    local origFind=StaticFindObject
    local cache=assert(io.tmpfile())
    local realOpen=io.open
    -- The packaged test never reads or changes the player's history.
    io.open=function(path,mode)
        assert(path:match("StorySignals%.local%.tsv$"))
        if mode=="rb" then cache:seek("set",0) end
        return {seek=function(_,...) return cache:seek(...) end,
                write=function(_,...) return cache:write(...) end,
                lines=function() return cache:lines() end,
                close=function() return cache:flush() end}
    end
    local function guid(n) return {A=n,B=34,C=56,D=-12345} end
    local gs=valid({id=1000,host=true})
    function gs:GetFullName() return "GameState /Game/Maps/Test.GS_"..self.id end
    function gs:HasAuthority() return self.host end
    local context={ActiveSave=valid({MetaData={SaveId=guid(1)}}),
        SaveGameCollection=valid({ContainerInfo={SaveId=guid(1)}})}
    local sub=valid({SaveContext=context})
    local lib=valid({GetGameInstanceSubsystem=function(_,state) assert(state==gs);return sub end})
    function StaticFindObject(p)
        if p=="/Script/Engine.Default__SubsystemBlueprintLibrary" then return lib end
        return origFind(p)
    end
    local roster={me,partner}
    helpers.GetGameStateBase=function() return gs end
    helpers.GetAllPlayerStates=function() return roster end
    me.ClientSessionInfo={SonarPlayerId="host-user-0001"}
    partner.ClientSessionInfo={SonarPlayerId="other-user-123"}
    partner.name="Diver"
    partner.PlayerColor={R=55,G=240,B=100,A=255}
    local function setSave(n)
        gs.id=gs.id+1
        context.ActiveSave.MetaData.SaveId=guid(n)
        context.SaveGameCollection.ContainerInfo.SaveId=guid(n)
    end
    local function objectId()
        t.uiId=(t.uiId or 3000)+1;return t.uiId
    end
    local function block()
        local x=valid({id=objectId(),Font={Size=12}})
        function x:GetParent() return self.parent end
        function x:GetOuter() return t.pc end
        function x:SetFont(font) self.Font=font end
        function x:SetAutoWrapText(v) self.wrap=v end
        function x:SetText(v) self.text=v:ToString() end
        function x:SetColorAndOpacity(v) self.tint=v.SpecifiedColor end
        function x:SetVisibility(v) self.vis=v end
        return x
    end
    local function box()
        local panel=block();panel.items={}
        function panel:GetChildrenCount() return #self.items end
        function panel:GetChildAt(i) return self.items[i+1] end
        function panel:GetChildIndex(k)
            for i,v in ipairs(self.items) do if v==k then return i-1 end end
            return -1
        end
        function panel:IsA(n) return n=="/Script/UMG.VerticalBox" end
        function panel:RemoveChild(k)
            local i=self:GetChildIndex(k)
            if i~=-1 then table.remove(self.items,i+1);k.parent=nil;return true end
        end
        function panel:AddChildToVerticalBox(k)
            if k.parent then k.parent:RemoveChild(k) end
            table.insert(self.items,k);k.parent=self
            local s=valid({id=objectId(),HorizontalAlignment=0,VerticalAlignment=0,
                Padding={Left=0,Top=0,Right=0,Bottom=0},Size={SizeRule=0}})
            function s:SetSize(v) self.Size=v end
            function s:SetPadding(v) self.Padding=v end
            k.Slot=s
            return s
        end
        panel.AddChildToHorizontalBox=panel.AddChildToVerticalBox
        return panel
    end
    function StaticConstructObject(c,parent)
        assert(parent==t.pc)
        return c.uiType=="HorizontalBox" and box() or block()
    end
    local finder=StaticFindObject
    function StaticFindObject(p)
        local kind=p:match("/Script/UMG%.(%w+)$")
        if kind then return valid({uiType=kind}) end
        return finder(p)
    end
    local function pane()
        local v=box()
        local w=valid({id=objectId(),Title=block(),DialogueContent=block()})
        w.Title.text="Original title";w.DialogueContent.text="Original body"
        function w:GetOwningPlayer() return t.pc end
        function w:IsVisible() return true end
        v:AddChildToVerticalBox(block());v:AddChildToVerticalBox(w.Title)
        v:AddChildToVerticalBox(w.DialogueContent)
        return w,v
    end
    local w,v=pane()
    local oldList=FindAllOf
    function FindAllOf(n)
        if n=="WBP_DatabankEntryDetail_C" then return {w} end
        return oldList(n)
    end
    local path="/Game/Blueprints/UI/HUD/Databank/WBP_DatabankEntryDetail.WBP_DatabankEntryDetail_C:"
    local audio="/Game/Data/DatabankEntry/DA_Audiolog_Exodus1_DatabankEntry"
    local singh="/Game/Data/DatabankEntry/DA_Audiolog_Singh_StealingFromTailings"
    local other="/Game/Data/DatabankEntry/DA_AcidRaion_DatabankEntry"
    assert(story[audio] and story[singh] and not story[other])
    local function selectEntry(asset)
        local obj=valid({GetFullName=function() return "UWEDatabankEntry "..asset..".Data" end})
        w.ViewModel=valid({Entry=obj})
        t.calls[path.."SetViewModel"].before(param(w),param(w.ViewModel));t.flush()
        assert(w.Title.text=="Original title" and w.DialogueContent.text=="Original body")
        assert(w.Title.parent==v and w.DialogueContent.parent==v)
    end
    local function status()
        local ar={Log=function(self,m) self.s=m end}
        t.cmds.ss_pda(nil,{},ar)
        return assert(ar.s)
    end
    local function byline(name,index)
        assert(#v.items==4,status())
        local row=v.items[index or 3]
        assert(row.vis==3 and row.items[1].text=="Discovered by" and row.items[2].text==name,status())
        assert(row.items[2].Font.Size==12 and row.items[2].wrap)
        return row.items[2].tint
    end
    local function blank()
        assert(#v.items==3 or (#v.items==4 and v.items[3].vis==1),status())
    end
    local function unlock(ps,asset)
        local vm=t.vm(ps,4,"audio")
        if asset then vm.DataAsset={path=asset..".Data"} end
        t.render(vm);t.flush()
    end
    selectEntry(singh);blank()
    t.cmds.ss_pda(nil,{"test"});t.flush();byline("Dreamer")
    selectEntry(other);blank();selectEntry(singh);byline("Dreamer")
    t.cmds.ss_cancel();t.flush();blank()
    t.cmds.ss_test();unlock(partner);selectEntry(audio);blank()
    unlock(nil);selectEntry(audio);blank()
    unlock(partner);selectEntry(audio)
    assert(status():find("history=save",1,true),status())
    assert(byline("Diver").G>0.8)
    partner.PlayerColor={R=255,G=192,B=8,A=255}
    t.calls["/Script/Subnautica2.SN2PlayerState:OnRep_CustomizationSet"].after();t.flush()
    assert(byline("Diver").R>0.98)
    local replacement=t.ps(partner.id,"Diver",{R=255,G=90,B=220,A=255})
    replacement.ClientSessionInfo={SonarPlayerId="different-person"}
    roster={me,replacement};selectEntry(audio)
    assert(byline("Diver").G>0.8 and status():find("snapshot"))
    local back=t.ps(666,"Diver2",{R=255,G=175,B=25,A=255})
    back.ClientSessionInfo={SonarPlayerId="other-user-123"}
    table.insert(roster,back);selectEntry(audio)
    assert(byline("Diver2").R>0.98 and status():find("online"))
    table.insert(roster,partner);selectEntry(audio);byline("Diver")
    table.remove(roster)
    unlock(replacement);selectEntry(audio);byline("Diver2")
    selectEntry(singh);blank()
    unlock(me,singh);t.unmodified();selectEntry(singh);byline("local")
    t.calls[path.."Destruct"].before(param(w));blank()
    setSave(2);selectEntry(audio);blank();selectEntry(singh);blank()
    setSave(1);selectEntry(audio);byline("Diver2");selectEntry(singh);byline("local")
    cache:seek("set",0)
    local raw=cache:read("*a")
    assert(not raw:find("other%-user") and not raw:find("Dreamer"))
    assert(select(2,raw:gsub("S1\t",""))==2)
    -- A client must never pick up a host's stale active-save pointer.
    gs.host=false;gs.id=gs.id+1;selectEntry(audio);blank()
    unlock(back);selectEntry(audio);byline("Diver2")
    assert(status():find("history=session"))
    gs.id=gs.id+1;selectEntry(audio);blank()
    -- Missing identity, reused numeric player ID and disabled persistence.
    local ghost=t.ps(27,"Snapshot",{R=255,G=150,B=1,A=255})
    unlock(ghost);ghost.name="Unrelated";roster={ghost};selectEntry(audio);byline("Snapshot")
    gs.host=true;setSave(3);context.SaveGameCollection.ContainerInfo.SaveId=guid(4)
    unlock(back);selectEntry(audio);byline("Diver2");assert(status():find("history=session"))
    gs.host=false;gs.id=gs.id+1
    w,v=pane();w.DialogueContent.Slot.Padding.Top=7
    t.cmds.ss_pda(nil,{"test"});selectEntry(audio);byline("Dreamer",4)
    assert(v.items[3]==w.DialogueContent and w.DialogueContent.Slot.Padding.Top==7)
    w,v=pane()
    local oldMake=StaticConstructObject
    StaticConstructObject=function() return nil end
    selectEntry(audio);blank()
    StaticConstructObject=oldMake;selectEntry(audio);byline("Dreamer")
    t.cmds.ss_pda(nil,{"live"});t.flush();blank()
    -- The active story pane must refresh even if it had no previous credit.
    gs.host=true;setSave(10);roster={me,partner}
    partner.name="";unlock(partner);selectEntry(audio);blank()
    partner.name="Ready";t.event("UpdatePlayerState");t.flush();byline("Ready")
    -- A stable identity can finish a pending byline after the toast expires.
    partner.name="??";unlock(partner,singh);selectEntry(singh);blank()
    t.event("OnExpired")
    partner.name="Actual"
    t.calls["/Script/Engine.PlayerState:OnRep_PlayerName"].after();t.flush()
    byline("Actual");t.unmodified()
    setSave(11);selectEntry(singh);blank()
    setSave(10);roster={me};selectEntry(singh);byline("Actual")
    -- A queued callback still referencing an old VM must not credit a new save.
    setSave(12);roster={me,partner}
    partner.name="";unlock(partner)
    setSave(13);partner.name="Previous"
    t.calls["/Script/Engine.PlayerState:OnRep_PlayerName"].after();t.flush()
    selectEntry(audio);blank()
    -- No other unlock or PDA lookup should be required to flush an early record.
    setSave(14)
    local active=context.ActiveSave
    context.ActiveSave=nil
    partner.name="Early"
    unlock(partner)
    assert(status():find("history=session"))
    context.ActiveSave=active
    t.flush()
    assert(status():find("history=save"),status())
    setSave(15);selectEntry(audio);blank()
    setSave(14);roster={};selectEntry(audio);byline("Early")
    print("PASS late credit | open PDA, expired HUD, persistence and delayed event isolation")
    io.open=realOpen
    cache:close()
    print("PASS PDA | live recolor, leave/rejoin, same name/slot, first author, self, missing identity, isolated saves, guest memory, preview, reuse, footer and missing class")
end
