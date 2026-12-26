#!/usr/bin/env python3
"""Independent, bounded IDR v2 reference reader for testing the Pascal importer.
Source: IDR KnowledgeBase.cpp/.h and KBBuilder KB.pas.
No database or extracted proprietary library data is bundled.
"""
import argparse, hashlib, json, struct
from pathlib import Path
from collections import Counter

class Reader:
    def __init__(self, data, p=0, end=None):
        self.data=data; self.p=p; self.end=len(data) if end is None else end
        if not 0<=p<=self.end<=len(data): raise ValueError('bad bounds')
    def take(self,n):
        if not 0<=n<=self.end-self.p: raise ValueError(f'out of range at {self.p:#x}, need {n}')
        p=self.p; self.p+=n; return self.data[p:self.p]
    def u8(self): return self.take(1)[0]
    def u16(self): return int.from_bytes(self.take(2),'little')
    def u32(self): return int.from_bytes(self.take(4),'little')
    def i32(self): return int.from_bytes(self.take(4),'little',signed=True)
    def text(self):
        b=self.take(self.u16())
        if self.u8()!=0 or b'\0' in b: raise ValueError(f'invalid string at {self.p:#x}')
        return b.decode('latin1') # lossless byte mapping, not asserted original encoding
    def block(self):
        n=self.u32(); p=self.p; self.take(n); return Reader(self.data,p,p+n)
    def done(self):
        if self.p!=self.end: raise ValueError(f'{self.end-self.p} trailing bytes at {self.p:#x}')

def dump(r):
    x=r.block(); n=x.u32(); m=x.u32(); code=x.take(n); mask=x.take(n)
    fixes=[]
    for _ in range(m if n else 0):
        k=x.u8(); off=x.u32(); name=x.text()
        fixes.append(dict(kind_raw=k,offset=off,target_name=name,in_range=off<n))
    x.done()
    return dict(code_hex=code.hex().upper(),mask_hex=mask.hex().upper(),fixups=fixes,fixup_count_raw=m,code_size_raw=n)

def members(r,fn):
    x=r.block(); n=x.u16(); a=[fn(x) for _ in range(n)]; x.done();return a

def parse(data):
    if not 297<=len(data)<=256*1024*1024: raise ValueError('bad file size')
    r=Reader(data); sig=r.take(24)
    if sig!=b'IDR Knowledge Base File\0': raise ValueError('only IDR v2 supported')
    msil=r.u8(); compiler=r.u32(); crc=r.u32(); desc=r.take(256).split(b'\0',1)[0].decode('latin1'); version=r.u32()
    if msil!=0 or version!=2: raise ValueError('unsupported profile')
    p=int.from_bytes(data[-4:],'little'); idx=Reader(data,p,len(data)-4)
    if p<r.p: raise ValueError('bad section offset')
    sections=[]; ranges=[]
    for kind in ['module','constant','type','variable','resource','routine']:
        count=idx.u32(); maximum=idx.u32()
        if count>500000 or count*16>idx.end-idx.p: raise ValueError('index count')
        entries=[]
        for i in range(count):
            o,n,mid,nid=idx.u32(),idx.u32(),idx.i32(),idx.i32()
            if not r.p<=o<p or not 0<n<=p-o: raise ValueError('record bounds')
            entries.append((o,n)); ranges.append((o,o+n))
        sections.append((kind,entries))
    idx.done()
    ranges.sort()
    if any(a[1]>b[0] for a,b in zip(ranges,ranges[1:])): raise ValueError('overlapping records')
    yield dict(record='header',schema=1,origin='IDR-KB-v2',compiler_id_raw=compiler,description=desc,crc_raw=crc,pointer_size=4,semantic_validated=False,text_encoding='latin1-byte-mapping')
    modules={}; counts=Counter()
    for kind,entries in sections:
        for i,(o,n) in enumerate(entries):
            x=Reader(data,o,o+n); row=dict(record=kind,id=i,offset=o,size=n)
            if kind=='type': row['size_raw']=x.u32()
            mid=x.u16(); name=x.text();row.update(module_id=mid,name=name)
            if kind=='module':
                row['filename']=x.text(); nu=x.u16();row['uses_ids']=[x.u16() for _ in range(nu)]; row['uses_names']=[x.text() for _ in range(nu)];modules[mid]=name
            else:
                row['unit']=modules.get(mid,'')
                if kind=='constant': row.update(kind_raw=x.u8(),type_name=x.text(),value=x.text());row.update(dump(x))
                elif kind=='type':
                    row.update(kind_raw=x.u8(),vmt_count=x.u16(),declaration=x.text());row.update(dump(x))
                    row['fields']=members(x,lambda y:dict(scope_raw=y.u8(),offset=y.i32(),case_raw=y.i32(),name=y.text(),type_name=y.text()))
                    row['properties']=members(x,lambda y:dict(scope_raw=y.u8(),index_raw=y.i32(),dispid_raw=y.i32(),name=y.text(),type_name=y.text(),read=y.text(),write=y.text(),stored=y.text()))
                    row['methods']=members(x,lambda y:dict(scope_raw=y.u8(),kind_raw=y.u8(),prototype=y.text()))
                elif kind=='variable': row.update(kind_raw=x.u8(),type_name=x.text(),absolute_name=x.text())
                elif kind=='resource': row.update(type_name=x.text());row['context']=x.text() if x.p<x.end else ''
                elif kind=='routine':
                    row.update(embedded=x.u8(),dump_kind_raw=x.u8(),method_kind_raw=x.u8(),call_kind_raw=x.u8(),vproc_raw=x.i32(),return_type=x.text());row.update(dump(x))
                    row['args']=members(x,lambda y:dict(tag=y.u8(),flags_raw=y.i32(),index_raw=y.i32(),name=y.text(),type_name=y.text()))
                    if x.p<x.end: row['locals_raw_hex']=x.take(x.end-x.p).hex().upper()
            x.done(); counts[kind]+=1;yield row
    yield dict(record='end',counts=dict(counts),semantic_validated=False)

def main():
    p=argparse.ArgumentParser();p.add_argument('input');p.add_argument('--output');a=p.parse_args();b=Path(a.input).read_bytes();rows=list(parse(b));rows[0]['sha256']=hashlib.sha256(b).hexdigest()
    if a.output:
        with open(a.output,'x',encoding='utf-8') as f:
            for row in rows:f.write(json.dumps(row,ensure_ascii=True)+'\n')
    print(json.dumps(rows[-1]))
if __name__=='__main__':main()
