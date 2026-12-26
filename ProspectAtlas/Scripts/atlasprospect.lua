-- Prospect Atlas 1.0.0 | Apache-2.0. Local prospect reader for the 161811 record layout.
-- The result contains only scalar map records. No inventory or player data.
local P={}
local kindFor={
    ResourceDeposit="ore",CaveEntrance="cave",OilGeyser="oil",EnzymeGeyser="enzyme",
    Bed="bed",BuildingGrid="base",Rocket="pod"
}
local units={}
for cls in ("Deep_Mining_Drill_Biofuel Deep_Mining_Drill_Electric Deep_Mining_Drill_Oil "..
    "Deep_Mining_Ice_Borer Extractor Extractor_Biofuel Extractor_Electric Extractor_Meta "..
    "Exotic_Harvester Exotic_Uranium_Collector Generator Portable_Generator Crude_Oil_Power_Generator "..
    "Uranium_Generator WaterWheel_Generator WindTurbine SolarPanel FlatSolarPanel WaterPump Biofuel_WaterPump "..
    "Water_Borer Pump_Jack Trail_Beacon Makeshift_Beacon"):gmatch("%S+") do
    units["BP_"..cls.."_C"]=true
end
local function round(v)
    -- Same nearest-even centimetre as the legacy Python importer. Keep journal IDs.
    local a=math.floor(v)
    if v-a>.5 or (v-a==.5 and a%2==1) then return a+1 end
    return a
end
local function bounded(x,y,z)
    return math.abs(x)<=2000000 and math.abs(y)<=2000000 and math.abs(z)<=2000000
end
local function vector(record,at)
    if not at then return end
    local pos=record:find("Translation\0",at,true)
    if not pos or pos+78>#record or not record:sub(pos,pos+66):find("Vector\0",1,true) then return end
    local x,y,z=string.unpack("<fff",record,pos+67)
    if bounded(x,y,z) and math.abs(x)+math.abs(y)>=1 then return round(x),round(y),round(z) end
end
local function block(result,record,cls,full)
    local prefix=cls:match("^(BP_Voxel_GEN_0[1-5])_C$")
    if not prefix or not full then return end
    local name=full:match(":PersistentLevel%.(BP_Voxel_GEN_0[1-5]%d+_GENERATED_%d+)$")
    if not name or name:sub(1,#prefix)~=prefix then return end
    local k=record:find("bIsVoxelFullyMined\0",1,true)
    if not k or k+294>#record then return end
    local function at(off,key)return record:sub(k+off,k+off+#key)==key.."\0" end
    if not (at(23,"BoolProperty") and at(50,"TotalUnminedVoxels") and at(102,"CurrentUnminedVoxels")
        and at(156,"NumResourcesGranted") and at(209,"VoxelActorLocation")) then return end
    local x,y,z=string.unpack("<fff",record,k+283)
    if not bounded(x,y,z) or math.abs(x)>=403200 or math.abs(y)>=403200 then return end
    local cell=string.format("T016_Generated_x%d_y%d",math.floor((x+403200)/100800),7-math.floor((y+403200)/100800))
    if full~="/Game/Maps/Terrain_016_OLY/Sublevels/Generated/"..cell.."."..cell..":PersistentLevel."..name then return end
    local flag=record:byte(k+44)
    local total=string.unpack("<i4",record,k+94)
    local left=string.unpack("<i4",record,k+148)
    local state=flag==1 and 3 or (flag==0 and left>0 and left<total and 2 or nil)
    if state then
        local former=result.blocks[name]
        if former and former.state~=state then error("inconsistent voxel record") end
        result.blocks[name]={x=x,y=y,z=z,state=state}
    end
end

function P.parse(raw,map,prospect,step)
    local result={points={},machines={},blocks={},map=map,prospect=prospect}
    local keys={}
    local pos,previous,worlds=1,1,{}
    while true do
        local e=raw:find("ActorClassName\0",pos,true)
        if not e then break end
        pos=e+15
        local head=raw:sub(e,e+550)
        local cls=head:sub(46):match("^([%w_]+)%z")
        local full=head:match("(/Game/Maps/[^%z]+)%z")
        local wm=full and (full:match("^/Game/Maps/(Terrain_%d+)") or full:match("^/Game/Maps/(Outpost_%d+)"))
        if wm then worlds[wm]=(worlds[wm] or 0)+1 end
        if cls and wm==map and e-previous<4*1024*1024 then
            local record=raw:sub(previous,e-1)
            local rec=record:match("/Script/Icarus%.([%w_]+)RecorderComponent%z")
            local kind=kindFor[rec]
            if units[cls] then
                local x,y,z=vector(record,record:find("ActorTransform\0",1,true))
                if x and #result.machines<2000 then
                    result.machines[#result.machines+1]={cls,x,y,z}
                    keys[#keys+1]=table.concat({cls,x,y,z},":")
                end
            elseif kind then
                local x,y,z=vector(record,record:find("ActorTransform\0",1,true))
                local resource,note="-","-"
                if rec=="ResourceDeposit" then
                    local r=record:find("ResourceDTKey\0",1,true)
                    resource=r and record:sub(r+44,r+110):match("^([%w_]+)%z")
                    if cls:find("MetaDeposit",1,true) then kind="exotic"
                    elseif cls:find("Cave",1,true) then kind="under" end
                    if record:find("DrillRecorderComponent",1,true) then note="Bohrer gespeichert" end
                elseif kind=="cave" then note="Im Spielstand erfasst" end
                if x and resource then
                    if #result.points>=50000 then error("too many markers") end
                    result.points[#result.points+1]={kind,x,y,z,resource,note}
                    keys[#keys+1]=table.concat({kind,x,y,z,resource,note},":")
                end
            elseif map=="Terrain_016" and rec=="Voxel" then block(result,record,cls,full) end
        end
        previous=pos
        step()
    end
    local n=worlds[map] or 0
    if n==0 then return nil,"mismatch" end
    for other,count in pairs(worlds) do
        if other~=map and count>=n then return nil,"mismatch" end
    end
    if #result.points==0 then return nil,"empty" end
    table.sort(keys)
    result.key=table.concat(keys,"\n")
    return result
end
return P
