#!/usr/bin/env python3
"""Read-only DCU header audit; does not parse declarations or execute binaries."""
import argparse, csv, hashlib, json, struct, zipfile
from collections import Counter
from pathlib import Path
MAGICS = {0x31554344: ('Delphi 1 candidate',16),0x50505348:('Delphi 2',32),0x44518641:('Delphi 3',32),0x4768A6D8:('Delphi 4',32),0xF21F148B:('Delphi 5',32),0x0E0000DD:('Delphi 6',32),0x0E8000DD:('Delphi 6',32),0x0F0000DF:('Delphi 7',32),0x0F8000DF:('Delphi 7',32),0x12000023:('Delphi 2006',32),0x14000039:('Delphi 2009',32),0x15000045:('Delphi 2010',32),0x1600034B:('Delphi XE',32),0x2400034D:('Delphi 12',32),0x2400234D:('Delphi 12',64),0x2500034D:('Delphi 13',32),0x2500234D:('Delphi 13',64)}
LIMIT=64*1024*1024
def record(archive,name,data):
    m=int.from_bytes(data[:4],'little') if len(data)>=4 else None
    profile,bits=MAGICS.get(m,('unknown',0))
    size=struct.unpack_from('<I',data,4)[0] if len(data)>=8 else None
    return dict(archive=archive,member=name,bytes=len(data),sha256=hashlib.sha256(data).hexdigest(),magic=f'{m:08X}' if m is not None else '',profile=profile,bits=bits,header_size=size,size_matches=(size==len(data)) if size is not None and bits!=16 else None)
def audit(paths):
    for p in paths:
        p=Path(p)
        if p.suffix.lower()=='.zip':
            with zipfile.ZipFile(p) as z:
                for info in z.infolist():
                    if info.filename.lower().endswith('.dcu') and not info.is_dir():
                        if info.file_size>LIMIT: raise ValueError(f'oversize {info.filename}')
                        yield record(p.name,info.filename,z.read(info))
        elif p.suffix.lower()=='.dcu':
            if p.stat().st_size>LIMIT: raise ValueError(f'oversize {p}')
            yield record(p.name,p.name,p.read_bytes())
def main():
    a=argparse.ArgumentParser();a.add_argument('paths',nargs='+');a.add_argument('--output',required=True);args=a.parse_args()
    rows=list(audit(args.paths)); nonempty=[r for r in rows if r['bytes']];
    with open(args.output,'w',encoding='utf-8',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(record('','',b'')));w.writeheader();w.writerows(rows)
    print(json.dumps(dict(files=len(rows),nonempty=len(nonempty),unique_nonempty=len({r['sha256'] for r in nonempty}),empty=len(rows)-len(nonempty),profiles=dict(Counter(f"{r['profile']} / {r['bits']}" for r in nonempty)),size_mismatch=sum(r['size_matches'] is False for r in nonempty)),indent=2))
if __name__=='__main__':main()
