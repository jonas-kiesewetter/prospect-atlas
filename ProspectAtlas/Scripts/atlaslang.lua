-- SPDX-License-Identifier: Apache-2.0
-- UI locale only. No engine language changes, translation services, or rewrites
-- of prospect files. Only generated catalogue fields go through this vocabulary.
local L={revision=0,saved=true}
local current,mode,path,log,checked="de","auto",nil,function() end,false
function L.get() return current end
function L.mode() return mode end
function L.t(de,en) return current=="en" and en or de end

local function use(m,lang)
    if mode~=m or current~=lang then L.revision=L.revision+1 end
    mode,current=m,lang
end

-- The UE4SS entry point can run outside the game thread. Defer the single
-- engine language query until a game-thread update with a controller.
function L.detect()
    if checked or mode~="auto" then return end
    checked=true
    local ok,tag=pcall(function()
        local lib=StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
        if not lib or not lib:IsValid() then return end
        local v=lib:GetCurrentLanguage()
        if type(v)=="string" then return v end
        return v:ToString()
    end)
    if ok and type(tag)=="string" and tag:match("^%a%a") then
        use("auto",tag:sub(1,2):lower()=="de" and "de" or "en")
    end
    log("language auto: "..current)
end

function L.init(dir,logger)
    path=dir.."/language.txt"
    log=logger or function() end
    local f=io.open(path,"rb")
    local s=f and f:read(64) or ""
    if f then f:close() end
    local code=s:gsub("^\239\187\191",""):match("^%s*([%a]+)%s*$")
    code=code and code:lower()
    if code~="de" and code~="en" then code="auto" end
    checked,L.saved=false,true
    use(code,code=="en" and "en" or "de")
end

function L.set(code)
    if code~="auto" and code~="de" and code~="en" then return false end
    if mode==code and L.saved and code~="auto" then return true end
    checked=false
    use(code,code=="auto" and current or code)
    L.detect()
    local f=path and io.open(path,"w")
    local wrote=f and f:write(code,"\n")
    L.saved=f and f:close() and wrote~=nil or false
    if not L.saved then log("language.txt write failed") end
    return L.saved
end

-- Canonical strings are kept as-is in the journal and live scan. The same
-- point thus works in both languages without discarding live or unsaved data.
local en={
    ["Missionen"]="Missions",["Wegpunkte"]="Waypoints",["Wegpunkt"]="Waypoint",
    ["Höhleneingänge"]="Cave entrances",["Mögliche Eingänge"]="Possible entrances",
    ["Tiefenerz"]="Deep ore",["Erz in Höhlen"]="Cave ore",["Exoten"]="Exotics",
    ["Öl-Geysire"]="Oil geysers",["Enzym-Geysire"]="Enzyme geysers",["Gebäude"]="Buildings",
    ["Landekapsel"]="Dropship",["Anlagen"]="Machines",["Bett"]="Bed",
    ["Mögliche Exoten"]="Potential exotics",["Landezonen"]="Drop zones",["Eigene Orte"]="My locations",
    ["Offen"]="Open",["Besucht"]="Visited",["In Arbeit"]="In progress",["Erledigt"]="Done",
    ["Höhle"]="Cave",["Eingang?"]="Entrance?",["Erz"]="Ore",["Höhlenerz"]="Cave ore",
    ["Öl"]="Oil",["Enzym"]="Enzyme",["Neuer Wegpunkt"]="New waypoint",
    ["Eisen"]="Iron",["Platin"]="Platinum",["Oxit"]="Oxite",["Kupfer"]="Copper",
    ["Kohle"]="Coal",["Schwefel"]="Sulfur",["Salz"]="Salt",["Titan"]="Titanium",
    ["Stein"]="Stone",["Kalkstein"]="Limestone",["Silizium"]="Silicon",["Schlacke"]="Scoria",
    ["Eis"]="Ice",["Rubin"]="Ruby",["Blei"]="Lead",["Gefroren"]="Frozen",
    ["Ungeprüft"]="Unchecked",["Voll"]="Full",["Teilweise"]="Partial",["Leer"]="Empty",
    ["Unbekannt"]="Unknown",["Vorhanden"]="Intact",["Abgebaut"]="Mined",
    ["Verlauf"]="History",["Spielstand"]="Save",["Zuletzt gesehen"]="Last seen",
    ["Bohrer gespeichert"]="Drill saved",["Im Spielstand erfasst"]="Recorded in save",
    ["Klein"]="Small",["Mittel"]="Medium",["Groß"]="Large",["Erzplätze"]="ore nodes",
    ["Erzstellen"]="ore nodes",["Eingang"]="entrance",["Eingänge"]="entrances",
    ["Sonderhöhle"]="Special cave",["Stufe"]="Tier",["Wasser"]="Water",["Bienen"]="Bees",
    ["Höhlenwürmer"]="Cave worms",["Landhaie"]="Land sharks",["Pilze"]="Mushrooms",
    ["Vorlage"]="Template",["Arktis"]="Arctic",["Nadelwald"]="Conifer forest",["Wüste"]="Desert",
    ["Landezone"]="Drop zone",["Zonenmitte"]="Zone centre",["Wählbar"]="Selectable",
    ["Nicht frei wählbar"]="Not selectable",["Standard"]="Default",["Exoten möglich"]="Possible exotics",
    ["Möglicher Fundort"]="Potential deposit",["Aktivität unbekannt"]="Activity unknown",
    ["Anlage"]="Machine",["Biobohrer"]="Biofuel drill",["Elektrobohrer"]="Electric drill",
    ["Ölbohrer"]="Oil drill",["Eisbohrer"]="Ice drill",["Extraktor"]="Extractor",
    ["Bioextraktor"]="Biofuel extractor",["Elektroextraktor"]="Electric extractor",
    ["Exotenextraktor"]="Exotics extractor",["Exotenernter"]="Exotics harvester",
    ["Uransammler"]="Uranium collector",["Tragbarer Generator"]="Portable generator",
    ["Ölgenerator"]="Oil generator",["Urangenerator"]="Uranium generator",["Wasserrad"]="Water wheel",
    ["Windrad"]="Wind turbine",["Solarpanel"]="Solar panel",["Flaches Solarpanel"]="Flat solar panel",
    ["Wasserpumpe"]="Water pump",["Bio-Wasserpumpe"]="Biofuel water pump",
    ["Wasserbohrer"]="Water borer",["Ölpumpe"]="Pump jack",["Funkbake"]="Radio beacon",
    ["Wegbake"]="Trail beacon",["Behelfsbake"]="Makeshift beacon",["Stand der Sicherung"]="At backup",
    ["Vor Ort"]="Nearby",["Status offen"]="Status unknown",["Sonnenlicht"]="Sunlight",
    ["Kein Sonnenlicht"]="No sunlight",["Stromsignal"]="Power signal",["Kein Stromsignal"]="No power signal",
    ["Läuft"]="Running",["Gestoppt"]="Stopped",
    ["Missionsziel"]="Objective",["Missionskiste"]="Mission crate",["Suchgebiet"]="Search area",
    ["Scanpunkt"]="Scan location",["Jagdziel"]="Hunt target",["Satellit"]="Satellite",
    ["Drohne"]="Drone",["Missions-Exoten"]="Mission exotics",["Missionshöhle"]="Mission cave",
    ["Missionsdrohne"]="Mission drone",["Missionssender"]="Mission beacon",["Bulle"]="Bull",
    ["Sprengladung"]="Explosive charge",["Mutierter Kolonist"]="Mutated colonist",
    ["Erkennungsmarken"]="Dog tags",["Bauplatz"]="Build site",["Sender aufstellen"]="Deploy beacon",
    ["Eskorte"]="Escort",["Angelstelle"]="Fishing spot",["Absturzstelle"]="Crash site",["Spur"]="Trail",
    ["Spurensender"]="Trail beacon",["Feindlager"]="Enemy camp",["Peilpunkt"]="Triangulation point",
    ["Stasissack"]="Stasis bag",["Pflanzenprobe"]="Plant sample",["Kristall"]="Crystal",
    ["Kampfziel"]="Combat objective",["Evakuierung"]="Medevac",["Ziel"]="Target",
    ["Aktives Missionssymbol"]="Active mission marker"
}

local function component(s)
    if en[s] then return en[s] end
    return (s:gsub("%S+",en))
end
function L.english(s)
    if not s then return "" end
    if en[s] then return en[s] end
    -- Translate known components before falling back to individual tokens in
    -- numeric descriptions, e.g. "10 Erzstellen · 1 Eingang".
    return (s:gsub(" · ","\t"):gsub(" / ","\n"):gsub("[^\t\n]+",component)
        :gsub("\t"," · "):gsub("\n"," / "))
end
function L.data(s)
    if current=="en" and s then return L.english(s) end
    return s
end
function L.name(p)
    if p.kind=="imported" then return p.name end
    return L.data(p.name)
end
return L
