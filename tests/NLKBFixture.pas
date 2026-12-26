unit NLKBFixture;
interface
type
  TMode = (mdFirst, mdSecond, mdThird);
  TSampleRec = record
    A: Integer;
    B: Int64;
  end;
  TBase = class
  private
    FCount: Integer;
  public
    function Compute(X: Integer): Integer; virtual;
    property Count: Integer read FCount write FCount;
  end;
  TChild = class(TBase)
  private
    FName: UnicodeString;
  public
    function Compute(X: Integer): Integer; override;
    property Name: UnicodeString read FName write FName;
  end;
function Combine(const A: TSampleRec; X: Integer; var Y: Int64): Int64; cdecl;
function Pick(X: Integer): Integer; overload;
function Pick(X: Int64): Int64; overload;
implementation
function TBase.Compute(X: Integer): Integer;
begin Result := X + FCount end;
function TChild.Compute(X: Integer): Integer;
begin Result := inherited Compute(X) + Length(FName) end;
function Combine(const A: TSampleRec; X: Integer; var Y: Int64): Int64;
begin Inc(Y, A.B); Result := A.A + X + Y end;
function Pick(X: Integer): Integer;
begin Result := X*3 + 17 end;
function Pick(X: Int64): Int64;
begin Result := X*7 + 31 end;
end.
