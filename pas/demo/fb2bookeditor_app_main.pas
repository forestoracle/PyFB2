unit fb2bookeditor_app_main;
{ Демонстрационное приложение для TFb2BookEditor — WYSIWYG-редактора FB2
  (pas/fb2bookeditor.pas). Окно: сверху панель «Пример» и подсказка, ниже —
  компонент-редактор (дерево, вкладки «Блоки»/«Исходник XML», предпросмотр).
  Приложение: «Пример» (учебная книга во временном каталоге), F5 — перечитать
  файл, подтверждение закрытия при несохранённых правках, заголовок окна с
  именем файла и «*», путь к книге аргументом командной строки. }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  LCLType, LazFileUtils, LazUTF8, fb2bookeditor;

const
  AppTitle = 'pyFB2 — редактор книги';
  SampleFileName = 'pyfb2-book-editor-sample.fb2';

type
  TfrmFb2BookEditorApp = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormKeyDownHandler(Sender: TObject; var Key: Word;
      Shift: TShiftState);
  private
    FTopPanel: TPanel;
    FBtnSample: TButton;
    FHint: TLabel;
    FEditor: TFb2BookEditor;
    FBuilt: Boolean;
    FStartupFile: TFileName;

    procedure BuildUi;
    procedure RefreshInfo;
    procedure EditorModifiedChange(Sender: TObject);
    procedure SampleClicked(Sender: TObject);
  public
    function LoadBook(const AFileName: TFileName): Boolean;
    procedure OpenSample;

    property Editor: TFb2BookEditor read FEditor;
    property StartupFile: TFileName read FStartupFile write FStartupFile;
  end;

var
  frmFb2BookEditorApp: TfrmFb2BookEditorApp;

implementation

{$R *.lfm}

const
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
    '      <book-title>Демо-книга: WYSIWYG-редактор FB2</book-title>' + #10 +
    '      <lang>ru</lang>' + #10 +
    '    </title-info>' + #10 +
    '    <document-info>' + #10 +
    '      <author>' + #10 +
    '        <nickname>pyFB2</nickname>' + #10 +
    '      </author>' + #10 +
    '      <date value="2026-12-19">2026-12-19</date>' + #10 +
    '      <id>pyfb2-book-editor-sample</id>' + #10 +
    '      <version>1.0</version>' + #10 +
    '    </document-info>' + #10 +
    '  </description>' + #10 +
    '  <body>' + #10 +
    '    <title>' + #10 +
    '      <p>Демо-книга редактора</p>' + #10 +
    '    </title>' + #10 +
    '    <section>' + #10 +
    '      <title>' + #10 +
    '        <p>Глава 1. Блочное редактирование</p>' + #10 +
    '      </title>' + #10 +
    '      <epigraph>' + #10 +
    '        <p>Ученье — свет, а неученье — тьма.</p>' + #10 +
    '      </epigraph>' + #10 +
    '      <p>Это <strong>полужирный</strong>, <emphasis>курсив</emphasis>, ' +
    '<strikethrough>зачёркнутый</strikethrough>, <code>код</code>, ' +
    'H<sub>2</sub>O и E=mc<sup>2</sup>.</p>' + #10 +
    '      <p>Двойной клик по абзацу открывает его на правку; выделите ' +
    'текст и нажмите Ж или К на панели над блоками.</p>' + #10 +
    '      <subtitle>Подзаголовок</subtitle>' + #10 +
    '      <p>Ссылка на примечание: ' +
    '<a l:href="#n1" type="note">примечание 1</a>.</p>' + #10 +
    '      <cite>' + #10 +
    '        <p>Цитата: двойной клик открывает редактор абзацев и авторов.</p>' +
    #10 +
    '      </cite>' + #10 +
    '      <poem>' + #10 +
    '        <title><p>Стих о редакторе</p></title>' + #10 +
    '        <stanza>' + #10 +
    '          <v>Строка первая проста,</v>' + #10 +
    '          <v>Строка вторая тоже.</v>' + #10 +
    '        </stanza>' + #10 +
    '        <text-author>Демо-поэт</text-author>' + #10 +
    '      </poem>' + #10 +
    '      <table>' + #10 +
    '        <tr><th>Элемент</th><th>Как править</th></tr>' + #10 +
    '        <tr><td>Абзац</td><td>двойной клик на месте</td></tr>' + #10 +
    '        <tr><td>Таблица</td><td>двойной клик — сетка</td></tr>' + #10 +
    '      </table>' + #10 +
    '      <empty-line/>' + #10 +
    '      <p>Вкладка «Исходник XML» показывает всю книгу в SynEdit: ' +
    'измените XML и вернитесь на «Блоки» — правка применится одной ' +
    'транзакцией.</p>' + #10 +
    '    </section>' + #10 +
    '    <section>' + #10 +
    '      <title>' + #10 +
    '        <p>Глава 2. Структура</p>' + #10 +
    '      </title>' + #10 +
    '      <p>Дерево слева повторяет вложенность тел и секций; выбор узла ' +
    'открывает блоки его секции.</p>' + #10 +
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
    '      <p>Примечание из отдельного тела name="notes".</p>' + #10 +
    '    </section>' + #10 +
    '  </body>' + #10 +
    '</FictionBook>' + #10;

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

procedure TfrmFb2BookEditorApp.FormCreate(Sender: TObject);
begin
  BuildUi;
  RefreshInfo;
end;

procedure TfrmFb2BookEditorApp.FormShow(Sender: TObject);
var
  ArgFile: TFileName;
begin
  if FStartupFile = '' then
    Exit;
  ArgFile := FStartupFile;
  FStartupFile := '';
  LoadBook(ArgFile);
end;

procedure TfrmFb2BookEditorApp.BuildUi;
begin
  if FBuilt then
    Exit;
  FBuilt := True;

  Caption := AppTitle;
  Width := 1160;
  Height := 680;
  Constraints.MinWidth := 800;
  Constraints.MinHeight := 460;
  Position := poScreenCenter;
  KeyPreview := True;

  FTopPanel := TPanel.Create(Self);
  FTopPanel.Parent := Self;
  FTopPanel.Align := alTop;
  FTopPanel.Height := 36;
  FTopPanel.BevelOuter := bvNone;
  FTopPanel.Caption := '';

  FBtnSample := TButton.Create(Self);
  FBtnSample.Parent := FTopPanel;
  FBtnSample.SetBounds(8, 6, 120, 26);
  FBtnSample.Caption := 'Пример';
  FBtnSample.Hint := 'Создать учебную книгу во временном каталоге и открыть её';
  FBtnSample.ShowHint := True;
  FBtnSample.OnClick := @SampleClicked;

  FHint := TLabel.Create(Self);
  FHint.Parent := FTopPanel;
  FHint.AutoSize := True;
  FHint.Left := 140;
  FHint.Top := 10;
  FHint.Caption := 'Двойной клик — правка блока/сложного редактора; ' +
    'кнопки блоков и секций; F5 — перечитать; «Исходник XML» — разметка';
  FHint.Font.Color := clGray;

  FEditor := TFb2BookEditor.Create(Self);
  FEditor.Parent := Self;
  FEditor.Align := alClient;
  FEditor.OnModifiedChange := @EditorModifiedChange;
end;

{ ===================== Состояние и загрузка ===================== }

procedure TfrmFb2BookEditorApp.RefreshInfo;
var
  ModTitle: UnicodeString;
begin
  if FEditor = nil then
    Exit;
  ModTitle := AppTitle;
  if FEditor.FileName <> '' then
    ModTitle := ModTitle + ' — ' +
      ExtractFileName(UTF8Encode(FEditor.FileName));
  if FEditor.Modified then
    ModTitle := ModTitle + ' *';
  Caption := UTF8Encode(ModTitle);
end;

function TfrmFb2BookEditorApp.LoadBook(const AFileName: TFileName): Boolean;
var
  Full: TFileName;
begin
  Result := False;
  if Trim(AFileName) = '' then
    Exit;
  Full := ExpandFileNameUTF8(AFileName);
  if not FileExists(UTF8ToSys(Full)) then
    Exit;
  Result := FEditor.LoadBook(Full);
  RefreshInfo;
end;

procedure TfrmFb2BookEditorApp.OpenSample;
var
  Path: TFileName;
begin
  Path := IncludeTrailingPathDelimiter(SysToUTF8(GetTempDir)) + SampleFileName;
  try
    WriteUtf8Text(Path, SampleBookXml);
  except
    Exit;
  end;
  LoadBook(Path);
end;

{ ===================== Обработчики ===================== }

procedure TfrmFb2BookEditorApp.EditorModifiedChange(Sender: TObject);
begin
  RefreshInfo;
end;

procedure TfrmFb2BookEditorApp.SampleClicked(Sender: TObject);
begin
  if FEditor.ConfirmDiscard then
    OpenSample;
end;

procedure TfrmFb2BookEditorApp.FormCloseQuery(Sender: TObject;
  var CanClose: Boolean);
begin
  if FEditor <> nil then
    CanClose := FEditor.ConfirmDiscard
  else
    CanClose := True;
end;

procedure TfrmFb2BookEditorApp.FormKeyDownHandler(Sender: TObject;
  var Key: Word; Shift: TShiftState);
begin
  if Key = VK_F5 then
  begin
    if (FEditor <> nil) and (FEditor.FileName <> '') and
       FEditor.ConfirmDiscard then
    begin
      FEditor.RevertBook;
      RefreshInfo;
    end;
    Key := 0;
  end;
end;

end.
