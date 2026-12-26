-- SPDX-License-Identifier: Apache-2.0
-- Google Material Symbols are installed locally. Imported icons are transient
-- UObject textures. Never keep a UE handle across a level change.
local UI=require("atlasui")
local S={rows={},by={},colors={
    {255,195,68},{110,220,255},{104,245,180},{255,109,91},
    {221,155,255},{255,145,197},{245,248,255},{189,205,128}}}
local cache,miss,order={},{},{}
local dir,log
local function norm(v)
    return (v:gsub("[A-Z]",string.lower):gsub("Ä","ä"):gsub("Ö","ö"):gsub("Ü","ü")
        :gsub("ä","ae"):gsub("ö","oe"):gsub("ü","ue"):gsub("ß","ss"):gsub("[_%-]"," "))
end
function S.clear() cache,miss,order={},{},{} end
function S.init(root,logger)
    S.clear()
    dir=root:gsub("\\","/"):gsub("/+$","").."/symbols/"
    log=logger or function() end
    S.rows,S.by={},{}
    local f=io.open(dir.."symbols.tsv","rb")
    if not f then return end
    local bytes=f:seek("end")
    if not bytes or bytes>2097152 then f:close();return end
    f:seek("set",0)
    local primary={}
    for line in f:lines() do
        local id,name,more=line:match("^([0-9a-f]+)\t([a-z0-9_]+)\t(.-)\r?$")
        if id and #id>=4 and #id<=6 and #name<128 and #more<1024 and utf8.len(more)
           and not S.by[id] and #S.rows<8000 then
            local row={id=id,name=name:gsub("_"," "),lookup=norm(name.." "..more)}
            S.by[id]=row;S.rows[#S.rows+1]=row
        end
    end
    f:close()
    local first={"f1db","f0c6","e9b2","f8a2","f083","e91d","e798","f89a","ead5","f8cd","ec15","ea99","e564","eb9b"}
    for i,k in ipairs(first) do primary[k]=i end
    table.sort(S.rows,function(a,b)
        local x,y=primary[a.id] or 999,primary[b.id] or 999
        if x~=y then return x<y end
        return a.name<b.name
    end)
    log("offline symbols: "..#S.rows)
end
function S.search(query)
    local parts={}
    for token in norm(query):gmatch("%S+") do parts[#parts+1]=token end
    if #parts==0 then return S.rows end
    local out={}
    for _,row in ipairs(S.rows) do
        local ok=true
        for _,token in ipairs(parts) do
            if not row.lookup:find(token,1,true) and row.id~=token then ok=false;break end
        end
        if ok then out[#out+1]=row end
    end
    return out
end
local function load(id,pc)
    local filename=dir..id..".png"
    local f=io.open(filename,"rb")
    if not f then return end
    local h,n=f:read(26),f:seek("end")
    f:close()
    if not h or #h~=26 or not n or n>65536 or
       h~="\137PNG\r\n\26\n\0\0\0\13IHDR"..string.pack(">I4I4BB",64,64,8,6) then return end
    local lib=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    if UI.valid(lib) then return lib:ImportFileAsTexture2D(pc,filename) end
end
function S.texture(id,pc)
    if not id or not S.by[id] or miss[id] then return end
    if cache[id] and UI.valid(cache[id]) then return cache[id] end
    local ok,tex=pcall(load,id,pc)
    if ok and UI.valid(tex) then
        if not cache[id] then
            order[#order+1]=id
            if #order>96 then cache[table.remove(order,1)]=nil end
        end
        cache[id]=tex
        return tex
    end
    miss[id]=true
    UI.warnOnce("material-fallback","symbol PNG unavailable, using default marker")
end
return S
