-- SPDX-License-Identifier: Apache-2.0
-- Join known placements from the backup to nearby read-only observations.
-- No retained UObjects, no claims about unloaded devices.
local M={}
local catalog={
    Deep_Mining_Drill_Biofuel={"drill","Biobohrer"}, Deep_Mining_Drill_Electric={"drill","Elektrobohrer"},
    Deep_Mining_Drill_Oil={"drill","Ölbohrer"}, Deep_Mining_Ice_Borer={"drill","Eisbohrer"},
    Extractor={"drill","Extraktor"}, Extractor_Biofuel={"drill","Bioextraktor"},
    Extractor_Electric={"drill","Elektroextraktor"}, Extractor_Meta={"drill","Exotenextraktor"},
    Exotic_Harvester={"drill","Exotenernter"}, Exotic_Uranium_Collector={"drill","Uransammler"},
    Generator={"generator","Generator"}, Portable_Generator={"generator","Tragbarer Generator"},
    Crude_Oil_Power_Generator={"generator","Ölgenerator"}, Uranium_Generator={"generator","Urangenerator"},
    WaterWheel_Generator={"generator","Wasserrad"}, WindTurbine={"generator","Windrad"},
    SolarPanel={"generator","Solarpanel"}, FlatSolarPanel={"generator","Flaches Solarpanel"},
    WaterPump={"pump","Wasserpumpe"}, Biofuel_WaterPump={"pump","Bio-Wasserpumpe"},
    Water_Borer={"pump","Wasserbohrer"}, Pump_Jack={"jack","Ölpumpe"},
    Portable_Beacon={"beacon","Funkbake"}, Trail_Beacon={"beacon","Wegbake"}, Makeshift_Beacon={"beacon","Behelfsbake"}
}
local colors={drill={255,164,76},generator={248,223,105},pump={119,197,255},jack={255,156,76},beacon={238,144,255}}
local function record(j,cls,x,y,z)
    local def=type(cls)=="string" and catalog[cls:match("^BP_(.-)_C$")]
    if not def or not x or not y then return end
    x,y=math.floor(x+.5),math.floor(y+.5)
    local id="machine:"..x..":"..y
    local p=j.idx[id]
    if not p then
        local near
        for _,q in ipairs(j.machines) do
            if (q.x-x)^2+(q.y-y)^2<=100 and q.raw==def[1] then near=q;break end
        end
        if near then p=near
        else
            p=j:add("machine",x,y,z,def[1],nil,id)
            if not p then return end
            j.machines[#j.machines+1]=p
        end
    end
    p.name,p.raw,p.color=def[2],def[1],colors[def[1]]
    if def[1]=="drill" or def[1]=="jack" then
        local best=300^2
        for _,v in ipairs(j.points) do
            if v.kind=="ore" or v.kind=="under" or v.kind=="exotic" or v.kind=="oil" then
                local d=(x-v.x)^2+(y-v.y)^2
                if d<best and (not z or not v.z or math.abs(z-v.z)<600) then
                    best=d;p.deposit=v
                end
            end
        end
        if p.deposit then
            local v=p.deposit
            v.rig=p
            p.name=p.name.." · "..(j.ores[v.raw] or j.by[v.kind][2])
        end
    end
    return p
end
function M.load(j,auto)
    j.machines={}
    if auto then
        for _,row in ipairs(auto.machines) do
            local p=record(j,table.unpack(row))
            if p then p.detail="Spielstand";p.desc=p.detail end
        end
        return
    end
    local f=io.open(j.dir.."/machines.tsv","r")
    if not f then return end
    for line in f:lines() do
        local map,prospect,cls,x,y,z=line:match("^([%w_]+)\t([^\t]+)\t([%w_]+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\r?$")
        if map==j.map and prospect==j.prospect and cls~="BP_Portable_Beacon_C" and #j.machines<2000 then
            local p=record(j,cls,tonumber(x),tonumber(y),tonumber(z))
            if p then p.detail="Stand der Sicherung";p.desc=p.detail end
        end
    end
    f:close()
end
local function describe(item)
    if item.on==nil then return "Vor Ort · Status offen" end
    if item.cls=="BP_SolarPanel_C" or item.cls=="BP_FlatSolarPanel_C" then
        return item.on and "Sonnenlicht" or "Kein Sonnenlicht"
    end
    if item.cls=="BP_WindTurbine_C" then return item.on and "Stromsignal" or "Kein Stromsignal" end
    return item.on and "Läuft" or "Gestoppt"
end
function M.update(j,scan)
    if scan==j.scan then return false end
    j.scan=scan
    local changed=false
    local seen={}
    for _,it in ipairs(scan and scan.items or {}) do
        if it.cls then
            local key="machine:"..math.floor(it.x+.5)..":"..math.floor(it.y+.5)
            local p=j.idx[key]
            if not p or p.cls~=it.cls then
                p=record(j,it.cls,it.x,it.y,it.z)
                if p then p.cls=it.cls;changed=true end
            end
            if p then
                seen[p]=true
                local status=describe(it)
                if p.detail~=status then
                    p.detail,p.desc,p.searchStatus,p.live=status,status,nil,true
                    changed=true
                end
            end
        end
    end
    for _,p in ipairs(j.machines) do
        if p.live and not seen[p] then
            p.detail,p.desc,p.searchStatus,p.live="Zuletzt gesehen","Zuletzt gesehen",nil,false
            changed=true
        end
    end
    return changed
end
return M
