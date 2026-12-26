-- Prospect Atlas | SPDX-License-Identifier: Apache-2.0
-- Lua 5.4. One canonical Base64-encoded RFC 1950 stream, no dictionary.
-- Work is local to decode() so the caller may yield in step() or abandon a job.
local I = {}
local MAX_RAW, MAX_PACKED = 64*1024*1024, 65*1024*1024
local byte, char, concat, unpack = string.byte, string.char, table.concat, table.unpack
local function fail(why) error("Atlas inflate: "..why, 0) end
local function idle() end

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local codes = {}
for i=1,#alphabet do codes[byte(alphabet,i)] = i-1 end

local function base64(s, step)
    if type(s)~="string" or #s<12 or #s%4~=0 or #s>((MAX_PACKED+2)//3)*4 then
        fail("invalid Base64 size")
    end
    local last = #s
    local pad = byte(s,last)==61 and (byte(s,last-1)==61 and 2 or 1) or 0
    if last//4*3-pad>MAX_PACKED then fail("compressed size limit") end
    local parts, buf, n = {}, {}, 0
    for i=1,last,4 do
        local a,b,c,d=byte(s,i,i+3)
        a,b,c,d=codes[a],codes[b],codes[c],codes[d]
        if i==last-3 then
            if pad>=1 then d=0 end
            if pad==2 then c=0 end
        end
        if not (a and b and c and d) then fail("invalid Base64 character") end
        buf[n+1]=(a<<2)|(b>>4)
        buf[n+2]=((b&15)<<4)|(c>>2)
        buf[n+3]=((c&3)<<6)|d
        n=n+3
        if n==768 or i==last-3 then
            if i==last-3 then
                if (pad==2 and (b&15)~=0) or (pad==1 and (c&3)~=0) then
                    fail("nonzero Base64 padding bits")
                end
                n=n-pad
            end
            parts[#parts+1]=char(unpack(buf,1,n))
            n=0
            step()
        end
    end
    return concat(parts)
end

-- Canonical Huffman codes. The short table has at most 512 entries.
-- Longer codes use sparse keys with a leading bit to encode their width.
local function tree(widths, kind)
    local counts, max = {}, 0
    for i=1,15 do counts[i]=0 end
    for i=1,#widths do
        local w=widths[i]
        if w>0 then
            counts[w]=counts[w]+1
            if w>max then max=w end
        end
    end
    if max==0 then
        if kind=="distance" then return nil end -- all-literal block
        fail("empty Huffman tree")
    end
    local left, nextCode=1,{}
    for w=1,max do
        left=left*2-counts[w]
        if left<0 then fail("oversubscribed Huffman tree") end
        nextCode[w]=(1<<w)-left-counts[w]
    end
    if left>0 and (max~=1 or kind=="codes") then fail("incomplete Huffman tree") end
    local short=math.min(9,max)
    local mask=(1<<short)-1
    local t={mask=mask,max=max}
    for i=1,#widths do
        local w=widths[i]
        if w>0 then
            local code,rev=nextCode[w],0
            nextCode[w]=code+1
            for _=1,w do rev=(rev<<1)|(code&1);code=code>>1 end
            local entry=((i-1)<<4)|w
            if w<=short then
                for index=rev,mask,1<<w do t[index]=entry end
            else
                t[rev&mask]=0
                t[(1<<w)|rev]=entry
            end
        end
    end
    return t
end

local fixedLit, fixedDist
do
    local l,d={},{}
    for i=0,287 do l[i+1]=i<144 and 8 or i<256 and 9 or i<280 and 7 or 8 end
    for i=1,32 do d[i]=5 end
    fixedLit,fixedDist=tree(l,"literal"),tree(d,"distance")
end
local order={16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15}
local lenBase={3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258}
local lenBits={0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0}
local distBase={1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577}
local distBits={0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13}

function I.decode(encoded, expected, step)
    if type(expected)~="number" or not math.tointeger(expected) or expected<0 or expected>MAX_RAW then
        fail("invalid output size")
    end
    if step==nil then step=idle end
    if type(step)~="function" then fail("invalid step") end
    local src=base64(encoded,step)
    encoded=nil
    local cmf,flg=byte(src,1,2)
    if (cmf&15)~=8 or (cmf>>4)>7 or ((cmf<<8)|flg)%31~=0 then fail("invalid zlib header") end
    if (flg&32)~=0 then fail("preset dictionary unsupported") end
    local window=1<<((cmf>>4)+8)
    local pos,last,bits,count=3,#src-4,0,0
    local function fill(w)
        while count<w and pos<=last do
            bits=bits|(byte(src,pos)<<count)
            pos,count=pos+1,count+8
        end
    end
    local function read(w)
        if count<w then
            fill(w)
            if count<w then fail("truncated stream") end
        end
        local v=bits&((1<<w)-1)
        bits,count=bits>>w,count-w
        return v
    end
    local function symbol(t)
        if count<t.max then fill(t.max) end
        local e=t[bits&t.mask]
        if e==0 then
            for w=10,t.max do
                local mark=1<<w
                e=t[mark|(bits&(mark-1))]
                if e then break end
            end
        end
        if not e then fail("invalid Huffman code") end
        local w=e&15
        if w>count then fail("truncated Huffman code") end
        bits,count=bits>>w,count-w
        return e>>4
    end
    local function dynamic()
        local nl,nd,nc=read(5)+257,read(5)+1,read(4)+4
        if nl>286 or nd>30 then fail("invalid alphabet size") end
        local lengths={}
        for i=1,19 do lengths[i]=0 end
        for i=1,nc do lengths[order[i]+1]=read(3) end
        local codesTree=tree(lengths,"codes")
        local widths={}
        while #widths<nl+nd do
            local v,n=symbol(codesTree),1
            if v==16 then
                if #widths==0 then fail("missing previous width") end
                v,n=widths[#widths],read(2)+3
            elseif v==17 then v,n=0,read(3)+3
            elseif v==18 then v,n=0,read(7)+11 end
            if #widths+n>nl+nd then fail("code run overflow") end
            for _=1,n do widths[#widths+1]=v end
        end
        if widths[257]==0 then fail("missing end code") end
        local l=table.move(widths,1,nl,1,{})
        local d=table.move(widths,nl+1,nl+nd,1,{})
        return tree(l,"literal"),tree(d,"distance")
    end

    -- One rolling 32 KiB dictionary. Flush aligned 1 KiB spans into strings.
    -- Adler is updated on every byte and reduced before each cooperative yield.
    local ring,parts={},{}
    local size,a,b=0,1,0
    local function flush(n)
        local endAt=((size-1)&32767)+1
        parts[#parts+1]=char(unpack(ring,endAt-n+1,endAt))
        a,b=a%65521,b%65521
        step()
    end
    local final
    repeat
        step() -- also limits latency for sequences of empty blocks
        final=read(1)
        local kind=read(2)
        if kind==0 then
            pos=pos-(count>>3)
            count,bits=0,0
            if pos+3>last then fail("missing stored length") end
            local n,inv
            n,inv,pos=string.unpack("<I2I2",src,pos)
            if (n~inv)~=65535 or pos+n-1>last then fail("invalid stored block") end
            if size+n>expected then fail("output overflow") end
            for i=pos,pos+n-1 do
                local v=byte(src,i)
                ring[(size&32767)+1]=v
                size=size+1
                a=a+v;b=b+a
                if (size&1023)==0 then flush(1024) end
            end
            pos=pos+n
        elseif kind==3 then fail("reserved block type")
        else
            local lit,dist=fixedLit,fixedDist
            if kind==2 then lit,dist=dynamic() end
            while true do
                local code=symbol(lit)
                if code<256 then
                    if size>=expected then fail("output overflow") end
                    ring[(size&32767)+1]=code
                    size=size+1
                    a=a+code;b=b+a
                    if (size&1023)==0 then flush(1024) end
                elseif code==256 then break
                else
                    local i=code-256
                    if i>29 or not dist then fail("invalid length code") end
                    local n=lenBase[i]+read(lenBits[i])
                    local j=symbol(dist)+1
                    if j>30 then fail("reserved distance code") end
                    local back=distBase[j]+read(distBits[j])
                    if back>window or back>size then fail("distance out of range") end
                    if size+n>expected then fail("output overflow") end
                    for _=1,n do
                        local v=ring[((size-back)&32767)+1]
                        ring[(size&32767)+1]=v
                        size=size+1
                        a=a+v;b=b+a
                        if (size&1023)==0 then flush(1024) end
                    end
                end
            end
        end
    until final==1
    if pos<=last or count>=8 then fail("extra compressed bytes") end
    if size~=expected then fail("output length mismatch") end
    if (size&1023)~=0 then flush(size&1023) end
    if ((b<<16)|a)~=string.unpack(">I4",src,last+1) then fail("Adler-32 mismatch") end
    step()
    return concat(parts)
end

return I
