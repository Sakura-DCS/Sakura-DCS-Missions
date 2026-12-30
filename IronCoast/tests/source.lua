-- The manifest uses an ordered JSON array of simple relative module paths.
local function read(path)
    local f=assert(io.open(path,"rb"))
    local text=f:read("*a")
    f:close()
    return text
end
local paths,order={},{}
local list=assert(read("campaign.json"):match('"modules"%s*:%s*%[(.-)%]'))
for path in list:gmatch('"([^"]+)"') do
    local name=assert(path:match("([%w_]+)$"))
    assert(not paths[name],"duplicate module: "..name)
    paths[name]=path..".lua"
    order[#order+1]=paths[name]
end
local function loadModule(name)
    local path=assert(paths[name],"unknown module: "..name)
    return assert(loadstring(read(path).."\nreturn "..name,"@"..path))()
end
local function combined()
    local scripts={}
    for i,path in ipairs(order) do scripts[i]=read(path) end
    return table.concat(scripts,"\n").."\n"
end
return {module=loadModule,combined=combined}
