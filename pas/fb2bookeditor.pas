unit fb2bookeditor;
{ WYSIWYG-редактор книги FB2 (этап M2).

  TFb2BookEditor — панель: слева дерево структуры (TTreeView), по центру
  вкладки «Блоки» (TFb2BlockList: отрисовка inline-разметки, правка
  абзацев/подзаголовков/заголовка на месте, кнопки стилей) и «Исходник XML»
  (SynEdit + подсветка; уход с вкладки применяет текст к книге отдельной
  транзакцией Undo), справа предпросмотр всей книги (TFb2Viewer, задержка).
  Сверху — Открыть/Сохранить/Сохранить как/Отменить/Повторить/Проверить/
  Описание…, снизу — строка состояния. Описание — в модальном окне через
  TFb2MetadataPanel.BindBook (общая книга) с откатом при отмене. Вся правка
  идёт через TFb2Document (fb2_edit). }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  { fb2_structures объявляет TAlign (выравнивание текста FB2), поэтому он
    подключается до Controls: иначе alLeft/alRight трактуются как FB2 TAlign. }
  Classes, SysUtils, fb2_structures, fb2_inline, fb2_edit, fb2blocklist,
  fb2viewer, fb2metadatapanel,
  Controls, Graphics, Forms, StdCtrls, ComCtrls, ExtCtrls, Dialogs, LCLType,
  LazUTF8, SynEdit, SynHighlighterXML;

type
  { Компонент-редактор книги FB2. }
  TFb2BookEditor = class(TCustomPanel)
  private
    FDoc: TFb2Document;
    FUpdating: Boolean;
    FTreeUpdating: Boolean;
    FStructureDirty: Boolean;
    FPendingPath: string;
    FSourceMode: Boolean;
    FSourceDirty: Boolean;
    FInfoText: UnicodeString;
    FPreviewDirty: Boolean;
    FPreviewTimer: TTimer;
    FOnModifiedChange: TNotifyEvent;

    { --- контролы ---------------------------------------------------- }
    FTopPanel: TPanel;
    FBtnOpen, FBtnSave, FBtnSaveAs, FBtnUndo, FBtnRedo, FBtnValidate,
    FBtnMeta: TButton;
    FStatus: TStatusBar;
    FStructPanel: TPanel;
    FStructLabel: TLabel;
    FTree: TTreeView;
    FSplitLeft: TSplitter;
    FCenterHost: TPanel;
    FPages: TPageControl;
    FTabBlocks, FTabSource: TTabSheet;
    FFormatPanel: TPanel;
    FBtnBold, FBtnItalic, FBtnStrike, FBtnCode, FBtnSub, FBtnSup,
    FBtnLink: TButton;
    FHintLabel: TLabel;
    FBlocks: TFb2BlockList;
    FSource: TSynEdit;
    FSynXML: TSynXMLSyn;
    FSplitRight: TSplitter;
    FPreviewHost: TPanel;
    FPreviewLabel: TLabel;
    FPreview: TFb2Viewer;

    { --- построение интерфейса -------------------------------------- }
    procedure BuildUi;
    procedure BuildTopPanel;
    procedure BuildLeft;
    procedure BuildCenter;
    procedure BuildRight;
    function NewButton(AParent: TWinControl; const ACaption: string;
      ALeft, ATop, AWidth: Integer): TButton;

    { --- дерево и блоки ---------------------------------------------- }
    procedure ClearTree;
    procedure AddSectionNodes(ParentNode: TTreeNode; Body: TBody;
      Section: TSection; const APath: string);
    function AddBodyNode(Body: TBody; AIndex: Integer;
      const APath: string): TTreeNode;
    procedure RebuildTree;
    procedure ShowTreeNode(Node: TTreeNode);
    procedure RefreshSelectedSection;
    function SelectedPath: string;
    function FindNodeByPath(const APath: string): TTreeNode;
    procedure TreeSelectionChanged(Sender: TObject);

    { --- состояние и события ----------------------------------------- }
    procedure DocumentChanged(Sender: TObject);
    procedure DocumentModifiedChanged(Sender: TObject);
    procedure UpdateActions;
    procedure UpdateStatus;
    procedure SetInfo(const AText: UnicodeString);
    function GetFileName: UnicodeString;
    function GetModified: Boolean;

    { --- вкладки и исходник ------------------------------------------ }
    procedure PagesChanging(Sender: TObject; var AllowChange: Boolean);
    procedure EnterSourceMode;
    procedure SourceChanged(Sender: TObject);
    function ApplySourceMode: Boolean;

    { --- предпросмотр ------------------------------------------------ }
    procedure SchedulePreview;
    procedure PreviewTimerTick(Sender: TObject);

    { --- обработчики ------------------------------------------------- }
    procedure OpenClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure SaveAsClick(Sender: TObject);
    procedure UndoClick(Sender: TObject);
    procedure RedoClick(Sender: TObject);
    procedure ValidateClick(Sender: TObject);
    procedure MetaClick(Sender: TObject);
    procedure BoldClick(Sender: TObject);
    procedure ItalicClick(Sender: TObject);
    procedure StrikeClick(Sender: TObject);
    procedure CodeClick(Sender: TObject);
    procedure SubClick(Sender: TObject);
    procedure SupClick(Sender: TObject);
    procedure LinkClick(Sender: TObject);
    procedure BlocksChanged(Sender: TObject);
    procedure BlocksStatus(Sender: TObject; const AText: UnicodeString);
    procedure DoUndo;
    procedure DoRedo;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    { Прочитать книгу. False — ошибка (причина в строке состояния). }
    function LoadBook(const AFileName: TFileName): Boolean;
    { Записать книгу (пустой AFileName — в исходный файл). }
    function SaveBook(const AFileName: TFileName = ''): Boolean;
    { Перечитать исходный файл (отменить все правки). }
    function RevertBook: Boolean;
    procedure Undo;
    procedure Redo;
    { Проверить книгу; AMessage — отчёт (ошибки или «ошибок нет»). }
    function Validate(out AMessage: UnicodeString): Boolean;
    { Немедленно обновить предпросмотр (без таймера). }
    procedure RefreshPreview;
    { Спросить подтверждение, если есть несохранённые правки. }
    function ConfirmDiscard: Boolean;

    property Document: TFb2Document read FDoc;
    property Blocks: TFb2BlockList read FBlocks;
    property Tree: TTreeView read FTree;
    property Preview: TFb2Viewer read FPreview;
    property Source: TSynEdit read FSource;
    property FileName: UnicodeString read GetFileName;
    property Modified: Boolean read GetModified;
  published
    property Align;
    property Anchors;
    property Visible;
    property OnModifiedChange: TNotifyEvent read FOnModifiedChange
      write FOnModifiedChange;
  end;

implementation

{ ===================== Помощники ===================== }

type
  { Данные узла дерева структуры. }
  TEditorTreeItem = class
  public
    Body: TBody;
    Section: TSection; { nil — узел тела }
    Path: string;      { '0', '0.1.2' — индексы тела и секций }
  end;

function NodeTreeItem(Node: TTreeNode): TEditorTreeItem;
begin
  if (Node <> nil) and (Node.Data <> nil) then
    Result := TEditorTreeItem(Node.Data)
  else
    Result := nil;
end;

function SectionTitleText(Section: TSection): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  if (Section = nil) or (Section.Title = nil) then
    Exit;
  for I := 0 to Section.Title.Items.Count - 1 do
    if Section.Title.Items[I] is TParagraph then
    begin
      if Result <> '' then
        Result := Result + ' / ';
      Result := Result + InlineText(TParagraph(Section.Title.Items[I]).Content);
    end;
end;

function TitleText(Title: TTitle): UnicodeString;
var
  I: Integer;
begin
  Result := '';
  if Title = nil then
    Exit;
  for I := 0 to Title.Items.Count - 1 do
    if Title.Items[I] is TParagraph then
    begin
      if Result <> '' then
        Result := Result + ' / ';
      Result := Result + InlineText(TParagraph(Title.Items[I]).Content);
    end;
end;

function SectionCaption(Section: TSection): UnicodeString;
begin
  Result := SectionTitleText(Section);
  if Result = '' then
    Result := '(без заголовка)';
end;

function BodyCaptionFor(Book: TFictionBook; Body: TBody;
  AIndex: Integer): UnicodeString;
var
  TI: TTitleInfo;
begin
  if Body = nil then
    Exit('Тело');
  Result := TitleText(Body.Title);
  if Result <> '' then
    Exit;
  if Body.Name <> '' then
  begin
    if Body.Name = 'notes' then
      Exit('Примечания');
    if Body.Name = 'footnotes' then
      Exit('Сноски');
    Exit(Body.Name);
  end;
  if (AIndex = 0) and (Book <> nil) and (Book.Description <> nil) then
  begin
    TI := Book.Description.TitleInfo;
    if (TI <> nil) and (TI.BookTitle <> nil) and
       (TI.BookTitle.Value <> '') then
      Exit(TI.BookTitle.Value);
  end;
  Result := 'Тело ' + IntToStr(AIndex + 1);
end;

{ ===================== Создание ===================== }

constructor TFb2BookEditor.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  BevelOuter := bvNone;
  FDoc := TFb2Document.Create;
  FDoc.OnChange := @DocumentChanged;
  FDoc.OnModifiedChange := @DocumentModifiedChanged;
  BuildUi;
  FBlocks.SetDocument(FDoc);
  FPreviewTimer := TTimer.Create(Self);
  FPreviewTimer.Enabled := False;
  FPreviewTimer.Interval := 400;
  FPreviewTimer.OnTimer := @PreviewTimerTick;
  UpdateActions;
  UpdateStatus;
end;

destructor TFb2BookEditor.Destroy;
begin
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  FDoc.OnChange := nil;
  FDoc.OnModifiedChange := nil;
  if FBlocks <> nil then
    FBlocks.ShowSection(nil); { освободить виды до освобождения книги }
  FreeAndNil(FPreviewTimer);
  FreeAndNil(FDoc);
  inherited Destroy;
end;

function TFb2BookEditor.NewButton(AParent: TWinControl;
  const ACaption: string; ALeft, ATop, AWidth: Integer): TButton;
begin
  Result := TButton.Create(Self);
  Result.Parent := AParent;
  Result.SetBounds(ALeft, ATop, AWidth, 26);
  Result.Caption := ACaption;
  Result.AutoSize := False;
end;

procedure TFb2BookEditor.BuildUi;
begin
  BuildTopPanel;
  { Строка состояния: файл | состояние | сообщение. }
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alBottom;
  FStatus.SimplePanel := False;
  FStatus.SizeGrip := True;
  FStatus.Panels.Add;
  FStatus.Panels[0].Width := 300;
  FStatus.Panels[0].Text := 'Файл не задан';
  FStatus.Panels.Add;
  FStatus.Panels[1].Width := 190;
  FStatus.Panels[1].Text := '';
  FStatus.Panels.Add;
  FStatus.Panels[2].Width := 300;
  FStatus.Panels[2].Text := '';

  BuildLeft;
  BuildRight;
  BuildCenter;
end;

procedure TFb2BookEditor.BuildTopPanel;
begin
  FTopPanel := TPanel.Create(Self);
  FTopPanel.Parent := Self;
  FTopPanel.Align := alTop;
  FTopPanel.Height := 36;
  FTopPanel.BevelOuter := bvNone;
  FTopPanel.Caption := '';

  FBtnOpen := NewButton(FTopPanel, 'Открыть…', 6, 5, 86);
  FBtnOpen.OnClick := @OpenClick;
  FBtnSave := NewButton(FTopPanel, 'Сохранить', 96, 5, 88);
  FBtnSave.OnClick := @SaveClick;
  FBtnSaveAs := NewButton(FTopPanel, 'Сохранить как…', 188, 5, 112);
  FBtnSaveAs.OnClick := @SaveAsClick;
  FBtnUndo := NewButton(FTopPanel, 'Отменить', 314, 5, 80);
  FBtnUndo.OnClick := @UndoClick;
  FBtnRedo := NewButton(FTopPanel, 'Повторить', 398, 5, 80);
  FBtnRedo.OnClick := @RedoClick;
  FBtnValidate := NewButton(FTopPanel, 'Проверить', 492, 5, 82);
  FBtnValidate.OnClick := @ValidateClick;
  FBtnMeta := NewButton(FTopPanel, 'Описание…', 578, 5, 88);
  FBtnMeta.OnClick := @MetaClick;
end;

procedure TFb2BookEditor.BuildLeft;
begin
  FStructPanel := TPanel.Create(Self);
  FStructPanel.Parent := Self;
  FStructPanel.Width := 240;
  FStructPanel.Align := alLeft;
  FStructPanel.BevelOuter := bvNone;
  FStructPanel.Caption := '';

  FStructLabel := TLabel.Create(Self);
  FStructLabel.Parent := FStructPanel;
  FStructLabel.Align := alTop;
  FStructLabel.AutoSize := False;
  FStructLabel.Height := 22;
  FStructLabel.Caption := ' Структура книги';
  FStructLabel.Font.Style := [fsBold];
  FStructLabel.Layout := tlCenter;

  FTree := TTreeView.Create(Self);
  FTree.Parent := FStructPanel;
  FTree.Align := alClient;
  FTree.ReadOnly := True;
  FTree.HideSelection := False;
  FTree.OnSelectionChanged := @TreeSelectionChanged;

  FSplitLeft := TSplitter.Create(Self);
  FSplitLeft.Parent := Self;
  FSplitLeft.Width := 5;
  FSplitLeft.Align := alLeft;
  FSplitLeft.MinSize := 120;
  FSplitLeft.ResizeAnchor := akLeft;
  FSplitLeft.Cursor := crHSplit;
end;

procedure TFb2BookEditor.BuildRight;
begin
  FPreviewHost := TPanel.Create(Self);
  FPreviewHost.Parent := Self;
  FPreviewHost.Width := 420;
  FPreviewHost.Align := alRight;
  FPreviewHost.BevelOuter := bvNone;
  FPreviewHost.Caption := '';

  FPreviewLabel := TLabel.Create(Self);
  FPreviewLabel.Parent := FPreviewHost;
  FPreviewLabel.Align := alTop;
  FPreviewLabel.AutoSize := False;
  FPreviewLabel.Height := 22;
  FPreviewLabel.Caption := ' Предпросмотр книги';
  FPreviewLabel.Font.Style := [fsBold];
  FPreviewLabel.Layout := tlCenter;

  FPreview := TFb2Viewer.Create(Self);
  FPreview.Parent := FPreviewHost;
  FPreview.Align := alClient;

  FSplitRight := TSplitter.Create(Self);
  FSplitRight.Parent := Self;
  FSplitRight.Width := 5;
  FSplitRight.Align := alRight;
  FSplitRight.MinSize := 150;
  FSplitRight.ResizeAnchor := akRight;
  FSplitRight.Cursor := crHSplit;
end;

procedure TFb2BookEditor.BuildCenter;
begin
  FCenterHost := TPanel.Create(Self);
  FCenterHost.Parent := Self;
  FCenterHost.Align := alClient;
  FCenterHost.BevelOuter := bvNone;
  FCenterHost.Caption := '';

  FPages := TPageControl.Create(Self);
  FPages.Parent := FCenterHost;
  FPages.Align := alClient;
  FPages.OnChanging := @PagesChanging;
  { Чтобы и программная смена вкладки проходила через OnChanging
    (применение/проверка исходника XML с возможностью отмены перехода). }
  FPages.Options := FPages.Options + [nboDoChangeOnSetIndex];

  { --- вкладка «Блоки» ------------------------------------------- }
  FTabBlocks := TTabSheet.Create(FPages);
  FTabBlocks.PageControl := FPages;
  FTabBlocks.Caption := 'Блоки';

  FFormatPanel := TPanel.Create(Self);
  FFormatPanel.Parent := FTabBlocks;
  FFormatPanel.Align := alTop;
  FFormatPanel.Height := 32;
  FFormatPanel.BevelOuter := bvNone;
  FFormatPanel.Caption := '';

  FBtnBold := NewButton(FFormatPanel, 'Ж', 4, 3, 30);
  FBtnBold.Font.Style := [fsBold];
  FBtnBold.Hint := 'Полужирный (strong)';
  FBtnBold.ShowHint := True;
  FBtnBold.OnClick := @BoldClick;
  FBtnItalic := NewButton(FFormatPanel, 'К', 38, 3, 30);
  FBtnItalic.Font.Style := [fsItalic];
  FBtnItalic.Hint := 'Курсив (emphasis)';
  FBtnItalic.ShowHint := True;
  FBtnItalic.OnClick := @ItalicClick;
  FBtnStrike := NewButton(FFormatPanel, 'З', 72, 3, 30);
  FBtnStrike.Hint := 'Зачёркнутый (strikethrough)';
  FBtnStrike.ShowHint := True;
  FBtnStrike.OnClick := @StrikeClick;
  FBtnCode := NewButton(FFormatPanel, 'Код', 106, 3, 42);
  FBtnCode.Hint := 'Моноширинный (code)';
  FBtnCode.ShowHint := True;
  FBtnCode.OnClick := @CodeClick;
  FBtnSup := NewButton(FFormatPanel, 'Верх', 152, 3, 48);
  FBtnSup.Hint := 'Верхний индекс (sup)';
  FBtnSup.ShowHint := True;
  FBtnSup.OnClick := @SupClick;
  FBtnSub := NewButton(FFormatPanel, 'Низ', 204, 3, 42);
  FBtnSub.Hint := 'Нижний индекс (sub)';
  FBtnSub.ShowHint := True;
  FBtnSub.OnClick := @SubClick;
  FBtnLink := NewButton(FFormatPanel, 'Ссылка…', 250, 3, 78);
  FBtnLink.Hint := 'Ссылка (a href) на выделенный текст';
  FBtnLink.ShowHint := True;
  FBtnLink.OnClick := @LinkClick;

  FHintLabel := TLabel.Create(Self);
  FHintLabel.Parent := FFormatPanel;
  FHintLabel.AutoSize := True;
  FHintLabel.Left := 336;
  FHintLabel.Top := 9;
  FHintLabel.Caption := 'Двойной клик — правка блока; выделите текст и нажмите стиль';
  FHintLabel.Font.Color := clGray;

  FBlocks := TFb2BlockList.Create(Self);
  FBlocks.Parent := FTabBlocks;
  FBlocks.Align := alClient;
  FBlocks.OnChanged := @BlocksChanged;
  FBlocks.OnStatus := @BlocksStatus;

  { --- вкладка «Исходник XML» ------------------------------------ }
  FTabSource := TTabSheet.Create(FPages);
  FTabSource.PageControl := FPages;
  FTabSource.Caption := 'Исходник XML';

  FSource := TSynEdit.Create(Self);
  FSource.Parent := FTabSource;
  FSource.Align := alClient;
  FSource.Font.Name := 'Courier New';
  FSource.Font.Size := 10;
  FSource.OnChange := @SourceChanged;
  FSynXML := TSynXMLSyn.Create(Self);
  FSource.Highlighter := FSynXML;

  FPages.ActivePage := FTabBlocks;
end;

{ ===================== Дерево структуры ===================== }

procedure TFb2BookEditor.ClearTree;
var
  I: Integer;
begin
  for I := 0 to FTree.Items.Count - 1 do
    if FTree.Items[I].Data <> nil then
      TObject(FTree.Items[I].Data).Free;
  FTree.Items.Clear;
end;

procedure TFb2BookEditor.AddSectionNodes(ParentNode: TTreeNode; Body: TBody;
  Section: TSection; const APath: string);
var
  Node: TTreeNode;
  Item: TEditorTreeItem;
  I: Integer;
begin
  Node := FTree.Items.AddChild(ParentNode, UTF8Encode(SectionCaption(Section)));
  Item := TEditorTreeItem.Create;
  Item.Body := Body;
  Item.Section := Section;
  Item.Path := APath;
  Node.Data := Item;
  for I := 0 to Section.Sections.Count - 1 do
    if Section.Sections[I] is TSection then
      AddSectionNodes(Node, Body, TSection(Section.Sections[I]),
        APath + '.' + IntToStr(I));
end;

function TFb2BookEditor.AddBodyNode(Body: TBody; AIndex: Integer;
  const APath: string): TTreeNode;
var
  Item: TEditorTreeItem;
  I: Integer;
begin
  Result := FTree.Items.AddChild(nil,
    UTF8Encode(BodyCaptionFor(FDoc.Book, Body, AIndex)));
  Item := TEditorTreeItem.Create;
  Item.Body := Body;
  Item.Section := nil;
  Item.Path := APath;
  Result.Data := Item;
  if Body <> nil then
    for I := 0 to Body.Sections.Count - 1 do
      if Body.Sections[I] is TSection then
        AddSectionNodes(Result, Body, TSection(Body.Sections[I]),
          APath + '.' + IntToStr(I));
  Result.Expand(False);
end;

function TFb2BookEditor.FindNodeByPath(const APath: string): TTreeNode;
var
  I: Integer;
  Item: TEditorTreeItem;
begin
  Result := nil;
  for I := 0 to FTree.Items.Count - 1 do
  begin
    Item := NodeTreeItem(FTree.Items[I]);
    if (Item <> nil) and (Item.Path = APath) then
      Exit(FTree.Items[I]);
  end;
end;

function TFb2BookEditor.SelectedPath: string;
var
  Item: TEditorTreeItem;
begin
  Result := '';
  if FTree = nil then
    Exit;
  Item := NodeTreeItem(FTree.Selected);
  if Item <> nil then
    Result := Item.Path;
end;

procedure TFb2BookEditor.RebuildTree;
var
  I: Integer;
  Target, Node: TTreeNode;
  Path: string;
  Book: TFictionBook;
begin
  Path := FPendingPath;
  FPendingPath := '';
  if Path = '' then
    Path := SelectedPath;
  Book := FDoc.Book;
  Target := nil;
  FTreeUpdating := True;
  FTree.Items.BeginUpdate;
  try
    ClearTree;
    if Book <> nil then
      for I := 0 to Book.Bodies.Count - 1 do
        if Book.Bodies[I] is TBody then
          AddBodyNode(TBody(Book.Bodies[I]), I, IntToStr(I));
    if Path <> '' then
      Target := FindNodeByPath(Path);
    if Target = nil then
    begin
      for I := 0 to FTree.Items.Count - 1 do
        if (NodeTreeItem(FTree.Items[I]) <> nil) and
           (NodeTreeItem(FTree.Items[I]).Section <> nil) then
        begin
          Target := FTree.Items[I];
          Break;
        end;
      if (Target = nil) and (FTree.Items.Count > 0) then
        Target := FTree.Items[0];
    end;
    if Target <> nil then
    begin
      Target.Selected := True;
      Node := Target.Parent;
      while Node <> nil do
      begin
        Node.Expand(False);
        Node := Node.Parent;
      end;
      if Target.HasChildren then
        Target.Expand(False);
    end;
  finally
    FTree.Items.EndUpdate;
    FTreeUpdating := False;
  end;
  ShowTreeNode(Target);
end;

procedure TFb2BookEditor.ShowTreeNode(Node: TTreeNode);
var
  Item: TEditorTreeItem;
  Child: TTreeNode;
begin
  Item := NodeTreeItem(Node);
  if Item <> nil then
  begin
    if Item.Section <> nil then
    begin
      FBlocks.ShowSection(Item.Section);
      Exit;
    end;
    Child := Node.GetFirstChild;
    while Child <> nil do
    begin
      Item := NodeTreeItem(Child);
      if (Item <> nil) and (Item.Section <> nil) then
      begin
        FBlocks.ShowSection(Item.Section);
        Exit;
      end;
      Child := Child.GetNextSibling;
    end;
  end;
  FBlocks.ShowSection(nil);
end;

procedure TFb2BookEditor.RefreshSelectedSection;
begin
  ShowTreeNode(FTree.Selected);
end;

procedure TFb2BookEditor.TreeSelectionChanged(Sender: TObject);
begin
  if FTreeUpdating or FUpdating then
    Exit;
  ShowTreeNode(FTree.Selected);
  UpdateStatus;
end;

{ ===================== Состояние и события ===================== }

function TFb2BookEditor.GetFileName: UnicodeString;
begin
  if FDoc = nil then
    Result := ''
  else
    Result := FDoc.FileName;
end;

function TFb2BookEditor.GetModified: Boolean;
begin
  Result := (FDoc <> nil) and FDoc.Modified;
end;

procedure TFb2BookEditor.SetInfo(const AText: UnicodeString);
begin
  FInfoText := AText;
  UpdateStatus;
end;

procedure TFb2BookEditor.UpdateStatus;
var
  FilePart, StatePart: UnicodeString;
begin
  if FStatus = nil then
    Exit;
  if FDoc = nil then
    Exit;
  if FDoc.FileName = '' then
    FilePart := 'Файл не задан'
  else
    FilePart := FDoc.FileName;
  if FDoc.Book = nil then
    StatePart := 'Книга не загружена'
  else if FDoc.Modified then
    StatePart := 'Есть несохранённые правки'
  else
    StatePart := 'Изменений нет';
  FStatus.Panels[0].Text := UTF8Encode(FilePart);
  FStatus.Panels[1].Text := UTF8Encode(StatePart);
  FStatus.Panels[2].Text := UTF8Encode(FInfoText);
end;

procedure TFb2BookEditor.UpdateActions;
var
  HasBook: Boolean;
begin
  if FDoc = nil then
    Exit;
  HasBook := FDoc.Book <> nil;
  if FBtnSave <> nil then
    FBtnSave.Enabled := HasBook;
  if FBtnSaveAs <> nil then
    FBtnSaveAs.Enabled := HasBook;
  if FBtnValidate <> nil then
    FBtnValidate.Enabled := HasBook;
  if FBtnMeta <> nil then
    FBtnMeta.Enabled := HasBook and not FSourceMode;
  if FBtnUndo <> nil then
    FBtnUndo.Enabled := HasBook and FDoc.CanUndo and not FSourceMode;
  if FBtnRedo <> nil then
    FBtnRedo.Enabled := HasBook and FDoc.CanRedo and not FSourceMode;
  if FBtnBold <> nil then
  begin
    FBtnBold.Enabled := HasBook;
    FBtnItalic.Enabled := HasBook;
    FBtnStrike.Enabled := HasBook;
    FBtnCode.Enabled := HasBook;
    FBtnSub.Enabled := HasBook;
    FBtnSup.Enabled := HasBook;
    FBtnLink.Enabled := HasBook;
  end;
end;

procedure TFb2BookEditor.DocumentChanged(Sender: TObject);
begin
  if FUpdating then
    Exit;
  if FStructureDirty then
  begin
    FStructureDirty := False;
    RebuildTree;
  end;
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

procedure TFb2BookEditor.DocumentModifiedChanged(Sender: TObject);
begin
  UpdateActions;
  UpdateStatus;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

{ ===================== Предпросмотр ===================== }

procedure TFb2BookEditor.SchedulePreview;
begin
  if FPreviewTimer = nil then
    Exit;
  FPreviewDirty := True;
  FPreviewTimer.Enabled := False;
  FPreviewTimer.Enabled := True;
end;

procedure TFb2BookEditor.PreviewTimerTick(Sender: TObject);
begin
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  if FPreviewDirty then
    RefreshPreview;
end;

procedure TFb2BookEditor.RefreshPreview;
var
  Xml: UnicodeString;
  Raw: RawByteString;
  St: TMemoryStream;
begin
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  FPreviewDirty := False;
  if (FPreview = nil) or (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Xml := FDoc.ToXml;
  if Xml = '' then
    Exit;
  St := TMemoryStream.Create;
  try
    Raw := UTF8Encode(Xml);
    if Raw <> '' then
      St.WriteBuffer(Raw[1], Length(Raw));
    St.Position := 0;
    try
      FPreview.LoadFromStream(St);
    except
      on E: Exception do
        SetInfo('Предпросмотр: ' + E.Message);
    end;
  finally
    St.Free;
  end;
end;

{ ===================== Исходник XML ===================== }

procedure TFb2BookEditor.SourceChanged(Sender: TObject);
begin
  if FUpdating then
    Exit;
  FSourceDirty := True;
end;

procedure TFb2BookEditor.EnterSourceMode;
begin
  FUpdating := True;
  try
    if FDoc.Book <> nil then
      FSource.Text := UTF8Encode(FDoc.ToXml)
    else
      FSource.Text := '';
    FSourceDirty := False;
  finally
    FUpdating := False;
  end;
  FSourceMode := True;
  UpdateActions;
  SetInfo('Исходник XML: уход с вкладки применит изменения к книге');
end;

function TFb2BookEditor.ApplySourceMode: Boolean;
var
  Path: string;
begin
  Result := True;
  if FDoc.Book = nil then
  begin
    FSourceMode := False;
    Exit;
  end;
  { Сравниваем текст исходника с текущей книгой: если он не изменился
    (или его вернули к исходному), транзакция не нужна. }
  if UTF8Encode(FDoc.ToXml) = FSource.Text then
  begin
    FSourceMode := False;
    FSourceDirty := False;
    SetInfo('Исходник не изменён');
    UpdateActions;
    UpdateStatus;
    Exit;
  end;
  Path := SelectedPath;
  FPendingPath := Path;
  FBlocks.ShowSection(nil);
  FStructureDirty := True;
  try
    FDoc.ApplyXml(UTF8ToString(FSource.Text));
  except
    on E: Exception do
    begin
      FStructureDirty := False;
      SetInfo('Ошибка XML: ' + E.Message);
      RefreshSelectedSection;
      UpdateActions;
      UpdateStatus;
      Exit(False);
    end;
  end;
  FSourceMode := False;
  FSourceDirty := False;
  SetInfo('Исходник применён');
  UpdateActions;
  UpdateStatus;
end;

procedure TFb2BookEditor.PagesChanging(Sender: TObject;
  var AllowChange: Boolean);
begin
  if FUpdating or (FPages.ActivePage = nil) then
    Exit;
  if FPages.ActivePage = FTabSource then
  begin
    if not ApplySourceMode then
      AllowChange := False;
  end
  else
    EnterSourceMode;
end;

{ ===================== Файл, история, проверка ===================== }

function TFb2BookEditor.LoadBook(const AFileName: TFileName): Boolean;
begin
  Result := False;
  if FDoc = nil then
    Exit;
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  FUpdating := True;
  try
    try
      FBlocks.ShowSection(nil);
      FDoc.LoadFromFile(UTF8ToString(AFileName));
      FStructureDirty := False;
      FSourceMode := False;
      FSourceDirty := False;
      FPendingPath := '';
      FPages.ActivePage := FTabBlocks;
      RebuildTree;
      FInfoText := 'Открыто: ' + FDoc.FileName;
      Result := True;
    except
      on E: Exception do
      begin
        FInfoText := 'Ошибка открытия: ' + E.Message;
        if FDoc.Book <> nil then
          RefreshSelectedSection;
      end;
    end;
  finally
    FUpdating := False;
    UpdateActions;
    UpdateStatus;
  end;
  if Result then
  begin
    RefreshPreview;
    SetInfo(FInfoText);
  end;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

function TFb2BookEditor.SaveBook(const AFileName: TFileName = ''): Boolean;
var
  Target: UnicodeString;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
  begin
    SetInfo('Нет загруженной книги');
    Exit;
  end;
  try
    if AFileName <> '' then
      Target := UTF8ToString(AFileName)
    else
      Target := FDoc.FileName;
    if Target = '' then
    begin
      SetInfo('Не задан файл для сохранения');
      Exit;
    end;
    if AFileName <> '' then
      FDoc.SaveToFile(Target)
    else
      FDoc.SaveToFile;
    SetInfo('Сохранено: ' + Target);
    Result := True;
  except
    on E: Exception do
      SetInfo('Ошибка сохранения: ' + E.Message);
  end;
  UpdateActions;
  UpdateStatus;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

function TFb2BookEditor.RevertBook: Boolean;
var
  Path: string;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.FileName = '') then
  begin
    SetInfo('Нет файла для перечитывания');
    Exit;
  end;
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  Path := SelectedPath;
  FUpdating := True;
  try
    try
      FBlocks.ShowSection(nil);
      FDoc.Revert;
      FStructureDirty := False;
      FSourceMode := False;
      FSourceDirty := False;
      FPendingPath := Path;
      FPages.ActivePage := FTabBlocks;
      RebuildTree;
      FInfoText := 'Файл перечитан: ' + FDoc.FileName;
      Result := True;
    except
      on E: Exception do
      begin
        FInfoText := 'Ошибка перечитывания: ' + E.Message;
        if FDoc.Book <> nil then
          RefreshSelectedSection;
      end;
    end;
  finally
    FUpdating := False;
    UpdateActions;
    UpdateStatus;
  end;
  if Result then
  begin
    RefreshPreview;
    SetInfo(FInfoText);
  end;
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

procedure TFb2BookEditor.DoUndo;
var
  Path: string;
begin
  if (FDoc = nil) or FSourceMode or not FDoc.CanUndo then
    Exit;
  Path := SelectedPath;
  FPendingPath := Path;
  FBlocks.ShowSection(nil);
  FStructureDirty := True;
  if not FDoc.Undo then
  begin
    FStructureDirty := False;
    RefreshSelectedSection;
    Exit;
  end;
  SetInfo('Действие отменено');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

procedure TFb2BookEditor.DoRedo;
var
  Path: string;
begin
  if (FDoc = nil) or FSourceMode or not FDoc.CanRedo then
    Exit;
  Path := SelectedPath;
  FPendingPath := Path;
  FBlocks.ShowSection(nil);
  FStructureDirty := True;
  if not FDoc.Redo then
  begin
    FStructureDirty := False;
    RefreshSelectedSection;
    Exit;
  end;
  SetInfo('Действие повторено');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

procedure TFb2BookEditor.Undo;
begin
  DoUndo;
end;

procedure TFb2BookEditor.Redo;
begin
  DoRedo;
end;

function TFb2BookEditor.ConfirmDiscard: Boolean;
begin
  if (FDoc <> nil) and FDoc.Modified then
    Result := MessageDlg('Есть несохранённые изменения. Продолжить?',
      mtConfirmation, [mbYes, mbNo], 0) = mrYes
  else
    Result := True;
end;

function TFb2BookEditor.Validate(out AMessage: UnicodeString): Boolean;
var
  Issues: TTextList;
begin
  AMessage := '';
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
  begin
    AMessage := 'Книга не загружена';
    Exit;
  end;
  Issues := TTextList.Create;
  try
    Result := ValidateBook(FDoc.Book, Issues);
    if Result then
    begin
      AMessage := 'Проверка пройдена: ошибок не найдено.';
      if Issues.Count > 0 then
        AMessage := AMessage + #10 + Issues.Text;
    end
    else
      AMessage := 'Найдены проблемы (' + IntToStr(Issues.Count) + '):' +
        #10 + Issues.Text;
  finally
    Issues.Free;
  end;
end;

procedure TFb2BookEditor.ValidateClick(Sender: TObject);
var
  Msg: UnicodeString;
  OK: Boolean;
begin
  OK := Validate(Msg);
  if OK then
    SetInfo('Проверка: ошибок нет')
  else
    SetInfo('Проверка: есть замечания');
  if OK then
    MessageDlg(UTF8Encode(Msg), mtInformation, [mbOK], 0)
  else
    MessageDlg(UTF8Encode(Msg), mtWarning, [mbOK], 0);
end;

{ ===================== Описание книги ===================== }

procedure TFb2BookEditor.MetaClick(Sender: TObject);
var
  Form: TForm;
  Panel: TFb2MetadataPanel;
  BtnPanel: TPanel;
  BtnOK, BtnCancel: TButton;
  Res: Integer;
  PanelChanged: Boolean;
  Path: string;
begin
  if (FDoc = nil) or (FDoc.Book = nil) or FSourceMode then
    Exit;
  Path := SelectedPath;
  Res := mrCancel;
  PanelChanged := False;
  Form := TForm.CreateNew(Self);
  try
    Form.Caption := 'Описание книги';
    Form.Width := 660;
    Form.Height := 580;
    Form.Position := poScreenCenter;
    Form.BorderStyle := bsSizeable;

    BtnPanel := TPanel.Create(Form);
    BtnPanel.Parent := Form;
    BtnPanel.Align := alBottom;
    BtnPanel.Height := 42;
    BtnPanel.BevelOuter := bvNone;

    BtnOK := TButton.Create(Form);
    BtnOK.Parent := BtnPanel;
    BtnOK.Caption := 'OK';
    BtnOK.ModalResult := mrOk;
    BtnOK.Default := True;
    BtnOK.SetBounds(Form.ClientWidth - 190, 8, 85, 26);
    BtnOK.Anchors := [akTop, akRight];

    BtnCancel := TButton.Create(Form);
    BtnCancel.Parent := BtnPanel;
    BtnCancel.Caption := 'Отмена';
    BtnCancel.ModalResult := mrCancel;
    BtnCancel.Cancel := True;
    BtnCancel.SetBounds(Form.ClientWidth - 100, 8, 85, 26);
    BtnCancel.Anchors := [akTop, akRight];

    Panel := TFb2MetadataPanel.Create(Form);
    Panel.Parent := Form;
    Panel.Align := alClient;
    Panel.ShowButtons := False;
    Panel.BindBook(FDoc.Book, FDoc.FileName);

    FDoc.BeginEdit;
    try
      try
        Res := Form.ShowModal;
        PanelChanged := Panel.Modified;
      except
        Res := mrCancel;
        PanelChanged := False;
      end;
    finally
      Panel := nil;
      FreeAndNil(Form);
    end;

    if (Res = mrOk) and PanelChanged then
    begin
      FPendingPath := Path;
      FDoc.Commit('');
      RebuildTree;
      SetInfo('Описание обновлено');
    end
    else
    begin
      { Откат заменяет книгу — сначала убрать виды блоков. }
      FBlocks.ShowSection(nil);
      FPendingPath := Path;
      FStructureDirty := True;
      FDoc.Rollback;
      if FStructureDirty then
      begin
        FStructureDirty := False;
        RebuildTree;
      end;
      SetInfo('Описание: изменения не применены');
    end;
  finally
    if Form <> nil then
      FreeAndNil(Form);
  end;
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

{ ===================== Обработчики команд ===================== }

procedure TFb2BookEditor.OpenClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  if not ConfirmDiscard then
    Exit;
  D := TOpenDialog.Create(Self);
  try
    D.Filter := 'FB2 (*.fb2)|*.fb2|Все файлы (*.*)|*.*';
    D.Options := D.Options + [ofFileMustExist];
    if D.Execute then
      LoadBook(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TFb2BookEditor.SaveClick(Sender: TObject);
begin
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  if FSourceMode then
  begin
    if not ApplySourceMode then
      Exit;
    FUpdating := True;
    try
      FPages.ActivePage := FTabBlocks;
    finally
      FUpdating := False;
    end;
  end;
  if FDoc.FileName = '' then
    SaveAsClick(Sender)
  else
    SaveBook;
end;

procedure TFb2BookEditor.SaveAsClick(Sender: TObject);
var
  D: TSaveDialog;
begin
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  D := TSaveDialog.Create(Self);
  try
    D.Filter := 'FB2 (*.fb2)|*.fb2|Все файлы (*.*)|*.*';
    D.DefaultExt := 'fb2';
    if FDoc.FileName <> '' then
      D.FileName := ExtractFileName(UTF8Encode(FDoc.FileName));
    if D.Execute then
      SaveBook(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TFb2BookEditor.UndoClick(Sender: TObject);
begin
  DoUndo;
end;

procedure TFb2BookEditor.RedoClick(Sender: TObject);
begin
  DoRedo;
end;

procedure TFb2BookEditor.BoldClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('strong');
end;

procedure TFb2BookEditor.ItalicClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('emphasis');
end;

procedure TFb2BookEditor.StrikeClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('strikethrough');
end;

procedure TFb2BookEditor.CodeClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('code');
end;

procedure TFb2BookEditor.SubClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('sub');
end;

procedure TFb2BookEditor.SupClick(Sender: TObject);
begin
  FBlocks.ApplyStyleToSelection('sup');
end;

procedure TFb2BookEditor.LinkClick(Sender: TObject);
var
  Href: string;
begin
  if (FBlocks = nil) or not FBlocks.Editing then
  begin
    FBlocks.ApplyStyleToSelection('a');
    Exit;
  end;
  Href := '#';
  if not InputQuery('Ссылка', 'Адрес (href):', Href) then
    Exit;
  if Trim(Href) = '' then
    Exit;
  FBlocks.ApplyStyleToSelection('a', '', UTF8ToString(Href), 'simple');
end;

procedure TFb2BookEditor.BlocksChanged(Sender: TObject);
var
  Node: TTreeNode;
  Item: TEditorTreeItem;
begin
  if FUpdating then
    Exit;
  Node := FTree.Selected;
  Item := NodeTreeItem(Node);
  if Item <> nil then
  begin
    if Item.Section <> nil then
      Node.Text := UTF8Encode(SectionCaption(Item.Section));
  end;
  UpdateStatus;
end;

procedure TFb2BookEditor.BlocksStatus(Sender: TObject;
  const AText: UnicodeString);
begin
  SetInfo(AText);
end;

end.
