#!/usr/bin/env python3
"""Compare a compiled Pascal IDR importer to the independent reference, locally."""
import argparse,json,subprocess,tempfile
from pathlib import Path
from idr_reference import parse

def normalize(rows):
    for r in rows:
        r.pop('profile',None);r.pop('candidate_eligible',None);r.pop('sha256',None)
        if r['record']=='end':r['counts']={k:v for k,v in r['counts'].items() if v}
    return rows

def main():
    a=argparse.ArgumentParser();a.add_argument('--exe',required=True);a.add_argument('--directory',required=True);args=a.parse_args();exe=Path(args.exe).resolve(strict=True)
    files=sorted(Path(args.directory).rglob('syskb*.bin'))
    if not files:raise SystemExit('No syskb*.bin files')
    with tempfile.TemporaryDirectory() as d:
        for i,p in enumerate(files):
            dst=Path(d)/f'{i}.jsonl';subprocess.run([str(exe),str(p.resolve()),str(dst),p.stem],check=True,timeout=60)
            with dst.open(encoding='utf-8-sig') as f:actual=normalize([json.loads(l) for l in f])
            expected=normalize(list(parse(p.read_bytes())))
            if actual!=expected:
                for j,(x,y) in enumerate(zip(actual,expected)):
                    if x!=y:raise AssertionError(f'{p.name}: row {j}, keys differing: {[k for k in set(x)|set(y) if x.get(k)!=y.get(k)]}')
                raise AssertionError(f'{p.name}: record count mismatch')
            print(p.name,'PASS',len(actual)-2,'records')
    print('Structural parity only, not semantic proof')
if __name__=='__main__':main()
