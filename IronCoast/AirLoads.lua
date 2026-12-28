local AirLoads={}
do
    -- Local DCS UnitPayloads presets, keyed by station number.
    local loads={}
    -- F-15C #2 AIM-9*2,AIM-120*6,Fuel
    loads["SweepF-15C"]={fuel=6103,chaff=120,flare=60,stores={
        ["{C8E06185-7CD6-4C90-959F-044679E90751}"]={4,5,7,8},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={1,11},
        ["{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}"]={3,9},
        ["{E1F29B21-F291-4589-9FD8-3272EEC69506}"]={6},
    }}
    -- Su-27 #8 R-73*4,R-27ER*6
    loads["SweepSu-27"]={fuel=7800,chaff=96,flare=96,stores={
        ["{E8069896-8435-4B90-95C0-01A03AE6E400}"]={3,4,5,6,7,8},
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={1,2,9,10},
    }}
    -- A-10A #4 Mk-82*6,AIM-9*2,ECM
    loads["StrikeA-10A"]={fuel=5029,chaff=120,flare=120,stores={
        ["{BCE4E030-38E9-423E-98ED-24BE3DA87C32}"]={2,4,5,7,8,10},
        ["{DB434044-F5D0-4F1F-9BA9-B73027E18DD3}"]={11},
        ["{6D21ECEA-F85B-4E8D-9D51-31DC9B8AA4EF}"]={1},
    }}
    -- Su-25T #18 FAB-250*6,R-60M*2,Fuel*2
    loads["StrikeSu-25T"]={fuel=3790,chaff=128,flare=128,stores={
        ["{3C612111-C7AD-476E-8A8E-2485812F4E5C}"]={2,3,4,8,9,10},
        ["{682A481F-0CB5-4693-A382-D00DD4A156D7}"]={1,11},
        ["{E8D4652F-FD48-45B7-BA5B-2AE05BB5A9CF}"]={5,7},
    }}
    -- A-10A #6 AGM-65D*4,AIM-9*2,ECM
    loads["WatchA-10A"]={fuel=5029,chaff=120,flare=120,stores={
        ["{6D21ECEA-F85B-4E8D-9D51-31DC9B8AA4EF}"]={1},
        ["{E6A6262A-CA08-4B3D-B030-E1A993B98452}"]={3},
        ["{DB434044-F5D0-4F1F-9BA9-B73027E18DD3}"]={11},
        ["{E6A6262A-CA08-4B3D-B030-E1A993B98453}"]={9},
    }}
    -- Su-25T #11 Kh-29T*2,Kh-25ML*4,R-73*2,MPS-410
    loads["WatchSu-25T"]={fuel=3790,chaff=128,flare=128,stores={
        ["{79D73885-0801-45a9-917F-C90FE1CE3DFC}"]={3,4,8,9},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82D}"]={1},
        ["{CBC29BFE-3D24-4C64-B81D-941239D12249}"]={2,10},
        ["{601C99F7-9AF3-4ed7-A565-F8B8EC0D7AAC}"]={5,7},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82C}"]={11},
    }}
    -- F-16C_50 #4 AIM-120C*2, AIM-9X*4, FUEL*2
    loads["CAPF-16C_50"]={fuel=3249,chaff=60,flare=60,stores={
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={2,3,7,8},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={1,9},
        ["{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}"]={4,6},
        ["<CLEAN>"]={5},
    }}
    -- F-16C_50 #7 AIM-120C*4, AIM-9X*2, FUEL*2
    loads["SweepF-16C_50"]={fuel=3249,chaff=60,flare=60,stores={
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={3,7},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={1,2,8,9},
        ["{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}"]={4,6},
        ["<CLEAN>"]={5},
    }}
    -- F-16C_50 #20 AIM-120C*2, AIM-9X*2, MK-82*4, FUEL*2, ECM, TGP
    loads["StrikeF-16C_50"]={fuel=3249,chaff=60,flare=60,stores={
        ["{TER_9A_2R*MK-82}"]={7},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={1,9},
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={2,8},
        ["{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}"]={4,6},
        ["ALQ_184"]={5},
        ["{A111396E-D3E8-4b9c-8AC9-2432489304D5}"]={11},
        ["{TER_9A_2L*MK-82}"]={3},
    }}
    -- F-16C_50 #18 AIM-120C*2, AIM-9X*2, AGM-65D*4, FUEL*2, ECM, TGP
    loads["WatchF-16C_50"]={fuel=3249,chaff=60,flare=60,stores={
        ["{E6A6262A-CA08-4B3D-B030-E1A993B98453}"]={7},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={1,9},
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={2,8},
        ["{F376DBEE-4CAE-41BA-ADD9-B2910AC95DEC}"]={4,6},
        ["ALQ_184_Long"]={5},
        ["{A111396E-D3E8-4b9c-8AC9-2432489304D5}"]={11},
        ["{E6A6262A-CA08-4B3D-B030-E1A993B98452}"]={3},
    }}
    -- FA-18C_hornet #18 AIM-9X*2, AIM-120C-5*6, FUEL*3
    loads["SweepFA-18C_hornet"]={fuel=4900,chaff=60,flare=60,stores={
        ["{FPU_8A_FUEL_TANK}"]={3,5,7},
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={1,9},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={4,6},
        ["LAU-115_2*LAU-127_AIM-120C"]={2,8},
    }}
    -- FA-18C_hornet #10 AIM-9M*2, MK-82*4, FUEL*2
    loads["StrikeFA-18C_hornet"]={fuel=4900,chaff=60,flare=60,stores={
        ["{BRU33_2X_MK-82}"]={2,8},
        ["{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}"]={1,9},
        ["{FPU_8A_FUEL_TANK}"]={3,7},
    }}
    -- FA-18C_hornet #19 AIM-9X*2, AIM-120C-5*1, AGM-65D*4, ATFLIR, FUEL
    loads["WatchFA-18C_hornet"]={fuel=4900,chaff=60,flare=60,stores={
        ["LAU_117_AGM_65F"]={2,3,7,8},
        ["{5CE2FF2A-645A-4197-B48D-8720AC69394F}"]={1,9},
        ["{40EF17B7-F508-45de-8566-6FFECC0C1AB8}"]={6},
        ["{FPU_8A_FUEL_TANK}"]={5},
        ["{AN_ASQ_228}"]={4},
    }}
    -- MiG-29S #2 R-73*4,R-27R*2,Fuel-1500
    loads["CAPMiG-29S"]={fuel=3376,chaff=30,flare=30,stores={
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={1,2,6,7},
        ["{9B25D316-0434-4954-868F-D51DB1A38DF0}"]={3,5},
        ["{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"]={4},
    }}
    -- MiG-29S #21 R-77*4,R-73*2,Fuel-1500
    loads["SweepMiG-29S"]={fuel=3376,chaff=30,flare=30,stores={
        ["{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}"]={2,3,5,6},
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={1,7},
        ["{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"]={4},
    }}
    -- Su-33 #4 R-73*2,R-27ET*2,R-27ER*6,ECM
    loads["SweepSu-33"]={fuel=9000,chaff=48,flare=48,stores={
        ["{E8069896-8435-4B90-95C0-01A03AE6E400}"]={4,5,6,7,8,9},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82F}"]={1},
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={2,11},
        ["{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}"]={3,10},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82A}"]={12},
    }}
    -- Su-34 #7 FAB-250*8,R-73*2,ECM
    loads["StrikeSu-34"]={fuel=10000,chaff=64,flare=64,stores={
        ["{3C612111-C7AD-476E-8A8E-2485812F4E5C}"]={3,4,5,6,7,8,9,10},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82F}"]={1},
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={2,11},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82A}"]={12},
    }}
    -- Su-34 #9 Kh-29T*4,R-73*2,R-77*2,ECM
    loads["WatchSu-34"]={fuel=10000,chaff=64,flare=64,stores={
        ["{X-29T}"]={4,5,8,9},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82F}"]={1},
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={2,11},
        ["{B4C01D60-A8A3-4237-BD72-CA7655BC0FE9}"]={3,10},
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82A}"]={12},
    }}
    -- Su-24M #23 FAB-500*4,R-60M*2
    loads["StrikeSu-24M"]={fuel=8000,chaff=48,flare=48,stores={
        ["{APU-60-1_R_60M}"]={1,8},
        ["{37DCC01E-9E02-432F-B61D-10C166CA2798}"]={2,3,6,7},
    }}

    loads["CAPF-15C"]={fuel=6103,chaff=120,flare=60,stores={
        ["{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}"]={3,9},
        ["{8D399DDA-FF81-4F14-904D-099B34FE7918}"]={4,7},
    }}
    loads["CAPSu-27"]={fuel=7800,chaff=96,flare=96,stores={
        ["{FBC29BFE-3D24-4C64-B81D-941239D12249}"]={2,9},
        ["{E8069896-8435-4B90-95C0-01A03AE6E400}"]={4,7},
    }}
    -- F-14B #11 AIM-54C-MK47*4, AIM-7M*2, AIM-9M*2, XT*2
    loads["SweepF-14B"]={fuel=7348,chaff=60,flare=60,stores={
        ["{AIM_54C_Mk47}"]={4,5,6,7},
        ["{LAU-138 wtip - AIM-9M}"]={1,10},
        ["{SHOULDER AIM-7M}"]={2,9},
        ["{F14-300gal}"]={3,8},
    }}
    AirLoads.types={
        [coalition.side.BLUE]={CAP={"F-16C_50","F-15C"},Sweep={"FA-18C_hornet","F-14B","F-15C","F-16C_50"},
            Strike={"F-16C_50","FA-18C_hornet","A-10A"},Watch={"A-10A","F-16C_50","FA-18C_hornet"}},
        [coalition.side.RED]={CAP={"Su-27","MiG-29S"},Sweep={"Su-33","MiG-29S","Su-27"},
            Strike={"Su-34","Su-24M","Su-25T"},Watch={"Su-25T","Su-34"}},
    }
    function AirLoads.payload(role,kind)
        local load=assert(loads[role..kind],role..kind)
        local pylons={}
        for clsid,stations in pairs(load.stores) do
            for _,station in ipairs(stations) do pylons[station]={CLSID=clsid} end
        end
        return {fuel=load.fuel,gun=100,chaff=load.chaff,flare=load.flare,pylons=pylons}
    end
end
