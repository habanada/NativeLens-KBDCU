#!/usr/bin/env python3
"""Portable native DCU test runner. Never executes input binaries. Not a sandbox."""
import argparse,csv,hashlib,subprocess,time,json,zipfile,tempfile,os
from pathlib import Path
from validate_export import validate
MODERN={0x2400034d,0x2400234d,0x2500034d,0x2500234d}
def inputs(paths):
    for path in paths:
        p=Path(path)
        if p.is_dir():
            for f in sorted(p.rglob('*.dcu')):
                if f.stat().st_size<=64*1024*1024:yield str(f),f.read_bytes()
        elif p.suffix.lower()=='.zip':
            with zipfile.ZipFile(p) as z:
                for i in z.infolist():
                    if i.filename.lower().endswith('.dcu') and i.file_size<=64*1024*1024:
                        yield f'{p.name}:{i.filename}',z.read(i)
        elif p.suffix.lower()=='.dcu' and p.stat().st_size<=64*1024*1024:yield str(p),p.read_bytes()
def main():
    a=argparse.ArgumentParser();a.add_argument('--exe',required=True);a.add_argument('--output',required=True);a.add_argument('--timeout',type=int,default=25);a.add_argument('--experimental',action='store_true');a.add_argument('paths',nargs='+');args=a.parse_args()
    if not 1<=args.timeout<=600:raise SystemExit('timeout must be 1..600')
    exe=Path(args.exe).resolve(strict=True);out=Path(args.output).resolve();out.mkdir(parents=True,exist_ok=False)
    fields=['id','path','sha256','magic','size','status','exit','ms','routines','types','parsed_offset','stop_tag','error']
    with (out/'results.csv').open('w',newline='',encoding='utf-8') as f:
        wr=csv.DictWriter(f,fieldnames=fields);wr.writeheader()
        for i,(name,b) in enumerate(inputs(args.paths),1):
            h=hashlib.sha256(b).hexdigest();ident=f'{i:06}-{h[:12]}';d=out/ident;d.mkdir();magic=int.from_bytes(b[:4],'little');row=dict(id=ident,path=name,sha256=h,magic=f'{magic:08X}',size=len(b),status='invalid-header');t=time.monotonic()
            try:
                if b[:4]==b'DCU1':row['status']='unsupported-delphi1'
                elif len(b)<16 or int.from_bytes(b[4:8],'little')!=len(b):row['status']='invalid-header'
                elif magic in MODERN and not args.experimental:row['status']='experimental-disabled'
                else:
                    # No ZIP paths are extracted to disk. Preserve only a safe leaf name.
                    leaf=name.replace('\\','/').rsplit('/',1)[-1].rsplit(':',1)[-1]
                    if not leaf or any(c in leaf for c in '<>:"/\\|?*\0'):leaf='input.dcu'
                    with tempfile.TemporaryDirectory() as td:
                        src=Path(td)/leaf;src.write_bytes(b);dst=d/'unit.jsonl'
                        with (d/'stdout.log').open('wb') as stdout,(d/'stderr.log').open('wb') as stderr:
                            try:r=subprocess.run([str(exe),str(src),str(dst)],cwd=d,stdout=stdout,stderr=stderr,timeout=args.timeout)
                            except subprocess.TimeoutExpired:row['status']='timeout';r=None
                        if r is not None:
                            row['exit']=r.returncode;row['status']='parser-error'
                            if r.returncode==0 and dst.is_file():
                                row['status']='invalid-export';v=validate(dst)
                                with dst.open(encoding='utf-8-sig') as s:head=json.loads(next(s))
                                if head['magic']!=row['magic'] or head['size']!=len(b):raise ValueError('header mismatch')
                                row.update(status='partial-grammar' if not head['known_stop_tag'] else 'experimental-export' if head['experimental'] else 'legacy-export',routines=v['records'].get('routine',0),types=v['records'].get('type',0),parsed_offset=head['parsed_offset'],stop_tag=head['stop_tag'])
            except Exception as e:row['error']=str(e)
            row['ms']=int((time.monotonic()-t)*1000);wr.writerow(row);f.flush();print(ident,row['status'],name,flush=True)
if __name__=='__main__':main()
