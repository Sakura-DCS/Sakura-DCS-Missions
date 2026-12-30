-- Lua 5.1, run from IronCoast. Exercise F10 callbacks after players change slots.
local roster,flights,menus,added,removed,replies={},{},{},0,0,{}
local function blue(side) assert(side==2) end
coalition={side={BLUE=2},getPlayers=function(side) blue(side); return roster end}
timer={getTime=function() return 105 end}
env={warning=error}
trigger={action={outTextForGroup=function(group,msg,seconds,clear)
    assert(group==10 and seconds>0 and clear==false)
    replies[#replies+1]=msg
end}}
local function aircraft(id,group,x,z,y,kind,side)
    local u={pos={x=x,z=z,y=y},velocity={x=0,y=0,z=0},alive=true}
    function u:isExist() return self.alive end
    function u:getLife() return 100 end
    function u:getID() return id end
    function u:getPlayerName() return "pilot" end
    function u:getCoalition() return side or 2 end
    function u:getGroup() return {getID=function() return group end} end
    function u:getPoint() return self.pos end
    function u:getVelocity() return self.velocity end
    function u:inAir() return self.pos.y>0 end
    function u:getTypeName() return kind end
    return u
end
local function site(id,name,x,side)
    return {owner=side,id=id,label=name,base={getPoint=function() return {x=x,y=0,z=0} end,
        getCoalition=function() return side end}}
end
local home,alt,red=site(29,"本场",100,2),site(30,"备场",18520,2),site(12,"敌场",0,1)
local fields={red,home,alt}
AirfieldData={
    [29]={icao="UGTB",rwy="13R/31L",elev_m=469,vhf="138.000",uhf="267.000"},
    [30]={icao="UG24",rwy="13/31",elev_m=449,vhf="139.000",uhf="268.000"},
}
Airspace={traffic=function(s,now) assert(now==105 and not s.closed); return "进场中" end,
    busy=function() return "离场 Shell11" end}
AirTasking={active=function() return pairs(flights) end}
AirOps={distance=function(p,q) return math.sqrt((p.x-q.x)^2+(p.z-q.z)^2) end,
    members=function(f) blue(f.owner); return f.units end}
Awacs={tankers=function(side) blue(side); return "加油" end,report=function(side) blue(side); return "预警" end}
local pilot=aircraft(1,10,0,0,2000,"Self")
local wing=aircraft(2,20,0,1852,3048,"Wing")
local denied=aircraft(3,30,0,4000,500,"Rejected")
local enemy=aircraft(4,40,0,200,500,"Red",1)
roster={pilot,wing,wing,denied}
local live={[1]={plane=pilot},[2]={plane=wing},[3]={plane=denied,denied="满员"},[4]={plane=enemy}}
local Tower=dofile("tests/source.lua").module("Tower")
Tower.update(live,fields,100)
missionCommands={
    addSubMenuForGroup=function(g,name,parent)
        assert(not menus[g] and name=="机场与空中管制" and not parent)
        menus[g]={}
        added=added+1
        return {name}
    end,
    addCommandForGroup=function(g,name,path,fn,arg)
        assert(path[1]=="机场与空中管制" and not menus[g][name])
        menus[g][name]=function() fn(arg); return replies[#replies] end
    end,
    removeItemForGroup=function(g,path)
        assert(menus[g] and path[1]=="机场与空中管制")
        menus[g]=nil
        removed=removed+1
    end
}
Tower.update(live,fields,100)
Tower.update(live,fields,105)
assert(added==2 and removed==0 and not menus[30] and not menus[40] and #replies==0)
local m=menus[10]
Carrier={report=function(side) blue(side); return "甲板" end}
Carrier.request=function(side) blue(side); return "Positioning" end
assert(m["Carrier Status"]()=="甲板")
assert(m["Request Carrier Recovery"]()=="Positioning")
Sectors=dofile("data/airspace.lua")
local sectors=m["防空巡逻航线与高度"]
assert(sectors():find("暂无"))
home.patrol={owner=2,call="Enfield11",phase="巡逻",center={x=42000,z=0},
    orbit={params={altitude=4267,point={x=42000,y=-21000},point2={x=42000,y=21000}}}}
red.patrol={owner=1}
local routes=sectors()
assert(routes:find("090°/270°") and routes:find("42 km") and routes:find("4267 m") and not routes:find("敌场"))
home.patrol.reason="换班"
assert(sectors():find("暂无"))
local field=m["最近机场与进离场"]
local report=m["报告准备滑行或进场"]
assert(report():find("离场 Shell11") and home.request.untilTime==345)
assert(report():find("已有玩家") and home.request.untilTime==345)
pilot.pos.y=0
Tower.update(live,fields,105)
assert(not home.request and report():find("离场") and home.request.untilTime==285)
pilot.pos.y=2000
Tower.update(live,fields,105)
assert(not home.request)
local msg=field()
assert(msg:find("UGTB") and msg:find("138.000 / 267.000") and msg:find("进场中") and not msg:find("敌场"))
home.closed=true
msg=field()
assert(msg:find("本场 跑道关闭") and msg:find("UG24") and msg:find("000°") and msg:find("10.0 NM"))
alt.closed=true
assert(field():find("暂无开放"))
local near=aircraft(5,50,5000,0,2000,"Approach")
near.velocity.x=-100
local high=aircraft(6,60,3000,0,9000,"Higher")
high.velocity.x=-100
flights[{owner=2,units={near,high,aircraft(7,70,50000,0,3000,"Far"),aircraft(8,80,0,30,0,"Ground")}}]=true
flights[{owner=1,units={enemy}}]=true
msg=m["附近友机与接近提示"]()
assert(msg:find("友机 3 架") and msg:find("注意间隔  Approach") and not msg:find("注意间隔  Higher"))
assert(msg:find("090°") and msg:find("3048 m / 10000 ft") and not msg:find("Red") and not msg:find("Rejected"))
coord={LOtoLL=function() return 41,44 end,LLtoLO=function() return {x=0,z=1} end}
assert(m["附近友机与接近提示"]():find("Wing  真方位 000°"))
assert(m["加油区与值班机"]()=="加油" and m["预警机值班与频率"]()=="预警")
local n=#replies
pilot.alive=false
field()
Tower.update(live,fields,110)
assert(removed==1 and not menus[10] and #replies==n)
pilot.alive=true
Tower.update(live,fields,115)
field()
assert(added==3 and #replies==n)
live[5]={plane=aircraft(5,10,0,0,0,"Rejected"),denied="满员"}
Tower.update(live,fields,120)
assert(not menus[10] and removed==2)
Tower.update({},fields,125)
assert(not next(menus) and removed==3)
local register=missionCommands.addCommandForGroup
local warning
env.warning=function(msg) warning=msg end
missionCommands.addCommandForGroup=function() error("missing group") end
Tower.update({[1]=live[1]},fields,130)
assert(warning:find("missing group") and menus[10])
missionCommands.addCommandForGroup=register
Tower.update({[1]=live[1]},fields,160)
assert(removed==4 and menus[10]["加油区与值班机"]()=="加油")
print("PASS: group-only F10 tower, diversion, friendly convergence, support and slot cleanup")
