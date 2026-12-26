program NativeLensIdrImport;
{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}
{$APPTYPE CONSOLE}
uses SysUtils, NL.KB.Json, NL.KB.Idr;
var KB:TIdrKB; W:TNLJsonWriter; Src,Dst,Temp:string;
begin
  ExitCode:=1;
  if ParamCount<>3 then begin Writeln('Usage: NativeLensIdrImport input.bin output.jsonl compiler-profile'); Halt(2) end;
  Src:=ExpandFileName(ParamStr(1)); Dst:=ExpandFileName(ParamStr(2)); Temp:=Dst+'.partial';
  try
    if SameText(Src,Dst) or SameText(Src,Temp) or FileExists(Dst) or FileExists(Temp) then raise Exception.Create('Refusing to overwrite');
    KB:=TIdrKB.Create;
    try
      W:=TNLJsonWriter.Create(Temp);
      try KB.Load(Src,ParamStr(3),W) finally W.Free end;
      if not RenameFile(Temp,Dst) then raise Exception.Create('Cannot publish output');
      Writeln('Imported ',Length(KB.Routines),' routines; advisory only'); ExitCode:=0;
    finally KB.Free end;
  except on E:Exception do Writeln(ErrOutput,E.ClassName,': ',E.Message) end;
  Halt(ExitCode);
end.
