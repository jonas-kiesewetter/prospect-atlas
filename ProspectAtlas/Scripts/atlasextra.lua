-- Prospect Atlas | Apache-2.0 | Optional local metadata. No changes to saves.
local E={}
local layers={
    {"potential","Mögliche Exoten","?",{207,152,232}},
    {"drop","Landezonen","L",{145,206,244}},
    {"imported","Eigene Orte","I",{136,244,197}}}
E.icons={
    potential={"Icons/MapIcons/Icon_Map_Meta",layers[1][4]},
    drop={"Icons/MapIcons/Icon_Map_Dropship",layers[2][4]},
    imported={"Icons/MapIcons/T_Icon_Map_Beacon",layers[3][4]},
    crate={"Icons/MapIcons/Icon_Map_Crate",{255,205,127}},
    danger={"Icons/MapIcons/ICON_MAPBeacon_danger",{255,114,99}},
    resource={"Icons/MapIcons/ICON_MAPBeacon_mine",{133,224,233}},
    animal={"Icons/MapIcons/T_ICON_Bear",{241,161,96}},
    camp={"Icons/MapIcons/ICON_MAPBeacon_Camp",{255,220,116}},
    food={"Icons/MapIcons/ICON_MAPBeacon_Food",{212,235,111}},
    fish={"Icons/MapIcons/T_Icon_Map_NPC_Fisher",{105,203,255}},
    wood={"Icons/MapIcons/ICON_MAPBeacon_Log",{224,188,140}},
    plant={"Icons/MapIcons/ICON_MAPBeacon_Fruit",{137,230,130}}}

function E.register(J)
    for _,g in ipairs(layers) do
        if not J.by[g[1]] then
            J.groups[#J.groups+1]=g
            J.by[g[1]]=g
        end
    end
end

local function read(path,cb)
    local f=io.open(path,"rb")
    if not f then return end
    local bytes=f:seek("end")
    if not bytes or bytes>4194304 then f:close();return end
    f:seek("set",0)
    for line in f:lines() do
        line=line:gsub("\r$","")
        if #line<=2048 and utf8.len(line) and not line:find("[%z\1-\8\10-\31]") then
            local r={}
            for s in (line.."\t"):gmatch("([^\t]*)\t") do r[#r+1]=s end
            if #r==12 then cb(r) end
        end
    end
    f:close()
end

local function tier(n)
    return n<25 and 1 or n<35 and 2 or n<55 and 3 or 4
end

local function id(kind,x,y) return kind..":"..x..":"..y end
local function integer(s)
    if #s<=9 and s:match("^%-?%d+$") then return tonumber(s) end
end

-- Run after terrain.tsv and world.tsv, before restoring favourites / navigation.
function E.load(j)
    for _,g in ipairs(layers) do j.filters[g[1]]=false end
    local actual={}
    for _,p in ipairs(j.points) do
        if p.kind=="exotic" then actual[#actual+1]=p end
    end
    local function ingest(r)
        if r[1]~=j.map then return end
        local k,x,y,z=r[3],integer(r[4]),integer(r[5]),integer(r[6])
        if not (x and y and z and x>=j.m.minX and y>=j.m.minY and x<j.m.maxX and y<j.m.maxY) then return end
        local key=id(k,x,y)
        local p=j.idx[key]
        if k=="cave" then
            if not p or p.entrances then return end
            local n,e=integer(r[11]),integer(r[12])
            if not e or e<1 or e>32 or (n and (n<0 or n>10000)) then return end
            p.entrances,p.nodes,p.tier=e,n,n and tier(n)
            p.desc=p.desc.." · "..r[10]..(p.tier and (" · Stufe "..p.tier) or "")
        else
            if p then return end
            if k=="potential" then
                -- Match only a rounding difference (2 cm) against this world's deposits.
                for _,a in ipairs(actual) do
                    if (a.x-x)^2+(a.y-y)^2<=4 then j.idx[key]=a;return end
                end
            end
            p=j:add(k,x,y,z,r[7],r[10])
            if not p then return end
            p.name=r[8]
            if k=="imported" then
                p.iconKind=E.icons[r[7]] and r[7] or "imported"
                p.raw,p.color=p.iconKind,E.icons[p.iconKind][2]
            end
        end
        p.detail=r[9]
        p.desc=p.desc.." · "..p.detail
    end
    read(j.dir.."/extra.tsv",function(r)
        if r[2]=="*" and (r[3]=="potential" or r[3]=="drop" or r[3]=="cave") then ingest(r) end
    end)
    -- Only merge a speculative entrance where the optional export also confirms it.
    -- Keep old IDs addressable while the journal loads.
    for i=#j.points,1,-1 do
        local p=j.points[i]
        if p.kind=="possible" then
            local cave=j.idx[id("cave",math.floor(p.x),math.floor(p.y))]
            if cave and cave.entrances and cave.z==p.z then
                j.idx[p.id]=cave
                table.remove(j.points,i)
                j.count.possible=j.count.possible-1
            end
        end
    end
    read(j.dir.."/imports.tsv",function(r)
        if r[2]==j.prospect and r[3]=="imported" then ingest(r) end
    end)
end
return E
