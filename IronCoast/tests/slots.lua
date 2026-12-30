-- Run in IronCoast with Lua 5.1. Exercise the server callbacks without DCS.
local hooks,side,moved,messages=nil,0,0,0
local states={}
local file="C:\\Missions\\Caucasus-Coastline-2-5.miz"
DCS={
    isServer=function() return true end,
    isMultiplayer=function() return true end,
    getMissionFilename=function() return file end,
    setUserCallbacks=function(h) hooks=h end,
    getRealTime=function() return 10 end,
}
net={
    log=function() end,
    get_slot=function() return side,"" end,
    get_player_list=function() return {7} end,
    dostring_in=function(state)
        states[state]=true
        return "OK"
    end,
    force_player_slot=function(id,s,slot)
        assert(id==7 and s==0 and slot=="")
        side,moved=0,moved+1
    end,
    send_chat_to=function(text,id)
        assert(id==7 and text:find("红方禁止加入",1,true))
        messages=messages+1
    end,
}
dofile("hooks/CoastlineSlots.lua")
for _,callback in ipairs({"onPlayerTryChangeCoalition","onPlayerTryChangeSlot"}) do
    assert(hooks[callback](7,1)==false and hooks[callback](7,"1")==false)
    assert(hooks[callback](7,2)==nil and hooks[callback](7,0)==nil)
end
assert(messages==4 and moved==0)
hooks.onPlayerChangeCoalition(7,1)
side=1
hooks.onPlayerChangeSlot(7)
side=1
hooks.onSimulationFrame()
assert(moved==3 and messages==7)
side=2
hooks.onPlayerChangeCoalition(7,side)
hooks.onPlayerChangeSlot(7)
file="other.miz"
assert(hooks.onPlayerTryChangeCoalition(7,1)==nil)
assert(hooks.onPlayerTryChangeSlot(7,1)==nil)
hooks.onPlayerChangeCoalition(7,1)
assert(moved==3 and messages==7)

-- Some clients report a coalition before get_slot has a plane to return.
file="Missions/Caucasus-Coastline-2-5.miz"
side=0
local function poll()
    hooks.onMissionLoadBegin()
    hooks.onSimulationFrame()
end
net.get_coalition=function(id) assert(id==7) return 1 end
poll()
assert(moved==4 and messages==8)
net.get_coalition=function() return 2 end
poll()
net.get_coalition=function() error("unavailable in this DCS build") end
poll()
assert(moved==4 and messages==8)
DCS.isMultiplayer=function() return false end
assert(hooks.onPlayerTryChangeCoalition(7,1)==nil)
DCS.isMultiplayer=function() return true end
DCS.isServer=function() return false end
assert(hooks.onPlayerTryChangeSlot(7,1)==nil)

-- A direct slot request must fail even when private chat is unavailable.
DCS.isServer=function() return true end
local send=net.send_chat_to
net.send_chat_to=function() error("chat unavailable") end
assert(hooks.onPlayerTryChangeSlot(7,1,"1234_2")==false)
assert(hooks.onPlayerTryChangeCoalition(7,1)==false)
net.send_chat_to=send

-- Simulate a missed callback in a mixed session. Only the player who
-- selected red without a slot should be returned to spectators.
net.get_player_list=function() return {1,5,7,9} end
net.get_slot=function(id) return id==5 and 2 or 0, id==5 and "1234_2" or "" end
net.get_coalition=function(id) return id==7 and 1 or id==9 and 2 or 0 end
poll()
assert(moved==5 and messages==9)
hooks.onSimulationFrame()
assert(moved==5 and messages==9, "duplicate enforcement in a single frame")
-- A departing client, refused slot change, or unavailable chat should
-- never skip later clients. Retry the rejected removal on the next poll.
local oldForce=net.force_player_slot
local retries=0
net.get_player_list=function() return {3,4,7} end
net.get_slot=function(id)
    if id==3 then error("disconnected") end
    return 1,"red"
end
net.send_chat_to=function() error("chat unavailable") end
net.force_player_slot=function(id,s,slot)
    if id==4 then retries=retries+1; return false end
    return oldForce(id,s,slot)
end
poll()
poll()
assert(retries==2 and moved==7 and messages==9)
file="Missions/Faultline.miz"
poll()
assert(retries==2 and moved==7 and messages==9, "a different mission was affected")
assert(not next(states), "native spawn placement must not trigger mission or GUI queries")
print("PASS: host-only coalition/slot denial, chat failure, missed callbacks and mission isolation")
