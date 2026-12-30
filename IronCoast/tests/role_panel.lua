local hooks, now, closed = nil, 0, 0
local server, track, selecting, briefing = false, false, false, false
local side, slot, unit = 2, "200_2", 200
local mission = "C:\\Tracks\\Multiplayer\\Caucasus-Coastline-2-5-20261230-182146.trk"
DCS = {
    isServer=function() return server end, isTrackPlaying=function() return track end,
    isMultiplayer=function() return true end, getRealTime=function() return now end,
    getMissionFilename=function() return mission end,
    getPlayerUnit=function() return unit end, getPlayerUnitType=function() return "FA-18C_hornet" end,
    setUserCallbacks=function(c) hooks=c end,
}
net = {get_slot=function() return side, slot end, get_my_player_id=function() return 7 end,
    log=function(msg) assert(not msg:find("inactive"),msg) end}
local ui = package.loaded
local visible = true
ui.MultiplayerSelectRole = {
    isVisibleSelectRoleDialog=function() return selecting end,
    isVisible=function() return false end,
    hide=function() closed=closed+1 visible=false end,
}
ui.MultiplayerSelectDynamicDialog = {getVisible=function() return visible end}
ui.BriefingDialog = {getVisible=function() return briefing end}
dofile("client/IronCoastRolePanel.lua")
local function tick(n)
    for i=1,n do now=now+0.3 hooks.onSimulationFrame() end
end
selecting=true
tick(4)
selecting,briefing=false,true
tick(4)
briefing,side=false,0
tick(4)
side,slot=2,""
tick(4)
slot,unit="200_2",0
tick(4)
unit,server=200,true
tick(4)
server,track=false,true
tick(4)
track,mission=false,"other.miz"
tick(4)
assert(closed==0)
mission="Caucasus-Coastline-2-5.miz"
tick(1)
selecting=true
tick(3)
assert(closed==0)
selecting=false
tick(2)
assert(closed==1 and not visible)
visible,selecting=true,true
tick(12)
assert(closed==1 and visible)
hooks.onMissionLoadBegin()
mission,selecting="Caucasus-Coastline-2-5-20261230-182146.trk",false
tick(2)
assert(closed==2)
print("PASS: client role cleanup, manual selection, briefing, spectator, replay and other missions")
