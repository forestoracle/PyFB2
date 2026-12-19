program gui_selftest_m4;
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, LCLType, Interfaces,
  fb2_structures, fb2_inline, fb2_edit, fb2blocklist, fb2bookeditor,
  fb2blockeditors, fb2_html;

type
  TAutoTimerHandler = class
    procedure Tick(Sender: TObject);
  end;

var
  Lines: TStringList;
  Passes, Failures: Integer;
  LogPath: string;
  AutoTimer: TTimer;
  AutoHandler: TAutoTimerHandler;
  AutoKind: string;
  AutoStep: Integer;

function FindButtonByCaption(AContainer: TWinControl;
  const ACaption: string): TButton;
var
  I: Integer;
  C: TControl;
begin
  Result := nil;
  if AContainer = nil then
    Exit;
  for I := 0 to AContainer.ControlCount - 1 do
  begin
    C := AContainer.Controls[I];
    if (C is TButton) and (TButton(C).Caption = ACaption) then
      Exit(TButton(C));
    if C is TWinControl then
    begin
      Result := FindButtonByCaption(TWinControl(C), ACaption);
      if Result <> nil then
        Exit;
    end;
  end;
end;

procedure TAutoTimerHandler.Tick(Sender: TObject);
var
  F: TCustomForm;
  B: TButton;
  E1, E2: TEdit;
  Cb: TComboBox;
  I: Integer;
begin
  F := Screen.ActiveCustomForm;
  if F = nil then
    Exit;
  if AutoKind = 'cover' then
  begin
    if Pos('Обложка', F.Caption) = 0 then
      Exit;
    if AutoStep = 0 then
    begin
      Cb := nil;
      for I := 0 to F.ControlCount - 1 do
        if F.Controls[I] is TComboBox then
        begin
          Cb := TComboBox(F.Controls[I]);
          Break;
        end;
      if Cb <> nil then
        Cb.Text := '#cover.png';
      AutoStep := 1;
    end
    else
    begin
      B := FindButtonByCaption(F, 'OK');
      AutoKind := '';
      AutoTimer.Enabled := False;
      if B <> nil then
        B.Click;
    end;
  end
  else if AutoKind = 'find' then
  begin
    if Pos('Поиск', F.Caption) = 0 then
      Exit;
    if AutoStep = 0 then
    begin
      E1 := nil;
      E2 := nil;
      for I := 0 to F.ControlCount - 1 do
        if F.Controls[I] is TEdit then
        begin
          if E1 = nil then
            E1 := TEdit(F.Controls[I])
          else if E2 = nil then
            E2 := TEdit(F.Controls[I]);
        end;
      if E1 <> nil then
        E1.Text := 'Текст';
      if E2 <> nil then
        E2.Text := 'Слово';
      B := FindButtonByCaption(F, 'Заменить все');
      AutoStep := 1;
      if B <> nil then
        B.Click;
    end
    else
    begin
      B := FindButtonByCaption(F, 'Закрыть');
      AutoStep := 0;
      AutoKind := '';
      AutoTimer.Enabled := False;
      if B <> nil then
        B.Click;
    end;
  end
  else if AutoKind = 'ok' then
  begin
    B := FindButtonByCaption(F, 'OK');
    if B <> nil then
    begin
      AutoKind := '';
      AutoTimer.Enabled := False;
      B.Click;
    end;
  end;
end;

procedure Check(Cond: Boolean; const Name: string);
begin
  if Cond then
    Inc(Passes)
  else
    Inc(Failures);
  if Cond then
    Lines.Add('OK   ' + Name)
  else
    Lines.Add('FAIL ' + Name);
end;

procedure Note(const Name: string);
begin
  Lines.Add('NOTE ' + Name);
end;

procedure SaveLog;
var
  FS: TFileStream;
  Raw: RawByteString;
begin
  Raw := UTF8Encode(Lines.Text);
  FS := TFileStream.Create(LogPath, fmCreate);
  try
    if Raw <> '' then
      FS.WriteBuffer(Raw[1], Length(Raw));
  finally
    FS.Free;
  end;
end;

function BuildBigBookXml(const APath: string): Boolean;
var
  Parts: TStringList;
  I, J: Integer;
  Xml: RawByteString;
  FS: TFileStream;
begin
  Result := False;
  Parts := TStringList.Create;
  try
    Parts.Add('<?xml version="1.0" encoding="utf-8"?>');
    Parts.Add('<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" ' +
      'xmlns:l="http://www.w3.org/1999/xlink">');
    Parts.Add('<description><title-info><genre>prose</genre>' +
      '<author><first-name>Тест</first-name></author>' +
      '<book-title>Большая книга</book-title><lang>ru</lang></title-info>' +
      '<document-info><author><nickname>t</nickname></author>' +
      '<date value="2026-01-01">2026-01-01</date><id>big-1</id>' +
      '<version>1.0</version></document-info></description>');
    Parts.Add('<body>');
    for I := 1 to 3 do
    begin
      Parts.Add('<section id="s' + IntToStr(I) + '"><title><p>Секция ' +
        IntToStr(I) + '</p></title>');
      for J := 1 to 250 do
        Parts.Add('<p>Абзац ' + IntToStr(I) + '-' + IntToStr(J) +
          ' длинный текст для проверки виртуализации.</p>');
      Parts.Add('</section>');
    end;
    Parts.Add('</body></FictionBook>');
    Xml := UTF8Encode(Parts.Text);
    FS := TFileStream.Create(APath, fmCreate);
    try
      if Xml <> '' then
        FS.WriteBuffer(Xml[1], Length(Xml));
    finally
      FS.Free;
    end;
    Result := True;
  finally
    Parts.Free;
  end;
end;

function CountBlockViews(ABlocks: TFb2BlockList; AVisibleOnly: Boolean): Integer;
var
  I: Integer;
  C: TControl;
begin
  Result := 0;
  if ABlocks = nil then
    Exit;
  for I := 0 to ABlocks.ControlCount - 1 do
  begin
    C := ABlocks.Controls[I];
    if (C is TFb2BlockView) and ((not AVisibleOnly) or C.Visible) then
      Inc(Result);
  end;
end;

function VisibleHasText(ABlocks: TFb2BlockList; const ANeedle: string): Boolean;
var
  I: Integer;
  C: TControl;
begin
  Result := False;
  if ABlocks = nil then
    Exit;
  for I := 0 to ABlocks.ControlCount - 1 do
  begin
    C := ABlocks.Controls[I];
    if (C is TFb2BlockView) and C.Visible and
       (TFb2BlockView(C).Item <> nil) and
       (Pos(UTF8Decode(ANeedle), TFb2BlockView(C).Item.DisplayText) > 0) then
      Exit(True);
  end;
end;

procedure RunTests;
var
  Form, Form2: TForm;
  Editor, Editor2: TFb2BookEditor;
  BigPath: string;
  Total, Visible: Integer;
  Sec2: TSection;
  V: TFb2BlockView;
  M: TFb2SearchMatch;
  Matches: TFb2SearchMatches;
  Para1: TFb2Object;
  Idx: Integer;
  Y1, Y2: Integer;
  Poem: TPoem;
  Epi: TEpigraph;
  Sec1, Sec3: TSection;
begin
  LogPath := IncludeTrailingPathDelimiter(GetTempDir) + 'pyfb2-m4-selftest.log';
  BigPath := GetTempDir + 'pyfb2_m4_big.fb2';
  Check(BuildBigBookXml(BigPath), 'big book xml создан');

  Form := TForm.Create(nil);
  Form.SetBounds(30, 30, 1400, 850);
  Editor := TFb2BookEditor.Create(Form);
  Editor.Parent := Form;
  Editor.Align := alClient;
  Form.Show;
  Application.ProcessMessages;

  Check(Editor.LoadBook(BigPath), 'LoadBook: большая книга загружена');
  Application.ProcessMessages;
  Note('BlockCount=' + IntToStr(Editor.Blocks.BlockCount) +
    ', Sections=' + IntToStr(TBody(Editor.Document.Book.Bodies[0]).Sections.Count) +
    ', FirstContent=' + IntToStr(TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0]).Content.Count));
  Check(Editor.Blocks.BlockCount = 251, 'виртуализация: BlockCount=251 (секция)');
  Total := CountBlockViews(Editor.Blocks, False);
  Visible := CountBlockViews(Editor.Blocks, True);
  Note('block views: всего=' + IntToStr(Total) + ', видимых=' + IntToStr(Visible) +
    ', ClientH=' + IntToStr(Editor.Blocks.ClientHeight) +
    ', Range=' + IntToStr(Editor.Blocks.VertScrollBar.Range));
  Check((Total > 0) and (Total < 150), 'виртуализация: создано мало видов');
  Check((Visible > 0) and (Visible < 80), 'виртуализация: видимых видов мало');

  { Прокрутка вниз должна создавать виды последних блоков и переиспользовать пул. }
  Editor.Blocks.VertScrollBar.Position :=
    Editor.Blocks.VertScrollBar.Range - Editor.Blocks.ClientHeight;
  if Editor.Blocks.VertScrollBar.Position < 0 then
    Editor.Blocks.VertScrollBar.Position := 0;
  Application.ProcessMessages;
  Note('после прокрутки: Pos=' + IntToStr(Editor.Blocks.VertScrollBar.Position) +
    ', всего видов=' + IntToStr(CountBlockViews(Editor.Blocks, False)) +
    ', видимых=' + IntToStr(CountBlockViews(Editor.Blocks, True)) +
    ', BlockCount=' + IntToStr(Editor.Blocks.BlockCount));
  begin
    for Idx := 0 to Editor.Blocks.ControlCount - 1 do
      if (Editor.Blocks.Controls[Idx] is TFb2BlockView) and
         Editor.Blocks.Controls[Idx].Visible then
      begin
        V := TFb2BlockView(Editor.Blocks.Controls[Idx]);
        if (V.Item <> nil) and (V.Item.Block <> nil) then
          Note('  visible: item idx=' +
            IntToStr(Editor.Blocks.IndexOfBlock(V.Item.Block)) +
            ' text=' + UTF8Encode(Copy(V.Item.DisplayText, 1, 20)));
      end;
  end;
  Check(VisibleHasText(Editor.Blocks, 'Абзац 1-250'),
    'виртуализация: после прокрутки виден последний абзац');
  Check(CountBlockViews(Editor.Blocks, False) < 150,
    'виртуализация: пул не разрастается');

  { Редактирование блока после прокрутки/виртуализации. }
  Editor.Blocks.SelectBlockIndex(1);
  Editor.Blocks.EditBlock(1);
  Application.ProcessMessages;
  Check(Editor.Blocks.Editing, 'виртуализация: EditBlock(1) открыл редактор');
  Editor.Blocks.FinishEdit;
  Application.ProcessMessages;
  Check(not Editor.Blocks.Editing, 'виртуализация: FinishEdit закрыл редактор');
  Check(Editor.Blocks.BlockView(1) <> nil, 'виртуализация: BlockView(1)');

  { Якоря предпросмотра. }
  Editor.RefreshPreview;
  Application.ProcessMessages;
  Y1 := Editor.Preview.AnchorPosition('blk-1');
  Y2 := Editor.Preview.AnchorPosition('blk-2');
  Note('AnchorPosition: blk-1=' + IntToStr(Y1) + ', blk-2=' + IntToStr(Y2));
  Check(Y2 >= 0, 'предпросмотр: якорь blk-2 найден');
  Check(Editor.Preview.AnchorPosition('net-takogo') < 0,
    'предпросмотр: неизвестный якорь = -1');

  { Переход из списка блоков в предпросмотр. }
  Editor.Blocks.SelectBlockIndex(200);
  V := Editor.Blocks.BlockView(200);
  Check(V <> nil, 'синхронизация: BlockView(200)');
  if (V <> nil) and Assigned(V.OnClick) then
    V.OnClick(V);
  Application.ProcessMessages;
  Note('после клика блока 200: Preview.ScrollPosition=' +
    IntToStr(Editor.Preview.ScrollPosition));
  Check(Editor.Preview.ScrollPosition > 0,
    'синхронизация: предпросмотр перешёл к блоку 200');

  { Предпросмотр только текущей секции. }
  Sec2 := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[1]);
  Check(Editor.SelectSection(Sec2), 'секция 2 выбрана');
  Editor.SetPreviewSectionOnly(True);
  Application.ProcessMessages;
  Check((Editor.Preview.Converter <> nil) and
        (Editor.Preview.Converter.TocEntries.Count = 1),
    'предпросмотр: только выбранная секция (1 заголовок)');
  Check(Editor.Preview.AnchorPosition('blk-2') >= 0,
    'предпросмотр секции: якорь блока есть');
  Editor.SetPreviewSectionOnly(False);
  Application.ProcessMessages;

  { Обратная синхронизация: прокрутка/переход в предпросмотре выбирает блок. }
  Sec2 := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0]);
  Check(Editor.SelectSection(Sec2), 'секция 1 выбрана для sync');
  Editor.RefreshPreview;
  Application.ProcessMessages;
  Editor.Preview.GoToAnchor('blk-200');
  Sleep(350);
  Application.ProcessMessages;
  Application.ProcessMessages;
  Note('после GoToAnchor(blk-200): SelectedIndex=' +
    IntToStr(Editor.Blocks.SelectedIndex));
  Check(Editor.Blocks.SelectedIndex = 200,
    'синхронизация: предпросмотр -> выбран блок 200');

  { Drag&drop блоков (логика DropOnView). }
  Check(Editor.SelectSection(
    TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0])),
    'секция 1 выбрана для drag&drop');
  Para1 := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0]).Content[0];
  Check(Editor.Blocks.DragMoveBlock(1, 3), 'drag&drop: DragMoveBlock(1,3)');
  Idx := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0]).Content.IndexOf(Para1);
  Check(Idx = 2, 'drag&drop: блок перемещён в позицию 2');

  { Drag&drop секций (логика Drop в дереве). }
  Sec1 := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[0]);
  Sec3 := TSection(TBody(Editor.Document.Book.Bodies[0]).Sections[2]);
  Check(Editor.DragMoveSection(Sec3, Sec1),
    'drag&drop секций: DragMoveSection(S3,S1)');
  Check(Sec1.Sections.IndexOf(Sec3) >= 0,
    'drag&drop секций: S3 стала подсекцией S1');

  { Новая книга и поиск в UI. }
  Form2 := TForm.Create(nil);
  Form2.SetBounds(80, 80, 1200, 760);
  Editor2 := TFb2BookEditor.Create(Form2);
  Editor2.Parent := Form2;
  Editor2.Align := alClient;
  Form2.Show;
  Application.ProcessMessages;
  Check(Editor2.NewBook, 'NewBook UI: создана');
  Application.ProcessMessages;
  Check(Editor2.Blocks.BlockCount = 2, 'NewBook UI: заголовок + абзац');
  Check(Editor2.Tree.Items.Count = 2, 'NewBook UI: дерево (body + section)');
  Check(Editor2.Modified, 'NewBook UI: Modified=True');
  Application.ProcessMessages;
  Y1 := Editor2.Preview.AnchorPosition('blk-2');
  Note('NewBook AnchorPosition blk-2=' + IntToStr(Y1));
  Check(Y1 >= 0, 'NewBook UI: якорь абзаца в предпросмотре');
  Matches := Editor2.Document.FindAll('Текст', False);
  Check(Length(Matches) = 1, 'NewBook UI: поиск нашёл абзац');
  if Length(Matches) = 1 then
  begin
    M := Matches[0];
    Editor2.GoToSearchMatch(M);
    Check((Editor2.Blocks.SelectedItem <> nil) and
          (Editor2.Blocks.SelectedItem.Block = M.Block),
      'NewBook UI: GoToSearchMatch выбрал блок');
  end;

  { Диалог поиска/замены (авто: Заменить все + Закрыть). }
  Sec2 := TSection(TBody(Editor2.Document.Book.Bodies[0]).Sections[0]);
  if Sec2.Content.Count > 0 then
  begin
    if Sec2.Content[0] is TParagraph then
      Editor2.Document.SetParagraphText(TParagraph(Sec2.Content[0]),
        'Текст новой книги. Текст ещё.');
    AutoKind := 'find';
    AutoStep := 0;
    AutoTimer.Enabled := True;
    Editor2.ShowFindDialog;
    AutoTimer.Enabled := False;
    if Sec2.Content.Count > 0 then
      Check((Sec2.Content[0] is TParagraph) and
            (InlineText(TParagraph(Sec2.Content[0]).Content) =
             'Слово новой книги. Слово ещё.'),
        'Find UI: Заменить все отработал');
  end;

  { Диалог обложки (авто: href + OK). }
  AutoKind := 'cover';
  AutoStep := 0;
  AutoTimer.Enabled := True;
  Editor2.ShowCoverEditor;
  AutoTimer.Enabled := False;
  Check((Editor2.Document.Book.Description.TitleInfo.Coverpage <> nil) and
        (Editor2.Document.Book.Description.TitleInfo.Coverpage.Images.Count = 1),
    'Cover UI: обложка установлена');

  { Диалоги poem и container (авто: OK). }
  if (Sec2 <> nil) then
  begin
    Poem := TPoem.Create;
    Check(Editor2.Document.AddBlock(Sec2, Poem), 'Poem UI: блок добавлен');
    AutoKind := 'ok';
    AutoTimer.Enabled := True;
    Check(EditPoemBlock(Editor2.Document, Poem), 'Poem UI: диалог OK');
    AutoTimer.Enabled := False;
    Epi := TEpigraph.Create;
    Check(Editor2.Document.AddBlock(Sec2, Epi), 'Container UI: эпиграф добавлен');
    AutoKind := 'ok';
    AutoTimer.Enabled := True;
    Check(EditContainerBlock(Editor2.Document, Epi), 'Container UI: диалог OK');
    AutoTimer.Enabled := False;
  end;

  { Smokes на реальных файлах (если есть). }
  Check(Editor.LoadBook('pas/tests/data/roundtrip_all.fb2'),
    'smoke: roundtrip_all.fb2 загружен');
  Application.ProcessMessages;
  if FileExists('pas/demo/Атомная база.fb2') then
  begin
    Check(Editor.LoadBook('pas/demo/Атомная база.fb2'),
      'smoke: Атомная база.fb2 загружена');
    Application.ProcessMessages;
    Check(Editor.Blocks.BlockCount > 0, 'smoke: блоки Атомной базы показаны');
    Editor.RefreshPreview;
    Application.ProcessMessages;
  end;

  Form2.Close;
  Form2.Free;
  Form.Close;
  Form.Free;
  SysUtils.DeleteFile(BigPath);

end;

{ === SELFTEST_BODY === }

begin
  Lines := TStringList.Create;
  Passes := 0;
  Failures := 0;
  try
    Application.Initialize;
    AutoHandler := TAutoTimerHandler.Create;
    AutoTimer := TTimer.Create(nil);
    AutoTimer.Interval := 80;
    AutoTimer.Enabled := False;
    AutoTimer.OnTimer := @AutoHandler.Tick;
    try
      RunTests;
    except
      on E: Exception do
      begin
        Lines.Add('EXCEPTION ' + E.ClassName + ': ' + E.Message);
        Inc(Failures);
      end;
    end;
    FreeAndNil(AutoTimer);
    FreeAndNil(AutoHandler);
    Lines.Add('');
    Lines.Add('Итого: OK ' + IntToStr(Passes) + ', FAIL ' + IntToStr(Failures));
    SaveLog;
  finally
    Lines.Free;
  end;
  if Failures = 0 then
    Halt(0)
  else
    Halt(1);
end.
