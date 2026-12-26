-- Prospect Atlas 1.0.0 | Apache-2.0
-- Read only the local map and compass. Keep scalar positions, never Unreal
-- objects. A save may already contain future objectives, so it isn't a feed.
local UI=require("atlasui")
local M={}
local color={255,173,54}
local rows={
    Target_Location="Missionsziel",Target_Location_2="Missionsziel 2",
    Target_Location_3="Missionsziel 3",Target_Location_4="Missionsziel 4",
    Target_Location_5="Missionsziel 5",Target_Location_5_Purple="Missionsziel 5",
    Mission_Crate="Missionskiste",Mission_Crate_Proxy="Missionskiste",
    Search_Area="Suchgebiet",Scanning_Location="Scanpunkt",Extermination_BossLocation="Jagdziel",
    CrashedSatellite="Satellit",Downed_Sattelite="Satellit",Downed_Drone="Drohne",
    Mission_Exotic="Missions-Exoten",Mission_Cave="Missionshöhle",Mission_Drone="Missionsdrohne",
    Dyanmic_Mission_Beacon="Missionssender",Dynamic_Mission_Beacon="Missionssender",
    Mission_Bull="Missionsziel · Bulle",Mission_Laser="Laser",Mission_Explosive="Sprengladung",
    Mission_Mutated_Colonist="Mutierter Kolonist",Mission_Hammerhead="Hammerhead",
    ApeLair_MissionTarget="Missionsziel",DogTags="Erkennungsmarken",Build_Location="Bauplatz",
    Deploy_Beacon="Sender aufstellen",CreatureEscort="Eskorte",Fishing_Spot="Angelstelle",
    Crashed_DeliveryShip="Absturzstelle",Trail="Spur",Trail_Beacon="Spurensender",
    EnemyCamp="Feindlager",Triangulation="Peilpunkt",Stasis_Bag="Stasissack",
    Flora="Pflanzenprobe",Crystal="Kristall",Combat="Kampfziel",Medevac="Evakuierung",
}
local textures={
    Target_Location_2="Icon_Map_Location2",Target_Location_3="Icon_Map_Location3",
    Target_Location_4="Icon_Map_Location4",Scanning_Location="Icon_Map_Radar",
    Extermination_BossLocation="Icon_Map_Slaughter",Mission_Crate="Icon_Map_Crate",
    Mission_Crate_Proxy="Icon_Map_Crate",Mission_Cave="Icon_Map_Cave",
    Mission_Exotic="Icon_Map_Meta",Search_Area="Icon_Map_Radar",
    Triangulation="Icon_Map_Radar_Directional",Build_Location="T_Icon_Map_UnderConstruction",
    Deploy_Beacon="T_Icon_Map_Beacon",EnemyCamp="Icon_Map_Home",CrashedSatellite="Icon_Map_Satelite"
}
for token in ("Alpha Beta Gamma Delta Epsilon Zeta Eta Theta Iota Kappa Lambda Mu Nu Xi Omicron Pi Rho Sigma Tau Upsilon Phi Chi Psi Omega"):gmatch("%S+") do
    rows[token]="Ziel "..token
    textures[token]="T_ICON_Map_"..token
end
function M.icon(key)
    local f=textures[key] or "Icon_Map_Location1"
    return "/Game/Assets/2DArt/UI/Icons/MapIcons/"..f.."."..f,color
end
local function read(obj,name)
    if obj then return obj[name] end
end
local function field(obj,name)
    local ok,v=pcall(read,obj,name)
    if ok then return v end
end
local function valid(obj)
    local ok,v=pcall(UI.valid,obj)
    return ok and v
end
local function row(handle)
    local k=field(handle,"RowName")
    if k==nil then return end
    if type(k)=="string" then return k end
    local ok,v=pcall(function()return k:ToString()end)
    if ok then return v end
end
local function array(list,fn)
    if not list then return false end
    local ok=pcall(function()
        list:ForEach(function(_,entry)
            local success,obj=pcall(function()return entry:get()end)
            if success and valid(obj) then pcall(fn,obj) end
        end)
    end)
    return ok
end
local function visible(o)
    local ok,v=pcall(function()return o:GetVisibility()end)
    return not ok or (v~=1 and v~=2)
end
local function screen(j,hud,menu)
    if j.radarPath then
        local ok,r=pcall(StaticFindObject,j.radarPath)
        if ok and valid(r) then return r end
        j.radarPath=nil
    end
    if not menu then return end
    local ok,r=pcall(function()return hud:GetMap()end)
    if not ok or not valid(r) then
        if os.clock()<(j.nextLookup or 0) then return end
        j.nextLookup=os.clock()+8
        ok,r=pcall(FindFirstOf,"UMG_RadarMainScreen_C")
        if not ok or not valid(r) then return end
    end
    local named,path=pcall(function()return r:GetFullName():match("^%S+%s+(.+)$")end)
    if named and path and not path:find("Default__",1,true) then j.radarPath=path end
    return r
end
local proxy={
    BP_Location_Target_C="Target_Location",BP_Location_Target2_C="Target_Location_2",
    BP_Location_Target4_C="Target_Location_4",BP_Location_Scanning_C="Scanning_Location",
    BP_MapSearchArea_C="Search_Area",BP_MapSearchArea_Custom_C="Search_Area"
}
local function capture(j,info)
    local hud=field(info.pc,"UserInterface")
    if not valid(hud) then return end
    local seen,areas={},{}
    local function put(key,id,loc,radius)
        if not rows[key] or not loc then return end
        local x,y=loc.X,loc.Y
        if type(x)~="number" or type(y)~="number" or x~=x or y~=y
            or x<j.m.minX or x>=j.m.maxX or y<j.m.minY or y>=j.m.maxY then return end
        if key=="Search_Area" then
            local k=math.floor(x+.5)..":"..math.floor(y+.5)
            if areas[k] then
                if radius then areas[k].radius=radius end
                return
            end
            id="area:"..k
        end
        local record={key=key,x=x,y=y,z=loc.Z or 0,radius=radius}
        seen["mission:"..id]=record
        if key=="Search_Area" then areas[id:sub(6)]=record end
    end
    local function area(widget)
        if not valid(widget) or not visible(widget) then return end
        local center,size=widget.WorldSpaceCenter,widget.WorldSpaceSize
        local radius=size and math.abs(size.X)*.5
        if radius and radius>0 and radius<=(j.m.maxX-j.m.minX) then
            put("Search_Area",nil,center,radius)
        end
    end
    local function marker(icon,fromMap)
        local component,actor,key
        if fromMap then
            if not visible(icon) then return end
            key=row(field(icon,"MapIconRow"))
            if not rows[key] then return end
            actor=field(icon,"LinkedActor")
            if valid(actor) then component=field(actor,"IcarusMapIcon") end
        else
            component=field(icon,"LinkedMapIcon")
            if not valid(component) then return end
            key=row(field(component,"MapIconData"))
            actor=field(component,"IconParentActor")
            if not valid(actor) then actor=component:GetOwner() end
        end
        if not valid(actor) then return end
        if valid(component) and field(component,"bIconIsVisible")==false then return end
        if not rows[key] then
            if key and key~="None" then return end
            key=proxy[actor:GetClass():GetFName():ToString()]
            if not key then return end
        end
        -- Special icons can be distance-limited. Never reveal a hidden crate.
        if not fromMap and not visible(icon) and key~="Search_Area" and not key:match("^Target_Location") then return end
        if key=="Search_Area" then
            local comp=field(icon,"SearchAreaComp")
            local square=valid(comp) and field(comp,"Widget") or field(actor,"Widget")
            if valid(square) then area(square);return end
        end
        local id=tostring(actor:GetAddress())
        put(key,id,actor:K2_GetActorLocation())
    end
    local compass=field(hud,"UMG_IcarusCompassWidget")
    local okMap,okCompass=false,false
    if valid(compass) then
        okCompass=array(field(compass,"CompassIcons"),marker)
        if not okCompass then okCompass=array(field(compass,"AddedIconWidgets"),marker) end
    end
    local radar=screen(j,hud,info.menuOpen)
    if radar then
        local function fromMap(icon)marker(icon,true)end
        okMap=array(field(radar,"UnsortedActorLocationWidgets"),fromMap)
        array(field(radar,"QuestCircles"),area)
    end
    if not okMap and not okCompass then return end
    return seen,okCompass,okMap
end

-- Merge by actor identity. Keep a selected object stable across frames,
-- including the first click of a double click. Expire after two missed reads.
local function merge(j,seen)
    local dirty=false
    j.missions=j.missions or {}
    for id,r in pairs(seen) do
        local p=j.idx[id]
        if not p then
            p=j:add("mission",r.x,r.y,r.z,r.key,"-",id)
            j.missions[#j.missions+1]=p
            dirty=true
        end
        p.misses=0
        if p.raw~=r.key or not p.mission or p.radius~=r.radius or math.abs(p.x-r.x)+math.abs(p.y-r.y)>10 then
            p.mission,p.raw,p.name,p.radius=true,r.key,rows[r.key],r.radius
            p.x,p.y,p.z,p.cell=r.x,r.y,r.z,j.cell(j.m,r.x,r.y)
            p.desc=r.radius and ("Suchgebiet · Radius "..math.floor(r.radius/100+.5).." m") or "Aktives Missionssymbol"
            p.searchText,p.searchStatus=nil,nil
            dirty=true
        end
    end
    for i=#j.missions,1,-1 do
        local p=j.missions[i]
        if not seen[p.id] then
            p.misses=p.misses+1
            if p.misses>=2 then
                j.idx[p.id]=nil
                if j.target==p.id then j.target=nil end
                table.remove(j.missions,i)
                for k=#j.points,1,-1 do if j.points[k]==p then table.remove(j.points,k);break end end
                dirty=true
            end
        end
    end
    j.count.mission=#j.missions
    if dirty then table.sort(j.missions,function(a,b)return a.id<b.id end) end
    return dirty
end
function M.update(j,info,log)
    local now=os.clock()
    local opening=info.menuOpen and not j.missionMenu
    j.missionMenu=info.menuOpen
    if not opening and now<(j.missionNext or 0) then return false end
    j.missionNext=now+.35
    local seen,compass,radar=capture(j,info)
    if not seen then return false end
    local dirty=merge(j,seen)
    local state=tostring(compass).."/"..tostring(radar).."/"..#j.missions
    if state~=j.missionState then
        j.missionState=state
        log("missions 1.0.0: compass/map/markers "..state)
    end
    return dirty
end

-- One pooled texture per active search circle, behind pins on either map.
local circle="/Game/Assets/2DArt/UI/Icons/Icon_Map_SearchArea.Icon_Map_SearchArea"
function M.rings(u,points,k,ox,oy,x0,y0,left,top,right,bottom)
    local pool=u.searchRings
    if not pool and (not points or #points==0) then return end
    if not pool then pool={};u.searchRings=pool end
    local n=0
    for _,p in ipairs(points or {}) do
        if p.radius and p.radius>0 then
            local x,y=ox+(p.x-x0)*k,oy+(p.y-y0)*k
            local r=p.radius*k
            if x+r>left and x-r<right and y+r>top and y-r<bottom and r>=2 and r<16000 then
                n=n+1
                local a=pool[n]
                if not a then
                    local t=UI.loadTexture(circle)
                    if not t then break end
                    local img,slot=UI.newImage(u,u.panel,"QuestArea",nil,0)
                    img:SetBrushFromTexture(t,false)
                    img:SetColorAndOpacity({R=1,G=.45,B=.025,A=.78})
                    a={img=img,slot=slot}
                    pool[n]=a
                end
                if a.r~=r then a.slot:SetSize({X=2*r,Y=2*r});a.r=r;a.x=nil end
                if a.x~=x or a.y~=y then a.slot:SetPosition({X=x-r,Y=y-r});a.x,a.y=x,y end
                if not a.visible then UI.show(a.img,true);a.visible=true end
            end
        end
    end
    for i=n+1,#pool do
        if pool[i].visible then UI.show(pool[i].img,false);pool[i].visible=false end
    end
end
return M
