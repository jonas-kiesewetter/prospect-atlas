-- Prospect Atlas | Apache-2.0 | Offline point catalogue and per-prospect journal.
local Lang=require("atlaslang")
local J={}
J.__index=J
J.groups={
 {"mission","Missionen","!",{255,173,54}},
 {"pin","Wegpunkte","P",{255,197,75}},
 {"cave","Höhleneingänge","H",{103,227,255}},
 {"possible","Mögliche Eingänge","?",{169,185,194}},
 {"ore","Tiefenerz","E",{239,185,141}},
 {"under","Erz in Höhlen","U",{181,148,255}},
 {"exotic","Exoten","X",{248,118,233}},
 {"oil","Öl-Geysire","Ö",{241,151,72}},
 {"enzyme","Enzym-Geysire","G",{171,240,126}},
 {"base","Gebäude","B",{121,229,185}},
 {"pod","Landekapsel","L",{239,221,163}},
 {"machine","Anlagen","A",{255,185,101}},
 {"bed","Bett","Z",{255,243,210}}}
local groups={}
for _,g in ipairs(J.groups) do groups[g[1]]=g end
J.by=groups
local Extra=require("atlasextra")
local V=require("atlasveins")
local Symbols=require("atlassymbols")
Extra.register(J)
J.states={"Offen","Besucht","In Arbeit","Erledigt"}
J.ores={Iron="Eisen",Gold="Gold",Platinum="Platin",Oxite="Oxit",Copper="Kupfer",Aluminium="Aluminium",
    Coal="Kohle",Sulfur="Schwefel",Salt="Salz",Titanium="Titan",Stone="Stein",Limestone="Kalkstein",
    Obsidian="Obsidian",Silicon="Silizium",Scoria="Schlacke",Exotic="Exoten"}
local function fold(s)
    -- string.lower over an entire UTF-8 string corrupts multibyte characters
    -- when the host process uses a legacy Windows locale.
    return (s:gsub("[A-Z]",string.lower):gsub("Ä","ä"):gsub("Ö","ö"):gsub("Ü","ü"))
end
-- Accept either language even when the visible UI is switched at runtime.
local oreKeys={aluminum="Aluminium",sulphur="Sulfur",silica="Silicon",bauxite="Aluminium"}
for raw,label in pairs(J.ores) do
    oreKeys[fold(raw)]=raw
    oreKeys[fold(label)]=raw
    oreKeys[fold(Lang.english(label))]=raw
end
local function compareOres(a,b)
    local x,y=fold(Lang.data(J.ores[a] or a)),fold(Lang.data(J.ores[b] or b))
    if x==y then return a<b end
    return x<y
end
function J:sortOres() table.sort(self.oreList,compareOres) end
local function clean(s) return (tostring(s or ""):gsub("[%c]"," "):gsub("%s+"," "):match("^%s*(.-)%s*$")) end
local function read(path,cb)
    local f=io.open(path,"r")
    if not f then return false end
    for line in f:lines() do
        local r={}
        for val in (line:gsub("\r$","").."\t"):gmatch("(.-)\t") do r[#r+1]=val end
        cb(r)
    end
    f:close()
    return true
end
function J.cell(m,x,y)
    local i=math.floor((x-m.minX)/50400)
    local j=math.floor((y-m.minY)/50400)
    if i<0 or j<0 or i>25 or x>=m.maxX or y>=m.maxY then return "–" end
    return string.char(65+i)..(j+1)
end
function J.dist(a,b) return math.floor(math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)/100+.5) end
function J:add(kind,x,y,z,value,desc,id)
    local group=groups[kind]
    if not (group and x and y and x>=self.m.minX and y>=self.m.minY and x<=self.m.maxX and y<=self.m.maxY) then return end
    id=id or (kind..":"..math.floor(x)..":"..math.floor(y))
    if self.idx[id] then return self.idx[id] end
    local cell=J.cell(self.m,x,y)
    local name=({pin="Wegpunkt",cave="Höhle",possible="Eingang?",ore="Erz",under="Höhlenerz",oil="Öl",enzyme="Enzym",base="Gebäude"})[kind] or group[2]
    local p={id=id,kind=kind,x=x,y=y,z=z,cell=cell,desc=desc or "-",raw=value or "-",status=1,note="",color=group[4],code=group[3]}
    p.name=name..(value and value~="-" and (" · "..(J.ores[value] or value)) or "")
    self.idx[id]=p
    self.points[#self.points+1]=p
    self.count[kind]=(self.count[kind] or 0)+1
    if kind=="ore" then
        local all=self.surface["*"]
        all[#all+1]=p
        if p.raw~="-" and p.raw:match("^[%w_]+$") then
            local bucket=self.surface[p.raw]
            if not bucket then
                bucket={}
                self.surface[p.raw]=bucket
                self.oreList[#self.oreList+1]=p.raw
                table.sort(self.oreList,compareOres)
            end
            bucket[#bucket+1]=p
            self.oreCounts[p.raw]=#bucket
        end
    end
    return p
end
-- Keep the regular layer selections intact while the exclusive filter is active.
-- Like other journal edits this is committed to disk by the caller's save().
function J:setOreOnly(raw)
    if raw~=nil and not self.surface[raw] then return false end
    if raw then
        if not self.regularFilters then
            self.regularFilters=self.filters
            self.filters={}
        end
        for _,g in ipairs(J.groups) do self.filters[g[1]]=g[1]=="ore" end
        self.query,self.stars,self.openOnly="",false,false
    elseif self.regularFilters then
        self.filters,self.regularFilters=self.regularFilters,nil
        self.query,self.stars,self.openOnly="",false,false
    end
    self.oreOnly=raw
    return true
end
function J.new(dir,map,m,prospect,auto)
    if auto and (auto.map~=map or auto.prospect~=prospect) then auto=nil end
    local self=setmetatable({points={},idx={},m=m,prospect=prospect,dir=dir,count={},filters={},query="",map=map,
        oreCounts={},oreList={},surface={["*"]={}},oreSearch=false},J)
    for _,g in ipairs(J.groups) do self.filters[g[1]]=g[1]~="possible" and g[1]~="ore" and g[1]~="under" end
    for _,part in ipairs(auto and {"terrain"} or {"terrain","world"}) do
        read(dir.."/"..part..".tsv",function(r)
            if #r==8 and r[1]==map and ((part=="terrain" and r[2]=="*") or r[2]==prospect) then
                self:add(r[3],tonumber(r[4]),tonumber(r[5]),tonumber(r[6]),r[7],r[8])
            end
        end)
    end
    if auto then
        local entrances={}
        for _,p in ipairs(self.points) do
            if p.kind=="cave" then entrances[#entrances+1]=p end
        end
        for _,r in ipairs(auto.points) do
            local surveyed=false
            if r[1]=="cave" then
                for _,p in ipairs(entrances) do
                    if (p.x-r[2])^2+(p.y-r[3])^2<1250^2 then surveyed=true;break end
                end
            end
            if not surveyed then self:add(table.unpack(r)) end
        end
    end
    Extra.load(self)
    V.load(self)
    self.filters.machine=false
    require("atlasmachines").load(self,auto)
    for _,p in ipairs(self.points) do
        if p.tier then p.color=({{166,212,202},{105,202,255},{255,199,80},{255,130,178}})[p.tier] end
    end
    self.relief=true
    local hex=prospect:gsub(".",function(c)return string.format("%02x",c:byte())end)
    self.path=dir.."/atlas_"..map.."_"..hex..".tsv"
    local selectedOre
    local function parse(r)
        if r[1]=="stock" or r[1]=="block" then V.restore(self,r)
        elseif r[1]=="target" then self.target=r[2]
        elseif r[1]=="oreOnly" then selectedOre=r[2]
        elseif r[1]=="relief" then self.relief=r[2]~="0"
        elseif r[1]=="symbol" then
            local p=self.idx[r[2]]
            local index=tonumber(r[4])
            if p and r[3] and #r[3]<=6 and r[3]:match("^[0-9a-f]+$") and index and Symbols.colors[index] then
                p.symbol,p.palette=r[3],index
            end
        elseif r[1]=="view" then
            self.grid=r[2]~="0"
            local z=tonumber(r[3])
            if z and z>=1 and z<=160 then self.zoom=z end
        elseif r[1]=="show" and groups[r[2]] then self.filters[r[2]]=r[3]=="1"
        elseif #r==8 and r[1]=="mark" then
            local p=self.idx[r[2]]
            if not p and r[2]:match("^machine:%-?%d+:%-?%d+$") then
                p=self:add("machine",tonumber(r[3]),tonumber(r[4]),tonumber(r[5]),"drill","Zuletzt gesehen",r[2])
                if p then p.name="Anlage";p.detail="Zuletzt gesehen";self.machines[#self.machines+1]=p end
            end
            if not p and r[2]:match("^pin:") then p=self:add("pin",tonumber(r[3]),tonumber(r[4]),tonumber(r[5]),nil,nil,r[2]) end
            if p then
                p.status=J.states[tonumber(r[6])] and tonumber(r[6]) or 1
                if r[7]~="" then p.note=r[7] end
                p.star=p.star or r[8]=="1"
            end
        end
    end
    if not read(self.path,parse) then read(self.path..".bak",parse) end
    V.finish(self,auto)
    self.target=self.idx[self.target] and self.idx[self.target].id
    if selectedOre then self:setOreOnly(selectedOre) end
    return self
end
function J:save()
    local path=self.path
    local f=io.open(path..".new","w")
    if not f then return false end
    local active=self.idx[self.target]
    local lines={"target\t"..(active and not active.mission and self.target or ""), "view\t"..(self.grid==false and "0" or "1").."\t"..(self.zoom or 5)}
    lines[#lines+1]="relief\t"..(self.relief and "1" or "0")
    local regular=self.regularFilters or self.filters
    for _,g in ipairs(J.groups) do lines[#lines+1]="show\t"..g[1].."\t"..(regular[g[1]] and "1" or "0") end
    if self.oreOnly then lines[#lines+1]="oreOnly\t"..self.oreOnly end
    for _,p in ipairs(self.points) do
        if not p.mission and (p.kind=="pin" or p.kind=="machine" and (p.symbol or self.target==p.id) or p.status~=1 or p.note~="" or p.star) then
            lines[#lines+1]=table.concat({"mark",p.id,p.x,p.y,p.z or 0,p.status,clean(p.note),p.star and 1 or 0},"\t")
        end
        if not p.mission and p.symbol then lines[#lines+1]=table.concat({"symbol",p.id,p.symbol,p.palette or 1},"\t") end
    end
    V.write(self,lines)
    local wrote=f:write(table.concat(lines,"\n"),"\n")
    if not f:close() or not wrote then return false end
    local old=io.open(path,"r")
    if old then
        old:close()
        os.remove(path..".bak")
        if not os.rename(path,path..".bak") then return false end
    end
    if not os.rename(path..".new",path) then
        if old then os.rename(path..".bak",path) end
        return false
    end
    return true
end
function J:remove(p)
    if not p or p.kind~="pin" then return end
    for i,v in ipairs(self.points) do if v==p then table.remove(self.points,i); break end end
    self.idx[p.id]=nil
    if self.target==p.id then self.target=nil end
    self.count.pin=self.count.pin-1
end
-- Parse once per keystroke. Tokens are intersected, and coordinates are exact
-- so K1 cannot accidentally select K10 to K16.
local function searchTerms(q)
    local terms={}
    local query=fold(q):gsub("%f[%a]deep%s+ores?%f[%A]","tiefenerz")
        :gsub("%f[%a]cave%s+ores?%f[%A]","höhlenerz")
    for word in query:gmatch("%S+") do
        local token={}
        if word:match("^[a-z]%d%d?$") then token.cell=word:upper()
        elseif word=="tiefenerz" or word=="tiefenerze" then token.kind="ore"
        elseif word=="höhlenerz" or word=="höhlenerze" or word=="hoehlenerz" then token.kind="under"
        elseif oreKeys[word] then token.raw=oreKeys[word]; token.word=word
        else token.word=word end
        terms[#terms+1]=token
    end
    return terms
end
local function searchable(p)
    if p.searchSymbol~=p.symbol or p.searchNote~=p.note or p.searchStatus~=p.status then
        p.searchNote,p.searchStatus,p.searchSymbol=p.note,p.status,p.symbol
        local icon=Symbols.by[p.symbol]
        local group,state=groups[p.kind][2],J.states[p.status]
        local name,desc="",""
        if p.kind~="imported" then name,desc=Lang.english(p.name),Lang.english(p.desc) end
        p.searchText=fold(table.concat({p.cell,group,Lang.english(group),p.name,name,p.raw,
            p.note,p.desc,desc,state,Lang.english(state),icon and icon.lookup or ""}," "))
    end
    return p.searchText
end
function J:matches(p)
    if self.oreOnly and (p.kind~="ore" or (self.oreOnly~="*" and p.raw~=self.oreOnly)) then return false end
    if self.stars and not p.star then return false end
    if self.openOnly and (p.status==4 or p.empty) then return false end
    if self.query~="" then
        if self.lastQuery~=self.query then
            self.terms=searchTerms(self.query)
            self.lastQuery=self.query
        end
        if self.oreSearch and #self.terms>0 and p.kind~="ore" then return false end
        for _,t in ipairs(self.terms) do
            if t.cell then
                if p.cell~=t.cell then return false end
            elseif t.kind then
                if p.kind~=t.kind then return false end
            elseif t.raw and (p.kind=="ore" or p.kind=="under") then
                if t.raw~=p.raw then return false end
            elseif not searchable(p):find(t.word,1,true) then return false end
        end
        if #self.terms>0 then return true end
    end
    return self.oreOnly~=nil or self.filters[p.kind] or self.target==p.id or p.star
end
function J:mini(info)
    local function send(p,target)
        local poi=p.kind~="pin" and not target
        local label=p.note~="" and p.note or (target and (p.kind=="ore" or p.kind=="under")
            and J.ores[p.raw] and Lang.data(J.ores[p.raw])) or Lang.name(p)
        local stop=utf8.offset(label,13)
        if stop then label=label:sub(1,stop-1) end
        local w={x=p.x,y=p.y,z=info.z,name=not poi and label or nil,atlas=true,poi=poi,target=target,kind=p.kind,raw=p.raw,
            symbol=p.symbol,color=target and {255,216,62} or p.empty and {119,136,149} or Symbols.colors[p.palette] or p.color}
        table.insert(info.waypoints,w)
    end
    -- Mission symbols have their own budget, so a busy base cannot crowd them out.
    if self.missions and #self.missions>0 then
        local areas={}
        for _,p in ipairs(self.missions) do
            if p.id==self.target or self:matches(p) then
                if p.radius then areas[#areas+1]=p end
                if p.id~=self.target and math.max(math.abs(p.x-info.x),math.abs(p.y-info.y))<=info.zoom*50 then
                    send(p,false)
                end
            end
        end
        info.missionAreas=areas
    end
    local limit=info.zoom*47
    local hits={}
    local candidates=self.surface[self.oreOnly] or self.points
    for _,p in ipairs(candidates) do
        if not p.mission and (p.kind~="machine" or (info.infra and not p.live)) and p.id~=self.target and (p.kind=="pin" or (math.abs(p.x-info.x)<limit and math.abs(p.y-info.y)<limit)) and self:matches(p) then
            hits[#hits+1]=p
        end
    end
    if #hits>10 then table.sort(hits,function(a,b)return J.dist(a,info)<J.dist(b,info) end) end
    for i=1,math.min(10,#hits) do send(hits[i],false) end
    if self.target then send(self.idx[self.target],true) end
end
return J
