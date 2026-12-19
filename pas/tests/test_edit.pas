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

function FindBlockById(List: TFb2ObjectList; const AId: UnicodeString): TFb2Object;
var
  I: Integer;
  B: TFb2Object;
begin
  Result := nil;
  if List = nil then
    Exit;
  for I := 0 to List.Count - 1 do
  begin
    B := List[I];
    if (B is TCite) and (TCite(B).Id = AId) then
      Exit(B);
    if (B is TPoem) and (TPoem(B).Id = AId) then
      Exit(B);
    if (B is TTable) and (TTable(B).Id = AId) then
      Exit(B);
    if (B is TImage) and (TImage(B).Id = AId) then
      Exit(B);
  end;
end;

procedure TestM3Blocks;
var
  Doc: TFb2Document;
  S: TSection;
  P, PNew: TParagraph;
  E: TEpigraph;
  Cite: TCite;
  Poem: TPoem;
  St: TStanza;
  Tbl: TTable;
  Png: array[0..7] of Byte = ($89, $50, $4E, $47, $0D, $0A, $1A, $0A);
  BeforeCount, BeforeBins, Idx: Integer;
  ImgPath, Href, BinId: UnicodeString;
  FS: TFileStream;
  Img: TImage;
  B: TBinary;
  TempDoc: TFb2Document;
begin
  WriteLn('--- M3: пакет, блоки, контейнеры');
  Doc := TFb2Document.Create;
  TempDoc := TFb2Document.Create;
  try
    { Пакетная транзакция: несколько команд — один шаг Undo. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    Doc.BeginBatch;
    Ok(Doc.InBatch, 'BeginBatch: InBatch = True');
    Doc.SetParagraphText(P, 'Пакет A');
    Doc.SetParagraphText(P, 'Пакет B');
    Ok(not Doc.Modified, 'Batch: до CommitBatch Modified = False');
    Doc.CommitBatch;
    Ok(not Doc.InBatch and Doc.Modified, 'CommitBatch: транзакция завершена');
    Eq(InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content), 'Пакет B',
      'Batch: правки применены');
    Ok(Doc.Undo, 'Batch: Undo -> True');
    Ok(Pos('Текст с ', InlineText(FindParagraphInList(
      FindSection(Doc.Book.Bodies, 's1').Content, 'p1').Content)) = 1,
      'Batch: Undo вернул исходный текст');

    { RollbackBatch возвращает книгу-снимок. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    Doc.BeginBatch;
    Doc.SetParagraphText(P, 'Откат');
    Doc.RollbackBatch;
    Ok(not Doc.InBatch, 'RollbackBatch: пакет закрыт');
    P := FindParagraphInList(FindSection(Doc.Book.Bodies, 's1').Content, 'p1');
    Ok((P <> nil) and (Pos('Текст с ', InlineText(P.Content)) = 1),
      'RollbackBatch: книга восстановлена');

    { AddBlock/MoveBlock/DeleteBlock + cite. }
    Doc.LoadFromFile(Fixture);
    S := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S.Content, 'p1');
    BeforeCount := S.Content.Count;
    PNew := TParagraph.Create;
    PNew.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, 'Новый абзац M3'));
    Ok(Doc.AddBlock(S, PNew, P), 'AddBlock: вставлен после p1');
    Eq(IntToStr(S.Content.Count), IntToStr(BeforeCount + 1),
      'AddBlock: число блоков +1');
    Idx := S.Content.IndexOf(PNew);
    Ok(Idx = S.Content.IndexOf(P) + 1, 'AddBlock: позиция после AfterBlock');
    Ok(Doc.MoveBlock(S, PNew, -1), 'MoveBlock: вверх');
    Ok(S.Content.IndexOf(PNew) = Idx - 1, 'MoveBlock: индекс уменьшился');
    Ok(Doc.MoveBlock(S, PNew, 1), 'MoveBlock: вниз');
    Cite := Doc.WrapBlockInCite(S, PNew);
    Ok(Cite <> nil, 'WrapBlockInCite: цитата создана');
    if Cite <> nil then
    begin
      Ok((Cite.Items.Count = 1) and (Cite.Items[0] = PNew),
        'WrapBlockInCite: блок внутри цитаты');
      Ok(S.Content.IndexOf(Cite) >= 0, 'WrapBlockInCite: цитата в Content');
      Ok(Doc.UnwrapCite(S, Cite), 'UnwrapCite: True');
      Ok(S.Content.IndexOf(PNew) >= 0, 'UnwrapCite: блок вернулся в Content');
    end;
    Ok(Doc.DeleteBlock(S, PNew), 'DeleteBlock: True');
    Eq(IntToStr(S.Content.Count), IntToStr(BeforeCount),
      'DeleteBlock: число блоков восстановлено');

    { Эпиграфы секции. }
    BeforeCount := S.Epigraphs.Count;
    E := Doc.AddEpigraph(S);
    Ok(E <> nil, 'AddEpigraph: создан');
    Eq(IntToStr(S.Epigraphs.Count), IntToStr(BeforeCount + 1),
      'AddEpigraph: список вырос');
    P := TParagraph(Doc.AddContainerBlock(E, 'p', nil, 'Эпиграф M3'));
    Ok((P <> nil) and (InlineText(P.Content) = 'Эпиграф M3'),
      'AddContainerBlock: абзац эпиграфа');
    Doc.SetContainerTextAuthors(E, 'Автор 1' + #10 + 'Автор 2');
    Eq(IntToStr(E.TextAuthor.Count), '2', 'SetContainerTextAuthors: 2 автора');
    Ok(Doc.MoveContainerItem(E, P, -1), 'MoveContainerItem: перемещение');
    Ok(Doc.DeleteContainerItem(E, P), 'DeleteContainerItem: удаление');
    Ok(Doc.DeleteEpigraph(S, E), 'DeleteEpigraph: True');
    Eq(IntToStr(S.Epigraphs.Count), IntToStr(BeforeCount),
      'DeleteEpigraph: список восстановлен');

    { Цитата cite1: абзацы и text-author. }
    Cite := TCite(FindBlockById(S.Content, 'cite1'));
    Ok(Cite <> nil, 'найдена цитата cite1');
    if Cite <> nil then
    begin
      P := TParagraph(Doc.AddContainerBlock(Cite, 'p', nil, 'Абзац цитаты M3'));
      Ok((P <> nil) and (InlineText(P.Content) = 'Абзац цитаты M3'),
        'cite: AddContainerBlock p');
      Doc.SetContainerTextAuthors(Cite, 'Автор цитаты M3');
      Ok((Cite.TextAuthor.Count = 1) and
        (InlineText(TParagraph(Cite.TextAuthor[0]).Content) =
          'Автор цитаты M3'), 'cite: SetContainerTextAuthors');
      Ok(Doc.DeleteContainerItem(Cite, P), 'cite: DeleteContainerItem');
    end;

    { Стихотворение poem1. }
    Poem := TPoem(FindBlockById(S.Content, 'poem1'));
    Ok(Poem <> nil, 'найдено стихотворение poem1');
    if Poem <> nil then
    begin
      BeforeCount := Poem.Items.Count;
      St := TStanza(Doc.AddContainerBlock(Poem, 'stanza', nil, 'Стих 1'));
      Ok(St <> nil, 'poem: AddContainerBlock stanza');
      if St <> nil then
      begin
        Eq(IntToStr(Poem.Items.Count), IntToStr(BeforeCount + 1),
          'poem: строф стало больше');
        Doc.SetStanzaVerses(St, 'Строка 1' + #10 + 'Строка 2');
        Ok((St.Verses.Count = 2) and
          (InlineText(TParagraph(St.Verses[1]).Content) = 'Строка 2'),
          'SetStanzaVerses: две строки');
        Ok(Doc.DeleteContainerItem(Poem, St), 'poem: удаление строфы');
        Eq(IntToStr(Poem.Items.Count), IntToStr(BeforeCount),
          'poem: строф снова столько же');
      end;
      Doc.SetPoemTitle(Poem, 'Заголовок стиха M3');
      Ok((Poem.Title <> nil) and
        (Pos('Заголовок стиха M3', InlineText(
          TParagraph(Poem.Title.Items[0]).Content)) > 0),
        'SetPoemTitle: заголовок изменён');
      Doc.SetPoemDate(Poem, '2026', '2026-12-19');
      Ok((Poem.Date <> nil) and (Poem.Date.Value = '2026') and
        (Poem.Date.DateValue = '2026-12-19'), 'SetPoemDate: дата задана');
      Doc.SetContainerTextAuthors(Poem, 'Поэт M3');
      Ok(Poem.TextAuthor.Count = 1, 'poem: SetContainerTextAuthors');
    end;

    { Таблица tbl1. }
    Tbl := TTable(FindBlockById(S.Content, 'tbl1'));
    Ok(Tbl <> nil, 'найдена таблица tbl1');
    if Tbl <> nil then
    begin
      Doc.SetTableSize(Tbl, 2, 2);
      Ok((Tbl.Rows.Count = 2) and
        (TTableRow(Tbl.Rows[0]).Cells.Count = 2) and
        (TTableRow(Tbl.Rows[1]).Cells.Count = 2),
        'SetTableSize: таблица 2x2');
      Doc.SetTableCellText(TTableCell(TTableRow(Tbl.Rows[0]).Cells[0]),
        'Ячейка M3');
      Eq(InlineText(TTableCell(TTableRow(Tbl.Rows[0]).Cells[0]).Children),
        'Ячейка M3', 'SetTableCellText: текст ячейки');
      Doc.SetTableHeaderRow(Tbl, True);
      Ok(TTableCell(TTableRow(Tbl.Rows[0]).Cells[0]).IsHeader and
        TTableCell(TTableRow(Tbl.Rows[0]).Cells[1]).IsHeader,
        'SetTableHeaderRow(True): th в первой строке');
      Doc.SetTableHeaderRow(Tbl, False);
      Ok(not TTableCell(TTableRow(Tbl.Rows[0]).Cells[0]).IsHeader,
        'SetTableHeaderRow(False): снова td');
    end;

    { Картинка из файла, атрибуты, чистка binary. }
    ImgPath := TempFile('pyfb2-m3-selftest.png');
    FS := TFileStream.Create(ImgPath, fmCreate);
    try
      FS.WriteBuffer(Png[0], Length(Png));
    finally
      FS.Free;
    end;
    BeforeBins := Doc.Book.Binaries.Count;
    Img := TImage.Create;
    Ok(Doc.AddImageFromFile(ImgPath, Href, BinId),
      'AddImageFromFile: True');
    Ok((Copy(Href, 1, 1) = '#') and (Length(Href) > 1) and (BinId <> ''),
      'AddImageFromFile: href = #id');
    Ok(Doc.Book.Binaries.Count = BeforeBins + 1,
      'AddImageFromFile: binary добавлен');
    B := TBinary(Doc.Book.Binaries[Doc.Book.Binaries.Count - 1]);
    Ok((B.ContentType = 'image/png') and (Length(B.Data) > 0) and
      (B.Id = BinId), 'AddImageFromFile: content-type и base64');
    Img.Href := Href;
    Ok(Doc.AddBlock(S, Img), 'AddBlock: картинка в секцию');
    Doc.SetImageAttrs(Img, Href, 'Альт M3', 'Заголовок M3');
    Ok((Img.Alt = 'Альт M3') and (Img.Title = 'Заголовок M3'),
      'SetImageAttrs: alt/title');
    Ok(Doc.DeleteBlock(S, Img), 'DeleteBlock: картинка удалена');
    Ok(Doc.Book.Binaries.Count = BeforeBins,
      'DeleteBlock: неиспользуемый binary удалён');
    SysUtils.DeleteFile(ImgPath);
  finally
    Doc.Free;
    TempDoc.Free;
  end;
end;

function HasNoteLink(Nodes: TFb2ObjectList; const Id: UnicodeString): Boolean;
var
  I: Integer;
  SN: TStyleNode;
begin
  Result := False;
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
    if Nodes[I] is TStyleNode then
    begin
      SN := TStyleNode(Nodes[I]);
      if (SN.Tag = 'a') and (SN.LinkType = 'note') and
         (SN.Href = '#' + Id) then
        Exit(True);
      if HasNoteLink(SN.Children, Id) then
        Exit(True);
    end;
end;

procedure TestM3SectionsNotes;
var
  Doc: TFb2Document;
  Issues: TTextList;
  Body, NotesBody: TBody;
  S1, S2, NewSec, Child: TSection;
  P: TParagraph;
  B: TBinary;
  BeforeContent, BeforeSections, BeforeBin, Idx: Integer;
  Fixed: Integer;
  NoteId: UnicodeString;
  NoteSec: TSection;
  Id1, Id2: UnicodeString;
  S1WasLeaf: Boolean;
begin
  WriteLn('--- M3: секции, сноски, нормализация, binary');
  Doc := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    { Секции: добавление/удаление/перемещение/вложение/вынесение. }
    Doc.LoadFromFile(Fixture);
    Body := TBody(Doc.Book.Bodies[0]);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    S2 := FindSection(Doc.Book.Bodies, 's2');
    BeforeSections := Body.Sections.Count;
    NewSec := Doc.AddSection(Body, nil);
    Ok((NewSec <> nil) and (Body.Sections.IndexOf(NewSec) >= 0),
      'AddSection: новая секция в теле');
    Ok((NewSec.Title <> nil) and (NewSec.Title.Items.Count = 1),
      'AddSection: заголовок «Новая глава»');
    Eq(IntToStr(Body.Sections.Count), IntToStr(BeforeSections + 1),
      'AddSection: секций +1');
    Ok(Doc.DeleteSection(Body, NewSec), 'DeleteSection: True');
    Eq(IntToStr(Body.Sections.Count), IntToStr(BeforeSections),
      'DeleteSection: секций снова столько же');

    { Добавление подсекции в секцию с контентом — автообёртка. }
    BeforeContent := S1.Content.Count;
    BeforeSections := S1.Sections.Count;
    S1WasLeaf := BeforeSections = 0;
    Child := Doc.AddSection(Body, S1);
    Ok(Child <> nil, 'AddSection: подсекция создана');
    Ok(S1.Content.Count = 0, 'AddSection: контент родителя обёрнут');
    Ok((S1.Sections.Count = BeforeSections + 2) and
      (S1.Sections[0] is TSection) and
      (TSection(S1.Sections[0]).Title = nil) and
      (TSection(S1.Sections[0]).Content.Count = BeforeContent),
      'AddSection: анонимная обёртка с прежним контентом');
    Ok(S1.Sections.IndexOf(Child) = S1.Sections.Count - 1,
      'AddSection: новая подсекция последней');
    Issues.Clear;
    ValidateBook(Doc.Book, Issues);
    Ok(not IssuesHas(Issues, 'смешанная'),
      'AddSection: смешанных секций нет (валидно)');
    Ok(Doc.Undo, 'AddSection: Undo -> True');
    S1 := FindSection(Doc.Book.Bodies, 's1');
    Ok((S1.Content.Count = BeforeContent) and
      (S1.Sections.Count = BeforeSections),
      'AddSection: Undo вернул контент родителя');
    if S1WasLeaf then
      Ok(not SectionIsMixed(S1), 'AddSection: после Undo s1 снова лист');

    { Вложение/вынесение. }
    Doc.LoadFromFile(Fixture);
    Body := TBody(Doc.Book.Bodies[0]);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    S2 := FindSection(Doc.Book.Bodies, 's2');
    Idx := Body.Sections.IndexOf(S2);
    Ok(Doc.IndentSection(Body, S2), 'IndentSection: True');
    Ok(S1.Sections.IndexOf(S2) >= 0, 'IndentSection: s2 внутри s1');
    Issues.Clear;
    ValidateBook(Doc.Book, Issues);
    Ok(not IssuesHas(Issues, 'смешанная'), 'IndentSection: без смешанных');
    Ok(Doc.OutdentSection(Body, S2), 'OutdentSection: True');
    Ok((Body.Sections.IndexOf(S2) = Idx) and (S1.Sections.IndexOf(S2) < 0),
      'OutdentSection: s2 снова после s1');
    Ok(Doc.MoveSection(Body, S2, -1), 'MoveSection: вверх');
    Ok(Body.Sections.IndexOf(S2) = Idx - 1, 'MoveSection: индекс уменьшился');
    Ok(Doc.MoveSection(Body, S2, 1), 'MoveSection: вниз');
    Ok(Body.Sections.IndexOf(S2) = Idx, 'MoveSection: индекс восстановлен');

    { Удаление единственной секции тела запрещено (body: section+). }
    NotesBody := FindNotesBody(Doc.Book);
    Ok(NotesBody <> nil, 'FindNotesBody: тело примечаний найдено');
    if (NotesBody <> nil) and (NotesBody.Sections.Count > 0) then
    begin
      Idx := NotesBody.Sections.Count;
      Ok(not Doc.DeleteSection(NotesBody, TSection(NotesBody.Sections[0])),
        'DeleteSection: последнюю секцию тела удалить нельзя');
      Eq(IntToStr(NotesBody.Sections.Count), IntToStr(Idx),
        'DeleteSection: тело не изменилось');
    end;

    { AddBlock в секцию с подсекциями и пустым Content. }
    Doc.LoadFromFile(Fixture);
    S2 := FindSection(Doc.Book.Bodies, 's2');
    P := TParagraph.Create;
    P.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, 'Блок в подсекции'));
    Ok(Doc.AddBlock(S2, P), 'AddBlock: в секцию с подсекциями');
    Ok((S2.Content.Count = 0) and (S2.Sections[0] is TSection) and
      (TSection(S2.Sections[0]).Title = nil) and
      (TSection(S2.Sections[0]).Content.IndexOf(P) >= 0),
      'AddBlock: блок ушёл в анонимную первую подсекцию');
    Issues.Clear;
    ValidateBook(Doc.Book, Issues);
    Ok(not IssuesHas(Issues, 'смешанная'),
      'AddBlock: секция не смешанная');

    { Сноска: body notes создаётся/дополняется, ссылка type=note. }
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    P := FindParagraphInList(S1.Content, 'p1');
    NotesBody := FindNotesBody(Doc.Book);
    BeforeSections := 0;
    if NotesBody <> nil then
      BeforeSections := NotesBody.Sections.Count;
    Ok(Doc.InsertNoteLink(P.Content, 1, 4, 'Текст сноски M3', NoteId, NoteSec),
      'InsertNoteLink: True');
    Ok((NoteId <> '') and (NoteSec <> nil) and (NoteSec.Id = NoteId),
      'InsertNoteLink: id и секция примечания');
    NotesBody := FindNotesBody(Doc.Book);
    Ok((NotesBody <> nil) and (NotesBody.Sections.Count = BeforeSections + 1),
      'InsertNoteLink: примечание добавлено в notes');
    Ok(HasNoteLink(P.Content, NoteId), 'InsertNoteLink: ссылка type=note');
    Issues.Clear;
    Ok(ValidateBook(Doc.Book, Issues), 'InsertNoteLink: книга валидна');
    Ok(Doc.Undo, 'InsertNoteLink: Undo -> True');
    P := FindParagraphInList(FindSection(Doc.Book.Bodies, 's1').Content, 'p1');
    Ok(not HasNoteLink(P.Content, NoteId),
      'InsertNoteLink: Undo убрал ссылку');
    NotesBody := FindNotesBody(Doc.Book);
    Ok((NotesBody = nil) or (NotesBody.Sections.Count = BeforeSections),
      'InsertNoteLink: Undo убрал примечание');

    { Уникальность id. }
    Id1 := Doc.UniqueId('note');
    Id2 := Doc.UniqueId('img');
    Ok((Id1 <> '') and (Id2 <> '') and (Id1 <> Id2),
      'UniqueId: разные id');
    Ok(Doc.UniqueId('note') = Id1,
      'UniqueId: детерминирован без изменений');

    { Нормализация смешанных секций перед сохранением. }
    Doc.LoadFromFile(Fixture);
    S1 := FindSection(Doc.Book.Bodies, 's1');
    S1.Sections.Add(TSection.Create);
    Ok(SectionIsMixed(S1), 'Normalize: секция смешанная (подготовка)');
    Issues.Clear;
    ValidateBook(Doc.Book, Issues);
    Ok(IssuesHas(Issues, 'смешанная'), 'Normalize: предупреждение валидатора');
    Fixed := Doc.NormalizeForSave;
    Ok(Fixed >= 1, 'NormalizeForSave: исправлено >= 1');
    Ok(not SectionIsMixed(S1), 'NormalizeForSave: секция не смешанная');
    Issues.Clear;
    ValidateBook(Doc.Book, Issues);
    Ok(not IssuesHas(Issues, 'смешанная'),
      'NormalizeForSave: предупреждение ушло');
    Ok(Doc.Undo, 'NormalizeForSave: Undo -> True');
    Ok(SectionIsMixed(FindSection(Doc.Book.Bodies, 's1')),
      'NormalizeForSave: Undo вернул смешанную секцию');

    { PruneUnusedBinaries. }
    Doc.LoadFromFile(Fixture);
    BeforeBin := Doc.Book.Binaries.Count;
    B := TBinary.Create;
    B.Id := 'unused-bin-m3';
    B.ContentType := 'image/png';
    B.Data := 'AAAA';
    Doc.Book.Binaries.Add(B);
    Ok(Doc.PruneUnusedBinaries >= 1, 'PruneUnusedBinaries: удалено >= 1');
    Ok(Doc.Book.Binaries.Count = BeforeBin,
      'PruneUnusedBinaries: неиспользуемый удалён');
    Ok(Doc.PruneUnusedBinaries = 0, 'PruneUnusedBinaries: повторно 0');
    Idx := 0;
    for Fixed := 0 to Doc.Book.Binaries.Count - 1 do
      if (Doc.Book.Binaries[Fixed] is TBinary) and
         (TBinary(Doc.Book.Binaries[Fixed]).Id = 'cover.jpg') then
        Inc(Idx);
    Ok(Idx = 1, 'PruneUnusedBinaries: cover.jpg остался');
  finally
    Issues.Free;
    Doc.Free;
  end;
end;

procedure WriteUtf8File(const APath: string; const AText: UnicodeString);
var
  FS: TFileStream;
  Raw: RawByteString;
begin
  FS := TFileStream.Create(APath, fmCreate);
  try
    Raw := UTF8Encode(AText);
    if Raw <> '' then
      FS.WriteBuffer(Raw[1], Length(Raw));
  finally
    FS.Free;
  end;
end;

procedure TestM4SearchReplace;
var
  Doc: TFb2Document;
  Sec, S2: TSection;
  P, P2: TParagraph;
  Matches, Matches2: TFb2SearchMatches;
  N: Integer;
  SN: TStyleNode;
  Issues: TTextList;
begin
  WriteLn('--- M4: новая книга, поиск/замена, обложка, inline-картинка');
  Doc := TFb2Document.Create;
  Issues := TTextList.Create;
  try
    Ok(Doc.NewBook('Книга про Лису', 'Иван'), 'NewBook: создана');
    Ok(Doc.Modified, 'NewBook: Modified=True');
    Ok((Doc.Book <> nil) and (Doc.Book.Description <> nil) and
       (Doc.Book.Description.TitleInfo <> nil) and
       (Doc.Book.Description.TitleInfo.BookTitle <> nil) and
       (Doc.Book.Description.TitleInfo.BookTitle.Value = 'Книга про Лису'),
       'NewBook: book-title');
    Ok((Doc.Book.Description.TitleInfo.Authors.Count = 1) and
       (TAuthor(Doc.Book.Description.TitleInfo.Authors[0]).FirstName = 'Иван'),
       'NewBook: автор');
    Ok((Doc.Book.Bodies.Count = 1) and
       (TBody(Doc.Book.Bodies[0]).Sections.Count = 1),
       'NewBook: тело и секция');
    Ok(ValidateBook(Doc.Book, Issues), 'NewBook: ValidateBook без ошибок');
    Ok(Doc.ToXml <> '', 'NewBook: ToXml непустой');

    Sec := TSection(TBody(Doc.Book.Bodies[0]).Sections[0]);
    P := TParagraph(Sec.Content[0]);
    Doc.SetSectionTitle(Sec, 'Лиса в лесу');
    Doc.SetParagraphText(P, 'Лиса и ЛИСА. Лисёнок спит.');

    Matches := Doc.FindAll('лиса', False);
    Ok(Length(Matches) = 3, 'FindAll: без регистра — 3');
    Ok((Length(Matches) > 0) and Matches[0].InTitle and
       (Matches[0].Section = Sec), 'FindAll: заголовок первым');
    Ok((Length(Matches) > 0) and (Matches[0].Context <> ''),
       'FindAll: контекст заполнен');
    Matches2 := Doc.FindAll('Лиса', True);
    Ok(Length(Matches2) = 2, 'FindAll: с регистром — 2');
    Matches2 := Doc.FindAll('лисёнок', False);
    Ok(Length(Matches2) = 1, 'FindAll: «ё» без регистра');
    Matches2 := Doc.FindAll('нет-такого', False);
    Ok(Length(Matches2) = 0, 'FindAll: пустой результат');

    Matches := Doc.FindAll('Лиса', True);
    Ok(Doc.ReplaceRange(Matches[0].Nodes, Matches[0].Pos, Matches[0].Len,
      'Волк'), 'ReplaceRange: замена в заголовке');
    Eq(InlineText(TParagraph(Sec.Title.Items[0]).Content), 'Волк в лесу',
      'ReplaceRange: заголовок изменён');

    { Замена внутри стиля сохраняет стиль. }
    P2 := TParagraph.Create;
    SN := TStyleNode.Create('strong');
    SN.Children.Add(TStyleNode.Create(TEXT_NODE_NAME, 'Жирный'));
    P2.Content.Clear;
    P2.Content.Add(SN);
    Ok(Doc.AddBlock(Sec, P2), 'AddBlock: абзац со стилем');
    Matches2 := Doc.FindAll('Жирный', True);
    Ok(Length(Matches2) = 1, 'FindAll: слово в strong');
    if Length(Matches2) = 1 then
    begin
      Ok(Doc.ReplaceRange(Matches2[0].Nodes, Matches2[0].Pos,
        Matches2[0].Len, 'Толстый'), 'ReplaceRange: в strong');
      SN := FindStyleIn(P2.Content, 'strong');
      Ok((SN <> nil) and (InlineText(SN.Children) = 'Толстый'),
        'ReplaceRange: стиль strong сохранён');
    end;

    N := Doc.ReplaceAll('лис', 'кот', False);
    Ok(N = 3, 'ReplaceAll: заменено 3');
    Eq(InlineText(P.Content), 'кота и котА. котёнок спит.',
      'ReplaceAll: текст абзаца');
    Ok(Doc.CanUndo, 'ReplaceAll: есть undo');
    Doc.Undo;
    Sec := TSection(TBody(Doc.Book.Bodies[0]).Sections[0]);
    P := TParagraph(Sec.Content[0]);
    Eq(InlineText(P.Content), 'Лиса и ЛИСА. Лисёнок спит.',
      'ReplaceAll: Undo восстановил абзац');

    { Обложка. }
    Doc.SetCoverImage('#cover.png', 'Обложка');
    Ok((Doc.Book.Description.TitleInfo.Coverpage <> nil) and
       (Doc.Book.Description.TitleInfo.Coverpage.Images.Count = 1) and
       (TInlineImage(Doc.Book.Description.TitleInfo.Coverpage.Images[0]).Href =
         '#cover.png'), 'SetCoverImage: установлена');
    Ok(Pos('<coverpage', Doc.ToXml) > 0, 'SetCoverImage: в XML');
    Doc.SetCoverImage('', '');
    Ok(Doc.Book.Description.TitleInfo.Coverpage = nil,
      'SetCoverImage: удалена');

    { Inline-картинка. }
    Sec := TSection(TBody(Doc.Book.Bodies[0]).Sections[0]);
    P2 := TParagraph.Create;
    Doc.AddBlock(Sec, P2);
    P2.Content.Clear;
    P2.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, 'До '));
    SN := TStyleNode.Create('image');
    SN.ImageHref := '#a.png';
    SN.ImageAlt := 'a';
    P2.Content.Add(SN);
    P2.Content.Add(TStyleNode.Create(TEXT_NODE_NAME, ' после'));
    Ok(Doc.SetInlineImageHref(P2.Content, 3, '#b.png', 'b'),
      'SetInlineImageHref: image в позиции 3');
    SN := InlineNodeAt(P2.Content, 3);
    Ok((SN <> nil) and (SN.Tag = 'image') and (SN.ImageHref = '#b.png') and
       (SN.ImageAlt = 'b'), 'SetInlineImageHref: поля изменены');
    Ok(not Doc.SetInlineImageHref(P2.Content, 0, '#c.png', 'c'),
      'SetInlineImageHref: не image -> False');
    Ok(not Doc.SetInlineImageHref(P2.Content, 99, '#c.png', 'c'),
      'SetInlineImageHref: вне диапазона -> False');

    { MoveSectionTo. }
    Doc.NewBook('Секции', '');
    Sec := TSection(TBody(Doc.Book.Bodies[0]).Sections[0]);
    Doc.SetSectionTitle(Sec, 'S1');
    Ok(Doc.AddSection(TBody(Doc.Book.Bodies[0]), nil) <> nil,
      'MoveSectionTo: добавлена S2');
    S2 := TSection(TBody(Doc.Book.Bodies[0]).Sections[1]);
    Doc.SetSectionTitle(S2, 'S2');
    Ok(not Doc.MoveSectionTo(TBody(Doc.Book.Bodies[0]), Sec, Sec),
      'MoveSectionTo: в себя нельзя');
    Ok(Doc.MoveSectionTo(TBody(Doc.Book.Bodies[0]), S2, Sec),
      'MoveSectionTo: S2 внутрь S1');
    Ok((Sec.Sections.IndexOf(S2) >= 0) and
       (TBody(Doc.Book.Bodies[0]).Sections.IndexOf(S2) < 0),
       'MoveSectionTo: S2 стала подсекцией S1');
    Ok(not Doc.MoveSectionTo(TBody(Doc.Book.Bodies[0]), Sec, S2),
      'MoveSectionTo: предок в потомка нельзя');
    Ok(Doc.MoveSectionTo(TBody(Doc.Book.Bodies[0]), S2, nil),
      'MoveSectionTo: S2 обратно на верх');
    Ok(TBody(Doc.Book.Bodies[0]).Sections.IndexOf(S2) >= 0,
      'MoveSectionTo: S2 снова в теле');
  finally
    Issues.Free;
    Doc.Free;
  end;
end;

procedure TestM3Tails;
var
  Doc: TFb2Document;
  Sec: TSection;
  Poem: TPoem;
  Epi1, Epi2: TEpigraph;
  St: TStanza;
  Sub: TSubtitle;
begin
  WriteLn('--- M3-хвосты: эпиграфы стихотворения, подзаголовок строфы');
  Doc := TFb2Document.Create;
  try
    Doc.NewBook('Стихи', '');
    Sec := TSection(TBody(Doc.Book.Bodies[0]).Sections[0]);
    Poem := TPoem.Create;
    Ok(Doc.AddBlock(Sec, Poem), 'poem: добавлено в секцию');
    Epi1 := TEpigraph(Doc.AddContainerBlock(Poem, 'epigraph', nil,
      'Эпиграф 1'));
    Ok((Epi1 <> nil) and (Poem.Epigraphs.Count = 1) and
       (Poem.Epigraphs[0] = Epi1), 'poem: AddContainerBlock epigraph');
    Eq(InlineText(TParagraph(Epi1.Items[0]).Content), 'Эпиграф 1',
      'poem: текст эпиграфа');
    Epi2 := TEpigraph(Doc.AddContainerBlock(Poem, 'epigraph', nil,
      'Эпиграф 2'));
    Ok((Epi2 <> nil) and (Poem.Epigraphs.Count = 2), 'poem: второй эпиграф');
    Ok(Doc.MoveContainerItem(Poem, Epi2, -1) and
       (Poem.Epigraphs[0] = Epi2), 'poem: MoveContainerItem эпиграфа');
    Ok(Doc.DeleteContainerItem(Poem, Epi1) and
       (Poem.Epigraphs.Count = 1) and (Poem.Epigraphs[0] = Epi2),
       'poem: DeleteContainerItem эпиграфа');

    St := TStanza(Doc.AddContainerBlock(Poem, 'stanza', nil, 'Строка 1'));
    Ok(St <> nil, 'poem: строфа добавлена');
    Sub := TSubtitle(Doc.AddContainerBlock(St, 'subtitle', nil,
      'Подзаголовок строфы'));
    Ok((Sub <> nil) and (St.Subtitle = Sub), 'stanza: подзаголовок добавлен');
    Eq(InlineText(St.Subtitle.Content), 'Подзаголовок строфы',
      'stanza: текст подзаголовка');
    Ok(Doc.DeleteContainerItem(St, Sub) and (St.Subtitle = nil),
      'stanza: подзаголовок удалён');
    Ok(Doc.AddContainerBlock(St, 'subtitle', nil, 'Новый') <> nil,
      'stanza: подзаголовок добавлен снова');
  finally
    Doc.Free;
  end;
end;

procedure TestM4Unknown;
const
  Xml =
    '<?xml version="1.0" encoding="utf-8"?>' +
    '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" ' +
    'xmlns:l="http://www.w3.org/1999/xlink" data-book="b1">' +
    '<description><title-info><genre>prose</genre>' +
    '<author><first-name>Иван</first-name></author>' +
    '<book-title>Расширенная</book-title><lang>ru</lang></title-info>' +
    '<document-info><author><nickname>x</nickname></author>' +
    '<date value="2026-01-01">2026-01-01</date><id>u1</id>' +
    '<version>1.0</version></document-info></description>' +
    '<body data-body="bx"><section id="s1" data-sec="sx">' +
    '<title><p>Заголовок</p></title>' +
    '<p data-p="px">Текст <ext:tag xmlns:ext="urn:ext" data-i="ix">' +
    'внутри</ext:tag> и <strong>жирный</strong>.</p>' +
    '<aside data-x="y"><p>Неизвестный блок</p></aside>' +
    '<extra-body>хвост тела</extra-body>' +
    '</section></body>' +
    '<binary id="b1" content-type="image/png">AA==</binary>' +
    '</FictionBook>';
var
  Doc: TFb2Document;
  Path: string;
  OutXml: UnicodeString;
  Sec: TSection;
  P: TParagraph;
  SN: TStyleNode;
  CloneBook: TFictionBook;
  CloneXml: UnicodeString;
  W: TFb2Writer;
  I: Integer;
begin
  WriteLn('--- M4: passthrough неизвестных элементов/атрибутов');
  Path := UTF8Encode(TempFile('pyfb2_m4_unknown.fb2'));
  WriteUtf8File(Path, UnicodeString(Xml));
  Doc := TFb2Document.Create;
  try
    try
      Doc.LoadFromFile(Path);
    except
      on E: Exception do
      begin
        Ok(False, 'Unknown: загрузка (' + E.Message + ')');
        Exit;
      end;
    end;
    Ok(Doc.Book <> nil, 'Unknown: книга загружена');
    OutXml := Doc.ToXml;
    Ok(Pos('data-book="b1"', OutXml) > 0,
      'Unknown: атрибут корня сохранён');
    Ok(Pos('data-body="bx"', OutXml) > 0,
      'Unknown: атрибут body сохранён');
    Ok(Pos('data-sec="sx"', OutXml) > 0,
      'Unknown: атрибут section сохранён');
    Ok(Pos('data-p="px"', OutXml) > 0,
      'Unknown: атрибут p сохранён');
    Ok((Pos('<aside data-x="y">', OutXml) > 0) and
       (Pos('Неизвестный блок', OutXml) > 0),
       'Unknown: блочный элемент сохранён');
    Ok(Pos('data-i="ix"', OutXml) > 0,
      'Unknown: inline-элемент/атрибут сохранён');
    Ok(Pos('внутри', OutXml) > 0,
      'Unknown: текст inline-элемента сохранён');
    Ok(Pos('хвост тела', OutXml) > 0,
      'Unknown: неизвестный дочерний элемент body сохранён');

    Sec := FindSection(Doc.Book.Bodies, 's1');
    Ok((Sec <> nil) and (Sec.Content.Count >= 2) and
       (Sec.Content[1] is TUnknownBlock), 'Unknown: TUnknownBlock в модели');
    P := FindParagraphInList(Sec.Content, 'p1');
    if P = nil then
      P := FindParagraphByPrefix(Sec.Content, 'Текст');
    Ok(P <> nil, 'Unknown: абзац с inline-расширением найден');
    if P <> nil then
    begin
      SN := nil;
      for I := 0 to P.Content.Count - 1 do
        if (P.Content[I] is TStyleNode) and
           (TStyleNode(P.Content[I]).Tag <> TEXT_NODE_NAME) and
           (TStyleNode(P.Content[I]).Tag <> 'strong') then
        begin
          SN := TStyleNode(P.Content[I]);
          Break;
        end;
      Ok((SN <> nil) and (SN.ExtraAttrs <> nil) and
         (SN.ExtraAttrs.Count > 0), 'Unknown: inline-узел с ExtraAttrs');
    end;

    CloneBook := TFictionBook(CloneObject(Doc.Book));
    try
      W := TFb2Writer.Create;
      try
        CloneXml := W.ToXML(CloneBook);
      finally
        W.Free;
      end;
      Ok((Pos('data-book="b1"', CloneXml) > 0) and
         (Pos('<aside data-x="y">', CloneXml) > 0),
         'Unknown: CloneObject копирует passthrough');
    finally
      CloneBook.Free;
    end;
  finally
    Doc.Free;
    SysUtils.DeleteFile(Path);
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
  TestM3Blocks;
  TestM3SectionsNotes;
  TestM4SearchReplace;
  TestM3Tails;
  TestM4Unknown;
  WriteLn;
  WriteLn('Итого: OK ', Passes, ', FAIL ', Failures);
  if Failures = 0 then
    Halt(0)
  else
    Halt(1);
end.



