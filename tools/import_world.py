"""Prospect Atlas (Apache-2.0) - reads a local ICARUS backup. Never writes to the save."""
import argparse, base64, collections, csv, io, json, math, os, re, struct, zlib
from pathlib import Path

def clean(value):
    return ' '.join(str(value).split())[:140] or '-'

def points(path):
    s=json.loads(path.read_text(encoding="utf-8-sig"))
    prospect=clean(s["ProspectInfo"]["ProspectID"])
    blob=s["ProspectBlob"]
    limit=int(blob['UncompressedLength'])
    if not 0 < limit < 512*1024**2: raise ValueError("Invalid data length")
    z=zlib.decompressobj()
    raw=z.decompress(base64.b64decode(blob['BinaryBlob'],validate=True),limit+1)
    if not z.eof or len(raw)!=limit: raise ValueError("Incomplete backup")
    maps=collections.Counter(m.group(1).decode() for m in re.finditer(rb'/Game/Maps/((?:Terrain|Outpost)_\d+)',raw))
    if not maps: raise ValueError('Cannot identify map')
    world=maps.most_common(1)[0][0]
    for m in re.finditer(rb'/Script/Icarus\.(ResourceDeposit|CaveEntrance|OilGeyser|EnzymeGeyser|Bed|BuildingGrid|Rocket)RecorderComponent\x00',raw):
        k=m.start()
        end=raw.find(b'ActorClassName\0',k)
        if end<0: continue
        a=raw.find(b'ActorTransform\0',k,end)
        if a<0: continue
        L=raw.find(b'Translation\0',a,end)
        if L<0 or L+79>end or b"Vector\0" not in raw[L:L+67]: continue
        x,y,h=struct.unpack_from('<fff',raw,L+67)
        if not all(math.isfinite(v) and abs(v)<=2000000 for v in (x,y,h)) or abs(x)+abs(y)<1: continue
        cls=raw[end+45:end+135].split(b'\0')[0]
        rec=m[1].decode()
        value='-'
        note='-'
        if rec=='ResourceDeposit':
            b=raw.find(b'ResourceDTKey\0',k,end)
            if b<0: continue
            value=raw[b+44:b+110].split(b'\0')[0].decode('ascii','replace')
            if not re.fullmatch('[a-zA-Z0-9_]+',value): continue
            kind='exotic' if b'MetaDeposit' in cls else ('under' if b'Cave' in cls else 'ore')
            if b'DrillRecorderComponent' in raw[k:end]: note='Bohrer gespeichert'
        else:
            kind={'CaveEntrance':'cave','EnzymeGeyser':'enzyme','OilGeyser':'oil',
                  'Rocket':'pod','Bed':'bed','BuildingGrid':'base'}[rec]
            if kind=='cave': note='Im Spielstand erfasst'
        yield [world,prospect,kind,round(x),round(y),round(h),value,note]

def machines(path):
    """Recognised deployable records, never inventory or owner-only beacons."""
    data=json.loads(path.read_text(encoding="utf-8-sig"))
    prospect=clean(data["ProspectInfo"]["ProspectID"])
    blob=data["ProspectBlob"]
    limit=int(blob['UncompressedLength'])
    if not 0 < limit < 512*1024**2: raise ValueError("Invalid data length")
    z=zlib.decompressobj()
    raw=z.decompress(base64.b64decode(blob['BinaryBlob'],validate=True),limit+1)
    if not z.eof or len(raw)!=limit: raise ValueError("Incomplete backup")
    maps=collections.Counter(m.group(1).decode() for m in re.finditer(rb'/Game/Maps/((?:Terrain|Outpost)_\d+)',raw))
    world=maps.most_common(1)[0][0]
    prev=0
    for hit in re.finditer(rb'(?<![a-zA-Z])ActorClassName\x00',raw):
        end=hit.start()
        cls=raw[end+45:end+150].split(b'\0')[0]
        start=prev
        prev=end
        if not re.fullmatch(rb'BP_(?:Deep_Mining_(?:Drill_(?:Biofuel|Electric|Oil)|Ice_Borer)|Extractor(?:_(?:Biofuel|Electric|Meta))?|Exotic_(?:Harvester|Uranium_Collector)|(?:Portable_|Crude_Oil_Power_|Uranium_|WaterWheel_)?Generator|WindTurbine|(?:Flat)?SolarPanel|(?:Biofuel_)?WaterPump|Water_Borer|Pump_Jack|(?:Trail|Makeshift)_Beacon)_C',cls): continue
        a=raw.rfind(b'ActorTransform\0',start,end)
        if a<0:continue
        L=raw.find(b'Translation\0',a,end)
        if L<0 or L+79>end or b"Vector\0" not in raw[L:L+67]: continue
        x,y,h=struct.unpack_from('<fff',raw,L+67)
        if all(math.isfinite(v) and abs(v)<=2000000 for v in (x,y,h)) and abs(x)+abs(y)>1:
            yield [world,prospect,cls.decode('ascii'),round(x),round(y),round(h)]

def caves(folder):
    for path in sorted(folder.glob('*.csv')):
        world=path.stem.removesuffix('_Custom')
        if not re.fullmatch(r'(Terrain|Outpost)_\d+',world): continue
        for r in csv.DictReader(io.StringIO(path.read_text(encoding='utf-8-sig'))):
            if None in r: raise ValueError("Non-invariant CSV in "+path.name)
            for k in r:
                if not re.fullmatch(r'(?:Entrance|Spec)(?: \d+)? X',k) or not r[k]: continue
                xyz=[round(float(r[k[:-1]+v])) for v in "XYZ"]
                tag='possible' if k.startswith('Spec') else 'cave'
                stats=' / '.join(t for t in (r.get('Template','').replace('Cave_',''), 
                    'Erzplätze '+str(sum(int(r.get(f'Ore Count {i}') or 0) for i in [1,2])) if r.get('Ore Count 1') else '',
                    'Wasser' if int(r.get('Water') or 0) else '', 'Lava' if int(r.get('Lava') or 0) else '',
                    'Pilze' if int(r.get('Mushrooms') or 0) else '') if t)
                yield [world,'*',tag,*xyz,r['ID'],stats or 'Sonderhöhle']

def write(path,rows):
    tmp=path.with_suffix('.tmp')
    with tmp.open('w',encoding='utf-8',newline='\n') as f:
        for row in rows:
            f.write('\t'.join(map(clean,row))+'\n')
    os.replace(tmp,path)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('backup',type=Path,nargs='+')
    parser.add_argument('--caves',type=Path)
    parser.add_argument('--output',type=Path,required=True)
    arg=parser.parse_args()
    arg.output.mkdir(parents=True,exist_ok=True)
    fixed=list(caves(arg.caves)) if arg.caves else []
    if not arg.caves and (arg.output/'terrain.tsv').exists():
        for line in (arg.output/'terrain.tsv').read_text('utf-8').splitlines():
            r=line.split('\t')
            r[3:6]=map(int,r[3:6])
            fixed.append(r)
    rows=[]
    for src in arg.backup:
        local=list(points(src))
        if not local: raise ValueError('No markers, previous data retained')
        for r in local:
            if r[2]=='cave' and any(r[0]==t[0] and t[2]=='cave' and math.dist(t[3:5],r[3:5])<1250 for t in fixed): continue
            rows.append(r)
    installed=[row for src in arg.backup for row in machines(src)]
    write(arg.output/'machines.tsv',installed)
    print('Placements in backup:',len(installed))
    if fixed and arg.caves: write(arg.output/'terrain.tsv',fixed)
    write(arg.output/'world.tsv',rows)
    print(collections.Counter((r[0],r[2]) for r in rows+fixed))

if __name__=='__main__': main()
