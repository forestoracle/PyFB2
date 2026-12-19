program fb2bookeditor_app;
{ Демонстрационное приложение для TFb2BookEditor — WYSIWYG-редактора FB2
  (pas/fb2bookeditor.pas): окно с компонентом на всю клиентскую область,
  кнопка «Пример» (учебная книга во временном каталоге), F5 — перечитать
  файл, подтверждение закрытия при несохранённых правках.

  Запуск:  fb2bookeditor_app.exe [книга.fb2] }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, SysUtils,
  fb2bookeditor_app_main;

var
  ArgFile: string;
begin
  Application.Initialize;
  Application.Title := 'pyFB2 — редактор книги';
  Application.CreateForm(TfrmFb2BookEditorApp, frmFb2BookEditorApp);

  ArgFile := ParamStr(1);
  if ArgFile <> '' then
    frmFb2BookEditorApp.StartupFile := ArgFile;

  Application.Run;
end.
