"""Prospect Atlas • Apache-2.0. Read-only Olympus cave survey and save check.
Build 161811. Never infer depletion from an absent or unloaded actor.
"""
import argparse, base64, collections, csv, itertools, json, math, os, re, struct, tempfile, time, zlib
from pathlib import Path

GEN = re.compile(r'BP_Voxel_GEN_0[1-5]\d+_GENERATED_\d+\Z')
PREFIX = '/Game/Maps/Terrain_016_OLY/Sublevels/Generated/'
def actor(pos, name):
    x,y,_=pos
    cell=f'T016_Generated_x{int((x+403200)//100800)}_y{7-int((y+403200)//100800)}'
    return PREFIX+cell+'.'+cell+':PersistentLevel.'+name

def readrows(path):
    with path.open(encoding='utf-8-sig',newline='') as source:
        yield from csv.reader(source,delimiter='\t')

def survey(placements,slots,caves):
    with caves.open(encoding='utf-8-sig',newline='') as f:
        templates={r['ID']:(r['Ore Type 1'].replace('_Cave_', '_Caves_'),int(r['Ore Count 1'])) for r in csv.DictReader(f) if r['Ore Count 1']}
    index=collections.defaultdict(list)
    for pool,x,y,z,name in readrows(placements):
        if '_Caves_' not in pool:continue
        pos=tuple(map(float,(x,y,z)))
        if not GEN.fullmatch(name) or not all(abs(v)<403200 for v in pos):raise ValueError(name)
        index[tuple(round(v) for v in pos)].append((pos,name,pool))
    taken=set()
    groups=collections.defaultdict(list)
    for key,x,y,z in readrows(slots):
        pos=tuple(map(float,(x,y,z)))
        cells=itertools.product(*(range(round(v)-1,round(v)+2) for v in pos))
        matches=sorted((math.dist(pos,xyz),name,xyz) for bucket in cells
                       for xyz,name,pool in index.get(bucket,()) if name not in taken
                       and pool==templates[key][0] and math.dist(pos,xyz)<1)
        if not matches:raise ValueError(f'No safe match for {key} {pos}')
        d,name,xyz=matches[0]
        taken.add(name)
        groups[key].append((name,xyz))
    rows={}
    for key,(_,count) in templates.items():
        if len(groups[key])!=count:raise ValueError('Template mismatch '+key)
        for i,(name,xyz) in enumerate(groups[key],1):
            rows[actor(xyz,name)]=(key,i,name,*xyz)
    return rows

def states(path,rows):
    stat=path.stat()
    if stat.st_size>192*1024**2:raise ValueError('Save too large')
    data=json.loads(path.read_text(encoding="utf-8-sig"))
    prospect=data["ProspectInfo"]["ProspectID"]
    if not prospect or len(prospect)>140 or any(ord(c)<32 for c in prospect):raise ValueError('Prospect ID')
    blob=data["ProspectBlob"]
    limit=int(blob['UncompressedLength'])
    if not 0<limit<512*1024**2:raise ValueError('Invalid data length')
    z=zlib.decompressobj()
    raw=z.decompress(base64.b64decode(blob['BinaryBlob'],validate=True),limit+1)
    if not z.eof or len(raw)!=limit or path.stat().st_mtime_ns!=stat.st_mtime_ns:raise ValueError('Save still updating')
    if PREFIX.encode() not in raw and b'/Game/Maps/Terrain_016_OLY/' not in raw:raise ValueError('Olympus required')
    result={}
    for rec in re.finditer(rb'/Script/Icarus\.VoxelRecorderComponent\x00',raw):
        end=raw.find(b'ActorClassName\0',rec.end())
        if end<0:continue
        p=raw.find(b'bIsVoxelFullyMined\0',rec.end(),end)
        if p<0 or p+295>end:continue
        header=raw[end:end+400]
        cls=header[45:].split(b'\0')[0]
        if not re.fullmatch(rb'BP_Voxel_GEN_0[1-5]_C',cls):continue
        pathpos=header.find(PREFIX.encode())
        if pathpos<0:continue
        fullname=header[pathpos:].split(b'\0')[0].decode('ascii','replace')
        if fullname not in rows:continue
        key,i,name,x,y,h=rows[fullname]
        if not name.startswith(cls.decode()[:-2]):continue
        for offset,prop in ((23,b'BoolProperty'),(50,b'TotalUnminedVoxels'),(102,b'CurrentUnminedVoxels'),
                            (156,b'NumResourcesGranted'),(209,b'VoxelActorLocation')):
            if not raw.startswith(prop+b'\0',p+offset):raise ValueError('Unexpected voxel layout')
        loc=struct.unpack_from('<fff',raw,p+283)
        if not math.dist((x,y,h),loc)<1:continue
        flag=raw[p+44]
        total,left,given=(struct.unpack_from('<i',raw,p+a)[0] for a in (94,148,201))
        if flag==1:state=3
        elif flag==0 and 0<left<total:state=2
        else:continue
        if name in result and result[name]!=state:raise ValueError('Conflicting voxel state')
        result[name]=state
    return prospect,int(stat.st_mtime),result

def write(path,lines):
    tmp=None
    try:
        with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',newline='',dir=path.parent,delete=False) as f:
            tmp=Path(f.name)
            for row in lines:f.write('\t'.join(map(str,row))+'\n')
        os.replace(tmp,path)
    finally:
        if tmp:tmp.unlink(missing_ok=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('save',type=Path)
    parser.add_argument('--placements',type=Path,required=True)
    parser.add_argument('--slots',type=Path,required=True)
    parser.add_argument('--caves',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--watch',action='store_true',help='Foreground, stop with Ctrl+C. Read only new stable saves.')
    a=parser.parse_args()
    if a.save.suffix.lower()!='.json' or a.save.resolve().parent==a.output.resolve():parser.error('Separate atlas folder required')
    rows=survey(a.placements,a.slots,a.caves)
    print(f'{len(rows)} exact 3D matches in {len(set(row[0] for row in rows.values()))} caves')
    last=None
    identity=None
    while True:
        try:
            stamp=a.save.stat().st_mtime_ns
            if stamp!=last and (not a.watch or time.time_ns()-stamp>2_000_000_000):
                prospect,ts,found=states(a.save,rows)
                if identity is not None and prospect!=identity:raise RuntimeError('World changed')
                if last is None:
                    a.output.mkdir(parents=True,exist_ok=True)
                    write(a.output/'veins.tsv',rows.values())
                write(a.output/'mined.tsv',itertools.chain([('Terrain_016',prospect,ts)],sorted(found.items())))
                counts=collections.Counter((row[0],found[row[2]]) for row in rows.values() if row[2] in found)
                print('Confirmed',len(found),'by cave and state (2 partial, 3 mined)',sorted(counts.items()),flush=True)
                last,identity=stamp,prospect
        except (OSError,ValueError,KeyError,zlib.error) as error:
            if not a.watch:raise
            print('Skipped incomplete save',type(error).__name__,flush=True)
        if not a.watch:return
        time.sleep(5)
if __name__=='__main__':main()

