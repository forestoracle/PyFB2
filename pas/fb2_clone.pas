unit fb2_clone;
{ Глубокая копия структур FB2 (аналог copy.deepcopy в Python).

  Вынесено из fb2_split_merge.pas, чтобы клонированием могли пользоваться
  и другие модули (например, fb2_edit — снимки для undo/redo). }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, fb2_structures;

{ Глубокая копия узла FB2 (владелец — вызывающий; nil -> nil). }
function CloneObject(Obj: TFb2Object): TFb2Object;
{ Глубокая копия списка (владелец — вызывающий). }
function CloneList(Src: TFb2ObjectList): TFb2ObjectList;
{ Копия списка строк. }
function CloneTextList(Src: TTextList): TTextList;

implementation



function CloneList(Src: TFb2ObjectList): TFb2ObjectList;
var
  I: Integer;
begin
  Result := TFb2ObjectList.Create;
  if Src = nil then
    Exit;
  for I := 0 to Src.Count - 1 do
    Result.Add(CloneObject(Src[I]));
end;

function CloneTextList(Src: TTextList): TTextList;
var
  I: Integer;
begin
  Result := TTextList.Create;
  if Src = nil then
    Exit;
  for I := 0 to Src.Count - 1 do
    Result.Add(Src[I]);
end;

{ Заменить список на копию исходного (nil -> пустой список). }
procedure SetObjList(var Target: TFb2ObjectList; Src: TFb2ObjectList);
begin
  FreeAndNil(Target);
  Target := CloneList(Src);
end;

procedure SetTextList(var Target: TTextList; Src: TTextList);
begin
  FreeAndNil(Target);
  Target := CloneTextList(Src);
end;

procedure CopyStyleFields(Src, Dst: TStyleNode);
begin
  Dst.Tag := Src.Tag;
  Dst.Text := Src.Text;
  SetObjList(Dst.Children, Src.Children);
  Dst.Href := Src.Href;
  Dst.StyleName := Src.StyleName;
  Dst.LinkType := Src.LinkType;
  Dst.ImageHref := Src.ImageHref;
  Dst.ImageAlt := Src.ImageAlt;
  Dst.Lang := Src.Lang;
  Dst.XlinkType := Src.XlinkType;
end;

function CloneStyleNode(Src: TStyleNode): TStyleNode;
begin
  Result := TStyleNode.Create(Src.Tag);
  CopyStyleFields(Src, Result);
end;

function CloneObjectBare(Obj: TFb2Object): TFb2Object; forward;

function CloneObjectBare(Obj: TFb2Object): TFb2Object;
var
  R: TFb2Object;
begin
  Result := nil;
  if Obj = nil then
    Exit;

  { --- простые элементы --------------------------------------------- }
  if Obj is TTextField then
  begin
    R := TTextField.Create;
    TTextField(R).Value := TTextField(Obj).Value;
    TTextField(R).Lang := TTextField(Obj).Lang;
    Exit(R);
  end;

  if Obj is TDateField then
  begin
    R := TDateField.Create;
    TDateField(R).Value := TDateField(Obj).Value;
    TDateField(R).DateValue := TDateField(Obj).DateValue;
    TDateField(R).Lang := TDateField(Obj).Lang;
    Exit(R);
  end;

  if Obj is TCustomInfo then
  begin
    R := TCustomInfo.Create;
    TCustomInfo(R).Value := TCustomInfo(Obj).Value;
    TCustomInfo(R).InfoType := TCustomInfo(Obj).InfoType;
    TCustomInfo(R).Lang := TCustomInfo(Obj).Lang;
    Exit(R);
  end;

  if Obj is TStylesheet then
  begin
    R := TStylesheet.Create;
    TStylesheet(R).SheetType := TStylesheet(Obj).SheetType;
    TStylesheet(R).Value := TStylesheet(Obj).Value;
    Exit(R);
  end;

  { --- разметка (порядок важен: наследники раньше TStyleNode) ------ }
  if Obj is TTableCell then
  begin
    R := TTableCell.Create;
    CopyStyleFields(TTableCell(Obj), TStyleNode(R));
    TTableCell(R).Colspan := TTableCell(Obj).Colspan;
    TTableCell(R).Rowspan := TTableCell(Obj).Rowspan;
    TTableCell(R).Align := TTableCell(Obj).Align;
    TTableCell(R).VAlign := TTableCell(Obj).VAlign;
    TTableCell(R).Style := TTableCell(Obj).Style;
    TTableCell(R).Id := TTableCell(Obj).Id;
    TTableCell(R).IsHeader := TTableCell(Obj).IsHeader;
    Exit(R);
  end;

  if Obj is TStyleNode then
    Exit(CloneStyleNode(TStyleNode(Obj)));

  { --- таблицы ------------------------------------------------------ }
  if Obj is TTableRow then
  begin
    R := TTableRow.Create;
    TTableRow(R).Align := TTableRow(Obj).Align;
    SetObjList(TTableRow(R).Cells, TTableRow(Obj).Cells);
    Exit(R);
  end;

  if Obj is TTable then
  begin
    R := TTable.Create;
    SetObjList(TTable(R).Rows, TTable(Obj).Rows);
    TTable(R).Style := TTable(Obj).Style;
    TTable(R).Id := TTable(Obj).Id;
    Exit(R);
  end;

  { --- изображения и бинарные данные -------------------------------- }
  if Obj is TImage then
  begin
    R := TImage.Create;
    TImage(R).Href := TImage(Obj).Href;
    TImage(R).Alt := TImage(Obj).Alt;
    TImage(R).Title := TImage(Obj).Title;
    TImage(R).Id := TImage(Obj).Id;
    TImage(R).XlinkType := TImage(Obj).XlinkType;
    Exit(R);
  end;

  if Obj is TInlineImage then
  begin
    R := TInlineImage.Create;
    TInlineImage(R).Href := TInlineImage(Obj).Href;
    TInlineImage(R).Alt := TInlineImage(Obj).Alt;
    TInlineImage(R).XlinkType := TInlineImage(Obj).XlinkType;
    Exit(R);
  end;

  if Obj is TBinary then
  begin
    R := TBinary.Create;
    TBinary(R).Id := TBinary(Obj).Id;
    TBinary(R).ContentType := TBinary(Obj).ContentType;
    TBinary(R).Data := TBinary(Obj).Data;
    Exit(R);
  end;

  { --- блочные элементы --------------------------------------------- }
  if Obj is TParagraph then
  begin
    R := TParagraph.Create;
    SetObjList(TParagraph(R).Content, TParagraph(Obj).Content);
    TParagraph(R).Id := TParagraph(Obj).Id;
    TParagraph(R).Style := TParagraph(Obj).Style;
    TParagraph(R).Lang := TParagraph(Obj).Lang;
    Exit(R);
  end;

  if Obj is TSubtitle then
  begin
    R := TSubtitle.Create;
    SetObjList(TSubtitle(R).Content, TSubtitle(Obj).Content);
    TSubtitle(R).Id := TSubtitle(Obj).Id;
    TSubtitle(R).Style := TSubtitle(Obj).Style;
    TSubtitle(R).Lang := TSubtitle(Obj).Lang;
    Exit(R);
  end;

  if Obj is TEmptyLine then
  begin
    R := TEmptyLine.Create;
    Exit(R);
  end;

  if Obj is TUnknownBlock then
  begin
    R := TUnknownBlock.Create;
    TUnknownBlock(R).TagName := TUnknownBlock(Obj).TagName;
    TUnknownBlock(R).RawXml := TUnknownBlock(Obj).RawXml;
    Exit(R);
  end;

  if Obj is TTitle then
  begin
    R := TTitle.Create;
    SetObjList(TTitle(R).Items, TTitle(Obj).Items);
    TTitle(R).Lang := TTitle(Obj).Lang;
    Exit(R);
  end;

  if Obj is TEpigraph then
  begin
    R := TEpigraph.Create;
    SetObjList(TEpigraph(R).Items, TEpigraph(Obj).Items);
    SetObjList(TEpigraph(R).TextAuthor, TEpigraph(Obj).TextAuthor);
    TEpigraph(R).Id := TEpigraph(Obj).Id;
    Exit(R);
  end;

  if Obj is TStanza then
  begin
    R := TStanza.Create;
    if TStanza(Obj).Title <> nil then
      TStanza(R).Title := TTitle(CloneObject(TStanza(Obj).Title));
    if TStanza(Obj).Subtitle <> nil then
      TStanza(R).Subtitle := TSubtitle(CloneObject(TStanza(Obj).Subtitle));
    SetObjList(TStanza(R).Verses, TStanza(Obj).Verses);
    TStanza(R).Lang := TStanza(Obj).Lang;
    Exit(R);
  end;

  if Obj is TPoem then
  begin
    R := TPoem.Create;
    if TPoem(Obj).Title <> nil then
      TPoem(R).Title := TTitle(CloneObject(TPoem(Obj).Title));
    SetObjList(TPoem(R).Epigraphs, TPoem(Obj).Epigraphs);
    SetObjList(TPoem(R).Items, TPoem(Obj).Items);
    SetObjList(TPoem(R).TextAuthor, TPoem(Obj).TextAuthor);
    if TPoem(Obj).Date <> nil then
      TPoem(R).Date := TDateField(CloneObject(TPoem(Obj).Date));
    TPoem(R).Id := TPoem(Obj).Id;
    TPoem(R).Lang := TPoem(Obj).Lang;
    Exit(R);
  end;

  if Obj is TCite then
  begin
    R := TCite.Create;
    SetObjList(TCite(R).Items, TCite(Obj).Items);
    SetObjList(TCite(R).TextAuthor, TCite(Obj).TextAuthor);
    TCite(R).Id := TCite(Obj).Id;
    TCite(R).Lang := TCite(Obj).Lang;
    Exit(R);
  end;

  if Obj is TAnnotation then
  begin
    R := TAnnotation.Create;
    SetObjList(TAnnotation(R).Items, TAnnotation(Obj).Items);
    TAnnotation(R).Id := TAnnotation(Obj).Id;
    TAnnotation(R).Lang := TAnnotation(Obj).Lang;
    Exit(R);
  end;

  { --- секции и body ------------------------------------------------ }
  if Obj is TSection then
  begin
    R := TSection.Create;
    if TSection(Obj).Title <> nil then
      TSection(R).Title := TTitle(CloneObject(TSection(Obj).Title));
    SetObjList(TSection(R).Epigraphs, TSection(Obj).Epigraphs);
    if TSection(Obj).Image <> nil then
      TSection(R).Image := TImage(CloneObject(TSection(Obj).Image));
    if TSection(Obj).Annotation <> nil then
      TSection(R).Annotation := TAnnotation(CloneObject(TSection(Obj).Annotation));
    SetObjList(TSection(R).Sections, TSection(Obj).Sections);
    SetObjList(TSection(R).Content, TSection(Obj).Content);
    TSection(R).Id := TSection(Obj).Id;
    TSection(R).Lang := TSection(Obj).Lang;
    TSection(R).HeadingId := TSection(Obj).HeadingId;
    TSection(R).ParentId := TSection(Obj).ParentId;
    Exit(R);
  end;

  if Obj is TBody then
  begin
    R := TBody.Create;
    if TBody(Obj).Image <> nil then
      TBody(R).Image := TImage(CloneObject(TBody(Obj).Image));
    if TBody(Obj).Title <> nil then
      TBody(R).Title := TTitle(CloneObject(TBody(Obj).Title));
    SetObjList(TBody(R).Epigraphs, TBody(Obj).Epigraphs);
    SetObjList(TBody(R).Sections, TBody(Obj).Sections);
    TBody(R).Name := TBody(Obj).Name;
    TBody(R).Lang := TBody(Obj).Lang;
    TBody(R).HeadingId := TBody(Obj).HeadingId;
    TBody(R).ParentId := TBody(Obj).ParentId;
    Exit(R);
  end;

  { --- автор, серия, жанр, обложка ---------------------------------- }
  if Obj is TAuthor then
  begin
    R := TAuthor.Create;
    TAuthor(R).FirstName := TAuthor(Obj).FirstName;
    TAuthor(R).MiddleName := TAuthor(Obj).MiddleName;
    TAuthor(R).LastName := TAuthor(Obj).LastName;
    TAuthor(R).Nickname := TAuthor(Obj).Nickname;
    SetTextList(TAuthor(R).HomePages, TAuthor(Obj).HomePages);
    SetTextList(TAuthor(R).Emails, TAuthor(Obj).Emails);
    TAuthor(R).Id := TAuthor(Obj).Id;
    Exit(R);
  end;

  if Obj is TSequence then
  begin
    R := TSequence.Create;
    TSequence(R).Name := TSequence(Obj).Name;
    TSequence(R).Number := TSequence(Obj).Number;
    TSequence(R).Lang := TSequence(Obj).Lang;
    SetObjList(TSequence(R).Sequences, TSequence(Obj).Sequences);
    Exit(R);
  end;

  if Obj is TGenre then
  begin
    R := TGenre.Create;
    TGenre(R).Value := TGenre(Obj).Value;
    TGenre(R).Match := TGenre(Obj).Match;
    Exit(R);
  end;

  if Obj is TCoverPage then
  begin
    R := TCoverPage.Create;
    SetObjList(TCoverPage(R).Images, TCoverPage(Obj).Images);
    Exit(R);
  end;

  { --- output (shareInstructionType) -------------------------------- }
  if Obj is TPartShareInstruction then
  begin
    R := TPartShareInstruction.Create;
    TPartShareInstruction(R).Href := TPartShareInstruction(Obj).Href;
    TPartShareInstruction(R).IncludeInstr :=
      TPartShareInstruction(Obj).IncludeInstr;
    TPartShareInstruction(R).XlinkType := TPartShareInstruction(Obj).XlinkType;
    Exit(R);
  end;

  if Obj is TOutputDocument then
  begin
    R := TOutputDocument.Create;
    TOutputDocument(R).Name := TOutputDocument(Obj).Name;
    TOutputDocument(R).CreateInstr := TOutputDocument(Obj).CreateInstr;
    TOutputDocument(R).HasCreate := TOutputDocument(Obj).HasCreate;
    TOutputDocument(R).Price := TOutputDocument(Obj).Price;
    TOutputDocument(R).HasPrice := TOutputDocument(Obj).HasPrice;
    SetObjList(TOutputDocument(R).Parts, TOutputDocument(Obj).Parts);
    Exit(R);
  end;

  if Obj is TShareInstruction then
  begin
    R := TShareInstruction.Create;
    TShareInstruction(R).Mode := TShareInstruction(Obj).Mode;
    TShareInstruction(R).IncludeAll := TShareInstruction(Obj).IncludeAll;
    TShareInstruction(R).Price := TShareInstruction(Obj).Price;
    TShareInstruction(R).HasPrice := TShareInstruction(Obj).HasPrice;
    TShareInstruction(R).Currency := TShareInstruction(Obj).Currency;
    SetObjList(TShareInstruction(R).Parts, TShareInstruction(Obj).Parts);
    SetObjList(TShareInstruction(R).OutputDocuments,
      TShareInstruction(Obj).OutputDocuments);
    Exit(R);
  end;

  { --- описание книги ----------------------------------------------- }
  if Obj is TTitleInfo then
  begin
    R := TTitleInfo.Create;
    SetObjList(TTitleInfo(R).Genres, TTitleInfo(Obj).Genres);
    SetObjList(TTitleInfo(R).Authors, TTitleInfo(Obj).Authors);
    if TTitleInfo(Obj).BookTitle <> nil then
      TTitleInfo(R).BookTitle := TTextField(CloneObject(TTitleInfo(Obj).BookTitle));
    if TTitleInfo(Obj).Annotation <> nil then
      TTitleInfo(R).Annotation :=
        TAnnotation(CloneObject(TTitleInfo(Obj).Annotation));
    if TTitleInfo(Obj).Keywords <> nil then
      TTitleInfo(R).Keywords := TTextField(CloneObject(TTitleInfo(Obj).Keywords));
    if TTitleInfo(Obj).Date <> nil then
      TTitleInfo(R).Date := TDateField(CloneObject(TTitleInfo(Obj).Date));
    if TTitleInfo(Obj).Coverpage <> nil then
      TTitleInfo(R).Coverpage :=
        TCoverPage(CloneObject(TTitleInfo(Obj).Coverpage));
    TTitleInfo(R).Lang := TTitleInfo(Obj).Lang;
    TTitleInfo(R).SrcLang := TTitleInfo(Obj).SrcLang;
    SetObjList(TTitleInfo(R).Translators, TTitleInfo(Obj).Translators);
    SetObjList(TTitleInfo(R).Sequences, TTitleInfo(Obj).Sequences);
    Exit(R);
  end;

  if Obj is TDocumentInfo then
  begin
    R := TDocumentInfo.Create;
    SetObjList(TDocumentInfo(R).Authors, TDocumentInfo(Obj).Authors);
    if TDocumentInfo(Obj).ProgramUsed <> nil then
      TDocumentInfo(R).ProgramUsed :=
        TTextField(CloneObject(TDocumentInfo(Obj).ProgramUsed));
    if TDocumentInfo(Obj).Date <> nil then
      TDocumentInfo(R).Date := TDateField(CloneObject(TDocumentInfo(Obj).Date));
    SetTextList(TDocumentInfo(R).SrcUrls, TDocumentInfo(Obj).SrcUrls);
    if TDocumentInfo(Obj).SrcOcr <> nil then
      TDocumentInfo(R).SrcOcr := TTextField(CloneObject(TDocumentInfo(Obj).SrcOcr));
    TDocumentInfo(R).Id := TDocumentInfo(Obj).Id;
    TDocumentInfo(R).Version := TDocumentInfo(Obj).Version;
    TDocumentInfo(R).HasVersion := TDocumentInfo(Obj).HasVersion;
    if TDocumentInfo(Obj).History <> nil then
      TDocumentInfo(R).History :=
        TAnnotation(CloneObject(TDocumentInfo(Obj).History));
    SetObjList(TDocumentInfo(R).Publishers, TDocumentInfo(Obj).Publishers);
    Exit(R);
  end;

  if Obj is TPublishInfo then
  begin
    R := TPublishInfo.Create;
    if TPublishInfo(Obj).BookName <> nil then
      TPublishInfo(R).BookName := TTextField(CloneObject(TPublishInfo(Obj).BookName));
    if TPublishInfo(Obj).Publisher <> nil then
      TPublishInfo(R).Publisher :=
        TTextField(CloneObject(TPublishInfo(Obj).Publisher));
    if TPublishInfo(Obj).City <> nil then
      TPublishInfo(R).City := TTextField(CloneObject(TPublishInfo(Obj).City));
    TPublishInfo(R).Year := TPublishInfo(Obj).Year;
    if TPublishInfo(Obj).Isbn <> nil then
      TPublishInfo(R).Isbn := TTextField(CloneObject(TPublishInfo(Obj).Isbn));
    SetObjList(TPublishInfo(R).Sequences, TPublishInfo(Obj).Sequences);
    Exit(R);
  end;

  if Obj is TDescription then
  begin
    R := TDescription.Create;
    if TDescription(Obj).TitleInfo <> nil then
      TDescription(R).TitleInfo :=
        TTitleInfo(CloneObject(TDescription(Obj).TitleInfo));
    if TDescription(Obj).SrcTitleInfo <> nil then
      TDescription(R).SrcTitleInfo :=
        TTitleInfo(CloneObject(TDescription(Obj).SrcTitleInfo));
    if TDescription(Obj).DocumentInfo <> nil then
      TDescription(R).DocumentInfo :=
        TDocumentInfo(CloneObject(TDescription(Obj).DocumentInfo));
    if TDescription(Obj).PublishInfo <> nil then
      TDescription(R).PublishInfo :=
        TPublishInfo(CloneObject(TDescription(Obj).PublishInfo));
    SetObjList(TDescription(R).CustomInfos, TDescription(Obj).CustomInfos);
    SetObjList(TDescription(R).Outputs, TDescription(Obj).Outputs);
    Exit(R);
  end;

  if Obj is TFictionBook then
  begin
    R := TFictionBook.Create;
    SetObjList(TFictionBook(R).Stylesheets, TFictionBook(Obj).Stylesheets);
    if TFictionBook(Obj).Description <> nil then
      TFictionBook(R).Description :=
        TDescription(CloneObject(TFictionBook(Obj).Description));
    SetObjList(TFictionBook(R).Bodies, TFictionBook(Obj).Bodies);
    SetObjList(TFictionBook(R).Binaries, TFictionBook(Obj).Binaries);
    Exit(R);
  end;
end;

procedure CopyExtras(Src, Dst: TFb2Object);
begin
  if Src.ExtraAttrs <> nil then
  begin
    FreeAndNil(Dst.ExtraAttrs);
    Dst.ExtraAttrs := CloneTextList(Src.ExtraAttrs);
  end;
  if Src.ExtraChildren <> nil then
  begin
    FreeAndNil(Dst.ExtraChildren);
    Dst.ExtraChildren := CloneTextList(Src.ExtraChildren);
  end;
end;

function CloneObject(Obj: TFb2Object): TFb2Object;
begin
  Result := CloneObjectBare(Obj);
  if (Result <> nil) and (Obj <> nil) then
    CopyExtras(Obj, Result);
end;

end.