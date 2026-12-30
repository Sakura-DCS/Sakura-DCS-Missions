return {
    id=501, name="CVN-74 Stennis", type="Stennis",
    center={x=-325000, y=553000},
    actions={
        {id="ActivateBeacon", params={
            unitId=501, type=4, system=3, AA=false, bearing=true,
            modeChannel="X", channel=74, frequency=1161000000, callsign="STN",
        }},
        {id="ActivateICLS", params={unitId=501, type=131584, name="ICLS", channel=11}},
        {id="ActivateLink4", params={unitId=501, frequency=331000000}},
        {id="ActivateACLS", params={unitId=501}},
    },
}
