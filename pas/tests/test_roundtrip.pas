program test_roundtrip;
{ Проверка lossless round-trip FB2: разбор -> TFb2Writer -> повторный разбор.

  Сравнивается канонический вид XML (DOM):
    * имена элементов и атрибутов — по локальному имени, префиксы l:/xlink:
      считаются одним пространством (xlink:*), xml:lang сохраняется как есть;
    * атрибуты отсортированы, xmlns-объявления игнорируются;
    * пробельные текстовые узлы с переводом строки/табуляцией (форматирование
      XML) игнорируются; одиночные пробелы между inline-элементами значимы.

  Дополнительно проверяется идемпотентность (повторная запись уже записанного
  файла даёт тот же канонический XML).

  Использование:
      test_roundtrip [файл.fb2 ...]
  Без аргументов проверяется полигон pas/tests/data/roundtrip_all.fb2. }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, DOM, XMLRead
  {$IFDEF WINDOWS}, Windows{$ENDIF}
  , fb2_structures, fb2_parser, fb2_writer;

var
  Failures: Integer;
  Passes: Integer;

procedure SetupConsole;
begin
  {$IFDEF WINDOWS}
  SetConsoleOutputCP(65001);
  {$ENDIF}
end;

{ ===================== Канонический вид XML ===================== }

function LocalNameOf(const AName: UnicodeString): UnicodeString;
var
  P: Integer;
begin
  Result := AName;
  P := LastDelimiter('}', AName);
  if P > 0 then
  begin
    Result := Copy(AName, P + 1, Length(AName) - P);
    Exit;
  end;
  P := LastDelimiter(':', AName);
  if P > 0 then
    Result := Copy(AName, P + 1, Length(AName) - P);
end;

function EscapeCanon(const S: UnicodeString): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    case S[I] of
      '\': Result := Result + '\\';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9: Result := Result + '\t';
    else
      Result := Result + S[I];
    end;
end;

{ Пробельный текстовый узел с переводом строки/табуляцией — форматирование XML. }
function IsFormattingWhitespace(const S: UnicodeString): Boolean;
var
  I: Integer;
  HasBreak: Boolean;
begin
  Result := False;
  if S = '' then
    Exit;
  HasBreak := False;
  for I := 1 to Length(S) do
    case S[I] of
      ' ': ;
      #10, #13, #9: HasBreak := True;
    else
      Exit(False);
    end;
  Result := HasBreak;
end;

function CanonElement(Elem: TDOMElement; const Indent: UnicodeString): UnicodeString;
var
  Attrs: TDOMNamedNodeMap;
  I, J, N, P: Integer;
  Attr, Child: TDOMNode;
  ElemName, Full, Local, Prefix, Key, Tmp, ChildCanon: UnicodeString;
  AttrLines: array of UnicodeString;
  Children: UnicodeString;
begin
  ElemName := LocalNameOf(Elem.NodeName);
  SetLength(AttrLines, 0);
  N := 0;
  Attrs := Elem.Attributes;
  if Attrs <> nil then
    for I := 0 to Integer(Attrs.Length) - 1 do
    begin
      Attr := Attrs.Item[LongWord(I)];
      if Attr = nil then
        Continue;
      Full := Attr.NodeName;
      if (Full = 'xmlns') or (Pos('xmlns:', Full) = 1) then
        Continue;
      Local := LocalNameOf(Full);
      P := Pos(':', Full);
      if P > 0 then
        Prefix := Copy(Full, 1, P - 1)
      else
        Prefix := '';
      if (Prefix = 'l') or (Prefix = 'xlink') then
        Key := 'xlink:' + Local
      else if Prefix = 'xml' then
        Key := 'xml:' + Local
      else if Prefix <> '' then
        Key := Prefix + ':' + Local
      else
        Key := Local;
      Tmp := Key + '="' + EscapeCanon(Attr.NodeValue) + '"';

      SetLength(AttrLines, N + 1);
      J := N;
      while (J > 0) and (AttrLines[J - 1] > Tmp) do
      begin
        AttrLines[J] := AttrLines[J - 1];
        Dec(J);
      end;
      AttrLines[J] := Tmp;
      Inc(N);
    end;

  Result := Indent + '<' + ElemName;
  for I := 0 to N - 1 do
    Result := Result + ' ' + AttrLines[I];

  Children := '';
  Child := Elem.FirstChild;
  while Child <> nil do
  begin
    if Child.NodeType = ELEMENT_NODE then
    begin
      ChildCanon := CanonElement(TDOMElement(Child), Indent + '  ');
      Children := Children + ChildCanon;
    end
    else if Child.NodeType = TEXT_NODE then
    begin
      if not IsFormattingWhitespace(Child.NodeValue) then
        Children := Children + Indent + '  #text[' +
          EscapeCanon(Child.NodeValue) + ']' + #10;
    end;
    Child := Child.NextSibling;
  end;

  if Children = '' then
    Result := Result + '/>' + #10
  else
    Result := Result + '>' + #10 + Children + Indent + '</' + ElemName +
      '>' + #10;
end;

function CanonFile(const AFileName: UnicodeString): UnicodeString;
var
  Doc: TXMLDocument;
  FS: TFileStream;
  Parser: TDOMParser;
  Src: TXMLInputSource;
begin
  FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Parser := TDOMParser.Create;
    Src := TXMLInputSource.Create(FS);
    try
      { Пробельные узлы нужны, чтобы сравнение видело значимые пробелы
        между inline-элементами. }
      Parser.Options.PreserveWhitespace := True;
      Parser.Parse(Src, Doc);
    finally
      Src.Free;
      Parser.Free;
    end;
  finally
    FS.Free;
  end;
  try
    Result := CanonElement(Doc.DocumentElement, '');
  finally
    Doc.Free;
  end;
end;

{ ===================== Round-trip ===================== }

procedure WriteBook(const Src, Dst: UnicodeString);
var
  P: TFb2Parser;
  W: TFb2Writer;
  Book: TFictionBook;
begin
  P := TFb2Parser.Create;
  W := TFb2Writer.Create;
  Book := TFictionBook.Create;
  try
    P.LoadFile(Src);
    Book.Stylesheets.Free;
    Book.Stylesheets := P.ParseStylesheets;
    Book.Description := P.Parse;
    Book.Bodies.Free;
    Book.Bodies := P.ParseBodies;
    Book.Binaries.Free;
    Book.Binaries := P.ParseBinaries;
    W.Write(Book, Dst);
  finally
    Book.Free;
    W.Free;
    P.Free;
  end;
end;

function LineCount(const S: UnicodeString): Integer;
var
  I: Integer;
begin
  Result := 0;
  if S = '' then
    Exit;
  Result := 1;
  for I := 1 to Length(S) do
    if S[I] = #10 then
      Inc(Result);
end;

function LineAt(const S: UnicodeString; LineNo: Integer): UnicodeString;
var
  I, L, Start: Integer;
begin
  Result := '';
  if LineNo < 1 then
    Exit;
  Start := 1;
  L := 1;
  for I := 1 to Length(S) do
    if S[I] = #10 then
    begin
      if L = LineNo then
      begin
        Result := Copy(S, Start, I - Start);
        Exit;
      end;
      Inc(L);
      Start := I + 1;
    end;
  if L = LineNo then
    Result := Copy(S, Start, MaxInt);
end;

function FirstDiff(const A, B: UnicodeString): UnicodeString;
var
  LA, LB, N, Total: Integer;
const
  ShowLines = 3;
begin
  Result := '';
  LA := LineCount(A);
  LB := LineCount(B);
  Total := LA;
  if LB < Total then
    Total := LB;
  N := 0;
  while (N < Total) and (LineAt(A, N + 1) = LineAt(B, N + 1)) do
    Inc(N);
  if (N = Total) and (LA = LB) then
    Exit;
  if N = Total then
  begin
    if LA > LB then
      Result := 'лишние строки в оригинале с ' + IntToStr(LB + 1) +
        ' (всего ' + IntToStr(LA) + ' против ' + IntToStr(LB) + ')'
    else
      Result := 'лишние строки в записи с ' + IntToStr(LA + 1) +
        ' (всего ' + IntToStr(LB) + ' против ' + IntToStr(LA) + ')';
    N := Total;
  end
  else
    Result := 'первое различие — строка ' + IntToStr(N + 1);
  Result := Result + #10;
  for N := (N - ShowLines + 1) to (N + ShowLines) do
    if (N >= 1) and (N <= Total) then
    begin
      if N > 1 then
        Result := Result + '  O: ' + LineAt(A, N) + #10
      else
        Result := Result + '  O: ' + LineAt(A, N) + #10;
      if LineAt(A, N) <> LineAt(B, N) then
        Result := Result + '  W: ' + LineAt(B, N) + '   <<<' + #10
      else
        Result := Result + '  W: ' + LineAt(B, N) + #10;
    end;
end;

procedure WriteUtf8File(const AFileName: UnicodeString;
  const AText: UnicodeString);
var
  Data: RawByteString;
  FS: TFileStream;
begin
  Data := UTF8Encode(AText);
  FS := TFileStream.Create(AFileName, fmCreate);
  try
    if Data <> '' then
      FS.WriteBuffer(Data[1], Length(Data));
  finally
    FS.Free;
  end;
end;

procedure Report(const AName: UnicodeString; Ok: Boolean;
  const ADetail: UnicodeString);
begin
  if Ok then
  begin
    Inc(Passes);
    WriteLn('OK   ', AName);
  end
  else
  begin
    Inc(Failures);
    WriteLn('FAIL ', AName);
    if ADetail <> '' then
      WriteLn(ADetail);
  end;
end;

procedure CheckFile(const AFileName: UnicodeString; AIndex: Integer);
var
  CanonOrig, CanonOut, CanonOut2, Detail: UnicodeString;
  Out1, Out2, DumpPath: UnicodeString;
begin
  WriteLn('--- ', AFileName);
  Out1 := UnicodeString(GetTempDir) + 'fb2_roundtrip_' +
    IntToStr(AIndex) + '_1.fb2';
  Out2 := UnicodeString(GetTempDir) + 'fb2_roundtrip_' +
    IntToStr(AIndex) + '_2.fb2';

  try
    CanonOrig := CanonFile(AFileName);
    WriteBook(AFileName, Out1);
    CanonOut := CanonFile(Out1);
  except
    on E: Exception do
    begin
      Report(AFileName, False, 'исключение: ' + UnicodeString(E.Message));
      Exit;
    end;
  end;

  Detail := FirstDiff(CanonOrig, CanonOut);
  if Detail <> '' then
  begin
    DumpPath := UnicodeString(GetTempDir) + 'fb2_roundtrip_' +
      IntToStr(AIndex);
    WriteUtf8File(DumpPath + '_orig.txt', CanonOrig);
    WriteUtf8File(DumpPath + '_out.txt', CanonOut);
    Detail := 'канонический XML отличается: ' + #10 + Detail + #10 +
      'дампы: ' + DumpPath + '_orig.txt, ' + DumpPath + '_out.txt';
    Report(AFileName + ' (оригинал vs запись)', False, Detail);
  end
  else
    Report(AFileName + ' (оригинал vs запись)', True, '');

  { Идемпотентность: запись уже записанного файла. }
  try
    WriteBook(Out1, Out2);
    CanonOut2 := CanonFile(Out2);
  except
    on E: Exception do
    begin
      Report(AFileName + ' (идемпотентность)', False,
        'исключение: ' + UnicodeString(E.Message));
      Exit;
    end;
  end;
  Detail := FirstDiff(CanonOut, CanonOut2);
  if Detail = '' then
    Report(AFileName + ' (идемпотентность)', True, '')
  else
    Report(AFileName + ' (идемпотентность)', False,
      'вторая запись отличается: ' + #10 + Detail);

  if FirstDiff(CanonOrig, CanonOut) = '' then
  begin
    SysUtils.DeleteFile(Out1);
    SysUtils.DeleteFile(Out2);
  end;
end;

var
  I: Integer;
  FileName: UnicodeString;
begin
  SetupConsole;
  Failures := 0;
  Passes := 0;
  if ParamCount = 0 then
    CheckFile('pas/tests/data/roundtrip_all.fb2', 0)
  else
    for I := 1 to ParamCount do
    begin
      FileName := ParamStr(I);
      CheckFile(FileName, I);
    end;

  WriteLn;
  WriteLn('Итого: OK ', Passes, ', FAIL ', Failures);
  if Failures = 0 then
    Halt(0)
  else
    Halt(1);
end.

