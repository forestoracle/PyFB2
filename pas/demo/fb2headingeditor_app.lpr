program fb2headingeditor_app;
{ Демонстрационное приложение для TFb2HeadingEditor — редактора вложенности
  заголовков FB2 (pas/fb2headingeditor.pas): окно с компонентом на всю
  клиентскую область, кнопка «Пример» (учебная книга с перепутанной
  вложенностью глав) и переключатель встроенной панели кнопок компонента,
  статус-бар с названием книги и состоянием правок.

  Запуск:  fb2headingeditor_app.exe [книга.fb2]

  Кнопка «Пример» пишет во временный каталог демо-книгу и открывает её —
  на ней можно сразу попробовать кнопки ← / → (или Ctrl+← / Ctrl+→) и
  сохранение. Подробности — в README.md рядом с этим файлом. }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, SysUtils,
  fb2headingeditor_app_main;

var
  ArgFile: string;
begin
  Application.Initialize;
  Application.Title := 'pyFB2 — редактор вложенности заголовков';
  Application.CreateForm(TfrmFb2HeadingEditorApp, frmFb2HeadingEditorApp);

  { Файл из командной строки открываем в FormShow — когда окно уже создано. }
  ArgFile := ParamStr(1);
  if ArgFile <> '' then
    frmFb2HeadingEditorApp.StartupFile := ArgFile;

  Application.Run;
end.
