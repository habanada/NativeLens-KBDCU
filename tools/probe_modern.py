#!/usr/bin/env python3
"""Independent translation of legacy ReadUnitHeader/ReadSourceFiles for modern native DCUs.
Tests only prefix grammar; does not parse declarations or machine-code blocks.
"""
import argparse, json, zipfile
from pathlib import Path
from collections import Counter
from idr_reference import Reader
MAGICS={0x2400034d,0x2400234d,0x2500034d,0x2500234d}
def probe(data):
    r=Reader(data);magic=r.u32()
    if magic not in MAGICS: raise ValueError('unsupported magic')
    if r.u32()!=len(data): raise ValueError('size mismatch')
    r.take(10)
    def ndx():
        b=r.u8(); n=1
        while n<=4 and b&(1<<(n-1)):n+=1
        if n<5:return int.from_bytes(bytes([b])+r.take(n-1),'little')>>n
        v=r.u32()
        if b&0xf0:r.u32()
        return v
    def name(long=True):
        n=r.u8()
        if n==255 and long:n=r.u32()
        return r.take(n).decode('latin1')
    namespace=name(False);ndx();ndx();tag=r.u8()
    if tag==0x96:flags=[ndx(),ndx(),ndx()];tag=r.u8()
    else:flags=[]
    sources=[]
    while tag in (0x70,0x71,0x72,0x73,0x76):
        if len(sources)>=100000: raise ValueError('source record budget')
        s=name();stamp=r.u32();idx=ndx();sources.append(dict(tag=tag,name=s,index=idx));tag=r.u8()
    if not sources:raise ValueError('no source records')
    main=next((x for x in reversed(sources) if x['index']==0),sources[0]);
    return dict(magic=f'{magic:08X}',namespace=namespace,flags=flags,source_count=len(sources),main=main['name'],next_tag=tag,offset=r.p-1)
def main():
    p=argparse.ArgumentParser();p.add_argument('archives',nargs='+');p.add_argument('--output');a=p.parse_args();rows=[]
    for path in a.archives:
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                if not i.filename.lower().endswith('.dcu') or i.file_size>64*1024*1024:continue
                with z.open(i) as f:
                    b=f.read(4)
                    if int.from_bytes(b,'little') not in MAGICS:continue
                    b+=f.read()
                try:row=probe(b);row['status']='prefix-read'
                except ValueError as e:row=dict(status='error',error=str(e))
                row.update(archive=Path(path).name,member=i.filename);rows.append(row)
    result=dict(counts=dict(Counter(r['status'] for r in rows)),next_tags=dict(Counter(f"{r['next_tag']:02X}" for r in rows if 'next_tag' in r)),rows=rows)
    if a.output:Path(a.output).write_text(json.dumps(result,indent=2),encoding='utf-8')
    print(json.dumps({k:v for k,v in result.items() if k!='rows'}))
if __name__=='__main__':main()
