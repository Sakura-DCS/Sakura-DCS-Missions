-- Lua 5.1, from IronCoast: lua tests/package.lua <directory of unpacked miz>
local function loadEntry(name)
    local f=assert(io.open(arg[1].."/"..name,"rb"))
    local src=f:read("*a")
    f:close()
    return src
end
local missionText,optionsText,briefText,script,warehouseText=...
if not optionsText then
    missionText,optionsText=loadEntry("mission"),loadEntry("options")
    briefText,script=loadEntry("l10n/DEFAULT/dictionary"),loadEntry("l10n/DEFAULT/Coastline.lua")
    warehouseText=loadEntry("warehouses")
end
for _,text in ipairs({missionText,optionsText,briefText,warehouseText}) do assert(loadstring(text))() end
for _,rules in ipairs({mission.forcedOptions,options.difficulty}) do
    assert(rules.externalViews==true and rules.optionsView=="optview_onlyallies")
    assert(rules.easyCommunication==false and rules.easyFlight==false and rules.radio==false)
    assert(rules.immortal==false and rules.fuel==false and rules.weapons==false)
    assert(rules.wakeTurbulence==true and rules.geffect=="realistic" and rules.labels==0)
end
assert(options.difficulty.spectatorExternalViews==false)
assert(options.miscellaneous.f5_nearest_ac==false and options.miscellaneous.f11_free_camera==false)
assert(options.miscellaneous.accidental_failures and options.miscellaneous.f10_awacs)
assert(loadstring(script))
local prefix=assert(script:match("^(.-)local SiteLayout%s*="))
local fields,plan,radio,stands=assert(loadstring(prefix.."return AirfieldData,Sectors,RadioPlan,HeavyStands"))()
local brief=dictionary.DictKey_descriptionText_2
assert(not script:find("Hangar B",1,true) and not script:find("HangarTemplates",1,true))
assert(not missionText:find("Hangar B",1,true) and not missionText:find("angar_b",1,true))
assert(not script:find("IronCoastCheckSpawns",1,true))
-- Decorative airport patrols and stand equipment must stay out of the mission.
for _,name in ipairs({"Iron-Life-", "Iron-Stand-", "AM32a-60_01", "Soldier M4"}) do
    assert(not script:find(name,1,true) and not missionText:find(name,1,true),name)
end
for side=1,2 do
    local total,training=0,0
    for _,batch in ipairs(plan.fleet[side]) do
        assert(warehouses.airports[batch.site].coalition==(side==2 and "BLUE" or "RED"))
        total=total+batch.size
        if batch.training then
            assert(batch.kind=="FA-18C_hornet" and batch.size==2 and batch.site==29 and batch.role=="Sweep")
            training=training+1
        end
    end
    assert(training==(side==2 and 1 or 0))
    assert(#plan.fleet[side]==37 and total==50)
end
assert(plan.separation.runway==1828.8 and plan.separation.cwt["E-3A"]=="D")
assert(plan.separation.wake.D.C.full==120 and plan.separation.wake.C.T.intersection==180)
local blueTask=assert(dictionary.DictKey_descriptionBlueTask_3)
for _,text in ipairs({brief,blueTask}) do
    assert(not text:match("{%a+}"))
    for _,term in ipairs({"6 公里","60 秒","41Y SHL","42Y TEX","74X STN","ICLS 11",
        "Carrier Status","Request Carrier Recovery","Recovery open"}) do
        assert(text:find(term,1,true),term)
    end
end
assert(brief:find("八、本局天气与时间",1,true))
for _,role in ipairs({"awacs","drogue","boom","carrier"}) do
    assert(brief:find(string.format("%.3f AM",radio[role].blue),1,true))
    assert(blueTask:find(string.format("%.3f MHz AM",radio[role].blue),1,true))
end
local count,legs,minDist=0,0,math.huge
local stennis=assert(warehouses.warehouses[501])
assert(stennis.coalition=="blue" and stennis.dynamicSpawn and stennis.allowHotStart)
assert(stennis.unlimitedAircrafts and not next(stennis.aircrafts))
for i=12,32 do
    local a=fields[i]
    local wh=warehouses.airports[i]
    assert(wh.allowHotStart and wh.unlimitedAircrafts and not next(wh.aircrafts))
    assert(wh.dynamicSpawn and wh.coalition==((i==18 or (i>=20 and i<=25) or i>=29) and "BLUE" or "RED"))
    local tower=a.zh.."　"..a.vhf.." / "..a.uhf
    assert((brief:find(tower,1,true)~=nil)==(wh.coalition=="BLUE"),tower)
    count=count+#stands[i]
    for j=12,32 do
        if i~=j then
            local angle=assert(plan[i].bearings[j])
            local c,s=math.cos(angle),math.sin(angle)
            for _,p in pairs(fields) do
                local dx,dz=p.x-a.x,p.z-a.z
                local across=dx*c+dz*s-plan.offset
                local along=math.max(0,math.abs(dz*c-dx*s)-plan.halfLeg)
                minDist=math.min(minDist,math.sqrt(across^2+along^2))
            end
            legs=legs+1
        end
    end
end
assert(count==195 and legs==420 and minDist>=20000)
assert(plan[29].layer~=plan[30].layer and plan[29].layer~=plan[31].layer and plan[30].layer~=plan[31].layer)
assert(plan.tankers.SHL.x-plan.tankers.TEX.x==30000 and plan.tankers.ILM.x-plan.tankers.TXR.x==30000)
print(string.format("PASS: packed views, radios, dynamic slots, %d stands and %d CAP legs (min %.0f m)",count,legs,minDist))
