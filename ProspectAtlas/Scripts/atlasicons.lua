-- Prospect Atlas | Apache-2.0. ICARUS-owned textures are resolved only at runtime.
-- Colour is an sRGB multiplier. Full-colour resource textures stay untinted.
local I={}
local white={255,255,255}
local blue={109,208,255}
local amber={255,200,44}
local function path(s)
    local f=s:match("([^/]+)$")
    return "/Game/Assets/2DArt/UI/"..s.."."..f
end
local map={
    pin={"Icons/MapIcons/Icon_Map_Waypoint",{255,72,131}},
    cave={"Icons/Icon_Cave",white},
    possible={"Icons/MapIcons/Icon_Map_Cave",{154,172,198}},
    ore={"Icons/T_ICON_FieldGuide_Mining",amber},
    under={"Icons/MapIcons/ICON_MAPBeacon_mine",blue},
    exotic={"Icons/Icon_MetaExotic",{232,159,255}},
    oil={"Icons/T_ICON_Resource_Oil",{255,163,32}},
    enzyme={"Items/Item_Icons/QuestItems/ITEM_Mission_Delivery_Crystal",white},
    base={"Icons/MapIcons/Icon_Map_Home",{103,246,201}},
    pod={"Icons/MapIcons/Icon_Map_Dropship_NoBorder",{255,229,169}},
    bed={"Icons/MapIcons/ICON_MAPBeacon_Camp",white},
    target={"Icons/MapIcons/Icon_Map_Waypoint",amber},
    me={"Icons/Icon_PlayerP",white},
    radar={"Icons/MapIcons/Icon_Map_Radar",blue},
    machine={"Icons/T_ICON_FieldGuide_Drill",amber},
    generator={"Icons/T_ICON_Resource_Electricity",{255,224,91}},
    pump={"Icons/T_ICON_Resource_Water",blue},
    jack={"Icons/T_ICON_Resource_Oil",{255,155,66}},
    beacon={"Icons/Icon_Beacon",{233,156,255}},
    drill={"Icons/T_ICON_FieldGuide_Drill",amber}
}
local ore={}
for name,resource in pairs({Iron="Metal",Aluminium="Bauxite",Silicon="Silica",Platinum="Platinum",Copper="Copper",Gold="Gold",Coal="Coal",Oxite="Oxite",Stone="Stone",Titanium="Titanium",Sulfur="Sulfur",Exotic="Exotic"}) do
    ore[name]=path("Items/Item_Icons/Voxels/ITEM_Ore_"..resource)
end
for name,item in pairs({Salt="ITEM_SaltBag",Limestone="ITEM_Limestone",Scoria="T_ITEM_Scoria",Obsidian="ITEM_Obsidian"}) do
    ore[name]=path("Items/Item_Icons/Resources/"..item)
end
for k,v in pairs(require('atlasextra').icons) do map[k]={v[1],v[2]} end
for _,v in pairs(map) do v[1]=path(v[1]) end
function I.get(kind,raw)
    if kind=="mission" then return require("atlasmissions").icon(raw) end
    if (kind=="ore" or kind=="under") and ore[raw] then return ore[raw],white end
    local entry=((kind=="imported" or kind=="machine") and map[raw]) or map[kind] or map.pin
    return entry[1],entry[2]
end
return I
