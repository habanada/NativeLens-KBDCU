unit NativeLens.KB.Candidates;
// NativeLens KB stage 02: advisory exact matching only, no automatic type application.
{$B-}
interface
uses System.SysUtils, System.Classes, System.JSON, System.Generics.Collections;
type
  TKBCandidate = record
    UnitName, Name, Magic, OriginFile, SourceHash, CodeHex, ReturnType: string;
    PointerSize, RoutineId, CallKindRaw: Integer;
  end;
  TKBIndex = class
  private
    FRows: TList<TKBCandidate>;
  public
    constructor Create;
    destructor Destroy; override;
    // Approval is explicit: caller must validate the exact source profile and file independently.
    // Experimental exports are intentionally rejected, even if Approved=True.
    procedure LoadApproved(const FileName, ExpectedMagic, SourceHash: string; Approved: Boolean);
    function FindExact(const Code: TBytes; const Magic: string; PointerSize: Integer): TArray<TKBCandidate>;
  end;
implementation
function Val(J: TJSONObject; const K: string): TJSONValue;
begin Result:=J.GetValue(K); if Result=nil then raise EConvertError.Create('Missing '+K) end;
function Str(J:TJSONObject; const K:string):string;
var V:TJSONValue;
begin V:=Val(J,K); if not (V is TJSONString) then raise EConvertError.Create('Not a string: '+K); Result:=V.Value end;
function Num(J:TJSONObject;const K:string):Integer;
var V:TJSONValue;
begin V:=Val(J,K); if not (V is TJSONNumber) or not TryStrToInt(V.Value,Result) then raise EConvertError.Create('Not an integer: '+K) end;
function Flag(J:TJSONObject;const K:string):Boolean;
var V:TJSONValue;
begin V:=Val(J,K); if not (V is TJSONBool) then raise EConvertError.Create('Not a boolean: '+K); Result:=SameText(V.Value,'true') end;
function IsHex(const S:string):Boolean;
var C:Char;
begin Result:=False; for C in S do if not CharInSet(C,['0'..'9','a'..'f','A'..'F']) then Exit; Result:=True end;
function ToHex(const Code:TBytes):string;
const D='0123456789ABCDEF';
var I:Integer;
begin SetLength(Result,2*Length(Code)); for I:=0 to High(Code) do begin Result[2*I+1]:=D[(Code[I] shr 4)+1]; Result[2*I+2]:=D[(Code[I] and 15)+1] end end;
constructor TKBIndex.Create;
begin inherited; FRows:=TList<TKBCandidate>.Create end;
destructor TKBIndex.Destroy;
begin FRows.Free; inherited end;
procedure TKBIndex.LoadApproved(const FileName, ExpectedMagic, SourceHash:string; Approved:Boolean);
var Reader:TStreamReader; Tmp:TList<TKBCandidate>; J:TJSONObject; V,Child:TJSONValue; F:TFileStream;
    Line,Kind,UnitName,Magic,CodeHex:string; PtrSize,NR,NT,ND,Lines:Integer; Ended:Boolean; R:TKBCandidate;
begin
  if not Approved then raise EArgumentException.Create('Explicit external validation required');
  if (Length(SourceHash)<>64) or not IsHex(SourceHash) then raise EArgumentException.Create('Expected SHA256 provenance');
  if (Length(ExpectedMagic)<>8) or not IsHex(ExpectedMagic) then raise EArgumentException.Create('Invalid magic');
  F:=TFileStream.Create(FileName,fmOpenRead or fmShareDenyWrite);
  try
    if F.Size>256*1024*1024 then raise EConvertError.Create('Export exceeds size budget');
    Reader:=TStreamReader.Create(F,TEncoding.UTF8,True);
    Tmp:=TList<TKBCandidate>.Create;
    try
      Lines:=0; NR:=0; NT:=0; ND:=0; Ended:=False; PtrSize:=0;
      while not Reader.EndOfStream do begin
        Line:=Reader.ReadLine; Inc(Lines);
        if (Lines>1000000) or (Length(Line)>8*1024*1024) or Ended then raise EConvertError.Create('Unexpected record or budget exceeded');
        V:=TJSONObject.ParseJSONValue(Line);
        try
          if not (V is TJSONObject) then raise EConvertError.Create('Invalid JSONL'); J:=TJSONObject(V);
          Kind:=Str(J,'record');
          if Lines=1 then begin
            if (Kind<>'header') or (Num(J,'schema')<>1) or Flag(J,'experimental') or not Flag(J,'known_stop_tag') then raise EConvertError.Create('Unapproved parser profile');
            Magic:=Str(J,'magic'); PtrSize:=Num(J,'pointer_size'); UnitName:=Str(J,'unit');
            if not SameText(Magic,ExpectedMagic) or not (PtrSize in [4,8]) or (UnitName='') then raise EConvertError.Create('Profile mismatch');
          end else if Kind='routine' then begin
            Inc(NR);
            // Do not infer relocation widths, ABI slots, or semantic validity from raw records.
            if Flag(J,'just_data') or not Flag(J,'fixup_table_present') then Continue;
            Child:=J.GetValue('code_hex'); if not (Child is TJSONString) then Continue;
            CodeHex:=UpperCase(Child.Value);
            if (Length(CodeHex)<48) or (Length(CodeHex) mod 2<>0) or not IsHex(CodeHex) or (Length(CodeHex) div 2<>Num(J,'code_size_raw')) then Continue;
            if not (Val(J,'fixups') is TJSONArray) then raise EConvertError.Create('Invalid fixups');
            if TJSONArray(Val(J,'fixups')).Count<>0 then Continue;
            R.Name:=Str(J,'name'); if R.Name='' then Continue;
            R.UnitName:=UnitName; R.Magic:=Magic; R.PointerSize:=PtrSize; R.OriginFile:=FileName; R.SourceHash:=LowerCase(SourceHash);
            R.CodeHex:=CodeHex; R.ReturnType:=Str(J,'return_type'); R.RoutineId:=Num(J,'id'); R.CallKindRaw:=Num(J,'call_kind_raw'); Tmp.Add(R);
          end else if Kind='type' then Inc(NT)
          else if Kind='declaration' then Inc(ND)
          else if Kind='end' then begin
            if (Num(J,'routines')<>NR) or (Num(J,'types')<>NT) or (Num(J,'declarations')<>ND) then raise EConvertError.Create('Count mismatch'); Ended:=True
          end else if Kind<>'dependencies' then raise EConvertError.Create('Unknown record');
        finally V.Free end;
      end;
      if not Ended then raise EConvertError.Create('Missing footer');
      FRows.AddRange(Tmp.ToArray);
    finally Tmp.Free; Reader.Free end;
  finally F.Free end;
end;
function TKBIndex.FindExact(const Code:TBytes;const Magic:string; PointerSize:Integer):TArray<TKBCandidate>;
var H:string; R:TKBCandidate; L:TList<TKBCandidate>;
begin
  Result:=nil; if (Length(Code)<24) or (Length(Code)>1024*1024) then Exit;
  H:=ToHex(Code); L:=TList<TKBCandidate>.Create;
  try
    for R in FRows do if (R.PointerSize=PointerSize) and SameText(R.Magic,Magic) and (R.CodeHex=H) then L.Add(R);
    Result:=L.ToArray; // All collisions retained, never silently select first.
  finally L.Free end;
end;
end.
