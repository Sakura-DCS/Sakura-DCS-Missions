-- Optional Saved Games client hook. No slot changes or synthetic key presses.
local callbacks = {}
local nextCheck, pending, warned = 0, nil, false

local function ironCoast()
    local path = (DCS.getMissionFilename() or ""):lower()
    local file = path:match("[^/\\]+$") or ""
    return file == "caucasus-coastline-2-5.miz"
        or file:match("^caucasus%-coastline%-2%-5%-%d+%-%d+%.trk$") ~= nil
        or (DCS.getMissionName and DCS.getMissionName() == "Operation Iron Coast")
end

local function stalePanel()
    if not DCS.isMultiplayer() or DCS.isServer() or DCS.isTrackPlaying() then return end
    -- Read only the existing GUI instances. Loading a new dialog here would
    -- create a second window in clients that isolate their GUI modules.
    local ui = package.loaded
    local role = ui.MultiplayerSelectRole
    if not role or not role.isVisibleSelectRoleDialog then return end
    if role.isVisibleSelectRoleDialog() ~= false then return end
    local slots, dynamic, field = ui.MultiplayerSelectRoleDialog,
        ui.MultiplayerSelectDynamicDialog, ui.MultiplayerSelectAirdromeDialog
    if not (role.isVisible() or (slots and slots.getVisible()) or
        (dynamic and dynamic.getVisible()) or (field and field.isVisible())) then return end
    if not ironCoast() or (ui.BriefingDialog and ui.BriefingDialog.getVisible()) then return end
    local side, slot = net.get_slot(net.get_my_player_id())
    if tonumber(side) ~= 2 or not slot or slot == "" or tonumber(slot) == 0 then return end
    local unit = DCS.getPlayerUnit()
    if not unit or unit == "" or tonumber(unit) == 0 or not DCS.getPlayerUnitType() then return end
    return role, unit
end

local function check(now)
    local role, unit = stalePanel()
    if not role then pending = nil return end
    -- Let DCS finish the normal transition between the map and role picker.
    if pending ~= unit then pending = unit return end
    pending = nil
    role.hide()
    nextCheck = now + 2
    net.log("[IronCoastRolePanel] dismissed stale role panel")
end

function callbacks.onSimulationFrame()
    local now = DCS.getRealTime()
    if now < nextCheck or warned then return end
    nextCheck = now + 0.25
    local ok, err = pcall(check, now)
    if not ok then
        warned = true
        net.log("[IronCoastRolePanel] inactive until next mission: " .. tostring(err))
    end
end

function callbacks.onMissionLoadBegin()
    nextCheck, pending, warned = 0, nil, false
end

DCS.setUserCallbacks(callbacks)
net.log("[IronCoastRolePanel] loaded")
