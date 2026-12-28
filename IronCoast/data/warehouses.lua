-- Airport warehouses use uppercase coalition names. The assembler adds ships.
local owners = {
    [22] = "BLUE", [24] = "BLUE", [25] = "BLUE",
    [23] = "RED", [20] = "RED", [21] = "RED",
}
local airports = {}
for id = 12, 32 do
    airports[id] = {
        coalition = owners[id] or "NEUTRAL",
        dynamicSpawn = false, allowHotStart = false, dynamicCargo = false,
        weapons = {}, aircrafts = {}, suppliers = {},
        jet_fuel = {InitFuel = 100}, gasoline = {InitFuel = 100},
        diesel = {InitFuel = 100}, methanol_mixture = {InitFuel = 100},
        unlimitedMunitions = true, unlimitedFuel = true, unlimitedAircrafts = true,
        OperatingLevel_Air = 10, OperatingLevel_Eqp = 10, OperatingLevel_Fuel = 10,
        size = 100, speed = 16.666666, periodicity = 30,
    }
end
return {airports = airports, warehouses = {}}
