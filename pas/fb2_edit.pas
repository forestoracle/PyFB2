unit fb2_edit;
{ Редактируемый документ FB2: владение книгой, команды правки, undo/redo,
  автообёртка секций по XSD и проверка книги (без LCL).

  * TFb2Document владеет TFictionBook, хранит FileName, Modified и стеки
    undo/redo. Каждая правка — транзакция BeginEdit / Commit (или готовые
    методы SetParagraphText и т. п.); снимок для undo — клон книги
    (fb2_clone; UnicodeString-поля делят буферы до изменения).
  * Undo/Redo — по серийным номерам состояний: Modified = текущий серийный
    номер <> номер сохранённого состояния.
  * AMergeKey у Commit объединяет быстрые правки одного блока в один шаг undo.
  * Правка inline-содержимого — через fb2_inline (сохранение разметки).
  * Смешанная секция (контент + подсекции, XSD так нельзя): контент
    переносится в анонимную первую подсекцию — как при записи fb2_writer.
  * ValidateBook — собственные проверки (fcl-xml без XSD-валидатора). }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils,
  fb2_structures, fb2_parser, fb2_writer, fb2_clone, fb2_inline;

type
  TFb2EditChangeEvent = procedure(Sender: TObject) of object;

  { Редактируемый документ FB2. }
  TFb2Document = class
  private
    FBook: TFictionBook;
    FFileName: UnicodeString;
    FModified: Boolean;
    FUndo: TList;              { TFb2EditSnapshot (состояния ДО правок) }
    FRedo: TList;              { TFb2EditSnapshot }
    FTopSerial: Integer;       { серийный номер текущего состояния }
    FSavedSerial: Integer;     { серийный номер сохранённого состояния }
    FPending: TObject;         { TFb2EditSnapshot — снимок до текущей правки }
    FLastMergeKey: UnicodeString;
    FMaxUndo: Integer;
    FOnChange: TFb2EditChangeEvent;
    FOnModifiedChange: TNotifyEvent;
    procedure ClearStack(AList: TList);
    procedure ClearHistory;
    procedure UpdateModified;
    procedure DoChange;
    procedure PushUndo(ASnapshot: TObject);
  public
    constructor Create;
    destructor Destroy; override;

    { --- Файл --------------------------------------------------------- }
    { Прочитать FB2 (исключение — при ошибке чтения/разбора). }
    procedure LoadFromFile(const AFileName: UnicodeString);
    { Принять готовую книгу (владение переходит документу). }
    procedure LoadFromBook(ABook: TFictionBook;
      const AFileName: UnicodeString = '');
    { Записать книгу (по умолчанию — в исходный файл). }
    procedure SaveToFile(const AFileName: UnicodeString = '');
    { Перечитать исходный файл (отменить все правки). }
    procedure Revert;
    { Сериализовать книгу в XML ('' — книга не загружена). }
    function ToXml: UnicodeString;
    { Разобрать XML и заменить книгу (транзакция, отменяется через Undo).
      Ошибка разбора/чтения — исключение, книга не меняется. }
    procedure ApplyXml(const AXml: UnicodeString;
      const AFileName: UnicodeString = '');

    { --- Транзакции и undo/redo --------------------------------------- }
    { Начать правку (снимок текущего состояния). Вложенные BeginEdit
      игнорируются — транзакция одна до Commit/Rollback. }
    procedure BeginEdit;
    { Завершить правку: снимок в undo, сброс redo, Modified, события.
      AMergeKey <> '' и совпадает с ключом прошлой правки — объединить с ней
      (шаг undo остаётся от начала серии). }
    procedure Commit(const AMergeKey: UnicodeString = '');
    { Отменить текущую незавершённую правку (вернуть снимок). }
    procedure Rollback;
    function Undo: Boolean;
    function Redo: Boolean;
    function CanUndo: Boolean;
    function CanRedo: Boolean;
    function InEdit: Boolean;

    { --- Правка текста (готовые транзакции) --------------------------- }
    procedure SetParagraphText(P: TParagraph; const AText: UnicodeString;
      const AMergeKey: UnicodeString = '');
    procedure SetSubtitleText(S: TSubtitle; const AText: UnicodeString;
      const AMergeKey: UnicodeString = '');
    { Заголовок секции: один абзац (Title пересоздаётся при необходимости). }
    procedure SetSectionTitle(Section: TSection; const ATitle: UnicodeString;
      const AMergeKey: UnicodeString = '');
    procedure ApplyInlineStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
      const ATag: UnicodeString; const AStyleName: UnicodeString = '';
      const AHref: UnicodeString = ''; const ALinkType: UnicodeString = '';
      const AXlinkType: UnicodeString = ''; const ALang: UnicodeString = '');
    procedure RemoveInlineStyle(Nodes: TFb2ObjectList; Pos, Len: Integer;
      const ATag: UnicodeString; const AStyleName: UnicodeString = '');
    { Если секция смешанная (контент + подсекции) — обернуть контент в
      анонимную подсекцию (транзакция). True — была обёрнута. }
    function FixMixedSection(Section: TSection): Boolean;

    { --- Свойства ----------------------------------------------------- }
    property Book: TFictionBook read FBook;
    property FileName: UnicodeString read FFileName;
    property Modified: Boolean read FModified;
    property MaxUndo: Integer read FMaxUndo write FMaxUndo;
    property OnChange: TFb2EditChangeEvent read FOnChange write FOnChange;
    property OnModifiedChange: TNotifyEvent read FOnModifiedChange
      write FOnModifiedChange;
  end;

{ --- Вспомогательные функции (без документа) ------------------------- }

{ Секция смешанная: есть и Content, и Sections. }
function SectionIsMixed(Section: TSection): Boolean;
{ Обернуть контент смешанной секции в анонимную первую подсекцию (XSD):
  Content переносится в новую TSection без заголовка, вставляется первой в
  Sections. Возвращает созданную обёртку (nil, если секция не смешанная). }
function WrapSectionContent(Section: TSection): TSection;

{ Проверить книгу: обязательные поля description, уникальность id, ссылки
  на картинки (#id) и сноски (a type="note" href="#id" → id секции),
  смешанные секции. Issues — сообщения (пустой список — всё хорошо).
  False — есть ошибки ('ОШИБКА: ...'); предупреждения — 'предупреждение: ...'. }
function ValidateBook(Book: TFictionBook; Issues: TTextList): Boolean;

implementation

type
  { Снимок книги для undo/redo. }
  TFb2EditSnapshot = class
  public
    Book: TFictionBook;
    Serial: Integer;
    destructor Destroy; override;
  end;

destructor TFb2EditSnapshot.Destroy;
begin
  FreeAndNil(Book);
  inherited Destroy;
end;

{ ===================== Документ ===================== }

constructor TFb2Document.Create;
begin
  inherited Create;
  FUndo := TList.Create;
  FRedo := TList.Create;
  FMaxUndo := 50;
  FTopSerial := 0;
  FSavedSerial := 0;
end;

destructor TFb2Document.Destroy;
begin
  ClearHistory;
  FreeAndNil(FBook);
  FreeAndNil(FUndo);
  FreeAndNil(FRedo);
  inherited Destroy;
end;

procedure TFb2Document.ClearStack(AList: TList);
var
  I: Integer;
begin
  if AList = nil then
    Exit;
  for I := 0 to AList.Count - 1 do
    TObject(AList[I]).Free;
  AList.Clear;
end;

procedure TFb2Document.ClearHistory;
begin
  ClearStack(FUndo);
  ClearStack(FRedo);
  if FPending <> nil then
  begin
    TObject(FPending).Free;
    FPending := nil;
  end;
  FLastMergeKey := '';
end;

procedure TFb2Document.UpdateModified;
var
  NewMod: Boolean;
begin
  NewMod := (FTopSerial <> FSavedSerial);
  if NewMod = FModified then
    Exit;
  FModified := NewMod;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

procedure TFb2Document.DoChange;
begin
  if Assigned(FOnChange) then
    FOnChange(Self);
end;

procedure TFb2Document.PushUndo(ASnapshot: TObject);
begin
  FUndo.Add(ASnapshot);
  while (FMaxUndo > 0) and (FUndo.Count > FMaxUndo) do
  begin
    TObject(FUndo[0]).Free;
    FUndo.Delete(0);
  end;
end;

procedure TFb2Document.LoadFromFile(const AFileName: UnicodeString);
var
  P: TFb2Parser;
  NewBook: TFictionBook;
begin
  P := TFb2Parser.Create;
  try
    P.LoadFile(AFileName);
    NewBook := TFictionBook.Create;
    try
      NewBook.Stylesheets.Free;
      NewBook.Stylesheets := P.ParseStylesheets;
      NewBook.Description := P.Parse;
      NewBook.Bodies.Free;
      NewBook.Bodies := P.ParseBodies;
      NewBook.Binaries.Free;
      NewBook.Binaries := P.ParseBinaries;
    except
      NewBook.Free;
      raise;
    end;
  finally
    P.Free;
  end;
  FreeAndNil(FBook);
  FBook := NewBook;
  FFileName := AFileName;
  ClearHistory;
  FTopSerial := 0;
  FSavedSerial := 0;
  UpdateModified;
  DoChange;
end;

procedure TFb2Document.LoadFromBook(ABook: TFictionBook;
  const AFileName: UnicodeString);
begin
  FreeAndNil(FBook);
  FBook := ABook;
  FFileName := AFileName;
  ClearHistory;
  FTopSerial := 0;
  FSavedSerial := 0;
  UpdateModified;
  DoChange;
end;

procedure TFb2Document.SaveToFile(const AFileName: UnicodeString);
var
  Target: UnicodeString;
  W: TFb2Writer;
begin
  if FBook = nil then
    raise Exception.Create('Нет загруженной книги');
  if AFileName <> '' then
    Target := AFileName
  else
    Target := FFileName;
  if Target = '' then
    raise Exception.Create('Не задан файл для сохранения');
  W := TFb2Writer.Create;
  try
    W.Write(FBook, Target);
  finally
    W.Free;
  end;
  FFileName := Target;
  FSavedSerial := FTopSerial;
  UpdateModified;
  DoChange;
end;

procedure TFb2Document.Revert;
begin
  if FFileName = '' then
    raise Exception.Create('Не задан файл для перечитывания');
  LoadFromFile(FFileName);
end;

function TFb2Document.ToXml: UnicodeString;
var
  W: TFb2Writer;
begin
  Result := '';
  if FBook = nil then
    Exit;
  W := TFb2Writer.Create;
  try
    Result := W.ToXML(FBook);
  finally
    W.Free;
  end;
end;

function ParseBookFromXml(const AXml: UnicodeString): TFictionBook;
var
  P: TFb2Parser;
  Stream: TMemoryStream;
  Raw: RawByteString;
begin
  P := TFb2Parser.Create;
  Stream := TMemoryStream.Create;
  try
    Raw := UTF8Encode(AXml);
    if Raw <> '' then
      Stream.WriteBuffer(Raw[1], Length(Raw));
    Stream.Position := 0;
    P.LoadStream(Stream);
    Result := TFictionBook.Create;
    try
      Result.Stylesheets.Free;
      Result.Stylesheets := P.ParseStylesheets;
      Result.Description := P.Parse;
      Result.Bodies.Free;
      Result.Bodies := P.ParseBodies;
      Result.Binaries.Free;
      Result.Binaries := P.ParseBinaries;
    except
      Result.Free;
      raise;
    end;
  finally
    Stream.Free;
    P.Free;
  end;
end;

procedure TFb2Document.ApplyXml(const AXml: UnicodeString;
  const AFileName: UnicodeString);
var
  NewBook: TFictionBook;
begin
  if FBook = nil then
    raise Exception.Create('Нет загруженной книги');
  NewBook := ParseBookFromXml(AXml);
  try
    BeginEdit;
    FreeAndNil(FBook);
    FBook := NewBook;
    NewBook := nil;
    if AFileName <> '' then
      FFileName := AFileName;
    Commit('');
  finally
    NewBook.Free;
  end;
end;

{ ===================== Транзакции и undo/redo ===================== }

procedure TFb2Document.BeginEdit;
var
  Snap: TFb2EditSnapshot;
begin
  if (FBook = nil) or (FPending <> nil) then
    Exit;
  Snap := TFb2EditSnapshot.Create;
  Snap.Book := TFictionBook(CloneObject(FBook));
  Snap.Serial := FTopSerial;
  FPending := Snap;
end;

procedure TFb2Document.Commit(const AMergeKey: UnicodeString);
var
  Snap: TFb2EditSnapshot;
  Merged: Boolean;
begin
  if FPending = nil then
    Exit;
  Snap := TFb2EditSnapshot(FPending);
  FPending := nil;
  Merged := (AMergeKey <> '') and (AMergeKey = FLastMergeKey) and
    (FUndo.Count > 0);
  if Merged then
    Snap.Free
  else
  begin
    Snap.Serial := FTopSerial;
    PushUndo(Snap);
    FLastMergeKey := AMergeKey;
  end;
  ClearStack(FRedo);
  Inc(FTopSerial);
  UpdateModified;
  DoChange;
end;

procedure TFb2Document.Rollback;
var
  Snap: TFb2EditSnapshot;
begin
  if FPending = nil then
    Exit;
  Snap := TFb2EditSnapshot(FPending);
  FPending := nil;
  FreeAndNil(FBook);
  FBook := Snap.Book;
  Snap.Book := nil;
  Snap.Free;
  FLastMergeKey := '';
  UpdateModified;
  DoChange;
end;

function TFb2Document.Undo: Boolean;
var
  Snap, RedoSnap: TFb2EditSnapshot;
begin
  Result := False;
  if (FPending <> nil) or (FUndo.Count = 0) then
    Exit;
  Snap := TFb2EditSnapshot(FUndo[FUndo.Count - 1]);
  FUndo.Delete(FUndo.Count - 1);
  RedoSnap := TFb2EditSnapshot.Create;
  RedoSnap.Book := FBook;
  RedoSnap.Serial := FTopSerial;
  FBook := nil;
  FRedo.Add(RedoSnap);
  FBook := Snap.Book;
  Snap.Book := nil;
  FTopSerial := Snap.Serial;
  Snap.Free;
  FLastMergeKey := '';
  UpdateModified;
  DoChange;
  Result := True;
end;

function TFb2Document.Redo: Boolean;
var
  Snap, UndoSnap: TFb2EditSnapshot;
begin
  Result := False;
  if (FPending <> nil) or (FRedo.Count = 0) then
    Exit;
  Snap := TFb2EditSnapshot(FRedo[FRedo.Count - 1]);
  FRedo.Delete(FRedo.Count - 1);
  UndoSnap := TFb2EditSnapshot.Create;
  UndoSnap.Book := FBook;
  UndoSnap.Serial := FTopSerial;
  FBook := nil;
  FUndo.Add(UndoSnap);
  FBook := Snap.Book;
  Snap.Book := nil;
  FTopSerial := Snap.Serial;
  Snap.Free;
  FLastMergeKey := '';
  UpdateModified;
  DoChange;
  Result := True;
end;

function TFb2Document.CanUndo: Boolean;
begin
  Result := (FPending = nil) and (FUndo.Count > 0);
end;

function TFb2Document.CanRedo: Boolean;
begin
  Result := (FPending = nil) and (FRedo.Count > 0);
end;

function TFb2Document.InEdit: Boolean;
begin
  Result := FPending <> nil;
end;

{ ===================== Правка текста и стилей ===================== }

procedure TFb2Document.SetParagraphText(P: TParagraph;
  const AText: UnicodeString; const AMergeKey: UnicodeString);
begin
  if (FBook = nil) or (P = nil) then
    Exit;
  if P.Content = nil then
  begin
    BeginEdit;
    P.Content := TFb2ObjectList.Create;
    InlineInsertText(P.Content, 0, AText);
    Commit(AMergeKey);
    Exit;
  end;
  if InlineText(P.Content) = AText then
    Exit;
  BeginEdit;
  InlineSetText(P.Content, AText);
  Commit(AMergeKey);
end;

procedure TFb2Document.SetSubtitleText(S: TSubtitle;
  const AText: UnicodeString; const AMergeKey: UnicodeString);
begin
  if (FBook = nil) or (S = nil) then
    Exit;
  if S.Content = nil then
  begin
    BeginEdit;
    S.Content := TFb2ObjectList.Create;
    InlineInsertText(S.Content, 0, AText);
    Commit(AMergeKey);
    Exit;
  end;
  if InlineText(S.Content) = AText then
    Exit;
  BeginEdit;
  InlineSetText(S.Content, AText);
  Commit(AMergeKey);
end;

procedure TFb2Document.SetSectionTitle(Section: TSection;
  const ATitle: UnicodeString; const AMergeKey: UnicodeString);
var
  P: TParagraph;
begin
  if (FBook = nil) or (Section = nil) then
    Exit;
  if (Section.Title <> nil) and (Section.Title.Items.Count = 1) and
     (Section.Title.Items[0] is TParagraph) and
     (InlineText(TParagraph(Section.Title.Items[0]).Content) = ATitle) then
    Exit;
  BeginEdit;
  if (Section.Title <> nil) and (Section.Title.Items.Count = 1) and
     (Section.Title.Items[0] is TParagraph) then
    InlineSetText(TParagraph(Section.Title.Items[0]).Content, ATitle)
  else
  begin
    if Section.Title = nil then
      Section.Title := TTitle.Create;
    Section.Title.Items.Clear;
    P := TParagraph.Create;
    P.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, ATitle));
    Section.Title.Items.Add(P);
  end;
  Commit(AMergeKey);
end;

procedure TFb2Document.ApplyInlineStyle(Nodes: TFb2ObjectList;
  Pos, Len: Integer; const ATag, AStyleName, AHref, ALinkType, AXlinkType,
  ALang: UnicodeString);
begin
  if (FBook = nil) or (Nodes = nil) or (Len <= 0) then
    Exit;
  BeginEdit;
  InlineApplyStyle(Nodes, Pos, Len, ATag, AStyleName, AHref, ALinkType,
    AXlinkType, ALang);
  Commit('');
end;

procedure TFb2Document.RemoveInlineStyle(Nodes: TFb2ObjectList;
  Pos, Len: Integer; const ATag, AStyleName: UnicodeString);
begin
  if (FBook = nil) or (Nodes = nil) or (Len <= 0) then
    Exit;
  BeginEdit;
  InlineRemoveStyle(Nodes, Pos, Len, ATag, AStyleName);
  Commit('');
end;

function TFb2Document.FixMixedSection(Section: TSection): Boolean;
begin
  Result := False;
  if (FBook = nil) or not SectionIsMixed(Section) then
    Exit;
  BeginEdit;
  WrapSectionContent(Section);
  Result := True;
  Commit('');
end;

{ ===================== Секции ===================== }

function SectionIsMixed(Section: TSection): Boolean;
begin
  Result := (Section <> nil) and (Section.Content <> nil) and
    (Section.Content.Count > 0) and (Section.Sections <> nil) and
    (Section.Sections.Count > 0);
end;

function WrapSectionContent(Section: TSection): TSection;
var
  W: TSection;
begin
  Result := nil;
  if not SectionIsMixed(Section) then
    Exit;
  W := TSection.Create;
  while Section.Content.Count > 0 do
    W.Content.Add(Section.Content.Extract(Section.Content.Items[0]));
  Section.Sections.Insert(0, W);
  Result := W;
end;

{ ===================== Проверка книги ===================== }

type
  TBookScanner = class
  private
    FIds: TTextList;
    FImgRefs: TTextList;
    FNoteRefs: TTextList;
    FIssues: TTextList;
    FHasErrors: Boolean;
    function HasId(const Id: UnicodeString): Boolean;
    procedure AddError(const S: UnicodeString);
    procedure AddWarning(const S: UnicodeString);
    procedure CollectId(const Id: UnicodeString);
    procedure CollectImageHref(const Href: UnicodeString);
    procedure ScanInline(Nodes: TFb2ObjectList);
    procedure ScanParagraphish(P: TParagraph);
    procedure ScanTitle(T: TTitle);
    procedure ScanEpigraph(E: TEpigraph);
    procedure ScanCite(C: TCite);
    procedure ScanPoem(P: TPoem);
    procedure ScanStanza(S: TStanza);
    procedure ScanTable(T: TTable);
    procedure ScanBlock(B: TFb2Object);
    procedure ScanAnnotation(A: TAnnotation);
    procedure ScanAuthor(A: TAuthor);
    procedure ScanSection(S: TSection; const APath: UnicodeString);
    procedure ScanBody(B: TBody; AIndex: Integer);
    procedure ScanDescription(D: TDescription);
  public
    constructor Create(AIssues: TTextList);
    destructor Destroy; override;
    procedure ScanBook(Book: TFictionBook);
    procedure CheckRefs;
    property HasErrors: Boolean read FHasErrors;
  end;

constructor TBookScanner.Create(AIssues: TTextList);
begin
  inherited Create;
  FIssues := AIssues;
  FIds := TTextList.Create;
  FImgRefs := TTextList.Create;
  FNoteRefs := TTextList.Create;
  FHasErrors := False;
end;

destructor TBookScanner.Destroy;
begin
  FIds.Free;
  FImgRefs.Free;
  FNoteRefs.Free;
  inherited Destroy;
end;

function TBookScanner.HasId(const Id: UnicodeString): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Id = '' then
    Exit;
  for I := 0 to FIds.Count - 1 do
    if FIds[I] = Id then
      Exit(True);
end;

procedure TBookScanner.AddError(const S: UnicodeString);
begin
  FHasErrors := True;
  FIssues.Add('ОШИБКА: ' + S);
end;

procedure TBookScanner.AddWarning(const S: UnicodeString);
begin
  FIssues.Add('предупреждение: ' + S);
end;

procedure TBookScanner.CollectId(const Id: UnicodeString);
begin
  if Id = '' then
    Exit;
  if HasId(Id) then
    AddError('дублируется id: ' + Id)
  else
    FIds.Add(Id);
end;

procedure TBookScanner.CollectImageHref(const Href: UnicodeString);
begin
  if Copy(Href, 1, 1) = '#' then
    FImgRefs.Add(Copy(Href, 2, MaxInt));
end;

procedure TBookScanner.ScanInline(Nodes: TFb2ObjectList);
var
  I: Integer;
  SN: TStyleNode;
begin
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if SN.Tag = TEXT_NODE_NAME then
      Continue;
    if SN.Tag = 'a' then
    begin
      if (SN.LinkType = 'note') and (Copy(SN.Href, 1, 1) = '#') then
        FNoteRefs.Add(Copy(SN.Href, 2, MaxInt));
    end
    else if SN.Tag = 'image' then
      CollectImageHref(SN.ImageHref);
    if SN.Children <> nil then
      ScanInline(SN.Children);
  end;
end;

procedure TBookScanner.ScanParagraphish(P: TParagraph);
begin
  if P = nil then
    Exit;
  CollectId(P.Id);
  ScanInline(P.Content);
end;

procedure TBookScanner.ScanTitle(T: TTitle);
var
  I: Integer;
begin
  if T = nil then
    Exit;
  for I := 0 to T.Items.Count - 1 do
    if T.Items[I] is TParagraph then
      ScanParagraphish(TParagraph(T.Items[I]));
end;

procedure TBookScanner.ScanEpigraph(E: TEpigraph);
var
  I: Integer;
begin
  if E = nil then
    Exit;
  CollectId(E.Id);
  for I := 0 to E.Items.Count - 1 do
    ScanBlock(E.Items[I]);
  for I := 0 to E.TextAuthor.Count - 1 do
    if E.TextAuthor[I] is TParagraph then
      ScanParagraphish(TParagraph(E.TextAuthor[I]));
end;

procedure TBookScanner.ScanCite(C: TCite);
var
  I: Integer;
begin
  if C = nil then
    Exit;
  CollectId(C.Id);
  for I := 0 to C.Items.Count - 1 do
    ScanBlock(C.Items[I]);
  for I := 0 to C.TextAuthor.Count - 1 do
    if C.TextAuthor[I] is TParagraph then
      ScanParagraphish(TParagraph(C.TextAuthor[I]));
end;

procedure TBookScanner.ScanStanza(S: TStanza);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  ScanTitle(S.Title);
  if S.Subtitle <> nil then
  begin
    CollectId(S.Subtitle.Id);
    ScanInline(S.Subtitle.Content);
  end;
  for I := 0 to S.Verses.Count - 1 do
    if S.Verses[I] is TParagraph then
      ScanParagraphish(TParagraph(S.Verses[I]));
end;

procedure TBookScanner.ScanPoem(P: TPoem);
var
  I: Integer;
begin
  if P = nil then
    Exit;
  CollectId(P.Id);
  ScanTitle(P.Title);
  for I := 0 to P.Epigraphs.Count - 1 do
    if P.Epigraphs[I] is TEpigraph then
      ScanEpigraph(TEpigraph(P.Epigraphs[I]));
  for I := 0 to P.Items.Count - 1 do
  begin
    if P.Items[I] is TSubtitle then
    begin
      CollectId(TSubtitle(P.Items[I]).Id);
      ScanInline(TSubtitle(P.Items[I]).Content);
    end
    else if P.Items[I] is TStanza then
      ScanStanza(TStanza(P.Items[I]));
  end;
  for I := 0 to P.TextAuthor.Count - 1 do
    if P.TextAuthor[I] is TParagraph then
      ScanParagraphish(TParagraph(P.TextAuthor[I]));
end;

procedure TBookScanner.ScanTable(T: TTable);
var
  R, C: Integer;
  Row: TTableRow;
  Cell: TTableCell;
begin
  if T = nil then
    Exit;
  CollectId(T.Id);
  for R := 0 to T.Rows.Count - 1 do
  begin
    Row := TTableRow(T.Rows[R]);
    for C := 0 to Row.Cells.Count - 1 do
    begin
      Cell := TTableCell(Row.Cells[C]);
      CollectId(Cell.Id);
      ScanInline(Cell.Children);
    end;
  end;
end;

procedure TBookScanner.ScanBlock(B: TFb2Object);
var
  Img: TImage;
begin
  if B = nil then
    Exit;
  if B is TParagraph then
    ScanParagraphish(TParagraph(B))
  else if B is TSubtitle then
  begin
    CollectId(TSubtitle(B).Id);
    ScanInline(TSubtitle(B).Content);
  end
  else if B is TImage then
  begin
    Img := TImage(B);
    CollectId(Img.Id);
    CollectImageHref(Img.Href);
  end
  else if B is TCite then
    ScanCite(TCite(B))
  else if B is TPoem then
    ScanPoem(TPoem(B))
  else if B is TTable then
    ScanTable(TTable(B))
  else if B is TEpigraph then
    ScanEpigraph(TEpigraph(B));
end;

procedure TBookScanner.ScanAnnotation(A: TAnnotation);
var
  I: Integer;
begin
  if A = nil then
    Exit;
  CollectId(A.Id);
  for I := 0 to A.Items.Count - 1 do
    ScanBlock(A.Items[I]);
end;

procedure TBookScanner.ScanAuthor(A: TAuthor);
begin
  if A <> nil then
    CollectId(A.Id);
end;

procedure TBookScanner.ScanSection(S: TSection; const APath: UnicodeString);
var
  I: Integer;
  ChildPath: UnicodeString;
begin
  if S = nil then
    Exit;
  CollectId(S.Id);
  if SectionIsMixed(S) then
    AddWarning('секция ' + APath +
      ' смешанная (контент + подсекции) — контент будет обёрнут в ' +
      'анонимную подсекцию');
  if S.Image <> nil then
  begin
    CollectId(S.Image.Id);
    CollectImageHref(S.Image.Href);
  end;
  ScanTitle(S.Title);
  for I := 0 to S.Epigraphs.Count - 1 do
    if S.Epigraphs[I] is TEpigraph then
      ScanEpigraph(TEpigraph(S.Epigraphs[I]));
  ScanAnnotation(S.Annotation);
  for I := 0 to S.Content.Count - 1 do
    ScanBlock(S.Content[I]);
  for I := 0 to S.Sections.Count - 1 do
  begin
    ChildPath := APath + '.' + IntToStr(I + 1);
    if S.Sections[I] is TSection then
      ScanSection(TSection(S.Sections[I]), ChildPath);
  end;
end;

procedure TBookScanner.ScanBody(B: TBody; AIndex: Integer);
var
  I: Integer;
begin
  if B = nil then
    Exit;
  if B.Image <> nil then
  begin
    CollectId(B.Image.Id);
    CollectImageHref(B.Image.Href);
  end;
  ScanTitle(B.Title);
  for I := 0 to B.Epigraphs.Count - 1 do
    if B.Epigraphs[I] is TEpigraph then
      ScanEpigraph(TEpigraph(B.Epigraphs[I]));
  if (B.Sections = nil) or (B.Sections.Count = 0) then
    AddError('тело #' + IntToStr(AIndex + 1) +
      ' без секций (XSD требует section+)');
  for I := 0 to B.Sections.Count - 1 do
    if B.Sections[I] is TSection then
      ScanSection(TSection(B.Sections[I]),
        IntToStr(AIndex + 1) + '.' + IntToStr(I + 1));
end;

procedure TBookScanner.ScanDescription(D: TDescription);
var
  I: Integer;
  TI: TTitleInfo;
  DI: TDocumentInfo;
begin
  if D = nil then
  begin
    AddError('нет description');
    Exit;
  end;
  TI := D.TitleInfo;
  if TI = nil then
    AddError('нет description/title-info')
  else
  begin
    if (TI.Genres = nil) or (TI.Genres.Count = 0) then
      AddError('title-info: нет ни одного genre');
    if (TI.Authors = nil) or (TI.Authors.Count = 0) then
      AddError('title-info: нет ни одного author');
    for I := 0 to TI.Authors.Count - 1 do
      if TI.Authors[I] is TAuthor then
        ScanAuthor(TAuthor(TI.Authors[I]));
    if (TI.BookTitle = nil) or (UTrim(TI.BookTitle.Value) = '') then
      AddError('title-info: пустой book-title');
    if TI.Lang = '' then
      AddError('title-info: пустой lang');
    ScanAnnotation(TI.Annotation);
    for I := 0 to TI.Translators.Count - 1 do
      if TI.Translators[I] is TAuthor then
        ScanAuthor(TAuthor(TI.Translators[I]));
  end;
  if D.SrcTitleInfo <> nil then
  begin
    ScanAnnotation(D.SrcTitleInfo.Annotation);
    for I := 0 to D.SrcTitleInfo.Authors.Count - 1 do
      if D.SrcTitleInfo.Authors[I] is TAuthor then
        ScanAuthor(TAuthor(D.SrcTitleInfo.Authors[I]));
  end;
  DI := D.DocumentInfo;
  if DI = nil then
    AddError('нет description/document-info')
  else
  begin
    if (DI.Authors = nil) or (DI.Authors.Count = 0) then
      AddError('document-info: нет ни одного author');
    if DI.Id = '' then
      AddError('document-info: пустой id');
    if DI.Date = nil then
      AddError('document-info: нет date');
    if not DI.HasVersion then
      AddError('document-info: нет version');
    ScanAnnotation(DI.History);
    for I := 0 to DI.Publishers.Count - 1 do
      if DI.Publishers[I] is TAuthor then
        ScanAuthor(TAuthor(DI.Publishers[I]));
  end;
end;

procedure TBookScanner.ScanBook(Book: TFictionBook);
var
  I: Integer;
begin
  if Book = nil then
  begin
    AddError('нет книги');
    Exit;
  end;
  ScanDescription(Book.Description);
  for I := 0 to Book.Binaries.Count - 1 do
    if Book.Binaries[I] is TBinary then
      CollectId(TBinary(Book.Binaries[I]).Id);
  if (Book.Bodies = nil) or (Book.Bodies.Count = 0) then
    AddError('нет ни одного body')
  else
    for I := 0 to Book.Bodies.Count - 1 do
      if Book.Bodies[I] is TBody then
        ScanBody(TBody(Book.Bodies[I]), I);
end;

procedure TBookScanner.CheckRefs;
var
  I: Integer;
begin
  for I := 0 to FImgRefs.Count - 1 do
    if not HasId(FImgRefs[I]) then
      AddError('ссылка на изображение #' + FImgRefs[I] + ' не найдена');
  for I := 0 to FNoteRefs.Count - 1 do
    if not HasId(FNoteRefs[I]) then
      AddError('ссылка на сноску #' + FNoteRefs[I] + ' не найдена');
end;

function ValidateBook(Book: TFictionBook; Issues: TTextList): Boolean;
var
  Scanner: TBookScanner;
begin
  Result := False;
  if Issues = nil then
    Exit;
  Scanner := TBookScanner.Create(Issues);
  try
    Scanner.ScanBook(Book);
    Scanner.CheckRefs;
    Result := not Scanner.HasErrors;
  finally
    Scanner.Free;
  end;
end;

end.





