import sys,tempfile,json,unittest,struct
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
from inventory import record
from validate_export import validate
class Tests(unittest.TestCase):
 def test_headers(self):
  for magic,bits in [(0x2400034D,32),(0x2500234D,64),(0x0e0000dd,32)]:
   r=record('a','x',struct.pack('<II',magic,8));self.assertEqual(r['bits'],bits);self.assertTrue(r['size_matches'])
  self.assertFalse(record('a','x',struct.pack('<II',0x2500234D,99))['size_matches'])
  self.assertIsNone(record('a','x',b'')['size_matches'])
 def test_validator(self):
  rows=[dict(record='header',schema=1,semantic_validated=False,known_stop_tag=True,experimental=True),dict(record='routine',id=1,code_hex='AABB',code_size_raw=2,fixups=[dict(offset=0,width_hint=-1)]),dict(record='end',routines=1,types=0,declarations=0,code_bytes=2,semantic_validated=False)]
  with tempfile.TemporaryDirectory() as d:
   p=Path(d)/'a.jsonl'
   def write():p.write_text('\n'.join(map(json.dumps,rows)))
   write();self.assertEqual(validate(p)['code_bytes'],2);self.assertTrue(validate(p)['findings'])
   rows[1]['fixups'][0]['offset']=2;write();self.assertRaises(ValueError,validate,p)
   rows[1]['fixups']=[];rows[-1]['routines']=2;write();self.assertRaises(ValueError,validate,p)
   rows.pop();write();self.assertRaises(ValueError,validate,p)
if __name__=='__main__':unittest.main()
