"""Build the Windows release. Invoke with a clean symbols folder and an output path."""
import argparse,hashlib,zipfile,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
MODULES='atlas atlasbearing atlasextra atlasicons atlasmachines atlasroute atlassymbols atlastiles atlasui atlasveins buildings compass_labels compass fonts identity infrastructure journal main mapdata overlay settings tracker window atlasmissions atlaslang atlasimport atlasinflate atlasprospect'.split()
def package(symbols,output):
    result={name:ROOT/name for name in ['Install.cmd','Rollback.cmd','AtlasSetup.ps1','INSTALL.md','LICENSE','NOTICE']}
    for name in MODULES:
        path='ProspectAtlas/Scripts/'+name+'.lua'
        result[path]=ROOT/path
    idx=(symbols/'symbols.tsv').read_text('utf-8-sig').splitlines()
    ids=[row.split('\t',1)[0] for row in idx]
    if len(ids)!=4004 or len(set(ids))!=4004 or any(not re.fullmatch('[a-f0-9]{4,6}',s) for s in ids):
        raise ValueError('Expected the 4004 symbol IDs from the pinned generator')
    for f in ['NOTICE','LICENSE','symbols.tsv']+[i+'.png' for i in ids]:
        result['ProspectAtlas/symbols/'+f]=symbols/f
    if output.exists(): raise FileExistsError(output)
    payload={}
    for name,p in sorted(result.items()):
        if not p.is_file() or p.is_symlink(): raise ValueError(name)
        data=p.read_bytes()
        if name.endswith(('.ps1','.cmd')):
            data=data.replace(b'\r\n',b'\n').replace(b'\n',b'\r\n')
        if name.endswith('.ps1') and not data.startswith(b'\xef\xbb\xbf'): raise ValueError('Missing Windows PowerShell UTF-8 BOM')
        if name.endswith('.png'):
            if not data.startswith(b'\x89PNG\r\n\x1a\n') or data[16:24]!=bytes.fromhex('0000004000000040'): raise ValueError(name)
        else:
            body=data.decode('utf-8-sig')
            if re.search(r'(?i)(?:\b[A-Z]:[\\/]|7656119\d{10}|Steam[L]ibrary)',body):
                raise ValueError('Check private data in '+name)
        payload[name]=data
    output.parent.mkdir(exist_ok=True,parents=True)
    with zipfile.ZipFile(output,'x') as z:
        for name,data in payload.items():
            entry=zipfile.ZipInfo(name,(2026,12,26,0,0,0))
            entry.create_system=0
            entry.external_attr=32
            z.writestr(entry,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(output) as z:
        if z.testzip() or len(z.namelist())!=len(payload): raise ValueError('ZIP integrity')
    checksum=hashlib.sha256(output.read_bytes()).hexdigest()
    output.with_suffix('.sha256').write_bytes((checksum+'  '+output.name+'\n').encode('ascii'))
    print(checksum,output.name)
if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('symbols',type=Path)
    ap.add_argument('output',type=Path)
    args=ap.parse_args()
    package(args.symbols,args.output)
