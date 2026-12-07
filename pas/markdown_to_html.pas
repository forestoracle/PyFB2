unit markdown_to_html;
{ Преобразование Markdown в HTML-документ — перевод markdown_to_html.py.

  Класс TMarkdownToHtmlConverter разбирает Markdown конвертером
  TMarkdownToFb2Converter (заголовки, метаданные, цитаты и выноски Obsidian,
  таблицы, стихи, блоки кода, изображения, inline-разметка) и рендерит
  полученные структуры FB2 в самостоятельный HTML5-документ:

      * # Заголовок -> <title> и <h1 class="book-title">;
      * **Автор:**, **Жанры:** ... -> шапка книги (автор, жанры, обложка,
        аннотация);
      * ## и глубже -> <section> + <h2>...<h6> + автоматическое оглавление
        (<nav class="toc">);
      * > цитата -> <blockquote>; > [!NOTE] ... -> <table class="callout">
        с цветным заголовком по типу;
      * блоки кода в заборах ``` или ~~~ -> <pre>;
      * **жирный**, *курсив*, ~~зачёркнутый~~, `код`, <sub>/<sup>,
        [текст](url) -> inline-разметка;
      * | ... | -> <table>;
      * строки с двумя пробелами в конце -> стихи (div.poem);
      * ![alt](src) -> <img>: файлы в ImageDir или data-URI (InlineImages).

  Пример:
      var C: TMarkdownToHtmlConverter;
      begin
        C := TMarkdownToHtmlConverter.Create('images');
        try
          C.Write('book.md', 'book.html');
        finally
          C.Free;
        end;
      end; }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, fgl,
  fb2_structures, fb2_errors, markdown_to_fb2;

const
  { Встроенный CSS для HTML-документа (аналог DEFAULT_CSS). }
  DEFAULT_CSS =
    'body { font-family: Georgia, ''Times New Roman'', serif; line-height: 1.5;' + #10 +
    '       max-width: 42em; margin: 0 auto; padding: 1em; }' + #10 +
    'h1, h2, h3, h4, h5, h6 { line-height: 1.25; }' + #10 +
    '.book-header { text-align: center; margin-bottom: 2em; }' + #10 +
    '.book-title { font-size: 1.8em; margin-bottom: 0.2em; }' + #10 +
    '.book-author { font-style: italic; margin: 0; }' + #10 +
    '.book-genres { color: #666; font-size: 0.9em; }' + #10 +
    '.toc { border: 1px solid #ccc; border-radius: 4px; padding: 1em 1.5em;' + #10 +
    '       margin: 1em 0 2em; background: #f9f9f9; }' + #10 +
    '.toc h2 { margin-top: 0; font-size: 1.2em; }' + #10 +
    '.toc ul { list-style: none; padding-left: 1.2em; margin: 0.3em 0; }' + #10 +
    '.toc a { text-decoration: none; color: #0645ad; }' + #10 +
    '.toc a:hover { text-decoration: underline; }' + #10 +
    'p { margin: 0; text-indent: 1.2em; }' + #10 +
    'p.subtitle { text-align: center; font-weight: bold; text-indent: 0; margin: 1em 0; }' + #10 +
    'p.empty-line { text-indent: 0; height: 1em; }' + #10 +
    'pre { margin: 0.6em 0; font-size: 0.92em; overflow-x: auto; }' + #10 +
    'blockquote { margin: 1em 2em; }' + #10 +
    'blockquote.epigraph { font-style: italic; }' + #10 +
    '.poem { margin: 1em 2em; }' + #10 +
    '.poem .verse { text-indent: 0; }' + #10 +
    '.poem .poem-title { text-align: center; font-weight: bold; text-indent: 0; }' + #10 +
    '.text-author { text-align: right; font-style: italic; text-indent: 0; }' + #10 +
    '.annotation { border-left: 3px solid #ccc; padding-left: 1em;' + #10 +
    '              margin: 1em 0; font-style: italic; }' + #10 +
    'table { border-collapse: collapse; margin: 1em auto; }' + #10 +
    'td, th { border: 1px solid #888; padding: 0.2em 0.5em; }' + #10 +
    'th { background: #eee; }' + #10 +
    'table.callout { margin: 1em 0; }' + #10 +
    'th.callout-note { background: #e8f0fe; border-left: 4px solid #4a6fd4; }' + #10 +
    'th.callout-tip { background: #e6f6f2; border-left: 4px solid #2aa889; }' + #10 +
    'th.callout-warning { background: #fdf3e0; border-left: 4px solid #d99b28; }' + #10 +
    'th.callout-error { background: #fdeaea; border-left: 4px solid #d64545; }' + #10 +
    'th.callout-question { background: #fff3e6; border-left: 4px solid #e08a2e; }' + #10 +
    'th.callout-success { background: #eaf7ea; border-left: 4px solid #3aa03a; }' + #10 +
    'th.callout-example { background: #f3ecfb; border-left: 4px solid #8a5cd1; }' + #10 +
    'th.callout-quote { background: #f1f1f1; border-left: 4px solid #999999; }' + #10 +
    'img { max-width: 100%; height: auto; }' + #10 +
    '.cover { text-align: center; margin: 1em 0; }' + #10 +
    '.image { text-align: center; margin: 1em 0; }' + #10;


type
  { Узел оглавления: (level, anchor, title). Аналог кортежа в Python. }
  TTocEntry = class
  public
    Level: Integer;
    Anchor: UnicodeString;
    Title: UnicodeString;
  end;

  TTocEntryList = specialize TFPGObjectList<TTocEntry>;

  { Узел дерева оглавления. }
  TTocNode = class;
  TTocNodeList = specialize TFPGObjectList<TTocNode>;

  TTocNode = class
  public
    Anchor: UnicodeString;
    Title: UnicodeString;
    Children: TTocNodeList;
    constructor Create;
    destructor Destroy; override;
  end;

  { Преобразование Markdown в HTML-документ (+ выгрузка картинок). }
  TMarkdownToHtmlConverter = class
  private
    FMarkdown: TMarkdownToFb2Converter;
    FSource: UnicodeString;
    FBook: TFictionBook;
    FImageDir: UnicodeString;
    FHeadingOffset: Integer;
    FMaxHeadingLevel: Integer;
    FIncludeToc: Boolean;
    FTocTitle: UnicodeString;
    FIncludeAnnotation: Boolean;
    FIncludeEpigraphs: Boolean;
    FIncludeCover: Boolean;
    FInlineImages: Boolean;
    FCss: UnicodeString;
    FImageFiles: TStringList;    { id <binary> -> имя файла }
    FBinaryIndex: TStringList;   { id <binary> -> индекс в FBook.Binaries }
    FTocEntries: TTocEntryList;
    FAnchorCounter: Integer;

    procedure Prepare(const Source: UnicodeString);
    procedure RegisterImages;
    function BuildHtml: UnicodeString;
    function HtmlHead: UnicodeString;
    function RenderDescription: UnicodeString;
    function NewAnchor: UnicodeString;
    function ClampHeading(Level: Integer): Integer;
    procedure AddTocEntry(Level: Integer; const Anchor, Title: UnicodeString);
    procedure BuildTocTree(Root: TTocNode);
    function RenderToc(Root: TTocNode): UnicodeString;
    function RenderTocTree(Node: TTocNode): UnicodeString;
    function RenderBodies: UnicodeString;
    function RenderBody(Body: TBody): UnicodeString;
    function RenderSection(Section: TSection; Level: Integer): UnicodeString;
    function RenderImageTag(const Src, Alt: UnicodeString): UnicodeString;
    function RenderBlock(Block: TFb2Object): UnicodeString;
    function RenderCite(Cite: TCite): UnicodeString;
    function RenderEpigraph(Epigraph: TEpigraph): UnicodeString;
    function RenderAnnotation(Annotation: TAnnotation): UnicodeString;
    function RenderPoem(Poem: TPoem): UnicodeString;
    function RenderStanza(Stanza: TStanza): UnicodeString;
    function RenderTable(Table: TTable): UnicodeString;
    function RenderInline(Nodes: TFb2ObjectList): UnicodeString;
    function RenderTitleHtml(Title: TTitle): UnicodeString;
    function ImageSrc(const Href: UnicodeString): UnicodeString;
    function ImageDataUri(const ImageId: UnicodeString): UnicodeString;
    function TitleText(Title: TTitle): UnicodeString;
    function NodesText(Nodes: TFb2ObjectList): UnicodeString;
    function FormatAuthor(Author: TAuthor): UnicodeString;
    function GetImages: Integer;
  public
    constructor Create(const ImageDir: UnicodeString = 'images';
      HeadingOffset: Integer = 2; MaxHeadingLevel: Integer = 6;
      IncludeToc: Boolean = True; const TocTitle: UnicodeString = 'Оглавление';
      IncludeAnnotation: Boolean = True; IncludeEpigraphs: Boolean = True;
      IncludeCover: Boolean = True; InlineImages: Boolean = False;
      const Css: UnicodeString = DEFAULT_CSS);
    destructor Destroy; override;

    { Вернуть HTML-документ (файлы не создаются). }
    function Convert(const Source: UnicodeString): UnicodeString;

    { Записать HTML-файл и выгрузить изображения. }
    function Write(const Source, Output: UnicodeString): UnicodeString;

    { Выгрузить все <binary> в каталог изображений. }
    function SaveImages(const BaseDir: UnicodeString): TTextList;

    { Последняя разобранная книга (или nil). }
    property Book: TFictionBook read FBook;

    { Число <binary> последней конвертации. }
    property Images: Integer read GetImages;

    { Плоский список заголовков последнего Convert/Write. }
    property TocEntries: TTocEntryList read FTocEntries;

    { Карта id <binary> -> имя файла (как в <img src>). }
    property ImageFiles: TStringList read FImageFiles;
  end;

implementation


{ ===================== Служебные помощники ===================== }

{ html.escape(s, quote=...): &, <, > всегда; " и ' — при Quote = True. }
function HtmlEscape(const S: UnicodeString; Quote: Boolean): UnicodeString;
var
  I: Integer;
  C: WideChar;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': if Quote then Result := Result + '&quot;' else Result := Result + '"';
      '''': if Quote then Result := Result + '&#x27;' else Result := Result + '''';
    else
      Result := Result + C;
    end;
  end;
end;

{ Объединение непустых строк (аналог "\n".join(p for p in parts if p)). }
function JoinNonEmpty(List: TTextList; const Sep: UnicodeString): UnicodeString;
var
  I: Integer;
  First: Boolean;
begin
  Result := '';
  First := True;
  for I := 0 to List.Count - 1 do
  begin
    if List[I] = '' then
      Continue;
    if not First then
      Result := Result + Sep;
    Result := Result + List[I];
    First := False;
  end;
end;

{ Записать текст в файл в кодировке UTF-8 без BOM. }
procedure WriteUtf8File(const FileName: UnicodeString; const Text: UnicodeString);
var
  FS: TFileStream;
  Bytes: TBytes;
begin
  Bytes := TEncoding.UTF8.GetBytes(Text);
  if (Length(Bytes) >= 3) and (Bytes[0] = $EF) and (Bytes[1] = $BB) and
    (Bytes[2] = $BF) then
    Delete(Bytes, 0, 3);
  FS := TFileStream.Create(FileName, fmCreate);
  try
    if Length(Bytes) > 0 then
      FS.WriteBuffer(Bytes[0], Length(Bytes));
  finally
    FS.Free;
  end;
end;

const
  B64_ALPHABET: UnicodeString =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

{ base64-кодирование байтов (аналог base64.b64encode). }
function Base64EncodeBytes(const Data: TBytes): UnicodeString;
var
  I, L: Integer;
  B0, B1, B2: Byte;
  Triple: LongWord;
begin
  Result := '';
  L := Length(Data);
  I := 0;
  while I + 3 <= L do
  begin
    B0 := Data[I];
    B1 := Data[I + 1];
    B2 := Data[I + 2];
    Triple := (LongWord(B0) shl 16) or (LongWord(B1) shl 8) or B2;
    Result := Result + B64_ALPHABET[1 + ((Triple shr 18) and $3F)];
    Result := Result + B64_ALPHABET[1 + ((Triple shr 12) and $3F)];
    Result := Result + B64_ALPHABET[1 + ((Triple shr 6) and $3F)];
    Result := Result + B64_ALPHABET[1 + (Triple and $3F)];
    Inc(I, 3);
  end;
  if I < L then
  begin
    B0 := Data[I];
    B1 := 0;
    if I + 1 < L then
      B1 := Data[I + 1];
    Triple := (LongWord(B0) shl 16) or (LongWord(B1) shl 8);
    Result := Result + B64_ALPHABET[1 + ((Triple shr 18) and $3F)];
    Result := Result + B64_ALPHABET[1 + ((Triple shr 12) and $3F)];
    if I + 1 < L then
      Result := Result + B64_ALPHABET[1 + ((Triple shr 6) and $3F)]
    else
      Result := Result + '=';
    Result := Result + '=';
  end;
end;

{ base64-декодирование (аналог base64.b64decode). }
function Base64DecodeBytes(const S: UnicodeString): TBytes;
var
  I, N, Value, Bits, P: Integer;
  C: WideChar;
  Res: array of Byte;
begin
  SetLength(Res, (Length(S) * 3) div 4 + 3);
  P := 0;
  Value := 0;
  Bits := 0;
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if C = '=' then
      Break;
    if (C = #10) or (C = #13) or (C = ' ') or (C = #9) then
      Continue;
    N := Pos(C, B64_ALPHABET) - 1;
    if N < 0 then
      Continue;
    Value := (Value shl 6) or N;
    Inc(Bits, 6);
    if Bits >= 8 then
    begin
      Dec(Bits, 8);
      Res[P] := Byte((Value shr Bits) and $FF);
      Inc(P);
    end;
  end;
  SetLength(Res, P);
  Result := Res;
end;


{ ===================== TTocNode ===================== }

constructor TTocNode.Create;
begin
  inherited Create;
  Children := TTocNodeList.Create;
end;

destructor TTocNode.Destroy;
begin
  FreeAndNil(Children);
  inherited Destroy;
end;

{ ===================== TMarkdownToHtmlConverter ===================== }

constructor TMarkdownToHtmlConverter.Create(const ImageDir: UnicodeString;
  HeadingOffset, MaxHeadingLevel: Integer; IncludeToc: Boolean;
  const TocTitle: UnicodeString; IncludeAnnotation, IncludeEpigraphs,
  IncludeCover, InlineImages: Boolean; const Css: UnicodeString);
begin
  inherited Create;
  FMarkdown := TMarkdownToFb2Converter.Create;
  FImageDir := ImageDir;
  FHeadingOffset := HeadingOffset;
  FMaxHeadingLevel := MaxHeadingLevel;
  FIncludeToc := IncludeToc;
  FTocTitle := TocTitle;
  FIncludeAnnotation := IncludeAnnotation;
  FIncludeEpigraphs := IncludeEpigraphs;
  FIncludeCover := IncludeCover;
  FInlineImages := InlineImages;
  FCss := Css;
  FImageFiles := TStringList.Create;
  FImageFiles.CaseSensitive := True;
  FBinaryIndex := TStringList.Create;
  FBinaryIndex.CaseSensitive := True;
  FTocEntries := TTocEntryList.Create;
  FBook := nil;
  FSource := '';
  FAnchorCounter := 0;
end;

destructor TMarkdownToHtmlConverter.Destroy;
begin
  FreeAndNil(FMarkdown);
  FreeAndNil(FTocEntries);
  FreeAndNil(FBinaryIndex);
  FreeAndNil(FImageFiles);
  FBook := nil;                  { владеет FMarkdown }
  inherited Destroy;
end;

function TMarkdownToHtmlConverter.GetImages: Integer;
begin
  if FBook = nil then
    Result := 0
  else
    Result := FBook.Binaries.Count;
end;

procedure TMarkdownToHtmlConverter.Prepare(const Source: UnicodeString);
begin
  if Source <> '' then
    FSource := Source;
  if FSource = '' then
    raise EFb2ConversionError.Create('Не задан источник Markdown (source)');
  FBook := FMarkdown.Convert(FSource);
  RegisterImages;
end;

procedure TMarkdownToHtmlConverter.RegisterImages;
var
  I, P, Counter: Integer;
  Binary: TBinary;
  Filename, Stem, Suffix, Candidate: UnicodeString;
  Used: TStringList;
begin
  FImageFiles.Clear;
  FBinaryIndex.Clear;
  if FBook = nil then
    Exit;
  Used := TStringList.Create;
  try
    Used.CaseSensitive := True;
    for I := 0 to FBook.Binaries.Count - 1 do
    begin
      Binary := TBinary(FBook.Binaries[I]);
      Filename := ExtractFileName(Binary.Id);
      if Filename = '' then
        Filename := 'image-' + IntToStr(I + 1);
      P := LastDelimiter('.', Filename);
      if P > 0 then
      begin
        Stem := Copy(Filename, 1, P - 1);
        Suffix := Copy(Filename, P, Length(Filename) - P + 1);
      end
      else
      begin
        Stem := Filename;
        Suffix := '';
      end;
      Candidate := Filename;
      Counter := 1;
      while Used.IndexOf(Candidate) >= 0 do
      begin
        Candidate := Stem + '_' + IntToStr(Counter) + Suffix;
        Inc(Counter);
      end;
      Used.Add(Candidate);
      FImageFiles.Values[Binary.Id] := Candidate;
      FBinaryIndex.Values[Binary.Id] := IntToStr(I);
    end;
  finally
    Used.Free;
  end;
end;

function TMarkdownToHtmlConverter.SaveImages(
  const BaseDir: UnicodeString): TTextList;
var
  TargetDir, Filename, Path: UnicodeString;
  I: Integer;
  Binary: TBinary;
  Data: TBytes;
  FS: TFileStream;
begin
  Result := TTextList.Create;
  if (FBook = nil) or (FBook.Binaries.Count = 0) then
    Exit;

  if FImageDir <> '' then
  begin
    if BaseDir <> '' then
      TargetDir := IncludeTrailingPathDelimiter(BaseDir) + FImageDir
    else
      TargetDir := FImageDir;
  end
  else
    TargetDir := BaseDir;
  if TargetDir = '' then
    TargetDir := '.';
  ForceDirectories(TargetDir);

  for I := 0 to FBook.Binaries.Count - 1 do
  begin
    Binary := TBinary(FBook.Binaries[I]);
    Filename := FImageFiles.Values[Binary.Id];
    if Filename <> '' then
    begin
      Path := IncludeTrailingPathDelimiter(TargetDir) + Filename;
      Data := Base64DecodeBytes(Binary.Data);
      FS := TFileStream.Create(Path, fmCreate);
      try
        if Length(Data) > 0 then
          FS.WriteBuffer(Data[0], Length(Data));
      finally
        FS.Free;
      end;
      Result.Add(Path);
    end;
  end;
end;

function TMarkdownToHtmlConverter.Convert(const Source: UnicodeString): UnicodeString;
begin
  Prepare(Source);
  Result := BuildHtml;
end;

function TMarkdownToHtmlConverter.Write(const Source,
  Output: UnicodeString): UnicodeString;
var
  HtmlDir, Target: UnicodeString;
  Saved: TTextList;
begin
  Result := Convert(Source);
  if Output <> '' then
    Target := Output
  else if FSource <> '' then
    Target := ChangeFileExt(FSource, '.html')
  else
    Target := 'book.html';

  HtmlDir := ExtractFileDir(Target);
  if HtmlDir <> '' then
    ForceDirectories(HtmlDir);
  Saved := SaveImages(HtmlDir);
  Saved.Free;
  WriteUtf8File(Target, Result);

  Result := Target;
end;


{ ===================== Сборка документа ===================== }

function TMarkdownToHtmlConverter.BuildHtml: UnicodeString;
var
  Parts: TTextList;
  TocHtml: UnicodeString;
  Root: TTocNode;
begin
  FAnchorCounter := 0;
  FreeAndNil(FTocEntries);
  FTocEntries := TTocEntryList.Create;

  Parts := TTextList.Create;
  try
    Parts.Add(HtmlHead);
    Parts.Add('<body>');
    Parts.Add(RenderDescription);
    { Резерв под оглавление: заполним после рендера тела, когда FTocEntries
      уже наполнен заголовками. }
    Parts.Add('');
    Parts.Add(RenderBodies);
    Parts.Add('</body>');
    Parts.Add('</html>');

    if FIncludeToc then
    begin
      Root := TTocNode.Create;
      try
        BuildTocTree(Root);
        TocHtml := RenderToc(Root);
      finally
        Root.Free;
      end;
      Parts[3] := TocHtml;
    end;

    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.HtmlHead: UnicodeString;
var
  Info: TTitleInfo;
  Title, Lang: UnicodeString;
begin
  Info := nil;
  if (FBook <> nil) and (FBook.Description <> nil) then
    Info := FBook.Description.TitleInfo;
  if (Info <> nil) and (Info.BookTitle <> nil) and (Info.BookTitle.Value <> '') then
    Title := Info.BookTitle.Value
  else
    Title := 'Markdown';
  if (Info <> nil) and (Info.Lang <> '') then
    Lang := Info.Lang
  else
    Lang := 'ru';
  Result := '<!DOCTYPE html>' + #10 +
    '<html lang="' + HtmlEscape(Lang, True) + '">' + #10 +
    '<head>' + #10 +
    '<meta charset="utf-8"/>' + #10 +
    '<title>' + HtmlEscape(Title, True) + '</title>' + #10 +
    '<style>' + #10 + FCss + '</style>' + #10 +
    '</head>';
end;

function TMarkdownToHtmlConverter.RenderDescription: UnicodeString;
var
  Info: TTitleInfo;
  Parts, Authors, Genres: TTextList;
  I: Integer;
  Src, Alt, S: UnicodeString;
begin
  Result := '';
  if (FBook = nil) or (FBook.Description = nil) then
    Exit;
  Info := FBook.Description.TitleInfo;
  if Info = nil then
    Exit;

  Parts := TTextList.Create;
  try
    Parts.Add('<header class="book-header">');

    if (Info.BookTitle <> nil) and (Info.BookTitle.Value <> '') then
      Parts.Add('<h1 class="book-title">' +
        HtmlEscape(Info.BookTitle.Value, True) + '</h1>');

    Authors := TTextList.Create;
    try
      for I := 0 to Info.Authors.Count - 1 do
      begin
        S := FormatAuthor(TAuthor(Info.Authors[I]));
        if S <> '' then
          Authors.Add(S);
      end;
      S := JoinText(Authors, '; ');
      if S <> '' then
        Parts.Add('<p class="book-author">' + HtmlEscape(S, True) + '</p>');
    finally
      Authors.Free;
    end;

    if Info.Genres.Count > 0 then
    begin
      Genres := TTextList.Create;
      try
        for I := 0 to Info.Genres.Count - 1 do
          if TGenre(Info.Genres[I]).Value <> '' then
            Genres.Add(TGenre(Info.Genres[I]).Value);
        if Genres.Count > 0 then
          Parts.Add('<p class="book-genres">' +
            HtmlEscape(JoinText(Genres, ', '), True) + '</p>');
      finally
        Genres.Free;
      end;
    end;

    if FIncludeCover and (Info.Coverpage <> nil) then
      for I := 0 to Info.Coverpage.Images.Count - 1 do
      begin
        Src := ImageSrc(TInlineImage(Info.Coverpage.Images[I]).Href);
        if Src <> '' then
        begin
          Alt := TInlineImage(Info.Coverpage.Images[I]).Alt;
          if Alt = '' then
            Alt := 'Обложка';
          Parts.Add('<div class="cover"><img src="' + Src +
            '" alt="' + HtmlEscape(Alt, True) + '"/></div>');
        end;
      end;

    if FIncludeAnnotation and (Info.Annotation <> nil) then
      Parts.Add(RenderAnnotation(Info.Annotation));

    Parts.Add('</header>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;


{ ===================== Оглавление ===================== }

function TMarkdownToHtmlConverter.NewAnchor: UnicodeString;
begin
  Inc(FAnchorCounter);
  Result := 'sec-' + IntToStr(FAnchorCounter);
end;

function TMarkdownToHtmlConverter.ClampHeading(Level: Integer): Integer;
begin
  Result := Level;
  if Result < 1 then
    Result := 1;
  if Result > FMaxHeadingLevel then
    Result := FMaxHeadingLevel;
end;

procedure TMarkdownToHtmlConverter.AddTocEntry(Level: Integer;
  const Anchor, Title: UnicodeString);
var
  E: TTocEntry;
begin
  E := TTocEntry.Create;
  E.Level := Level;
  E.Anchor := Anchor;
  E.Title := Title;
  FTocEntries.Add(E);
end;

procedure TMarkdownToHtmlConverter.BuildTocTree(Root: TTocNode);
var
  StackNodes: array of TTocNode;
  StackLevels: array of Integer;
  StackCount, I, Level: Integer;
  Entry: TTocEntry;
  Node: TTocNode;
begin
  StackCount := 1;
  SetLength(StackNodes, 1);
  SetLength(StackLevels, 1);
  StackNodes[0] := Root;
  StackLevels[0] := 0;

  for I := 0 to FTocEntries.Count - 1 do
  begin
    Entry := FTocEntries[I];
    Level := Entry.Level;
    while (StackCount > 1) and (StackLevels[StackCount - 1] >= Level) do
      Dec(StackCount);

    Node := TTocNode.Create;
    Node.Anchor := Entry.Anchor;
    Node.Title := Entry.Title;
    StackNodes[StackCount - 1].Children.Add(Node);

    if StackCount >= Length(StackNodes) then
    begin
      SetLength(StackNodes, StackCount + 1);
      SetLength(StackLevels, StackCount + 1);
    end;
    StackNodes[StackCount] := Node;
    StackLevels[StackCount] := Level;
    Inc(StackCount);
  end;
end;

function TMarkdownToHtmlConverter.RenderToc(Root: TTocNode): UnicodeString;
var
  Inner: UnicodeString;
begin
  Result := '';
  if Root.Children.Count = 0 then
    Exit;
  Inner := RenderTocTree(Root);
  Result := '<nav class="toc">' + #10 +
    '<h2>' + HtmlEscape(FTocTitle, True) + '</h2>' + #10 +
    Inner + #10 +
    '</nav>';
end;

function TMarkdownToHtmlConverter.RenderTocTree(Node: TTocNode): UnicodeString;
var
  Items, Sub, Link: UnicodeString;
  I: Integer;
  Child: TTocNode;
begin
  Result := '';
  if Node.Children.Count = 0 then
    Exit;
  Items := '';
  for I := 0 to Node.Children.Count - 1 do
  begin
    Child := Node.Children[I];
    Sub := RenderTocTree(Child);
    Link := '<a href="#' + Child.Anchor + '">' +
      HtmlEscape(Child.Title, True) + '</a>';
    Items := Items + '<li>' + Link + Sub + '</li>';
  end;
  Result := '<ul>' + Items + '</ul>';
end;


{ ===================== Тело книги ===================== }

function TMarkdownToHtmlConverter.RenderBodies: UnicodeString;
var
  Parts: TTextList;
  I: Integer;
begin
  Result := '';
  if FBook = nil then
    Exit;
  Parts := TTextList.Create;
  try
    for I := 0 to FBook.Bodies.Count - 1 do
      Parts.Add(RenderBody(TBody(FBook.Bodies[I])));
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderBody(Body: TBody): UnicodeString;
var
  Parts: TTextList;
  I, Level: Integer;
  Src, Anchor, HTag: UnicodeString;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<div class="body">');

    if Body.Title <> nil then
    begin
      Anchor := NewAnchor;
      AddTocEntry(0, Anchor, TitleText(Body.Title));
      Level := ClampHeading(FHeadingOffset);
      HTag := '<h' + IntToStr(Level) + ' id="' + Anchor + '">';
      Parts.Add(HTag + RenderTitleHtml(Body.Title) + '</h' + IntToStr(Level) + '>');
    end;

    if FIncludeEpigraphs then
      for I := 0 to Body.Epigraphs.Count - 1 do
        Parts.Add(RenderEpigraph(TEpigraph(Body.Epigraphs[I])));

    if Body.Image <> nil then
    begin
      Src := ImageSrc(Body.Image.Href);
      if Src <> '' then
        Parts.Add(RenderImageTag(Src, Body.Image.Alt));
    end;

    for I := 0 to Body.Sections.Count - 1 do
      Parts.Add(RenderSection(TSection(Body.Sections[I]), FHeadingOffset));

    Parts.Add('</div>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderSection(Section: TSection;
  Level: Integer): UnicodeString;
var
  Parts: TTextList;
  I, Lvl: Integer;
  Attrs, Tag, Src: UnicodeString;
begin
  Parts := TTextList.Create;
  try
    Attrs := '';
    if Section.Id <> '' then
      Attrs := Attrs + ' id="' + HtmlEscape(Section.Id, True) + '"';
    Parts.Add('<section' + Attrs + '>');

    if Section.Title <> nil then
    begin
      Attrs := NewAnchor;
      AddTocEntry(Level, Attrs, TitleText(Section.Title));
      Lvl := ClampHeading(Level);
      Tag := 'h' + IntToStr(Lvl);
      Parts.Add('<' + Tag + ' id="' + Attrs + '">' +
        RenderTitleHtml(Section.Title) + '</' + Tag + '>');
    end;

    if FIncludeEpigraphs then
      for I := 0 to Section.Epigraphs.Count - 1 do
        Parts.Add(RenderEpigraph(TEpigraph(Section.Epigraphs[I])));

    if Section.Image <> nil then
    begin
      Src := ImageSrc(Section.Image.Href);
      if Src <> '' then
        Parts.Add(RenderImageTag(Src, Section.Image.Alt));
    end;

    if FIncludeAnnotation and (Section.Annotation <> nil) then
      Parts.Add(RenderAnnotation(Section.Annotation));

    for I := 0 to Section.Content.Count - 1 do
      Parts.Add(RenderBlock(Section.Content[I]));

    for I := 0 to Section.Sections.Count - 1 do
      Parts.Add(RenderSection(TSection(Section.Sections[I]), Level + 1));

    Parts.Add('</section>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderImageTag(const Src,
  Alt: UnicodeString): UnicodeString;
begin
  Result := '<div class="image"><img src="' + Src + '" alt="' +
    HtmlEscape(Alt, True) + '"/></div>';
end;


{ ===================== Блочные элементы ===================== }

function TMarkdownToHtmlConverter.RenderBlock(Block: TFb2Object): UnicodeString;
var
  Src, Inner: UnicodeString;
begin
  Result := '';
  if Block = nil then
    Exit;
  if Block is TParagraph then
  begin
    Inner := RenderInline(TParagraph(Block).Content);
    if TParagraph(Block).Style = STYLE_PRE then
      Result := '<pre>' + Inner + '</pre>'
    else
      Result := '<p>' + Inner + '</p>';
  end
  else if Block is TSubtitle then
    Result := '<p class="subtitle">' +
      RenderInline(TSubtitle(Block).Content) + '</p>'
  else if Block is TEmptyLine then
    Result := '<p class="empty-line">&#160;</p>'
  else if Block is TCite then
    Result := RenderCite(TCite(Block))
  else if Block is TEpigraph then
    Result := RenderEpigraph(TEpigraph(Block))
  else if Block is TPoem then
    Result := RenderPoem(TPoem(Block))
  else if Block is TTable then
    Result := RenderTable(TTable(Block))
  else if Block is TImage then
  begin
    Src := ImageSrc(TImage(Block).Href);
    if Src <> '' then
      Result := RenderImageTag(Src, TImage(Block).Alt);
  end;
end;

function TMarkdownToHtmlConverter.RenderCite(Cite: TCite): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<blockquote>');
    for I := 0 to Cite.Items.Count - 1 do
      Parts.Add(RenderBlock(Cite.Items[I]));
    for I := 0 to Cite.TextAuthor.Count - 1 do
      Parts.Add('<p class="text-author">' +
        RenderInline(TParagraph(Cite.TextAuthor[I]).Content) + '</p>');
    Parts.Add('</blockquote>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderEpigraph(Epigraph: TEpigraph): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<blockquote class="epigraph">');
    for I := 0 to Epigraph.Items.Count - 1 do
      Parts.Add(RenderBlock(Epigraph.Items[I]));
    for I := 0 to Epigraph.TextAuthor.Count - 1 do
      Parts.Add('<p class="text-author">' +
        RenderInline(TParagraph(Epigraph.TextAuthor[I]).Content) + '</p>');
    Parts.Add('</blockquote>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderAnnotation(
  Annotation: TAnnotation): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<div class="annotation">');
    for I := 0 to Annotation.Items.Count - 1 do
      Parts.Add(RenderBlock(Annotation.Items[I]));
    Parts.Add('</div>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderPoem(Poem: TPoem): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
  Item: TFb2Object;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<div class="poem">');
    if Poem.Title <> nil then
      Parts.Add('<p class="poem-title">' + RenderTitleHtml(Poem.Title) + '</p>');
    for I := 0 to Poem.Epigraphs.Count - 1 do
      Parts.Add(RenderEpigraph(TEpigraph(Poem.Epigraphs[I])));
    for I := 0 to Poem.Items.Count - 1 do
    begin
      Item := Poem.Items[I];
      if Item is TStanza then
        Parts.Add(RenderStanza(TStanza(Item)))
      else if Item is TSubtitle then
        Parts.Add('<p class="subtitle">' + RenderInline(TSubtitle(Item).Content) +
          '</p>');
    end;
    for I := 0 to Poem.TextAuthor.Count - 1 do
      Parts.Add('<p class="text-author">' +
        RenderInline(TParagraph(Poem.TextAuthor[I]).Content) + '</p>');
    if (Poem.Date <> nil) and (Poem.Date.Value <> '') then
      Parts.Add('<p class="text-author">' + HtmlEscape(Poem.Date.Value, True) +
        '</p>');
    Parts.Add('</div>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.RenderStanza(Stanza: TStanza): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
begin
  Parts := TTextList.Create;
  try
    Parts.Add('<div class="stanza">');
    if Stanza.Title <> nil then
      Parts.Add('<p class="poem-title">' + RenderTitleHtml(Stanza.Title) +
        '</p>');
    if Stanza.Subtitle <> nil then
      Parts.Add('<p class="subtitle">' + RenderInline(Stanza.Subtitle.Content) +
        '</p>');
    for I := 0 to Stanza.Verses.Count - 1 do
      Parts.Add('<p class="verse">' +
        RenderInline(TParagraph(Stanza.Verses[I]).Content) + '</p>');
    Parts.Add('</div>');
    Result := JoinNonEmpty(Parts, #10);
  finally
    Parts.Free;
  end;
end;


function TMarkdownToHtmlConverter.RenderTable(Table: TTable): UnicodeString;
var
  Rows, Cells, Open, Cls, Tag, Attrs: UnicodeString;
  Callout: Boolean;
  I, J: Integer;
  Row: TTableRow;
  Cell: TTableCell;
begin
  { Таблица-выноска (Markdown-callout) помечается стилем «callout
    callout-<тип>»: таблица получает class="callout", ячейка заголовка —
    class="callout-<тип>", по которому CSS красит строку заголовка. }
  Callout := LowerCase(Copy(Table.Style, 1, 7)) = 'callout';
  Cls := '';
  if Callout then
  begin
    Open := '<table class="callout">';
    Cls := Trim(Copy(Table.Style, 8, MaxInt));
  end
  else
    Open := '<table>';
  Rows := '';
  for I := 0 to Table.Rows.Count - 1 do
  begin
    Row := TTableRow(Table.Rows[I]);
    Cells := '';
    for J := 0 to Row.Cells.Count - 1 do
    begin
      Cell := TTableCell(Row.Cells[J]);
      if Cell.IsHeader then
        Tag := 'th'
      else
        Tag := 'td';
      Attrs := '';
      if Cell.Colspan <> NO_VALUE then
        Attrs := Attrs + ' colspan="' + IntToStr(Cell.Colspan) + '"';
      if Cell.Rowspan <> NO_VALUE then
        Attrs := Attrs + ' rowspan="' + IntToStr(Cell.Rowspan) + '"';
      if Cell.IsHeader and (Cls <> '') then
        Attrs := Attrs + ' class="' + HtmlEscape(Cls, True) + '"';
      Cells := Cells + '<' + Tag + Attrs + '>' +
        RenderInline(Cell.Children) + '</' + Tag + '>';
    end;
    Rows := Rows + '<tr>' + Cells + '</tr>';
  end;
  Result := Open + Rows + '</table>';
end;

{ ===================== Inline-разметка ===================== }

function TMarkdownToHtmlConverter.RenderInline(Nodes: TFb2ObjectList): UnicodeString;
var
  I: Integer;
  Node: TStyleNode;
  Tag, Href, CssClass, Src, Alt: UnicodeString;
begin
  Result := '';
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    Node := TStyleNode(Nodes[I]);
    Tag := Node.Tag;
    if Tag = TEXT_NODE_NAME then
      Result := Result + HtmlEscape(Node.Text, False)
    else if Tag = 'strong' then
      Result := Result + '<strong>' + RenderInline(Node.Children) + '</strong>'
    else if Tag = 'emphasis' then
      Result := Result + '<em>' + RenderInline(Node.Children) + '</em>'
    else if Tag = 'strikethrough' then
      Result := Result + '<del>' + RenderInline(Node.Children) + '</del>'
    else if (Tag = 'sub') or (Tag = 'sup') or (Tag = 'code') then
      Result := Result + '<' + Tag + '>' + RenderInline(Node.Children) +
        '</' + Tag + '>'
    else if Tag = 'style' then
    begin
      CssClass := HtmlEscape(Node.StyleName, True);
      Result := Result + '<span class="' + CssClass + '">' +
        RenderInline(Node.Children) + '</span>';
    end
    else if Tag = 'a' then
    begin
      Href := HtmlEscape(Node.Href, True);
      Result := Result + '<a href="' + Href + '">' +
        RenderInline(Node.Children) + '</a>';
    end
    else if Tag = 'image' then
    begin
      Src := ImageSrc(Node.ImageHref);
      if Src <> '' then
      begin
        Alt := HtmlEscape(Node.ImageAlt, True);
        Result := Result + '<img src="' + Src + '" alt="' + Alt + '"/>';
      end;
    end;
  end;
end;

function TMarkdownToHtmlConverter.RenderTitleHtml(Title: TTitle): UnicodeString;
var
  I: Integer;
  Item: TFb2Object;
  Parts: TTextList;
  Text: UnicodeString;
begin
  Result := '';
  if Title = nil then
    Exit;
  Parts := TTextList.Create;
  try
    for I := 0 to Title.Items.Count - 1 do
    begin
      Item := Title.Items[I];
      if Item is TParagraph then
        Parts.Add(RenderInline(TParagraph(Item).Content))
      else if Item is TEmptyLine then
        Parts.Add(' ');
    end;
    Text := '';
    for I := 0 to Parts.Count - 1 do
    begin
      if Trim(Parts[I]) = '' then
        Continue;
      if Text <> '' then
        Text := Text + ' ';
      Text := Text + Parts[I];
    end;
    Result := Text;
  finally
    Parts.Free;
  end;
end;


{ ===================== Изображения ===================== }

function TMarkdownToHtmlConverter.ImageSrc(const Href: UnicodeString): UnicodeString;
var
  ImageId, Filename, Src: UnicodeString;
begin
  Result := '';
  if Href = '' then
    Exit;
  if Copy(Href, 1, 1) = '#' then
    ImageId := Copy(Href, 2, Length(Href) - 1)
  else
    ImageId := Href;
  if FInlineImages then
  begin
    Result := ImageDataUri(ImageId);
    Exit;
  end;
  Filename := FImageFiles.Values[ImageId];
  if Filename = '' then
    Filename := ExtractFileName(ImageId);
  if FImageDir <> '' then
    Src := FImageDir + '/' + Filename
  else
    Src := Filename;
  Result := HtmlEscape(Src, True);
end;

function TMarkdownToHtmlConverter.ImageDataUri(
  const ImageId: UnicodeString): UnicodeString;
var
  V, Encoded, CT: UnicodeString;
  Idx: Integer;
  Binary: TBinary;
  Data: TBytes;
begin
  Result := '';
  V := FBinaryIndex.Values[ImageId];
  if V = '' then
    Exit;
  Idx := StrToIntDef(V, -1);
  if (FBook = nil) or (Idx < 0) or (Idx >= FBook.Binaries.Count) then
    Exit;
  Binary := TBinary(FBook.Binaries[Idx]);
  Data := Base64DecodeBytes(Binary.Data);
  if Length(Data) = 0 then
    Exit;
  Encoded := Base64EncodeBytes(Data);
  CT := Binary.ContentType;
  if CT = '' then
    CT := 'application/octet-stream';
  Result := 'data:' + CT + ';base64,' + Encoded;
end;

{ ===================== Утилиты ===================== }

function TMarkdownToHtmlConverter.TitleText(Title: TTitle): UnicodeString;
var
  Parts: TTextList;
  I: Integer;
  Item: TFb2Object;
begin
  Result := '';
  if Title = nil then
    Exit;
  Parts := TTextList.Create;
  try
    for I := 0 to Title.Items.Count - 1 do
    begin
      Item := Title.Items[I];
      if Item is TParagraph then
        Parts.Add(NodesText(TParagraph(Item).Content));
    end;
    for I := 0 to Parts.Count - 1 do
    begin
      if Parts[I] = '' then
        Continue;
      if Result <> '' then
        Result := Result + ' ';
      Result := Result + Parts[I];
    end;
  finally
    Parts.Free;
  end;
end;

function TMarkdownToHtmlConverter.NodesText(Nodes: TFb2ObjectList): UnicodeString;
var
  I: Integer;
  Node: TStyleNode;
begin
  Result := '';
  if Nodes = nil then
    Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    Node := TStyleNode(Nodes[I]);
    if Node.Tag = TEXT_NODE_NAME then
      Result := Result + Node.Text
    else
      Result := Result + NodesText(Node.Children);
  end;
end;

function TMarkdownToHtmlConverter.FormatAuthor(Author: TAuthor): UnicodeString;
var
  Parts: TTextList;
begin
  Result := '';
  if Author = nil then
    Exit;
  Parts := TTextList.Create;
  try
    if Author.FirstName <> '' then
      Parts.Add(Author.FirstName);
    if Author.MiddleName <> '' then
      Parts.Add(Author.MiddleName);
    if Author.LastName <> '' then
      Parts.Add(Author.LastName);
    Result := JoinText(Parts, ' ');
    if Result = '' then
      Result := Author.Nickname;
  finally
    Parts.Free;
  end;
end;

end.
