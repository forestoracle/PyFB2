unit fb2viewer_app_main;
{ Приложение-просмотрщик: слева дерево файлов, в центре просмотрщик, справа
  оглавление; границы областей тянутся сплиттерами.

      +----------------+---------------------------+---------------------+
      | TFb2FileTree-  | TFb2Viewer — FB2, .fb2.zip,| TFb2Outline         |
      | View           | EPUB, Markdown, DOCX       | (главы книги)       |
      | .fb2, .fb2.zip | либо                       | либо                |
      | .epub, .md,    | TFb2PdfView — PDF (pdfium) | TFb2PdfOutline      |
      | .docx, .pdf    |                            | (закладки PDF)      |
      +----------------+---------------------------+---------------------+
         TSplitter ^                                        ^ TSplitter

  Формат выбирается по расширению: PDF рисует pdfium, всё остальное читалка
  конвертирует в FB2 (в памяти) и показывает через THtmlViewer.

  Контролы создаются в коде (см. FormCreate/BuildUi): .lfm содержит только
  свойства самой формы. Так порядок создания (а значит и порядок выравнивания
  alLeft/alRight/alClient) задан явно и не зависит от порядка streaming'а.

  Требования: пакеты pyfb2viewer и pyfb2pdfview (см. pas/README_PASCAL.md),
  для PDF — движок pdfium.dll рядом с .exe (или свойство PdfiumDllFile). Без
  движка приложение запускается и показывает книги, а при открытии PDF пишет
  причину в статус-бар. }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ComCtrls,
  ExtCtrls, LCLType, LazFileUtils,
  fb2viewer, fb2outline, fb2filetreeview,
  fb2pdfview, fb2pdfoutline;

const
  { Что показываем в дереве: всё, что открывает читалка, плюс PDF. }
  AppFileMask = DefaultBookFileMask + ';*.pdf';
  { Начальные размеры боковых областей и ширина сплиттеров. }
  AppTreeWidth = 250;
  AppOutlineWidth = 270;
  AppSplitterWidth = 6;

type
  { Главное окно: дерево файлов (слева), просмотрщик (в центре), оглавление
    (справа). }
  TfrmFb2ViewerApp = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FTopPanel: TPanel;
    FBtnOpenDir: TButton;
    FBtnOpenFile: TButton;
    FTree: TFb2FileTreeView;
    FSplitterLeft: TSplitter;
    FViewerHost: TPanel;
    FBookViewer: TFb2Viewer;
    FPdfViewer: TFb2PdfView;
    FSplitterRight: TSplitter;
    FOutlineHost: TPanel;
    FOutline: TFb2Outline;
    FPdfOutline: TFb2PdfOutline;
    FStatus: TStatusBar;
    FStatusFile: TStatusPanel;
    FStatusInfo: TStatusPanel;
    FCurrentFile: TFileName;       { открытый файл ('' — ничего не открыто) }
    FCurrentIsPdf: Boolean;
    FBuilt: Boolean;
    FStartupPath: TFileName;       { файл/каталог из командной строки }

    procedure BuildUi;
    procedure BuildTopPanel;
    procedure BuildStatusBar;
    procedure BuildTree;
    procedure BuildOutline;
    procedure BuildViewers;
    { Режим «книга»: читалка + оглавление книги. }
    procedure ShowBookMode;
    { Режим «PDF»: pdfium + дерево закладок. }
    procedure ShowPdfMode;
    function OpenBook(const AFileName: TFileName): Boolean;
    function OpenPdf(const AFileName: TFileName): Boolean;
    { Текст в правой панели статус-бара. }
    procedure SetStatus(const AText: string);
    { Заголовок окна и имя файла в статус-баре. }
    procedure UpdateCaption;
    { Название книги из метаданных читалки ('' — нет). }
    function BookTitle: string;
    procedure FormKeyDownHandler(Sender: TObject; var Key: Word;
      Shift: TShiftState);

    { --- обработчики компонентов --- }
    procedure TreeSelectionChanged(Sender: TObject);
    procedure BookDocumentLoaded(Sender: TObject);
    procedure PdfDocumentLoaded(Sender: TObject);
    procedure PdfPageChanged(Sender: TObject; APageNumber, APageCount: Integer);
    procedure PdfLoadFailed(Sender: TObject; const AFileName: TFileName;
      const AMessage: string);
    procedure OpenDirClicked(Sender: TObject);
    procedure OpenFileClicked(Sender: TObject);
  public
    { Открыть файл либо показать каталог в дереве (аргумент командной строки). }
    procedure OpenPath(const APath: TFileName);
    { Открыть поддерживаемый файл. False — формат не тот или сбой открытия. }
    function OpenFile(const AFileName: TFileName): Boolean;
    { Сделать каталог корнем дерева файлов. }
    procedure SetRootDir(const ADir: TFileName);

    property Tree: TFb2FileTreeView read FTree;
    property BookViewer: TFb2Viewer read FBookViewer;
    property PdfViewer: TFb2PdfView read FPdfViewer;
    property Outline: TFb2Outline read FOutline;
    property PdfOutline: TFb2PdfOutline read FPdfOutline;
    property CurrentFile: TFileName read FCurrentFile;
    property CurrentIsPdf: Boolean read FCurrentIsPdf;
    { Файл или каталог из командной строки: открывается после появления окна
      (движку pdfium нужен уже созданный оконный контрол). }
    property StartupPath: TFileName read FStartupPath write FStartupPath;
  end;

var
  frmFb2ViewerApp: TfrmFb2ViewerApp;

{ Файл — PDF (по расширению)? }
function IsPdfFile(const AFileName: TFileName): Boolean;

implementation

{$R *.lfm}

function IsPdfFile(const AFileName: TFileName): Boolean;
begin
  Result := SameText(ExtractFileExt(AFileName), '.pdf');
end;

{ ===================== Создание интерфейса ===================== }

procedure TfrmFb2ViewerApp.FormCreate(Sender: TObject);
begin
  BuildUi;
  { Связи компонентов задаём в коде: так они видны в одном месте и не зависят
    от того, что попадёт в .lfm. }
  FTree.Viewer := FBookViewer;    { FollowViewer: дерево следит за читалкой }
  FOutline.Viewer := FBookViewer;
  FPdfOutline.Viewer := FPdfViewer;
  ShowBookMode;
  UpdateCaption;
  SetStatus('Выберите файл в дереве слева или укажите каталог кнопкой «Папка…»');
end;

procedure TfrmFb2ViewerApp.FormShow(Sender: TObject);
var
  ArgPath: TFileName;
begin
  { Путь из командной строки открываем один раз и только когда окно уже
    создано: контролу pdfium нужен оконный дескриптор. }
  if FStartupPath = '' then
    Exit;
  ArgPath := FStartupPath;
  FStartupPath := '';
  OpenPath(ArgPath);
end;

procedure TfrmFb2ViewerApp.BuildUi;
begin
  if FBuilt then
    Exit;
  FBuilt := True;

  Caption := 'pyFB2 — просмотр книг и PDF';
  Width := 1100;
  Height := 720;
  Constraints.MinWidth := 640;
  Constraints.MinHeight := 400;
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKeyDownHandler;
  OnShow := @FormShow;

  { Порядок важен: LCL раздаёт место в порядке создания контролов, поэтому
    alClient-область просмотра создаётся последней. }
  BuildTopPanel;      { alTop }
  BuildStatusBar;     { alBottom }
  BuildTree;          { alLeft + сплиттер справа от дерева }
  BuildOutline;       { alRight + сплиттер слева от оглавления }
  BuildViewers;       { alClient: остаток места }
end;

procedure TfrmFb2ViewerApp.BuildTopPanel;
begin
  FTopPanel := TPanel.Create(Self);
  FTopPanel.Parent := Self;
  FTopPanel.Name := 'TopPanel';
  FTopPanel.Align := alTop;
  FTopPanel.BevelOuter := bvNone;
  FTopPanel.Height := 36;
  FTopPanel.Caption := '';

  FBtnOpenDir := TButton.Create(Self);
  FBtnOpenDir.Parent := FTopPanel;
  FBtnOpenDir.Name := 'BtnOpenDir';
  FBtnOpenDir.SetBounds(8, 6, 120, 26);
  FBtnOpenDir.Caption := 'Папка…';
  FBtnOpenDir.Hint := 'Выбрать каталог с книгами';
  FBtnOpenDir.ShowHint := True;
  FBtnOpenDir.OnClick := @OpenDirClicked;

  FBtnOpenFile := TButton.Create(Self);
  FBtnOpenFile.Parent := FTopPanel;
  FBtnOpenFile.Name := 'BtnOpenFile';
  FBtnOpenFile.SetBounds(136, 6, 120, 26);
  FBtnOpenFile.Caption := 'Файл…';
  FBtnOpenFile.Hint := 'Открыть FB2, EPUB, Markdown, DOCX или PDF';
  FBtnOpenFile.ShowHint := True;
  FBtnOpenFile.OnClick := @OpenFileClicked;
end;

procedure TfrmFb2ViewerApp.BuildStatusBar;
begin
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'Status';
  FStatus.SimplePanel := False;
  FStatus.SizeGrip := True;

  FStatusFile := FStatus.Panels.Add;
  FStatusFile.Width := 360;
  FStatusFile.Text := 'Файл не выбран';

  FStatusInfo := FStatus.Panels.Add;
  FStatusInfo.Width := 480;
  FStatusInfo.Text := '';
end;

procedure TfrmFb2ViewerApp.BuildTree;
begin
  FTree := TFb2FileTreeView.Create(Self);
  FTree.Parent := Self;
  FTree.Name := 'FileTree';
  { Границы задаём до Align: LCL сортирует выравниваемые контролы по текущим
    координатам (как и дизайнер форм), иначе дерево и сплиттер «поменяются
    местами». }
  FTree.SetBounds(0, FTopPanel.Height, AppTreeWidth,
    ClientHeight - FTopPanel.Height - FStatus.Height);
  FTree.Align := alLeft;
  { В дереве — книги и PDF; выделение открываем сами (в списке есть PDF,
    который не открывается свойством Viewer компонента). }
  FTree.FileMask := AppFileMask;
  FTree.AutoOpen := False;
  FTree.FollowViewer := True;
  FTree.QuickSearch := True;
  FTree.OnSelectionChanged := @TreeSelectionChanged;

  FSplitterLeft := TSplitter.Create(Self);
  FSplitterLeft.Parent := Self;
  FSplitterLeft.Name := 'SplitterLeft';
  FSplitterLeft.SetBounds(AppTreeWidth, FTopPanel.Height, AppSplitterWidth,
    ClientHeight - FTopPanel.Height - FStatus.Height);
  FSplitterLeft.Align := alLeft;
  FSplitterLeft.MinSize := 120;
  FSplitterLeft.ResizeAnchor := akLeft;   { тянем — меняется ширина дерева }
  FSplitterLeft.Cursor := crHSplit;
end;

procedure TfrmFb2ViewerApp.BuildOutline;
begin
  { alRight: координаты (как в дизайнере) — самая правая область и сплиттер
    слева от неё; LCL сортирует по ним выравниваемые контролы. }
  FOutlineHost := TPanel.Create(Self);
  FOutlineHost.Parent := Self;
  FOutlineHost.Name := 'OutlineHost';
  FOutlineHost.SetBounds(ClientWidth - AppOutlineWidth, FTopPanel.Height,
    AppOutlineWidth, ClientHeight - FTopPanel.Height - FStatus.Height);
  FOutlineHost.Align := alRight;
  FOutlineHost.BevelOuter := bvNone;
  FOutlineHost.Caption := '';

  FOutline := TFb2Outline.Create(Self);
  FOutline.Parent := FOutlineHost;
  FOutline.Name := 'BookOutline';
  FOutline.Align := alClient;
  FOutline.AutoImages := False;

  FPdfOutline := TFb2PdfOutline.Create(Self);
  FPdfOutline.Parent := FOutlineHost;
  FPdfOutline.Name := 'PdfOutline';
  FPdfOutline.Align := alClient;
  FPdfOutline.Visible := False;

  FSplitterRight := TSplitter.Create(Self);
  FSplitterRight.Parent := Self;
  FSplitterRight.Name := 'SplitterRight';
  FSplitterRight.SetBounds(ClientWidth - AppOutlineWidth - AppSplitterWidth,
    FTopPanel.Height, AppSplitterWidth,
    ClientHeight - FTopPanel.Height - FStatus.Height);
  FSplitterRight.Align := alRight;
  FSplitterRight.MinSize := 120;
  FSplitterRight.ResizeAnchor := akRight;  { тянем — меняется ширина оглавления }
  FSplitterRight.Cursor := crHSplit;
end;

procedure TfrmFb2ViewerApp.BuildViewers;
begin
  FViewerHost := TPanel.Create(Self);
  FViewerHost.Parent := Self;
  FViewerHost.Name := 'ViewerHost';
  FViewerHost.SetBounds(AppTreeWidth + AppSplitterWidth, FTopPanel.Height,
    ClientWidth - 2 * AppSplitterWidth - AppTreeWidth - AppOutlineWidth,
    ClientHeight - FTopPanel.Height - FStatus.Height);
  FViewerHost.Align := alClient;
  FViewerHost.BevelOuter := bvNone;
  FViewerHost.Caption := '';

  { Оба просмотрщика занимают всю центральную область; какой виден — решает
    ShowBookMode/ShowPdfMode. }
  FBookViewer := TFb2Viewer.Create(Self);
  FBookViewer.Parent := FViewerHost;
  FBookViewer.Name := 'BookViewer';
  FBookViewer.Align := alClient;
  FBookViewer.OnDocumentLoad := @BookDocumentLoaded;

  FPdfViewer := TFb2PdfView.Create(Self);
  FPdfViewer.Parent := FViewerHost;
  FPdfViewer.Name := 'PdfViewer';
  FPdfViewer.Align := alClient;
  FPdfViewer.Visible := False;
  { Встроенный сайдбар PDF не нужен: закладки показывает отдельное дерево
    справа (TFb2PdfOutline). }
  FPdfViewer.ShowOutline := False;
  FPdfViewer.ShowThumbnails := False;
  FPdfViewer.OnDocumentLoad := @PdfDocumentLoaded;
  FPdfViewer.OnPageChange := @PdfPageChanged;
  FPdfViewer.OnLoadError := @PdfLoadFailed;
end;

procedure TfrmFb2ViewerApp.ShowBookMode;
begin
  FCurrentIsPdf := False;
  FPdfViewer.Visible := False;
  FPdfOutline.Visible := False;
  FOutline.Visible := True;
  FBookViewer.Visible := True;
end;

procedure TfrmFb2ViewerApp.ShowPdfMode;
begin
  FCurrentIsPdf := True;
  FBookViewer.Visible := False;
  FOutline.Visible := False;
  FPdfOutline.Visible := True;
  FPdfViewer.Visible := True;
end;

{ ===================== Открытие файлов ===================== }

function TfrmFb2ViewerApp.OpenFile(const AFileName: TFileName): Boolean;
var
  Full: TFileName;
begin
  Result := False;
  Full := ExpandFileNameUTF8(AFileName);
  if not FileExists(Full) then
  begin
    SetStatus('Файл не найден: ' + AFileName);
    Exit;
  end;
  { Тот же файл уже открыт (в том числе когда дерево синхронизировалось с
    читалкой) — не перезагружаем. }
  if (FCurrentFile <> '') and (CompareFilenames(Full, FCurrentFile) = 0) then
    Exit(True);

  if IsPdfFile(Full) then
    Result := OpenPdf(Full)
  else if IsViewableBookFile(Full) then
    Result := OpenBook(Full)
  else
    SetStatus('Формат не поддерживается: ' + ExtractFileName(Full));
end;

function TfrmFb2ViewerApp.OpenBook(const AFileName: TFileName): Boolean;
begin
  Result := False;
  ShowBookMode;
  try
    { Читалка сама определяет подформат (.fb2, .fb2.zip, .epub, .md, .docx) и
      при сбое бросает исключение — документ остаётся прежним. }
    FBookViewer.FileName := AFileName;
    FCurrentFile := AFileName;
    Result := True;
  except
    on E: Exception do
    begin
      FCurrentFile := '';
      UpdateCaption;
      SetStatus('Не удалось открыть ' + ExtractFileName(AFileName) + ': ' +
        E.Message);
    end;
  end;
end;

function TfrmFb2ViewerApp.OpenPdf(const AFileName: TFileName): Boolean;
begin
  ShowPdfMode;
  { Сбои pdfium не выбрасываются: причина — в LastError и в OnLoadError. }
  FPdfViewer.LoadFromFile(AFileName);
  Result := FPdfViewer.IsLoaded;
  if not Result then
    FCurrentFile := '';
end;

procedure TfrmFb2ViewerApp.SetRootDir(const ADir: TFileName);
var
  Dir: TFileName;
begin
  if Trim(ADir) = '' then
    Exit;
  Dir := ExcludeTrailingPathDelimiter(ExpandFileNameUTF8(ADir));
  if not DirectoryExists(Dir) then
  begin
    SetStatus('Каталог не найден: ' + ADir);
    Exit;
  end;
  FTree.Root := Dir;
  SetStatus('Каталог: ' + Dir);
end;

procedure TfrmFb2ViewerApp.OpenPath(const APath: TFileName);
var
  Full: TFileName;
begin
  if Trim(APath) = '' then
    Exit;
  Full := ExpandFileNameUTF8(APath);
  if DirectoryExists(Full) then
    SetRootDir(Full)
  else if FileExists(Full) then
  begin
    { Каталог файла — корень дерева, чтобы файл был виден слева. }
    SetRootDir(ExtractFileDir(Full));
    OpenFile(Full);
  end
  else
    SetStatus('Не найдено: ' + APath);
end;

{ ===================== Статус и заголовок ===================== }

procedure TfrmFb2ViewerApp.SetStatus(const AText: string);
begin
  if FStatusInfo <> nil then
    FStatusInfo.Text := AText;
end;

procedure TfrmFb2ViewerApp.UpdateCaption;
var
  ShortName: string;
begin
  if FCurrentFile = '' then
  begin
    if FStatusFile <> nil then
      FStatusFile.Text := 'Файл не выбран';
    Caption := 'pyFB2 — просмотр книг и PDF';
    Exit;
  end;
  ShortName := ExtractFileName(FCurrentFile);
  if FStatusFile <> nil then
    FStatusFile.Text := ShortName;
  if FCurrentIsPdf then
    Caption := 'pyFB2 — ' + ShortName + ' (PDF)'
  else
    Caption := 'pyFB2 — ' + ShortName;
end;

function TfrmFb2ViewerApp.BookTitle: string;
begin
  Result := '';
  if (FBookViewer = nil) or (FBookViewer.Converter = nil) or
    (FBookViewer.Converter.Description = nil) or
    (FBookViewer.Converter.Description.TitleInfo = nil) or
    (FBookViewer.Converter.Description.TitleInfo.BookTitle = nil) then
    Exit;
  Result := FBookViewer.Converter.Description.TitleInfo.BookTitle.Value;
end;

{ ===================== Обработчики ===================== }

procedure TfrmFb2ViewerApp.TreeSelectionChanged(Sender: TObject);
var
  Selected: TFileName;
begin
  Selected := FTree.SelectedFilePath;
  if (Selected = '') or not FileExists(Selected) then
    Exit;
  OpenFile(Selected);
end;

procedure TfrmFb2ViewerApp.BookDocumentLoaded(Sender: TObject);
var
  Title, ShortName: string;
begin
  FCurrentFile := FBookViewer.FileName;
  FCurrentIsPdf := False;
  UpdateCaption;
  ShortName := ExtractFileName(FCurrentFile);
  Title := BookTitle;
  if Title <> '' then
    SetStatus(ShortName + ' — ' + Title)
  else
    SetStatus(ShortName);
end;

procedure TfrmFb2ViewerApp.PdfDocumentLoaded(Sender: TObject);
begin
  if not FPdfViewer.IsLoaded then
  begin
    { Сбой уже обработан в PdfLoadFailed: документа нет. }
    FCurrentFile := '';
    UpdateCaption;
    Exit;
  end;
  FCurrentFile := FPdfViewer.FileName;
  FCurrentIsPdf := True;
  UpdateCaption;
  SetStatus(Format('%s — страниц: %d', [ExtractFileName(FCurrentFile),
    FPdfViewer.PageCount]));
end;

procedure TfrmFb2ViewerApp.PdfPageChanged(Sender: TObject; APageNumber,
  APageCount: Integer);
begin
  if APageCount <= 0 then
    Exit;
  SetStatus(Format('%s — страница %d из %d', [ExtractFileName(FCurrentFile),
    APageNumber, APageCount]));
end;

procedure TfrmFb2ViewerApp.PdfLoadFailed(Sender: TObject;
  const AFileName: TFileName; const AMessage: string);
begin
  FCurrentFile := '';
  UpdateCaption;
  SetStatus('PDF не открыт: ' + AMessage);
end;

procedure TfrmFb2ViewerApp.OpenDirClicked(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := 'Каталог с книгами';
    if (FTree.Root <> '') and DirectoryExists(FTree.Root) then
      Dlg.InitialDir := FTree.Root
    else if FCurrentFile <> '' then
      Dlg.InitialDir := ExtractFileDir(FCurrentFile);
    if Dlg.Execute then
      SetRootDir(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TfrmFb2ViewerApp.OpenFileClicked(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := 'Открыть книгу или PDF';
    Dlg.Filter :=
      'Книги и PDF|*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx;*.pdf|' +
      'Книги: FB2, EPUB, Markdown, DOCX|*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx|' +
      'PDF|*.pdf|Все файлы|*.*';
    Dlg.Options := [ofFileMustExist];
    if FCurrentFile <> '' then
      Dlg.InitialDir := ExtractFileDir(FCurrentFile)
    else if (FTree.Root <> '') and DirectoryExists(FTree.Root) then
      Dlg.InitialDir := FTree.Root;
    if Dlg.Execute then
      OpenFile(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TfrmFb2ViewerApp.FormKeyDownHandler(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  { F5 — перечитать текущий файл (полезно после правки Markdown/FB2). }
  if Key = VK_F5 then
  begin
    if FCurrentFile = '' then
      Exit;
    if FCurrentIsPdf then
      FPdfViewer.Reload
    else
    begin
      FBookViewer.Reload;
      UpdateCaption;
    end;
    Key := 0;
  end;
end;

end.
