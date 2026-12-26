-- Prospect Atlas | Apache-2.0
-- Runtime UMG map. Input stays in the game's map menu. No simulated keys or game commands.
-- Editor adapted from icarus-orbital-notepad and modified for short searchable notes.
local UI=require("atlasui")
local Lang=require("atlaslang")
local tr=Lang.t
local Auto=require("atlasimport")
local job
local J=require("journal")
local Machines=require("atlasmachines")
local Missions=require("atlasmissions")
local V=require("atlasveins")
local Tiles=require("atlastiles")
local Symbols=require("atlassymbols")
local rightQueued=false
local Icons=require("atlasicons")
local Routes=require("atlasroute")
local route,zoomQueue=nil,0
local MAX_ZOOM=160
local sky={86,186,245}
local rule={57,78,101}
local selected={29,60,83}
local bronze={79,56,28}
local azure={28,129,211}
local Maps=require("mapdata")
local linear=require("identity").linear
local A={}
local dir,log,u,j,world,open,armed,original,request,reset,escape,clock
local function col(rgb) return linear(rgb[1],rgb[2],rgb[3]) end
local ink={13,22,36}
local dark={14,22,33}
local row={27,42,59}
local light={236,242,250}
local muted={166,187,209}
local gold={255,190,69}
local sea={84,230,193}
local active={44,75,108}
local function color(tb,c)
    tb:SetColorAndOpacity({SpecifiedColor=col(c),ColorUseRule=0})
end
local function rectangle(x,y,w,h,c,z,hit)
    local im,slot=UI.newImage(u,u.panel,"Rect",nil,z)
    im:SetColorAndOpacity(col(c))
    UI.place(slot,x,y,w,h)
    im:SetVisibility(hit and 0 or 3)
    return im,slot
end
local function label(x,y,size,c,z)
    local t,s=UI.newLabel(u,size)
    s:SetZOrder(z or 30)
    s:SetPosition({X=x,Y=y})
    t:SetVisibility(3)
    color(t,c)
    return {t=t,s=s,c=c}
end
local function text(o,v,c)
    if o.v~=v then o.t:SetText(FText(v));o.v=v end
    if c and o.c~=c then color(o.t,c);o.c=c end
end
local function caption(x,y,size,c,v)
    local a=label(x,y,size,c)
    text(a,v)
    return a
end
local function hitbox(x,y,w,h,z)
    local b=UI.construct("Button",u.tree,"Click")
    UI.place(UI.add(u.panel,b,z),x,y,w,h)
    b:SetRenderOpacity(0.002)
    pcall(function() b.IsFocusable=false end)
    b:SetVisibility(0)
    return b
end
local function button(id,x,y,w,h,txt,fn,size,centered)
    local fs=size or u.font
    local bg=rectangle(x,y,w,h,row,24)
    local title=caption(x+(centered and w/2 or 9),y+(h-fs*1.6)*.5,fs,light,txt)
    if centered then title.s:SetAlignment({X=.5,Y=0}) end
    local b={btn=hitbox(x,y,w,h,31),bg=bg,fn=fn,title=title,group=u.group,fs=fs}
    if id=="minerals" or id=="layers" or id:match("^ore_") or id=="track" or id=="grid" or id=="relief" or id=="everyOre" then
        b.strip=rectangle(x,y+h-2,w,2,sky,25)
        UI.show(b.strip,false)
    end
    u.buttons[id]=b
    return b
end
local function iconFor(p,slot,x,y,size,z)
    local path,tint=Icons.get(p.kind or "pin",p.raw)
    local custom=Symbols.texture(p.symbol,u.info.pc)
    if custom then path,tint="ms:"..p.symbol,Symbols.colors[p.palette] or gold end
    if not slot.image then slot.image,slot.is=UI.newImage(u,u.panel,"Icon",nil,z) end
    if slot.path~=path or slot.tint~=tint then
        local tex=custom or UI.loadTexture(path)
        slot.tint=tint
        if tex then
            slot.image:SetBrushFromTexture(tex,false)
            slot.image:SetColorAndOpacity(col(tint))
            slot.path=path
        else
            slot.path=false
        end
    end
    if slot.path then
        UI.place(slot.is,x-size*.5,y-size*.5,size,size)
        UI.show(slot.image,true)
        return true
    end
    UI.show(slot.image,false)
    return false
end
-- A native UMG scroll area receives wheel events even when ICARUS is in UI-only input mode.
-- Keep pointer input above the map tiles, never above the separate controls.
local function canvasControl()
    local sc
    local ok,err=pcall(function()
        sc=UI.construct("ScrollBox",u.tree,"Wheel")
        -- Configure before Slate creates its SScrollBox. UE4.27 has a
        -- property even on builds without a callable setter for it.
        pcall(function() sc.bAllowRightClickDragScrolling=false end)
        pcall(function() sc.AllowRightClickDragScrolling=false end)
        UI.place(UI.add(u.panel,sc,15),0,0,u.w,u.h-39)
        sc:SetVisibility(0)
        sc:SetRenderOpacity(.002)
        pcall(function()sc:SetScrollBarVisibility(1)end)
        pcall(function()sc:SetAnimateWheelScrolling(false)end)
        pcall(function()sc:SetConsumeMouseWheel(1)end)
        pcall(function()sc:SetAllowOverscroll(false)end)
        pcall(function()sc:SetAllowRightClickDragScrolling(false)end)
        local box=UI.construct("SizeBox",u.tree,"WheelArea")
        box:SetHeightOverride(16384)
        box:SetWidthOverride(u.w)
        local btn=UI.construct("Button",u.tree,"Surface")
        pcall(function()btn.IsFocusable=false end)
        btn:SetVisibility(0)
        box:AddChild(btn)
        sc:AddChild(box)
        sc:SetScrollOffset(6000)
        local start=sc:GetScrollOffset()
        if type(start)~="number" then error("missing scroll offset") end
        u.wheel=sc;u.offset=nil;u.dragButton=btn
    end)
    if not ok then
        if sc then sc:SetVisibility(1) end
        log("Wheel fallback: "..tostring(err))
        u.dragButton=hitbox(0,0,u.w,u.h-39,15)
    end
end
local function edit(x,y,w,h,hint)
    rectangle(x,y,w,h,ink,24)
    local e=UI.construct("MultiLineEditableText",u.tree,"Editor")
    pcall(function()
        e.AutoWrapText=true
        local st=e.WidgetStyle
        st.Font.Size=u.font
        st.ColorAndOpacity.ColorUseRule=0
        local c=st.ColorAndOpacity.SpecifiedColor
        c.R,c.G,c.B,c.A=.85,.92,.93,1
    end)
    e:SetHintText(FText(hint))
    e:SetClipping(1)
    UI.place(UI.add(u.panel,e,33),x+8,y+5,w-16,h-9)
    e:SetVisibility(0)
    return e
end
local function save()
    u.message=j:save() and tr("Lokal gespeichert","Saved locally") or tr("Speichern fehlgeschlagen","Save failed")
    u.dirty=true
end
local function selectPoint(p)
    u.stock,u.blockFocus,u.lastHit,u.deferSide=nil,nil,nil,nil
    u.context,u.picking=nil,false
    u.iconId,u.palette=p and p.symbol or nil,p and p.palette or 1
    u.selected=p
    u.confirm=nil
    u.edit:SetText(FText(p and p.note or ""))
    u.message=nil
    u.dirty=true
end
local function pin()
    local p=u.selected
    if not p then return end
    local mission=p.mission and Lang.name(p)
    if not p.id or p.mission then
        local added=j:add("pin",math.floor(p.x),math.floor(p.y),nil)
        if not added then return end
        p=added
        u.context,u.picking=nil,false
        if not u.iconId then u.iconId,u.palette=p.symbol,p.palette or 1 end
        u.selected=p
    end
    local v=u.edit:GetText():ToString():gsub("[%c]"," ")
    if mission and v=="" then
        v=p.note~="" and p.note or mission
        u.edit:SetText(FText(v))
    end
    p.note=UI.shorten(v,140)
    p.symbol,p.palette=u.iconId,u.iconId and u.palette or nil
    return p
end
local function center(info,zoom)
    u.cx,u.cy=info.x,info.y
    u.zoom=zoom or math.max(5,u.zoom or 5)
    u.dirty=true
end
local function zoomTo(k,mx,my)
    u.lastHit,u.deferSide=nil,nil
    local old=u.zoom
    local z=math.max(1,math.min(MAX_ZOOM,k))
    local ratio=(1-old/z)/u.k
    u.cx=u.cx+(mx-u.mid)*ratio
    u.cy=u.cy+(my-u.h/2)*ratio
    u.zoom=z
    j.zoom=z
    u.dirty=true
end
-- Each sidebar section is a real UMG panel. Collapsed sections cannot
-- intercept a click on a button underneath them or on the map.
local function group(name,width,level,fn)
    local parent,old=u.panel,u.group
    local panel=UI.construct("CanvasPanel",u.tree,"Section")
    local slot=UI.add(parent,panel,level)
    UI.place(slot,0,0,width,u.h)
    u.groups[name]={panel=panel,slot=slot}
    u.panel,u.group=panel,name
    fn()
    u.panel,u.group=parent,old
end
local function showGroup(name,on)
    local g=u.groups[name]
    if g and g.visible~=on then
        g.visible=on
        g.panel:SetVisibility(on and 4 or 1)
    end
end
local function fitted()
    u.cx,u.cy=(j.m.minX+j.m.maxX)/2,(j.m.minY+j.m.maxY)/2
    u.zoom=1
    u.dirty=true
end
local function expand(on)
    u.side=on and u.fullSide or 0
    u.mid=(u.w+u.side)/2
    showGroup("side",on)
    u.groups.tools.slot:SetPosition({X=u.side,Y=0})
    text(u.buttons.fold.title,on and "<" or ">")
    u.dirty=true
end
local function gotoPoint(p)
    if not p then return end
    u.cx,u.cy=p.x,p.y
    u.zoom=math.max(6,math.min(12,u.zoom))
    selectPoint(p)
    if u.side==0 then expand(true) end
end
local function clearQuery()
    u.search:SetText(FText(""))
    j.query=""
    selectPoint(nil)
    u.dirty=true
end
local function oreMode(raw)
    if raw and not j.oreOnly then
        u.oldView={u.cx,u.cy,u.zoom}
    end
    if not j:setOreOnly(raw) then return end
    clearQuery()
    if raw then
        fitted()
    elseif u.oldView then
        u.cx,u.cy,u.zoom=table.unpack(u.oldView)
        u.oldView=nil
    end
    j.zoom=u.zoom
    save()
end
local function setAll(on)
    if j.oreOnly then oreMode(nil) end
    clearQuery()
    j.stars,j.openOnly=false,false
    for k in pairs(j.filters) do j.filters[k]=on end
    save()
end
local function rightText(x,y,size,c,v)
    local t=caption(x,y,size,c,v)
    t.s:SetAlignment({X=1,Y=0})
    return t
end
local function withIcon(b,kind,raw,x,y,h)
    local d=math.min(26,h-5)
    iconFor({kind=kind,raw=raw},b,x+6+d/2,y+h/2,d,26)
    b.title.s:SetPosition({X=x+d+11,Y=y+(h-b.fs*1.6)*.5})
end
local pageSize=8
local function closeStock()
    u.stock,u.blockFocus,u.stockRows=nil,nil,nil
    u.dirty=true
end
local function stockOpen(p)
    u.stock=p.cave
    u.stockPage=1;u.stockRows=V.page(u.stock,u.info)
    u.context,u.blockFocus,u.lastHit=nil,nil,nil
    u.message=nil;u.dirty=true
end
local function makeStock()
    local w,h,f=u.fullSide,u.h,u.font
    local pad=math.floor(w*.042)
    local wide=w-2*pad
    local step=math.floor((h-2*pad)/18)
    local small=math.max(9,f-1)
    group("stock",w,56,function()
        rectangle(0,0,w,h,dark,20,true)
        local y=pad
        u.stockTitle=caption(pad,y,f+1,light,"")
        button("stockBack",w-pad-step,y-3,step,step,"×",closeStock,f+2,true)
        y=y+step
        u.stockStats=caption(pad,y,small,sky,"")
        y=y+step
        local size=(wide-9)/4
        for i,k in ipairs({"Auto",tr("Voll","Full"),tr("Teilweise","Partial"),tr("Leer","Empty")}) do
            local b=button("stockMode"..i,pad+(size+3)*(i-1),y,size,step-4,k,function()
                V.set(j,u.stock,i-1);save()
            end,small,true)
            b.mode=i-1
        end
        y=y+step
        u.stockNote=caption(pad,y,small,muted,"")
        y=y+step
        rectangle(pad,y,wide,4,rule,22)
        u.doneBar,u.doneSlot=rectangle(pad,y,1,4,sea,23)
        u.barY=y
        u.stockLegend=caption(pad,y+5,small,muted,"")
        u.stockLegendRight=rightText(w-pad,y+5,small,muted,"")
        y=y+step*1.1
        local width=math.floor(wide*.59)
        local rowH=math.floor(step*1.15)
        for i=1,pageSize do
            local left=button("stockGo"..i,pad,y,width-3,rowH-4,"",function()
                local v=u.buttons["stockGo"..i].v
                if v then
                    u.blockFocus=v
                    u.zoom=MAX_ZOOM;j.zoom=u.zoom
                    u.cx,u.cy=v.x,v.y;u.dirty=true
                end
            end,small)
            local right=button("stockSet"..i,pad+width,y,wide-width,rowH-4,"",function()
                local v=u.buttons["stockSet"..i].v
                if v then
                    V.set(j,v,((v.manual or 0)+3)%4)
                    save()
                end
            end,small,true)
            y=y+rowH
        end
        u.stockEmpty=caption(pad,math.floor(h*.44),small,muted,"")
        y=h-pad-step*3.4
        button("stockPrev",pad,y,step,step-3,"‹",function()
            u.stockPage=math.max(1,u.stockPage-1);u.dirty=true
        end,f+2,true)
        button("stockNext",w-pad-step,y,step,step-3,"›",function()
            u.stockPage=math.min(u.stockPages,u.stockPage+1);u.dirty=true
        end,f+2,true)
        u.stockCount=caption(pad+step+10,y+3,small,light,"")
        y=y+step*1.1
        button("stockVisited",pad,y,wide*.48,step-3,"",function()
            local p=u.selected;p.status=p.status%#J.states+1;save()
        end,small,true)
        button("stockClose",pad+wide*.49,y,wide*.51,step-3,tr("Zurück","Back"),closeStock,small,true)
        u.stockHint=caption(pad,y+step+2,small,sea,"")
    end)
    u.rockMarks={}
end
local function stockView()
    local g=u.stock
    if not g then return end
    local n=#g.list
    local current=Lang.data(V.caveLabel[g.state])
    local p=u.selected
    text(u.stockTitle,p.cell.."   "..p.raw.."   /   "..current)
    text(u.stockStats,n>0 and (g.done..tr(" von "," of ")..n..tr(" abgebaut · "," mined · ")..g.partial..tr(" teilweise"," partial")) or tr("Höhlenstatus von Hand setzen","Set cave status manually"))
    text(u.stockNote,g.manual and tr("Manuell · Auto übernimmt Blockstände","Manual · Auto uses node states") or
        n>0 and (g.full..tr(" vorhanden · "," intact · ")..(n-g.done-g.partial-g.full)..tr(" ungeprüft"," unchecked")) or tr("Keine gesicherten Blockpositionen","No confirmed node positions"))
    text(u.stockLegend,n>0 and tr("Auf Karte zeigen","Show on map") or "")
    text(u.stockLegendRight,n>0 and tr("Zustand ändern","Change state") or "")
    text(u.stockEmpty,n>0 and "" or tr("Für diese Höhle fehlen Einzeldaten.","No node data for this cave."))
    UI.show(u.doneBar,g.done>0)
    if g.done>0 then UI.place(u.doneSlot,u.pad,u.barY,(u.fullSide-2*u.pad)*g.done/n,4) end
    u.stockPages=math.max(1,math.ceil(n/pageSize))
    text(u.stockCount,n>0 and (tr("Seite ","Page ")..u.stockPage.." / "..u.stockPages) or "")
    text(u.buttons.stockVisited.title,Lang.data(J.states[p.status]))
    for i=1,pageSize do
        local v=u.stockRows[pageSize*(u.stockPage-1)+i]
        local left,right=u.buttons["stockGo"..i],u.buttons["stockSet"..i]
        for _,b in ipairs({left,right}) do
            b.v,b.hidden=v,not v
            b.btn:SetVisibility(v and 0 or 1)
            UI.show(b.bg,v~=nil);UI.show(b.title.t,v~=nil)
        end
        if v then
            local a=v.manual or v.auto or 0
            local d=math.floor(V.distance(v,u.info)+.5)
            local dist=d>=1000 and string.format("%.1f km",d/1000) or d.." m"
            text(left.title,string.format("%02d  %s  %s",v.id,Lang.data(V.label(v)),dist))
            right.tone=a==3 and muted or a==2 and gold or a==1 and sea or light
            text(right.title,(v.manual and "* " or "")..Lang.data(V.blockLabel[a]),right.tone)
        end
    end
    text(u.stockHint,u.message==tr("Speichern fehlgeschlagen","Save failed") and u.message or n>0 and tr("* Handwert · Weiterklicken für Auto","* Manual · Click to cycle to Auto") or tr("Gilt für diese Welt","Applies to this prospect"))
end
local function stockMarks()
    local shown=0
    if u.stock and u.zoom>=35 then
        local function put(v,focus)
            local x,y=u.mid+(v.x-u.cx)*u.k,u.h*.5+(v.y-u.cy)*u.k
            if x<u.side+14 or x>u.w-14 or y<50 or y>u.h-54 then return end
            shown=shown+1
            local m=u.rockMarks[shown]
            if not m then
                m=label(0,0,math.max(9,u.font-2),light,16)
                m.bg,m.box=rectangle(0,0,1,1,dark,15)
                m.s:SetAlignment({X=.5,Y=.5})
                u.rockMarks[shown]=m
            end
            local size=math.max(19,u.font*1.6)
            local state=v.manual or v.auto
            UI.place(m.box,x-size*.5,y-size*.5,size,size)
            m.bg:SetColorAndOpacity(col(focus and gold or ink))
            m.s:SetPosition({X=x,Y=y})
            text(m,string.format("%02d",v.id),focus and ink or state==3 and muted or state==2 and gold or state==1 and sea or sky)
            UI.show(m.t,true);UI.show(m.bg,true)
        end
        for i=1,pageSize do
            local v=u.stockRows[(u.stockPage-1)*pageSize+i]
            if v and v~=u.blockFocus then put(v,false) end
        end
        if u.blockFocus then put(u.blockFocus,true) end
    end
    for i=shown+1,#u.rockMarks do
        local m=u.rockMarks[i];UI.show(m.t,false);UI.show(m.bg,false)
    end
end


local function sides()
    local w,h,f=u.fullSide,u.h,u.font
    local pad=math.floor(w*.042)
    local b=w-2*pad
    local half=math.floor((b-6)/2)
    local compact=h<810
    local rowFont=compact and math.max(10,f-1) or f
    local small=math.max(9,f-2)
    local line=math.floor(h*.038)
    local hi=math.max(26,line)
    local gap=compact and 3 or 5
    local top=math.floor(h*.060)+6
    local tabs=top+hi+gap*2
    local start=tabs+hi+gap*2
    local cut=math.floor(h*.697)
    local bottom=cut+math.floor(line*.28)
    local ch=math.floor((h-bottom-7)/7.6)
    local headerH=math.floor(math.max(16,line*.66))
    local short=math.max(9,math.min(f-1,math.floor(w/25)))
    rectangle(0,0,w,h,dark,20,true)
    rectangle(w-1,0,1,h,rule,21)
    rectangle(0,0,4,top-6,sky,21)
    local logo={}
    iconFor({kind="radar"},logo,pad+hi*.44,(top-6)*.5,hi*.90,23)
    caption(pad+hi+5,math.floor(top*.055),f+2,light,"Prospect Atlas")
    caption(pad+hi+5,math.floor(top*.50),small,sky,UI.shorten(j.m.label.."  /  "..j.prospect,26))
    rightText(w-pad,math.floor(top*.14),small-1,sea,"OFFLINE")
    rectangle(pad,top,b,hi,rule,22)
    u.search=edit(pad+1,top+1,b-hi-1,hi-2,tr("Suchen …","Search …"))
    if j.query~="" then u.search:SetText(FText(j.query)) end
    button("resetSearch",w-pad-hi,top+1,hi-1,hi-2,"×",clearQuery,f+1,true)
    button("layers",pad,tabs,half,hi,tr("Kartenfilter","Map filters"),function()
        if j.oreOnly then oreMode(nil) else clearQuery() end
    end,f,true)
    button("minerals",pad+half+6,tabs,half,hi,tr("Tiefenerz","Deep ore"),function()
        if not j.oreOnly or j.oreOnly~="*" then oreMode("*") else clearQuery() end
    end,f,true)
    local choices=cut-hi-gap*2
    button("starred",pad,choices,half,hi,tr("Favoriten","Favourites"),function()
        j.stars=not j.stars;selectPoint(nil)
    end,rowFont,true)
    button("open",pad+half+6,choices,half,hi,tr("Unerledigt","Unfinished"),function()
        j.openOnly=not j.openOnly;selectPoint(nil)
    end,rowFont,true)
    local finish=choices-gap
    group("layers",w,33,function()
        local y=start
        local sections={
            {tr("ORTE","PLACES"),{"mission","pin","imported","cave","possible"}},
            {tr("ROHSTOFFE","RESOURCES"),{"ore","under","exotic","potential","oil","enzyme"}},
            {tr("BASIS","BASE"),{"machine","base","pod","bed","drop"}}
        }
        local n=1
        for _,g in ipairs(J.groups) do
            if (j.count[g[1]] or 0)>0 or g[1]=="pin" or g[1]=="machine" or g[1]=="mission" then n=n+1 end
        end
        local step=math.floor((finish-start-headerH*3)/n)
        local bh=step-math.max(2,gap-2)
        button("all",pad,y,half,bh,tr("Alle ein","Show all"),function()setAll(true)end,rowFont,true)
        button("none",pad+half+6,y,half,bh,tr("Alle aus","Hide all"),function()setAll(false)end,rowFont,true)
        y=y+step
        for _,cat in ipairs(sections) do
            caption(pad+3,y+1,small,sky,cat[1])
            y=y+headerH
            for _,id in ipairs(cat[2]) do
                local g=J.by[id]
                if (j.count[id] or 0)>0 or id=="pin" or id=="machine" or id=="mission" then
                    local split=(id=="ore" or id=="mission") and math.floor(b*.255) or 0
                    local width=b-split
                    local item=button(id,pad,y,width,bh,Lang.data(g[2]),function()
                        clearQuery()
                        j.filters[id]=not j.filters[id]
                        save()
                    end,rowFont)
                    withIcon(item,id,nil,pad,y,bh)
                    local sw=math.min(24,bh*.76)
                    local px=pad+width-9-sw
                    item.count=rightText(px-10,y+(bh-small*1.6)/2,small,muted,"")
                    item.switch=rectangle(px,y+bh/2-sw*.23,sw,sw*.46,muted,26)
                    item.dot,item.slot=rectangle(0,0,1,1,light,27)
                    item.left,item.top,item.dotSize=px+1,y+bh/2-sw*.23+1,sw*.46-2
                    item.slide=sw*.54
                    if id=="mission" then
                        button("showMission",pad+width+3,y,split-3,bh,tr("Zeigen","Show"),function()
                            local targets=j.missions or {}
                            if #targets==0 then
                                u.message=tr("Kein Signal · F6 für Originalkarte","No signal · F6 for game map")
                                u.dirty=true
                                return
                            end
                            local index=1
                            for a,p in ipairs(targets) do
                                if u.selected==p then index=a%#targets+1;break end
                            end
                            local wasOff=not j.filters.mission
                            clearQuery()
                            j.stars,j.openOnly,j.filters.mission=false,false,true
                            gotoPoint(targets[index])
                            if wasOff then j:save() end
                            u.message="Mission  "..index.." / "..#targets..(#targets>1 and tr("   ·   Zeigen wechselt","   ·   Show cycles targets") or tr("   ·   Doppelklick setzt Ziel","   ·   Double-click to track"))
                        end,small,true)
                    elseif split>0 then
                        button("types",pad+width+3,y,split-3,bh,tr("Sorten  >","Types  >"),function()oreMode("*")end,small,true)
                    end
                    y=y+step
                end
            end
        end
    end)
    group("ores",w,33,function()
        local y=start
        u.oreHeading=caption(pad+2,y,small,sky,tr("OBERFLÄCHE","SURFACE"))
        u.oreTally=rightText(w-pad,y,small,light,"")
        y=y+headerH+2
        local n=math.ceil(#j.oreList/2)
        local step=math.floor((finish-y-headerH-3)/(math.max(n,1)+1))
        local bh=step-gap
        button("everyOre",pad,y,half,bh,tr("Alle Sorten","All types"),function()oreMode("*")end,rowFont,true)
        button("exitOre",pad+half+6,y,half,bh,tr("Filter lösen","Clear filter"),function()oreMode(nil)end,rowFont,true)
        y=y+step
        if n==0 then
            caption(pad+3,y+4,small,sky,tr("Keine Vorkommen importiert","No deposits imported"))
            u.importHint=caption(pad+3,y+headerH+8,small,muted,Auto.label(job))
            caption(pad+3,y+headerH*2+12,small,muted,tr("Lokale Welt als Host laden","Host a local prospect"))
        end
        for i,raw in ipairs(j.oreList) do
            local x=pad+((i-1)%2)*(half+6)
            local ay=y+math.floor((i-1)/2)*step
            local name=Lang.data(J.ores[raw] or raw)
            local item=button("ore_"..raw,x,ay,half,bh,name,function()
                oreMode(j.oreOnly==raw and "*" or raw)
            end,short)
            item.raw=raw
            withIcon(item,"ore",raw,x,ay,bh)
            item.count=rightText(x+half-7,ay+(bh-small*1.6)*.5,small,muted,tostring(j.oreCounts[raw]))
        end

        caption(pad+2,finish-headerH,small,muted,tr("Nur Oberfläche  ·  ohne Höhlenerz","Surface only  ·  excludes cave ore"))
    end)
    rectangle(pad,cut,b,1,rule,23)
    group("near",w,34,function()
        local y=bottom
        u.nearTitle=caption(pad,y,small,sky,tr("IN DER NÄHE","NEARBY"))
        u.totalText=rightText(w-pad,y,small,light,"")
        y=y+ch*.89
        local dy=math.floor(ch*1.22)
        for i=1,4 do
            local item=button("near"..i,pad,y,b,dy-gap,"",function()
                gotoPoint(u.closest[i])
            end,rowFont)
            item.distance=rightText(w-pad-9,y+(dy-gap-small*1.6)*.5,small,sky,"")
            item.title.s:SetPosition({X=pad+math.min(26,dy-gap-5)+11,Y=y+(dy-gap-rowFont*1.6)*.5})
            item.iy,item.ih=y,dy-gap
            y=y+dy
        end
        u.emptyText=caption(pad+2,bottom+ch*1.44,rowFont,light,"")
        u.emptyHint=caption(pad+2,bottom+ch*2.35,small,muted,"")
        u.nearHint=caption(pad,bottom+ch*5.96,small,muted,"")
        u.nearFoot=caption(pad,bottom+ch*6.79,small,sea,"")
    end)
    group("detail",w,34,function()
        local y=bottom
        u.title=label(pad,y,f+1,light)
        button("closeDetail",w-pad-ch,y-2,ch,ch,"×",function()selectPoint(nil)end,f,true)
        u.detail=label(pad,y+ch*.84,small,sky)
        u.extra=label(pad,y+ch*1.56,small,muted)
        y=y+ch*2.35
        local d=math.floor(ch*1.36)
        u.style=button("style",pad,y,d,d,"",function()
            u.picking=not u.picking; u.context=nil;u.dirty=true
            if u.picking then u.symbolSearch:SetText(FText(""));u.findText=nil end
        end,small,true)
        u.styleAnchor={pad+d/2,y+d/2,math.floor(d*.67)}
        u.edit=edit(pad+d+4,y,b-d-4,d,tr("Name oder Notiz","Name or note"))
        y=y+ch*1.52
        local bh=ch-gap
        local function pair(a,c,ta,tc,fa,fc)
            button(a,pad,y,half,bh,ta,fa,rowFont,true)
            button(c,pad+half+6,y,half,bh,tc,fc,rowFont,true)
            y=y+ch
        end
        pair("track","save",tr("Als Ziel","Track"),tr("Speichern","Save"),function()
            local p=u.selected and u.selected.mission and u.selected or pin()
            if p then j.target=j.target~=p.id and p.id or nil;save() end
        end,function() if pin() then save() end end)
        pair("status","fav","Status",tr("Favorit","Favourite"),function()
            local p=pin()
            if p and p.cave then stockOpen(p)
            elseif p then p.status=p.status%#J.states+1;save() end
        end,function()
            local p=pin()
            if p then p.star=not p.star;save() end
        end)
        pair("remove","target",tr("Löschen","Delete"),tr("Zum Ziel","Target"),function()
            local p=u.selected
            if not p or not p.id or p.kind~="pin" then selectPoint(nil);return end
            if u.confirm==p then j:remove(p);selectPoint(nil);save() else u.confirm=p;u.message=tr("Nochmals klicken","Click again") end
        end,function()if j.target then gotoPoint(j.idx[j.target]) else center(u.info) end end)
        u.messageText=label(pad,y,small,sea)
    end)
    u.pad=pad
end

-- The symbol browser reuses one page of image widgets, even with 4,000 icons.
local PAGE=30
local function makePicker()
    local w,h,f=u.fullSide,u.h,u.font
    local pad=math.floor(w*.042)
    local wide=w-2*pad
    local head=math.max(24,math.floor(h*.043))
    local y=pad
    local d=math.floor(math.min(wide/6,(h*.88-head*5-pad*2)/5))
    local offset=(w-6*d)/2
    group("picker",w,55,function()
        rectangle(0,0,w,h,dark,20,true)
        caption(pad,y,f+1,light,tr("Symbol auswählen","Choose icon"))
        button("cancelPick",w-pad-head,y-3,head,head,"×",function()u.picking=false;u.dirty=true end,f+1,true)
        y=y+head+6
        u.symbolSearch=edit(pad,y,wide-head,head,tr("Haus, Gefahr, water …","House, danger, water …"))
        button("clearPick",w-pad-head,y,head,head,"×",function()u.symbolSearch:SetText(FText("")) end,f,true)
        y=y+head+5
        u.symbolStats=caption(pad,y,f-1,sky,"")
        y=y+head
        local x=math.floor(wide/8)
        for i,colr in ipairs(Symbols.colors) do
            local ox=pad+(i-1)*x
            local item=button("color"..i,ox,y,x-3,head-3,"",function()
                u.pickColor=i;u.drawn=0
            end,f,true)
            local a=math.min(head*.50,x*.55)
            rectangle(ox+(x-3-a)*.5,y+(head-3-a)*.5,a,a,colr,27)
            item.active=rectangle(ox,y+head-4,x-3,2,light,29)
        end
        y=y+head+6
        for i=1,PAGE do
            local px,py=offset+((i-1)%6)*d,y+math.floor((i-1)/6)*d
            local item=button("symbol"..i,px,py,d-3,d-3,"",function()
                local entry=u.matches[(u.page-1)*PAGE+i]
                if not entry then return end
                u.iconId,u.palette,u.picking,u.dirty=entry.id,u.pickColor,false,true
                u.message=tr("Symbol gewählt · Jetzt speichern","Icon selected · Save to apply")
            end,f,true)
            item.img,item.s=UI.newImage(u,u.panel,"Swatch",nil,26)
            UI.place(item.s,px+d*.17,py+d*.17,d*.60,d*.60)
            UI.show(item.img,false)
        end
        y=y+d*5+5
        button("prevPick",pad,y,head,head,"<",function()u.page=math.max(1,u.page-1);u.drawn=0 end,f+2,true)
        button("nextPick",w-pad-head,y,head,head,">",function()u.page=math.min(u.pages,u.page+1);u.drawn=0 end,f+2,true)
        u.symbolPage=caption(w/2,y+2,f,light,"")
        u.symbolPage.s:SetAlignment({X=.5,Y=0})
        y=y+head+8
        u.symbolName=caption(pad,y,f-1,muted,"")
        y=y+head
        button("defaultPick",pad,y,wide,head,tr("Standardsymbol","Default icon"),function()
            u.iconId,u.palette,u.picking,u.dirty=nil,1,false,true;u.message=tr("Standard · Jetzt speichern","Default · Save to apply")
        end,f,true)
    end)
end
local function updatePicker()
    local q=u.symbolSearch:GetText():ToString():gsub("[%c]","")
    if u.findText~=q then
        if not u.findText then u.pickColor=u.palette or 1 end
        u.findText=q;u.matches=Symbols.search(q)
        u.pages=math.max(1,math.ceil(#u.matches/PAGE))
        u.page,u.drawn=1,0
    end
    if u.drawn==0 then
        for i=1,PAGE do
            local item=u.buttons["symbol"..i]
            UI.show(item.img,false)
            text(item.title,"")
            item.hidden=(u.page-1)*PAGE+i>#u.matches
            item.btn:SetVisibility(item.hidden and 1 or 0);UI.show(item.bg,not item.hidden)
        end
        for i=1,#Symbols.colors do UI.show(u.buttons["color"..i].active,u.pickColor==i) end
        text(u.symbolStats,#u.matches..tr(" Symbole   /   Farbe wählen"," icons   /   Pick a colour"))
        text(u.symbolPage,u.page.."   /   "..u.pages)
    end
    for i=u.drawn+1,math.min(PAGE,u.drawn+4) do
        local item=u.buttons["symbol"..i]
        local entry=u.matches[(u.page-1)*PAGE+i]
        if entry then
            local tex=Symbols.texture(entry.id,u.info.pc)
            if tex then
                item.img:SetBrushFromTexture(tex,false)
                item.img:SetColorAndOpacity(col(Symbols.colors[u.pickColor]))
                UI.show(item.img,true)
            else text(item.title,"–",muted) end
        end
        u.drawn=i
    end
    local help=#u.matches>0 and tr("Symbol anklicken","Click an icon") or tr("Keine Symbole gefunden","No icons found")
    for i=1,u.drawn do
        local item=u.buttons["symbol"..i]
        if not item.hidden and item.btn:IsHovered() then
            local r=u.matches[(u.page-1)*PAGE+i]
            if r then help=UI.shorten(r.name,26) end
        end
    end
    text(u.symbolName,help)
end
local function makeContext()
    local w,f=math.max(190,u.font*15),u.font
    local step=math.max(29,math.floor(f*2.7))
    u.contextW,u.contextH=w,step*5+12
    group("context",w,54,function()
        rectangle(0,0,w,step*5+12,ink,20,true)
        rectangle(0,0,3,step*5+12,sky,21)
        u.contextTitle=caption(12,6,f,sky,"")
        local function action(id,i,title,fn)
            button(id,8,6+i*step,w-16,step-3,title,function()
                local c=u.context
                u.context=nil;u.dirty=true
                if c then fn(c) end
            end,f)
        end
        action("quickTarget",1,tr("Als Ziel","Track"),function(p)
            selectPoint(p);expand(true)
            if not p.id then p=pin() end
            if p then j.target=j.target~=p.id and p.id or nil;save() end
        end)
        action("quickPin",2,tr("Wegpunkt speichern","Save waypoint"),function(p)
            local id="pin:"..math.floor(p.x)..":"..math.floor(p.y)
            local mark=j.idx[id] or j:add("pin",math.floor(p.x),math.floor(p.y),nil)
            if mark then
                if mark.note=="" and p.id and p.kind~="pin" then mark.note=p.note~="" and p.note or Lang.name(p) end
                selectPoint(mark);expand(true);save()
            end
        end)
        action("quickRoute",3,tr("Zur Route","Add to route"),function(p)
            local ok,err=route:add(p.x,p.y)
            u.message=ok and route:summary() or tostring(err)
            u.confirmRoute=nil
        end)
        action("quickClose",4,tr("Schließen","Close"),function() end)
    end)
end

local function sidebar(info)
    local f,h,w=u.font,u.h,u.w
    u.fullSide=u.side
    u.groups,u.closest={},{}
    local function routeResult(ok,err)
        u.message=ok and route:summary() or tostring(err)
        u.dirty=true
    end
    group("side",u.fullSide,40,sides)
    makePicker()
    makeStock()
    makeContext()
    local wide=w-u.side>820
    local fs=wide and f or math.min(f,11)
    local th=math.max(30,math.floor(f*2.7))
    local tw=wide and 110 or math.max(64,math.min(86,math.floor((w-u.side-2*th-40)/6)))
    local top=14
    group("tools",w,36,function()
        local x=14
        local function tool(id,width,v,fn)
            button(id,x,top,width,th,v,fn,fs,true)
            x=x+width+3
        end
        tool("fold",th,"<",function() expand(u.side==0) end)
        tool("me",tw,wide and tr("F5  Standort","F5  Locate") or tr("Standort","Locate"),function() center(u.info) end)
        tool("fit",tw,tr("Übersicht","Overview"),fitted)
        tool("grid",tw-8,tr("Raster","Grid"),function()j.grid=j.grid==false;save()end)
        tool("relief",tw-8,"Relief",function()
            j.relief=not j.relief;Tiles.enabled=j.relief;save()
        end)
        tool("back",tw,wide and tr("F6  Original","F6  Game") or tr("Original","Game"),function()request=true end)
        tool("activeGoal",tw-14,tr("Zum Ziel","Target"),function()if j.target then gotoPoint(j.idx[j.target]) elseif u.closest[1] then gotoPoint(u.closest[1]) else expand(true);oreMode("*") end end)
        local y=h-th-54
        button("route",14,y,tw,th,"Route",function()
            u.routing=not u.routing;u.dirty=true
            u.confirmRoute=nil;u.message=route:summary()
        end,fs,true)
        group("routeTools",w,32,function()
            button("undo",17+tw,y,tw-13,th,tr("Zurück","Back"),function()routeResult(route:undo())end,fs,true)
            button("clear",7+2*tw,y,tw,th,tr("Leeren","Clear"),function()
                if u.confirmRoute then routeResult(route:clear());u.confirmRoute=nil
                else u.confirmRoute=true end
            end,fs,true)
            u.routeText=label(19+3*tw,y+(th-fs*1.6)*.5,fs,light)
        end)
        u.foot=label(14,h-30,fs,light)
        u.hint=label(14+tw+13,y+(th-fs*1.6)*.5,fs,light)
    end)
    rectangle(0,h-39,w,39,ink,21,true)
    rectangle(0,h-40,w,1,rule,21)
    local right=w-th-14
    button("plus",right,top,th,th,"+",function() zoomTo(u.zoom*1.5,u.mid,h/2) end,f+4,true)
    button("minus",right,top+th+3,th,th,"–",function() zoomTo(u.zoom/1.5,u.mid,h/2) end,f+4,true)
    u.scaleBar,u.scaleSlot=rectangle(w-140,h-55,120,3,light,23)
    u.scaleLabel=rightText(w-20,h-82,fs,light,"")
    u.tipBg,u.tipSlot=rectangle(0,0,1,1,ink,16)
    u.tip=label(0,0,f,light,17)
    expand(true)
end
local function reflect()
    local ores=j.oreOnly~=nil
    local detail=u.selected~=nil
    local measuring=u.routing or #route.points>0
    showGroup("layers",not ores)
    showGroup("ores",ores)
    showGroup("near",not detail)
    showGroup("detail",detail)
    showGroup("routeTools",measuring)
    showGroup("tools",true)
    showGroup("picker",u.picking and detail and u.side>0 or false)
    showGroup("context",u.context~=nil)
    showGroup("stock",u.stock~=nil and detail and u.side>0)
    stockView()
    stockMarks()
    if detail then
        local a=u.styleAnchor
        local root=u.panel;u.panel=u.groups.detail.panel
        iconFor({kind=u.selected.kind,raw=u.selected.raw,symbol=u.iconId,palette=u.palette},u.style,a[1],a[2],a[3],27)
        u.panel=root
    end
    if u.searchType~=ores then
        u.searchType=ores
        u.search:SetHintText(FText(ores and tr("Erz oder Feld suchen","Search ore or grid") or tr("Erz, Feld oder Notiz suchen","Search ore, grid or notes")))
    end
    if ores then
        text(u.oreHeading,j.oreOnly=="*" and tr("ALLE TIEFENERZE","ALL DEEP ORES") or tr("NUR  ","ONLY  ")..Lang.data(J.ores[j.oreOnly] or j.oreOnly))
        text(u.oreTally,(u.total or 0)..tr(" Treffer"," results"),gold)
    end
    local p=u.selected
    if not p then
        text(u.nearTitle,tr("IN DER NÄHE","NEARBY"))
        text(u.totalText,(u.total or 0)..tr(" Treffer"," results"))
        for i=1,4 do
            local item=u.buttons["near"..i]
            local match=u.closest[i]
            if item.point~=match or item.hidden==nil or (match and (item.iconId~=match.symbol or item.palette~=match.palette)) then
                item.iconId,item.palette=match and match.symbol,match and match.palette
                item.point=match
                item.hidden=not match
                UI.show(item.bg,match~=nil)
                UI.show(item.title.t,match~=nil)
                UI.show(item.distance.t,match~=nil)
                item.btn:SetVisibility(match and 0 or 1)
                if match then
                    local root=u.panel
                    u.panel=u.groups.near.panel
                    local d=math.min(26,item.ih-5)
                    iconFor(match,item,u.pad+6+d/2,item.iy+item.ih/2,d,26)
                    u.panel=root
                elseif item.image then UI.show(item.image,false) end
            end
            if match then
                local name=match.note~="" and match.note or Lang.name(match)
                if match.kind=="ore" and J.ores[match.raw] then name=Lang.data(J.ores[match.raw]) end
                if match.kind=="machine" and match.detail=="Gestoppt" then name="! "..name end
                text(item.title,match.cell.."   "..UI.shorten(name,16))
                text(item.distance,J.dist(u.info,match).." m")
            end
        end
        local empty=not u.closest[1]
        local filtered=ores or j.query~="" or j.stars or j.openOnly
        text(u.emptyText,empty and (filtered and tr("Keine passenden Orte","No matching places") or tr("Keine Ebene aktiv","No active layers")) or "")
        text(u.emptyHint,empty and (filtered and tr("Suche oder Filter ändern","Change your search or filters") or tr("Wähle eine Ebene oder Tiefenerz.","Pick a layer or Deep ore.")) or "")
        text(u.nearHint,empty and tr("Klick ins Gelände setzt einen Pin.","Click terrain to place a pin.") or tr("Eintrag anklicken zum Zentrieren","Click an entry to centre it"))
        text(u.nearFoot,u.message or (ores and tr("Oberfläche  /  ","Surface  /  ")..(Lang.data(J.ores[j.oreOnly]) or tr("Alle Sorten","All types")) or Auto.label(job)))
    end
    local metres=1 / u.k
    local base=10^math.floor(math.log(metres,10))
    local len=(metres/base>=5 and 5 or metres/base>=2 and 2 or 1)*base
    local span=len*100*u.k
    UI.place(u.scaleSlot,u.w-20-span,u.h-55,span,3)
    text(u.scaleLabel,string.format("%g m",len))
end
local function activeButton(id,b,p)
    if b.mode and u.stock then return (u.stock.manual or 0)==b.mode end
    if b.v and id:match("^stockGo") then return u.blockFocus==b.v end
    if b.raw then return j.oreOnly==b.raw end
    if J.by[id] then return j.filters[id] end
    if id=="everyOre" then return j.oreOnly=="*" end
    if id=="layers" then return not j.oreOnly end
    if id=="minerals" then return j.oreOnly~=nil end
    if id=="types" then return true end
    if id=="relief" then return j.relief end
    if id=="grid" then return j.grid~=false end
    if id=="route" then return u.routing end
    if id=="starred" then return j.stars end
    if id=="open" then return j.openOnly end
    if id=="fav" then return p and p.star end
    if id=="track" then return p~=nil end
    if id=="activeGoal" or id=="target" then return j.target~=nil end
end
local function controls()
    local clicked,inspect=nil,nil
    for id,b in pairs(u.buttons) do
        local visible=not b.hidden and (not b.group or u.groups[b.group].visible)
        if u.picking and b.group~="picker" then visible=false end
        if u.stock and b.group~="stock" then visible=false end
        if b.group and b.group~="context" and b.group~="tools" and b.group~="routeTools" and u.side==0 then visible=false end
        if visible then
            local over=b.btn:IsHovered()
            local pressed=b.btn:IsPressed()
            if over and u.stock and b.v then inspect=b.v end
            if b.down and not pressed and over then clicked=b.fn end
            b.down=pressed
            local p=u.selected
            local enabled=not not activeButton(id,b,p)
            local accent=b.raw or id=="track" or id=="activeGoal" or id=="fav" or id=="starred"
            local key=(over and 2 or 0)+(enabled and 1 or 0)
            if b.key~=key then
                b.key=key
                b.bg:SetColorAndOpacity(col(over and active or enabled and (accent and bronze or selected) or row))
                if b.strip then
                    UI.show(b.strip,enabled)
                    if enabled then b.strip:SetColorAndOpacity(col(accent and gold or sky)) end
                end
                local shade=over and light or enabled and (accent and gold or sky) or b.tone or J.by[id] and muted or light
                text(b.title,b.title.v,shade)
                if b.image then b.image:SetRenderOpacity((over or enabled or not J.by[id]) and 1 or .59) end
                if b.switch then
                    b.switch:SetColorAndOpacity(col(enabled and azure or rule))
                    UI.place(b.slot,b.left+(enabled and b.slide or 0),b.top,b.dotSize,b.dotSize)
                end
            end
            if J.by[id] then text(b.count,tostring(j.count[id] or 0),enabled and light or muted)
            elseif id=="clear" then text(b.title,u.confirmRoute and tr("Wirklich?","Confirm?") or tr("Leeren","Clear"))
            elseif id=="route" then text(b.title,u.routing and tr("Fertig","Done") or "Route")
            elseif id=="save" then text(b.title,p and p.mission and tr("Pin speichern","Save pin") or tr("Speichern","Save"))
            elseif id=="track" then text(b.title,p and p.id and p.id==j.target and tr("Ziel lösen","Stop tracking") or tr("Als Ziel","Track"))
            elseif id=="status" then text(b.title,p and p.cave and tr("Erzbestand","Ore status") or p and Lang.data(J.states[p.status]) or "Status")
            elseif id=="remove" then text(b.title,u.confirm and tr("Bestätigen","Confirm") or p and p.kind=="pin" and tr("Löschen","Delete") or tr("Schließen","Close"))
            elseif id=="target" then text(b.title,j.target and tr("Zum Ziel","Target") or tr("Standort","Locate"))
            elseif id=="activeGoal" then text(b.title,j.target and tr("Zum Ziel","Target") or u.closest[1] and tr("Nächster","Nearest") or tr("Tiefenerz","Deep ore"),j.target and gold or sky)
            end
        else
            b.down=false
        end
    end
    if u.stock and u.message~=tr("Speichern fehlgeschlagen","Save failed") then
        local tip=#u.stockRows==0 and tr("Gilt für diese Welt","Applies to this prospect") or tr("* Manuell · Weiterklicken für Auto","* Manual · Click to cycle to Auto")
        if inspect then
            local source=inspect.source or "Ungeprüft"
            if source=="Live" and os.time()-(inspect.seen or 0)>2 then source="Zuletzt gesehen" end
            tip=Lang.data(source).." · "..Lang.data(V.blockLabel[inspect.auto or 0])..(inspect.manual and tr(" · * manuell"," · * manual") or "")
        end
        text(u.stockHint,tip)
    end
    if clicked then u.lastHit,u.deferSide=nil,nil;clicked() end
end

local function make(info,w,h)
    local p=UI.newPanel({worldId=info.world,pc=info.pc,panelHeight=h},0,0,w,0,9900)
    u=p
    u.language=Lang.get()
    u.w,u.h,u.side=w,h,math.min(math.floor(w*.34),math.max(278,math.floor(h*.338)))
    u.font=math.max(10,math.min(15,math.floor(h/78)))
    u.mid=(w+u.side)/2
    u.buttons,u.tiles,u.marks,u.grid,u.units={},{},{},{},{}
    u.info=info
    u.widget:SetVisibility(0)
    u.panel:SetVisibility(0)
    rectangle(0,0,w,h,ink,-6,true)
    canvasControl()
    sidebar(info)
    u.arrow,u.arrowSlot=UI.newImage(u,u.panel,"Me","/Game/Assets/2DArt/UI/Icons/Icon_PlayerP.Icon_PlayerP",12)
    u.arrow:SetColorAndOpacity(col(gold))
    u.arrow:SetVisibility(3)
    u.me=label(0,0,u.font,gold,13)
    text(u.me,tr("DU","YOU"))
    u.tileQueue={}
    for key,path in pairs(j.m.tiles) do
        local x,y=key:match("^(%d+),(%d+)$")
        table.insert(u.tileQueue,{path=path,x=tonumber(x),y=j.m.n-1-tonumber(y)})
    end
    u.pitch=(j.m.maxX-j.m.minX)/j.m.n
    if (j.zoom or 5)<=1 then fitted() else center(info,j.zoom or 5) end
    log("map widget "..math.floor(w).."x"..math.floor(h))
end
local function xy(p)
    return u.mid+(p.x-u.cx)*u.k,u.h*.5+(p.y-u.cy)*u.k
end
local function at(x,y)
    return u.cx+(x-u.mid)/u.k,u.cy+(y-u.h*.5)/u.k
end
local function inview(x,y)
    return x>u.side+8 and y>=8 and x<u.w-8 and y<u.h-45
end
local function buildTiles()
    for i=1,4 do
        local t=table.remove(u.tileQueue)
        if not t then break end
        t.im,t.s=UI.newImage(u,u.panel,"Tile",t.path,-5)
        t.im:SetRenderTransformAngle(90)
        t.im:SetVisibility(3)
        table.insert(u.tiles,t)
        u.dirty=true
    end
end
local function grid(x,y,n)
    for i=0,n do
        local g=u.grid[i]
        if not g then
            local c=col(muted);c.A=.24
            g={}; u.grid[i]=g
            g.v,g.vs=rectangle(0,0,1,1,dark,1);g.v:SetColorAndOpacity(c)
            g.h,g.hs=rectangle(0,0,1,1,dark,1);g.h:SetColorAndOpacity(c)
            g.a=label(0,0,u.font,light,2);g.d=label(0,0,u.font,light,2)
            text(g.a,string.char(65+i)); text(g.d,tostring(i+1))
        end
        local enabled=j.grid~=false
        UI.show(g.v,enabled);UI.show(g.h,enabled)
        local pitch=50400*u.k
        local ax,ay=x+i*pitch,y+i*pitch
        UI.place(g.vs,ax,y,1,n*pitch)
        UI.place(g.hs,x,ay,n*pitch,1)
        local tx,ty=ax+pitch/2,ay+pitch/2
        UI.show(g.a.t,enabled and i<n and tx>u.side and tx<u.w)
        UI.show(g.d.t,enabled and i<n and ty>50 and ty<u.h-48)
        g.a.s:SetPosition({X=tx,Y=math.max(y+4,86)})
        g.d.s:SetPosition({X=math.max(x+4,u.side+4),Y=ty})
    end
end
local function floorPlan()
    local b=u.info.buildings
    u.floors=u.floors or {}
    local count=0
    if b and b.segs and u.zoom>=12 and j.filters.base then
        local x,y=xy({x=b.ox,y=b.oy})
        for _,seg in ipairs(b.segs) do
            local x0,y0=x+math.min(seg[1],seg[3])*u.k,y+math.min(seg[2],seg[4])*u.k
            local w,h=math.max(2,math.abs(seg[3]-seg[1])*u.k+1),math.max(2,math.abs(seg[4]-seg[2])*u.k+1)
            if x0+w>u.side and x0<u.w and y0+h>0 and y0<u.h then
                count=count+1
                local line=u.floors[count]
                if not line then
                    line={}
                    line.im,line.slot=rectangle(0,0,1,1,sea,2)
                    u.floors[count]=line
                end
                UI.place(line.slot,x0,y0,w,h);UI.show(line.im,true)
            end
        end
    end
    for i=count+1,#u.floors do UI.show(u.floors[i].im,false) end
end
local function redraw()
    local m=j.m
    u.cx=math.max(m.minX,math.min(m.maxX,u.cx))
    u.cy=math.max(m.minY,math.min(m.maxY,u.cy))
    u.k=(math.min(u.h-85,u.w-u.side-10)/(m.maxX-m.minX))*u.zoom
    local x,y=xy({x=m.minX,y=m.minY})
    local pitch=u.pitch*u.k
    for _,t in ipairs(u.tiles) do
        local ax,ay=x+t.x*pitch,y+t.y*pitch
        local visible=ax<u.w and ay<u.h and ax+pitch>u.side and ay+pitch>0
        if visible then UI.place(t.s,ax,ay,pitch+1,pitch+1) end
        UI.show(t.im,visible)
    end
    grid(x,y,math.floor((m.maxX-m.minX)/50400+.5))
    floorPlan()
    local areas={}
    for _,p in ipairs(j.missions or {}) do
        if p.radius and (j:matches(p) or p==u.selected or p.id==j.target) then areas[#areas+1]=p end
    end
    local ok,err=pcall(Missions.rings,u,areas,u.k,u.mid,u.h*.5,u.cx,u.cy,u.side,0,u.w,u.h-40)
    if not ok then UI.warnOnce("questRing","mission area skipped: "..tostring(err)) end
    local marks,bin={},{}
    local function add(p,force)
        local px,py=xy(p)
        if not inview(px,py) then return end
        if p.kind=="machine" and p.deposit and j:matches(p.deposit) and p~=u.selected and p.id~=j.target then
            px,py=px+21,py-18
        end
        local key=math.floor(px/24)..":"..math.floor(py/23)
        if not force and bin[key] and u.zoom<65 then
            if bin[key].p.kind~="pin" and not bin[key].force then bin[key].number=bin[key].number+1 end
            return
        end
        local r={p=p,x=px,y=py,number=1,force=force}
        bin[key]=r
        marks[#marks+1]=r
    end
    local target=j.idx[j.target]
    u.total=0
    
    local ranks,distances={},{}
    local function consider(p)
        local d=(p.x-u.info.x)^2+(p.y-u.info.y)^2
        if distances[4] and d>=distances[4] then return end
        local i=math.min(4,#ranks+1)
        while i>1 and distances[i-1]>d do
            ranks[i]=ranks[i-1];distances[i]=distances[i-1];i=i-1
        end
        ranks[i],distances[i]=p,d
    end
    local source=j.oreOnly and j.surface[j.oreOnly] or j.points
    for _,p in ipairs(source) do
        if j:matches(p) then
            u.total=u.total+1

            consider(p)
            if not p.mission and p~=u.selected and p~=target then add(p,p.kind=="pin" or p.star) end
        end
    end
    u.closest=ranks
    if target and not target.mission and target~=u.selected and j:matches(target) then add(target,true) end
    if u.selected and not u.selected.mission then add(u.selected,true) end
    -- Mission symbols always keep their actual coordinates. Move coincident
    -- pins aside visually, never modifying their world or route coordinates.
    for _,p in ipairs(j.missions or {}) do
        if j:matches(p) or p==u.selected or p==target then
            local px,py=xy(p)
            if inview(px,py) then
                for _,r in ipairs(marks) do
                    if not r.p.mission and (r.x-px)^2+(r.y-py)^2<29^2 then
                        local x=px+(px+40<u.w and 35 or -35)
                        if inview(x,r.y) then r.x=x end
                    end
                end
                add(p,true)
            end
        end
    end
    u.visible=marks
    for i,r in ipairs(marks) do
        local marker=u.marks[i]
        if not marker then
            marker=label(0,0,u.font,light,9)
            marker.bg,marker.bs=rectangle(0,0,1,1,ink,5)
            marker.strip,marker.ss=rectangle(0,0,1,1,ink,8)
            u.marks[i]=marker
        end
        local p=r.p
        local focus=p==u.selected or p==target
        local sw=focus and 31 or u.zoom>=7 and 27 or u.zoom>=2 and 23 or 19
        local c=p==target and gold or p==u.selected and sky or p.star and gold or (p.empty or p.status==4) and muted or p.status==2 and sea or p.status==3 and gold or Symbols.colors[p.palette] or p.color
        local shade=col(ink);shade.A=focus and .98 or .81
        marker.bg:SetColorAndOpacity(shade)
        UI.place(marker.bs,r.x-sw*.5-2,r.y-sw*.5-2,sw+4,sw+4)
        UI.show(marker.bg,true)
        local pic=iconFor(p,marker,r.x,r.y,sw,7)
        if pic then marker.image:SetRenderOpacity((p.empty or p.status==4) and .47 or 1) end
        if r.number>1 then
            local v=tostring(r.number)
            marker.s:SetPosition({X=r.x+sw*.34,Y=r.y-sw*.5-6})
            text(marker,v,light)
        elseif pic and p.nodes and u.zoom>=3 then
            marker.s:SetPosition({X=r.x+sw*.4,Y=r.y-sw*.5-5})
            text(marker,p.empty and tr("Leer","Empty") or p.cave and p.cave.done>0 and (p.cave.done.."/"..p.nodes) or tostring(p.nodes),p.empty and muted or p.color)
        elseif not pic then
            marker.s:SetPosition({X=r.x-u.font*.42,Y=r.y-u.font*.8})
            text(marker,Lang.get()=="en" and ({oil="O",cave="C",machine="M",ore="D",pod="S"})[p.kind] or p.code,c)
        end
        UI.show(marker.t,r.number>1 or not pic or (p.nodes~=nil and u.zoom>=3))
        UI.place(marker.ss,r.x-sw*.5-2,r.y+sw*.5,sw+4,focus and 4 or 2)
        marker.strip:SetColorAndOpacity(col(c))
        UI.show(marker.strip,focus or p.mission or p.star or p.status>1 or p.kind=="under" or p.kind=="ore" or p.tier or p.kind=="machine" or p.symbol~=nil)
    end
    for i=#marks+1,#u.marks do
        local a=u.marks[i]
        UI.show(a.t,false);UI.show(a.bg,false);UI.show(a.strip,false);UI.show(a.image,false)
    end
    route:draw(u,xy)
    reflect()
    u.dirty=false
end
local function nearest(mx,my)
    local best,d=nil,15^2
    for _,r in ipairs(u.visible or {}) do
        local d2=(r.x-mx)^2+(r.y-my)^2
        if d2<=d then d=d2;best=r end
    end
    return best
end
local function click(mx,my)
    if u.stock then closeStock();return end
    local prev=u.lastHit;u.lastHit=nil
    local r=nearest(mx,my)
    if u.routing then
        local x,y=at(mx,my)
        if r and r.number==1 then x,y=r.p.x,r.p.y end
        local ok,err=route:add(x,y)
        u.confirmRoute=nil;u.message=ok and route:summary() or tostring(err)
        u.dirty=true;return
    end
    if r and r.number>1 then
        u.cx,u.cy=at(mx,my);u.zoom=math.min(MAX_ZOOM,u.zoom*2);u.dirty=true
        if u.zoom>=MAX_ZOOM then selectPoint(r.p) end
    elseif r then
        local p=r.p
        local now=os.clock()
        local twice=prev and p.id and p==prev.p and now>=prev.time and now-prev.time<=.42
            and (prev.x-mx)^2+(prev.y-my)^2<=100
        if twice then
            -- Setting an already active destination again is idempotent.
            j.target=p.id
            if j:save() then u.message=tr("Ziel gesetzt · ","Tracking · ")..p.cell.." · "..J.dist(u.info,p).." m"
            else u.message=tr("Ziel aktiv · Speichern fehlgeschlagen","Tracking · Save failed") end
            u.dirty=true
        else
            if u.selected~=p then selectPoint(p) end
            if p.id then u.lastHit={p=p,x=mx,y=my,time=now} end
        end
    else
        local x,y=at(mx,my)
        local cell=J.cell(j.m,x,y)
        if cell~="–" then selectPoint({x=x,y=y,name=tr("Neuer Wegpunkt","New waypoint"),note="",cell=cell,code="+",color=gold,status=1}) end
    end
end
local function rightInput(mx,my)
    -- UE4SS supplies the press even with a UI-only map. Some player controllers
    -- do not expose held mouse keys in that mode, so a press still opens the menu.
    if rightQueued then
        rightQueued=false;u.lastHit,u.deferSide=nil,nil
        if u.stock then return end
        if u.context then u.context=nil;u.dirty=true;u.noWheel=clock+5;return end
        if u.picking or u.drag or not inview(mx,my) then return end
        for _,b in pairs(u.buttons) do
            if not b.hidden and (not b.group or u.groups[b.group].visible) and b.btn:IsHovered() then return end
        end
        u.right={x=mx,y=my,cx=u.cx,cy=u.cy,at=clock}
    end
    local d=u.right
    if not d then return end
    -- Right-drag scroll deltas can never enter the zoom calculation.
    u.noWheel=clock+5
    local ok,held=pcall(function()
        return u.info.pc:IsInputKeyDown({KeyName=FName("RightMouseButton")})
    end)
    if math.abs(mx-d.x)+math.abs(my-d.y)>6 and (d.held or held) then d.drag=true end
    if d.drag then
        u.cx,u.cy=d.cx-(mx-d.x)/u.k,d.cy-(my-d.y)/u.k
        u.dirty=true
    end
    if ok and held and clock-d.at<1200 then d.held=true;return end
    u.right=nil
    if d.drag then return end
    local x,y=at(d.x,d.y)
    local cell=J.cell(j.m,x,y)
    if cell=="–" then return end
    local r=nearest(d.x,d.y)
    local p=r and r.number==1 and r.p or {x=x,y=y,cell=cell,name=tr("Neuer Wegpunkt","New waypoint"),note="",code="+",color=gold,status=1}
    u.context=p
    text(u.buttons.quickTarget.title,p.id and p.id==j.target and tr("Ziel lösen","Stop tracking") or tr("Als Ziel","Track"))
    local px=math.max(u.side+5,math.min(d.x+10,u.w-u.contextW-8))
    local py=math.max(8,math.min(d.y+8,u.h-u.contextH-46))
    u.groups.context.slot:SetPosition({X=px,Y=py})
    text(u.contextTitle,p.cell.."   ·   "..J.dist(u.info,p).." m")
    u.dirty=true
end

local function input()
    local pos=UI.class("Default__WidgetLayoutLibrary"):GetMousePositionOnViewport(u.info.pc)
    local mx,my=pos.X,pos.Y
    rightInput(mx,my)
    if u.picking then updatePicker() end
    if u.wheel then
        local now=u.wheel:GetScrollOffset()
        if u.offset and math.abs(now-u.offset)>.3 and inview(mx,my) and not u.drag and not u.right and not u.picking and not u.context and clock>(u.noWheel or 0) then
            local amount=math.max(-3,math.min(3,(u.offset-now)/32))
            zoomTo(u.zoom*1.35^amount,mx,my)
            if not u.wheelWorked then log("wheel zoom received");u.wheelWorked=true end
        end
        if now<1700 or now>13600 then
            u.wheel:SetScrollOffset(6000)
            u.offset=nil
        else u.offset=now end
    end
    if zoomQueue~=0 then
        u.context=nil;u.dirty=true
        local around=inview(mx,my)
        zoomTo(u.zoom*1.5^zoomQueue,around and mx or u.mid,around and my or u.h*.5)
        zoomQueue=0
    end
    local down=u.dragButton:IsPressed()
    if down and (u.context or u.picking) then
        u.context,u.picking,u.dirty=nil,false,true
        u.drag={x=mx,y=my,cx=u.cx,cy=u.cy,move=true}
    elseif down then
        if not u.drag then u.drag={x=mx,y=my,cx=u.cx,cy=u.cy} end
        local d=u.drag
        if math.abs(mx-d.x)+math.abs(my-d.y)>5 then d.move=true end
        if d.move then
            u.lastHit,u.deferSide=nil,nil
            u.cx,u.cy=d.cx-(mx-d.x)/u.k,d.cy-(my-d.y)/u.k
            u.dirty=true
        end
    elseif u.drag then
        if not u.drag.move and inview(mx,my) then click(mx,my) end
        u.dragMoved=u.drag.move
        u.drag=nil
        if u.selected and u.side==0 and u.lastHit and mx<=u.fullSide+16 then
            -- Do not let the sidebar intercept the second click on a covered marker.
            u.deferSide=u.lastHit.time+.42
        elseif u.selected and u.side==0 and not u.dragMoved then
            u.deferSide=nil
            -- Keep the first hit under the pointer while revealing the sidebar.
            local p=u.selected
            local x,y=u.mid+(p.x-u.cx)*u.k,u.h*.5+(p.y-u.cy)*u.k
            expand(true)
            local k=math.min(u.h-85,u.w-u.side-10)/(j.m.maxX-j.m.minX)*u.zoom
            u.cx,u.cy=p.x-(x-u.mid)/k,p.y-(y-u.h*.5)/k
        end
    end
    if u.deferSide and not down and os.clock()>u.deferSide then
        u.deferSide=nil
        if u.side==0 and u.selected then expand(true) end
    end
    local q=u.search:GetText():ToString():gsub("[%c]","")
    if q~=j.query then
        j.query=q
        selectPoint(nil)
        if q~="" then fitted() end
    end
    controls()
    return mx,my
end
local function description(p)
    if not p then return tr("Zahlen gruppieren nahe Orte","Numbers group nearby places") end
    if p.detail then return UI.shorten(p.kind=="imported" and p.detail or Lang.data(p.detail),math.max(19,math.floor((u.fullSide-36)/(u.font*.77)))) end
    if not p.desc or p.desc=="-" then return tr("Status und Notiz lokal speichern","Save status and notes locally") end
    local s=p.desc:gsub("CAVE_%w+_SML_%d+", "Klein"):gsub("CAVE_%w+_MED_%d+", "Mittel"):gsub("CAVE_%w+_LRG_%d+", "Groß")
    s=s:gsub("Erzplätze (%d+)","%1 Erzplätze")
    return UI.shorten(p.kind=="imported" and s or Lang.data(s),math.floor((u.side-38)/(u.font*.77)))
end
local function updateHud(mx,my)
    if u.importHint then text(u.importHint,Auto.label(job)) end
    local info=u.info
    local x,y=xy(info)
    local vis=inview(x,y)
    UI.show(u.arrow,vis); UI.show(u.me.t,vis)
    if vis then
        UI.place(u.arrowSlot,x-17,y-17,34,34)
        u.arrow:SetRenderTransformAngle(info.yaw+90)
        u.me.s:SetPosition({X=x+14,Y=y-11})
    end
    local count=0
    local function unit(p,name,c)
        local ox,oy=xy(p)
        if not inview(ox,oy) then return end
        count=count+1
        local a=u.units[count] or label(0,0,u.font,light,10)
        u.units[count]=a
        a.s:SetPosition({X=ox-5,Y=oy-9})
        UI.show(a.t,true)
        text(a,UI.shorten(name,18),c)
    end
    for _,p in ipairs(info.others) do unit(p,"+ "..p.name,p.color or light) end
    for _,p in ipairs(info.waypoints) do if not p.atlas then unit(p,"! "..p.name,p.color or gold) end end
    for a=count+1,#u.units do UI.show(u.units[a].t,false) end
    local p=u.selected
    local r=nearest(mx,my)
    local hover=r and r.p or nil
    local ox,oy=at(mx,my)
    local t=j.idx[j.target]
    local extra=t and (tr("    |    Ziel  ","    |    Target  ")..t.cell.."   "..J.dist(info,t).." m") or ""
    local scope=j.oreOnly and (Lang.data(J.ores[j.oreOnly]) or tr("Tiefenerz","Deep ore")) or (j.query~="" and tr("Suche","Search") or tr("Orte","Places"))
    local cell=inview(mx,my) and J.cell(j.m,ox,oy) or "–"
    local place=u.w-u.side>820 and (tr("    |    Maus   ","    |    Cursor   ")..cell) or ""
    local lvl=Tiles.level("atlas")
    local help=u.w-u.side>820 and ("    |    "..(lvl>0 and ("Relief L"..lvl.."   ·   ") or "")..tr("M  Schließen","M  Close")) or ""
    text(u.foot,string.format(tr("DU   %s%s    |    %.1fx    |    %s   %d%s%s","YOU   %s%s    |    %.1fx    |    %s   %d%s%s"),
      J.cell(j.m,info.x,info.y),place,u.zoom,scope,u.total,extra,help))
    text(u.routeText,(u.routing or #route.points>0) and route:summary() or "")
    local hint=u.w-u.side>820 and tr("Doppelklick setzt Ziel   /   Rechtsklick für Aktionen","Double-click to track   /   Right-click for actions") or tr("Doppelklick setzt Ziel","Double-click to track")
    if u.routing or #route.points>0 then hint="" end
    if #u.tileQueue>0 then hint=tr("Karte lädt …","Loading map …") end
    text(u.hint,hint)
    local tip=hover and inview(mx,my) and not u.drag and not u.right and not u.context and not u.picking and not u.stock
    if tip then
        local name=hover.note~="" and hover.note or Lang.name(hover)
        if hover.stock and hover.stock~="Ungeprüft" then name=name.." · "..Lang.data(hover.stock)
        elseif hover.nodes then name=name.." · "..hover.nodes..tr(" Erz"," ore") end
        local val=r.number>1 and (r.number..tr(" Orte  ·  Zum Vergrößern klicken"," places  ·  Click to zoom in")) or (hover.cell.."   "..UI.shorten(name,24).."    /    "..J.dist(info,hover).." m")
        text(u.tip,val)
        local width=math.min(u.w-u.side-18,math.ceil(utf8.len(val)*u.font*.85+26))
        local left=math.max(u.side+6,math.min(mx+19,u.w-width-10))
        local top=my>123 and my-55 or my+24
        UI.place(u.tipSlot,left,top,width,u.font*1.6+14)
        u.tip.s:SetPosition({X=left+11,Y=top+6})
    end
    UI.show(u.tipBg,tip);UI.show(u.tip.t,tip)
    if p then
        text(u.title,UI.shorten(p.cell.."   "..Lang.name(p),24))
        text(u.detail,string.format("%d m   /   X %d   Y %d",J.dist(info,p),math.floor(p.x/100),math.floor(p.y/100)))
        local desc=p.kind=="ore" and tr("Tiefenerz  ·  Oberfläche","Deep ore  ·  Surface") or p.kind=="under" and tr("Tiefenerz  ·  Höhle","Deep ore  ·  Cave") or description(p)
        if p.cave and p.stock~="Ungeprüft" then
            desc=Lang.data(p.stock)..(p.cave.manual and tr(" · manuell"," · manual") or " · "..p.cave.done.."/"..#p.cave.list..tr(" abgebaut"," mined"))
        end
        if (p.kind=="ore" or p.kind=="under") and p.desc and p.desc~="-" then desc=desc.." · "..Lang.data(p.desc) end
        if p.rig and p.rig.detail then desc=Lang.name(p.rig).." · "..Lang.data(p.rig.detail) end
        text(u.extra,UI.shorten(desc,math.floor((u.fullSide-32)/(u.font*.77))))
    end
    text(u.messageText,u.message or (p and p.mission and tr("Notizen und Favoriten erstellen einen Pin","Notes and favourites create a pin") or tr("Symbol links ändern · Speichern","Change icon on left · Save")))
end
function A.init(d,l)
    dir,log=d,l;UI.log=l;clock=0
    Tiles.init(d,l);Symbols.init(d,l)
end
function A.onRight() if open then rightQueued=true end end
function A.onMapKey() armed=os.time()+2 end
function A.target() return j and j.idx[j.target] or nil end
function A.zoom(delta) if open then zoomQueue=math.max(-3,math.min(3,zoomQueue+delta)) end end
function A.onOriginal() request=true end
function A.onCenter() reset=true end
function A.onEscape() escape=true end
function A.hide()
    rightQueued=false
    Tiles.hide("atlas")
    if u then u.context,u.right,u.picking,u.dirty=nil,nil,false,true;u.lastHit,u.deferSide=nil,nil;closeStock() end
    if u and UI.valid(u.widget) then u.widget:SetVisibility(1);u.drag=nil end
    if open then
        if j and u and u.zoom~=u.zoomBefore then
            j.zoom=u.zoom
            if not j:save() then log("zoom save failed") end
        end
        log("map closed")
    end
    zoomQueue=0
    open=false
end
-- Never carry a controller, GameState or any other engine object into a coroutine.
local function identify(info)
    local ok,id=pcall(function() return info.pc:GetWorld().GameState.ReplicatedActiveProspect.ProspectID:ToString() end)
    if not ok or type(id)~="string" or id=="" or id=="None" then return end
    local valid,authority=pcall(function() return info.pc:HasAuthority() end)
    local found,owner=pcall(function()
        local account=info.pc:GetWorld().GameState.ReplicatedActiveProspect.ClaimedAccountID
        if type(account)=="string" then return account end
        if account then return account:ToString() end
    end)
    if not found or type(owner)~="string" or not owner:match("^%d+$") then owner=nil end
    return id,valid and authority==false,owner,valid and authority==true
end
local function rebuild(info,data)
    local previous=j
    if previous then
        V.flush(previous,log)
        if previous.veins.pending then return end
    end
    local nextJ=J.new(dir,info.map,Maps[info.map],job.id,data)
    if previous then
        nextJ.query,nextJ.stars,nextJ.openOnly=previous.query,previous.stars,previous.openOnly
        nextJ.missions=previous.missions
        for _,marker in ipairs(previous.missions or {}) do
            nextJ.idx[marker.id]=marker
            nextJ.points[#nextJ.points+1]=marker
        end
        nextJ.count.mission=previous.count.mission
        if previous.target and nextJ.idx[previous.target] then nextJ.target=previous.target end
        for key,v in pairs(previous.veins.by) do
            local to=nextJ.veins.by[key]
            if to and v.source=="Live" then
                to.auto,to.time,to.ore,to.source=v.auto,v.time,v.ore,v.source
                V.set(nextJ,to,to.manual or 0)
            end
        end
        if u then
            Tiles.hide("atlas")
            if UI.valid(u.widget) then u.widget:RemoveFromParent() end
            u=nil
        end
    else route=Routes.new(nextJ) end
    j=nextJ
    job.key,job.pending=data and data.key,nil
    Tiles.enabled=j.relief
    log("catalogue "..#j.points.." points, player "..J.cell(j.m,info.x,info.y))
end
function A.update(info)
    clock=clock+1
    if j and (not info or not info.world or info.world~=world) then V.flush(j,log) end
    if not info or not info.x or not Maps[info.map] then
        if not info or not info.world or info.world~=world then Tiles.forget("atlas");Symbols.clear();rightQueued=false;u,j,world,open,job,route=nil,nil,nil,false,nil,nil elseif open then A.hide() end
        armed,request,reset,escape=nil,false,false,false
        return
    end
    if world~=info.world then
        Tiles.forget("atlas");Symbols.clear();rightQueued=false
        u,j,world,job,route=nil,nil,info.world,nil,nil
        open,original=false,false
        log("world "..info.map.." / live coordinates available")
    end
    Lang.detect()
    if (not job and (clock%30==1 or armed)) or (job and (job.map~=info.map or clock%120==1)) then
        local id,remote,owner,host=identify(info)
        if id and (not job or job.id~=id or job.map~=info.map or job.remote~=remote) then
            if j then
                A.hide();V.flush(j,log)
                if u and UI.valid(u.widget) then u.widget:RemoveFromParent() end
                u,j,route=nil,nil,nil
            end
            job=Auto.start(dir,info.map,id,remote,owner,host)
        elseif id and owner then job.owner,job.host=owner,host
        elseif not id and clock%300==1 then log("waiting for prospect id") end
    end
    if not job or job.map~=info.map then return end
    Auto.poll(job,log)
    if not j and job.initial then rebuild(info,job.pending)
    elseif not j and armed and info.menuOpen then armed=os.time()+2
    elseif j and job.pending then
        if job.pending.key==job.key then
            if V.import(j,job.pending) and u then u.dirty=true end
            job.pending=nil
        elseif not open and not info.menuOpen then rebuild(info,job.pending) end
    end
    if not j then return end
    local missionOK,changed=pcall(Missions.update,j,info,log)
    if not missionOK then
        UI.warnOnce("mission","missions skipped: "..tostring(changed))
    elseif changed and u then
        if u.selected and u.selected.mission and not j.idx[u.selected.id] then selectPoint(nil) end
        if u.context and u.context.mission and not j.idx[u.context.id] then u.context=nil end
        u.dirty=true
    end
    if V.update(j,info,log) and u then u.dirty=true end
    if Machines.update(j,info.infra) and u then u.dirty=true end
    if not info.menuOpen then
        if open then A.hide() end
        original=false
        if armed and os.time()>armed then armed=nil end
        request,reset,escape=false,false,false
        if info.enabled and not info.popup then j:mini(info) end
        return
    end
    if escape then escape,armed,original=false,nil,true; A.hide();return end
    if request then
        request=false
        if open then original,armed=true,nil;A.hide();return end
        original=false;armed=os.time()+2
    end
    if not open and (not armed or os.time()>armed or original) then return end
    armed=nil
    if not open then
        local w,h=UI.screen(info.pc)
        if not w or h<540 or w<870 then log("viewport unavailable or too small");return end
        if u and (not UI.valid(u.widget) or u.w~=w or u.h~=h or u.language~=Lang.get()) then
            Tiles.hide("atlas")
            if UI.valid(u.widget) then u.widget:RemoveFromParent() end
            u=nil
        end
        if not u then j:sortOres();make(info,w,h) else
            u.widget:SetVisibility(0)
            if u.zoom<=1 then fitted() else center(info,u.zoom) end
        end
        u.zoomBefore=u.zoom;u.routing=false;u.offset=nil
        u.confirm=nil;u.confirmRoute=nil
        open=true
        log("map opened on "..J.cell(j.m,info.x,info.y))
    end
    u.info=info
    if reset then center(info);reset=false end
    buildTiles()
    if u.dirty or not u.k then redraw() end
    local mx,my=input()
    if u.dirty then redraw() end
    local tx,ty=xy({x=j.m.minX,y=j.m.minY})
    Tiles.update("atlas",u,info,tx,ty,(j.m.maxX-j.m.minX)*u.k,u.side,0,u.w,u.h-40)
    if clock%3==0 or not u.foot.v then updateHud(mx,my) end
end
return A

