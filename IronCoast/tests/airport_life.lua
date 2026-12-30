BLUE=2
local groups,fields,players={},{},{}
local blocked,obstacle,failAt,warnings=false,false,nil,0
env={warning=function() warnings=warnings+1 end}
country={id={USA=2}}
Group={Category={GROUND=2}}
Object={Category={SCENERY=1,STATIC=2,UNIT=3}}
world={VolumeType={SPHERE=1},searchObjects=function(category,volume,visit)
    if category==obstacle then visit({}) end
end}
land={SurfaceType={LAND=1},getHeight=function() return 0 end,
    getSurfaceType=function(p)
        if blocked and math.abs(p.x-15)<1 then return 4 end
        return 1
    end}
coalition={addGroup=function(nation,category,data)
    assert(nation==2 and category==2 and data.hidden)
    if #groups+1==failAt then return nil end
    local g={units={},options={}}
    groups[#groups+1]=g
    function g:isExist() return not self.dead end
    function g:destroy() self.dead=true end
    function g:getController() return self end
    function g:setOption(k,v) self.options[k]=v end
    function g:setCommand(c) self.invisible=c.id=="SetInvisible" and c.params.value end
    function g:setTask(task) self.route=task.params.route.points end
    function g:getUnits() return self.units end
    for i,u in ipairs(data.units) do
        assert(u.type=="Soldier M4" or u.type=="M 818")
        g.units[i]={x=u.x,z=u.y,getPoint=function(self) return self end}
    end
    return g
end}
for i=1,4 do
    local center={x=(i-1)*20000,y=0,z=0}
    fields[i]={owner=BLUE,base={getPoint=function() return center end},
        stands={{x=center.x,z=240},{x=center.x,z=-240}},
        nativeStrips={{course=0,length=2500,width=45,position=center}}}
    players[i]=center
end
local life=dofile("tests/source.lua").module("AirportLife")
local function tick(t,points) life.update(fields,points or players,t) end
tick(0,{})
tick(5,{{x=0,y=5000,z=0}})
blocked=true
tick(10,{players[1]})
blocked,obstacle=false,3
tick(20,{players[1]})
obstacle=false
assert(#groups==0)
fields[1].lifeIndex=0
tick(30)
assert(#groups==3 and #groups[1].units==2)
tick(35)
tick(40)
tick(45)
assert(#groups==9 and groups[1].options[0]==4 and groups[1].options[8]==0 and groups[1].invisible)
assert(not groups[1].route)
for i=2,3 do
    local r=groups[i].route
    assert(#r==2 and r[1].y>390 and r[1].y==r[2].y and math.abs(r[1].x-r[2].x)==60)
    groups[i].units[1].x=r[2].x
end
tick(50)
assert(groups[2].route[2].x>29 and groups[3].route[2].x>29)
groups[3].units[1].z=300
fields[2].closed=true
fields[3].owner=1
tick(55)
for i=1,9 do assert(groups[i].dead) end
assert(#groups==12)
tick(60,{{x=60000,y=0,z=405}})
assert(groups[12].dead)
fields[1].lifeIndex=0
failAt=15
tick(130,{players[1]})
assert(warnings==1 and groups[13].dead and groups[14].dead)
fields[1].lifeIndex=0
failAt=nil
tick(200,{players[1]})
tick(205,{{x=5000,y=0,z=0}})
assert(#groups==17 and not groups[17].dead)
tick(210,{})
assert(groups[17].dead and warnings==1)
-- A neighbouring runway or parking spot can veto an otherwise clear post.
local adjacent={base=fields[1].base,owner=1,stands={},
    nativeStrips={{position={x=0,z=405},course=math.pi/2,length=1500,width=45}}}
fields[5]=adjacent
fields[1].lifeIndex=0
tick(300,{players[1]})
adjacent.nativeStrips={}
adjacent.stands={{x=50,z=405}}
fields[1].lifeIndex=0
tick(310,{players[1]})
fields[5]=nil
fields[1].nativeStrips={}
tick(320,{players[1]})
assert(#groups==17 and warnings==1)
print("PASS: perimeter terrain, obstacles, cap, reversal, deviation, proximity, rollback and cleanup")
