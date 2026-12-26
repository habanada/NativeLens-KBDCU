program NativeLensDcuExport;
{$APPTYPE CONSOLE}
{$B-}
uses
  SysUtils, Classes, NL.KB.Json,
  DCU32 in 'src/DCU32.pas', DCUTbl in 'src/DCUTbl.pas',
  DCU_In in 'src/DCU_In.pas', DCU_Out in 'src/DCU_Out.pas',
  FixUp in 'src/FixUp.pas', DCURecs in 'src/DCURecs.pas',
  DasmDefs in 'src/DasmDefs.pas', DasmUtil in 'src/DasmUtil.pas',
  DasmCF in 'src/DasmCF.pas', DCP in 'src/DCP.pas',
  DasmX86 in 'src/DasmX86.pas', DasmMSIL in 'src/DasmMSIL.pas',
  Win64SEH in 'src/Win64SEH.pas', NL.Dcu.Export in 'NL.Dcu.Export.pas';
var Input, Output, Temp: string; U: TUnit; F: TFileStream; H: array[0..1] of Cardinal; W: TNLJsonWriter; Experimental: Boolean;
begin
  ExitCode := 1;
  if ParamCount <> 2 then begin Writeln('Usage: NativeLensDcuExport input.dcu output.jsonl'); Halt(2); end;
  Input := ExpandFileName(ParamStr(1)); Output := ExpandFileName(ParamStr(2)); Temp := Output + '.partial';
  try
    if not SameText(ExtractFileExt(Input), '.dcu') then raise Exception.Create('Only standalone DCU files supported');
    if SameText(Input, Output) or SameText(Input, Temp) or FileExists(Output) or FileExists(Temp) then
      raise Exception.Create('Output or partial already exists; refusing overwrite');
    F := TFileStream.Create(Input, fmOpenRead or fmShareDenyWrite);
    try
      if (F.Size < 16) or (F.Size > 64*1024*1024) then raise Exception.Create('DCU size outside budget');
      F.ReadBuffer(H, SizeOf(H));
      if H[1] <> F.Size then raise Exception.Create('DCU size field mismatch');
    finally F.Free end;
    Experimental := (H[0] = $2400034D) or (H[0] = $2400234D) or (H[0] = $2500034D) or (H[0] = $2500234D);
    {$IFNDEF NL_EXPERIMENTAL_MODERN_DCU}
    if Experimental then raise Exception.Create('Modern header requires experimental build');
    {$ENDIF}
    DCUPath := ExtractFileDir(Input); // no automatic registry library search
    PASPath := '';
    U := GetDCUByName(Input, '', 0, False, dcuplWin32, 0);
    if U = nil then raise Exception.Create('DCU parser returned no unit');
    CurUnit := U;
    if U.IsMSIL or not (U.Platform in [dcuplWin32,dcuplWin64]) then raise Exception.Create('Only native Windows profiles supported');
    W := TNLJsonWriter.Create(Temp);
    try ExportUnit(U, W, H[0], H[1], Experimental); finally W.Free end;
    FreeDCU;
    if not RenameFile(Temp,Output) then raise Exception.Create('Cannot publish export');
    ExitCode := 0;
  except
    on E: Exception do begin Writeln(ErrOutput,E.ClassName,': ',E.Message); ExitCode := 1; end;
  end;
  Halt(ExitCode);
end.
