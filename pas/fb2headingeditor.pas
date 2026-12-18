unit fb2headingeditor;
{ Редактор уровня вложенности заголовков FB2 (компонент с деревом TTreeView).

  Показывает структуру книги: тела (<body>) — корневые узлы, внутри них —
  секции (<section>) с заголовками; вложенность узлов повторяет вложенность
  <section> в XML. Выбранный заголовок «двигается» кнопками ← / →:
    → (вложить)   — секция становится последним ребёнком предыдущего
                    заголовка того же уровня (уровень вложенности растёт);
    ← (вынести)   — секция выносится на уровень выше, сразу после своей
                    родительской секции.
  Поддерево (вложенные секции и текст) переезжает вместе с заголовком.
  Результат записывается обратно в FB2 через fb2_writer (SaveToFile и кнопки
  «Сохранить», «Сохранить как…»).

  Узел дерева хранит THeadingItem — ссылки на TBody/TSection структуры
  TFictionBook (fb2_structures). Перенос меняет одновременно списки секций
  структуры (Body.Sections / Section.Sections) и узлы дерева
  (TTreeNode.MoveTo), поэтому дерево и записываемый FB2 всегда согласованы.

  ВАЖНО (XSD FB2): если у секции есть и контент, и подсекции, fb2_writer
  оборачивает контент в анонимную вложенную <section> (как и Python-версия).
  Поэтому после сохранения и повторного чтения такая обёртка может появиться
  в дереве как секция «(без заголовка)» — это ожидаемо.

  Кодировки: строки LCL — UTF-8, поэтому заголовки узлов переводятся через
  UTF8Encode, а пути — через UTF8ToSys/UTF8ToString (как в fb2metadatapanel).

  Пример:
      E := TFb2HeadingEditor.Create(Self);
      E.Parent := Self;  E.Align := alClient;
      E.FileName := 'book.fb2';   ( дерево построится само; выберите заголовок,
                                    двигайте кнопками ← / →, сохраните файл )

  Требует LCL и библиотечных модулей fb2_structures/fb2_parser/fb2_writer.
  GUI-модуль (в make-сборку библиотеки не входит). }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Controls, Graphics, ComCtrls, StdCtrls, ExtCtrls, Forms,
  Dialogs, LCLType, LazUTF8,
  fb2_structures, fb2_parser, fb2_writer;

type
  { Что представляет узел дерева: тело книги (Section = nil) или секцию. }
  THeadingItem = class
  public
    Body: TBody;             { тело, которому принадлежит узел }
    Section: TSection;       { nil — сам узел тела }
    ParentSection: TSection; { ближайшая секция-предок; nil — верхний уровень }
  end;

  { Редактор вложенности заголовков FB2: дерево + кнопки ← / → и сохранение. }
  TFb2HeadingEditor = class(TCustomPanel)
  private
    FParser: TFb2Parser;
    FBook: TFictionBook;
    FFileName: TFileName;
    FModified: Boolean;
    FUpdating: Boolean;
    FShowButtons: Boolean;
    FHeadingCount: Integer;
    FOnModifiedChange: TNotifyEvent;

    { --- управление ------------------------------------------------- }
    FTopPanel: TPanel;
    FBtnOpen, FBtnOutdent, FBtnIndent, FBtnSave, FBtnSaveAs, FBtnRevert: TButton;
    FTree: TTreeView;
    FStatus: TLabel;

    { --- построение интерфейса -------------------------------------- }
    procedure BuildUi;
    function NewButton(AParent: TWinControl; const ACaption: string;
      ALeft, ATop, AWidth: Integer): TButton;

    { --- свойства и события ----------------------------------------- }
    procedure SetFileName(const Value: TFileName);
    procedure SetShowButtons(const Value: Boolean);
    procedure SetModified(const Value: Boolean);
    procedure ShowStatus(const S: UnicodeString; IsError: Boolean);
    procedure UpdateActions;
    procedure TreeSelectionChanged(Sender: TObject);
    procedure TreeKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure IndentClick(Sender: TObject);
    procedure OutdentClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure SaveAsClick(Sender: TObject);
    procedure RevertClick(Sender: TObject);

    { --- дерево и структура ----------------------------------------- }
    procedure ClearTree;
    function AddBodyNode(Body: TBody; AIndex: Integer): TTreeNode;
    procedure AddSectionNodes(ParentNode: TTreeNode; Body: TBody;
      Sections: TFb2ObjectList; ParentSection: TSection);
    function BodyCaption(Body: TBody; AIndex: Integer): UnicodeString;
    function SelectedItem: THeadingItem;
    function CanIndent(Node: TTreeNode): Boolean;
    function CanOutdent(Node: TTreeNode): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Прочитать FB2 и построить дерево. False — ошибка (причина в статусе). }
    function LoadFromFile(const AFileName: TFileName): Boolean;
    { Записать книгу в файл (по умолчанию — в исходный). False — ошибка. }
    function SaveToFile(const AFileName: TFileName = ''): Boolean;
    { Перечитать исходный файл (отмена правок). }
    procedure Revert;
    { Перестроить дерево по текущей структуре книги. }
    procedure Rebuild;
    { Вложить выбранный заголовок в предыдущий заголовок того же уровня
      (уровень вложенности +1). False — перенос невозможен. }
    function IndentSelected: Boolean;
    { Вынести выбранный заголовок на уровень выше (сразу после родителя).
      False — перенос невозможен. }
    function OutdentSelected: Boolean;
    { Можно ли вложить / вынести текущий выбранный заголовок. }
    function CanIndentSelected: Boolean;
    function CanOutdentSelected: Boolean;

    { Загруженная книга (владелец — компонент; меняется при LoadFromFile). }
    property Book: TFictionBook read FBook;
    { Есть несохранённые правки структуры. }
    property Modified: Boolean read FModified;
    { Внутреннее дерево (для тонкой настройки вида и своих обработчиков). }
    property Tree: TTreeView read FTree;
  published
    { Размещение на форме: у TCustomPanel свойства Align, Anchors и Visible
      объявлены только public (как у TCustomTreeView), поэтому переопубликовываем
      их для инспектора объектов и .lfm. }
    property Align;
    property Anchors;
    property Visible;
    { Путь к FB2: установка сразу загружает файл (как в TFb2MetadataPanel). }
    property FileName: TFileName read FFileName write SetFileName;
    { Показывать панель кнопок «Открыть/←/→/Сохранить/…». }
    property ShowButtons: Boolean read FShowButtons write SetShowButtons default True;
    { Событие: изменилось состояние «есть несохранённые правки». }
    property OnModifiedChange: TNotifyEvent read FOnModifiedChange write FOnModifiedChange;
  end;

implementation

{ ===================== Помощники ===================== }

{ Простой текст разметки (mixed-контент): текстовые узлы и их потомки. }
function MarkupPlain(Nodes: TFb2ObjectList): UnicodeString;
var
  I: Integer;
  Node: TStyleNode;
begin
  Result := '';
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    Node := TStyleNode(Nodes[I]);
    if Node.Tag = TEXT_NODE_NAME then
      Result := Result + Node.Text
    else
      Result := Result + MarkupPlain(Node.Children);
  end;
end;

{ Простой текст заголовка: абзацы через ' / ' (как TFb2Parser.SectionTitle). }
function HeadingTitleText(Title: TTitle): UnicodeString;
var
  I: Integer;
  Item: TFb2Object;
  Parts: TTextList;
begin
  Result := '';
  if Title = nil then
    Exit;
  Parts := TTextList.Create;
  try
    for I := 0 to Title.Items.Count - 1 do
    begin
      Item := Title.Items[I];
      if Item is TParagraph then
        Parts.Add(MarkupPlain(TParagraph(Item).Content));
    end;
    Result := JoinText(Parts, ' / ');
  finally
    Parts.Free;
  end;
end;

{ Перенести объекты из одного списка в другой без освобождения. }
procedure MoveObjects(Src, Dst: TFb2ObjectList);
var
  Obj: TFb2Object;
begin
  if (Src = nil) or (Dst = nil) then
    Exit;
  while Src.Count > 0 do
  begin
    Obj := Src.Extract(Src.Items[0]);
    Dst.Add(Obj);
  end;
end;

{ ===================== Создание ===================== }

constructor TFb2HeadingEditor.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FParser := TFb2Parser.Create;
  FShowButtons := True;
  BevelOuter := bvNone;
  BuildUi;
  UpdateActions;
end;

destructor TFb2HeadingEditor.Destroy;
begin
  FUpdating := True;
  ClearTree;
  FreeAndNil(FBook);
  FreeAndNil(FParser);
  inherited Destroy;
end;

function TFb2HeadingEditor.NewButton(AParent: TWinControl;
  const ACaption: string; ALeft, ATop, AWidth: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Width := AWidth;
  Result.ShowHint := True;
end;

procedure TFb2HeadingEditor.BuildUi;
begin
  { --- панель кнопок (сверху) --- }
  FTopPanel := TPanel.Create(Self);
  FTopPanel.Parent := Self;
  FTopPanel.Align := alTop;
  FTopPanel.Height := 34;
  FTopPanel.BevelOuter := bvNone;

  FBtnOpen := NewButton(FTopPanel, 'Открыть…', 6, 5, 90);
  FBtnOpen.OnClick := @OpenClick;
  FBtnOutdent := NewButton(FTopPanel, '←', 100, 5, 34);
  FBtnOutdent.Hint := 'Сделать заголовок уровнем выше (Ctrl+←)';
  FBtnOutdent.OnClick := @OutdentClick;
  FBtnIndent := NewButton(FTopPanel, '→', 138, 5, 34);
  FBtnIndent.Hint := 'Сделать заголовок уровнем ниже (Ctrl+→)';
  FBtnIndent.OnClick := @IndentClick;
  FBtnSave := NewButton(FTopPanel, 'Сохранить', 180, 5, 90);
  FBtnSave.OnClick := @SaveClick;
  FBtnSaveAs := NewButton(FTopPanel, 'Сохранить как…', 274, 5, 124);
  FBtnSaveAs.OnClick := @SaveAsClick;
  FBtnRevert := NewButton(FTopPanel, 'Отменить', 402, 5, 90);
  FBtnRevert.OnClick := @RevertClick;

  { --- строка состояния (снизу) --- }
  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.AutoSize := False;
  FStatus.Height := 18;
  FStatus.Caption := '';

  { --- дерево заголовков (всё остальное) --- }
  FTree := TTreeView.Create(Self);
  FTree.Parent := Self;
  FTree.Align := alClient;
  FTree.ReadOnly := True;
  FTree.ShowButtons := True;
  FTree.ShowLines := True;
  FTree.ShowRoot := True;
  FTree.HideSelection := False;
  FTree.ScrollBars := ssAutoBoth;
  FTree.OnSelectionChanged := @TreeSelectionChanged;
  FTree.OnKeyDown := @TreeKeyDown;
end;

{ ===================== Свойства и статус ===================== }

procedure TFb2HeadingEditor.SetShowButtons(const Value: Boolean);
begin
  if FShowButtons = Value then
    Exit;
  FShowButtons := Value;
  if FTopPanel <> nil then
    FTopPanel.Visible := Value;
end;

procedure TFb2HeadingEditor.SetModified(const Value: Boolean);
begin
  if FModified = Value then
    Exit;
  FModified := Value;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

procedure TFb2HeadingEditor.ShowStatus(const S: UnicodeString;
  IsError: Boolean);
begin
  if FStatus = nil then
    Exit;
  FStatus.Caption := UTF8Encode(S);
  if IsError then
    FStatus.Font.Color := clRed
  else
    FStatus.Font.Color := clGray;
end;

procedure TFb2HeadingEditor.UpdateActions;
var
  HasBook: Boolean;
begin
  if (FTree = nil) then
    Exit;
  HasBook := FBook <> nil;
  if FBtnIndent <> nil then
    FBtnIndent.Enabled := HasBook and CanIndent(FTree.Selected);
  if FBtnOutdent <> nil then
    FBtnOutdent.Enabled := HasBook and CanOutdent(FTree.Selected);
  if FBtnSave <> nil then
    FBtnSave.Enabled := HasBook;
  if FBtnSaveAs <> nil then
    FBtnSaveAs.Enabled := HasBook;
  if FBtnRevert <> nil then
    FBtnRevert.Enabled := HasBook and (FFileName <> '');
end;

procedure TFb2HeadingEditor.SetFileName(const Value: TFileName);
begin
  if Value = FFileName then
    Exit;
  if Value = '' then
  begin
    FFileName := '';
    FreeAndNil(FBook);
    Rebuild;
    SetModified(False);
    ShowStatus('', False);
    Exit;
  end;
  if FileExists(UTF8ToSys(Value)) then
    LoadFromFile(Value)
  else
  begin
    FFileName := Value;
    ShowStatus('Файл не найден: ' + UTF8ToString(Value), True);
    UpdateActions;
  end;
end;

{ ===================== Дерево ===================== }

procedure TFb2HeadingEditor.ClearTree;
var
  I: Integer;
begin
  if FTree = nil then
    Exit;
  for I := 0 to FTree.Items.Count - 1 do
    if FTree.Items[I].Data <> nil then
      TObject(FTree.Items[I].Data).Free;
  FTree.Items.Clear;
  FHeadingCount := 0;
end;

function TFb2HeadingEditor.BodyCaption(Body: TBody;
  AIndex: Integer): UnicodeString;
var
  S: UnicodeString;
  TI: TTitleInfo;
begin
  if Body = nil then
    Exit('Тело');
  S := HeadingTitleText(Body.Title);
  if S <> '' then
    Exit(S);
  if Body.Name <> '' then
  begin
    if Body.Name = 'notes' then
      Exit('Примечания');
    if Body.Name = 'footnotes' then
      Exit('Сноски');
    Exit(Body.Name);
  end;
  if (AIndex = 0) and (FBook <> nil) and (FBook.Description <> nil) then
  begin
    TI := FBook.Description.TitleInfo;
    if (TI <> nil) and (TI.BookTitle <> nil) and (TI.BookTitle.Value <> '') then
      Exit(TI.BookTitle.Value);
  end;
  Result := 'Тело ' + UIntToStr(AIndex + 1);
end;

function TFb2HeadingEditor.AddBodyNode(Body: TBody;
  AIndex: Integer): TTreeNode;
var
  Item: THeadingItem;
begin
  Result := FTree.Items.AddChild(nil, UTF8Encode(BodyCaption(Body, AIndex)));
  Item := THeadingItem.Create;
  Item.Body := Body;
  Item.Section := nil;
  Item.ParentSection := nil;
  Result.Data := Item;
  AddSectionNodes(Result, Body, Body.Sections, nil);
end;

procedure TFb2HeadingEditor.AddSectionNodes(ParentNode: TTreeNode;
  Body: TBody; Sections: TFb2ObjectList; ParentSection: TSection);
var
  I: Integer;
  Sec: TSection;
  NodeCaption: UnicodeString;
  Node: TTreeNode;
  Item: THeadingItem;
begin
  if Sections = nil then
    Exit;
  for I := 0 to Sections.Count - 1 do
  begin
    Sec := TSection(Sections[I]);
    NodeCaption := FParser.SectionTitle(Sec);
    if NodeCaption = '' then
      NodeCaption := '(без заголовка)';
    Node := FTree.Items.AddChild(ParentNode, UTF8Encode(NodeCaption));
    Item := THeadingItem.Create;
    Item.Body := Body;
    Item.Section := Sec;
    Item.ParentSection := ParentSection;
    Node.Data := Item;
    Inc(FHeadingCount);
    AddSectionNodes(Node, Body, Sec.Sections, Sec);
  end;
end;

procedure TFb2HeadingEditor.Rebuild;
var
  I: Integer;
  Root: TTreeNode;
begin
  FUpdating := True;
  FTree.Items.BeginUpdate;
  try
    ClearTree;
    if FBook <> nil then
      for I := 0 to FBook.Bodies.Count - 1 do
      begin
        Root := AddBodyNode(TBody(FBook.Bodies[I]), I);
        if Root <> nil then
          Root.Expand(False);    { раскрываем только корни тел }
      end;
  finally
    FTree.Items.EndUpdate;
    FUpdating := False;
  end;
  UpdateActions;
end;

function TFb2HeadingEditor.SelectedItem: THeadingItem;
begin
  Result := nil;
  if (FTree = nil) or (FTree.Selected = nil) then
    Exit;
  if FTree.Selected.Data = nil then
    Exit;
  Result := THeadingItem(FTree.Selected.Data);
end;

function TFb2HeadingEditor.CanIndent(Node: TTreeNode): Boolean;
var
  Item, PrevItem: THeadingItem;
  Prev: TTreeNode;
begin
  Result := False;
  if Node = nil then
    Exit;
  Item := THeadingItem(Node.Data);
  if (Item = nil) or (Item.Section = nil) then
    Exit;                       { узел тела двигать нельзя }
  Prev := Node.GetPrevSibling;
  if Prev = nil then
    Exit;
  if Prev.Data = nil then
    Exit;
  PrevItem := THeadingItem(Prev.Data);
  Result := (PrevItem <> nil) and (PrevItem.Section <> nil);
end;

function TFb2HeadingEditor.CanOutdent(Node: TTreeNode): Boolean;
var
  Item: THeadingItem;
begin
  Result := False;
  if Node = nil then
    Exit;
  Item := THeadingItem(Node.Data);
  Result := (Item <> nil) and (Item.Section <> nil) and
    (Item.ParentSection <> nil);
end;

function TFb2HeadingEditor.CanIndentSelected: Boolean;
begin
  Result := (FBook <> nil) and CanIndent(FTree.Selected);
end;

function TFb2HeadingEditor.CanOutdentSelected: Boolean;
begin
  Result := (FBook <> nil) and CanOutdent(FTree.Selected);
end;

{ ===================== Изменение вложенности ===================== }

function TFb2HeadingEditor.IndentSelected: Boolean;
var
  Node, PrevNode: TTreeNode;
  Item, PrevItem: THeadingItem;
  SrcList, DstList: TFb2ObjectList;
begin
  Result := False;
  if (FBook = nil) or (FTree.Selected = nil) then
    Exit;
  Node := FTree.Selected;
  if not CanIndent(Node) then
  begin
    ShowStatus('Нельзя вложить: нет предыдущего заголовка того же уровня', True);
    Exit;
  end;
  PrevNode := Node.GetPrevSibling;
  Item := THeadingItem(Node.Data);
  PrevItem := THeadingItem(PrevNode.Data);

  { Вынуть секцию из старого списка и добавить последним ребёнком предыдущей. }
  if Item.ParentSection = nil then
    SrcList := Item.Body.Sections
  else
    SrcList := Item.ParentSection.Sections;
  DstList := PrevItem.Section.Sections;
  SrcList.Extract(Item.Section);
  DstList.Add(Item.Section);

  FUpdating := True;
  try
    Node.MoveTo(PrevNode, naAddChild);
    FTree.Selected := Node;
    Node.MakeVisible;
  finally
    FUpdating := False;
  end;
  Item.ParentSection := PrevItem.Section;
  SetModified(True);
  ShowStatus('Заголовок вложен в «' + HeadingTitleText(PrevItem.Section.Title) +
    '»', False);
  UpdateActions;
  Result := True;
end;

function TFb2HeadingEditor.OutdentSelected: Boolean;
var
  Node, ParentNode: TTreeNode;
  Item, ParentItem: THeadingItem;
  SrcList, DstList: TFb2ObjectList;
  Idx: Integer;
begin
  Result := False;
  if (FBook = nil) or (FTree.Selected = nil) then
    Exit;
  Node := FTree.Selected;
  if not CanOutdent(Node) then
  begin
    ShowStatus('Заголовок уже верхнего уровня', True);
    Exit;
  end;
  ParentNode := Node.Parent;
  if (ParentNode = nil) or (ParentNode.Data = nil) then
    Exit;
  ParentItem := THeadingItem(ParentNode.Data);
  Item := THeadingItem(Node.Data);
  if (ParentItem = nil) or (ParentItem.Section = nil) then
    Exit;

  { Вынуть секцию из родителя и вставить сразу после родителя в его списке. }
  SrcList := Item.ParentSection.Sections;
  if ParentItem.ParentSection = nil then
    DstList := Item.Body.Sections
  else
    DstList := ParentItem.ParentSection.Sections;
  SrcList.Extract(Item.Section);
  Idx := DstList.IndexOf(ParentItem.Section);
  if Idx < 0 then
    DstList.Add(Item.Section)
  else
    DstList.Insert(Idx + 1, Item.Section);

  FUpdating := True;
  try
    Node.MoveTo(ParentNode, naInsertBehind);
    FTree.Selected := Node;
    Node.MakeVisible;
  finally
    FUpdating := False;
  end;
  Item.ParentSection := ParentItem.ParentSection;
  SetModified(True);
  ShowStatus('Заголовок вынесен на уровень выше', False);
  UpdateActions;
  Result := True;
end;

{ ===================== Загрузка и сохранение ===================== }

function TFb2HeadingEditor.LoadFromFile(const AFileName: TFileName): Boolean;
var
  NewBook: TFictionBook;
  Desc: TDescription;
  Stylesheets, Bodies, Binaries: TFb2ObjectList;
begin
  Result := False;
  if (AFileName = '') or not FileExists(UTF8ToSys(AFileName)) then
  begin
    ShowStatus('Файл не найден: ' + UTF8ToString(AFileName), True);
    Exit;
  end;

  NewBook := nil;
  Desc := nil;
  Stylesheets := nil;
  Bodies := nil;
  Binaries := nil;
  try
    FParser.LoadFile(UTF8ToString(AFileName));
    Desc := FParser.Parse;
    try
      Stylesheets := FParser.ParseStylesheets;
      Bodies := FParser.ParseBodies;
      Binaries := FParser.ParseBinaries;
      NewBook := TFictionBook.Create;
      try
        NewBook.Description := Desc;
        Desc := nil;
        MoveObjects(Stylesheets, NewBook.Stylesheets);
        MoveObjects(Bodies, NewBook.Bodies);
        MoveObjects(Binaries, NewBook.Binaries);
      except
        NewBook.Free;
        raise;
      end;
    finally
      Desc.Free;
      Stylesheets.Free;
      Bodies.Free;
      Binaries.Free;
    end;
  except
    on E: Exception do
    begin
      ShowStatus('Ошибка чтения FB2: ' + UTF8ToString(E.Message), True);
      Exit;
    end;
  end;

  FreeAndNil(FBook);
  FBook := NewBook;
  FFileName := AFileName;
  SetModified(False);
  Rebuild;
  ShowStatus('Загружено: ' + UTF8ToString(AFileName) +
    ' (заголовков: ' + UIntToStr(FHeadingCount) + ')', False);
  Result := True;
end;

procedure TFb2HeadingEditor.Revert;
begin
  if (FFileName <> '') and FileExists(UTF8ToSys(FFileName)) then
    LoadFromFile(FFileName)
  else
    ShowStatus('Нет файла для перечитывания', True);
end;

function TFb2HeadingEditor.SaveToFile(const AFileName: TFileName): Boolean;
var
  Target: TFileName;
  W: TFb2Writer;
begin
  Result := False;
  if FBook = nil then
  begin
    ShowStatus('Нет загруженной книги', True);
    Exit;
  end;
  if AFileName <> '' then
    Target := AFileName
  else
    Target := FFileName;
  if Target = '' then
  begin
    ShowStatus('Не задан файл для сохранения', True);
    Exit;
  end;
  try
    W := TFb2Writer.Create;
    try
      W.Write(FBook, UTF8ToString(Target));
    finally
      W.Free;
    end;
  except
    on E: Exception do
    begin
      ShowStatus('Ошибка записи FB2: ' + UTF8ToString(E.Message), True);
      Exit;
    end;
  end;
  FFileName := Target;
  SetModified(False);
  ShowStatus('Сохранено: ' + UTF8ToString(Target), False);
  UpdateActions;
  Result := True;
end;

{ ===================== Обработчики событий ===================== }

procedure TFb2HeadingEditor.TreeSelectionChanged(Sender: TObject);
begin
  if FUpdating then
    Exit;
  UpdateActions;
end;

{ Ctrl+← / Ctrl+→ — те же операции, что и кнопки ← / →. Обычные стрелки
  остаются за TTreeView (свернуть/развернуть узел, переход по дереву). }
procedure TFb2HeadingEditor.TreeKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Shift = [ssCtrl]) and (Key = VK_RIGHT) then
  begin
    IndentSelected;
    Key := 0;
  end
  else if (Shift = [ssCtrl]) and (Key = VK_LEFT) then
  begin
    OutdentSelected;
    Key := 0;
  end;
end;

procedure TFb2HeadingEditor.IndentClick(Sender: TObject);
begin
  IndentSelected;
end;

procedure TFb2HeadingEditor.OutdentClick(Sender: TObject);
begin
  OutdentSelected;
end;

procedure TFb2HeadingEditor.OpenClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  D := TOpenDialog.Create(Self);
  try
    D.Filter := 'FictionBook (*.fb2)|*.fb2|Все файлы (*.*)|*.*';
    D.Options := D.Options + [ofFileMustExist];
    if D.Execute then
      LoadFromFile(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TFb2HeadingEditor.SaveClick(Sender: TObject);
begin
  if FBook = nil then
  begin
    ShowStatus('Нет загруженной книги', True);
    Exit;
  end;
  if FFileName = '' then
    SaveAsClick(Sender)
  else
    SaveToFile('');
end;

procedure TFb2HeadingEditor.SaveAsClick(Sender: TObject);
var
  D: TSaveDialog;
begin
  if FBook = nil then
  begin
    ShowStatus('Нет загруженной книги', True);
    Exit;
  end;
  D := TSaveDialog.Create(Self);
  try
    D.Filter := 'FictionBook (*.fb2)|*.fb2|Все файлы (*.*)|*.*';
    D.DefaultExt := 'fb2';
    if FFileName <> '' then
      D.FileName := FFileName;
    if D.Execute then
      SaveToFile(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TFb2HeadingEditor.RevertClick(Sender: TObject);
begin
  Revert;
end;

end.





