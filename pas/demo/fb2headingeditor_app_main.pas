unit fb2headingeditor_app_main;
{ Демонстрационное приложение для TFb2HeadingEditor — редактора вложенности
  заголовков FB2 (pas/fb2headingeditor.pas).

      +------------------------------------------------------------------+
      | [Пример]  [x] Панель кнопок компонента   подсказка по ← / →      | alTop
      +------------------------------------------------------------------+
      | TFb2HeadingEditor (Align = alClient)                             |
      |   [Открыть…] [←] [→] [Сохранить] [Сохранить как…] [Отменить]     |
      |   ▾ Демонстрационная книга                                       |
      |       ▾ Введение                                                 |
      |           Глава 1. Знакомство с редактором                       |
      |   строка состояния компонента                                    |
      +------------------------------------------------------------------+
      | файл | автор — название | заголовков: N, правки: есть/нет        | alBottom
      +------------------------------------------------------------------+

  Компонент занимает всю клиентскую область и работает со своей панелью
  кнопок (ShowButtons = True). Приложение добавляет:
    * «Пример» — пишет во временный каталог учебную книгу с перепутанной
      вложенностью глав и открывает её через LoadFromFile: можно сразу
      пробовать ← / → и сохранение;
    * флажок «Панель кнопок компонента» — демонстрирует свойство ShowButtons;
    * строку состояния: имя файла, автора и название из Book.Description,
      число заголовков и наличие несохранённых правок (Modified) — читаются
      свойства Book, Modified, Tree; изменения отслеживаются по
      OnModifiedChange и Tree.OnChange;
    * F5 — Revert (перечитать файл, отменить правки);
    * путь к книге аргументом командной строки.

  Контролы создаются в коде (FormCreate → BuildUi), .lfm содержит только
  свойства формы — как в fb2viewer_app_main.pas.

  Кодировки: строки LCL — UTF-8, поля FB2 (UnicodeString) выводятся через
  UTF8Encode, пути — через UTF8ToSys/UTF8ToString (как в компонентах FB2).

  Требует LCL и модулей fb2headingeditor/fb2_structures/fb2_parser/fb2_writer. }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ComCtrls,
  ExtCtrls, LCLType, LazFileUtils, LazUTF8,
  fb2headingeditor, fb2_structures;

const
  AppTitle = 'pyFB2 — редактор вложенности заголовков';
  { Имя демо-книги «Пример» во временном каталоге. }
  SampleFileName = 'pyfb2-heading-editor-sample.fb2';

type
  { Главное окно: панель «Пример» сверху, TFb2HeadingEditor по центру,
    строка состояния снизу. }
  TfrmFb2HeadingEditorApp = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    FTopPanel: TPanel;
    FBtnSample: TButton;
    FChkButtons: TCheckBox;
    FHint: TLabel;
    FEditor: TFb2HeadingEditor;
    FStatus: TStatusBar;
    FStatusFile: TStatusPanel;
    FStatusBook: TStatusPanel;
    FStatusState: TStatusPanel;
    FBuilt: Boolean;
    FStartupFile: TFileName;

    procedure BuildUi;
    procedure BuildTopPanel;
    procedure BuildStatusBar;
    procedure BuildEditor;
    function CountHeadings: Integer;
    { Обновить заголовок окна и строку состояния по свойствам компонента. }
    procedure RefreshInfo;
    { Текст в панели состояния (ошибки создания примера и т. п.). }
    procedure SetStateText(const AText: UnicodeString);

    { --- обработчики --- }
    procedure EditorModifiedChange(Sender: TObject);
    procedure TreeChanged(Sender: TObject; Node: TTreeNode);
    procedure FormActivateHandler(Sender: TObject);
    procedure SampleClicked(Sender: TObject);
    procedure ShowButtonsChanged(Sender: TObject);
    procedure FormKeyDownHandler(Sender: TObject; var Key: Word;
      Shift: TShiftState);
  public
    { Загрузить книгу в редактор и обновить подписи. False — ошибка чтения. }
    function LoadBook(const AFileName: TFileName): Boolean;
    { Создать демо-книгу во временном каталоге и открыть её. }
    procedure OpenSample;

    { Компонент-редактор (доступ из кода и проверок). }
    property Editor: TFb2HeadingEditor read FEditor;
    { Файл из командной строки: открывается в FormShow. }
    property StartupFile: TFileName read FStartupFile write FStartupFile;
  end;

var
  frmFb2HeadingEditorApp: TfrmFb2HeadingEditorApp;

implementation

{$R *.lfm}

const
  { Учебная книга с намеренно перепутанной вложенностью: «Глава 1» и «Глава 2»
    лежат внутри «Введения», поэтому их можно выносить (←) и вкладывать (→).
    Отдельное тело name="notes" показывает в дереве узел «Примечания».
    У секций-родителей («Введение», «Глава 2») нет собственного текста,
    поэтому после сохранения fb2_writer не создаёт анонимных обёрток и дерево
    после повторного чтения остаётся таким же. }
  SampleBookXml: UnicodeString =
    '<?xml version="1.0" encoding="utf-8"?>' + #10 +
    '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" ' +
    'xmlns:l="http://www.w3.org/1999/xlink">' + #10 +
    '  <description>' + #10 +
    '    <title-info>' + #10 +
    '      <genre>prose</genre>' + #10 +
    '      <author>' + #10 +
    '        <first-name>Иван</first-name>' + #10 +
    '        <last-name>Демонстрационный</last-name>' + #10 +
    '      </author>' + #10 +
    '      <book-title>Демо-книга: перепутанная вложенность глав</book-title>' + #10 +
    '      <annotation>' + #10 +
    '        <p>Учебная книга для демонстрации редактора вложенности ' +
    'заголовков TFb2HeadingEditor.</p>' + #10 +
    '      </annotation>' + #10 +
    '      <lang>ru</lang>' + #10 +
    '    </title-info>' + #10 +
    '    <document-info>' + #10 +
    '      <author>' + #10 +
    '        <nickname>pyFB2</nickname>' + #10 +
    '      </author>' + #10 +
    '      <date value="2026-12-19">2026-12-19</date>' + #10 +
    '      <id>pyfb2-heading-editor-sample</id>' + #10 +
    '      <version>1.0</version>' + #10 +
    '    </document-info>' + #10 +
    '  </description>' + #10 +
    '  <body>' + #10 +
    '    <title>' + #10 +
    '      <p>Демонстрационная книга</p>' + #10 +
    '    </title>' + #10 +
    '    <section>' + #10 +
    '      <title>' + #10 +
    '        <p>Введение</p>' + #10 +
    '      </title>' + #10 +
    '      <section>' + #10 +
    '        <title>' + #10 +
    '          <p>Глава 1. Знакомство с редактором</p>' + #10 +
    '        </title>' + #10 +
    '        <p>«Глава 1» и «Глава 2» по ошибке оказались подразделами ' +
    '«Введения».</p>' + #10 +
    '        <p>Выберите «Глава 1» в дереве и нажмите ← (или Ctrl+←) — она ' +
    'выйдет из «Введения» и станет отдельной главой.</p>' + #10 +
    '      </section>' + #10 +
    '      <section>' + #10 +
    '        <title>' + #10 +
    '          <p>Глава 2. Вложенность</p>' + #10 +
    '        </title>' + #10 +
    '        <section>' + #10 +
    '          <title>' + #10 +
    '            <p>Глава 2.1. Подраздел</p>' + #10 +
    '          </title>' + #10 +
    '          <p>Подраздел «Глава 2.1» вложен в «Главу 2» — это правильная ' +
    'вложенность. Его можно вынести (←) или снова вложить (→) в ' +
    'предыдущий заголовок того же уровня.</p>' + #10 +
    '        </section>' + #10 +
    '      </section>' + #10 +
    '    </section>' + #10 +
    '    <section>' + #10 +
    '      <title>' + #10 +
    '        <p>Заключение</p>' + #10 +
    '      </title>' + #10 +
    '      <p>Когда структура исправлена, нажмите «Сохранить» — FB2 ' +
    'перезапишется по дереву.</p>' + #10 +
    '    </section>' + #10 +
    '  </body>' + #10 +
    '  <body name="notes">' + #10 +
    '    <title>' + #10 +
    '      <p>Примечания</p>' + #10 +
    '    </title>' + #10 +
    '    <section id="n1">' + #10 +
    '      <title>' + #10 +
    '        <p>1</p>' + #10 +
    '      </title>' + #10 +
    '      <p>Примечания — отдельное тело книги (body name="notes").</p>' + #10 +
    '    </section>' + #10 +
    '  </body>' + #10 +
    '</FictionBook>' + #10;

{ Записать текст в UTF-8; путь AFileName — тоже в UTF-8 (как у LCL). }
procedure WriteUtf8Text(const AFileName: TFileName; const AText: UnicodeString);
var
  Data: RawByteString;
  FS: TFileStream;
begin
  Data := UTF8Encode(AText);
  FS := TFileStream.Create(UTF8ToSys(AFileName), fmCreate);
  try
    if Data <> '' then
      FS.WriteBuffer(Data[1], Length(Data));
  finally
    FS.Free;
  end;
end;

{ ===================== Создание интерфейса ===================== }

procedure TfrmFb2HeadingEditorApp.FormCreate(Sender: TObject);
begin
  BuildUi;
  { Начальное состояние подписей (файл ещё не выбран). }
  RefreshInfo;
end;

procedure TfrmFb2HeadingEditorApp.FormShow(Sender: TObject);
var
  ArgFile: TFileName;
begin
  { Файл из командной строки открываем один раз, когда окно уже создано. }
  if FStartupFile = '' then
    Exit;
  ArgFile := FStartupFile;
  FStartupFile := '';
  LoadBook(ArgFile);
end;

procedure TfrmFb2HeadingEditorApp.BuildUi;
begin
  if FBuilt then
    Exit;
  FBuilt := True;

  Caption := AppTitle;
  Width := 960;
  Height := 640;
  Constraints.MinWidth := 640;
  Constraints.MinHeight := 400;
  Position := poScreenCenter;
  KeyPreview := True;
  OnKeyDown := @FormKeyDownHandler;
  OnShow := @FormShow;
  OnActivate := @FormActivateHandler;

  { Порядок важен: LCL раздаёт место alTop/alBottom-контролам раньше, поэтому
    alClient-редактор создаётся последним и получает остаток окна. }
  BuildTopPanel;     { alTop }
  BuildStatusBar;    { alBottom }
  BuildEditor;       { alClient: TFb2HeadingEditor }
end;

procedure TfrmFb2HeadingEditorApp.BuildTopPanel;
begin
  FTopPanel := TPanel.Create(Self);
  FTopPanel.Parent := Self;
  FTopPanel.Name := 'TopPanel';
  FTopPanel.Align := alTop;
  FTopPanel.Height := 36;
  FTopPanel.BevelOuter := bvNone;
  FTopPanel.Caption := '';

  FBtnSample := TButton.Create(Self);
  FBtnSample.Parent := FTopPanel;
  FBtnSample.Name := 'BtnSample';
  FBtnSample.SetBounds(8, 6, 120, 26);
  FBtnSample.Caption := 'Пример';
  FBtnSample.Hint := 'Создать демо-книгу с перепутанной вложенностью глав ' +
    'во временном каталоге и открыть её';
  FBtnSample.ShowHint := True;
  FBtnSample.OnClick := @SampleClicked;

  FChkButtons := TCheckBox.Create(Self);
  FChkButtons.Parent := FTopPanel;
  FChkButtons.Name := 'ChkButtons';
  FChkButtons.SetBounds(140, 9, 200, 22);
  FChkButtons.Caption := 'Панель кнопок компонента';
  FChkButtons.Hint := 'Показывать встроенную панель кнопок TFb2HeadingEditor ' +
    '(свойство ShowButtons)';
  FChkButtons.ShowHint := True;
  FChkButtons.Checked := True;
  FChkButtons.OnChange := @ShowButtonsChanged;

  FHint := TLabel.Create(Self);
  FHint.Parent := FTopPanel;
  FHint.Name := 'Hint';
  FHint.AutoSize := True;
  FHint.Left := 356;
  FHint.Top := 10;
  FHint.Caption := 'Выберите заголовок и двигайте его кнопками ← / → ' +
    'или Ctrl+← / Ctrl+→';
  FHint.Font.Color := clGray;
end;

procedure TfrmFb2HeadingEditorApp.BuildStatusBar;
begin
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'Status';
  FStatus.SimplePanel := False;
  FStatus.SizeGrip := True;

  FStatusFile := FStatus.Panels.Add;
  FStatusFile.Width := 260;
  FStatusFile.Text := 'Файл не выбран';

  FStatusBook := FStatus.Panels.Add;
  FStatusBook.Width := 400;
  FStatusBook.Text := '';

  FStatusState := FStatus.Panels.Add;
  FStatusState.Width := 280;
  FStatusState.Text := '';
end;

procedure TfrmFb2HeadingEditorApp.BuildEditor;
begin
  FEditor := TFb2HeadingEditor.Create(Self);
  FEditor.Parent := Self;
  FEditor.Name := 'HeadingEditor';
  FEditor.Align := alClient;
  { Встроенная панель кнопок компонента включена; флажок «Панель кнопок
    компонента» управляет свойством ShowButtons на лету. }
  FEditor.ShowButtons := FChkButtons.Checked;
  FEditor.OnModifiedChange := @EditorModifiedChange;
  { Своё событие дерева не конфликтует с компонентом: он использует
    OnSelectionChanged, а OnChange свободен. }
  FEditor.Tree.OnChange := @TreeChanged;
end;

{ ===================== Состояние и подписи ===================== }

function TfrmFb2HeadingEditorApp.CountHeadings: Integer;
var
  I: Integer;
  Data: TObject;
begin
  Result := 0;
  if (FEditor = nil) or (FEditor.Tree = nil) then
    Exit;
  for I := 0 to FEditor.Tree.Items.Count - 1 do
  begin
    Data := TObject(FEditor.Tree.Items[I].Data);
    { Корневые узлы тел (Item.Section = nil) заголовками не считаем. }
    if (Data is THeadingItem) and (THeadingItem(Data).Section <> nil) then
      Inc(Result);
  end;
end;

procedure TfrmFb2HeadingEditorApp.SetStateText(const AText: UnicodeString);
begin
  if FStatusState <> nil then
    FStatusState.Text := UTF8Encode(AText);
end;

{ Имя автора для строки состояния: «Имя Отчество Фамилия» без лишних
  пробелов; если этих полей нет — ник. }
function AuthorText(A: TAuthor): UnicodeString;
begin
  Result := '';
  if A = nil then
    Exit;
  if A.FirstName <> '' then
    Result := A.FirstName;
  if A.MiddleName <> '' then
  begin
    if Result <> '' then
      Result := Result + ' ';
    Result := Result + A.MiddleName;
  end;
  if A.LastName <> '' then
  begin
    if Result <> '' then
      Result := Result + ' ';
    Result := Result + A.LastName;
  end;
  Result := UTrim(Result);
  if Result = '' then
    Result := UTrim(A.Nickname);
end;

procedure TfrmFb2HeadingEditorApp.RefreshInfo;
var
  Book: TFictionBook;
  TI: TTitleInfo;
  A: TAuthor;
  I: Integer;
  AuthorPart, Author, Title, BookInfo, ModTitle: UnicodeString;
begin
  if (FEditor = nil) or (FStatusFile = nil) then
    Exit;

  { Заголовок окна: имя файла и «*», если есть несохранённые правки. }
  ModTitle := AppTitle;
  if FEditor.FileName <> '' then
    ModTitle := ModTitle + ' — ' +
      UTF8ToString(ExtractFileName(FEditor.FileName));
  if FEditor.Modified then
    ModTitle := ModTitle + ' *';
  Caption := UTF8Encode(ModTitle);

  { 1. Файл. }
  if FEditor.FileName = '' then
    FStatusFile.Text := 'Файл не выбран'
  else
    FStatusFile.Text := ExtractFileName(FEditor.FileName);

  { 2. Книга: автор — название из Book.Description (свойство Book). }
  BookInfo := '';
  Book := FEditor.Book;
  if (Book <> nil) and (Book.Description <> nil) then
  begin
    TI := Book.Description.TitleInfo;
    if TI <> nil then
    begin
      Author := '';
      if TI.Authors <> nil then
        for I := 0 to TI.Authors.Count - 1 do
        begin
          if not (TI.Authors[I] is TAuthor) then
            Continue;
          A := TAuthor(TI.Authors[I]);
          AuthorPart := AuthorText(A);
          if AuthorPart = '' then
            Continue;
          if Author <> '' then
            Author := Author + ', ';
          Author := Author + AuthorPart;
        end;
      if TI.BookTitle <> nil then
        Title := UTrim(TI.BookTitle.Value)
      else
        Title := '';
      if (Author <> '') and (Title <> '') then
        BookInfo := Author + ' — ' + Title
      else if Title <> '' then
        BookInfo := Title
      else
        BookInfo := Author;
    end;
  end;
  FStatusBook.Text := UTF8Encode(BookInfo);

  { 3. Состояние: число заголовков в дереве и наличие правок (Modified). }
  if FEditor.Book = nil then
    SetStateText('Книга не загружена')
  else if FEditor.Modified then
    FStatusState.Text := UTF8Encode('Заголовков: ' +
      UIntToStr(CountHeadings) + ' — есть несохранённые правки')
  else
    FStatusState.Text := UTF8Encode('Заголовков: ' +
      UIntToStr(CountHeadings) + ' — изменений нет');
end;

{ ===================== Загрузка и пример ===================== }

function TfrmFb2HeadingEditorApp.LoadBook(const AFileName: TFileName): Boolean;
var
  Full: TFileName;
begin
  Result := False;
  if Trim(AFileName) = '' then
    Exit;
  Full := ExpandFileNameUTF8(AFileName);
  if not FileExists(UTF8ToSys(Full)) then
  begin
    SetStateText('Файл не найден: ' +
      UTF8ToString(ExtractFileName(AFileName)));
    Exit;
  end;
  { При ошибке чтения причина уже показана в строке состояния компонента. }
  Result := FEditor.LoadFromFile(Full);
  RefreshInfo;
end;

procedure TfrmFb2HeadingEditorApp.OpenSample;
var
  Path: TFileName;
begin
  Path := IncludeTrailingPathDelimiter(SysToUTF8(GetTempDir)) + SampleFileName;
  try
    WriteUtf8Text(Path, SampleBookXml);
  except
    on E: Exception do
    begin
      SetStateText('Не удалось создать пример: ' + UTF8ToString(E.Message));
      Exit;
    end;
  end;
  if not LoadBook(Path) then
    SetStateText('Не удалось открыть пример: ' + SampleFileName);
end;

{ ===================== Обработчики ===================== }

procedure TfrmFb2HeadingEditorApp.EditorModifiedChange(Sender: TObject);
begin
  { Компонент сообщает о смене «есть несохранённые правки» (Modified). }
  RefreshInfo;
end;

procedure TfrmFb2HeadingEditorApp.TreeChanged(Sender: TObject;
  Node: TTreeNode);
begin
  { Выбор узла и перестройка дерева — повод обновить счётчик заголовков. }
  RefreshInfo;
end;

procedure TfrmFb2HeadingEditorApp.FormActivateHandler(Sender: TObject);
begin
  { Встроенные диалоги компонента («Открыть…», «Сохранить как…») меняют его
    состояние без событий приложения — после возврата фокуса обновляем
    подписи окна по свойствам FileName/Modified/Book. }
  RefreshInfo;
end;

procedure TfrmFb2HeadingEditorApp.SampleClicked(Sender: TObject);
begin
  OpenSample;
end;

procedure TfrmFb2HeadingEditorApp.ShowButtonsChanged(Sender: TObject);
begin
  if FEditor <> nil then
    FEditor.ShowButtons := FChkButtons.Checked;
end;

procedure TfrmFb2HeadingEditorApp.FormKeyDownHandler(Sender: TObject;
  var Key: Word; Shift: TShiftState);
begin
  { F5 — перечитать текущий файл (отменить несохранённые правки). Обычные
    стрелки и Ctrl+←/Ctrl+→ не трогаем: ими управляет дерево компонента. }
  if Key = VK_F5 then
  begin
    if FEditor.FileName <> '' then
    begin
      FEditor.Revert;
      RefreshInfo;
    end;
    Key := 0;
  end;
end;

end.
