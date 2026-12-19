unit fb2_writer;
{ Сериализация структур FB2 (FictionBook 2.0) в XML — перевод fb2_writer.py.

  Класс TFb2Writer принимает TFictionBook (см. fb2_structures) и собирает
  XML-документ FictionBook 2.0 через DOM из fcl-xml (units DOM, XMLWrite).

  Пример:
      var W: TFb2Writer; Book: TFictionBook;
      begin
        W := TFb2Writer.Create;
        try
          W.Write(Book, 'out.fb2');
        finally
          W.Free;
        end;
      end;

  Особенности перевода с Python:
      * элементы создаются через CreateElementNS — они попадают в
        пространство имён FB2, а xlink:href — в пространство имён xlink
        (объявление xmlns:xlink ставится один раз на корне);
      * mixed-контент (текст + разметка) собирается методом AppendStyle:
        текстовые узлы добавляются как TDOMText в порядке следования, что
        сохраняет структуру «текст — элемент — текст»;
      * как и в Python-версии, если в секции есть И контент, И подсекции,
        контент оборачивается в анонимную вложенную <section> (требование
        XSD: choice(section+ | контент)).

  ВАЖНО: Pascal-версия сериализует ВСЁ смоделированное подмножество FB2
  (lossless round-trip): description (title-info/src-title-info/document-info,
  publish-info, custom-info, output), keywords, translators, src-lang,
  history, publishers, src-url, src-ocr, home-page/email автора, языки и id
  блоков, таблицы (tr/td атрибуты), стихи, сноски и т. д. Python-версия
  (fb2_writer.py) пока пишет только базовые поля — см. CHANGELOG. }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, DOM, XMLWrite, XMLRead,
  fb2_structures;

const
  { Служебное пространство имён для объявления xmlns:xlink на корне. }
  NS_XMLNS = 'http://www.w3.org/2000/xmlns/';

type
  { Сериализатор структур FB2 в XML. }
  TFb2Writer = class
  private
    FDoc: TXMLDocument;
    FRoot: TDOMElement;

    { --- Помощники ---------------------------------------------------- }
    function NewElement(const AName: UnicodeString): TDOMElement;
    function AddElement(AParent: TDOMElement;
      const AName: UnicodeString): TDOMElement;
    procedure AddText(AParent: TDOMElement; const AText: UnicodeString);
    procedure AddAttr(AElement: TDOMElement; const AName,
      AValue: UnicodeString);
    procedure AddXlink(AElement: TDOMElement; const AValue: UnicodeString);
    procedure AddXlinkType(AElement: TDOMElement; const AValue: UnicodeString);
    procedure AddXmlLang(AElement: TDOMElement; const AValue: UnicodeString);
    procedure FillParagraphAttrs(Elem: TDOMElement; P: TParagraph);
    procedure AppendExtras(Elem: TDOMElement; Obj: TFb2Object);
    procedure AppendRawFragment(Elem: TDOMElement; const AXml: UnicodeString);
    function ParseRawElement(const AXml: UnicodeString): TDOMElement;
    function DocumentToBytes(Doc: TXMLDocument): TBytes;
    function DocumentToString(Doc: TXMLDocument): UnicodeString;

    { --- Метаданные --------------------------------------------------- }
    function BuildStylesheet(Sheet: TStylesheet): TDOMElement;
    function BuildDescription(Desc: TDescription): TDOMElement;
    function BuildTitleInfo(TI: TTitleInfo;
      const AName: UnicodeString): TDOMElement;
    function BuildAuthor(Author: TAuthor;
      const ATag: UnicodeString = 'author'): TDOMElement;
    function BuildDocumentInfo(DI: TDocumentInfo): TDOMElement;
    function BuildPublishInfo(PI: TPublishInfo): TDOMElement;
    function BuildCustomInfo(CI: TCustomInfo): TDOMElement;
    function BuildPartShareInstruction(Part: TPartShareInstruction): TDOMElement;
    function BuildOutputDocument(Doc: TOutputDocument): TDOMElement;
    function BuildOutput(Outp: TShareInstruction): TDOMElement;
    function BuildGenre(Genre: TGenre): TDOMElement;
    function BuildSequence(Seq: TSequence): TDOMElement;
    function BuildTextField(const ATag: UnicodeString;
      Field: TTextField): TDOMElement;
    function BuildDateField(const ATag: UnicodeString;
      D: TDateField): TDOMElement;
    function BuildCoverPage(Page: TCoverPage): TDOMElement;
    function BuildAnnotation(A: TAnnotation;
      const ATag: UnicodeString = 'annotation'): TDOMElement;

    { --- Содержимое --------------------------------------------------- }
    function BuildBody(Body: TBody): TDOMElement;
    function BuildSection(Section: TSection): TDOMElement;
    function BuildBlock(Block: TFb2Object): TDOMElement;
    function BuildParagraph(P: TParagraph): TDOMElement;
    function BuildSubtitle(S: TSubtitle): TDOMElement;
    function BuildTitle(T: TTitle): TDOMElement;
    function BuildImage(I: TImage): TDOMElement;
    function BuildCite(C: TCite): TDOMElement;
    function BuildTable(T: TTable): TDOMElement;
    function BuildPoem(P: TPoem): TDOMElement;
    function BuildStanza(S: TStanza): TDOMElement;
    function BuildEpigraph(E: TEpigraph): TDOMElement;
    function BuildTextAuthor(P: TParagraph): TDOMElement;
    function BuildBinary(B: TBinary): TDOMElement;

    { --- Разметка ----------------------------------------------------- }
    procedure AppendStyle(AParent: TDOMElement; Nodes: TFb2ObjectList);
    function BuildStyleNode(Node: TStyleNode): TDOMElement;
  public
    constructor Create;
    destructor Destroy; override;

    { Собрать XML-документ из структуры (владелец — вызывающий). }
    function BuildDocument(Book: TFictionBook): TXMLDocument;
    { Сериализовать книгу в строку XML (с декларацией). }
    function ToXML(Book: TFictionBook): UnicodeString;
    { Записать книгу в файл (UTF-8); возвращает путь. }
    function Write(Book: TFictionBook;
      const AFileName: UnicodeString): UnicodeString;
  end;

implementation

{ ===================== Помощники ===================== }

{ Версия документа в виде "1.0" (аналог str(version) в Python). }
function FloatText(V: Double): UnicodeString;
var
  S: string;
  I: Integer;
begin
  S := FloatToStrF(V, ffGeneral, 15, 0);
  Result := '';
  for I := 1 to Length(S) do
  begin
    if S[I] = ',' then
      Result := Result + '.'
    else
      Result := Result + WideChar(Ord(S[I]));
  end;
end;

function VersionToText(V: Double): UnicodeString;
begin
  Result := FloatText(V);
  if (Pos('.', Result) = 0) and (Pos('E', Result) = 0) and
     (Pos('e', Result) = 0) then
    Result := Result + '.0';
end;

function DocGenText(V: TDocGenerationInstruction): UnicodeString;
begin
  case V of
    dgiRequire: Result := 'require';
    dgiDeny: Result := 'deny';
  else
    Result := 'allow';
  end;
end;

function ShareModeText(V: TShareMode): UnicodeString;
begin
  if V = smPaid then
    Result := 'paid'
  else
    Result := 'free';
end;

function AlignText(V: TAlign): UnicodeString;
begin
  case V of
    alLeft: Result := 'left';
    alRight: Result := 'right';
    alCenter: Result := 'center';
  else
    Result := '';
  end;
end;

function VAlignText(V: TVAlign): UnicodeString;
begin
  case V of
    vaTop: Result := 'top';
    vaMiddle: Result := 'middle';
    vaBottom: Result := 'bottom';
  else
    Result := '';
  end;
end;

function TFb2Writer.NewElement(const AName: UnicodeString): TDOMElement;
begin
  Result := FDoc.CreateElementNS(NS_FB, AName);
end;

function TFb2Writer.AddElement(AParent: TDOMElement;
  const AName: UnicodeString): TDOMElement;
begin
  Result := NewElement(AName);
  AParent.AppendChild(Result);
end;

procedure TFb2Writer.AddText(AParent: TDOMElement; const AText: UnicodeString);
begin
  if AText = '' then
    Exit;
  AParent.AppendChild(FDoc.CreateTextNode(AText));
end;

procedure TFb2Writer.AddAttr(AElement: TDOMElement; const AName,
  AValue: UnicodeString);
begin
  if AValue = '' then
    Exit;
  AElement.SetAttribute(AName, AValue);
end;

procedure TFb2Writer.AddXlink(AElement: TDOMElement; const AValue: UnicodeString);
begin
  if AValue = '' then
    Exit;
  AElement.SetAttributeNS(NS_XLINK, 'xlink:href', AValue);
end;

procedure TFb2Writer.AddXmlLang(AElement: TDOMElement;
  const AValue: UnicodeString);
begin
  if AValue = '' then
    Exit;
  AElement.SetAttributeNS(NS_XML, 'xml:lang', AValue);
end;

procedure TFb2Writer.AddXlinkType(AElement: TDOMElement;
  const AValue: UnicodeString);
begin
  if AValue = '' then
    Exit;
  AElement.SetAttributeNS(NS_XLINK, 'xlink:type', AValue);
end;

{ Атрибуты pType (p, subtitle, v, text-author, p в title): id?, style?,
  xml:lang?. }
procedure TFb2Writer.FillParagraphAttrs(Elem: TDOMElement; P: TParagraph);
begin
  AddAttr(Elem, 'id', P.Id);
  AddAttr(Elem, 'style', P.Style);
  AddXmlLang(Elem, P.Lang);
  AppendExtras(Elem, P);
end;

{ ===================== Passthrough неизвестного XML (M4) ===================== }

procedure TFb2Writer.AppendRawFragment(Elem: TDOMElement; const AXml: UnicodeString);
var
  Doc: TXMLDocument;
  Stream: TMemoryStream;
  Raw: RawByteString;
  Wrapped: UnicodeString;
  Child, Copy: TDOMNode;
begin
  if (Elem = nil) or (AXml = '') then
    Exit;
  Wrapped := '<fb2raw xmlns="' + NS_FB + '" xmlns:xlink="' + NS_XLINK + '">' +
    AXml + '</fb2raw>';
  Raw := UTF8Encode(Wrapped);
  Stream := TMemoryStream.Create;
  Doc := nil;
  try
    try
      if Raw <> '' then
        Stream.WriteBuffer(Raw[1], Length(Raw));
      Stream.Position := 0;
      ReadXMLFile(Doc, Stream);
      if (Doc <> nil) and (Doc.DocumentElement <> nil) then
      begin
        Child := Doc.DocumentElement.FirstChild;
        while Child <> nil do
        begin
          Copy := Child.CloneNode(True, FDoc);
          if Copy <> nil then
            Elem.AppendChild(Copy);
          Child := Child.NextSibling;
        end;
      end;
    except
      { Некорректный passthrough-фрагмент не должен срывать сохранение книги. }
    end;
  finally
    Doc.Free;
    Stream.Free;
  end;
end;

function TFb2Writer.ParseRawElement(const AXml: UnicodeString): TDOMElement;
var
  Doc: TXMLDocument;
  Stream: TMemoryStream;
  Raw: RawByteString;
  Wrapped: UnicodeString;
  Child: TDOMNode;
begin
  Result := nil;
  if AXml = '' then
    Exit;
  Wrapped := '<fb2raw xmlns="' + NS_FB + '" xmlns:xlink="' + NS_XLINK + '">' +
    AXml + '</fb2raw>';
  Raw := UTF8Encode(Wrapped);
  Stream := TMemoryStream.Create;
  Doc := nil;
  try
    try
      if Raw <> '' then
        Stream.WriteBuffer(Raw[1], Length(Raw));
      Stream.Position := 0;
      ReadXMLFile(Doc, Stream);
      if (Doc <> nil) and (Doc.DocumentElement <> nil) then
      begin
        Child := Doc.DocumentElement.FirstChild;
        while Child <> nil do
        begin
          if Child.NodeType = ELEMENT_NODE then
          begin
            Child := Child.CloneNode(True, FDoc);
            Result := TDOMElement(Child);
            Break;
          end;
          Child := Child.NextSibling;
        end;
      end;
    except
      Result := nil;
    end;
  finally
    Doc.Free;
    Stream.Free;
  end;
end;

procedure TFb2Writer.AppendExtras(Elem: TDOMElement; Obj: TFb2Object);
var
  I: Integer;
  Name, Value: UnicodeString;
begin
  if (Elem = nil) or (Obj = nil) then
    Exit;
  if Obj.ExtraAttrs <> nil then
    for I := 0 to Obj.ExtraAttrs.Count - 1 do
    begin
      Name := Obj.ExtraAttrName(I);
      Value := Obj.ExtraAttrValue(I);
      if Name = '' then
        Continue;
      try
        Elem.SetAttribute(Name, Value);
      except
        { Неподдерживаемое имя атрибута — пропускаем. }
      end;
    end;
  if Obj.ExtraChildren <> nil then
    for I := 0 to Obj.ExtraChildren.Count - 1 do
      AppendRawFragment(Elem, Obj.ExtraChildren[I]);
end;

{ textFieldType: текст + необязательный xml:lang. }
function TFb2Writer.BuildTextField(const ATag: UnicodeString;
  Field: TTextField): TDOMElement;
begin
  Result := NewElement(ATag);
  if Field <> nil then
  begin
    AddText(Result, Field.Value);
    AddXmlLang(Result, Field.Lang);
    AppendExtras(Result, Field);
  end;
end;

{ dateType: текст + value? + xml:lang?. }
function TFb2Writer.BuildDateField(const ATag: UnicodeString;
  D: TDateField): TDOMElement;
begin
  Result := NewElement(ATag);
  if D <> nil then
  begin
    AddText(Result, D.Value);
    AddAttr(Result, 'value', D.DateValue);
    AddXmlLang(Result, D.Lang);
  end;
end;

{ ===================== Метаданные ===================== }

function TFb2Writer.BuildStylesheet(Sheet: TStylesheet): TDOMElement;
begin
  Result := NewElement('stylesheet');
  AddAttr(Result, 'type', Sheet.SheetType);
  AddText(Result, Sheet.Value);
end;

function TFb2Writer.BuildDescription(Desc: TDescription): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('description');
  if Desc.TitleInfo <> nil then
    Result.AppendChild(BuildTitleInfo(Desc.TitleInfo, 'title-info'));
  if Desc.SrcTitleInfo <> nil then
    Result.AppendChild(BuildTitleInfo(Desc.SrcTitleInfo, 'src-title-info'));
  if Desc.DocumentInfo <> nil then
    Result.AppendChild(BuildDocumentInfo(Desc.DocumentInfo));
  if Desc.PublishInfo <> nil then
    Result.AppendChild(BuildPublishInfo(Desc.PublishInfo));
  for I := 0 to Desc.CustomInfos.Count - 1 do
    Result.AppendChild(BuildCustomInfo(TCustomInfo(Desc.CustomInfos[I])));
  for I := 0 to Desc.Outputs.Count - 1 do
    Result.AppendChild(BuildOutput(TShareInstruction(Desc.Outputs[I])));
end;

function TFb2Writer.BuildTitleInfo(TI: TTitleInfo;
  const AName: UnicodeString): TDOMElement;
var
  I: Integer;
  Elem: TDOMElement;
begin
  Result := NewElement(AName);

  for I := 0 to TI.Genres.Count - 1 do
    Result.AppendChild(BuildGenre(TGenre(TI.Genres[I])));

  for I := 0 to TI.Authors.Count - 1 do
    Result.AppendChild(BuildAuthor(TAuthor(TI.Authors[I])));

  Result.AppendChild(BuildTextField('book-title', TI.BookTitle));

  if TI.Annotation <> nil then
    Result.AppendChild(BuildAnnotation(TI.Annotation));

  if TI.Keywords <> nil then
    Result.AppendChild(BuildTextField('keywords', TI.Keywords));

  if TI.Date <> nil then
    Result.AppendChild(BuildDateField('date', TI.Date));

  if TI.Coverpage <> nil then
    Result.AppendChild(BuildCoverPage(TI.Coverpage));

  Elem := AddElement(Result, 'lang');
  AddText(Elem, TI.Lang);

  if TI.SrcLang <> '' then
  begin
    Elem := AddElement(Result, 'src-lang');
    AddText(Elem, TI.SrcLang);
  end;

  for I := 0 to TI.Translators.Count - 1 do
    Result.AppendChild(BuildAuthor(TAuthor(TI.Translators[I]), 'translator'));

  for I := 0 to TI.Sequences.Count - 1 do
    Result.AppendChild(BuildSequence(TSequence(TI.Sequences[I])));
end;

function TFb2Writer.BuildAuthor(Author: TAuthor;
  const ATag: UnicodeString): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement(ATag);

  if Author.FirstName <> '' then
    AddText(AddElement(Result, 'first-name'), Author.FirstName);
  if Author.MiddleName <> '' then
    AddText(AddElement(Result, 'middle-name'), Author.MiddleName);
  if Author.LastName <> '' then
    AddText(AddElement(Result, 'last-name'), Author.LastName);
  if Author.Nickname <> '' then
    AddText(AddElement(Result, 'nickname'), Author.Nickname);

  for I := 0 to Author.HomePages.Count - 1 do
    AddText(AddElement(Result, 'home-page'), Author.HomePages[I]);
  for I := 0 to Author.Emails.Count - 1 do
    AddText(AddElement(Result, 'email'), Author.Emails[I]);

  { XSD authorType: id — дочерний элемент (не атрибут). }
  if Author.Id <> '' then
    AddText(AddElement(Result, 'id'), Author.Id);
end;

function TFb2Writer.BuildDocumentInfo(DI: TDocumentInfo): TDOMElement;
var
  I: Integer;
  Elem: TDOMElement;
begin
  Result := NewElement('document-info');

  for I := 0 to DI.Authors.Count - 1 do
    Result.AppendChild(BuildAuthor(TAuthor(DI.Authors[I])));

  if DI.ProgramUsed <> nil then
    Result.AppendChild(BuildTextField('program-used', DI.ProgramUsed));

  if DI.Date <> nil then
    Result.AppendChild(BuildDateField('date', DI.Date));

  for I := 0 to DI.SrcUrls.Count - 1 do
    AddText(AddElement(Result, 'src-url'), DI.SrcUrls[I]);

  if DI.SrcOcr <> nil then
    Result.AppendChild(BuildTextField('src-ocr', DI.SrcOcr));

  if DI.Id <> '' then
    AddText(AddElement(Result, 'id'), DI.Id);

  Elem := AddElement(Result, 'version');
  if DI.HasVersion then
    AddText(Elem, VersionToText(DI.Version))
  else
    AddText(Elem, '1.0');

  if DI.History <> nil then
    Result.AppendChild(BuildAnnotation(DI.History, 'history'));

  for I := 0 to DI.Publishers.Count - 1 do
    Result.AppendChild(BuildAuthor(TAuthor(DI.Publishers[I]), 'publisher'));
end;

function TFb2Writer.BuildPublishInfo(PI: TPublishInfo): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('publish-info');
  if PI.BookName <> nil then
    Result.AppendChild(BuildTextField('book-name', PI.BookName));
  if PI.Publisher <> nil then
    Result.AppendChild(BuildTextField('publisher', PI.Publisher));
  if PI.City <> nil then
    Result.AppendChild(BuildTextField('city', PI.City));
  if PI.Year <> '' then
    AddText(AddElement(Result, 'year'), PI.Year);
  if PI.Isbn <> nil then
    Result.AppendChild(BuildTextField('isbn', PI.Isbn));
  for I := 0 to PI.Sequences.Count - 1 do
    Result.AppendChild(BuildSequence(TSequence(PI.Sequences[I])));
end;

function TFb2Writer.BuildCustomInfo(CI: TCustomInfo): TDOMElement;
begin
  Result := NewElement('custom-info');
  AddAttr(Result, 'info-type', CI.InfoType);
  AddXmlLang(Result, CI.Lang);
  AddText(Result, CI.Value);
end;



function TFb2Writer.BuildPartShareInstruction(
  Part: TPartShareInstruction): TDOMElement;
begin
  Result := NewElement('part');
  AddXlink(Result, Part.Href);
  AddXlinkType(Result, Part.XlinkType);
  AddAttr(Result, 'include', DocGenText(Part.IncludeInstr));
end;

function TFb2Writer.BuildOutputDocument(Doc: TOutputDocument): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('output-document-class');
  AddAttr(Result, 'name', Doc.Name);
  if Doc.HasCreate then
    AddAttr(Result, 'create', DocGenText(Doc.CreateInstr));
  if Doc.HasPrice then
    AddAttr(Result, 'price', FloatText(Doc.Price));
  for I := 0 to Doc.Parts.Count - 1 do
    Result.AppendChild(
      BuildPartShareInstruction(TPartShareInstruction(Doc.Parts[I])));
end;

{ <output>: shareInstructionType. Дочерние элементы хранятся в двух списках
  (Parts и OutputDocuments); при записи идут канонически — сначала part*,
  затем output-document-class* (XSD допускает любой порядок в choice). }
function TFb2Writer.BuildOutput(Outp: TShareInstruction): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('output');
  AddAttr(Result, 'mode', ShareModeText(Outp.Mode));
  AddAttr(Result, 'include-all', DocGenText(Outp.IncludeAll));
  if Outp.HasPrice then
    AddAttr(Result, 'price', FloatText(Outp.Price));
  AddAttr(Result, 'currency', Outp.Currency);
  for I := 0 to Outp.Parts.Count - 1 do
    Result.AppendChild(
      BuildPartShareInstruction(TPartShareInstruction(Outp.Parts[I])));
  for I := 0 to Outp.OutputDocuments.Count - 1 do
    Result.AppendChild(
      BuildOutputDocument(TOutputDocument(Outp.OutputDocuments[I])));
end;

function TFb2Writer.BuildGenre(Genre: TGenre): TDOMElement;
begin
  Result := NewElement('genre');
  AddText(Result, Genre.Value);
  if Genre.Match <> 100 then
    AddAttr(Result, 'match', UIntToStr(Genre.Match));
end;

function TFb2Writer.BuildSequence(Seq: TSequence): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('sequence');
  AddAttr(Result, 'name', Seq.Name);
  if Seq.Number <> NO_VALUE then
    AddAttr(Result, 'number', UIntToStr(Seq.Number));
  AddXmlLang(Result, Seq.Lang);
  for I := 0 to Seq.Sequences.Count - 1 do
    Result.AppendChild(BuildSequence(TSequence(Seq.Sequences[I])));
end;

function TFb2Writer.BuildCoverPage(Page: TCoverPage): TDOMElement;
var
  I: Integer;
  Img: TInlineImage;
  Elem: TDOMElement;
begin
  Result := NewElement('coverpage');
  for I := 0 to Page.Images.Count - 1 do
  begin
    Img := TInlineImage(Page.Images[I]);
    Elem := AddElement(Result, 'image');
    AddXlink(Elem, Img.Href);
    AddXlinkType(Elem, Img.XlinkType);
    AddAttr(Elem, 'alt', Img.Alt);
  end;
end;

function TFb2Writer.BuildAnnotation(A: TAnnotation;
  const ATag: UnicodeString): TDOMElement;
var
  I: Integer;
  Block: TDOMElement;
begin
  Result := NewElement(ATag);
  AddAttr(Result, 'id', A.Id);
  AddXmlLang(Result, A.Lang);
  for I := 0 to A.Items.Count - 1 do
  begin
    Block := BuildBlock(A.Items[I]);
    if Block <> nil then
      Result.AppendChild(Block);
  end;
end;

{ ===================== Содержимое книги ===================== }

function TFb2Writer.BuildBody(Body: TBody): TDOMElement;
var
  I: Integer;
begin
  Result := NewElement('body');
  AddAttr(Result, 'name', Body.Name);
  AddXmlLang(Result, Body.Lang);

  { XSD bodyType: image?, title?, epigraph*, section+ — картинка идёт ПЕРВОЙ. }
  if Body.Image <> nil then
    Result.AppendChild(BuildImage(Body.Image));

  if Body.Title <> nil then
    Result.AppendChild(BuildTitle(Body.Title));

  for I := 0 to Body.Epigraphs.Count - 1 do
    Result.AppendChild(BuildEpigraph(TEpigraph(Body.Epigraphs[I])));

  for I := 0 to Body.Sections.Count - 1 do
    Result.AppendChild(BuildSection(TSection(Body.Sections[I])));
  AppendExtras(Result, Body);
end;

function TFb2Writer.BuildSection(Section: TSection): TDOMElement;
var
  I: Integer;
  Block: TDOMElement;
  Wrapper: TDOMElement;
  HasContent, HasSections: Boolean;
begin
  Result := NewElement('section');
  AddAttr(Result, 'id', Section.Id);
  AddXmlLang(Result, Section.Lang);

  if Section.Title <> nil then
    Result.AppendChild(BuildTitle(Section.Title));

  for I := 0 to Section.Epigraphs.Count - 1 do
    Result.AppendChild(BuildEpigraph(TEpigraph(Section.Epigraphs[I])));

  { XSD sectionType: title?, epigraph*, image?, annotation?, далее контент. }
  if Section.Image <> nil then
    Result.AppendChild(BuildImage(Section.Image));

  if Section.Annotation <> nil then
    Result.AppendChild(BuildAnnotation(Section.Annotation));

  HasContent := Section.Content.Count > 0;
  HasSections := Section.Sections.Count > 0;

  { XSD: секция содержит ЛИБО подсекции, ЛИБО контент. Если есть и то и
    другое — контент оборачивается в анонимную вложенную секцию. }
  if HasContent and HasSections then
  begin
    Wrapper := AddElement(Result, 'section');
    for I := 0 to Section.Content.Count - 1 do
    begin
      Block := BuildBlock(Section.Content[I]);
      if Block <> nil then
        Wrapper.AppendChild(Block);
    end;
    for I := 0 to Section.Sections.Count - 1 do
      Result.AppendChild(BuildSection(TSection(Section.Sections[I])));
  end
  else
  begin
    for I := 0 to Section.Content.Count - 1 do
    begin
      Block := BuildBlock(Section.Content[I]);
      if Block <> nil then
        Result.AppendChild(Block);
    end;
    for I := 0 to Section.Sections.Count - 1 do
      Result.AppendChild(BuildSection(TSection(Section.Sections[I])));
  end;
  AppendExtras(Result, Section);
end;

function TFb2Writer.BuildBlock(Block: TFb2Object): TDOMElement;
begin
  Result := nil;
  if Block is TParagraph then
    Result := BuildParagraph(TParagraph(Block))
  else if Block is TSubtitle then
    Result := BuildSubtitle(TSubtitle(Block))
  else if Block is TEmptyLine then
  begin
    Result := NewElement('empty-line');
    AppendExtras(Result, Block);
  end
  else if Block is TImage then
    Result := BuildImage(TImage(Block))
  else if Block is TCite then
    Result := BuildCite(TCite(Block))
  else if Block is TTable then
    Result := BuildTable(TTable(Block))
  else if Block is TPoem then
    Result := BuildPoem(TPoem(Block))
  else if Block is TEpigraph then
    Result := BuildEpigraph(TEpigraph(Block))
  else if Block is TUnknownBlock then
    Result := ParseRawElement(TUnknownBlock(Block).RawXml);
end;

function TFb2Writer.BuildParagraph(P: TParagraph): TDOMElement;
begin
  Result := NewElement('p');
  { id?, style? (style="pre" помечает блок кода — см. STYLE_PRE), xml:lang? }
  FillParagraphAttrs(Result, P);
  AppendStyle(Result, P.Content);
end;

function TFb2Writer.BuildSubtitle(S: TSubtitle): TDOMElement;
begin
  Result := NewElement('subtitle');
  AddAttr(Result, 'id', S.Id);
  AddAttr(Result, 'style', S.Style);
  AddXmlLang(Result, S.Lang);
  AppendExtras(Result, S);
  AppendStyle(Result, S.Content);
end;

function TFb2Writer.BuildTitle(T: TTitle): TDOMElement;
var
  I: Integer;
  Elem: TDOMElement;
  Item: TFb2Object;
begin
  Result := NewElement('title');
  AddXmlLang(Result, T.Lang);
  for I := 0 to T.Items.Count - 1 do
  begin
    Item := T.Items[I];
    if Item is TParagraph then
    begin
      Elem := AddElement(Result, 'p');
      FillParagraphAttrs(Elem, TParagraph(Item));
      AppendStyle(Elem, TParagraph(Item).Content);
    end
    else if Item is TEmptyLine then
      AddElement(Result, 'empty-line');
  end;
  AppendExtras(Result, T);
end;

function TFb2Writer.BuildImage(I: TImage): TDOMElement;
begin
  Result := NewElement('image');
  AddXlink(Result, I.Href);
  AddXlinkType(Result, I.XlinkType);
  AddAttr(Result, 'alt', I.Alt);
  AddAttr(Result, 'title', I.Title);
  AddAttr(Result, 'id', I.Id);
  AppendExtras(Result, I);
end;

function TFb2Writer.BuildCite(C: TCite): TDOMElement;
var
  I: Integer;
  Block: TDOMElement;
begin
  Result := NewElement('cite');
  AddAttr(Result, 'id', C.Id);
  AddXmlLang(Result, C.Lang);
  for I := 0 to C.Items.Count - 1 do
  begin
    Block := BuildBlock(C.Items[I]);
    if Block <> nil then
      Result.AppendChild(Block);
  end;
  for I := 0 to C.TextAuthor.Count - 1 do
    Result.AppendChild(BuildTextAuthor(TParagraph(C.TextAuthor[I])));
  AppendExtras(Result, C);
end;

function TFb2Writer.BuildTable(T: TTable): TDOMElement;
var
  R, C: Integer;
  Row: TTableRow;
  Cell: TTableCell;
  Tr, Td: TDOMElement;
begin
  Result := NewElement('table');
  AddAttr(Result, 'style', T.Style);
  AddAttr(Result, 'id', T.Id);

  for R := 0 to T.Rows.Count - 1 do
  begin
    Row := TTableRow(T.Rows[R]);
    Tr := AddElement(Result, 'tr');
    if Row.Align <> alNone then
      AddAttr(Tr, 'align', AlignText(Row.Align));
    AppendExtras(Tr, Row);
    for C := 0 to Row.Cells.Count - 1 do
    begin
      Cell := TTableCell(Row.Cells[C]);
      if Cell.IsHeader then
        Td := AddElement(Tr, 'th')
      else
        Td := AddElement(Tr, 'td');
      if Cell.Colspan <> NO_VALUE then
        AddAttr(Td, 'colspan', UIntToStr(Cell.Colspan));
      if Cell.Rowspan <> NO_VALUE then
        AddAttr(Td, 'rowspan', UIntToStr(Cell.Rowspan));
      if Cell.Align <> alNone then
        AddAttr(Td, 'align', AlignText(Cell.Align));
      if Cell.VAlign <> vaNone then
        AddAttr(Td, 'valign', VAlignText(Cell.VAlign));
      AddAttr(Td, 'style', Cell.Style);
      AddAttr(Td, 'id', Cell.Id);
      AddXmlLang(Td, Cell.Lang);
      AppendExtras(Td, Cell);
      AppendStyle(Td, Cell.Children);
    end;
  end;
  AppendExtras(Result, T);
end;

function TFb2Writer.BuildPoem(P: TPoem): TDOMElement;
var
  I: Integer;
  Item: TFb2Object;
begin
  Result := NewElement('poem');
  AddAttr(Result, 'id', P.Id);
  AddXmlLang(Result, P.Lang);

  if P.Title <> nil then
    Result.AppendChild(BuildTitle(P.Title));

  for I := 0 to P.Epigraphs.Count - 1 do
    Result.AppendChild(BuildEpigraph(TEpigraph(P.Epigraphs[I])));

  for I := 0 to P.Items.Count - 1 do
  begin
    Item := P.Items[I];
    if Item is TSubtitle then
      Result.AppendChild(BuildSubtitle(TSubtitle(Item)))
    else if Item is TStanza then
      Result.AppendChild(BuildStanza(TStanza(Item)));
  end;

  for I := 0 to P.TextAuthor.Count - 1 do
    Result.AppendChild(BuildTextAuthor(TParagraph(P.TextAuthor[I])));

  if P.Date <> nil then
    Result.AppendChild(BuildDateField('date', P.Date));
  AppendExtras(Result, P);
end;

function TFb2Writer.BuildStanza(S: TStanza): TDOMElement;
var
  I: Integer;
  V: TDOMElement;
begin
  Result := NewElement('stanza');
  AddXmlLang(Result, S.Lang);

  if S.Title <> nil then
    Result.AppendChild(BuildTitle(S.Title));
  if S.Subtitle <> nil then
    Result.AppendChild(BuildSubtitle(S.Subtitle));

  for I := 0 to S.Verses.Count - 1 do
  begin
    V := AddElement(Result, 'v');
    FillParagraphAttrs(V, TParagraph(S.Verses[I]));
    AppendStyle(V, TParagraph(S.Verses[I]).Content);
  end;
  AppendExtras(Result, S);
end;

function TFb2Writer.BuildEpigraph(E: TEpigraph): TDOMElement;
var
  I: Integer;
  Block: TDOMElement;
begin
  Result := NewElement('epigraph');
  AddAttr(Result, 'id', E.Id);
  for I := 0 to E.Items.Count - 1 do
  begin
    Block := BuildBlock(E.Items[I]);
    if Block <> nil then
      Result.AppendChild(Block);
  end;
  for I := 0 to E.TextAuthor.Count - 1 do
    Result.AppendChild(BuildTextAuthor(TParagraph(E.TextAuthor[I])));
  AppendExtras(Result, E);
end;

function TFb2Writer.BuildTextAuthor(P: TParagraph): TDOMElement;
begin
  Result := NewElement('text-author');
  FillParagraphAttrs(Result, P);
  AppendStyle(Result, P.Content);
end;

function TFb2Writer.BuildBinary(B: TBinary): TDOMElement;
begin
  Result := NewElement('binary');
  AddAttr(Result, 'content-type', B.ContentType);
  AddAttr(Result, 'id', B.Id);
  AddText(Result, B.Data);
  AppendExtras(Result, B);
end;

{ ===================== Разметка (mixed-контент) ===================== }

procedure TFb2Writer.AppendStyle(AParent: TDOMElement; Nodes: TFb2ObjectList);
var
  I: Integer;
  Node: TStyleNode;
  Child: TDOMElement;
begin
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    Node := TStyleNode(Nodes[I]);
    if Node.Tag = TEXT_NODE_NAME then
    begin
      AddText(AParent, Node.Text);
      Continue;
    end;
    Child := BuildStyleNode(Node);
    if Child <> nil then
      AParent.AppendChild(Child);
  end;
end;

function TFb2Writer.BuildStyleNode(Node: TStyleNode): TDOMElement;
begin
  Result := nil;

  if Node.Tag = 'image' then
  begin
    Result := NewElement('image');
    AddXlink(Result, Node.ImageHref);
    AddXlinkType(Result, Node.XlinkType);
    AddAttr(Result, 'alt', Node.ImageAlt);
    AppendExtras(Result, Node);
    Exit;
  end;

  if Node.Tag = 'a' then
  begin
    Result := NewElement('a');
    AddXlink(Result, Node.Href);
    AddXlinkType(Result, Node.XlinkType);
    AddAttr(Result, 'type', Node.LinkType);
    AddXmlLang(Result, Node.Lang);
    AppendExtras(Result, Node);
    AppendStyle(Result, Node.Children);
    Exit;
  end;

  if (Node.Tag = 'strong') or (Node.Tag = 'emphasis') or (Node.Tag = 'style') or
     (Node.Tag = 'strikethrough') or (Node.Tag = 'sub') or
     (Node.Tag = 'sup') or (Node.Tag = 'code') then
  begin
    Result := NewElement(Node.Tag);
    if Node.Tag = 'style' then
      AddAttr(Result, 'name', Node.StyleName);
    AddXmlLang(Result, Node.Lang);
    AppendExtras(Result, Node);
    AppendStyle(Result, Node.Children);
    Exit;
  end;

  { Неизвестный inline-элемент: passthrough тега, атрибутов и содержимого. }
  if (Node.Tag <> '') and (Node.Tag <> TEXT_NODE_NAME) then
  begin
    Result := NewElement(Node.Tag);
    AppendExtras(Result, Node);
    AppendStyle(Result, Node.Children);
  end;
end;

{ ===================== Оформление inline-разметки ===================== }

const
  { Теги с mixed/inline-контентом: их содержимое НЕ разбивается
    переводами строк. Иначе закрывающий тег </a> (и вложенный <sup>)
    «повисает» на отдельной строке, а внутрь абзаца попадает лишний пробел. }
  INLINE_TAG_NAMES: array[0..12] of UnicodeString = (
    'a', 'code', 'emphasis', 'image', 'p', 'strikethrough',
    'strong', 'style', 'sub', 'sup', 'subtitle', 'text-author', 'v');

function IsInlineTag(const AName: UnicodeString): Boolean;
var
  I: Integer;
begin
  for I := Low(INLINE_TAG_NAMES) to High(INLINE_TAG_NAMES) do
    if AName = INLINE_TAG_NAMES[I] then
      Exit(True);
  Result := False;
end;

function IsWhitespaceChar(const C: WideChar): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #10) or (C = #13);
end;

{ Есть ли в S[AFrom..ATo] символ перевода строки. }
function RangeHasLineBreak(const S: UnicodeString; AFrom, ATo: Integer): Boolean;
var
  I: Integer;
begin
  for I := AFrom to ATo do
    if (S[I] = #10) or (S[I] = #13) then
      Exit(True);
  Result := False;
end;

{ Убрать переводы строк, которые fcl-xml вставляет внутрь inline-элементов
  (<a>, <sup>, <strong> …). Иначе закрывающий тег </a> «повисает» на
  отдельной строке (как и вложенный <sup>). }
function StripInlineWhitespace(const S: UnicodeString): UnicodeString;
var
  I, J, L, RunStart, RunEnd: Integer;
  Name: UnicodeString;
  Closing: Boolean;
begin
  Result := '';
  L := Length(S);
  I := 1;
  while I <= L do
  begin
    if S[I] <> '<' then
    begin
      Result := Result + S[I];
      Inc(I);
      Continue;
    end;

    Closing := (I < L) and (S[I + 1] = '/');

    { Имя тега. }
    if Closing then
      J := I + 2
    else
      J := I + 1;
    Name := '';
    while (J <= L) and (S[J] <> '>') and (S[J] <> ' ') and (S[J] <> '/') do
    begin
      Name := Name + S[J];
      Inc(J);
    end;

    { Конец тега (пропуская значения атрибутов в кавычках). }
    J := I + 1;
    while J <= L do
    begin
      if S[J] = '"' then
      begin
        Inc(J);
        while (J <= L) and (S[J] <> '"') do
          Inc(J);
      end
      else if S[J] = '>' then
        Break;
      Inc(J);
    end;
    if J > L then
    begin
      Result := Result + Copy(S, I, L - I + 1);
      Break;
    end;

    if Closing then
    begin
      if IsInlineTag(Name) then
      begin
        RunEnd := Length(Result);
        RunStart := RunEnd;
        while (RunStart >= 1) and IsWhitespaceChar(Result[RunStart]) do
          Dec(RunStart);
        if (RunStart < RunEnd) and
           RangeHasLineBreak(Result, RunStart + 1, RunEnd) then
          Delete(Result, RunStart + 1, RunEnd - RunStart);
      end;
      Result := Result + Copy(S, I, J - I + 1);
      I := J + 1;
    end
    else
    begin
      Result := Result + Copy(S, I, J - I + 1);
      I := J + 1;
      if IsInlineTag(Name) then
      begin
        RunStart := I;
        while (I <= L) and IsWhitespaceChar(S[I]) do
          Inc(I);
        if not ((I > RunStart) and RangeHasLineBreak(S, RunStart, I - 1)) then
          I := RunStart;
      end;
    end;
  end;
end;

{ ===================== Сборка и запись документа ===================== }

function TFb2Writer.DocumentToBytes(Doc: TXMLDocument): TBytes;
var
  Mem: TMemoryStream;
  Raw: RawByteString;
  Text: UnicodeString;
begin
  Result := nil;
  Mem := TMemoryStream.Create;
  try
    WriteXML(Doc, Mem);
    SetLength(Raw, Mem.Size);
    if Mem.Size > 0 then
      Move(Mem.Memory^, Raw[1], Mem.Size);
  finally
    Mem.Free;
  end;

  { Убираем переводы строк внутри inline-элементов (fcl-xml их добавляет). }
  Text := StripInlineWhitespace(UTF8Decode(Raw));
  Raw := UTF8Encode(Text);
  SetLength(Result, Length(Raw));
  if Length(Raw) > 0 then
    Move(Raw[1], Result[0], Length(Raw));
end;

function TFb2Writer.DocumentToString(Doc: TXMLDocument): UnicodeString;
var
  Bytes: TBytes;
  Raw: RawByteString;
begin
  Bytes := DocumentToBytes(Doc);
  SetLength(Raw, Length(Bytes));
  if Length(Bytes) > 0 then
    Move(Bytes[0], Raw[1], Length(Bytes));
  Result := UTF8Decode(Raw);
end;

function TFb2Writer.BuildDocument(Book: TFictionBook): TXMLDocument;
var
  I: Integer;
begin
  FDoc := TXMLDocument.Create;
  try
    FRoot := FDoc.CreateElementNS(NS_FB, 'FictionBook');
    FRoot.SetAttributeNS(NS_XMLNS, 'xmlns:xlink', NS_XLINK);
    FDoc.AppendChild(FRoot);

    if Book <> nil then
    begin
      for I := 0 to Book.Stylesheets.Count - 1 do
        FRoot.AppendChild(BuildStylesheet(TStylesheet(Book.Stylesheets[I])));

      if Book.Description <> nil then
        FRoot.AppendChild(BuildDescription(Book.Description));

      for I := 0 to Book.Bodies.Count - 1 do
        FRoot.AppendChild(BuildBody(TBody(Book.Bodies[I])));

      for I := 0 to Book.Binaries.Count - 1 do
        FRoot.AppendChild(BuildBinary(TBinary(Book.Binaries[I])));
      AppendExtras(FRoot, Book);
    end;

    Result := FDoc;
  except
    FDoc.Free;
    FDoc := nil;
    FRoot := nil;
    raise;
  end;
end;

function TFb2Writer.ToXML(Book: TFictionBook): UnicodeString;
var
  Doc: TXMLDocument;
begin
  Doc := BuildDocument(Book);
  try
    Result := DocumentToString(Doc);
  finally
    Doc.Free;
  end;
end;

function TFb2Writer.Write(Book: TFictionBook;
  const AFileName: UnicodeString): UnicodeString;
var
  Doc: TXMLDocument;
  Bytes: TBytes;
  Stream: TFileStream;
begin
  Doc := BuildDocument(Book);
  try
    Bytes := DocumentToBytes(Doc);
  finally
    Doc.Free;
  end;

  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    if Length(Bytes) > 0 then
      Stream.WriteBuffer(Bytes[0], Length(Bytes));
  finally
    Stream.Free;
  end;
  Result := AFileName;
end;

constructor TFb2Writer.Create;
begin
  inherited Create;
  FDoc := nil;
  FRoot := nil;
end;

destructor TFb2Writer.Destroy;
begin
  inherited Destroy;
end;

end.
