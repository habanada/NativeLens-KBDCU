unit NL.KB.Json;
// NativeLens portable JSONL writer; no third-party JSON library required.
{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}
interface
uses SysUtils, Classes;
type
  TJSONValue = class
    function ToJSON: UnicodeString; virtual; abstract;
  end;
  TJSONText = class(TJSONValue)
  private FValue: UnicodeString;
  public constructor Create(const V: UnicodeString); function ToJSON: UnicodeString; override;
  end;
  TJSONNumber = class(TJSONValue)
  private FValue: Int64;
  public constructor Create(V: Int64); function ToJSON: UnicodeString; override;
  end;
  TJSONBool = class(TJSONValue)
  private FValue: Boolean;
  public constructor Create(V: Boolean); function ToJSON: UnicodeString; override;
  end;
  TJSONArray = class(TJSONValue)
  private FItems: TList;
  public constructor Create; destructor Destroy; override;
    procedure AddElement(V: TJSONValue); function ToJSON: UnicodeString; override;
  end;
  TJSONObject = class(TJSONValue)
  private FNames: array of UnicodeString; FItems: TList;
  public constructor Create; destructor Destroy; override;
    procedure AddPair(const K,V: UnicodeString); overload;
    procedure AddPair(const K: UnicodeString; V: TJSONValue); overload;
    function ToJSON: UnicodeString; override;
  end;
  TNLJsonWriter = class
  private F: TFileStream;
  public constructor Create(const Path: string); destructor Destroy; override;
    procedure WriteLine(const Line: UnicodeString);
  end;
function JSONQuote(const S: UnicodeString): UnicodeString;
procedure JS(J:TJSONObject;const K,V:UnicodeString);
procedure JI(J:TJSONObject;const K:UnicodeString;V:Int64);
procedure JB(J:TJSONObject;const K:UnicodeString;V:Boolean);
implementation
function JSONQuote(const S: UnicodeString): UnicodeString;
var I,P,N: Integer; C: Word; H: string;
begin
  if Length(S)>(MaxInt-2) div 6 then raise EConvertError.Create('JSON text budget');
  SetLength(Result,Length(S)*6+2); P:=1; Result[P]:='"'; Inc(P);
  for I:=1 to Length(S) do begin
    C:=Ord(S[I]);
    if (C=34) or (C=92) then begin Result[P]:='\'; Inc(P); Result[P]:=WideChar(C); Inc(P) end
    else if (C<32) or (C>126) then begin
      Result[P]:='\'; Result[P+1]:='u'; H:=IntToHex(C,4);
      for N:=1 to 4 do Result[P+1+N]:=WideChar(H[N]); Inc(P,6)
    end else begin Result[P]:=WideChar(C); Inc(P) end;
  end;
  Result[P]:='"'; SetLength(Result,P);
end;
constructor TJSONText.Create(const V: UnicodeString); begin inherited Create; FValue:=V end;
function TJSONText.ToJSON:UnicodeString; begin Result:=JSONQuote(FValue) end;
constructor TJSONNumber.Create(V:Int64); begin inherited Create; FValue:=V end;
function TJSONNumber.ToJSON:UnicodeString; begin Result:=UnicodeString(IntToStr(FValue)) end;
constructor TJSONBool.Create(V:Boolean); begin inherited Create; FValue:=V end;
function TJSONBool.ToJSON:UnicodeString; begin if FValue then Result:='true' else Result:='false' end;
constructor TJSONArray.Create; begin inherited Create; FItems:=TList.Create end;
destructor TJSONArray.Destroy; var I:Integer; begin if FItems<>nil then for I:=0 to FItems.Count-1 do TObject(FItems[I]).Free; FItems.Free; inherited end;
procedure TJSONArray.AddElement(V:TJSONValue); begin try FItems.Add(V) except V.Free; raise end end;
function TJSONArray.ToJSON:UnicodeString;
var I,P,N:Integer; Parts:array of UnicodeString;
begin
  SetLength(Parts,FItems.Count); N:=2;
  for I:=0 to FItems.Count-1 do begin Parts[I]:=TJSONValue(FItems[I]).ToJSON; if Length(Parts[I])>MaxInt-N-1 then raise EConvertError.Create('JSON array budget'); Inc(N,Length(Parts[I])+1) end;
  SetLength(Result,N); P:=1; Result[P]:='['; Inc(P);
  for I:=0 to High(Parts) do begin if I<>0 then begin Result[P]:=','; Inc(P) end; if Length(Parts[I])>0 then Move(Parts[I][1],Result[P],Length(Parts[I])*SizeOf(WideChar)); Inc(P,Length(Parts[I])) end;
  Result[P]:=']'; SetLength(Result,P);
end;
constructor TJSONObject.Create; begin inherited Create; FItems:=TList.Create end;
destructor TJSONObject.Destroy; var I:Integer; begin if FItems<>nil then for I:=0 to FItems.Count-1 do TObject(FItems[I]).Free; FItems.Free; inherited end;
procedure TJSONObject.AddPair(const K,V:UnicodeString); begin AddPair(K,TJSONText.Create(V)) end;
procedure TJSONObject.AddPair(const K:UnicodeString;V:TJSONValue);
var I:Integer;
begin
  try
    for I:=0 to High(FNames) do if FNames[I]=K then raise EConvertError.Create('Duplicate JSON key');
    SetLength(FNames,FItems.Count+1); FNames[High(FNames)]:=K; FItems.Add(V);
  except V.Free; raise end;
end;
function TJSONObject.ToJSON:UnicodeString;
var I:Integer;
begin
  Result:='{';
  for I:=0 to FItems.Count-1 do begin if I<>0 then Result:=Result+','; Result:=Result+JSONQuote(FNames[I])+':'+TJSONValue(FItems[I]).ToJSON end;
  Result:=Result+'}';
end;
constructor TNLJsonWriter.Create(const Path:string); begin inherited Create; F:=TFileStream.Create(Path,fmCreate or fmShareExclusive) end;
destructor TNLJsonWriter.Destroy; begin F.Free; inherited end;
procedure TNLJsonWriter.WriteLine(const Line:UnicodeString);
var U:UTF8String;
begin U:=UTF8Encode(Line+#10); if Length(U)>0 then F.WriteBuffer(U[1],Length(U)) end;
procedure JS(J:TJSONObject;const K,V:UnicodeString); begin J.AddPair(K,V) end;
procedure JI(J:TJSONObject;const K:UnicodeString;V:Int64); begin J.AddPair(K,TJSONNumber.Create(V)) end;
procedure JB(J:TJSONObject;const K:UnicodeString;V:Boolean); begin J.AddPair(K,TJSONBool.Create(V)) end;
end.
