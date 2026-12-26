-- Modified for Prospect Atlas (Apache-2.0) from icarus-minimap.
-- Persist viewport-independent placement, size and short-range zoom in settings.txt.
local Settings = { log = function(_) end, saved = true, revision = 0 }
Settings.ZOOMS = {25, 50, 75, 100, 150, 200, 300, 450, 600, 900, 1200, 1800}
Settings.MIN_SIZE, Settings.MAX_SIZE = 12, 40
local anchors={tl=true,tr=true,bl=true,br=true,free=true}
local order={"minimap","playerNames","animalNames","infrastructure","compass","zoom","size","anchor","x","y"}
local values={
    minimap=true,playerNames=false,animalNames=false,infrastructure=true,compass=true,
    zoom=300,size=15,anchor="tl",x=0,y=0,
}
local path
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end
local function round(v) return math.floor(v+0.5) end
local function parse(key,v)
    if type(values[key])=="boolean" then
        if v==true or v=="true" then return true end
        if v==false or v=="false" then return false end
    elseif key=="anchor" then
        if anchors[v] then return v end
    elseif type(values[key])=="number" then
        local n=tonumber(v)
        if not n or n%1~=0 then return end
        if key=="zoom" then
            for _,z in ipairs(Settings.ZOOMS) do if n==z then return z end end
        elseif key=="size" then return clamp(n,Settings.MIN_SIZE,Settings.MAX_SIZE)
        else return clamp(n,0,1000) end
    end
end
function Settings.load(file)
    path=file
    local f=io.open(path,"r")
    if not f then return end
    for line in f:lines() do
        local key,v=line:match("^%s*(%w+)%s*=%s*(%w+)%s*$")
        if key then
            local parsed=parse(key,v)
            if parsed~=nil then values[key]=parsed end
        end
    end
    f:close()
    Settings.revision=Settings.revision+1
end
local function save()
    if not path then return end
    local f,err=io.open(path,"w")
    Settings.saved=false
    if not f then return Settings.log("settings.txt: "..tostring(err)) end
    local rows={}
    for _,k in ipairs(order) do rows[#rows+1]=k.."="..tostring(values[k]) end
    local ok=f:write(table.concat(rows,"\n"),"\n")
    Settings.saved=f:close() and ok~=nil or false
    if not Settings.saved then Settings.log("could not write settings.txt") end
end
function Settings.get(key) return values[key] end
function Settings.set(key,v)
    local parsed=parse(key,v)
    if parsed==nil or values[key]==parsed then return end
    values[key]=parsed
    Settings.revision=Settings.revision+1
    Settings.log(key.." = "..tostring(parsed))
    save()
end
function Settings.toggle(key)
    if type(values[key])=="boolean" then Settings.set(key,not values[key]) end
end
function Settings.zoomBy(delta,wrap)
    local n=#Settings.ZOOMS
    for i,z in ipairs(Settings.ZOOMS) do
        if z==values.zoom then
            local nextIndex=wrap and (i+delta-1)%n+1 or clamp(i+delta,1,n)
            return Settings.set("zoom",Settings.ZOOMS[nextIndex])
        end
    end
end
function Settings.nextZoom() Settings.zoomBy(-1,true) end
function Settings.previousZoom() Settings.zoomBy(1,true) end
function Settings.resetLayout()
    values.zoom,values.size,values.anchor,values.x,values.y=300,15,"tl",0,0
    Settings.revision=Settings.revision+1
    save()
end
-- Free positions are thousandths of the remaining travel, so a change of
-- resolution keeps the same relative position and never clips a map edge.
local function metrics(w,h)
    local size=math.floor(math.min(w,h)*values.size/100)
    local frame=math.max(2,round(size*0.017))
    local span=size+2*frame
    return size,frame,math.max(0,w-span),math.max(0,h-span)
end
local previewX,previewY
function Settings.layout(w,h)
    local size,frame,dx,dy=metrics(w,h)
    local anchor=values.anchor
    local left,top
    if previewX or anchor=="free" then
        left=dx*(previewX or values.x)/1000
        top=dy*(previewY or values.y)/1000
    else
        left=anchor:sub(2)=="l" and w*.012 or dx-w*.012
        -- At 15% the top-left map sits in the gap between XP and tasks.
        top=anchor:sub(1,1)=="b" and dy-h*.022 or (anchor=="tl" and h*.073 or h*.022)
    end
    return clamp(round(left),0,math.floor(dx)),clamp(round(top),0,math.floor(dy)),size,frame
end
function Settings.preview(w,h,mx,my)
    local size,frame,dx,dy=metrics(w,h)
    local half=size/2+frame
    local x=clamp(round((mx-half)*1000/math.max(1,dx)),0,1000)
    local y=clamp(round((my-half)*1000/math.max(1,dy)),0,1000)
    if previewX==x and previewY==y then return end
    previewX,previewY=x,y
    Settings.revision=Settings.revision+1
end
function Settings.finishMove(commit)
    if not previewX then return end
    if commit then
        values.anchor,values.x,values.y="free",previewX,previewY
        save()
    end
    previewX,previewY=nil,nil
    Settings.revision=Settings.revision+1
end
return Settings
