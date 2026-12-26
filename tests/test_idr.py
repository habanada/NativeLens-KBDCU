import sys,struct,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
from idr_reference import parse

def w(n):return struct.pack('<H',n)
def d(n):return struct.pack('<I',n)
def s(t):b=t.encode('latin1');return w(len(b))+b+b'\0'
def block(b):return d(len(b))+b

def fixture():
    header=b'IDR Knowledge Base File\0'+b'\0'+d(7)+d(0xffffffff)+bytes(256)+d(2)
    code=bytes(range(32));mask=bytes(4)+b'\xff'*4+bytes(24)
    module=w(0)+s('Fixture')+s('Fixture.dcu')+w(0)
    args=w(1)+b'\x21'+d(8)+d(0)+s('X')+s('Integer')
    dump=d(32)+d(1)+code+mask+b'J'+d(4)+s('Fixture.Other')
    routine=w(0)+s('Test')+b'\x00CF\x00'+d(0)+s('Integer')+block(dump)+block(args)
    index=[];off=len(header)
    for section in [[module],[],[],[],[],[routine]]:
        b=d(len(section))+d(max(map(len,section),default=0))
        for row in section:b+=d(off)+d(len(row))+d(0)+d(0);off+=len(row)
        index.append(b)
    return header+module+routine+b''.join(index)+d(off)
class Tests(unittest.TestCase):
    def test_fixture(self):
        rows=list(parse(fixture()));r=rows[2];self.assertEqual(r['unit'],'Fixture');self.assertEqual(r['args'][0]['type_name'],'Integer');self.assertEqual(r['fixups'][0]['target_name'],'Fixture.Other');self.assertEqual(bytes.fromhex(r['mask_hex']).count(255),4)
    def test_truncation(self):
        b=fixture()
        for n in range(len(b)):
            with self.assertRaises(ValueError):list(parse(b[:n]))
    def test_bad_index(self):
        b=fixture();p=int.from_bytes(b[-4:],'little');x=bytearray(b);x[p+8:p+12]=d(0)
        with self.assertRaises(ValueError):list(parse(bytes(x)))
if __name__=='__main__':unittest.main()
