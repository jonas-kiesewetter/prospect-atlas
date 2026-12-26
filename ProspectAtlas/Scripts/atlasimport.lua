-- Prospect Atlas | SPDX-License-Identifier: Apache-2.0
-- Read only. No shell, external helper, network access, or serialized game objects.
local Inflate=require("atlasinflate")
local Reader=require("atlasprospect")
local tr=require("atlaslang").t
local I={}
local maxFile=32*1024*1024
local function read(path,maximum)
    local f=io.open(path,"rb")
    if not f then return nil,"missing" end
    local n=f:seek("end")
    if not n or n<=0 or n>maximum or not f:seek("set",0) then
        f:close()
        return nil,n and n>maximum and "large" or "invalid"
    end
    local bytes=f:read(n)
    local more=f:read(1)
    f:close()
    if not bytes or #bytes~=n or more then return nil,"invalid" end
    return bytes
end
local function safe(id)
    if type(id)~="string" or #id<1 or #id>220 or id:find('[%c<>:"/\\|?*]') or id:find("[. ]$") then return false end
    local stem=id:match("^([^.]*)"):upper():gsub(" +$","")
    return not (stem=="" or stem=="CON" or stem=="PRN" or stem=="AUX" or stem=="NUL" or
        stem=="CONIN$" or stem=="CONOUT$" or stem:match("^COM%d$") or stem:match("^LPT%d$"))
end
-- Narrow Windows runtimes sometimes expect the local code page in io.open.
-- Try Latin-1 filenames only on an exact UTF-8 miss. Verify the inner ID too.
local function legacy(id)
    if not id:find("[\128-\255]") or not utf8 or not utf8.len(id) then return end
    local a={}
    for _,v in utf8.codes(id) do
        if v>255 then return end
        a[#a+1]=string.char(v)
    end
    return table.concat(a)
end
local function locate(job)
    if job.remote then return nil,"remote" end
    if not safe(job.id) then return nil,"name" end
    local accounts=read(job.dir.."/accounts.txt",4096)
    -- On a fresh PC setup may precede the very first local prospect. A numeric
    -- owner supplied by the authoritative game can identify the new directory.
    if job.owner and job.host and job.owner:match("^%d+$") and #job.owner<=20 then
        accounts=job.owner.."\n"..(accounts or "")
    end
    if not accounts then return nil,"setup" end
    local root=os.getenv("LOCALAPPDATA")
    if not root or root=="" then
        local home=os.getenv("USERPROFILE")
        if not home or home=="" then return nil,"setup" end
        root=home.."/AppData/Local"
    end
    local alt=legacy(job.id)
    local chosen,seen,ambiguous=nil,{},false
    for account in accounts:gsub("^\239\187\191",""):gmatch("[^\r\n]+") do
        if #account<=20 and account:match("^%d+$") and not seen[account] then
            seen[account]=true
            local base=root.."/Icarus/Saved/PlayerData/"..account.."/Prospects/"
            local path=base..job.id..".json"
            local f=io.open(path,"rb")
            if not f and alt then path=base..alt..".json";f=io.open(path,"rb") end
            if f then
                f:close()
                if job.owner==account then return path end
                if chosen then ambiguous=true end
                chosen=path
            end
        end
    end
    if ambiguous then return nil,"ambiguous" end
    if chosen then return chosen end
    return nil,next(seen) and "missing" or "setup"
end

-- Parse the JSON envelope without executing data or keeping unrelated fields.
-- Only the top-level ProspectInfo and ProspectBlob fields can supply values.
local escapes={['"']='"',["\\"]="\\",["/"]="/",n="\n",r="\r",t="\t",b="\b",f="\f"}
local function envelope(s,step)
    local i=s:sub(1,3)=="\239\187\191" and 4 or 1
    local values={}
    local function skip()
        i=assert(s:find("%S",i))
        return s:sub(i,i)
    end
    local function quoted()
        assert(s:byte(i)==34)
        i=i+1
        local t={}
        while true do
            local k=assert(s:find('["\\%c]',i))
            t[#t+1]=s:sub(i,k-1)
            i=k+1
            if s:byte(k)==34 then return table.concat(t) end
            assert(s:byte(k)==92)
            local esc=s:sub(i,i)
            i=i+1
            if esc=="u" then
                local cp=tonumber(assert(s:match("^(%x%x%x%x)",i)),16)
                i=i+4
                if cp>=0xd800 and cp<=0xdbff then
                    local lo=tonumber(assert(s:match("^\\u(%x%x%x%x)",i)),16)
                    assert(lo>=0xdc00 and lo<=0xdfff)
                    cp=0x10000+((cp-0xd800)<<10)+lo-0xdc00
                    i=i+6
                end
                assert(cp<0xd800 or cp>0xdfff)
                t[#t+1]=utf8.char(cp)
            else t[#t+1]=assert(escapes[esc]) end
            if #t>8192 then error("long string") end
        end
    end
    local function value(depth,key)
        assert(depth<32)
        step()
        local c=skip()
        if c=="{" or c=="[" then
            local object=c=="{"
            local close=object and "}" or "]"
            i=i+1
            if skip()==close then i=i+1;return end
            while true do
                local field
                if object then
                    skip()
                    local name=quoted()
                    assert(skip()==":");i=i+1
                    if depth==0 and (name=="ProspectInfo" or name=="ProspectBlob") then field=name
                    elseif key=="ProspectInfo" and name=="ProspectID" then field=name
                    elseif key=="ProspectBlob" and (name=="Hash" or name=="UncompressedLength" or
                        name=="BinaryBlob" or name=="DataLength") then field=name end
                end
                value(depth+1,field)
                local token=skip()
                i=i+1
                if token==close then return end
                assert(token==",")
            end
        end
        local item
        if c=='"' then
            if key=="BinaryBlob" then
                local k=assert(s:find('"',i+1,true))
                item=s:sub(i+1,k-1)
                i=k+1
            else item=quoted() end
        else
            local token=assert(s:match("^([^%s,%]}]+)",i))
            item=tonumber(token)
            assert(item or token=="null" or token=="true" or token=="false")
            i=i+#token
        end
        if key then
            assert(values[key]==nil)
            values[key]=item
        end
    end
    assert(skip()=="{")
    value(0)
    assert(not s:find("%S",i))
    return values
end

local function scan(job)
    local function step()
        job.steps=job.steps+1
        if job.steps>=64 or os.clock()-job.tick>=.001 then coroutine.yield() end
    end
    local path,why=locate(job)
    if not path then return nil,why end
    local start=os.time()
    local s,err=read(path,maxFile)
    if not s then return nil,err end
    step()
    local b=envelope(s,step)
    if b.ProspectID~=job.id then return nil,"mismatch" end
    local n,blob=b.UncompressedLength,b.BinaryBlob
    if type(n)~="number" or n%1~=0 or n<1 or type(blob)~="string" or #blob<12 then return nil,"invalid" end
    if n>64*1024*1024 then return nil,"large" end
    local packed=#blob//4*3-(blob:sub(-2)=="==" and 2 or blob:sub(-1)=="=" and 1 or 0)
    if b.DataLength and packed~=b.DataLength then return nil,"invalid" end
    local signature
    if type(b.Hash)=="string" and #b.Hash==40 and b.Hash:match("^%x+$") and b.Hash:find("[^0]") then
        signature=b.Hash..":"..n..":"..packed..":"..blob:sub(-12)
        if job.signature==signature then return nil,"ready" end
    end
    local raw=Inflate.decode(blob,n,step)
    step()
    local data,reason=Reader.parse(raw,job.map,job.id,step)
    if not data then return nil,reason end
    step()
    if read(path,maxFile)~=s then return nil,"changing" end
    data.stamp=start
    job.signature=signature
    return data,"ready"
end

function I.start(dir,map,id,remote,owner,host)
    return {dir=dir,map=map,id=id,remote=remote,owner=owner,host=host,status="loading",nextAt=0}
end
function I.poll(job,log)
    local now=os.time()
    if not job.co then
        if now<job.nextAt then return end
        if not coroutine or not coroutine.create or not os.clock then
            job.status,job.initial,job.nextAt="runtime",true,math.huge
            return
        end
        job.co=coroutine.create(scan)
    end
    job.tick,job.steps=os.clock(),0
    local ok,data,status=coroutine.resume(job.co,job)
    if ok and coroutine.status(job.co)~="dead" then return end
    job.co=nil
    if not ok then data,status=nil,"invalid" end
    job.initial=true
    job.nextAt=now+(status=="ready" and 30 or status=="changing" and 3 or 12)
    if job.status~=status or (data and data.key~=job.key) then
        log("local import: "..status..(data and (" / "..#data.points.." points, "..#data.machines.." machines") or ""))
    end
    job.status=status
    if data then job.pending=data end
end
function I.label(job)
    local k=job and job.status
    if job and job.pending then return tr("Aktualisierung beim Schließen","Update on map close") end
    if k=="ready" then return tr("Spielstand synchronisiert","Local save synced") end
    if k=="remote" then return tr("Server · nur Live-Daten","Server · live data only") end
    if k=="setup" then return tr("Setup erneut starten","Run setup again") end
    if k=="missing" then return tr("Warte auf lokalen Spielstand","Waiting for local save") end
    if k=="ambiguous" then return tr("Mehrere lokale Spielstände","Multiple local saves") end
    if k=="large" then return tr("Spielstand zu groß","Save too large") end
    if k=="mismatch" then return tr("Andere Welt im Spielstand","Save does not match") end
    if k=="loading" then return tr("Lese Spielstand …","Reading save …") end
    if k=="runtime" or k=="name" then return tr("Auto-Import nicht verfügbar","Auto-import unavailable") end
    return tr("Import wird wiederholt","Retrying import")
end
return I
