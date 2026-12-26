#!/usr/bin/env python3
"""Independent JSONL consistency checks, not a DCU parser or semantic oracle."""
import argparse,json,re
from collections import Counter
from pathlib import Path

def validate(path):
    counts=Counter(); header=None; footer=None; total=0; ids=set(); findings=[]
    with Path(path).open(encoding='utf-8-sig') as stream:
        for i,line in enumerate(stream,1):
            if len(line)>8*1024*1024: raise ValueError(f'line {i} too large')
            r=json.loads(line); kind=r['record']
            if footer is not None: raise ValueError('trailing records')
            if i==1:
                if kind!='header' or r['schema']!=1: raise ValueError('invalid header')
                header=r; continue
            if kind=='end': footer=r; continue
            if kind not in ('routine','type','declaration','dependencies'): raise ValueError(f'unknown record {kind}')
            counts[kind]+=1
            if kind in ('type','routine','declaration'):
                key=('type' if kind=='type' else 'address',r['id'])
                if key in ids: raise ValueError(f'duplicate id {key}')
                ids.add(key)
            if kind=='routine' and 'code_hex' in r:
                h=r['code_hex']; n=len(bytes.fromhex(h)); total+=n
                if not re.fullmatch('[0-9A-Fa-f]+',h) or n!=r['code_size_raw']: raise ValueError('code length mismatch')
                for f in r['fixups']:
                    if not 0<=f['offset']<n: raise ValueError('fixup out of range')
                    w=f['width_hint']
                    if w<0 or f['offset']+w>n: findings.append(f"routine {r['id']}: unverified fixup width/range")
    if header is None or footer is None: raise ValueError('incomplete export')
    for k in ('routine','type','declaration'):
        if footer[k+'s']!=counts[k]: raise ValueError(f'{k} count mismatch')
    if footer['code_bytes']!=total: raise ValueError('code byte count mismatch')
    if header['semantic_validated'] or footer['semantic_validated']: raise ValueError('unexpected validation claim')
    if not header['known_stop_tag']: findings.append('parser stopped on unrecognized grammar tag')
    return dict(records=dict(counts),code_bytes=total,experimental=header['experimental'],findings=findings,semantic_validated=False)
if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('file');args=a.parse_args();print(json.dumps(validate(args.file),indent=2))
