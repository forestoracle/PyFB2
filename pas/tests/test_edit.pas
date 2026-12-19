program test_edit;
{ Проверка fb2_inline и fb2_edit: правка текста с сохранением разметки,
  undo/redo, слияние правок, rollback, сохранение/перечитывание,
  автообёртка смешанной секции, ValidateBook (ошибки/предупреждения). }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils
  {$IFDEF WINDOWS}, Windows{$ENDIF}
  , fb2_structures, fb2_parser, fb2_writer, fb2_clone, fb2_inline, fb2_edit;

const
  Fixture = 'pas/tests/data/roundtrip_all.fb2';

var
  Passes, Failures: Integer;

procedure Ok(Cond: Boolean; const Name: UnicodeString);
begin
  if Cond then
  begin
    Inc(Passes);
    WriteLn('OK   ', Name);
  end
  else
  begin
    Inc(Failures);
    WriteLn('FAIL ', Name);
  end;
end;

procedure Eq(const Got, Expected, Name: UnicodeString);
begin
  if Got = Expected then
    Ok(True, Name)
  else
  begin
    Ok(False, Name);
    WriteLn('     got:      [', Got, ']');
    WriteLn('     expected: [', Expected, ']');
  end;
end;

function TempFile(const AName: string): UnicodeString;
begin
  Result := UnicodeString(GetTempDir) + AName;
end;

{ --- Поиск в дереве книги -------------------------------------------- }

function FindSectionIn(Sections: TFb2ObjectList;
  const Id: UnicodeString): TSection;
var
  I: Integer;
begin
  Result := nil;
  if Sections = nil then
    Exit;
  for I := 0 to Sections.Count - 1 do
  begin
    if not (Sections[I] is TSection) then
      Continue;
    if TSection(Sections[I]).Id = Id then
      Exit(TSection(Sections[I]));
    Result := FindSectionIn(TSection(Sections[I]).Sections, Id);
    if Result <> nil then
      Exit;
  end;
end;

function FindSection(Bodies: TFb2ObjectList; const Id: UnicodeString): TSection;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to Bodies.Count - 1 do
    if Bodies[I] is TBody then
    begin
      Result := FindSectionIn(TBody(Bodies[I]).Sections, Id);
      if Result <> nil then
        Exit;
    end;
end;

function FindParagraphInList(List: TFb2ObjectList;
  const Id: UnicodeString): TParagraph;
var
  I: Integer;
begin
  Result := nil;
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    if (List[I] is TParagraph) and (TParagraph(List[I]).Id = Id) then
      Exit(TParagraph(List[I]));
end;

function FindParagraphByPrefix(List: TFb2ObjectList;
  const Prefix: UnicodeString): TParagraph;
var
  I: Integer;
  Txt: UnicodeString;
begin
  Result := nil;
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
    if List[I] is TParagraph then
    begin
      Txt := InlineText(TParagraph(List[I]).Content);
      if Copy(Txt, 1, Length(Prefix)) = Prefix then
        Exit(TParagraph(List[I]));
    end;
end;

function FindStyleIn(Nodes: TFb2ObjectList;
  const ATag: UnicodeString): TStyleNode;
var
  I: Integer;
  SN: TStyleNode;
begin
  Result := nil;
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if (SN.Tag <> TEXT_NODE_NAME) and (SN.Tag = ATag) then
      Exit(SN);
    Result := FindStyleIn(SN.Children, ATag);
    if Result <> nil then
      Exit;
  end;
end;

function CountStyleIn(Nodes: TFb2ObjectList;
  const ATag: UnicodeString): Integer;
var
  I: Integer;
  SN: TStyleNode;
begin
  Result := 0;
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if SN.Tag = TEXT_NODE_NAME then
      Continue;
    if SN.Tag = ATag then
      Inc(Result);
    Inc(Result, CountStyleIn(SN.Children, ATag));
  end;
end;

function FindStyleContaining(Nodes: TFb2ObjectList; const ATag,
  Substr: UnicodeString): TStyleNode;
var
  I: Integer;
  SN: TStyleNode;
begin
  Result := nil;
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TStyleNode) then
      Continue;
    SN := TStyleNode(Nodes[I]);
    if SN.Tag = TEXT_NODE_NAME then
      Continue;
    if (SN.Tag = ATag) and (Pos(Substr, InlineText(SN.Children)) > 0) then
      Exit(SN);
    Result := FindStyleContaining(SN.Children, ATag, Substr);
    if Result <> nil then
      Exit;
  end;
end;

function IssuesHas(Issues: TTextList; const Substr: UnicodeString): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to Issues.Count - 1 do
    if Pos(Substr, Issues[I]) > 0 then
      Exit(True);
end;

{ ===================== Тесты ===================== }

procedure TestLoadValidate;
var
  Doc: TFb2Document;
  Issues: TTextList;
begin
  WriteLn('--- загрузка и валидация');
  Doc := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    Doc.LoadFromFile(Fixture);
    Ok(Doc.Book <> nil, 'LoadFromFile: книга загружена');
    Ok(not Doc.Modified, 'LoadFromFile: Modified = False');
    Ok(not Doc.CanUndo and not Doc.CanRedo, 'LoadFromFile: история пуста');
    Ok(not Doc.InEdit, 'LoadFromFile: нет незавершённой правки');
    Ok(ValidateBook(Doc.Book, Issues), 'ValidateBook: полигон валиден');
    Eq(IntToStr(Issues.Count), '0', 'ValidateBook: замечаний нет');
  finally
    Issues.Free;
    Doc.Free;
  end;
end;

procedure TestInlineAndUndo;
var
  Doc, Doc2: TFb2Document;
  Issues: TTextList;
  S1: TSection;
  P: TParagraph;
  Strong: TStyleNode;
  Orig, NewText, OrigSpaces, OutPath: UnicodeString;
begin
  WriteLn('--- inline-правка, undo/redo, сохранение');
  OutPath := TempFile('fb2_edit_saved.fb2');
  Doc := TFb2Document.Create;
  Doc2 := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Ok(P <> nil, 'найден абзац p1');
    Orig := InlineText(P.Content);
    Ok(Pos('жирным', Orig) > 0, 'p1: плоский текст содержит «жирным»');

    { Замена слова внутри strong — стиль сохраняется. }
    NewText := UReplace(Orig, 'жирным', 'ЖИРНЫМ');
    Doc.SetParagraphText(P, NewText, 'p1');
    Ok(Doc.Modified, 'SetParagraphText: Modified = True');
    Ok(Doc.CanUndo, 'SetParagraphText: можно отменить');
    Eq(InlineText(P.Content), NewText, 'SetParagraphText: текст заменён');
    Strong := FindStyleIn(P.Content, 'strong');
    Ok((Strong <> nil) and (InlineText(Strong.Children) = 'ЖИРНЫМ'),
      'SetParagraphText: strong сохранён вокруг нового слова');

    { Undo / Redo. }
    Ok(Doc.Undo, 'Undo -> True');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Eq(InlineText(P.Content), Orig, 'Undo: текст восстановлен');
    Ok(not Doc.Modified, 'Undo: Modified = False');
    Ok(Doc.CanRedo, 'Undo: доступен Redo');
    Ok(Doc.Redo, 'Redo -> True');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Eq(InlineText(P.Content), NewText, 'Redo: текст снова изменён');
    Ok(Doc.Modified, 'Redo: Modified = True');

    { Слияние быстрых правок одного блока в один шаг undo. }
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    Ok(P <> nil, 'найден абзац «Пробелы…»');
    OrigSpaces := InlineText(P.Content);
    Doc.SetParagraphText(P, OrigSpaces + '!', 'spaces-key');
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    Doc.SetParagraphText(P, OrigSpaces + '!!', 'spaces-key');
    Eq(InlineText(P.Content), OrigSpaces + '!!', 'слияние правок: текст');
    Ok(Doc.Undo, 'Undo после серии правок -> True');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    Eq(InlineText(P.Content), OrigSpaces, 'Undo: серия правок отменена целиком');
    P := FindParagraphInList(S1.Content, 'p1');
    Eq(InlineText(P.Content), NewText, 'Undo серии не отменил правку p1');

    { Rollback незавершённой транзакции. }
    Doc.BeginEdit;
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    InlineSetText(P.Content, 'черновик');
    Ok(Doc.InEdit, 'BeginEdit: InEdit = True');
    Doc.Rollback;
    Ok(not Doc.InEdit, 'Rollback: InEdit = False');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    Eq(InlineText(P.Content), OrigSpaces, 'Rollback: текст не изменился');
    Ok(Doc.Modified, 'Rollback: Modified остался True (есть правка p1)');

    { Сохранение и перечитывание. }
    Doc.SaveToFile(OutPath);
    Ok(not Doc.Modified, 'SaveToFile: Modified = False');
    Doc2.LoadFromFile(OutPath);
    Ok(ValidateBook(Doc2.Book, Issues), 'Сохранённая книга валидна');
    S1 := FindSection(Doc2.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Eq(InlineText(P.Content), NewText,
      'После перечитывания: текст p1 сохранён');
    Strong := FindStyleIn(P.Content, 'strong');
    Ok((Strong <> nil) and (InlineText(Strong.Children) = 'ЖИРНЫМ'),
      'После перечитывания: strong сохранён');
    Ok(not Doc2.Modified and not Doc2.CanUndo,
      'После перечитывания: история и Modified сброшены');

    { Revert — перечитать исходный файл. }
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Doc.SetParagraphText(P, 'временный текст');
    Ok(Doc.Modified, 'Revert: перед откатом Modified = True');
    Doc.Revert;
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    Eq(InlineText(P.Content), Orig, 'Revert: исходный текст восстановлен');
    Ok(not Doc.Modified and not Doc.CanUndo,
      'Revert: Modified и история сброшены');
  finally
    SysUtils.DeleteFile(OutPath);
    Issues.Free;
    Doc2.Free;
    Doc.Free;
  end;
end;

procedure TestStyles;
var
  Doc: TFb2Document;
  S1: TSection;
  P: TParagraph;
  N: TStyleNode;
  Orig: UnicodeString;
begin
  WriteLn('--- стили по диапазону (fb2_inline)');
  Doc := TFb2Document.Create;
  try
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphByPrefix(S1.Content, 'Пробелы');
    Orig := InlineText(P.Content);
    { Плоский текст: "Пробелы: первый второй." (0..6 — Пробелы, 9..14 — первый). }

    Doc.ApplyInlineStyle(P.Content, 0, 7, 'strong');
    N := FindStyleIn(P.Content, 'strong');
    Ok((N <> nil) and (InlineText(N.Children) = 'Пробелы'),
      'ApplyInlineStyle: strong вокруг «Пробелы»');
    Eq(InlineText(P.Content), Orig,
      'ApplyInlineStyle: плоский текст не изменился');

    Doc.RemoveInlineStyle(P.Content, 0, 3, 'strong');
    Eq(InlineText(P.Content), Orig,
      'RemoveInlineStyle: плоский текст не изменился');
    N := FindStyleIn(P.Content, 'strong');
    Ok((N <> nil) and (InlineText(N.Children) = 'белы') and
      (CountStyleIn(P.Content, 'strong') = 1),
      'RemoveInlineStyle: strong остался только на «белы»');

    { Ссылка поверх существующего emphasis («первый» = 9..14). }
    Doc.ApplyInlineStyle(P.Content, 9, 6, 'a', '', '#s2', 'note');
    N := FindStyleIn(P.Content, 'a');
    Ok((N <> nil) and (N.LinkType = 'note') and (N.Href = '#s2') and
      (InlineText(N.Children) = 'первый'),
      'ApplyInlineStyle: ссылка type=note вокруг «первый»');
    Eq(InlineText(P.Content), Orig,
      'ApplyInlineStyle: текст со ссылкой не изменился');

    Doc.RemoveInlineStyle(P.Content, 9, 6, 'a');
    Ok(FindStyleIn(P.Content, 'a') = nil,
      'RemoveInlineStyle: ссылка снята');
    N := FindStyleIn(P.Content, 'emphasis');
    Ok((N <> nil) and (InlineText(N.Children) = 'первый'),
      'RemoveInlineStyle: emphasis под ссылкой сохранён');

    { Вставка в середину «второй» (16..21) на позицию 18 сохраняет emphasis. }
    Doc.BeginEdit;
    InlineInsertText(P.Content, 18, 'X');
    Doc.Commit('');
    Ok(Pos('втXорой', InlineText(P.Content)) > 0,
      'InlineInsertText: текст вставлен');
    N := FindStyleContaining(P.Content, 'emphasis', 'втXорой');
    Ok(N <> nil,
      'InlineInsertText: вставка внутри emphasis осталась в стиле');
  finally
    Doc.Free;
  end;
end;

procedure TestSectionOps;
var
  Doc: TFb2Document;
  Issues: TTextList;
  S2, Wrap, S1: TSection;
  P: TParagraph;
begin
  WriteLn('--- секции: заголовок и автообёртка смешанной секции');
  Doc := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    Doc.SetSectionTitle(S1, 'Новая глава');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    Ok((S1.Title <> nil) and (S1.Title.Items.Count = 1) and
      (S1.Title.Items[0] is TParagraph) and
      (InlineText(TParagraph(S1.Title.Items[0]).Content) = 'Новая глава'),
      'SetSectionTitle: заголовок изменён');
    Ok(Doc.Undo, 'SetSectionTitle: Undo -> True');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    Ok(InlineText(TParagraph(S1.Title.Items[0]).Content) = 'Глава первая',
      'SetSectionTitle: Undo вернул заголовок');

    { Смешанная секция: контент + подсекции. }
    S2 := FindSection(Doc.Book.Bodies, 's2');
    P := TParagraph.Create;
    P.Id := 'mixed-p';
    P.Content.Add(TStyleNode.Create(TEXT_NODE_NAME,
      'Текст в смешанной секции'));
    S2.Content.Add(P);
    Ok(SectionIsMixed(S2), 'SectionIsMixed: секция стала смешанной');
    Issues.Clear;
    Ok(ValidateBook(Doc.Book, Issues),
      'ValidateBook: смешанная секция — предупреждение, не ошибка');
    Ok(IssuesHas(Issues, 'предупреждение') and
      IssuesHas(Issues, 'смешанная'),
      'ValidateBook: есть предупреждение о смешанной секции');

    Ok(Doc.FixMixedSection(S2), 'FixMixedSection: обёрнуто -> True');
    Ok(not SectionIsMixed(S2), 'FixMixedSection: секция больше не смешанная');
    Ok((S2.Content.Count = 0) and (S2.Sections.Count = 2),
      'FixMixedSection: 2 подсекции (обёртка + s2-1)');
    Wrap := TSection(S2.Sections[0]);
    Ok((Wrap.Title = nil) and (Wrap.Content.Count = 1) and
      (Wrap.Content[0] = P),
      'FixMixedSection: контент в анонимной первой подсекции');
    Issues.Clear;
    Ok(ValidateBook(Doc.Book, Issues) and (Issues.Count = 0),
      'ValidateBook: после обёртки замечаний нет');
    Ok(Doc.Undo, 'FixMixedSection: Undo -> True');
    S2 := FindSection(Doc.Book.Bodies, 's2');
    Ok(SectionIsMixed(S2), 'Undo: секция снова смешанная');

    { WrapSectionContent напрямую (без документа). }
    Wrap := WrapSectionContent(S2);
    Ok((Wrap <> nil) and (S2.Sections[0] = Wrap) and not SectionIsMixed(S2),
      'WrapSectionContent: обёртка первой подсекцией');
    Ok(WrapSectionContent(S2) = nil,
      'WrapSectionContent: для обычной секции — nil');
  finally
    Issues.Free;
    Doc.Free;
  end;
end;

procedure TestValidationErrors;
var
  Doc: TFb2Document;
  Issues: TTextList;
  S: TSection;
  P: TParagraph;
  Ref: TStyleNode;
begin
  WriteLn('--- ValidateBook: ошибки');
  Doc := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    { Дубликат id. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's2');
    S.Id := 's1';
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues), 'дубликат id — ошибка');
    Ok(IssuesHas(Issues, 'дублируется id: s1'),
      'дубликат id: сообщение');

    { Битая ссылка на изображение. }
    Doc.LoadFromFile(Fixture);
    TBody(Doc.Book.Bodies[0]).Image.Href := '#nope-img';
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues),
      'битая ссылка на изображение — ошибка');
    Ok(IssuesHas(Issues, 'ссылка на изображение #nope-img не найдена'),
      'битая ссылка на изображение: сообщение');

    { Битая ссылка на сноску. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    Ref := TStyleNode.Create('a');
    Ref.Href := '#nope-note';
    Ref.LinkType := 'note';
    Ref.Children.Add(TStyleNode.Create(TEXT_NODE_NAME, '1'));
    P.Content.Add(Ref);
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues), 'битая ссылка на сноску — ошибка');
    Ok(IssuesHas(Issues, 'ссылка на сноску #nope-note не найдена'),
      'битая ссылка на сноску: сообщение');

    { Пустой book-title. }
    Doc.LoadFromFile(Fixture);
    Doc.Book.Description.TitleInfo.BookTitle.Value := '   ';
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues), 'пустой book-title — ошибка');
    Ok(IssuesHas(Issues, 'book-title'), 'пустой book-title: сообщение');

    { Нет version. }
    Doc.LoadFromFile(Fixture);
    Doc.Book.Description.DocumentInfo.HasVersion := False;
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues), 'нет version — ошибка');
    Ok(IssuesHas(Issues, 'document-info: нет version'),
      'нет version: сообщение');

    { Нет title-info. }
    Doc.LoadFromFile(Fixture);
    FreeAndNil(Doc.Book.Description.TitleInfo);
    Issues.Clear;
    Ok(not ValidateBook(Doc.Book, Issues), 'нет title-info — ошибка');
    Ok(IssuesHas(Issues, 'нет description/title-info'),
      'нет title-info: сообщение');
  finally
    Issues.Free;
    Doc.Free;
  end;
end;

procedure TestXmlApply;
var
  Doc, Doc2: TFb2Document;
  Xml: UnicodeString;
  S: TSection;
  P: TParagraph;
  Before: UnicodeString;
  Raised: Boolean;
begin
  WriteLn('--- ToXml / ApplyXml');
  Doc := TFb2Document.Create;
  Doc2 := TFb2Document.Create;
  try
    Eq(Doc.ToXml, '', 'ToXml без книги — пустая строка');

    { Ошибка разбора не меняет книгу и историю. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    Before := InlineText(P.Content);
    Raised := False;
    try
      Doc.ApplyXml('<?xml version="1.0"?><FictionBook><broken>');
    except
      on E: Exception do
        Raised := True;
    end;
    Ok(Raised, 'ApplyXml: битый XML — исключение');
    Eq(InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content), Before,
      'ApplyXml: при ошибке книга не изменилась');
    Ok(not Doc.Modified and not Doc.CanUndo,
      'ApplyXml: при ошибке история не изменилась');

    { Успешное применение XML другой книги — транзакция с Undo/Redo. }
    Doc2.LoadFromFile(Fixture);
    S := FindSection(Doc2.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    Doc2.SetParagraphText(P, 'Текст из XML'); 
    Xml := Doc2.ToXml;
    Ok(Pos('<FictionBook', Xml) > 0, 'ToXml: сериализованная книга');
    Doc.ApplyXml(Xml);
    Eq(InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content),
      'Текст из XML', 'ApplyXml: новая книга применена');
    Ok(Doc.Modified and Doc.CanUndo, 'ApplyXml: транзакция и Modified');
    Ok(Doc.Undo, 'ApplyXml: Undo -> True');
    Eq(InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content), Before,
      'ApplyXml: Undo вернул прежний текст');
    Ok(not Doc.Modified, 'ApplyXml: после Undo Modified = False');
    Ok(Doc.Redo, 'ApplyXml: Redo -> True');
    Eq(InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content),
      'Текст из XML', 'ApplyXml: Redo вернул XML-текст');

    { Применение XML без загруженной книги — исключение. }
    Doc.Free;
    Doc := TFb2Document.Create;
    Raised := False;
    try
      Doc.ApplyXml(Xml);
    except
      on E: Exception do
        Raised := True;
    end;
    Ok(Raised, 'ApplyXml без книги — исключение');
  finally
    Doc.Free;
    Doc2.Free;
  end;
end;

procedure SetupConsole;
begin
  {$IFDEF WINDOWS}
  SetConsoleOutputCP(65001);
  {$ENDIF}
end;

begin
  SetupConsole;
  Passes := 0;
  Failures := 0;
  TestLoadValidate;
  TestInlineAndUndo;
  TestStyles;
  TestSectionOps;
  TestValidationErrors;
  TestXmlApply;
  WriteLn;
  WriteLn('Итого: OK ', Passes, ', FAIL ', Failures);
  if Failures = 0 then
    Halt(0)
  else
    Halt(1);
end.



