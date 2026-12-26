program NLKBFixtureApp;
{$APPTYPE CONSOLE}
uses NLKBFixture;
var A:TSampleRec; Y:Int64; C:TChild;
begin
 A.A:=5; A.B:=7; Y:=3;
 C:=TChild.Create;
 try C.Count:=4; C.Name:='test'; Writeln(C.Compute(8)); Writeln(Combine(A,2,Y)); Writeln(Pick(Integer(11))); Writeln(Pick(Int64(12))); finally C.Free end;
end.
