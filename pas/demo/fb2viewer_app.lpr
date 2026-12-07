program fb2viewer_app;
{ Приложение-просмотрщик pyFB2: слева дерево файлов (FB2, .fb2.zip, EPUB,
  Markdown, DOCX, PDF), в центре просмотрщик (PDF — TFb2PdfView через pdfium,
  остальное — TFb2Viewer), справа оглавление (TFb2Outline / TFb2PdfOutline).
  Границы областей тянутся сплиттерами.

  Запуск:  fb2viewer_app.exe [файл или каталог]

  Для PDF нужен pdfium.dll (Windows) / libpdfium.so (Linux) рядом с .exe —
  см. README.md рядом с этим файлом. }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, SysUtils,
  fb2viewer_app_main;

var
  ArgPath: string;
begin
  Application.Initialize;
  Application.Title := 'pyFB2 — просмотр книг и PDF';
  Application.CreateForm(TfrmFb2ViewerApp, frmFb2ViewerApp);

  { Первый аргумент — файл или каталог. Открываем его в FormShow, когда окно
    уже создано (движку pdfium нужен оконный дескриптор). }
  ArgPath := ParamStr(1);
  if ArgPath <> '' then
    frmFb2ViewerApp.StartupPath := ArgPath;

  Application.Run;
end.
