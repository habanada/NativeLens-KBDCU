unit NL.Dcu.Export;
{$B-}
interface
uses SysUtils, Classes, NL.KB.Json, {$IFDEF FPC}Generics.Collections{$ELSE}System.Generics.Collections{$ENDIF}, DCU32, DCURecs, DCU_In, FixUp;
procedure ExportUnit(U: TUnit; W: TNLJsonWriter; Magic, FileSize: Cardinal; Experimental: Boolean);
implementation
const MaxRecords = 500000; MaxCode = 1024*1024; MaxTotalCode = 64*1024*1024;
function N(P: PName): string;
begin if P = nil then Result := '' else Result := string(P^.GetStr) end;
procedure S(J: TJSONObject; const K,V: string); begin J.AddPair(K,V) end;
procedure I(J: TJSONObject; const K: string; V: Int64); begin J.AddPair(K,TJSONNumber.Create(V)) end;
procedure B(J: TJSONObject; const K: string; V: Boolean); begin J.AddPair(K,TJSONBool.Create(V)) end;
procedure Emit(W: TNLJsonWriter; J: TJSONObject); begin W.WriteLine(J.ToJSON) end;
function HexBytes(P: PByte; Count: Cardinal): string;
const D: string = '0123456789ABCDEF';
var K: Cardinal; V: Byte;
begin
  Result := ''; if Count = 0 then Exit;
  SetLength(Result, Integer(Count)*2);
  for K := 0 to Count-1 do begin V := P^; Inc(P); Result[2*K+1] := D[(V shr 4)+1]; Result[2*K+2] := D[(V and 15)+1] end;
end;
function Decl(U: TUnit; R: TDCURec): TJSONObject;
begin
  Result := TJSONObject.Create;
  try
    S(Result,'name',N(R.Name)); S(Result,'class',R.ClassName); I(Result,'tag',R.GetTag);
    if R is TNameDecl then I(Result,'decl_id',TNameDecl(R).hDecl);
    if R is TCopyDecl then begin
      I(Result,'copy_base_decl_id_raw',TCopyDecl(R).hBase);
      B(Result,'copy_alias_only',TCopyDecl(R).NLAliasOnly);
    end;
    if R is TLocalDecl then with TLocalDecl(R) do begin
      I(Result,'type_id',hDT); S(Result,'type_name',N(U.TypeName[hDT]));
      I(Result,'raw_index',Ndx); I(Result,'raw_index_b',NDXB); I(Result,'flags',LocFlags); I(Result,'flags_x',LocFlagsX);
    end;
    if R is TMethodDecl then I(Result,'import_id',TMethodDecl(R).hImport);
    if R is TPropDecl then with TPropDecl(R) do begin
      I(Result,'type_id',hDT); S(Result,'type_name',N(U.TypeName[hDT])); I(Result,'read_id',hRead); I(Result,'write_id',hWrite); I(Result,'stored_id',hStored); I(Result,'flags',LocFlags); I(Result,'flags_x',LocFlagsX);
    end;
    if R is TVarDecl then with TVarDecl(R) do begin I(Result,'type_id',hDT); S(Result,'type_name',N(U.TypeName[hDT])) end;
    if R is TTypeDecl then I(Result,'type_id',TTypeDecl(R).hDef);
    if R is TExportDecl then with TExportDecl(R) do begin
      I(Result,'export_symbol_id_raw',hSym);
      I(Result,'export_index_raw',Index);
      B(Result,'export_extra_present',NLExportExtraPresent);
      if NLExportExtraPresent then I(Result,'export_extra_raw',0);
    end;
  except Result.Free; raise end;
end;
function DeclList(U: TUnit; R: TDCURec): TJSONArray;
var C: Integer;
begin
  Result := TJSONArray.Create; C := 0;
  try
    while R <> nil do begin Inc(C); if C > MaxRecords then raise Exception.Create('Declaration list budget exceeded'); Result.AddElement(Decl(U,R)); R := R.Next end;
  except Result.Free; raise end;
end;
procedure ExportUnit(U: TUnit; W: TNLJsonWriter; Magic, FileSize: Cardinal; Experimental: Boolean);
var J,FJ: TJSONObject; A: TJSONArray; K,L,C,FC,Width,Kind,NR,NT,ND: Integer; R: TDCURec; T: TBaseDef; P: TProcDecl;
    Q: Pointer; F: PFixupRec; Sz, Ofs, Total: Cardinal; Seen: TDictionary<TDCURec,Byte>; StopOK: Boolean; Imp: PUnitImpRec;
begin
  if (U.AddrCount > MaxRecords) or (U.TypeCount > MaxRecords) then raise Exception.Create('Record budget exceeded');
  NR := 0; NT := 0; ND := 0; Total := 0;
  StopOK := U.NLStopTag in [drStop,drStop_a];
  J := TJSONObject.Create;
  try
    S(J,'record','header'); S(J,'parser_revision','ModernFix13LineMap'); I(J,'schema',1); S(J,'origin','DCU32INT-object-model'); S(J,'unit',string(U.UnitName)); S(J,'file',ExtractFileName(U.FileName));
    S(J,'magic',IntToHex(Magic,8)); I(J,'size',FileSize); S(J,'compiler',U.VersionStr); I(J,'compiler_id',U.Ver); I(J,'pointer_size',U.PtrSize);
    B(J,'experimental',Experimental); B(J,'index_probe_enabled',U.NLIndexProbe); I(J,'index_reservations',U.NLIndexReservations); B(J,'semantic_validated',False); I(J,'stop_tag',U.NLStopTag); I(J,'parsed_offset',U.NLParsedOffset); B(J,'known_stop_tag',StopOK);
    B(J,'const10_probe_enabled',GetEnvironmentVariable('NL_DCU_CONST10_PROBE')='1');
    B(J,'alias_probe_enabled',GetEnvironmentVariable('NL_DCU_ALIAS_PROBE')='1');
    if U.NLCodeLinesQuarantined then S(J,'debug_line_table_status','quarantined')
    else if U.NLCodeLinesSeen then S(J,'debug_line_table_status','decoded')
    else S(J,'debug_line_table_status','absent');
    I(J,'debug_line_table_entry_count',U.NLCodeLineRawCount);
    I(J,'debug_line_table_first_bad_index',U.NLCodeLineFirstBad);
    I(J,'debug_line_table_raw_offset',U.NLCodeLineRawOffset);
    I(J,'debug_line_table_raw_size',U.NLCodeLineRawSize);
    I(J,'debug_line_table_raw_end',U.NLCodeLineRawEnd);
    // Include raw bytes only for quarantined tables within a bounded JSON size.
    B(J,'debug_line_table_raw_included',U.NLCodeLinesQuarantined and (U.NLCodeLineRawSize<=1024*1024));
    if U.NLCodeLinesQuarantined and (U.NLCodeLineRawSize<=1024*1024) then begin
      if (U.NLCodeLineRawOffset>FileSize) or
         (U.NLCodeLineRawSize>FileSize-U.NLCodeLineRawOffset) then
        raise Exception.Create('Invalid raw line-map span');
      Q := U.MemPtr;
      Q := Pointer(NativeUInt(Q)+U.NLCodeLineRawOffset);
      S(J,'debug_line_table_raw_hex',HexBytes(PByte(Q),U.NLCodeLineRawSize));
    end;
    Emit(W,J);
  finally J.Free end;
  J := TJSONObject.Create;
  try
    S(J,'record','dependencies'); A := TJSONArray.Create; J.AddPair('units',A);
    for K := 0 to U.NLImportCount-1 do begin
      Imp := U.UnitImpRec[K]; if Imp=nil then Continue;
      FJ := TJSONObject.Create; A.AddElement(FJ);
      I(FJ,'id',K); S(FJ,'name',N(Imp^.Name)); B(FJ,'implementation',ufImpl in Imp^.Flags); B(FJ,'dll',ufDLL in Imp^.Flags);
    end;
    Emit(W,J);
  finally J.Free end;
  for K := 1 to U.TypeCount do begin
    T := U.GetTypeDef(K); if T = nil then Continue;
    J := Decl(U,T);
    try
      S(J,'record','type'); I(J,'id',K); I(J,'import_unit_id',T.hUnit); I(J,'decl_id_raw',T.hDecl);
      if T is TTypeDef then begin I(J,'size_raw',TTypeDef(T).Sz); I(J,'rtti_size_raw',TTypeDef(T).RTTISz) end;
      if T is TTemplateCall then begin
        I(J,'template_base_type_id_raw',TTemplateCall(T).hDT);
        I(J,'template_full_type_id_raw',TTemplateCall(T).hDTFull);
        A := TJSONArray.Create; J.AddPair('template_arg_type_ids_raw',A);
        for L := 0 to TTemplateCall(T).Cnt-1 do
          A.AddElement(TJSONNumber.Create(TTemplateCall(T).Args^[L]));
        if Experimental then begin
          A := TJSONArray.Create; J.AddPair('template_arg_extension_counts_raw',A);
          for L := 0 to High(TTemplateCall(T).NLArgExtensionCounts) do
            A.AddElement(TJSONNumber.Create(TTemplateCall(T).NLArgExtensionCounts[L]));
          A := TJSONArray.Create; J.AddPair('template_arg_extensions_raw',A);
          for L := 0 to High(TTemplateCall(T).NLArgExtensionCounts) do begin
            FJ := TJSONObject.Create; A.AddElement(FJ);
            I(FJ,'discriminator',TTemplateCall(T).NLArgExtensionCounts[L]);
            if TTemplateCall(T).NLArgExtensionCounts[L]=1 then
              I(FJ,'reference',TTemplateCall(T).NLArgRefs[L]);
            if TTemplateCall(T).NLArgExtensionCounts[L]=6 then begin
              S(FJ,'type_name',string(TTemplateCall(T).NLArgTypeNames[L]));
              S(FJ,'unit_name',string(TTemplateCall(T).NLArgUnitNames[L]));
            end;
          end;
        end;
      end;
      if (T is TClassDef) and Experimental then begin
        A := TJSONArray.Create; J.AddPair('interface_extension_names_raw',A);
        for L := 0 to High(TClassDef(T).NLInterfaceNames) do
          A.AddElement(TJSONText.Create(string(TClassDef(T).NLInterfaceNames[L])));
      end;
      if T is TRecBaseDef then begin I(J,'parent_type_id',TRecBaseDef(T).GetParentType); J.AddPair('members',DeclList(U,TRecBaseDef(T).Fields)) end;
      Emit(W,J); Inc(NT);
    finally J.Free end;
  end;
  Seen := TDictionary<TDCURec,Byte>.Create;
  try
    for K := 1 to U.AddrCount do begin
      R := U.GetAddrDef(K); if R = nil then Continue;
      if Seen.ContainsKey(R) then Continue; Seen.Add(R,0);
      J := Decl(U,R);
      try
        I(J,'id',K);
        if R is TProcDecl then begin
          P := TProcDecl(R); S(J,'record','routine'); I(J,'return_type_id',P.hDTRes); S(J,'return_type',N(U.TypeName[P.hDTRes])); I(J,'class_type_id',P.hClass);
          I(J,'call_kind_raw',Ord(P.CallKind)); I(J,'method_kind_raw',Ord(P.MethodKind)); I(J,'vproc_raw',P.VProc); B(J,'just_data',P.JustData); B(J,'fixup_table_present',U.HasFixups);
          J.AddPair('args',DeclList(U,P.Args)); J.AddPair('locals',DeclList(U,P.Locals));
          I(J,'code_offset_raw',P.Ofs); I(J,'code_size_raw',P.Sz);
          A := TJSONArray.Create; J.AddPair('fixups',A);
          // Only complete in-bounds code ranges; no truncation or inferred bytes.
          if (not P.JustData) and (P.Sz>0) and (P.Sz<=MaxCode) and (P.Ofs<U.NLDataSize) and (P.Sz<=U.NLDataSize-P.Ofs) and (Total<=MaxTotalCode-P.Sz) then begin
            Sz := P.Sz; Q := U.GetBlockMem(P.Ofs,P.Sz,Sz);
            if (Q<>nil) and (Sz=P.Sz) then begin
              S(J,'code_hex',HexBytes(PByte(Q),Sz)); Inc(Total,Sz);
              if U.HasFixups then begin
                FC := U.GetFixupsFor(Q,Sz,F);
                if (FC<0) or (FC>MaxRecords) then raise Exception.Create('Fixup count budget exceeded');
                for L := 0 to FC-1 do begin
                  Ofs := Cardinal(F^.OfsF) and FixOfsMask;
                  if Ofs>=P.Ofs+Sz then Break;
                  if Ofs<P.Ofs then raise Exception.Create('Invalid fixup ordering');
                  Kind := Cardinal(F^.OfsF) shr FixOfsShift; Width := -1;
                  if Kind<=fxMax then Width := fxSize[Kind];
                  FJ := TJSONObject.Create; A.AddElement(FJ);
                  I(FJ,'offset',Ofs-P.Ofs); I(FJ,'kind_raw',Kind); I(FJ,'width_hint',Width); I(FJ,'target_id',F^.Ndx);
                  if (F^.Ndx>0) and (F^.Ndx<=U.AddrCount) then S(FJ,'target_name',N(U.AddrName[F^.Ndx]));
                  Inc(F);
                end;
              end;
            end;
          end;
          Inc(NR);
        end else begin S(J,'record','declaration'); Inc(ND); end;
        Emit(W,J);
      finally J.Free end;
    end;
  finally Seen.Free end;
  J := TJSONObject.Create;
  try S(J,'record','end'); I(J,'routines',NR); I(J,'types',NT); I(J,'declarations',ND); I(J,'code_bytes',Total); B(J,'semantic_validated',False); Emit(W,J); finally J.Free end;
end;
end.
