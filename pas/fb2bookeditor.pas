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
  Classes, SysUtils, fb2_structures, fb2_inline, fb2_edit, fb2_clone,
  fb2_writer, fb2blocklist,
  fb2blockeditors, fb2viewer, fb2metadatapanel,
  Controls, Graphics, Forms, StdCtrls, ComCtrls, ExtCtrls, Dialogs, LCLType,
  LazUTF8, SynEdit, SynHighlighterXML;

type
  { Якорь предпросмотра: блок/секция -> HTML id (M4). }
  TPreviewAnchorItem = class
  public
    Anchor: UnicodeString;
    Section: TSection;
    Block: TFb2Object; { nil — заголовок секции }
  end;
  { Данные узла дерева структуры. }
  TEditorTreeItem = class
  public
    Body: TBody;
    Section: TSection; { nil — узел тела }
    Path: string;      { '0', '0.1.2' — индексы тела и секций }
  end;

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
    FPreviewSyncTimer: TTimer;
    FPreviewAnchors: TList;
    FPreviewSyncing: Boolean;
    FOnModifiedChange: TNotifyEvent;

    { --- контролы ---------------------------------------------------- }
    FTopPanel: TPanel;
    FBtnNew, FBtnOpen, FBtnSave, FBtnSaveAs, FBtnUndo, FBtnRedo, FBtnValidate,
    FBtnMeta, FBtnCover, FBtnFind: TButton;
    FStatus: TStatusBar;
    FStructPanel: TPanel;
    FStructLabel: TLabel;
    FTree: TTreeView;
    FStructButtons: TPanel;
    FBtnSecAdd, FBtnSecDel, FBtnSecUp, FBtnSecDown, FBtnSecIndent,
    FBtnSecOutdent: TButton;
    FSplitLeft: TSplitter;
    FCenterHost: TPanel;
    FPages: TPageControl;
    FTabBlocks, FTabSource: TTabSheet;
    FFormatPanel: TPanel;
    FBtnBold, FBtnItalic, FBtnStrike, FBtnCode, FBtnSub, FBtnSup,
    FBtnLink, FBtnInlineImage: TButton;
    FHintLabel: TLabel;
    FBlockPanel: TPanel;
    FBlocks: TFb2BlockList;
    FSource: TSynEdit;
    FSynXML: TSynXMLSyn;
    FSplitRight: TSplitter;
    FPreviewHost: TPanel;
    FPreviewLabel: TLabel;
    FPreviewBar: TPanel;
    FChkPreviewSection, FChkPreviewSync: TCheckBox;
    FPreview: TFb2Viewer;

    { --- построение интерфейса -------------------------------------- }
    procedure BuildUi;
    procedure BuildTopPanel;
    procedure BuildLeft;
    procedure BuildCenter;
    procedure BuildRight;
    function NewButton(AParent: TWinControl; const ACaption: string;
      ALeft, ATop, AWidth: Integer): TButton;
    function NewHintButton(AParent: TWinControl; const ACaption, AHint: string;
      ALeft, ATop, AWidth: Integer; AHandler: TNotifyEvent): TButton;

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
    procedure ComplexEditRequest(Sender: TObject; AItem: TFb2BlockItem);
    procedure DoUndo;
    procedure DoRedo;

    { --- M3: обработчики кнопок --------------------------------------- }
    procedure AddParagraphClick(Sender: TObject);
    procedure AddSubtitleClick(Sender: TObject);
    procedure AddCiteClick(Sender: TObject);
    procedure AddPoemClick(Sender: TObject);
    procedure AddTableClick(Sender: TObject);
    procedure AddImageClick(Sender: TObject);
    procedure AddEmptyLineClick(Sender: TObject);
    procedure AddEpigraphClick(Sender: TObject);
    procedure DeleteBlockClick(Sender: TObject);
    procedure MoveBlockUpClick(Sender: TObject);
    procedure MoveBlockDownClick(Sender: TObject);
    procedure WrapCiteClick(Sender: TObject);
    procedure UnwrapCiteClick(Sender: TObject);
    procedure NoteClick(Sender: TObject);
    procedure SectionAddClick(Sender: TObject);
    procedure SectionDelClick(Sender: TObject);
    procedure SectionUpClick(Sender: TObject);
    procedure SectionDownClick(Sender: TObject);
    procedure SectionIndentClick(Sender: TObject);
    procedure SectionOutdentClick(Sender: TObject);
    function CurrentTreeItem: TEditorTreeItem;
    function CurrentSection: TSection;
    function CurrentBody: TBody;
    procedure RefreshBlocksAndSelect(ASection: TSection; ABlock: TFb2Object);

    { --- M4: новая книга, поиск, обложка, предпросмотр, drag&drop ------ }
    procedure NewClick(Sender: TObject);
    procedure FindClick(Sender: TObject);
    procedure CoverClick(Sender: TObject);
    procedure InlineImageClick(Sender: TObject);
    procedure PreviewOptionsChanged(Sender: TObject);
    procedure PreviewScrolled(Sender: TObject);
    procedure PreviewSyncTimerTick(Sender: TObject);
    procedure BlocksSelected(Sender: TObject);
    procedure JumpPreviewToSelectedBlock;
    procedure SyncBlockFromPreview;
    function FindAnchorForItem(AItem: TFb2BlockItem): UnicodeString;
    procedure ClearPreviewAnchors;
    function BuildPreviewXml(AOnlySection: TSection;
      out AXml: UnicodeString): Boolean;
    procedure TreeDragOver(Sender, Source: TObject; X, Y: Integer;
      State: TDragState; var Accept: Boolean);
    procedure TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
    function MoveSectionByDrag(ASrcNode, ADstNode: TTreeNode): Boolean;
    procedure RefreshAfterTextEdit(ASection: TSection; ABlock: TFb2Object;
      AInTitle: Boolean);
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

    { --- M3: команды блоков и секций (доступны коду и тестам) --------- }
    { Добавить блок в выбранную секцию: p, subtitle, empty-line, cite,
      poem, table, image, epigraph. Возвращает созданный объект или nil. }
    function AddBlock(const AKind: string): TFb2Object;
    function DeleteSelectedBlock: Boolean;
    function MoveSelectedBlock(ADelta: Integer): Boolean;
    function WrapSelectedInCite: Boolean;
    function UnwrapSelectedCite: Boolean;
    function InsertNoteForSelection(const ANoteText: UnicodeString): Boolean;
    function EditComplexBlock(AItem: TFb2BlockItem): Boolean;
    { Выбрать узел секции в дереве (и показать её блоки). }
    function SelectSection(ASection: TSection): Boolean;
    function AddSectionToSelected: TSection;
    function DeleteSelectedSection: Boolean;
    function MoveSelectedSection(ADelta: Integer): Boolean;
    function IndentSelectedSection: Boolean;
    function OutdentSelectedSection: Boolean;

    { --- M4: команды (доступны коду и тестам) ------------------------- }
    function NewBook: Boolean;
    { Выделить секцию/блок найденного вхождения (поиск M4). }
    procedure GoToSearchMatch(const AMatch: TFb2SearchMatch);
    { Обновить списки/предпросмотр после правки текста из поиска. }
    procedure RefreshAfterSearchReplace(ASection: TSection;
      ABlock: TFb2Object; AInTitle: Boolean);
    { Переместить секцию перетаскиванием в дереве (M4; для тестов). }
    function DragMoveSection(ASrcSection, ADstSection: TSection): Boolean;
    { Включить/выключить предпросмотр только выбранной секции. }
    procedure SetPreviewSectionOnly(AValue: Boolean);
    { Открыть диалоги поиска/обложки (UI-команды; доступны тестам). }
    procedure ShowFindDialog;
    procedure ShowCoverEditor;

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

function NodeTreeItem(Node: TTreeNode): TEditorTreeItem;
begin
  if (Node <> nil) and (Node.Data <> nil) then
    Result := TEditorTreeItem(Node.Data)
  else
    Result := nil;
end;

function SectionContainingBlock(Sec: TSection; Block: TFb2Object): TSection;
var
  I: Integer;
  R: TSection;
begin
  Result := nil;
  if (Sec = nil) or (Block = nil) then
    Exit;
  if Sec.Content.IndexOf(Block) >= 0 then
    Exit(Sec);
  for I := 0 to Sec.Sections.Count - 1 do
    if Sec.Sections[I] is TSection then
    begin
      R := SectionContainingBlock(TSection(Sec.Sections[I]), Block);
      if R <> nil then
        Exit(R);
    end;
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
  FPreviewAnchors := TList.Create;
  BuildUi;
  FBlocks.SetDocument(FDoc);
  FPreviewTimer := TTimer.Create(Self);
  FPreviewTimer.Enabled := False;
  FPreviewTimer.Interval := 400;
  FPreviewTimer.OnTimer := @PreviewTimerTick;
  FPreviewSyncTimer := TTimer.Create(Self);
  FPreviewSyncTimer.Enabled := False;
  FPreviewSyncTimer.Interval := 220;
  FPreviewSyncTimer.OnTimer := @PreviewSyncTimerTick;
  FPreview.AddScrollListener(@PreviewScrolled);
  UpdateActions;
  UpdateStatus;
end;

destructor TFb2BookEditor.Destroy;
begin
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  if FPreviewSyncTimer <> nil then
    FPreviewSyncTimer.Enabled := False;
  if FPreview <> nil then
    FPreview.RemoveScrollListener(@PreviewScrolled);
  FDoc.OnChange := nil;
  FDoc.OnModifiedChange := nil;
  if FBlocks <> nil then
    FBlocks.ShowSection(nil); { освободить виды до освобождения книги }
  ClearPreviewAnchors;
  FreeAndNil(FPreviewAnchors);
  FreeAndNil(FPreviewSyncTimer);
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

function TFb2BookEditor.NewHintButton(AParent: TWinControl;
  const ACaption, AHint: string; ALeft, ATop, AWidth: Integer;
  AHandler: TNotifyEvent): TButton;
begin
  Result := NewButton(AParent, ACaption, ALeft, ATop, AWidth);
  Result.Hint := AHint;
  Result.ShowHint := True;
  Result.OnClick := AHandler;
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

  FBtnNew := NewButton(FTopPanel, 'Новый', 6, 5, 62);
  FBtnNew.Hint := 'Создать новую книгу с нуля';
  FBtnNew.ShowHint := True;
  FBtnNew.OnClick := @NewClick;
  FBtnOpen := NewButton(FTopPanel, 'Открыть…', 72, 5, 86);
  FBtnOpen.OnClick := @OpenClick;
  FBtnSave := NewButton(FTopPanel, 'Сохранить', 162, 5, 88);
  FBtnSave.OnClick := @SaveClick;
  FBtnSaveAs := NewButton(FTopPanel, 'Сохранить как…', 254, 5, 112);
  FBtnSaveAs.OnClick := @SaveAsClick;
  FBtnUndo := NewButton(FTopPanel, 'Отменить', 380, 5, 80);
  FBtnUndo.OnClick := @UndoClick;
  FBtnRedo := NewButton(FTopPanel, 'Повторить', 464, 5, 80);
  FBtnRedo.OnClick := @RedoClick;
  FBtnValidate := NewButton(FTopPanel, 'Проверить', 558, 5, 82);
  FBtnValidate.OnClick := @ValidateClick;
  FBtnMeta := NewButton(FTopPanel, 'Описание…', 644, 5, 88);
  FBtnMeta.OnClick := @MetaClick;
  FBtnCover := NewButton(FTopPanel, 'Обложка…', 736, 5, 88);
  FBtnCover.Hint := 'Выбрать/заменить/убрать обложку книги';
  FBtnCover.ShowHint := True;
  FBtnCover.OnClick := @CoverClick;
  FBtnFind := NewButton(FTopPanel, 'Найти…', 828, 5, 72);
  FBtnFind.Hint := 'Поиск и замена по тексту книги';
  FBtnFind.ShowHint := True;
  FBtnFind.OnClick := @FindClick;
end;

procedure TFb2BookEditor.BuildLeft;
begin
  FStructPanel := TPanel.Create(Self);
  FStructPanel.Parent := Self;
  FStructPanel.Width := 220;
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

  FStructButtons := TPanel.Create(Self);
  FStructButtons.Parent := FStructPanel;
  FStructButtons.Align := alBottom;
  FStructButtons.Height := 34;
  FStructButtons.BevelOuter := bvNone;
  FStructButtons.Caption := '';
  FBtnSecAdd := NewHintButton(FStructButtons, '+', 'Добавить секцию', 4, 3, 30, @SectionAddClick);
  FBtnSecDel := NewHintButton(FStructButtons, '−', 'Удалить выбранную секцию', 38, 3, 30, @SectionDelClick);
  FBtnSecUp := NewHintButton(FStructButtons, '↑', 'Секцию выше', 72, 3, 30, @SectionUpClick);
  FBtnSecDown := NewHintButton(FStructButtons, '↓', 'Секцию ниже', 106, 3, 30, @SectionDownClick);
  FBtnSecIndent := NewHintButton(FStructButtons, '→', 'Вложить в предыдущую секцию', 140, 3, 34, @SectionIndentClick);
  FBtnSecOutdent := NewHintButton(FStructButtons, '←', 'Вынести из родительской секции', 178, 3, 34, @SectionOutdentClick);

  FTree := TTreeView.Create(Self);
  FTree.Parent := FStructPanel;
  FTree.Align := alClient;
  FTree.ReadOnly := True;
  FTree.HideSelection := False;
  FTree.OnSelectionChanged := @TreeSelectionChanged;
  FTree.DragMode := dmAutomatic;
  FTree.OnDragOver := @TreeDragOver;
  FTree.OnDragDrop := @TreeDragDrop;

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

  FPreviewBar := TPanel.Create(Self);
  FPreviewBar.Parent := FPreviewHost;
  FPreviewBar.Align := alTop;
  FPreviewBar.Height := 28;
  FPreviewBar.BevelOuter := bvNone;
  FPreviewBar.Caption := '';

  FChkPreviewSection := TCheckBox.Create(Self);
  FChkPreviewSection.Parent := FPreviewBar;
  FChkPreviewSection.SetBounds(4, 4, 112, 20);
  FChkPreviewSection.Caption := 'Только секция';
  FChkPreviewSection.Hint := 'Показывать в предпросмотре только выбранную секцию';
  FChkPreviewSection.ShowHint := True;
  FChkPreviewSection.OnClick := @PreviewOptionsChanged;

  FChkPreviewSync := TCheckBox.Create(Self);
  FChkPreviewSync.Parent := FPreviewBar;
  FChkPreviewSync.SetBounds(122, 4, 190, 20);
  FChkPreviewSync.Caption := 'Синхронизация с блоком';
  FChkPreviewSync.Hint := 'Переходить к блоку в предпросмотре и выбирать блок при прокрутке';
  FChkPreviewSync.ShowHint := True;
  FChkPreviewSync.Checked := True;
  FChkPreviewSync.OnClick := @PreviewOptionsChanged;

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
  FBtnInlineImage := NewButton(FFormatPanel, 'Карт.▣', 332, 3, 74);
  FBtnInlineImage.Hint := 'Изменить inline-картинку (□) под курсором';
  FBtnInlineImage.ShowHint := True;
  FBtnInlineImage.OnClick := @InlineImageClick;

  FHintLabel := TLabel.Create(Self);
  FHintLabel.Parent := FFormatPanel;
  FHintLabel.AutoSize := True;
  FHintLabel.Left := 414;
  FHintLabel.Top := 9;
  FHintLabel.Caption := 'Двойной клик — правка блока; выделите текст и нажмите стиль';
  FHintLabel.Font.Color := clGray;

  { Панель операций с блоками (M3): добавление, удаление, перемещение,
    обёртка/развёртка cite, сноска. }
  FBlockPanel := TPanel.Create(Self);
  FBlockPanel.Parent := FTabBlocks;
  FBlockPanel.Align := alTop;
  FBlockPanel.Height := 62;
  FBlockPanel.BevelOuter := bvNone;
  FBlockPanel.Caption := '';

  NewHintButton(FBlockPanel, '+Абз', 'Добавить абзац', 4, 3, 46, @AddParagraphClick);
  NewHintButton(FBlockPanel, '+Подзаг', 'Добавить подзаголовок', 54, 3, 64, @AddSubtitleClick);
  NewHintButton(FBlockPanel, '+Цитата', 'Добавить цитату', 122, 3, 64, @AddCiteClick);
  NewHintButton(FBlockPanel, '+Стихи', 'Добавить стихотворение', 190, 3, 54, @AddPoemClick);
  NewHintButton(FBlockPanel, '+Табл', 'Добавить таблицу', 248, 3, 50, @AddTableClick);
  NewHintButton(FBlockPanel, '+Картинка', 'Добавить картинку', 302, 3, 72, @AddImageClick);
  NewHintButton(FBlockPanel, '+Пустая', 'Добавить пустую строку', 378, 3, 58, @AddEmptyLineClick);
  NewHintButton(FBlockPanel, '+Эпигр', 'Добавить эпиграф секции', 440, 3, 60, @AddEpigraphClick);

  NewHintButton(FBlockPanel, 'Удалить', 'Удалить выбранный блок', 4, 33, 64, @DeleteBlockClick);
  NewHintButton(FBlockPanel, '↑', 'Переместить блок выше', 72, 33, 28, @MoveBlockUpClick);
  NewHintButton(FBlockPanel, '↓', 'Переместить блок ниже', 104, 33, 28, @MoveBlockDownClick);
  NewHintButton(FBlockPanel, 'В цитату', 'Обернуть блок в цитату', 136, 33, 74, @WrapCiteClick);
  NewHintButton(FBlockPanel, 'Развернуть', 'Развернуть цитату в блоки секции', 214, 33, 84, @UnwrapCiteClick);
  NewHintButton(FBlockPanel, 'Сноска…', 'Сделать из выделения ссылку-сноску с примечанием', 302, 33, 76, @NoteClick);

  FBlocks := TFb2BlockList.Create(Self);
  FBlocks.Parent := FTabBlocks;
  FBlocks.Align := alClient;
  FBlocks.OnChanged := @BlocksChanged;
  FBlocks.OnStatus := @BlocksStatus;
  FBlocks.OnEditComplex := @ComplexEditRequest;
  FBlocks.OnSelect := @BlocksSelected;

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
  if (FChkPreviewSection <> nil) and FChkPreviewSection.Checked then
    RefreshPreview;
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
  if FBtnCover <> nil then
    FBtnCover.Enabled := HasBook and not FSourceMode;
  if FBtnFind <> nil then
    FBtnFind.Enabled := HasBook and not FSourceMode;
  if FBtnInlineImage <> nil then
    FBtnInlineImage.Enabled := HasBook;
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

type
  TFb2PreviewIdChange = class
  public
    Obj: TFb2Object;
    OldId: UnicodeString;
  end;

function PreviewGetId(Obj: TFb2Object): UnicodeString;
begin
  Result := '';
  if Obj is TSection then
    Result := TSection(Obj).Id
  else if Obj is TEpigraph then
    Result := TEpigraph(Obj).Id
  else if Obj is TParagraph then
    Result := TParagraph(Obj).Id
  else if Obj is TSubtitle then
    Result := TSubtitle(Obj).Id
  else if Obj is TCite then
    Result := TCite(Obj).Id
  else if Obj is TPoem then
    Result := TPoem(Obj).Id
  else if Obj is TTable then
    Result := TTable(Obj).Id
  else if Obj is fb2_structures.TImage then
    Result := fb2_structures.TImage(Obj).Id;
end;

procedure PreviewSetId(Obj: TFb2Object; const V: UnicodeString);
begin
  if Obj is TSection then
    TSection(Obj).Id := V
  else if Obj is TEpigraph then
    TEpigraph(Obj).Id := V
  else if Obj is TParagraph then
    TParagraph(Obj).Id := V
  else if Obj is TSubtitle then
    TSubtitle(Obj).Id := V
  else if Obj is TCite then
    TCite(Obj).Id := V
  else if Obj is TPoem then
    TPoem(Obj).Id := V
  else if Obj is TTable then
    TTable(Obj).Id := V
  else if Obj is fb2_structures.TImage then
    fb2_structures.TImage(Obj).Id := V;
end;

procedure TFb2BookEditor.ClearPreviewAnchors;
var
  I: Integer;
begin
  if FPreviewAnchors = nil then
    Exit;
  for I := 0 to FPreviewAnchors.Count - 1 do
    TObject(FPreviewAnchors[I]).Free;
  FPreviewAnchors.Clear;
end;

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

function TFb2BookEditor.BuildPreviewXml(AOnlySection: TSection;
  out AXml: UnicodeString): Boolean;
var
  Changes: TList;
  Used: TStringList;
  Counter, I, J: Integer;
  TempBook: TFictionBook;
  TempBody: TBody;
  Writer: TFb2Writer;
  Ch: TFb2PreviewIdChange;

  procedure AddAnchor(const AAnchor: UnicodeString; ASection: TSection;
    ABlock: TFb2Object);
  var
    E: TPreviewAnchorItem;
  begin
    if AAnchor = '' then
      Exit;
    E := TPreviewAnchorItem.Create;
    E.Anchor := AAnchor;
    E.Section := ASection;
    E.Block := ABlock;
    FPreviewAnchors.Add(E);
  end;

  procedure AssignAnchor(Obj: TFb2Object; ASection: TSection;
    AMapAsTitle: Boolean);
  var
    NewId: UnicodeString;
  begin
    if Obj = nil then
      Exit;
    NewId := PreviewGetId(Obj);
    if NewId = '' then
    begin
      repeat
        Inc(Counter);
        NewId := 'blk-' + IntToStr(Counter);
      until Used.IndexOf(NewId) < 0;
      Used.Add(NewId);
      Ch := TFb2PreviewIdChange.Create;
      Ch.Obj := Obj;
      Ch.OldId := '';
      Changes.Add(Ch);
      PreviewSetId(Obj, NewId);
    end
    else if Used.IndexOf(NewId) < 0 then
      Used.Add(NewId);
    if AMapAsTitle then
      AddAnchor(NewId, ASection, nil)
    else
      AddAnchor(NewId, ASection, Obj);
  end;

  procedure VisitSection(Sec: TSection);
  var
    K: Integer;
    Obj: TFb2Object;
  begin
    if Sec = nil then
      Exit;
    if Sec.Title <> nil then
      AssignAnchor(Sec, Sec, True);
    for K := 0 to Sec.Epigraphs.Count - 1 do
      if Sec.Epigraphs[K] is TEpigraph then
        AssignAnchor(Sec.Epigraphs[K], Sec, False);
    for K := 0 to Sec.Content.Count - 1 do
    begin
      Obj := Sec.Content[K];
      if (Obj is TParagraph) or (Obj is TSubtitle) or (Obj is TCite) or
         (Obj is TPoem) or (Obj is TTable) or
         (Obj is fb2_structures.TImage) then
        AssignAnchor(Obj, Sec, False);
    end;
    for K := 0 to Sec.Sections.Count - 1 do
      if Sec.Sections[K] is TSection then
        VisitSection(TSection(Sec.Sections[K]));
  end;

begin
  Result := False;
  AXml := '';
  ClearPreviewAnchors;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Changes := TList.Create;
  Used := TStringList.Create;
  try
    Counter := 0;
    if AOnlySection <> nil then
      VisitSection(AOnlySection)
    else
      for I := 0 to FDoc.Book.Bodies.Count - 1 do
        if FDoc.Book.Bodies[I] is TBody then
          for J := 0 to TBody(FDoc.Book.Bodies[I]).Sections.Count - 1 do
            if TBody(FDoc.Book.Bodies[I]).Sections[J] is TSection then
              VisitSection(TSection(TBody(FDoc.Book.Bodies[I]).Sections[J]));
    if AOnlySection = nil then
      AXml := FDoc.ToXml
    else
    begin
      TempBook := TFictionBook.Create;
      try
        if FDoc.Book.Description <> nil then
          TempBook.Description :=
            TDescription(CloneObject(FDoc.Book.Description));
        FreeAndNil(TempBook.Stylesheets);
        TempBook.Stylesheets := CloneList(FDoc.Book.Stylesheets);
        FreeAndNil(TempBook.Binaries);
        TempBook.Binaries := CloneList(FDoc.Book.Binaries);
        TempBody := TBody.Create;
        TempBook.Bodies.Add(TempBody);
        TempBody.Sections.Add(TSection(CloneObject(AOnlySection)));
        Writer := TFb2Writer.Create;
        try
          AXml := Writer.ToXML(TempBook);
        finally
          Writer.Free;
        end;
      finally
        TempBook.Free;
      end;
    end;
    Result := AXml <> '';
  finally
    for I := Changes.Count - 1 downto 0 do
    begin
      Ch := TFb2PreviewIdChange(Changes[I]);
      PreviewSetId(Ch.Obj, Ch.OldId);
      Ch.Free;
    end;
    Changes.Free;
    Used.Free;
  end;
end;

procedure TFb2BookEditor.RefreshPreview;
var
  Xml: UnicodeString;
  Raw: RawByteString;
  St: TMemoryStream;
  OnlySec: TSection;
begin
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  FPreviewDirty := False;
  if (FPreview = nil) or (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  OnlySec := nil;
  if (FChkPreviewSection <> nil) and FChkPreviewSection.Checked then
    OnlySec := CurrentSection;
  if not BuildPreviewXml(OnlySec, Xml) then
    Exit;
  if Xml = '' then
    Exit;
  FPreviewSyncing := True;
  try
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
  finally
    FPreviewSyncing := False;
  end;
  if (FChkPreviewSync <> nil) and FChkPreviewSync.Checked then
    JumpPreviewToSelectedBlock;
end;

function TFb2BookEditor.FindAnchorForItem(AItem: TFb2BlockItem): UnicodeString;
var
  I: Integer;
  E: TPreviewAnchorItem;
begin
  Result := '';
  if (AItem = nil) or (FPreviewAnchors = nil) then
    Exit;
  for I := 0 to FPreviewAnchors.Count - 1 do
  begin
    E := TPreviewAnchorItem(FPreviewAnchors[I]);
    if AItem.Kind = fbkTitle then
    begin
      if (E.Block = nil) and (E.Section = AItem.Section) and
         (AItem.Section <> nil) and (AItem.Section.Title <> nil) then
        Exit(E.Anchor);
    end
    else if (AItem.Block <> nil) and (E.Block = AItem.Block) then
      Exit(E.Anchor);
  end;
end;

procedure TFb2BookEditor.JumpPreviewToSelectedBlock;
var
  AItem: TFb2BlockItem;
  Anchor: UnicodeString;
begin
  if FPreviewSyncing or (FPreview = nil) or (FChkPreviewSync = nil) or
     not FChkPreviewSync.Checked then
    Exit;
  AItem := FBlocks.SelectedItem;
  if AItem = nil then
    Exit;
  Anchor := FindAnchorForItem(AItem);
  if Anchor = '' then
    Exit;
  FPreviewSyncing := True;
  try
    FPreview.GoToAnchor(Anchor);
  finally
    FPreviewSyncing := False;
  end;
end;

procedure TFb2BookEditor.BlocksSelected(Sender: TObject);
begin
  JumpPreviewToSelectedBlock;
end;

procedure TFb2BookEditor.PreviewOptionsChanged(Sender: TObject);
begin
  RefreshPreview;
end;

procedure TFb2BookEditor.SetPreviewSectionOnly(AValue: Boolean);
begin
  if FChkPreviewSection = nil then
    Exit;
  FChkPreviewSection.Checked := AValue;
  RefreshPreview;
end;

procedure TFb2BookEditor.PreviewScrolled(Sender: TObject);
begin
  if FPreviewSyncing or (FChkPreviewSync = nil) or
     not FChkPreviewSync.Checked then
    Exit;
  if FPreviewSyncTimer <> nil then
  begin
    FPreviewSyncTimer.Enabled := False;
    FPreviewSyncTimer.Enabled := True;
  end;
end;

procedure TFb2BookEditor.PreviewSyncTimerTick(Sender: TObject);
begin
  if FPreviewSyncTimer <> nil then
    FPreviewSyncTimer.Enabled := False;
  if not FPreviewSyncing then
    SyncBlockFromPreview;
end;

procedure TFb2BookEditor.SyncBlockFromPreview;
var
  Pos, I, Y, BestY, Idx: Integer;
  E, BestE: TPreviewAnchorItem;
begin
  if (FPreview = nil) or (FPreviewAnchors = nil) or
     (FPreviewAnchors.Count = 0) then
    Exit;
  Pos := FPreview.ScrollPosition + 4;
  BestE := nil;
  BestY := -1;
  for I := 0 to FPreviewAnchors.Count - 1 do
  begin
    E := TPreviewAnchorItem(FPreviewAnchors[I]);
    Y := FPreview.AnchorPosition(E.Anchor);
    if (Y >= 0) and (Y <= Pos) and (Y >= BestY) then
    begin
      BestY := Y;
      BestE := E;
    end;
  end;
  if BestE = nil then
    Exit;
  if (BestE.Section <> nil) and (FBlocks.Section <> BestE.Section) then
  begin
    if not SelectSection(BestE.Section) then
      Exit;
  end;
  if BestE.Block <> nil then
  begin
    Idx := FBlocks.IndexOfBlock(BestE.Block);
    if Idx >= 0 then
      FBlocks.SelectBlockIndex(Idx);
  end
  else if (BestE.Section <> nil) and (BestE.Section.Title <> nil) and
     (FBlocks.BlockCount > 0) and
     (FBlocks.BlockItem(0).Kind = fbkTitle) then
    FBlocks.SelectBlockIndex(0);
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
  Target, Msg: UnicodeString;
  Path: string;
  Fixed, IssueCount: Integer;
  Issues: TTextList;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
  begin
    SetInfo('Нет загруженной книги');
    Exit;
  end;
  { Нормализация перед сохранением: контент смешанных секций — в
    анонимную подсекцию (иначе writer обернёт его при записи). }
  Path := SelectedPath;
  FPendingPath := Path;
  FStructureDirty := True;
  Fixed := 0;
  try
    Fixed := FDoc.NormalizeForSave;
    if FStructureDirty then
    begin
      { Изменений не было — событие не пришло, сбрасываем флаги. }
      FStructureDirty := False;
      FPendingPath := '';
    end;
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
    Issues := TTextList.Create;
    try
      ValidateBook(FDoc.Book, Issues);
      IssueCount := Issues.Count;
    finally
      Issues.Free;
    end;
    Msg := 'Сохранено: ' + Target;
    if Fixed > 0 then
      Msg := Msg + ' (обёрнуто смешанных секций: ' + IntToStr(Fixed) + ')';
    if IssueCount > 0 then
      Msg := Msg + '; замечаний: ' + IntToStr(IssueCount);
    SetInfo(Msg);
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

{ ===================== M3: блоки, секции, диалоги ===================== }

function TFb2BookEditor.CurrentTreeItem: TEditorTreeItem;
begin
  Result := NodeTreeItem(FTree.Selected);
end;

function TFb2BookEditor.CurrentSection: TSection;
var
  Item: TEditorTreeItem;
  Child: TTreeNode;
begin
  Result := nil;
  Item := CurrentTreeItem;
  if Item = nil then
    Exit;
  if Item.Section <> nil then
    Exit(Item.Section);
  if FTree.Selected = nil then
    Exit;
  Child := FTree.Selected.GetFirstChild;
  while Child <> nil do
  begin
    Item := NodeTreeItem(Child);
    if (Item <> nil) and (Item.Section <> nil) then
      Exit(Item.Section);
    Child := Child.GetNextSibling;
  end;
end;

function TFb2BookEditor.CurrentBody: TBody;
var
  Item: TEditorTreeItem;
begin
  Result := nil;
  Item := CurrentTreeItem;
  if Item <> nil then
    Result := Item.Body;
end;

procedure TFb2BookEditor.RefreshBlocksAndSelect(ASection: TSection;
  ABlock: TFb2Object);
var
  Idx: Integer;
begin
  if ASection = nil then
    Exit;
  FBlocks.ShowSection(ASection);
  if ABlock <> nil then
  begin
    Idx := FBlocks.IndexOfBlock(ABlock);
    if Idx >= 0 then
      FBlocks.SelectBlockIndex(Idx);
  end;
  SchedulePreview;
  UpdateActions;
  UpdateStatus;
end;

function TFb2BookEditor.AddBlock(const AKind: string): TFb2Object;
var
  Sec: TSection;
  Item: TFb2BlockItem;
  AfterBlock, NewObj: TFb2Object;
  C: TCite;
  P: TPoem;
  St: TStanza;
  T: TTable;
  Row: TTableRow;
  Ep: TEpigraph;
  Bin: TBinary;
  Idx: Integer;
  Wrapped: Boolean;
  TargetSec: TSection;
  Path: string;
begin
  Result := nil;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Sec := CurrentSection;
  if Sec = nil then
    Exit;
  if AKind = 'epigraph' then
  begin
    Ep := FDoc.AddEpigraph(Sec);
    if Ep = nil then
      Exit;
    RefreshBlocksAndSelect(Sec, Ep);
    SetInfo('Эпиграф добавлен');
    Exit(Ep);
  end;
  Item := FBlocks.SelectedItem;
  AfterBlock := nil;
  if (Item <> nil) and (Item.Block <> nil) and
     (Item.Kind in [fbkParagraph, fbkSubtitle, fbkEmptyLine, fbkCite,
       fbkPoem, fbkTable, fbkImage]) and
     (Sec.Content.IndexOf(Item.Block) >= 0) then
    AfterBlock := Item.Block;
  if AKind = 'p' then
    NewObj := TParagraph.Create
  else if AKind = 'subtitle' then
    NewObj := TSubtitle.Create
  else if AKind = 'empty-line' then
    NewObj := TEmptyLine.Create
  else if AKind = 'cite' then
  begin
    C := TCite.Create;
    C.Items.Add(TParagraph.Create);
    NewObj := C;
  end
  else if AKind = 'poem' then
  begin
    P := TPoem.Create;
    St := TStanza.Create;
    St.Verses.Add(TParagraph.Create);
    P.Items.Add(St);
    NewObj := P;
  end
  else if AKind = 'table' then
  begin
    T := TTable.Create;
    Row := TTableRow.Create;
    Row.Cells.Add(TTableCell.Create('td'));
    T.Rows.Add(Row);
    NewObj := T;
  end
  else if AKind = 'image' then
  begin
    NewObj := fb2_structures.TImage.Create;
    if (FDoc.Book.Binaries.Count > 0) and
       (FDoc.Book.Binaries[0] is TBinary) then
    begin
      Bin := TBinary(FDoc.Book.Binaries[0]);
      fb2_structures.TImage(NewObj).Href := '#' + Bin.Id;
    end;
  end;
  if NewObj = nil then
    Exit;
  Wrapped := Sec.Sections.Count > 0;
  if Wrapped then
  begin
    Path := SelectedPath;
    FPendingPath := Path;
    FStructureDirty := True;
  end;
  if not FDoc.AddBlock(Sec, NewObj, AfterBlock) then
  begin
    if Wrapped then
    begin
      FStructureDirty := False;
      FPendingPath := '';
    end;
    FreeAndNil(NewObj);
    Exit;
  end;
  Result := NewObj;
  if Wrapped then
  begin
    if FStructureDirty then
    begin
      FStructureDirty := False;
      RebuildTree;
    end;
    TargetSec := SectionContainingBlock(Sec, NewObj);
    if TargetSec = nil then
      TargetSec := Sec;
    if TargetSec <> Sec then
      SelectSection(TargetSec)
    else
      RefreshBlocksAndSelect(Sec, NewObj);
  end
  else
    RefreshBlocksAndSelect(Sec, NewObj);
  if AKind = 'p' then
  begin
    Idx := FBlocks.IndexOfBlock(NewObj);
    if Idx >= 0 then
      FBlocks.EditBlock(Idx);
  end;
  SetInfo('Блок добавлен');
end;

function TFb2BookEditor.DeleteSelectedBlock: Boolean;
var
  Item: TFb2BlockItem;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Sec := CurrentSection;
  Item := FBlocks.SelectedItem;
  if (Sec = nil) or (Item = nil) then
    Exit;
  if Item.Kind = fbkTitle then
  begin
    SetInfo('Заголовок секции не удаляется');
    Exit;
  end;
  if Item.Kind = fbkEpigraph then
    Result := FDoc.DeleteEpigraph(Sec, TEpigraph(Item.Block))
  else if Item.Block <> nil then
    Result := FDoc.DeleteBlock(Sec, Item.Block);
  if Result then
  begin
    RefreshBlocksAndSelect(Sec, nil);
    SetInfo('Блок удалён');
  end;
end;

function TFb2BookEditor.MoveSelectedBlock(ADelta: Integer): Boolean;
var
  Item: TFb2BlockItem;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) or (ADelta = 0) then
    Exit;
  Sec := CurrentSection;
  Item := FBlocks.SelectedItem;
  if (Sec = nil) or (Item = nil) or (Item.Kind = fbkTitle) then
    Exit;
  if Item.Kind = fbkEpigraph then
    Result := FDoc.MoveEpigraph(Sec, TEpigraph(Item.Block), ADelta)
  else if Item.Block <> nil then
    Result := FDoc.MoveBlock(Sec, Item.Block, ADelta);
  if Result then
  begin
    RefreshBlocksAndSelect(Sec, Item.Block);
    SetInfo('Блок перемещён');
  end;
end;

function TFb2BookEditor.WrapSelectedInCite: Boolean;
var
  Item: TFb2BlockItem;
  Sec: TSection;
  Cite: TCite;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Sec := CurrentSection;
  Item := FBlocks.SelectedItem;
  if (Sec = nil) or (Item = nil) or (Item.Block = nil) then
    Exit;
  Cite := FDoc.WrapBlockInCite(Sec, Item.Block);
  if Cite = nil then
  begin
    SetInfo('Этот блок нельзя обернуть в цитату');
    Exit;
  end;
  RefreshBlocksAndSelect(Sec, Cite);
  SetInfo('Блок обёрнут в цитату');
  Result := True;
end;

function TFb2BookEditor.UnwrapSelectedCite: Boolean;
var
  Item: TFb2BlockItem;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Sec := CurrentSection;
  Item := FBlocks.SelectedItem;
  if (Sec = nil) or (Item = nil) or not (Item.Block is TCite) then
  begin
    SetInfo('Выберите цитату для развёртки');
    Exit;
  end;
  Result := FDoc.UnwrapCite(Sec, TCite(Item.Block));
  if Result then
  begin
    RefreshBlocksAndSelect(Sec, nil);
    SetInfo('Цитата развёрнута');
  end;
end;

function TFb2BookEditor.InsertNoteForSelection(
  const ANoteText: UnicodeString): Boolean;
var
  NoteId: UnicodeString;
  Path: string;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Path := SelectedPath;
  FPendingPath := Path;
  FStructureDirty := True;
  try
    Result := FBlocks.InsertNoteLink(ANoteText, NoteId);
  except
    FStructureDirty := False;
    raise;
  end;
  if not Result then
  begin
    FStructureDirty := False;
    FPendingPath := '';
    Exit;
  end;
  SetInfo('Сноска добавлена: #' + NoteId);
  UpdateActions;
  UpdateStatus;
end;

function TFb2BookEditor.EditComplexBlock(AItem: TFb2BlockItem): Boolean;
var
  Ok: Boolean;
  Sec: TSection;
  Path: string;
  Block: TFb2Object;
  Kind: TFb2BlockKind;
  Idx: Integer;
begin
  Result := False;
  if (AItem = nil) or (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Kind := AItem.Kind;
  if not (Kind in [fbkEpigraph, fbkCite, fbkPoem, fbkTable, fbkImage]) then
    Exit;
  Sec := AItem.Section;
  Block := AItem.Block;
  Path := SelectedPath;
  FDoc.BeginBatch;
  Ok := False;
  try
    try
      case Kind of
        fbkEpigraph, fbkCite:
          Ok := EditContainerBlock(FDoc, Block);
        fbkPoem:
          if Block is TPoem then
            Ok := EditPoemBlock(FDoc, TPoem(Block));
        fbkTable:
          if Block is TTable then
            Ok := EditTableBlock(FDoc, TTable(Block));
        fbkImage:
          if Block is fb2_structures.TImage then
            Ok := EditImageBlock(FDoc, fb2_structures.TImage(Block));
      end;
    except
      on E: Exception do
      begin
        FBlocks.ShowSection(nil);
        FPendingPath := Path;
        FStructureDirty := True;
        FDoc.RollbackBatch;
        if FStructureDirty then
        begin
          FStructureDirty := False;
          RebuildTree;
        end;
        SetInfo('Ошибка редактора блока: ' + E.Message);
        UpdateActions;
        UpdateStatus;
        Exit(False);
      end;
    end;
    if Ok then
    begin
      FDoc.CommitBatch;
      if Sec <> nil then
      begin
        FBlocks.ShowSection(Sec);
        if Block <> nil then
        begin
          Idx := FBlocks.IndexOfBlock(Block);
          if Idx >= 0 then
            FBlocks.SelectBlockIndex(Idx);
        end;
      end;
      SetInfo('Блок изменён');
    end
    else
    begin
      { Откат заменяет книгу снимком — сначала убрать виды блоков. }
      FBlocks.ShowSection(nil);
      FPendingPath := Path;
      FStructureDirty := True;
      FDoc.RollbackBatch;
      if FStructureDirty then
      begin
        FStructureDirty := False;
        RebuildTree;
      end;
      SetInfo('Изменения блока отменены');
    end;
  finally
    UpdateActions;
    UpdateStatus;
    SchedulePreview;
  end;
  Result := Ok;
end;

procedure TFb2BookEditor.ComplexEditRequest(Sender: TObject;
  AItem: TFb2BlockItem);
begin
  EditComplexBlock(AItem);
end;

procedure TFb2BookEditor.AddParagraphClick(Sender: TObject);
begin
  AddBlock('p');
end;

procedure TFb2BookEditor.AddSubtitleClick(Sender: TObject);
begin
  AddBlock('subtitle');
end;

procedure TFb2BookEditor.AddCiteClick(Sender: TObject);
begin
  AddBlock('cite');
end;

procedure TFb2BookEditor.AddPoemClick(Sender: TObject);
begin
  AddBlock('poem');
end;

procedure TFb2BookEditor.AddTableClick(Sender: TObject);
begin
  AddBlock('table');
end;

procedure TFb2BookEditor.AddImageClick(Sender: TObject);
begin
  AddBlock('image');
end;

procedure TFb2BookEditor.AddEmptyLineClick(Sender: TObject);
begin
  AddBlock('empty-line');
end;

procedure TFb2BookEditor.AddEpigraphClick(Sender: TObject);
begin
  AddBlock('epigraph');
end;

procedure TFb2BookEditor.DeleteBlockClick(Sender: TObject);
begin
  DeleteSelectedBlock;
end;

procedure TFb2BookEditor.MoveBlockUpClick(Sender: TObject);
begin
  MoveSelectedBlock(-1);
end;

procedure TFb2BookEditor.MoveBlockDownClick(Sender: TObject);
begin
  MoveSelectedBlock(1);
end;

procedure TFb2BookEditor.WrapCiteClick(Sender: TObject);
begin
  WrapSelectedInCite;
end;

procedure TFb2BookEditor.UnwrapCiteClick(Sender: TObject);
begin
  UnwrapSelectedCite;
end;

procedure TFb2BookEditor.NoteClick(Sender: TObject);
var
  NoteText: string;
begin
  if (FBlocks = nil) or not FBlocks.Editing then
  begin
    SetInfo('Сначала откройте блок на правку (двойной клик) и выделите текст');
    Exit;
  end;
  NoteText := '';
  if not InputQuery('Сноска', 'Текст примечания:', NoteText) then
    Exit;
  if Trim(NoteText) = '' then
    Exit;
  InsertNoteForSelection(UTF8ToString(NoteText));
end;

function TFb2BookEditor.SelectSection(ASection: TSection): Boolean;
var
  I: Integer;
  Target, Anc: TTreeNode;
  Item: TEditorTreeItem;
begin
  Result := False;
  if (FTree = nil) or (ASection = nil) then
    Exit;
  for I := 0 to FTree.Items.Count - 1 do
  begin
    Item := NodeTreeItem(FTree.Items[I]);
    if (Item <> nil) and (Item.Section = ASection) then
    begin
      Target := FTree.Items[I];
      Anc := Target.Parent;
      while Anc <> nil do
      begin
        Anc.Expand(False);
        Anc := Anc.Parent;
      end;
      FTreeUpdating := True;
      try
        Target.Selected := True;
      finally
        FTreeUpdating := False;
      end;
      ShowTreeNode(Target);
      UpdateStatus;
      Exit(True);
    end;
  end;
end;

function TFb2BookEditor.AddSectionToSelected: TSection;
var
  Item: TEditorTreeItem;
  Body: TBody;
  ParentSec: TSection;
  Path: string;
begin
  Result := nil;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Item := CurrentTreeItem;
  if Item = nil then
    Exit;
  Body := Item.Body;
  if Body = nil then
    Exit;
  if Item.Section <> nil then
    ParentSec := Item.Section
  else
    ParentSec := nil;
  Path := SelectedPath;
  FPendingPath := Path;
  FStructureDirty := True;
  try
    Result := FDoc.AddSection(Body, ParentSec);
  except
    FStructureDirty := False;
    FPendingPath := '';
    raise;
  end;
  if Result = nil then
  begin
    FStructureDirty := False;
    FPendingPath := '';
    Exit;
  end;
  SelectSection(Result);
  SetInfo('Секция добавлена');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

function TFb2BookEditor.DeleteSelectedSection: Boolean;
var
  Item: TEditorTreeItem;
  Body: TBody;
  Sec: TSection;
  Path: string;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Item := CurrentTreeItem;
  if (Item = nil) or (Item.Section = nil) then
  begin
    SetInfo('Выберите секцию для удаления');
    Exit;
  end;
  Body := Item.Body;
  Sec := Item.Section;
  if Body = nil then
    Exit;
  Path := SelectedPath;
  FPendingPath := Path;
  FStructureDirty := True;
  try
    Result := FDoc.DeleteSection(Body, Sec);
  except
    FStructureDirty := False;
    FPendingPath := '';
    raise;
  end;
  if not Result then
  begin
    FStructureDirty := False;
    FPendingPath := '';
    SetInfo('Секцию удалить нельзя (единственная в теле?)');
    Exit;
  end;
  SetInfo('Секция удалена');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

function TFb2BookEditor.MoveSelectedSection(ADelta: Integer): Boolean;
var
  Item: TEditorTreeItem;
  Body: TBody;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) or (ADelta = 0) then
    Exit;
  Item := CurrentTreeItem;
  if (Item = nil) or (Item.Section = nil) then
  begin
    SetInfo('Выберите секцию');
    Exit;
  end;
  Body := Item.Body;
  Sec := Item.Section;
  if Body = nil then
    Exit;
  FPendingPath := '';
  FStructureDirty := True;
  try
    Result := FDoc.MoveSection(Body, Sec, ADelta);
  except
    FStructureDirty := False;
    raise;
  end;
  if not Result then
  begin
    FStructureDirty := False;
    Exit;
  end;
  SelectSection(Sec);
  SetInfo('Секция перемещена');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

function TFb2BookEditor.IndentSelectedSection: Boolean;
var
  Item: TEditorTreeItem;
  Body: TBody;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Item := CurrentTreeItem;
  if (Item = nil) or (Item.Section = nil) then
  begin
    SetInfo('Выберите секцию');
    Exit;
  end;
  Body := Item.Body;
  Sec := Item.Section;
  if Body = nil then
    Exit;
  FPendingPath := '';
  FStructureDirty := True;
  try
    Result := FDoc.IndentSection(Body, Sec);
  except
    FStructureDirty := False;
    raise;
  end;
  if not Result then
  begin
    FStructureDirty := False;
    SetInfo('Вложить нельзя: нужна предыдущая секция того же уровня');
    Exit;
  end;
  SelectSection(Sec);
  SetInfo('Секция вложена');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

function TFb2BookEditor.OutdentSelectedSection: Boolean;
var
  Item: TEditorTreeItem;
  Body: TBody;
  Sec: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) then
    Exit;
  Item := CurrentTreeItem;
  if (Item = nil) or (Item.Section = nil) then
  begin
    SetInfo('Выберите секцию');
    Exit;
  end;
  Body := Item.Body;
  Sec := Item.Section;
  if Body = nil then
    Exit;
  FPendingPath := '';
  FStructureDirty := True;
  try
    Result := FDoc.OutdentSection(Body, Sec);
  except
    FStructureDirty := False;
    raise;
  end;
  if not Result then
  begin
    FStructureDirty := False;
    SetInfo('Вынести нельзя: секция верхнего уровня');
    Exit;
  end;
  SelectSection(Sec);
  SetInfo('Секция вынесена');
  UpdateActions;
  UpdateStatus;
  SchedulePreview;
end;

procedure TFb2BookEditor.SectionAddClick(Sender: TObject);
begin
  AddSectionToSelected;
end;

procedure TFb2BookEditor.SectionDelClick(Sender: TObject);
begin
  DeleteSelectedSection;
end;

procedure TFb2BookEditor.SectionUpClick(Sender: TObject);
begin
  MoveSelectedSection(-1);
end;

procedure TFb2BookEditor.SectionDownClick(Sender: TObject);
begin
  MoveSelectedSection(1);
end;

procedure TFb2BookEditor.SectionIndentClick(Sender: TObject);
begin
  IndentSelectedSection;
end;

procedure TFb2BookEditor.SectionOutdentClick(Sender: TObject);
begin
  OutdentSelectedSection;
end;

{ ===================== M4: новая книга, поиск, обложка, drag&drop ===================== }

function TFb2BookEditor.NewBook: Boolean;
begin
  Result := False;
  if (FDoc = nil) or not ConfirmDiscard then
    Exit;
  if FPreviewTimer <> nil then
    FPreviewTimer.Enabled := False;
  FUpdating := True;
  try
    FBlocks.ShowSection(nil);
    FDoc.NewBook('Новая книга', '');
    FStructureDirty := False;
    FSourceMode := False;
    FSourceDirty := False;
    FPendingPath := '';
    FPages.ActivePage := FTabBlocks;
    RebuildTree;
    FInfoText := 'Создана новая книга (не сохранена)';
    Result := True;
  finally
    FUpdating := False;
  end;
  UpdateActions;
  UpdateStatus;
  RefreshPreview;
  SetInfo(FInfoText);
  if Assigned(FOnModifiedChange) then
    FOnModifiedChange(Self);
end;

procedure TFb2BookEditor.NewClick(Sender: TObject);
begin
  NewBook;
end;

procedure TFb2BookEditor.CoverClick(Sender: TObject);
var
  Ok: Boolean;
  Path: string;
begin
  if (FDoc = nil) or (FDoc.Book = nil) or FSourceMode then
    Exit;
  Path := SelectedPath;
  FDoc.BeginBatch;
  Ok := False;
  try
    try
      Ok := EditCoverBlock(FDoc);
    except
      on E: Exception do
      begin
        FBlocks.ShowSection(nil);
        FPendingPath := Path;
        FStructureDirty := True;
        FDoc.RollbackBatch;
        if FStructureDirty then
        begin
          FStructureDirty := False;
          RebuildTree;
        end;
        SetInfo('Ошибка редактора обложки: ' + E.Message);
        UpdateActions;
        UpdateStatus;
        Exit;
      end;
    end;
    if Ok then
    begin
      FDoc.CommitBatch;
      SchedulePreview;
      SetInfo('Обложка изменена');
      UpdateActions;
      UpdateStatus;
    end
    else
    begin
      { Откат заменяет книгу снимком — сначала убрать виды блоков. }
      FBlocks.ShowSection(nil);
      FPendingPath := Path;
      FStructureDirty := True;
      FDoc.RollbackBatch;
      if FStructureDirty then
      begin
        FStructureDirty := False;
        RebuildTree;
      end;
      UpdateActions;
      UpdateStatus;
    end;
  finally
    UpdateActions;
  end;
end;

procedure TFb2BookEditor.InlineImageClick(Sender: TObject);
var
  Href, Alt: string;
  HrefU, AltU: UnicodeString;
begin
  if (FBlocks = nil) or (FDoc = nil) then
    Exit;
  if not FBlocks.Editing then
  begin
    SetInfo('Сначала откройте блок на правку и поставьте курсор на □');
    Exit;
  end;
  if not FBlocks.InlineImageAtCaret(HrefU, AltU) then
  begin
    SetInfo('Поставьте курсор на символ □ (inline-картинка) в тексте');
    Exit;
  end;
  Href := UTF8Encode(HrefU);
  Alt := UTF8Encode(AltU);
  if not InputQuery('Inline-картинка', 'Href (обычно #id бинарника):',
    Href) then
    Exit;
  if not InputQuery('Inline-картинка', 'Alt:', Alt) then
    Exit;
  FBlocks.SetInlineImageAtCaret(UTF8ToString(Href), UTF8ToString(Alt));
end;

procedure TFb2BookEditor.GoToSearchMatch(const AMatch: TFb2SearchMatch);
var
  Idx: Integer;
begin
  if (FDoc = nil) or (AMatch.Section = nil) then
    Exit;
  if FBlocks.Section <> AMatch.Section then
    SelectSection(AMatch.Section);
  if AMatch.InTitle then
  begin
    if (FBlocks.BlockCount > 0) and
       (FBlocks.BlockItem(0).Kind = fbkTitle) then
      FBlocks.SelectBlockIndex(0);
  end
  else if AMatch.Block <> nil then
  begin
    Idx := FBlocks.IndexOfBlock(AMatch.Block);
    if Idx >= 0 then
      FBlocks.SelectBlockIndex(Idx);
  end;
  UpdateStatus;
end;

procedure TFb2BookEditor.RefreshAfterTextEdit(ASection: TSection;
  ABlock: TFb2Object; AInTitle: Boolean);
var
  Idx: Integer;
begin
  if FDoc = nil then
    Exit;
  RebuildTree;
  if ASection <> nil then
  begin
    SelectSection(ASection);
    if AInTitle then
    begin
      if (FBlocks.BlockCount > 0) and
         (FBlocks.BlockItem(0).Kind = fbkTitle) then
        FBlocks.SelectBlockIndex(0);
    end
    else if ABlock <> nil then
    begin
      Idx := FBlocks.IndexOfBlock(ABlock);
      if Idx >= 0 then
        FBlocks.SelectBlockIndex(Idx);
    end;
  end;
  SchedulePreview;
  UpdateActions;
  UpdateStatus;
end;

procedure TFb2BookEditor.RefreshAfterSearchReplace(ASection: TSection;
  ABlock: TFb2Object; AInTitle: Boolean);
begin
  RefreshAfterTextEdit(ASection, ABlock, AInTitle);
end;

procedure TFb2BookEditor.TreeDragOver(Sender, Source: TObject; X, Y: Integer;
  State: TDragState; var Accept: Boolean);
var
  Target, SrcNode, Anc: TTreeNode;
  SrcItem, DstItem: TEditorTreeItem;
begin
  Accept := False;
  if Source = FTree then
    SrcNode := FTree.Selected
  else if Source is TTreeNode then
    SrcNode := TTreeNode(Source)
  else
    Exit;
  if SrcNode = nil then
    Exit;
  Target := FTree.GetNodeAt(X, Y);
  if (Target = nil) or (Target = SrcNode) then
    Exit;
  Anc := Target;
  while Anc <> nil do
  begin
    if Anc = SrcNode then
      Exit;
    Anc := Anc.Parent;
  end;
  SrcItem := NodeTreeItem(SrcNode);
  DstItem := NodeTreeItem(Target);
  if (SrcItem = nil) or (DstItem = nil) or (SrcItem.Section = nil) then
    Exit;
  if (SrcItem.Body = nil) or (DstItem.Body <> SrcItem.Body) then
    Exit;
  if DstItem.Section = SrcItem.Section then
    Exit;
  Accept := True;
end;

procedure TFb2BookEditor.TreeDragDrop(Sender, Source: TObject; X, Y: Integer);
var
  Target, SrcNode: TTreeNode;
begin
  if Source = FTree then
    SrcNode := FTree.Selected
  else if Source is TTreeNode then
    SrcNode := TTreeNode(Source)
  else
    Exit;
  if SrcNode = nil then
    Exit;
  Target := FTree.GetNodeAt(X, Y);
  if Target = nil then
    Exit;
  MoveSectionByDrag(SrcNode, Target);
end;

function TFb2BookEditor.MoveSectionByDrag(ASrcNode,
  ADstNode: TTreeNode): Boolean;
var
  SrcItem, DstItem: TEditorTreeItem;
  SrcSec: TSection;
  NewParent: TSection;
begin
  Result := False;
  if (FDoc = nil) or (FDoc.Book = nil) or (ASrcNode = nil) or
     (ADstNode = nil) then
    Exit;
  SrcItem := NodeTreeItem(ASrcNode);
  DstItem := NodeTreeItem(ADstNode);
  if (SrcItem = nil) or (DstItem = nil) or (SrcItem.Section = nil) then
    Exit;
  if (SrcItem.Body = nil) or (DstItem.Body <> SrcItem.Body) then
    Exit;
  SrcSec := SrcItem.Section;
  NewParent := DstItem.Section;
  if NewParent = SrcSec then
    Exit;
  FStructureDirty := True;
  if FDoc.MoveSectionTo(DstItem.Body, SrcSec, NewParent) then
  begin
    if FStructureDirty then
    begin
      { Событие не пришло? Перестраиваем дерево сами. }
      FStructureDirty := False;
      RebuildTree;
    end;
    SelectSection(SrcSec);
    SetInfo('Секция перемещена');
    Result := True;
  end
  else
    FStructureDirty := False;
end;

function TFb2BookEditor.DragMoveSection(ASrcSection,
  ADstSection: TSection): Boolean;
var
  I: Integer;
  SrcNode, DstNode: TTreeNode;
  Item: TEditorTreeItem;
begin
  Result := False;
  if (FTree = nil) or (ASrcSection = nil) or (ADstSection = nil) then
    Exit;
  SrcNode := nil;
  DstNode := nil;
  for I := 0 to FTree.Items.Count - 1 do
  begin
    Item := NodeTreeItem(FTree.Items[I]);
    if Item = nil then
      Continue;
    if Item.Section = ASrcSection then
      SrcNode := FTree.Items[I];
    if Item.Section = ADstSection then
      DstNode := FTree.Items[I];
  end;
  if (SrcNode <> nil) and (DstNode <> nil) then
    Result := MoveSectionByDrag(SrcNode, DstNode);
end;

type
  TfrmFb2FindReplace = class(TForm)
  private
    FEditor: TFb2BookEditor;
    FEdQuery, FEdReplace: TEdit;
    FChkCase: TCheckBox;
    FList: TListBox;
    FLblCount: TLabel;
    FMatches: TFb2SearchMatches;
    procedure BuildUi;
    procedure FillList(APreserveIndex: Integer);
    procedure RunFind(APreserveIndex: Integer; AJump: Boolean);
    procedure FindAllClick(Sender: TObject);
    procedure GoClick(Sender: TObject);
    procedure ListDblClick(Sender: TObject);
    procedure ReplaceClick(Sender: TObject);
    procedure ReplaceAllClick(Sender: TObject);
    function CurrentMatch(out AMatch: TFb2SearchMatch): Boolean;
  public
    constructor CreateDialog(AOwner: TComponent; AEditor: TFb2BookEditor);
  end;

function FindDlgLabel(AOwner: TComponent; AParent: TWinControl;
  const ACaption: string; ALeft, ATop: Integer): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AParent;
  Result.Left := ALeft;
  Result.Top := ATop;
  Result.Caption := ACaption;
  Result.AutoSize := True;
end;

function FindDlgButton(AOwner: TComponent; AParent: TWinControl;
  const ACaption: string; ALeft, ATop, AWidth: Integer;
  AHandler: TNotifyEvent): TButton;
begin
  Result := TButton.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(ALeft, ATop, AWidth, 26);
  Result.Caption := ACaption;
  Result.OnClick := AHandler;
end;

constructor TfrmFb2FindReplace.CreateDialog(AOwner: TComponent;
  AEditor: TFb2BookEditor);
begin
  inherited CreateNew(AOwner);
  FEditor := AEditor;
  BorderStyle := bsSizeable;
  Caption := 'Поиск и замена по книге';
  Width := 720;
  Height := 480;
  Position := poScreenCenter;
  BuildUi;
end;

procedure TfrmFb2FindReplace.BuildUi;
var
  W, H: Integer;
  Btn: TButton;
begin
  W := ClientWidth;
  H := ClientHeight;
  FindDlgLabel(Self, Self, 'Найти:', 8, 8);
  FEdQuery := TEdit.Create(Self);
  FEdQuery.Parent := Self;
  FEdQuery.SetBounds(8, 26, W - 16, 24);
  FEdQuery.Anchors := [akLeft, akTop, akRight];

  FindDlgLabel(Self, Self, 'Заменить на:', 8, 58);
  FEdReplace := TEdit.Create(Self);
  FEdReplace.Parent := Self;
  FEdReplace.SetBounds(8, 76, W - 16, 24);
  FEdReplace.Anchors := [akLeft, akTop, akRight];

  FChkCase := TCheckBox.Create(Self);
  FChkCase.Parent := Self;
  FChkCase.SetBounds(8, 106, 200, 20);
  FChkCase.Caption := 'С учётом регистра';

  FindDlgButton(Self, Self, 'Найти все', 8, 134, 92, @FindAllClick);
  FindDlgButton(Self, Self, 'Перейти', 104, 134, 80, @GoClick);
  FindDlgButton(Self, Self, 'Заменить', 188, 134, 88, @ReplaceClick);
  FindDlgButton(Self, Self, 'Заменить все', 280, 134, 110,
    @ReplaceAllClick);
  FLblCount := FindDlgLabel(Self, Self, '', 404, 139);
  FLblCount.Anchors := [akLeft, akTop, akRight];

  FList := TListBox.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(8, 168, W - 16, H - 216);
  FList.Anchors := [akLeft, akTop, akRight, akBottom];
  FList.OnDblClick := @ListDblClick;

  Btn := FindDlgButton(Self, Self, 'Закрыть', W - 100, H - 38, 92, nil);
  Btn.Anchors := [akRight, akBottom];
  Btn.ModalResult := mrCancel;
end;

procedure TfrmFb2FindReplace.FillList(APreserveIndex: Integer);
var
  I: Integer;
  S: UnicodeString;
begin
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for I := 0 to Length(FMatches) - 1 do
    begin
      S := SectionCaption(FMatches[I].Section) + ': ' + FMatches[I].Context;
      FList.Items.Add(UTF8Encode(S));
    end;
  finally
    FList.Items.EndUpdate;
  end;
  if (APreserveIndex >= 0) and (APreserveIndex < FList.Items.Count) then
    FList.ItemIndex := APreserveIndex
  else if FList.Items.Count > 0 then
    FList.ItemIndex := 0
  else
    FList.ItemIndex := -1;
  if Length(FMatches) = 0 then
    FLblCount.Caption := 'Не найдено'
  else
    FLblCount.Caption := 'Найдено: ' + IntToStr(Length(FMatches));
end;

procedure TfrmFb2FindReplace.RunFind(APreserveIndex: Integer; AJump: Boolean);
var
  Q: UnicodeString;
begin
  Q := UTF8ToString(FEdQuery.Text);
  if Q = '' then
  begin
    FLblCount.Caption := 'Введите строку поиска';
    Exit;
  end;
  FMatches := FEditor.Document.FindAll(Q, FChkCase.Checked);
  FillList(APreserveIndex);
  if AJump and (FList.ItemIndex >= 0) then
    GoClick(nil);
end;

procedure TfrmFb2FindReplace.FindAllClick(Sender: TObject);
begin
  RunFind(0, True);
end;

function TfrmFb2FindReplace.CurrentMatch(out AMatch: TFb2SearchMatch): Boolean;
var
  Idx: Integer;
begin
  Result := False;
  Idx := FList.ItemIndex;
  if (Idx >= 0) and (Idx < Length(FMatches)) then
  begin
    AMatch := FMatches[Idx];
    Result := True;
  end;
end;

procedure TfrmFb2FindReplace.GoClick(Sender: TObject);
var
  M: TFb2SearchMatch;
begin
  if not CurrentMatch(M) then
    Exit;
  FEditor.GoToSearchMatch(M);
end;

procedure TfrmFb2FindReplace.ListDblClick(Sender: TObject);
begin
  GoClick(Sender);
end;

procedure TfrmFb2FindReplace.ReplaceClick(Sender: TObject);
var
  M: TFb2SearchMatch;
  NewText: UnicodeString;
  OldIdx: Integer;
begin
  if not CurrentMatch(M) then
    Exit;
  OldIdx := FList.ItemIndex;
  NewText := UTF8ToString(FEdReplace.Text);
  if not FEditor.Document.ReplaceRange(M.Nodes, M.Pos, M.Len, NewText) then
    Exit;
  FEditor.RefreshAfterSearchReplace(M.Section, M.Block, M.InTitle);
  RunFind(OldIdx, True);
end;

procedure TfrmFb2FindReplace.ReplaceAllClick(Sender: TObject);
var
  Q, R: UnicodeString;
  N: Integer;
  Sec: TSection;
begin
  Q := UTF8ToString(FEdQuery.Text);
  if Q = '' then
  begin
    FLblCount.Caption := 'Введите строку поиска';
    Exit;
  end;
  R := UTF8ToString(FEdReplace.Text);
  Sec := FEditor.CurrentSection;
  N := FEditor.Document.ReplaceAll(Q, R, FChkCase.Checked);
  if N > 0 then
  begin
    FEditor.RefreshAfterSearchReplace(Sec, nil, False);
    RunFind(0, False);
    FLblCount.Caption := 'Заменено: ' + IntToStr(N) + '; найдено: ' +
      IntToStr(Length(FMatches));
  end
  else
    FLblCount.Caption := 'Вхождений не найдено';
end;

procedure TFb2BookEditor.FindClick(Sender: TObject);
var
  F: TfrmFb2FindReplace;
begin
  if (FDoc = nil) or (FDoc.Book = nil) or FSourceMode then
    Exit;
  F := TfrmFb2FindReplace.CreateDialog(Self, Self);
  try
    F.ShowModal;
  finally
    F.Free;
  end;
end;

procedure TFb2BookEditor.ShowFindDialog;
begin
  FindClick(nil);
end;

procedure TFb2BookEditor.ShowCoverEditor;
begin
  CoverClick(nil);
end;

end.
