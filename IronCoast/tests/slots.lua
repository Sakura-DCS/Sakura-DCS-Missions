-- Run in IronCoast with Lua 5.1. Exercise the server callbacks without DCS.
local hooks,side,moved,messages=nil,0,0,0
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
    dostring_in=function() return "OK" end,
    force_player_slot=function(id,s,slot)
        assert(id==7 and s==0 and slot=="")
        side,moved=0,moved+1
    end,
    send_chat_to=function(text,id)
        assert(id==7 and text:find("红方禁止加入",1,true))
        messages=messages+1
    end,
}
dofile("CoastlineSlots.lua")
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
print("PASS: red coalition/slot denial, fallback, blue, spectator and unrelated mission")
