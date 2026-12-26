-- SPDX-License-Identifier: Apache-2.0
-- Read only. Track regular cave voxels separately from deep mining deposits.
local V={}
local states={NotMined=1,PartiallyMined=2,FullyMined=3}
local mineral={Metal="Eisen",Gold="Gold",Stone="Stein",Bauxite="Aluminium",Copper="Kupfer",
    Silica="Silizium",Oxite="Oxit",Sulfur="Schwefel",Ice="Eis",Titanium="Titan",
    Platinum="Platin",Coal="Kohle",Exotic="Exoten",Salt="Salz",Limestone="Kalkstein",
    Lithium_Ore="Lithium",Ruby_Ore="Rubin",Lead="Blei",Frozen_Ore="Gefroren"}
V.caveLabel={[0]="Ungeprüft","Voll","Teilweise","Leer"}
V.blockLabel={[0]="Unbekannt","Vorhanden","Teilweise","Abgebaut"}
local function valid(n) return n and n>=1 and n<=3 and n%1==0 end
local function cell(x,y) return math.floor(x/6000)*1000+math.floor(y/6000) end
local function refresh(group)
    local done,partial,full=0,0,0
    local types={}
    for _,v in ipairs(group.list) do
        local state=v.manual or v.auto
        if state==3 then done=done+1 elseif state==2 then partial=partial+1 elseif state==1 then full=full+1 end
        if v.ore and state~=3 then types[v.ore]=true end
    end
    local n=#group.list
    local computed=0
    if n>0 and done==n and group.complete then computed=3
    elseif done+partial>0 then computed=2
    elseif n>0 and full==n and group.complete then computed=1 end
    group.state=group.manual or computed
    group.done,group.partial,group.full=done,partial,full
    local keywords={}
    for key in pairs(types) do keywords[#keywords+1]=mineral[key] end
    table.sort(keywords)
    for _,p in ipairs(group.points) do
        p.empty=group.state==3
        p.stock=V.caveLabel[group.state]
        p.desc=p.baseDesc.." · "..p.stock.." "..table.concat(keywords," ")
        p.searchStatus=nil
    end
end
local function loadRows(j)
    local f=io.open(j.dir.."/veins.tsv","r")
    if not f then return end
    local a=j.veins
    for line in f:lines() do
        local id,i,name,x,y,z=line:match("^([BGRY]%-%d+)\t(%d+)\t(BP_Voxel_GEN_0[1-5]%d+_GENERATED_%d+)\t([%d%.%-]+)\t([%d%.%-]+)\t([%d%.%-]+)\r?$")
        local g=a.groups[id]
        i,x,y,z=tonumber(i),tonumber(x),tonumber(y),tonumber(z)
        if g and i and i<=256 and i==#g.list+1 and not a.by[name] and x and y and z and
                math.abs(x)<403200 and math.abs(y)<403200 and math.abs(z)<403200 then
            local v={key=name,x=x,y=y,z=z,id=i,g=g}
            a.by[name]=v
            g.list[i]=v
            local k=cell(x,y)
            if not a.grid[k] then a.grid[k]={} end
            table.insert(a.grid[k],v)
        end
    end
    f:close()
end
function V.load(j)
    local a={groups={},by={},grid={},memory={},queue={},frame=0}
    j.veins=a
    for _,p in ipairs(j.points) do
        if p.kind=="cave" then
            local key=p.raw~="-" and ((p.entrances or 1)>1 and "multi:"..p.raw or p.raw:match("^[BGRY]%-%d+$")) or p.id
            local group=a.groups[key]
            if not group then group={key=key,list={},points={}};a.groups[key]=group end
            p.cave,p.baseDesc=group,p.desc
            table.insert(group.points,p)
        end
    end
    if j.map=="Terrain_016" then loadRows(j) end
    for _,group in pairs(a.groups) do
        group.complete=#group.list>0 and group.points[1].nodes==#group.list
    end
end
function V.restore(j,r)
    local a=j.veins
    local g=a.groups[r[2]]
    local v=a.by[r[2]]
    local s=tonumber(r[3])
    if r[1]=="stock" and g and valid(s) then g.manual=s
    elseif r[1]=="block" and v then
        local state,stamp=tonumber(r[4]),tonumber(r[5])
        if valid(s) then v.manual=s end
        if valid(state) and stamp and stamp>0 then v.auto,v.time,v.source=state,stamp,"Verlauf" end
        if mineral[r[6]] then v.ore=r[6] end
        a.memory[v]=true
    end
end
function V.write(j,lines)
    for key,g in pairs(j.veins.groups) do
        if g.manual then lines[#lines+1]=table.concat({"stock",key,g.manual},"\t") end
    end
    for v in pairs(j.veins.memory) do
        if v.manual or v.auto or v.ore then
            lines[#lines+1]=table.concat({"block",v.key,v.manual or 0,v.auto or 0,v.time or 0,v.ore or "-"},"\t")
        end
    end
end
-- A watcher may atomically replace this small snapshot after an autosave.
local function snapshot(j)
    if j.map~="Terrain_016" then return false end
    local a=j.veins
    local f=io.open(j.dir.."/mined.tsv","r")
    if not f then return false end
    local header=f:read("*l") or ""
    local id,time=header:match("^Terrain_016\t([^\t]+)\t(%d+)\r?$")
    local stamp=tonumber(time)
    if id~=j.prospect or not stamp or stamp<=(a.stamp or 0) then f:close();return false end
    a.stamp=stamp
    local changed={}
    for line in f:lines() do
        local key,num=line:match("^([%w_]+)\t([23])\r?$")
        local v=a.by[key]
        if v and stamp>(v.time or 0) then
            v.auto,v.time,v.source=tonumber(num),stamp,"Spielstand"
            v.recheck=nil
            changed[v.g]=true
            a.memory[v]=true
        end
    end
    f:close()
    for g in pairs(changed) do refresh(g) end
    return next(changed)~=nil
end
function V.import(j,data)
    if not data or data.map~=j.map or data.prospect~=j.prospect then return false end
    local a,changed=j.veins,{}
    a.auto=true
    for name,row in pairs(data.blocks) do
        local v=a.by[name]
        if v and v.source~="Live" and (v.time or 0)<=data.stamp
          and (v.x-row.x)^2+(v.y-row.y)^2+(v.z-row.z)^2<1 then
            if v.auto~=row.state or v.source~="Spielstand" then
                v.auto,v.time,v.source=row.state,data.stamp,"Spielstand"
                v.recheck=nil
                changed[v.g]=true
                a.memory[v]=true
            end
        end
    end
    for g in pairs(changed) do refresh(g) end
    return next(changed)~=nil
end
function V.finish(j,auto)
    if auto then V.import(j,auto) else snapshot(j) end
    for _,g in pairs(j.veins.groups) do refresh(g) end
end
function V.set(j,item,state)
    if not item or (state and state~=0 and not valid(state)) then return end
    item.manual=state~=0 and state or nil
    if item.g then j.veins.memory[item]=true end
    refresh(item.g or item)
end
function V.distance(v,p)
    return math.sqrt((v.x-p.x)^2+(v.y-p.y)^2+(p.z and (v.z-p.z)^2 or 0))/100
end
function V.page(g,info)
    local rows={}
    for i,v in ipairs(g.list) do rows[i]=v end
    table.sort(rows,function(v,w)
        local d,e=V.distance(v,info),V.distance(w,info)
        return d<e or (d==e and v.id<w.id)
    end)
    return rows
end
function V.label(v) return mineral[v.ore] or "Block" end
local function enum()
    local t={}
    local e=StaticFindObject("/Script/Icarus.EVoxelMinedState")
    if not e or not e:IsValid() then return end
    e:ForEachName(function(name,value)
        local key=name:ToString():match("([^:]+)$")
        if states[key] and type(value)=="number" then t[value]=states[key] end
    end)
    if next(t) then return t end
end
local function inspect(v,values)
    if not v.path then
        local tile=string.format("T016_Generated_x%d_y%d",math.floor((v.x+403200)/100800),7-math.floor((v.y+403200)/100800))
        v.path="/Game/Maps/Terrain_016_OLY/Sublevels/Generated/"..tile.."."..tile..":PersistentLevel."..v.key
    end
    local obj=StaticFindObject(v.path)
    if not obj or not obj:IsValid() then return end
    local pos=obj:K2_GetActorLocation()
    if not pos or (pos.X-v.x)^2+(pos.Y-v.y)^2+(pos.Z-v.z)^2>25^2 then return end
    local state=values[obj:GetVoxelMinedState()]
    if not state then return end
    local ore=v.ore
    if not ore and not v.tried then
        local ok,k=pcall(function()return obj.VoxelSetupRow.RowName:ToString() end)
        if ok and k and k~="None" then
            local base=k:gsub("_Normal$",""):gsub("_Dense$","")
            if mineral[base] then ore=base end
            v.tried=true
        end
    end
    return state,ore
end
local function gather(a,p)
    local q={}
    local k=cell(p.x,p.y)
    for dx=-1,1 do for dy=-1,1 do
        local r=a.grid[k+dx*1000+dy]
        if r then for _,v in ipairs(r) do
            local d=V.distance(v,p)
            if d<=60 then q[#q+1]=v end
        end end
    end end
    table.sort(q,function(v,w) return V.distance(v,p)<V.distance(w,p) end)
    a.queue,a.next=q,1
end
function V.flush(j,log)
    local a=j and j.veins
    if a and a.pending then
        if j:save() then a.pending=nil
        else a.pending=a.frame+300;log("vein journal write failed") end
    end
end
function V.update(j,p,log)
    local a=j.veins
    if not a or not next(a.grid) then return false end
    a.frame=a.frame+1
    local n=a.frame
    local changed=not a.auto and n%240==0 and snapshot(j) or false
    if not a.values and (n==1 or n%600==0) then
        local ok,t=pcall(enum)
        if ok and t then a.values=t;log("voxel enum resolved")
        elseif n==1 then log("voxel enum unavailable, save and manual states active") end
    end
    if a.pending and n>=a.pending then V.flush(j,log) end
    if not a.values or not p.z then return changed end
    if (not a.next or a.next>#a.queue) and (not a.last or n-a.last>=18) then
        gather(a,p);a.last=n
    end
    for _=1,4 do
        local v=a.queue[a.next]
        if not v then break end
        a.next=a.next+1
        if V.distance(v,p)<=60 then
            local ok,state,ore=pcall(inspect,v,a.values)
            if not ok or not state then v.recheck=nil
            else
                if not a.proven then log("voxel live state received");a.proven=true end
                -- A partially initialized actor may momentarily return NotMined.
                -- A downgrade requires repeated direct readings over two seconds.
                if v.auto and state<v.auto then
                    if v.restate~=state or not v.recheck or not v.seen or os.time()-v.seen>1 then v.recheck,v.restate=os.time(),state end
                    if os.time()-v.recheck<2 then state=nil end
                else v.recheck=nil end
                v.seen=os.time()
                if state then
                    v.recheck=nil
                    if state~=v.auto or ore~=v.ore then
                        if state==3 then log("voxel exhausted "..v.g.key.." #"..v.id) end
                        v.auto,v.time,v.ore=state,os.time(),ore
                        a.memory[v]=true
                        a.pending=a.pending or n+60
                        refresh(v.g)
                        changed=true
                    end
                    if v.source~="Live" then changed=true end
                    v.source="Live"
                end
            end
        end
    end
    return changed
end
return V

