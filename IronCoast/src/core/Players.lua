-- Dynamic aircraft have no preassigned slot IDs. Pin each live airframe
-- to its first parking location, even after takeoff or a change of owner.
local launches = {}
local function departure(u)
    local pos, nearest, limit = u:getPoint(), nil, 120^2
    -- Tbilisi and Soganlug overlap within the capture radius.
    for _, site in ipairs(fields) do
        for _, stand in ipairs(site.stands) do
            local d = (pos.x-stand.x)^2 + (pos.z-stand.z)^2
            if d < limit then nearest, limit = site, d end
        end
    end
    if nearest then return nearest end
    limit = radius * radius
    for _, site in ipairs(fields) do
        local p = site.base:getPoint()
        local d = (pos.x-p.x)^2 + (pos.z-p.z)^2
        if d < limit then nearest, limit = site, d end
    end
    return nearest
end

local function countPlayers()
    local live = {}
    for _, site in ipairs(fields) do site.players = 0 end
    for _, u in ipairs(coalition.getPlayers(BLUE) or {}) do
        if u:isExist() and u:getLife()>0 and u:getPlayerName() then
            local id=u:getID()
            if not live[id] then
                local flight=launches[id] or {site=departure(u),side=BLUE}
                flight.pilot,flight.plane=u:getPlayerName(),u
                if flight.site then flight.site.players=flight.site.players+1 end
                live[id]=flight
            end
        end
    end
    launches=live
end
function IronCoastPlayers(id, side)
    for _, site in ipairs(fields) do
        if site.id == id and site.owner == side then return site.players end
    end
    return -1
end
