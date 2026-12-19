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
  Classes, SysUtils, StrUtils,
  fb2_structures, fb2_parser, fb2_writer, fb2_clone, fb2_inline, fb2_images;

type
  TFb2EditChangeEvent = procedure(Sender: TObject) of object;

  { Найденное вхождение текста в книге (для поиска/замены M4). }
  TFb2SearchMatch = record
    Section: TSection;
    Block: TFb2Object;      { верхнеуровневый блок/epigraph; nil — заголовок }
    Nodes: TFb2ObjectList;  { inline-список для замены }
    Pos: Integer;           { 0-based смещение в плоском тексте }
    Len: Integer;
    Context: UnicodeString;
    InTitle: Boolean;
  end;
  TFb2SearchMatches = array of TFb2SearchMatch;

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
    FBatchDepth: Integer;
    FSuppressCommit: Boolean;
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

    { --- Пакетная правка (диалоги блоков) ----------------------------- }
    { Начать пакет: команды до CommitBatch/RollbackBatch образуют одну
      транзакцию (их Commit подавляется). Вложенные BeginBatch игнорируются. }
    procedure BeginBatch;
    procedure CommitBatch(const AMergeKey: UnicodeString = '');
    procedure RollbackBatch;
    function InBatch: Boolean;

    { --- Блоки и контейнеры (M3) -------------------------------------- }
    { Вставить блок в Content секции после AfterBlock (nil — в конец).
      Если у секции есть подсекции, контент/блок уходят в анонимную первую
      подсекцию. Владение Block переходит документу при True. }
    function AddBlock(Section: TSection; Block: TFb2Object;
      AfterBlock: TFb2Object = nil): Boolean;
    { Удалить блок из Content (и подчистить неиспользуемые <binary>). }
    function DeleteBlock(Section: TSection; Block: TFb2Object): Boolean;
    function MoveBlock(Section: TSection; Block: TFb2Object;
      Delta: Integer): Boolean;
    { Обернуть блок в cite / развернуть cite обратно в Content. }
    function WrapBlockInCite(Section: TSection; Block: TFb2Object): TCite;
    function UnwrapCite(Section: TSection; Cite: TCite): Boolean;
    { Эпиграфы секции (Section.Epigraphs). }
    function AddEpigraph(Section: TSection): TEpigraph;
    function DeleteEpigraph(Section: TSection; E: TEpigraph): Boolean;
    function MoveEpigraph(Section: TSection; E: TEpigraph;
      Delta: Integer): Boolean;
    { Вложенные элементы cite/epigraph/poem/stanza/title/annotation/section.
      AKind: 'p', 'subtitle', 'empty-line', 'verse', 'stanza', 'poem',
      'cite', 'table', 'image', 'text-author'. AfterItem — элемент того же
      списка или nil (в конец). Возвращает созданный объект или nil. }
    function AddContainerBlock(Container: TFb2Object; const AKind: UnicodeString;
      AfterItem: TFb2Object = nil;
      const AText: UnicodeString = ''): TFb2Object;
    function DeleteContainerItem(Container: TFb2Object;
      Item: TFb2Object): Boolean;
    function MoveContainerItem(Container: TFb2Object; Item: TFb2Object;
      Delta: Integer): Boolean;
    { text-author: непустые строки → абзацы авторов. }
    procedure SetContainerTextAuthors(Container: TFb2Object;
      const ALines: UnicodeString);
    { Стихи: заголовок, дата, строки строфы (одна строка — один стих). }
    procedure SetPoemTitle(P: TPoem; const ATitle: UnicodeString);
    procedure SetPoemDate(P: TPoem; const AValue, ADateValue: UnicodeString);
    procedure SetStanzaVerses(S: TStanza; const ALines: UnicodeString);
    { Таблица: размер (строки×столбцы), текст ячейки, шапка первой строки. }
    procedure SetTableSize(T: TTable; ARows, ACols: Integer);
    procedure SetTableCellText(Cell: TTableCell; const AText: UnicodeString);
    procedure SetTableHeaderRow(T: TTable; AHeader: Boolean);
    { Картинка: href/alt/title; импорт <binary> из файла. }
    procedure SetImageAttrs(Img: TImage;
      const AHref, AAlt, ATitle: UnicodeString);
    function AddImageFromFile(const AFileName: UnicodeString;
      out AHref, ABinaryId: UnicodeString): Boolean;
    { Уникальный id с префиксом («note», «img», …). }
    function UniqueId(const APrefix: UnicodeString): UnicodeString;
    { Сноска: создать примечание (body name="notes" при необходимости) и
      обернуть диапазон [Pos, Pos+Len) ссылкой type="note". }
    function InsertNoteLink(Nodes: TFb2ObjectList; Pos, Len: Integer;
      const ANoteText: UnicodeString; out ANoteId: UnicodeString;
      out ANoteSection: TSection): Boolean;
    { Удалить <binary>, на которые нет ссылок. }
    function PruneUnusedBinaries: Integer;
    { Нормализация перед сохранением: обернуть контент смешанных секций
      (рекурсивно). Возвращает число исправленных секций. }
    function NormalizeForSave: Integer;

    { --- Секции (M3) -------------------------------------------------- }
    { Новая секция (с заголовком «Новая глава»). Если у ParentSection есть
      контент и подсекции/добавляется подсекция — контент оборачивается. }
    function AddSection(Body: TBody; ParentSection: TSection;
      AfterSection: TSection = nil): TSection;
    function DeleteSection(Body: TBody; Section: TSection): Boolean;
    function MoveSection(Body: TBody; Section: TSection;
      Delta: Integer): Boolean;
    function IndentSection(Body: TBody; Section: TSection): Boolean;
    function OutdentSection(Body: TBody; Section: TSection): Boolean;

    function MoveSectionTo(Body: TBody; Section: TSection;
      NewParent: TSection): Boolean;

    { --- Поиск/замена, новая книга, обложка, inline-картинка (M4) ----- }
    function FindAll(const AQuery: UnicodeString;
      ACaseSensitive: Boolean = False): TFb2SearchMatches;
    function ReplaceRange(Nodes: TFb2ObjectList; Pos, Len: Integer;
      const AReplacement: UnicodeString;
      const AMergeKey: UnicodeString = ''): Boolean;
    function ReplaceAll(const AQuery, AReplacement: UnicodeString;
      ACaseSensitive: Boolean = False): Integer;
    { Новая минимальная валидная книга; Modified = True (файла ещё нет). }
    function NewBook(const ATitle: UnicodeString = 'Новая книга';
      const AAuthor: UnicodeString = ''): Boolean;
    { Обложка: title-info/coverpage (пустой href — убрать обложку). }
    procedure SetCoverImage(const AHref, AAlt: UnicodeString);
    { Href/Alt inline-картинки в позиции Pos плоского текста. }
    function SetInlineImageHref(Nodes: TFb2ObjectList; Pos: Integer;
      const AHref, AAlt: UnicodeString): Boolean;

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
{ Найти тело примечаний (name="notes"/"footnotes") или nil. }
function FindNotesBody(Book: TFictionBook): TBody;
{ Списки элементов контейнера (cite/epigraph/poem/stanza/title/annotation/
  section) и его text-author; nil — контейнер не подходит. }
function ContainerItems(Container: TFb2Object): TFb2ObjectList;
function ContainerTextAuthors(Container: TFb2Object): TFb2ObjectList;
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
   FBatchDepth := 0;
  FSuppressCommit := False;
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
  FreshBook: TFictionBook;
begin
  P := TFb2Parser.Create;
  try
    P.LoadFile(AFileName);
    FreshBook := TFictionBook.Create;
    try
      FreshBook.Stylesheets.Free;
      FreshBook.Stylesheets := P.ParseStylesheets;
      FreshBook.Description := P.Parse;
      FreshBook.Bodies.Free;
      FreshBook.Bodies := P.ParseBodies;
      FreshBook.Binaries.Free;
      FreshBook.Binaries := P.ParseBinaries;
      P.CaptureBookRoot(FreshBook);
    except
      FreshBook.Free;
      raise;
    end;
  finally
    P.Free;
  end;
  FreeAndNil(FBook);
  FBook := FreshBook;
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
      P.CaptureBookRoot(Result);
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
  FreshBook: TFictionBook;
begin
  if FBook = nil then
    raise Exception.Create('Нет загруженной книги');
  FreshBook := ParseBookFromXml(AXml);
  try
    BeginEdit;
    FreeAndNil(FBook);
    FBook := FreshBook;
    FreshBook := nil;
    if AFileName <> '' then
      FFileName := AFileName;
    Commit('');
  finally
    FreshBook.Free;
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
  if FSuppressCommit then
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
  if FSuppressCommit then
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

{ ===================== M3: вспомогательные ===================== }

procedure AddIdIfAny(List: TTextList; const Id: UnicodeString);
begin
  if Id <> '' then
    List.Add(Id);
end;

procedure CollectIdsFromTitle(T: TTitle; Ids: TTextList);
var
  I: Integer;
begin
  if T = nil then
    Exit;
  for I := 0 to T.Items.Count - 1 do
    if T.Items[I] is TParagraph then
      AddIdIfAny(Ids, TParagraph(T.Items[I]).Id);
end;

procedure CollectIdsFromBlock(Block: TFb2Object; Ids: TTextList); forward;

procedure CollectIdsFromList(List: TFb2ObjectList; Ids: TTextList);
var
  I: Integer;
begin
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    CollectIdsFromBlock(List[I], Ids);
end;

procedure CollectIdsFromTextAuthors(List: TFb2ObjectList; Ids: TTextList);
var
  I: Integer;
begin
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    if List[I] is TParagraph then
      AddIdIfAny(Ids, TParagraph(List[I]).Id);
end;

procedure CollectIdsFromStanza(S: TStanza; Ids: TTextList);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  CollectIdsFromTitle(S.Title, Ids);
  if S.Subtitle <> nil then
    AddIdIfAny(Ids, S.Subtitle.Id);
  for I := 0 to S.Verses.Count - 1 do
    if S.Verses[I] is TParagraph then
      AddIdIfAny(Ids, TParagraph(S.Verses[I]).Id);
end;

procedure CollectIdsFromBlock(Block: TFb2Object; Ids: TTextList);
var
  I: Integer;
  C: TCite;
  P: TPoem;
  T: TTable;
  E: TEpigraph;
  A: TAnnotation;
  Row: TTableRow;
  C2: Integer;
begin
  if Block = nil then
    Exit;
  if Block is TParagraph then
    AddIdIfAny(Ids, TParagraph(Block).Id)
  else if Block is TSubtitle then
    AddIdIfAny(Ids, TSubtitle(Block).Id)
  else if Block is TImage then
    AddIdIfAny(Ids, TImage(Block).Id)
  else if Block is TCite then
  begin
    C := TCite(Block);
    AddIdIfAny(Ids, C.Id);
    CollectIdsFromList(C.Items, Ids);
    CollectIdsFromTextAuthors(C.TextAuthor, Ids);
  end
  else if Block is TEpigraph then
  begin
    E := TEpigraph(Block);
    AddIdIfAny(Ids, E.Id);
    CollectIdsFromList(E.Items, Ids);
    CollectIdsFromTextAuthors(E.TextAuthor, Ids);
  end
  else if Block is TPoem then
  begin
    P := TPoem(Block);
    AddIdIfAny(Ids, P.Id);
    CollectIdsFromTitle(P.Title, Ids);
    CollectIdsFromList(P.Epigraphs, Ids);
    for I := 0 to P.Items.Count - 1 do
      if P.Items[I] is TStanza then
        CollectIdsFromStanza(TStanza(P.Items[I]), Ids)
      else if P.Items[I] is TSubtitle then
        AddIdIfAny(Ids, TSubtitle(P.Items[I]).Id);
    CollectIdsFromTextAuthors(P.TextAuthor, Ids);
  end
  else if Block is TTable then
  begin
    T := TTable(Block);
    AddIdIfAny(Ids, T.Id);
    for I := 0 to T.Rows.Count - 1 do
      if T.Rows[I] is TTableRow then
      begin
        Row := TTableRow(T.Rows[I]);
        for C2 := 0 to Row.Cells.Count - 1 do
          if Row.Cells[C2] is TTableCell then
            AddIdIfAny(Ids, TTableCell(Row.Cells[C2]).Id);
      end;
  end
  else if Block is TAnnotation then
  begin
    A := TAnnotation(Block);
    AddIdIfAny(Ids, A.Id);
    CollectIdsFromList(A.Items, Ids);
  end;
end;

procedure CollectIdsFromSection(S: TSection; Ids: TTextList);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  AddIdIfAny(Ids, S.Id);
  if S.Image <> nil then
    AddIdIfAny(Ids, S.Image.Id);
  CollectIdsFromTitle(S.Title, Ids);
  for I := 0 to S.Epigraphs.Count - 1 do
    CollectIdsFromBlock(S.Epigraphs[I], Ids);
  if S.Annotation <> nil then
    CollectIdsFromBlock(S.Annotation, Ids);
  CollectIdsFromList(S.Content, Ids);
  for I := 0 to S.Sections.Count - 1 do
    if S.Sections[I] is TSection then
      CollectIdsFromSection(TSection(S.Sections[I]), Ids);
end;

procedure CollectBookIds(Book: TFictionBook; Ids: TTextList);
var
  I: Integer;
  TI: TTitleInfo;
  DI: TDocumentInfo;
  Body: TBody;
begin
  if (Book = nil) or (Ids = nil) then
    Exit;
  if Book.Description <> nil then
  begin
    TI := Book.Description.TitleInfo;
    if (TI <> nil) and (TI.Annotation <> nil) then
      CollectIdsFromBlock(TI.Annotation, Ids);
    TI := Book.Description.SrcTitleInfo;
    if (TI <> nil) and (TI.Annotation <> nil) then
      CollectIdsFromBlock(TI.Annotation, Ids);
    DI := Book.Description.DocumentInfo;
    if (DI <> nil) and (DI.History <> nil) then
      CollectIdsFromBlock(DI.History, Ids);
  end;
  for I := 0 to Book.Binaries.Count - 1 do
    if Book.Binaries[I] is TBinary then
      AddIdIfAny(Ids, TBinary(Book.Binaries[I]).Id);
  for I := 0 to Book.Bodies.Count - 1 do
    if Book.Bodies[I] is TBody then
    begin
      Body := TBody(Book.Bodies[I]);
      if Body.Image <> nil then
        AddIdIfAny(Ids, Body.Image.Id);
      CollectIdsFromTitle(Body.Title, Ids);
      CollectIdsFromList(Body.Epigraphs, Ids);
      CollectIdsFromList(Body.Sections, Ids);
    end;
end;

procedure AddUsedHref(Used: TTextList; const Href: UnicodeString);
begin
  if Copy(Href, 1, 1) = '#' then
    Used.Add(Copy(Href, 2, MaxInt));
end;

procedure CollectUsedFromInline(Nodes: TFb2ObjectList; Used: TTextList);
var
  I: Integer;
  SN: TStyleNode;
begin
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
    if Nodes[I] is TStyleNode then
    begin
      SN := TStyleNode(Nodes[I]);
      if SN.Tag = 'image' then
        AddUsedHref(Used, SN.ImageHref);
      CollectUsedFromInline(SN.Children, Used);
    end;
end;

procedure CollectUsedFromBlock(Block: TFb2Object; Used: TTextList); forward;

procedure CollectUsedFromList(List: TFb2ObjectList; Used: TTextList);
var
  I: Integer;
begin
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    CollectUsedFromBlock(List[I], Used);
end;

procedure CollectUsedFromTitle(T: TTitle; Used: TTextList);
var
  I: Integer;
begin
  if T = nil then
    Exit;
  for I := 0 to T.Items.Count - 1 do
    if T.Items[I] is TParagraph then
      CollectUsedFromInline(TParagraph(T.Items[I]).Content, Used);
end;

procedure CollectUsedFromStanza(S: TStanza; Used: TTextList);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  CollectUsedFromTitle(S.Title, Used);
  if S.Subtitle <> nil then
    CollectUsedFromInline(S.Subtitle.Content, Used);
  for I := 0 to S.Verses.Count - 1 do
    if S.Verses[I] is TParagraph then
      CollectUsedFromInline(TParagraph(S.Verses[I]).Content, Used);
end;

procedure CollectUsedFromBlock(Block: TFb2Object; Used: TTextList);
var
  I: Integer;
  P: TPoem;
  T: TTable;
  E: TEpigraph;
  C: TCite;
  A: TAnnotation;
  Row: TTableRow;
  C2: Integer;
begin
  if Block = nil then
    Exit;
  if Block is TParagraph then
    CollectUsedFromInline(TParagraph(Block).Content, Used)
  else if Block is TSubtitle then
    CollectUsedFromInline(TSubtitle(Block).Content, Used)
  else if Block is TImage then
    AddUsedHref(Used, TImage(Block).Href)
  else if Block is TCite then
  begin
    C := TCite(Block);
    CollectUsedFromList(C.Items, Used);
    for I := 0 to C.TextAuthor.Count - 1 do
      if C.TextAuthor[I] is TParagraph then
        CollectUsedFromInline(TParagraph(C.TextAuthor[I]).Content, Used);
  end
  else if Block is TEpigraph then
  begin
    E := TEpigraph(Block);
    CollectUsedFromList(E.Items, Used);
    for I := 0 to E.TextAuthor.Count - 1 do
      if E.TextAuthor[I] is TParagraph then
        CollectUsedFromInline(TParagraph(E.TextAuthor[I]).Content, Used);
  end
  else if Block is TPoem then
  begin
    P := TPoem(Block);
    CollectUsedFromTitle(P.Title, Used);
    CollectUsedFromList(P.Epigraphs, Used);
    for I := 0 to P.Items.Count - 1 do
      if P.Items[I] is TStanza then
        CollectUsedFromStanza(TStanza(P.Items[I]), Used)
      else if P.Items[I] is TSubtitle then
        CollectUsedFromInline(TSubtitle(P.Items[I]).Content, Used);
    for I := 0 to P.TextAuthor.Count - 1 do
      if P.TextAuthor[I] is TParagraph then
        CollectUsedFromInline(TParagraph(P.TextAuthor[I]).Content, Used);
  end
  else if Block is TTable then
  begin
    T := TTable(Block);
    for I := 0 to T.Rows.Count - 1 do
      if T.Rows[I] is TTableRow then
      begin
        Row := TTableRow(T.Rows[I]);
        for C2 := 0 to Row.Cells.Count - 1 do
          if Row.Cells[C2] is TTableCell then
            CollectUsedFromInline(TTableCell(Row.Cells[C2]).Children, Used);
      end;
  end
  else if Block is TAnnotation then
  begin
    A := TAnnotation(Block);
    CollectUsedFromList(A.Items, Used);
  end;
end;

procedure CollectUsedFromSection(S: TSection; Used: TTextList);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  if S.Image <> nil then
    AddUsedHref(Used, S.Image.Href);
  CollectUsedFromTitle(S.Title, Used);
  CollectUsedFromList(S.Epigraphs, Used);
  if S.Annotation <> nil then
    CollectUsedFromBlock(S.Annotation, Used);
  CollectUsedFromList(S.Content, Used);
  for I := 0 to S.Sections.Count - 1 do
    if S.Sections[I] is TSection then
      CollectUsedFromSection(TSection(S.Sections[I]), Used);
end;

procedure CollectCoverUsed(C: TCoverPage; Used: TTextList);
var
  I: Integer;
begin
  if C = nil then
    Exit;
  for I := 0 to C.Images.Count - 1 do
    if C.Images[I] is TInlineImage then
      AddUsedHref(Used, TInlineImage(C.Images[I]).Href)
    else if C.Images[I] is TImage then
      AddUsedHref(Used, TImage(C.Images[I]).Href);
end;

procedure CollectUsedBinaryIds(Book: TFictionBook; Used: TTextList);
var
  I, J: Integer;
  TI: TTitleInfo;
  DI: TDocumentInfo;
  Body: TBody;
begin
  if (Book = nil) or (Used = nil) then
    Exit;
  if Book.Description <> nil then
  begin
    TI := Book.Description.TitleInfo;
    if TI <> nil then
    begin
      CollectCoverUsed(TI.Coverpage, Used);
      if TI.Annotation <> nil then
        CollectUsedFromBlock(TI.Annotation, Used);
    end;
    TI := Book.Description.SrcTitleInfo;
    if TI <> nil then
    begin
      CollectCoverUsed(TI.Coverpage, Used);
      if TI.Annotation <> nil then
        CollectUsedFromBlock(TI.Annotation, Used);
    end;
    DI := Book.Description.DocumentInfo;
    if (DI <> nil) and (DI.History <> nil) then
      CollectUsedFromBlock(DI.History, Used);
  end;
  for I := 0 to Book.Bodies.Count - 1 do
    if Book.Bodies[I] is TBody then
    begin
      Body := TBody(Book.Bodies[I]);
      if Body.Image <> nil then
        AddUsedHref(Used, Body.Image.Href);
      CollectUsedFromTitle(Body.Title, Used);
      CollectUsedFromList(Body.Epigraphs, Used);
      for J := 0 to Body.Sections.Count - 1 do
        if Body.Sections[J] is TSection then
          CollectUsedFromSection(TSection(Body.Sections[J]), Used);
    end;
end;

procedure M3SplitLines(const S: UnicodeString; Lines: TTextList;
  AKeepEmpty: Boolean);
var
  I, Start: Integer;
  Line: UnicodeString;
begin
  Start := 1;
  I := 1;
  while I <= Length(S) + 1 do
  begin
    if (I > Length(S)) or (S[I] = #10) or (S[I] = #13) then
    begin
      Line := Copy(S, Start, I - Start);
      if AKeepEmpty or (Line <> '') then
        Lines.Add(Line);
      if (I <= Length(S)) and (S[I] = #13) and (I < Length(S)) and
         (S[I + 1] = #10) then
        Inc(I);
      Start := I + 1;
    end;
    Inc(I);
  end;
end;

function M3MakeParagraph(const AText: UnicodeString): TParagraph;
begin
  Result := TParagraph.Create;
  if AText <> '' then
    Result.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, AText));
end;

function M3MakeSubtitle(const AText: UnicodeString): TSubtitle;
begin
  Result := TSubtitle.Create;
  if AText <> '' then
    Result.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, AText));
end;

function M3MakeCell: TTableCell;
begin
  Result := TTableCell.Create('td');
end;

function M3MakeDefaultTable: TTable;
var
  Row: TTableRow;
begin
  Result := TTable.Create;
  Row := TTableRow.Create;
  Row.Cells.Add(M3MakeCell);
  Result.Rows.Add(Row);
end;

function M3MakeDefaultStanza(const AText: UnicodeString): TStanza;
var
  P: TParagraph;
begin
  Result := TStanza.Create;
  P := M3MakeParagraph(AText);
  Result.Verses.Add(P);
end;

procedure M3InsertAfter(List: TFb2ObjectList; Obj, AfterObj: TFb2Object);
var
  Idx: Integer;
begin
  if (AfterObj <> nil) then
  begin
    Idx := List.IndexOf(AfterObj);
    if Idx >= 0 then
    begin
      List.Insert(Idx + 1, Obj);
      Exit;
    end;
  end;
  List.Add(Obj);
end;

function M3MoveInList(List: TFb2ObjectList; Item: TFb2Object;
  Delta: Integer): Boolean;
var
  Idx, NewIdx: Integer;
begin
  Result := False;
  if (List = nil) or (Item = nil) or (Delta = 0) then
    Exit;
  Idx := List.IndexOf(Item);
  if Idx < 0 then
    Exit;
  List.Extract(Item);
  NewIdx := Idx + Delta;
  if NewIdx < 0 then
    NewIdx := 0;
  if NewIdx > List.Count then
    NewIdx := List.Count;
  List.Insert(NewIdx, Item);
  Result := True;
end;

function M3IsEmptyAnonSection(S: TSection): Boolean;
begin
  Result := (S <> nil) and (S.Title = nil) and (S.Image = nil) and
    (S.Annotation = nil) and (S.Content.Count = 0) and
    (S.Sections.Count = 0) and (S.Epigraphs.Count = 0) and (S.Id = '');
end;

{ Куда реально вставлять блок Content секции (одна транзакция уже открыта). }
function M3ContentTarget(Section: TSection): TSection;
var
  W: TSection;
begin
  Result := Section;
  if Section.Sections.Count = 0 then
    Exit;
  if Section.Content.Count > 0 then
    Exit(WrapSectionContent(Section));
  if (Section.Sections[0] is TSection) and
     (TSection(Section.Sections[0]).Title = nil) then
    Exit(TSection(Section.Sections[0]));
  W := TSection.Create;
  Section.Sections.Insert(0, W);
  Result := W;
end;

function ContainerItemsList(C: TFb2Object): TFb2ObjectList;
begin
  Result := nil;
  if C is TSection then
    Result := TSection(C).Content
  else if C is TCite then
    Result := TCite(C).Items
  else if C is TEpigraph then
    Result := TEpigraph(C).Items
  else if C is TPoem then
    Result := TPoem(C).Items
  else if C is TStanza then
    Result := TStanza(C).Verses
  else if C is TTitle then
    Result := TTitle(C).Items
  else if C is TAnnotation then
    Result := TAnnotation(C).Items;
end;

function ContainerAuthorsList(C: TFb2Object): TFb2ObjectList;
begin
  Result := nil;
  if C is TCite then
    Result := TCite(C).TextAuthor
  else if C is TEpigraph then
    Result := TEpigraph(C).TextAuthor
  else if C is TPoem then
    Result := TPoem(C).TextAuthor;
end;

function ContainerItems(Container: TFb2Object): TFb2ObjectList;
begin
  Result := ContainerItemsList(Container);
end;

function ContainerTextAuthors(Container: TFb2Object): TFb2ObjectList;
begin
  Result := ContainerAuthorsList(Container);
end;

{ ===================== M3: пакетные транзакции ===================== }

procedure TFb2Document.BeginBatch;
begin
  if FBook = nil then
    Exit;
  if FBatchDepth > 0 then
  begin
    Inc(FBatchDepth);
    Exit;
  end;
  BeginEdit;
  FSuppressCommit := True;
  FBatchDepth := 1;
end;

procedure TFb2Document.CommitBatch(const AMergeKey: UnicodeString);
begin
  if FBatchDepth <= 0 then
    Exit;
  FBatchDepth := 0;
  FSuppressCommit := False;
  Commit(AMergeKey);
end;

procedure TFb2Document.RollbackBatch;
begin
  if FBatchDepth <= 0 then
    Exit;
  FBatchDepth := 0;
  FSuppressCommit := False;
  Rollback;
end;

function TFb2Document.InBatch: Boolean;
begin
  Result := FBatchDepth > 0;
end;

{ ===================== M3: блоки ===================== }

function M3TextListHas(List: TTextList; const S: UnicodeString): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (List = nil) or (S = '') then
    Exit;
  for I := 0 to List.Count - 1 do
    if List[I] = S then
      Exit(True);
end;

function M3PruneBinaries(Book: TFictionBook): Integer;
var
  Used: TTextList;
  I: Integer;
  Obj: TFb2Object;
begin
  Result := 0;
  if (Book = nil) or (Book.Binaries.Count = 0) then
    Exit;
  Used := TTextList.Create;
  try
    CollectUsedBinaryIds(Book, Used);
    I := Book.Binaries.Count - 1;
    while I >= 0 do
    begin
      if (Book.Binaries[I] is TBinary) and
         not M3TextListHas(Used, TBinary(Book.Binaries[I]).Id) then
      begin
        Obj := Book.Binaries.Extract(Book.Binaries[I]);
        Obj.Free;
        Inc(Result);
      end;
      Dec(I);
    end;
  finally
    Used.Free;
  end;
end;

function M3InsertBlockInternal(Section: TSection; Block,
  AfterBlock: TFb2Object): Boolean;
var
  Target: TSection;
  Idx: Integer;
begin
  Result := False;
  if (Section = nil) or (Block = nil) then
    Exit;
  Target := M3ContentTarget(Section);
  if (AfterBlock <> nil) and (Target = Section) then
  begin
    Idx := Target.Content.IndexOf(AfterBlock);
    if Idx >= 0 then
    begin
      Target.Content.Insert(Idx + 1, Block);
      Exit(True);
    end;
  end;
  Target.Content.Add(Block);
  Result := True;
end;

function TFb2Document.AddBlock(Section: TSection; Block: TFb2Object;
  AfterBlock: TFb2Object): Boolean;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (Block = nil) then
    Exit;
  BeginEdit;
  if not M3InsertBlockInternal(Section, Block, AfterBlock) then
    Exit;
  Commit('');
  Result := True;
end;

function TFb2Document.DeleteBlock(Section: TSection;
  Block: TFb2Object): Boolean;
var
  Obj: TFb2Object;
  Anon: TSection;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (Block = nil) then
    Exit;
  if Section.Content.IndexOf(Block) < 0 then
    Exit;
  BeginEdit;
  try
    Obj := Section.Content.Extract(Block);
    Obj.Free;
    if (Section.Content.Count = 0) and (Section.Sections.Count > 0) and
       (Section.Sections[0] is TSection) and
       M3IsEmptyAnonSection(TSection(Section.Sections[0])) then
    begin
      Anon := TSection(Section.Sections.Extract(Section.Sections[0]));
      Anon.Free;
    end;
    M3PruneBinaries(FBook);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.MoveBlock(Section: TSection; Block: TFb2Object;
  Delta: Integer): Boolean;
var
  Idx, NewIdx: Integer;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (Block = nil) or (Delta = 0) then
    Exit;
  Idx := Section.Content.IndexOf(Block);
  if Idx < 0 then
    Exit;
  NewIdx := Idx + Delta;
  if NewIdx < 0 then
    NewIdx := 0;
  if NewIdx >= Section.Content.Count then
    NewIdx := Section.Content.Count - 1;
  if NewIdx = Idx then
    Exit;
  BeginEdit;
  Section.Content.Extract(Block);
  Section.Content.Insert(NewIdx, Block);
  Commit('');
  Result := True;
end;

function M3CanBeInCite(Block: TFb2Object): Boolean;
begin
  Result := (Block is TParagraph) or (Block is TSubtitle) or
    (Block is TEmptyLine) or (Block is TPoem) or (Block is TTable);
end;

function TFb2Document.WrapBlockInCite(Section: TSection;
  Block: TFb2Object): TCite;
var
  Idx: Integer;
begin
  Result := nil;
  if (FBook = nil) or (Section = nil) or not M3CanBeInCite(Block) then
    Exit;
  Idx := Section.Content.IndexOf(Block);
  if Idx < 0 then
    Exit;
  BeginEdit;
  Section.Content.Extract(Block);
  Result := TCite.Create;
  Result.Items.Add(Block);
  Section.Content.Insert(Idx, Result);
  Commit('');
end;

function TFb2Document.UnwrapCite(Section: TSection; Cite: TCite): Boolean;
var
  Idx, Pos: Integer;
  Obj: TFb2Object;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (Cite = nil) then
    Exit;
  Idx := Section.Content.IndexOf(Cite);
  if Idx < 0 then
    Exit;
  BeginEdit;
  Section.Content.Extract(Cite);
  Pos := Idx;
  while Cite.Items.Count > 0 do
  begin
    Obj := Cite.Items.Extract(Cite.Items[0]);
    Section.Content.Insert(Pos, Obj);
    Inc(Pos);
  end;
  while Cite.TextAuthor.Count > 0 do
  begin
    Obj := Cite.TextAuthor.Extract(Cite.TextAuthor[0]);
    Section.Content.Insert(Pos, Obj);
    Inc(Pos);
  end;
  Cite.Free;
  Commit('');
  Result := True;
end;

{ ===================== M3: эпиграфы ===================== }

function TFb2Document.AddEpigraph(Section: TSection): TEpigraph;
begin
  Result := nil;
  if (FBook = nil) or (Section = nil) then
    Exit;
  BeginEdit;
  Result := TEpigraph.Create;
  Result.Items.Add(M3MakeParagraph(''));
  Section.Epigraphs.Add(Result);
  Commit('');
end;

function TFb2Document.DeleteEpigraph(Section: TSection;
  E: TEpigraph): Boolean;
var
  Idx: Integer;
  Obj: TFb2Object;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (E = nil) then
    Exit;
  Idx := Section.Epigraphs.IndexOf(E);
  if Idx < 0 then
    Exit;
  BeginEdit;
  try
    Obj := Section.Epigraphs.Extract(E);
    Obj.Free;
    M3PruneBinaries(FBook);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.MoveEpigraph(Section: TSection; E: TEpigraph;
  Delta: Integer): Boolean;
var
  Idx, NewIdx: Integer;
begin
  Result := False;
  if (FBook = nil) or (Section = nil) or (E = nil) or (Delta = 0) then
    Exit;
  Idx := Section.Epigraphs.IndexOf(E);
  if Idx < 0 then
    Exit;
  NewIdx := Idx + Delta;
  if NewIdx < 0 then
    NewIdx := 0;
  if NewIdx >= Section.Epigraphs.Count then
    NewIdx := Section.Epigraphs.Count - 1;
  if NewIdx = Idx then
    Exit;
  BeginEdit;
  Section.Epigraphs.Extract(E);
  Section.Epigraphs.Insert(NewIdx, E);
  Commit('');
  Result := True;
end;

{ ===================== M3: контейнеры ===================== }

function M3KindAllowed(Container: TFb2Object; const AKind: UnicodeString;
  AAuthor: Boolean): Boolean;
begin
  Result := False;
  if (Container = nil) or AAuthor then
  begin
    if AAuthor then
      Result := ContainerAuthorsList(Container) <> nil;
    Exit;
  end;
  if Container is TSection then
    Result := (AKind = 'p') or (AKind = 'subtitle') or (AKind = 'empty-line') or
      (AKind = 'cite') or (AKind = 'poem') or (AKind = 'table') or
      (AKind = 'image')
  else if Container is TCite then
    Result := (AKind = 'p') or (AKind = 'subtitle') or (AKind = 'empty-line') or
      (AKind = 'poem') or (AKind = 'table')
  else if Container is TEpigraph then
    Result := (AKind = 'p') or (AKind = 'poem') or (AKind = 'cite') or
      (AKind = 'empty-line')
  else if Container is TPoem then
    Result := (AKind = 'stanza') or (AKind = 'subtitle') or
      (AKind = 'epigraph')
  else if Container is TStanza then
    Result := (AKind = 'verse') or (AKind = 'subtitle')
  else if Container is TTitle then
    Result := (AKind = 'p') or (AKind = 'empty-line')
  else if Container is TAnnotation then
    Result := (AKind = 'p') or (AKind = 'poem') or (AKind = 'cite') or
      (AKind = 'subtitle') or (AKind = 'table') or (AKind = 'empty-line');
end;

function M3CreateContainerObj(Container: TFb2Object;
  const AKind: UnicodeString; const AText: UnicodeString): TFb2Object;
begin
  Result := nil;
  if AKind = 'p' then
    Result := M3MakeParagraph(AText)
  else if AKind = 'subtitle' then
    Result := M3MakeSubtitle(AText)
  else if AKind = 'empty-line' then
    Result := TEmptyLine.Create
  else if AKind = 'cite' then
    Result := TCite.Create
  else if AKind = 'epigraph' then
    Result := TEpigraph.Create
  else if AKind = 'poem' then
    Result := TPoem.Create
  else if AKind = 'table' then
    Result := M3MakeDefaultTable
  else if AKind = 'image' then
    Result := TImage.Create
  else if AKind = 'stanza' then
    Result := M3MakeDefaultStanza(AText)
  else if (AKind = 'verse') or (AKind = 'text-author') then
    Result := M3MakeParagraph(AText);
end;

function TFb2Document.AddContainerBlock(Container: TFb2Object;
  const AKind: UnicodeString; AfterItem: TFb2Object;
  const AText: UnicodeString): TFb2Object;
var
  Obj: TFb2Object;
  Author: Boolean;
  St: TStanza;
  List: TFb2ObjectList;
begin
  Result := nil;
  if (FBook = nil) or (Container = nil) then
    Exit;
  Author := AKind = 'text-author';
  if not M3KindAllowed(Container, AKind, Author) then
    Exit;
  BeginEdit;
  try
    Obj := M3CreateContainerObj(Container, AKind, AText);
    if Obj = nil then
    begin
      Rollback;
      Exit;
    end;
    if Author then
      M3InsertAfter(ContainerAuthorsList(Container), Obj, AfterItem)
    else if Container is TSection then
    begin
      if not M3InsertBlockInternal(Container as TSection, Obj, AfterItem) then
      begin
        Obj.Free;
        Rollback;
        Exit;
      end;
    end
    else if Container is TStanza then
    begin
      St := TStanza(Container);
      if AKind = 'subtitle' then
      begin
        FreeAndNil(St.Subtitle);
        St.Subtitle := TSubtitle(Obj);
      end
      else
        M3InsertAfter(St.Verses, Obj, AfterItem);
    end
    else if (Container is TPoem) and (AKind = 'epigraph') then
    begin
      if AText <> '' then
        TEpigraph(Obj).Items.Add(M3MakeParagraph(AText));
      TPoem(Container).Epigraphs.Add(Obj);
    end
    else
    begin
      List := ContainerItemsList(Container);
      M3InsertAfter(List, Obj, AfterItem);
    end;
    Commit('');
    Result := Obj;
  except
    Rollback;
    raise;
  end;
end;

{ ===================== M3: правка контейнеров ===================== }

function M3FindListItem(List: TFb2ObjectList; Item: TFb2Object): Integer;
begin
  if (List = nil) or (Item = nil) then
    Result := -1
  else
    Result := List.IndexOf(Item);
end;

function TFb2Document.DeleteContainerItem(Container: TFb2Object;
  Item: TFb2Object): Boolean;
var
  List, Authors: TFb2ObjectList;
  Idx, I, StanzaCount: Integer;
  Obj: TFb2Object;
begin
  Result := False;
  if (FBook = nil) or (Container = nil) or (Item = nil) then
    Exit;
  Authors := ContainerAuthorsList(Container);
  if (Authors <> nil) and (Authors.IndexOf(Item) >= 0) then
  begin
    BeginEdit;
    Obj := Authors.Extract(Item);
    Obj.Free;
    Commit('');
    Exit(True);
  end;
  if (Container is TPoem) and (Item is TEpigraph) then
  begin
    if TPoem(Container).Epigraphs.IndexOf(Item) >= 0 then
    begin
      BeginEdit;
      Obj := TPoem(Container).Epigraphs.Extract(Item);
      Obj.Free;
      M3PruneBinaries(FBook);
      Commit('');
      Exit(True);
    end;
  end;
  if (Container is TStanza) and (Item = TStanza(Container).Subtitle) then
  begin
    BeginEdit;
    FreeAndNil(TStanza(Container).Subtitle);
    Commit('');
    Exit(True);
  end;
  List := ContainerItemsList(Container);
  Idx := M3FindListItem(List, Item);
  if Idx < 0 then
    Exit;
  if (Container is TStanza) and (List.Count <= 1) then
    Exit; { stanza: v+ }
  if (Container is TPoem) and (Item is TStanza) then
  begin
    StanzaCount := 0;
    for I := 0 to List.Count - 1 do
      if List[I] is TStanza then
        Inc(StanzaCount);
    if StanzaCount <= 1 then
      Exit; { poem: choice(subtitle|stanza)+ }
  end;
  BeginEdit;
  try
    Obj := List.Extract(Item);
    Obj.Free;
    M3PruneBinaries(FBook);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.MoveContainerItem(Container: TFb2Object;
  Item: TFb2Object; Delta: Integer): Boolean;
var
  List: TFb2ObjectList;
  Idx, NewIdx: Integer;
begin
  Result := False;
  if (FBook = nil) or (Container = nil) or (Item = nil) or (Delta = 0) then
    Exit;
  List := ContainerItemsList(Container);
  Idx := M3FindListItem(List, Item);
  if (Idx < 0) and (Container is TPoem) then
  begin
    List := TPoem(Container).Epigraphs;
    Idx := M3FindListItem(List, Item);
  end;
  if Idx < 0 then
  begin
    List := ContainerAuthorsList(Container);
    Idx := M3FindListItem(List, Item);
  end;
  if Idx < 0 then
    Exit;
  NewIdx := Idx + Delta;
  if NewIdx < 0 then
    NewIdx := 0;
  if NewIdx >= List.Count then
    NewIdx := List.Count - 1;
  if NewIdx = Idx then
    Exit;
  BeginEdit;
  List.Extract(Item);
  List.Insert(NewIdx, Item);
  Commit('');
  Result := True;
end;

procedure TFb2Document.SetContainerTextAuthors(Container: TFb2Object;
  const ALines: UnicodeString);
var
  Authors: TFb2ObjectList;
  Lines: TTextList;
  I: Integer;
  Same: Boolean;
  Obj: TFb2Object;
begin
  Authors := ContainerAuthorsList(Container);
  if (FBook = nil) or (Authors = nil) then
    Exit;
  Lines := TTextList.Create;
  try
    M3SplitLines(ALines, Lines, False);
    Same := Lines.Count = Authors.Count;
    if Same then
      for I := 0 to Lines.Count - 1 do
        if not (Authors[I] is TParagraph) or
           (InlineText(TParagraph(Authors[I]).Content) <> Lines[I]) then
        begin
          Same := False;
          Break;
        end;
    if Same then
      Exit;
    BeginEdit;
    while Authors.Count > 0 do
    begin
      Obj := Authors.Extract(Authors[0]);
      Obj.Free;
    end;
    for I := 0 to Lines.Count - 1 do
      Authors.Add(M3MakeParagraph(Lines[I]));
    Commit('');
  finally
    Lines.Free;
  end;
end;

function M3TitlePlain(T: TTitle): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  if T = nil then
    Exit;
  for I := 0 to T.Items.Count - 1 do
    if T.Items[I] is TParagraph then
    begin
      if Result <> '' then
        Result := Result + ' / ';
      Result := Result + InlineText(TParagraph(T.Items[I]).Content);
    end;
end;

procedure TFb2Document.SetPoemTitle(P: TPoem; const ATitle: UnicodeString);
var
  OldTitle: TTitle;
begin
  if (FBook = nil) or (P = nil) then
    Exit;
  if M3TitlePlain(P.Title) = ATitle then
    Exit;
  BeginEdit;
  if ATitle = '' then
    FreeAndNil(P.Title)
  else if (P.Title <> nil) and (P.Title.Items.Count = 1) and
          (P.Title.Items[0] is TParagraph) then
    InlineSetText(TParagraph(P.Title.Items[0]).Content, ATitle)
  else
  begin
    OldTitle := P.Title;
    P.Title := TTitle.Create;
    P.Title.Items.Add(M3MakeParagraph(ATitle));
    OldTitle.Free;
  end;
  Commit('');
end;

procedure TFb2Document.SetPoemDate(P: TPoem;
  const AValue, ADateValue: UnicodeString);
var
  Same: Boolean;
begin
  if (FBook = nil) or (P = nil) then
    Exit;
  if P.Date = nil then
    Same := (AValue = '') and (ADateValue = '')
  else
    Same := (P.Date.Value = AValue) and (P.Date.DateValue = ADateValue);
  if Same then
    Exit;
  BeginEdit;
  if (AValue = '') and (ADateValue = '') then
    FreeAndNil(P.Date)
  else
  begin
    if P.Date = nil then
      P.Date := TDateField.Create;
    P.Date.Value := AValue;
    P.Date.DateValue := ADateValue;
  end;
  Commit('');
end;

procedure TFb2Document.SetStanzaVerses(S: TStanza;
  const ALines: UnicodeString);
var
  Lines: TTextList;
  I: Integer;
  Same: Boolean;
  Obj: TFb2Object;
begin
  if (FBook = nil) or (S = nil) then
    Exit;
  Lines := TTextList.Create;
  try
    M3SplitLines(ALines, Lines, True);
    while (Lines.Count > 1) and (Lines[Lines.Count - 1] = '') do
      Lines.Delete(Lines.Count - 1);
    if Lines.Count = 0 then
      Lines.Add('');
    Same := Lines.Count = S.Verses.Count;
    if Same then
      for I := 0 to Lines.Count - 1 do
        if not (S.Verses[I] is TParagraph) or
           (InlineText(TParagraph(S.Verses[I]).Content) <> Lines[I]) then
        begin
          Same := False;
          Break;
        end;
    if Same then
      Exit;
    BeginEdit;
    for I := 0 to Lines.Count - 1 do
      if I < S.Verses.Count then
      begin
        if S.Verses[I] is TParagraph then
          InlineSetText(TParagraph(S.Verses[I]).Content, Lines[I]);
      end
      else
        S.Verses.Add(M3MakeParagraph(Lines[I]));
    while S.Verses.Count > Lines.Count do
    begin
      Obj := S.Verses.Extract(S.Verses[S.Verses.Count - 1]);
      Obj.Free;
    end;
    if S.Verses.Count = 0 then
      S.Verses.Add(M3MakeParagraph(''));
    Commit('');
  finally
    Lines.Free;
  end;
end;

{ ===================== M3: таблицы и картинки ===================== }

procedure TFb2Document.SetTableSize(T: TTable; ARows, ACols: Integer);
var
  R: Integer;
  Row: TTableRow;
  Changed: Boolean;
  Obj: TFb2Object;
begin
  if (FBook = nil) or (T = nil) then
    Exit;
  if ARows < 1 then
    ARows := 1;
  if ACols < 1 then
    ACols := 1;
  Changed := T.Rows.Count <> ARows;
  if not Changed then
    for R := 0 to T.Rows.Count - 1 do
      if (T.Rows[R] is TTableRow) and
         (TTableRow(T.Rows[R]).Cells.Count <> ACols) then
      begin
        Changed := True;
        Break;
      end;
  if not Changed then
    Exit;
  BeginEdit;
  while T.Rows.Count > ARows do
  begin
    Obj := T.Rows.Extract(T.Rows[T.Rows.Count - 1]);
    Obj.Free;
  end;
  while T.Rows.Count < ARows do
    T.Rows.Add(TTableRow.Create);
  for R := 0 to T.Rows.Count - 1 do
  begin
    if not (T.Rows[R] is TTableRow) then
      Continue;
    Row := TTableRow(T.Rows[R]);
    while Row.Cells.Count > ACols do
    begin
      Obj := Row.Cells.Extract(Row.Cells[Row.Cells.Count - 1]);
      Obj.Free;
    end;
    while Row.Cells.Count < ACols do
      Row.Cells.Add(M3MakeCell);
  end;
  Commit('');
end;

procedure TFb2Document.SetTableCellText(Cell: TTableCell;
  const AText: UnicodeString);
begin
  if (FBook = nil) or (Cell = nil) then
    Exit;
  if InlineText(Cell.Children) = AText then
    Exit;
  BeginEdit;
  InlineSetText(Cell.Children, AText);
  Commit('');
end;

procedure TFb2Document.SetTableHeaderRow(T: TTable; AHeader: Boolean);
var
  C: Integer;
  Row: TTableRow;
  Same: Boolean;
begin
  if (FBook = nil) or (T = nil) or (T.Rows.Count = 0) or
     not (T.Rows[0] is TTableRow) then
    Exit;
  Row := TTableRow(T.Rows[0]);
  Same := True;
  for C := 0 to Row.Cells.Count - 1 do
    if (Row.Cells[C] is TTableCell) and
       (TTableCell(Row.Cells[C]).IsHeader <> AHeader) then
    begin
      Same := False;
      Break;
    end;
  if Same then
    Exit;
  BeginEdit;
  for C := 0 to Row.Cells.Count - 1 do
    if Row.Cells[C] is TTableCell then
      TTableCell(Row.Cells[C]).IsHeader := AHeader;
  Commit('');
end;

procedure TFb2Document.SetImageAttrs(Img: TImage;
  const AHref, AAlt, ATitle: UnicodeString);
begin
  if (FBook = nil) or (Img = nil) then
    Exit;
  if (Img.Href = AHref) and (Img.Alt = AAlt) and (Img.Title = ATitle) then
    Exit;
  BeginEdit;
  Img.Href := AHref;
  Img.Alt := AAlt;
  Img.Title := ATitle;
  Commit('');
end;

function M3Base64Encode(const Data: TBytes): UnicodeString;
const
  Tbl: array[0..63] of AnsiChar =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
var
  I, Len: Integer;
  B0, B1, B2: Byte;
  OutBytes: TBytes;
  J: Integer;
begin
  Len := Length(Data);
  SetLength(OutBytes, ((Len + 2) div 3) * 4);
  I := 0;
  J := 0;
  while I < Len do
  begin
    B0 := Data[I];
    B1 := 0;
    B2 := 0;
    if I + 1 < Len then
      B1 := Data[I + 1];
    if I + 2 < Len then
      B2 := Data[I + 2];
    OutBytes[J] := Ord(Tbl[(B0 shr 2)]);
    OutBytes[J + 1] := Ord(Tbl[((B0 and 3) shl 4) or (B1 shr 4)]);
    if I + 1 < Len then
      OutBytes[J + 2] := Ord(Tbl[((B1 and 15) shl 2) or (B2 shr 6)])
    else
      OutBytes[J + 2] := Ord('=');
    if I + 2 < Len then
      OutBytes[J + 3] := Ord(Tbl[B2 and 63])
    else
      OutBytes[J + 3] := Ord('=');
    Inc(J, 4);
    Inc(I, 3);
  end;
  Result := '';
  if Length(OutBytes) > 0 then
  begin
    SetLength(Result, Length(OutBytes));
    for I := 0 to High(OutBytes) do
      Result[I + 1] := WideChar(OutBytes[I]);
  end;
end;

function M3UniqueId(Book: TFictionBook; const APrefix: UnicodeString): UnicodeString;
var
  Ids: TTextList;
  Prefix: UnicodeString;
  N: Integer;
begin
  Prefix := APrefix;
  if Prefix = '' then
    Prefix := 'id';
  Ids := TTextList.Create;
  try
    CollectBookIds(Book, Ids);
    N := 1;
    repeat
      Result := Prefix + '-' + IntToStr(N);
      if not M3TextListHas(Ids, Result) then
        Exit;
      Inc(N);
    until False;
  finally
    Ids.Free;
  end;
end;

function TFb2Document.UniqueId(const APrefix: UnicodeString): UnicodeString;
begin
  Result := M3UniqueId(FBook, APrefix);
end;

function TFb2Document.AddImageFromFile(const AFileName: UnicodeString;
  out AHref, ABinaryId: UnicodeString): Boolean;
var
  FS: TFileStream;
  Data: TBytes;
  Media, Ext, Id: UnicodeString;
  B: TBinary;
begin
  Result := False;
  AHref := '';
  ABinaryId := '';
  if (FBook = nil) or (AFileName = '') then
    Exit;
  try
    FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size <= 0 then
        Exit;
      SetLength(Data, FS.Size);
      FS.ReadBuffer(Data[0], FS.Size);
    finally
      FS.Free;
    end;
  except
    Exit;
  end;
  Media := DetectImageType(Data, Ext);
  BeginEdit;
  Id := M3UniqueId(FBook, 'img');
  B := TBinary.Create;
  B.Id := Id;
  B.ContentType := Media;
  B.Data := M3Base64Encode(Data);
  FBook.Binaries.Add(B);
  Commit('');
  AHref := '#' + Id;
  ABinaryId := Id;
  Result := True;
end;

{ ===================== M3: сноски и нормализация ===================== }

function FindNotesBody(Book: TFictionBook): TBody;
var
  I: Integer;
  B: TBody;
begin
  Result := nil;
  if Book = nil then
    Exit;
  for I := 0 to Book.Bodies.Count - 1 do
    if Book.Bodies[I] is TBody then
    begin
      B := TBody(Book.Bodies[I]);
      if (B.Name = 'notes') or (B.Name = 'footnotes') then
        Exit(B);
    end;
end;

function TFb2Document.InsertNoteLink(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const ANoteText: UnicodeString; out ANoteId: UnicodeString;
  out ANoteSection: TSection): Boolean;
var
  Body: TBody;
  T: TTitle;
  P: TParagraph;
  Sec: TSection;
  Id: UnicodeString;
  Num: Integer;
begin
  Result := False;
  ANoteId := '';
  ANoteSection := nil;
  if (FBook = nil) or (Nodes = nil) or (Len <= 0) or (Pos < 0) then
    Exit;
  BeginEdit;
  try
    Body := FindNotesBody(FBook);
    if Body = nil then
    begin
      Body := TBody.Create;
      Body.Name := 'notes';
      T := TTitle.Create;
      P := M3MakeParagraph('Примечания');
      T.Items.Add(P);
      Body.Title := T;
      FBook.Bodies.Add(Body);
    end;
    Num := Body.Sections.Count + 1;
    Id := M3UniqueId(FBook, 'note');
    Sec := TSection.Create;
    Sec.Id := Id;
    T := TTitle.Create;
    P := M3MakeParagraph(IntToStr(Num));
    T.Items.Add(P);
    Sec.Title := T;
    P := M3MakeParagraph(ANoteText);
    Sec.Content.Add(P);
    Body.Sections.Add(Sec);
    InlineApplyStyle(Nodes, Pos, Len, 'a', '', '#' + Id, 'note', '', '');
    Commit('');
    ANoteId := Id;
    ANoteSection := Sec;
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function M3HasUnusedBinaries(Book: TFictionBook): Boolean;
var
  Used: TTextList;
  I: Integer;
begin
  Result := False;
  if (Book = nil) or (Book.Binaries.Count = 0) then
    Exit;
  Used := TTextList.Create;
  try
    CollectUsedBinaryIds(Book, Used);
    for I := 0 to Book.Binaries.Count - 1 do
      if (Book.Binaries[I] is TBinary) and
         not M3TextListHas(Used, TBinary(Book.Binaries[I]).Id) then
        Exit(True);
  finally
    Used.Free;
  end;
end;

function TFb2Document.PruneUnusedBinaries: Integer;
begin
  Result := 0;
  if FBook = nil then
    Exit;
  if not M3HasUnusedBinaries(FBook) then
    Exit;
  BeginEdit;
  Result := M3PruneBinaries(FBook);
  Commit('');
end;

function M3MixedCountSection(S: TSection): Integer;
var
  I: Integer;
begin
  Result := 0;
  if S = nil then
    Exit;
  if SectionIsMixed(S) then
    Inc(Result);
  for I := 0 to S.Sections.Count - 1 do
    if S.Sections[I] is TSection then
      Inc(Result, M3MixedCountSection(TSection(S.Sections[I])));
end;

function M3MixedCountBook(Book: TFictionBook): Integer;
var
  I, J: Integer;
  Body: TBody;
begin
  Result := 0;
  if Book = nil then
    Exit;
  for I := 0 to Book.Bodies.Count - 1 do
    if Book.Bodies[I] is TBody then
    begin
      Body := TBody(Book.Bodies[I]);
      for J := 0 to Body.Sections.Count - 1 do
        if Body.Sections[J] is TSection then
          Inc(Result, M3MixedCountSection(TSection(Body.Sections[J])));
    end;
end;

procedure M3FixMixedSection(S: TSection);
var
  I: Integer;
begin
  if S = nil then
    Exit;
  if SectionIsMixed(S) then
    WrapSectionContent(S);
  for I := 0 to S.Sections.Count - 1 do
    if S.Sections[I] is TSection then
      M3FixMixedSection(TSection(S.Sections[I]));
end;

function TFb2Document.NormalizeForSave: Integer;
var
  I, J: Integer;
  Body: TBody;
begin
  Result := 0;
  if FBook = nil then
    Exit;
  Result := M3MixedCountBook(FBook);
  if Result = 0 then
    Exit;
  BeginEdit;
  try
    for I := 0 to FBook.Bodies.Count - 1 do
      if FBook.Bodies[I] is TBody then
      begin
        Body := TBody(FBook.Bodies[I]);
        for J := 0 to Body.Sections.Count - 1 do
          if Body.Sections[J] is TSection then
            M3FixMixedSection(TSection(Body.Sections[J]));
      end;
    Commit('');
  except
    Rollback;
    raise;
  end;
end;

{ ===================== M3: секции ===================== }

{ Принудительно обернуть контент секции в анонимную подсекцию, даже если
  подсекций ещё не было (для добавления/вложения подсекции). }
function M3WrapContentForce(Section: TSection): TSection;
var
  W: TSection;
begin
  Result := nil;
  if (Section = nil) or (Section.Content.Count = 0) then
    Exit;
  if Section.Sections.Count > 0 then
    Exit(WrapSectionContent(Section));
  W := TSection.Create;
  while Section.Content.Count > 0 do
    W.Content.Add(Section.Content.Extract(Section.Content[0]));
  Section.Sections.Add(W);
  Result := W;
end;

function M3FindSectionList(Sections: TFb2ObjectList; Target: TSection;
  out DirectParent: TSection): TFb2ObjectList;
var
  I: Integer;
  S: TSection;
  L: TFb2ObjectList;
  SubParent: TSection;
begin
  Result := nil;
  DirectParent := nil;
  if Sections = nil then
    Exit;
  for I := 0 to Sections.Count - 1 do
    if Sections[I] = Target then
      Exit(Sections);
  for I := 0 to Sections.Count - 1 do
    if Sections[I] is TSection then
    begin
      S := TSection(Sections[I]);
      L := M3FindSectionList(S.Sections, Target, SubParent);
      if L <> nil then
      begin
        if SubParent = nil then
          DirectParent := S
        else
          DirectParent := SubParent;
        Exit(L);
      end;
    end;
end;

function M3FindSectionContainer(Body: TBody; Section: TSection;
  out DirectParent: TSection): TFb2ObjectList;
begin
  Result := nil;
  DirectParent := nil;
  if (Body = nil) or (Section = nil) then
    Exit;
  Result := M3FindSectionList(Body.Sections, Section, DirectParent);
end;

function TFb2Document.AddSection(Body: TBody; ParentSection: TSection;
  AfterSection: TSection): TSection;
var
  Container: TFb2ObjectList;
  NewSec: TSection;
  T: TTitle;
  Idx: Integer;
begin
  Result := nil;
  if (FBook = nil) or (Body = nil) then
    Exit;
  BeginEdit;
  try
    if ParentSection <> nil then
    begin
      if ParentSection.Content.Count > 0 then
        M3WrapContentForce(ParentSection);
      Container := ParentSection.Sections;
    end
    else
      Container := Body.Sections;
    NewSec := TSection.Create;
    T := TTitle.Create;
    T.Items.Add(M3MakeParagraph('Новая глава'));
    NewSec.Title := T;
    if AfterSection <> nil then
    begin
      Idx := Container.IndexOf(AfterSection);
      if Idx >= 0 then
        Container.Insert(Idx + 1, NewSec)
      else
        Container.Add(NewSec);
    end
    else
      Container.Add(NewSec);
    Commit('');
    Result := NewSec;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.DeleteSection(Body: TBody;
  Section: TSection): Boolean;
var
  Container: TFb2ObjectList;
  Parent: TSection;
  Obj: TFb2Object;
begin
  Result := False;
  if (FBook = nil) or (Body = nil) or (Section = nil) then
    Exit;
  Container := M3FindSectionContainer(Body, Section, Parent);
  if Container = nil then
    Exit;
  if (Container = Body.Sections) and (Body.Sections.Count <= 1) then
    Exit; { body: section+ }
  BeginEdit;
  try
    Obj := Container.Extract(Section);
    Obj.Free;
    M3PruneBinaries(FBook);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.MoveSection(Body: TBody; Section: TSection;
  Delta: Integer): Boolean;
var
  Container: TFb2ObjectList;
  Parent: TSection;
  Idx, NewIdx: Integer;
begin
  Result := False;
  if (FBook = nil) or (Body = nil) or (Section = nil) or (Delta = 0) then
    Exit;
  Container := M3FindSectionContainer(Body, Section, Parent);
  if Container = nil then
    Exit;
  Idx := Container.IndexOf(Section);
  NewIdx := Idx + Delta;
  if NewIdx < 0 then
    NewIdx := 0;
  if NewIdx >= Container.Count then
    NewIdx := Container.Count - 1;
  if NewIdx = Idx then
    Exit;
  BeginEdit;
  Container.Extract(Section);
  Container.Insert(NewIdx, Section);
  Commit('');
  Result := True;
end;

function TFb2Document.IndentSection(Body: TBody;
  Section: TSection): Boolean;
var
  Container: TFb2ObjectList;
  Parent: TSection;
  Idx: Integer;
  Prev: TSection;
begin
  Result := False;
  if (FBook = nil) or (Body = nil) or (Section = nil) then
    Exit;
  Container := M3FindSectionContainer(Body, Section, Parent);
  if Container = nil then
    Exit;
  Idx := Container.IndexOf(Section);
  if Idx <= 0 then
    Exit;
  if not (Container[Idx - 1] is TSection) then
    Exit;
  Prev := TSection(Container[Idx - 1]);
  BeginEdit;
  try
    if Prev.Content.Count > 0 then
      M3WrapContentForce(Prev);
    Container.Extract(Section);
    Prev.Sections.Add(Section);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.OutdentSection(Body: TBody;
  Section: TSection): Boolean;
var
  Container, GrandContainer: TFb2ObjectList;
  Parent, GrandParent: TSection;
  ParentIdx: Integer;
begin
  Result := False;
  if (FBook = nil) or (Body = nil) or (Section = nil) then
    Exit;
  Container := M3FindSectionContainer(Body, Section, Parent);
  if (Container = nil) or (Parent = nil) then
    Exit;
  GrandContainer := M3FindSectionContainer(Body, Parent, GrandParent);
  if GrandContainer = nil then
    Exit;
  if Parent.Sections.IndexOf(Section) < 0 then
    Exit;
  BeginEdit;
  try
    Parent.Sections.Extract(Section);
    ParentIdx := GrandContainer.IndexOf(Parent);
    if ParentIdx >= 0 then
      GrandContainer.Insert(ParentIdx + 1, Section)
    else
      GrandContainer.Add(Section);
    if SectionIsMixed(Parent) then
      WrapSectionContent(Parent);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

{ ===================== M4: поиск и замена ===================== }

function M4Lower(const S: UnicodeString): UnicodeString;
var
  I: Integer;
  C: WideChar;
begin
  Result := S;
  for I := 1 to Length(Result) do
  begin
    C := Result[I];
    if (C >= 'A') and (C <= 'Z') then
      Result[I] := WideChar(Ord(C) + 32)
    else if (C >= #$0410) and (C <= #$042F) then
      Result[I] := WideChar(Ord(C) + 32)
    else if C = #$0401 then
      Result[I] := #$0451;
  end;
end;

function M4Context(const Txt: UnicodeString; Pos, Len: Integer): UnicodeString;
var
  A, B: Integer;
begin
  A := Pos - 25;
  if A < 0 then
    A := 0;
  B := Pos + Len + 25;
  if B > Length(Txt) then
    B := Length(Txt);
  Result := Copy(Txt, A + 1, B - A);
  if A > 0 then
    Result := '…' + Result;
  if B < Length(Txt) then
    Result := Result + '…';
  if Length(Result) > 120 then
    Result := Copy(Result, 1, 120) + '…';
end;

procedure M4AddMatch(var Matches: TFb2SearchMatches; Section: TSection;
  Block: TFb2Object; Nodes: TFb2ObjectList; Pos, Len: Integer;
  InTitle: Boolean; const Context: UnicodeString);
var
  N: Integer;
begin
  N := Length(Matches);
  SetLength(Matches, N + 1);
  Matches[N].Section := Section;
  Matches[N].Block := Block;
  Matches[N].Nodes := Nodes;
  Matches[N].Pos := Pos;
  Matches[N].Len := Len;
  Matches[N].InTitle := InTitle;
  Matches[N].Context := Context;
end;

procedure M4SearchInline(Nodes: TFb2ObjectList; Section: TSection;
  Block: TFb2Object; InTitle: Boolean; const Query, LowerQuery: UnicodeString;
  CaseSensitive: Boolean; var Matches: TFb2SearchMatches);
var
  Txt, Hay, Needle: UnicodeString;
  Pos, Found: Integer;
begin
  if (Nodes = nil) or (Query = '') then
    Exit;
  Txt := InlineText(Nodes);
  if Txt = '' then
    Exit;
  if CaseSensitive then
  begin
    Hay := Txt;
    Needle := Query;
  end
  else
  begin
    Hay := M4Lower(Txt);
    Needle := LowerQuery;
  end;
  Pos := 1;
  while Pos <= Length(Hay) do
  begin
    Found := PosEx(Needle, Hay, Pos);
    if Found = 0 then
      Break;
    M4AddMatch(Matches, Section, Block, Nodes, Found - 1, Length(Query),
      InTitle, M4Context(Txt, Found - 1, Length(Query)));
    Pos := Found + Length(Needle);
  end;
end;

procedure M4SearchTitle(Title: TTitle; Section: TSection; Block: TFb2Object;
  InTitle: Boolean; const Query, LowerQuery: UnicodeString;
  CaseSensitive: Boolean; var Matches: TFb2SearchMatches);
var
  I: Integer;
begin
  if Title = nil then
    Exit;
  for I := 0 to Title.Items.Count - 1 do
    if Title.Items[I] is TParagraph then
      M4SearchInline(TParagraph(Title.Items[I]).Content, Section, Block,
        InTitle, Query, LowerQuery, CaseSensitive, Matches);
end;

procedure M4SearchBlock(Block: TFb2Object; Section: TSection;
  TopBlock: TFb2Object; const Query, LowerQuery: UnicodeString;
  CaseSensitive: Boolean; var Matches: TFb2SearchMatches);
var
  I, J: Integer;
  P: TPoem;
  C: TCite;
  E: TEpigraph;
  T: TTable;
  St: TStanza;
  Row: TTableRow;
  Cell: TTableCell;
  A: TAnnotation;
begin
  if Block = nil then
    Exit;
  if Block is TParagraph then
    M4SearchInline(TParagraph(Block).Content, Section, TopBlock, False,
      Query, LowerQuery, CaseSensitive, Matches)
  else if Block is TSubtitle then
    M4SearchInline(TSubtitle(Block).Content, Section, TopBlock, False,
      Query, LowerQuery, CaseSensitive, Matches)
  else if Block is TTitle then
    M4SearchTitle(TTitle(Block), Section, TopBlock, False, Query, LowerQuery,
      CaseSensitive, Matches)
  else if Block is TCite then
  begin
    C := TCite(Block);
    for I := 0 to C.Items.Count - 1 do
      M4SearchBlock(C.Items[I], Section, TopBlock, Query, LowerQuery,
        CaseSensitive, Matches);
    for I := 0 to C.TextAuthor.Count - 1 do
      if C.TextAuthor[I] is TParagraph then
        M4SearchInline(TParagraph(C.TextAuthor[I]).Content, Section, TopBlock,
          False, Query, LowerQuery, CaseSensitive, Matches);
  end
  else if Block is TEpigraph then
  begin
    E := TEpigraph(Block);
    for I := 0 to E.Items.Count - 1 do
      M4SearchBlock(E.Items[I], Section, TopBlock, Query, LowerQuery,
        CaseSensitive, Matches);
    for I := 0 to E.TextAuthor.Count - 1 do
      if E.TextAuthor[I] is TParagraph then
        M4SearchInline(TParagraph(E.TextAuthor[I]).Content, Section, TopBlock,
          False, Query, LowerQuery, CaseSensitive, Matches);
  end
  else if Block is TPoem then
  begin
    P := TPoem(Block);
    M4SearchTitle(P.Title, Section, TopBlock, False, Query, LowerQuery,
      CaseSensitive, Matches);
    for I := 0 to P.Epigraphs.Count - 1 do
      M4SearchBlock(P.Epigraphs[I], Section, TopBlock, Query, LowerQuery,
        CaseSensitive, Matches);
    for I := 0 to P.Items.Count - 1 do
    begin
      if P.Items[I] is TStanza then
      begin
        St := TStanza(P.Items[I]);
        M4SearchTitle(St.Title, Section, TopBlock, False, Query, LowerQuery,
          CaseSensitive, Matches);
        if St.Subtitle <> nil then
          M4SearchInline(St.Subtitle.Content, Section, TopBlock, False,
            Query, LowerQuery, CaseSensitive, Matches);
        for J := 0 to St.Verses.Count - 1 do
          if St.Verses[J] is TParagraph then
            M4SearchInline(TParagraph(St.Verses[J]).Content, Section, TopBlock,
              False, Query, LowerQuery, CaseSensitive, Matches);
      end
      else if P.Items[I] is TSubtitle then
        M4SearchInline(TSubtitle(P.Items[I]).Content, Section, TopBlock, False,
          Query, LowerQuery, CaseSensitive, Matches);
    end;
    for I := 0 to P.TextAuthor.Count - 1 do
      if P.TextAuthor[I] is TParagraph then
        M4SearchInline(TParagraph(P.TextAuthor[I]).Content, Section, TopBlock,
          False, Query, LowerQuery, CaseSensitive, Matches);
  end
  else if Block is TTable then
  begin
    T := TTable(Block);
    for I := 0 to T.Rows.Count - 1 do
      if T.Rows[I] is TTableRow then
      begin
        Row := TTableRow(T.Rows[I]);
        for J := 0 to Row.Cells.Count - 1 do
          if Row.Cells[J] is TTableCell then
          begin
            Cell := TTableCell(Row.Cells[J]);
            M4SearchInline(Cell.Children, Section, TopBlock, False, Query,
              LowerQuery, CaseSensitive, Matches);
          end;
      end;
  end
  else if Block is TAnnotation then
  begin
    A := TAnnotation(Block);
    for I := 0 to A.Items.Count - 1 do
      M4SearchBlock(A.Items[I], Section, TopBlock, Query, LowerQuery,
        CaseSensitive, Matches);
  end;
end;

procedure M4SearchSection(Section: TSection; const Query, LowerQuery: UnicodeString;
  CaseSensitive: Boolean; var Matches: TFb2SearchMatches);
var
  I: Integer;
begin
  if Section = nil then
    Exit;
  M4SearchTitle(Section.Title, Section, nil, True, Query, LowerQuery,
    CaseSensitive, Matches);
  for I := 0 to Section.Epigraphs.Count - 1 do
    if Section.Epigraphs[I] is TEpigraph then
      M4SearchBlock(Section.Epigraphs[I], Section, Section.Epigraphs[I],
        Query, LowerQuery, CaseSensitive, Matches);
  for I := 0 to Section.Content.Count - 1 do
    M4SearchBlock(Section.Content[I], Section, Section.Content[I],
      Query, LowerQuery, CaseSensitive, Matches);
  for I := 0 to Section.Sections.Count - 1 do
    if Section.Sections[I] is TSection then
      M4SearchSection(TSection(Section.Sections[I]), Query, LowerQuery,
        CaseSensitive, Matches);
end;

function TFb2Document.FindAll(const AQuery: UnicodeString;
  ACaseSensitive: Boolean): TFb2SearchMatches;
var
  LowerQuery: UnicodeString;
  I, J: Integer;
  Body: TBody;
begin
  Result := nil;
  if (FBook = nil) or (AQuery = '') then
    Exit;
  if ACaseSensitive then
    LowerQuery := ''
  else
    LowerQuery := M4Lower(AQuery);
  for I := 0 to FBook.Bodies.Count - 1 do
    if FBook.Bodies[I] is TBody then
    begin
      Body := TBody(FBook.Bodies[I]);
      for J := 0 to Body.Sections.Count - 1 do
        if Body.Sections[J] is TSection then
          M4SearchSection(TSection(Body.Sections[J]), AQuery, LowerQuery,
            ACaseSensitive, Result);
    end;
end;

function TFb2Document.ReplaceRange(Nodes: TFb2ObjectList; Pos, Len: Integer;
  const AReplacement: UnicodeString; const AMergeKey: UnicodeString): Boolean;
begin
  Result := False;
  if (FBook = nil) or (Nodes = nil) or (Pos < 0) or (Len <= 0) then
    Exit;
  if Pos + Len > InlineLength(Nodes) then
    Exit;
  BeginEdit;
  try
    InlineReplaceRange(Nodes, Pos, Len, AReplacement);
    Commit(AMergeKey);
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.ReplaceAll(const AQuery, AReplacement: UnicodeString;
  ACaseSensitive: Boolean): Integer;
var
  Matches: TFb2SearchMatches;
  I: Integer;
begin
  Result := 0;
  if (FBook = nil) or (AQuery = '') then
    Exit;
  Matches := FindAll(AQuery, ACaseSensitive);
  if Length(Matches) = 0 then
    Exit;
  BeginEdit;
  try
    { С конца: смещения ещё не обработанных вхождений не сдвигаются. }
    for I := High(Matches) downto Low(Matches) do
    begin
      if Matches[I].Pos + Matches[I].Len <= InlineLength(Matches[I].Nodes) then
      begin
        InlineReplaceRange(Matches[I].Nodes, Matches[I].Pos, Matches[I].Len,
          AReplacement);
        Inc(Result);
      end;
    end;
    if Result > 0 then
      Commit('')
    else
      Rollback;
  except
    Rollback;
    raise;
  end;
end;

{ ===================== M4: новая книга, обложка, секции ===================== }

function TFb2Document.NewBook(const ATitle, AAuthor: UnicodeString): Boolean;
var
  B: TFictionBook;
  D: TDescription;
  TI: TTitleInfo;
  DI: TDocumentInfo;
  A: TAuthor;
  G: TGenre;
  Txt: TTextField;
  Dt: TDateField;
  Body: TBody;
  Sec: TSection;
  P: TParagraph;
  TitleText: UnicodeString;
begin
  Result := False;
  TitleText := Trim(ATitle);
  if TitleText = '' then
    TitleText := 'Новая книга';
  B := TFictionBook.Create;
  try
    D := TDescription.Create;
    B.Description := D;
    TI := TTitleInfo.Create;
    D.TitleInfo := TI;
    G := TGenre.Create;
    G.Value := 'prose';
    G.Match := 100;
    TI.Genres.Add(G);
    A := TAuthor.Create;
    if Trim(AAuthor) <> '' then
      A.FirstName := Trim(AAuthor)
    else
      A.Nickname := 'Автор';
    TI.Authors.Add(A);
    Txt := TTextField.Create;
    Txt.Value := TitleText;
    TI.BookTitle := Txt;
    TI.Lang := 'ru';

    DI := TDocumentInfo.Create;
    D.DocumentInfo := DI;
    A := TAuthor.Create;
    A.Nickname := 'pyFB2';
    DI.Authors.Add(A);
    Dt := TDateField.Create;
    Dt.Value := FormatDateTime('yyyy-mm-dd', Now);
    Dt.DateValue := Dt.Value;
    DI.Date := Dt;
    DI.Id := 'new-' + FormatDateTime('yyyymmdd-hhnnss', Now);
    DI.Version := 1.0;
    DI.HasVersion := True;

    Body := TBody.Create;
    B.Bodies.Add(Body);
    Sec := TSection.Create;
    Body.Sections.Add(Sec);
    Sec.Title := TTitle.Create;
    P := TParagraph.Create;
    P.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, 'Глава 1'));
    Sec.Title.Items.Add(P);
    P := TParagraph.Create;
    P.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, 'Текст новой книги.'));
    Sec.Content.Add(P);

    LoadFromBook(B, '');
    { Файла ещё нет: книга считается изменённой и при сохранении спросит путь. }
    FTopSerial := 0;
    FSavedSerial := -1;
    UpdateModified;
    Result := True;
  except
    B.Free;
    raise;
  end;
end;

procedure TFb2Document.SetCoverImage(const AHref, AAlt: UnicodeString);
var
  TI: TTitleInfo;
  Img: TInlineImage;
  Same: Boolean;
begin
  if (FBook = nil) or (FBook.Description = nil) then
    Exit;
  TI := FBook.Description.TitleInfo;
  if TI = nil then
    Exit;
  Same := False;
  if AHref = '' then
    Same := (TI.Coverpage = nil) or (TI.Coverpage.Images.Count = 0)
  else if (TI.Coverpage <> nil) and (TI.Coverpage.Images.Count > 0) and
    (TI.Coverpage.Images[0] is TInlineImage) then
    Same := (TInlineImage(TI.Coverpage.Images[0]).Href = AHref) and
      (TInlineImage(TI.Coverpage.Images[0]).Alt = AAlt);
  if Same then
    Exit;
  BeginEdit;
  try
    if AHref = '' then
      FreeAndNil(TI.Coverpage)
    else
    begin
      if (TI.Coverpage = nil) or (TI.Coverpage.Images.Count = 0) or
        not (TI.Coverpage.Images[0] is TInlineImage) then
      begin
        FreeAndNil(TI.Coverpage);
        TI.Coverpage := TCoverPage.Create;
        Img := TInlineImage.Create;
        TI.Coverpage.Images.Add(Img);
      end
      else
        Img := TInlineImage(TI.Coverpage.Images[0]);
      Img.Href := AHref;
      Img.Alt := AAlt;
    end;
    Commit('');
  except
    Rollback;
    raise;
  end;
end;

function TFb2Document.SetInlineImageHref(Nodes: TFb2ObjectList; Pos: Integer;
  const AHref, AAlt: UnicodeString): Boolean;
var
  Node: TStyleNode;
begin
  Result := False;
  if (FBook = nil) or (Nodes = nil) then
    Exit;
  Node := InlineNodeAt(Nodes, Pos);
  if (Node = nil) or (Node.Tag <> 'image') then
    Exit;
  if (Node.ImageHref = AHref) and (Node.ImageAlt = AAlt) then
    Exit(True);
  BeginEdit;
  try
    Node.ImageHref := AHref;
    Node.ImageAlt := AAlt;
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

function M4SectionContains(Root, Target: TSection): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Root = nil) or (Target = nil) then
    Exit;
  for I := 0 to Root.Sections.Count - 1 do
  begin
    if Root.Sections[I] = Target then
      Exit(True);
    if (Root.Sections[I] is TSection) and
      M4SectionContains(TSection(Root.Sections[I]), Target) then
      Exit(True);
  end;
end;

function TFb2Document.MoveSectionTo(Body: TBody; Section: TSection;
  NewParent: TSection): Boolean;
var
  Container, NewContainer: TFb2ObjectList;
  Parent: TSection;
begin
  Result := False;
  if (FBook = nil) or (Body = nil) or (Section = nil) then
    Exit;
  if NewParent = Section then
    Exit;
  if (NewParent <> nil) and M4SectionContains(Section, NewParent) then
    Exit;
  Container := M3FindSectionContainer(Body, Section, Parent);
  if Container = nil then
    Exit;
  { Уже последний ребёнок в нужном месте? }
  if (NewParent = nil) and (Container = Body.Sections) then
    if Container.IndexOf(Section) = Container.Count - 1 then
      Exit(False);
  BeginEdit;
  try
    if NewParent = nil then
      NewContainer := Body.Sections
    else
    begin
      if NewParent.Content.Count > 0 then
        M3WrapContentForce(NewParent);
      NewContainer := NewParent.Sections;
    end;
    if (Container = NewContainer) and
      (Container.IndexOf(Section) = Container.Count - 1) then
    begin
      Rollback;
      Exit(False);
    end;
    Container.Extract(Section);
    NewContainer.Add(Section);
    Commit('');
    Result := True;
  except
    Rollback;
    raise;
  end;
end;

{ === M4END === }

end.





