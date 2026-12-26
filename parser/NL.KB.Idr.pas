unit NL.KB.Idr;
// NativeLens independent reader for the documented IDR v2 database format.
// Based on format observations from IDR KnowledgeBase.cpp/.h and KBBuilder KB.pas.
// All declarations/signatures are advisory. Does not execute input code.
{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}
{$B-}
interface
uses SysUtils, Classes, NL.KB.Json;
type
  TIdrRoutine = record
    Id: Integer;
    UnitName, Name, ReturnType: UnicodeString;
    Code, Mask: TBytes;
    CallKind: Byte;
    SignatureUsable: Boolean;
  end;
  TIdrRoutines = array of TIdrRoutine;
  TIdrKB = class
  private
    FRoutines: TIdrRoutines;
    FProfile: string;
  public
    // Profile is an explicit caller label, never guessed from the often-zero raw header.
    procedure Load(const FileName, Profile: string; Writer: TNLJsonWriter = nil);
    function FindCandidates(const Code: TBytes; const Profile: string): TIdrRoutines;
    property Routines: TIdrRoutines read FRoutines;
    property Profile: string read FProfile;
  end;
implementation
const MaxFile=256*1024*1024; MaxRows=500000;
  Kinds: array[0..5] of string=('module','constant','type','variable','resource','routine');
type
  TCursor = record
    Data:TBytes;
    Pos, Limit:Integer;
    procedure Init(const B:TBytes; Start, Stop:Integer);
    procedure Need(N:Integer);
    function U8:Byte;
    function U16:Word;
    function U32:Cardinal;
    function I32:LongInt;
    function Bytes(N:Integer):TBytes;
    function Text:UnicodeString;
    function Block:TCursor;
    procedure Done;
  end;
  TEntry = record Offset, Size:Integer end;
  TEntries = array of TEntry;
  TSections = array[0..5] of TEntries;
  TMemberKind = (mkField,mkProperty,mkMethod,mkArg);
procedure Bad(const S:string); begin raise EConvertError.Create(S) end;
procedure TCursor.Init(const B:TBytes;Start,Stop:Integer);
begin if (Start<0) or (Stop<Start) or (Stop>Length(B)) then Bad('Invalid cursor'); Data:=B; Pos:=Start; Limit:=Stop end;
procedure TCursor.Need(N:Integer);
begin if (N<0) or (N>Limit-Pos) then Bad('Truncated IDR record at '+IntToHex(Pos,8)) end;
function TCursor.U8:Byte; begin Need(1); Result:=Data[Pos]; Inc(Pos) end;
function TCursor.U16:Word; begin Need(2); Result:=Word(Data[Pos]) or (Word(Data[Pos+1]) shl 8); Inc(Pos,2) end;
function TCursor.U32:Cardinal;
begin Need(4); Result:=Cardinal(Data[Pos]) or (Cardinal(Data[Pos+1]) shl 8) or (Cardinal(Data[Pos+2]) shl 16) or (Cardinal(Data[Pos+3]) shl 24); Inc(Pos,4) end;
function TCursor.I32:LongInt; begin Result:=LongInt(U32) end;
function TCursor.Bytes(N:Integer):TBytes;
begin Need(N); Result:=Copy(Data,Pos,N); Inc(Pos,N) end;
function TCursor.Text:UnicodeString;
var N,I:Integer;
begin
  N:=U16; Need(N+1); SetLength(Result,N);
  for I:=1 to N do begin if Data[Pos+I-1]=0 then Bad('Embedded NUL'); Result[I]:=WideChar(Data[Pos+I-1]) end;
  Inc(Pos,N); if U8<>0 then Bad('Missing terminator');
end;
function TCursor.Block:TCursor;
var N:Cardinal;
begin N:=U32; if N>Cardinal(Limit-Pos) then Bad('Invalid sub-block'); Result.Init(Data,Pos,Pos+Integer(N)); Inc(Pos,Integer(N)) end;
procedure TCursor.Done; begin if Pos<>Limit then Bad('Trailing bytes at '+IntToHex(Pos,8)) end;
function Hex(const B:TBytes):UnicodeString;
const D:UnicodeString='0123456789ABCDEF';
var I:Integer;
begin SetLength(Result,Length(B)*2); for I:=0 to High(B) do begin Result[2*I+1]:=D[(B[I] shr 4)+1]; Result[2*I+2]:=D[(B[I] and 15)+1] end end;
function ByteText(const B:TBytes):UnicodeString;
var I,N:Integer;
begin N:=0; while (N<Length(B)) and (B[N]<>0) do Inc(N); SetLength(Result,N); for I:=0 to N-1 do Result[I+1]:=WideChar(B[I]) end;
procedure Dump(var R:TCursor;J:TJSONObject;out Code,Mask:TBytes;out Safe:Boolean);
var X:TCursor; N,M,O:Cardinal; I,Fixed:Integer; K:Byte; A:TJSONArray; F:TJSONObject; Target:UnicodeString;
begin
  X:=R.Block; N:=X.U32; M:=X.U32;
  if N>Cardinal((X.Limit-X.Pos) div 2) then Bad('Invalid dump length');
  Code:=X.Bytes(Integer(N)); Mask:=X.Bytes(Integer(N));
  JS(J,'code_hex',Hex(Code)); JS(J,'mask_hex',Hex(Mask)); JI(J,'code_size_raw',N); JI(J,'fixup_count_raw',M);
  Safe:=N>=24; Fixed:=0;
  for I:=0 to High(Mask) do begin if Mask[I]=0 then Inc(Fixed) else if Mask[I]<>255 then Safe:=False end;
  Safe:=Safe and (Fixed>=24);
  if (N=0) and (M<>0) then Safe:=False;
  A:=TJSONArray.Create; J.AddPair('fixups',A);
  if N<>0 then begin
    if M>Cardinal((X.Limit-X.Pos) div 8) then Bad('Invalid fixup count');
    for I:=1 to Integer(M) do begin
      K:=X.U8; O:=X.U32; Target:=X.Text;
      F:=TJSONObject.Create; A.AddElement(F); JI(F,'kind_raw',K); JI(F,'offset',O); JS(F,'target_name',Target); JB(F,'in_range',O<N);
      if O>=N then Safe:=False;
      // Do not infer width or regenerate the stored mask from named fixups.
    end;
  end;
  X.Done;
end;
function Members(var R:TCursor;Kind:TMemberKind):TJSONArray;
var X:TCursor; I,N:Integer; J:TJSONObject;
begin
  X:=R.Block; N:=X.U16; Result:=TJSONArray.Create;
  try
    for I:=1 to N do begin
      J:=TJSONObject.Create; Result.AddElement(J);
      if Kind=mkArg then begin JI(J,'tag',X.U8); JI(J,'flags_raw',X.I32); JI(J,'index_raw',X.I32); JS(J,'name',X.Text); JS(J,'type_name',X.Text) end
      else begin
        JI(J,'scope_raw',X.U8);
        case Kind of
          mkField: begin JI(J,'offset',X.I32); JI(J,'case_raw',X.I32); JS(J,'name',X.Text); JS(J,'type_name',X.Text) end;
          mkProperty: begin JI(J,'index_raw',X.I32); JI(J,'dispid_raw',X.I32); JS(J,'name',X.Text); JS(J,'type_name',X.Text); JS(J,'read',X.Text); JS(J,'write',X.Text); JS(J,'stored',X.Text) end;
          mkMethod: begin JI(J,'kind_raw',X.U8); JS(J,'prototype',X.Text) end;
        end;
      end;
    end;
    X.Done;
  except Result.Free; raise end;
end;
procedure TIdrKB.Load(const FileName,Profile:string;Writer:TNLJsonWriter);
var F:TFileStream; B,Code,Mask:TBytes; R,Idx,X:TCursor; Sections:TSections; A:TJSONArray; J,CJ:TJSONObject;
    I,K,L,N,Last,SectionPos,HeaderEnd,Mid:Integer; Raw,Count,Total:Cardinal; Units:array of UnicodeString;
    ModuleSeen:array of Boolean; Safe:Boolean; Name,UnitName,Ret,Desc:UnicodeString; Row:TIdrRoutine; Tmp:TIdrRoutines; DK,CK:Byte;
  procedure Emit(O:TJSONObject); begin if Writer<>nil then Writer.WriteLine(O.ToJSON) end;
begin
  if Profile='' then Bad('Explicit compiler profile required');
  F:=TFileStream.Create(FileName,fmOpenRead or fmShareDenyWrite);
  try
    if (F.Size<297) or (F.Size>MaxFile) then Bad('Invalid IDR file length');
    SetLength(B,Integer(F.Size)); F.ReadBuffer(B[0],Length(B));
  finally F.Free end;
  R.Init(B,0,Length(B));
  if ByteText(R.Bytes(24))<>'IDR Knowledge Base File' then Bad('Only IDR v2 supported');
  if R.U8<>0 then Bad('MSIL KB is unsupported');
  Raw:=R.U32; Count:=R.U32; Desc:=ByteText(R.Bytes(256));
  if R.U32<>2 then Bad('Only IDR v2 supported');
  HeaderEnd:=R.Pos; Idx.Init(B,Length(B)-4,Length(B)); Total:=Idx.U32;
  if (Total<Cardinal(HeaderEnd)) or (Total>Cardinal(Length(B)-4)) then Bad('Section offset out of range');
  SectionPos:=Integer(Total); Idx.Init(B,SectionPos,Length(B)-4); Last:=HeaderEnd; Total:=0;
  for K:=0 to 5 do begin
    N:=Idx.U32; Idx.U32;
    if (N<0) or (N>MaxRows) or (N>(Idx.Limit-Idx.Pos) div 16) then Bad('Index count out of range');
    Inc(Total,Cardinal(N)); if Total>MaxRows then Bad('Total row budget');
    SetLength(Sections[K],N);
    for I:=0 to N-1 do begin
      with Sections[K][I] do begin
        Offset:=Idx.U32; Size:=Idx.U32; Idx.I32; Idx.I32;
        // The v2 archives are in physical data order; refuse overlapping or unsorted ranges.
        if (Offset<Last) or (Offset>=SectionPos) or (Size<=0) or (Size>SectionPos-Offset) then Bad('Invalid record range');
        Last:=Offset+Size;
      end;
    end;
  end;
  Idx.Done;
  J:=TJSONObject.Create;
  try JS(J,'record','header'); JI(J,'schema',1); JS(J,'origin','IDR-KB-v2'); JS(J,'profile',UnicodeString(Profile)); JI(J,'compiler_id_raw',Raw); JS(J,'description',Desc); JI(J,'crc_raw',Count); JI(J,'pointer_size',4); JS(J,'text_encoding','latin1-byte-mapping'); JB(J,'semantic_validated',False); Emit(J) finally J.Free end;
  SetLength(Units,65536); SetLength(ModuleSeen,65536); SetLength(Tmp,Length(Sections[5]));
  for K:=0 to 5 do for I:=0 to High(Sections[K]) do begin
    X.Init(B,Sections[K][I].Offset,Sections[K][I].Offset+Sections[K][I].Size);
    J:=TJSONObject.Create;
    try
      JS(J,'record',UnicodeString(Kinds[K])); JI(J,'id',I); JI(J,'offset',X.Pos); JI(J,'size',Sections[K][I].Size);
      if K=2 then JI(J,'size_raw',X.U32);
      Mid:=X.U16; Name:=X.Text; JI(J,'module_id',Mid); JS(J,'name',Name);
      if K=0 then begin
        if ModuleSeen[Mid] then Bad('Duplicate module ID'); ModuleSeen[Mid]:=True; Units[Mid]:=Name;
        JS(J,'filename',X.Text); N:=X.U16; A:=TJSONArray.Create; J.AddPair('uses_ids',A);
        for L:=1 to N do A.AddElement(TJSONNumber.Create(X.U16));
        A:=TJSONArray.Create; J.AddPair('uses_names',A); for L:=1 to N do A.AddElement(TJSONText.Create(X.Text));
      end else begin
        UnitName:=Units[Mid]; JS(J,'unit',UnitName);
        case K of
          1: begin JI(J,'kind_raw',X.U8); JS(J,'type_name',X.Text); JS(J,'value',X.Text); Dump(X,J,Code,Mask,Safe) end;
          2: begin JI(J,'kind_raw',X.U8); JI(J,'vmt_count',X.U16); JS(J,'declaration',X.Text); Dump(X,J,Code,Mask,Safe); J.AddPair('fields',Members(X,mkField)); J.AddPair('properties',Members(X,mkProperty)); J.AddPair('methods',Members(X,mkMethod)) end;
          3: begin JI(J,'kind_raw',X.U8); JS(J,'type_name',X.Text); JS(J,'absolute_name',X.Text) end;
          4: begin JS(J,'type_name',X.Text); if X.Pos<X.Limit then JS(J,'context',X.Text) else JS(J,'context','') end;
          5: begin
            JI(J,'embedded',X.U8); DK:=X.U8; JI(J,'dump_kind_raw',DK); JI(J,'method_kind_raw',X.U8); CK:=X.U8; JI(J,'call_kind_raw',CK); JI(J,'vproc_raw',X.I32); Ret:=X.Text; JS(J,'return_type',Ret);
            Dump(X,J,Code,Mask,Safe); J.AddPair('args',Members(X,mkArg));
            if X.Pos<X.Limit then JS(J,'locals_raw_hex',Hex(X.Bytes(X.Limit-X.Pos)));
            Row.Id:=I; Row.Name:=Name; Row.UnitName:=UnitName; Row.ReturnType:=Ret; Row.Code:=Code; Row.Mask:=Mask; Row.CallKind:=CK;
            Row.SignatureUsable:=Safe and (DK=Ord('C')) and (Name<>'') and (UnitName<>''); JB(J,'candidate_eligible',Row.SignatureUsable); Tmp[I]:=Row;
          end;
        end;
      end;
      X.Done; Emit(J);
    finally J.Free end;
  end;
  J:=TJSONObject.Create;
  try JS(J,'record','end'); CJ:=TJSONObject.Create; J.AddPair('counts',CJ); for K:=0 to 5 do JI(CJ,UnicodeString(Kinds[K]),Length(Sections[K])); JB(J,'semantic_validated',False); Emit(J) finally J.Free end;
  // Transactional in-memory publication; prior index remains intact on parsing failure.
  FRoutines:=Tmp; FProfile:=Profile;
end;
function TIdrKB.FindCandidates(const Code:TBytes;const Profile:string):TIdrRoutines;
var I,J,N:Integer; R:TIdrRoutine; Match:Boolean;
begin
  Result:=nil; if (Profile<>FProfile) or (Length(Code)<24) then Exit;
  N:=0; for I:=0 to High(FRoutines) do begin
    R:=FRoutines[I]; if not R.SignatureUsable or (Length(Code)<>Length(R.Code)) then Continue;
    Match:=True;
    for J:=0 to High(Code) do if (R.Mask[J]=0) and (R.Code[J]<>Code[J]) then begin Match:=False; Break end;
    if Match then begin SetLength(Result,N+1); Result[N]:=R; Inc(N) end;
  end;
  // All matching routines are returned, never automatically assigned.
end;
end.
