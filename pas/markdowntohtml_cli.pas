{ CLI для markdown_to_html — аналог main() из markdown_to_html.py.

  Использование:
      markdowntohtml_cli <файл.md> [выход.html] [каталог_изображений]

  По умолчанию выходной файл — рядом с исходным с расширением .html,
  каталог изображений — "images". Оглавление включается всегда. }

program markdowntohtml_cli;

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  SysUtils
  {$IFDEF WINDOWS}, Windows{$ENDIF}
  , fb2_structures, markdown_to_html;

{ Включить вывод UTF-8 в консоли Windows (иначе кириллица -> «?»). }
procedure SetupConsole;
begin
  {$IFDEF WINDOWS}
  SetConsoleOutputCP(65001);
  {$ENDIF}
end;

procedure PrintUsage;
begin
  WriteLn(ErrOutput,
    'Использование: markdowntohtml_cli <файл.md> [выход.html] [каталог_изображений]');
end;

var
  Source, Output, ImageDir, Path: UnicodeString;
  Converter: TMarkdownToHtmlConverter;
begin
  SetupConsole;
  if ParamCount < 1 then
  begin
    PrintUsage;
    Halt(2);
  end;

  Source := ParamStr(1);
  if ParamCount > 1 then
    Output := ParamStr(2)
  else
    Output := ChangeFileExt(Source, '.html');
  if ParamCount > 2 then
    ImageDir := ParamStr(3)
  else
    ImageDir := 'images';

  Converter := TMarkdownToHtmlConverter.Create(ImageDir);
  try
    try
      Path := Converter.Write(Source, Output);
    except
      on E: Exception do
      begin
        WriteLn(ErrOutput, 'Ошибка: ', E.Message);
        Halt(1);
      end;
    end;
    WriteLn('HTML: ', Path);
    WriteLn('Изображений: ', Converter.Images);
  finally
    Converter.Free;
  end;
end.
