# Можно ли на FreePascal собрать просмотрщик FB2 из `fb2_html.pas` и `THtmlViewer`?

Да — и это даже проще, чем случай с Markdown: `fb2_html.pas` уже отдаёт готовый
HTML, а `THtmlViewer` из [BerndGabriel/HtmlViewer](https://github.com/BerndGabriel/HtmlViewer)
его показывает. То есть отдельный конвертер писать не нужно, достаточно тонкой
GUI-обёртки.

## Ключевая схема

```
book.fb2 → TFb2ToHtmlConverter (fb2_html.pas) → book.html + images/
         → THtmlViewer.LoadFromFile('book.html')
```

`fb2_html.pas` — «чистый» модуль без GUI-зависимостей, поэтому библиотека
остаётся нейтральной к GUI, а визуальный компонент — просто надстройка.

## Почему именно этот HtmlViewer

- **Unicode/UTF-8** (в отличие от старых ANSI-сборок) — кириллица не «поедет».
- Работает в **Lazarus 1.2+** (Windows/Linux, 32 и 64 бита) и Delphi 2009+.
- Поддерживает **HTML 4.01** и многие свойства **CSS**.
- Бонусом для читалки FB2: печать и предпросмотр, поиск по тексту, копирование
  в буфер, масштабирование.

## Установка в Lazarus

1. Клонировать репозиторий; брать ветку релиза **`HtmlViewer-11.10`**
   (в `master` — версия 11.11-dev).
2. `Package → Open Package File` → `package/FrameViewer09.lpk` → **Compile**,
   затем **Install**. Пакет требует `LCL`, `FCL`, `printer4lazarus`
   (последний идёт вместе с Lazarus). На палитре появятся `THtmlViewer`,
   `TFrameViewer`, `TFrameBrowser`.
3. В `uses` подключается unit **`HtmlView`** (и `HtmlGlobals` для типа
   `ThtString`).
4. `Package → Open Package File` → **`pas/pyfb2viewer.lpk`** → **Compile**,
   затем **Install**. Пакет зависит от `LCL`, `FrameViewer09` и
   `printer4lazarus`; после установки на палитре появится вкладка **FB2** с
   компонентами `TFb2Viewer`, `TFb2Outline`, `TFb2ViewerToolbar`,
   `TFb2StatusBar`, `TFb2MetadataPanel`, `TFb2RenameList`,
   `TFb2FileTreeView` и `TFb2FileListView`.
   (Если HtmlViewer не установлен — сначала пункты 1–2.)

   > Имя пакета — `pyfb2viewer`, а не `fb2viewer`: Lazarus для каждого пакета
   > генерирует «unit пакета» с именем самого пакета (`<pkg>.pas`), и при
   > совпадении с именем юнита он бы **перезаписал** компонент
   > `fb2viewer.pas`. Файл `pyfb2viewer.pas` — служебный, генерируется Lazarus.

## API, на который опирается компонент

```pascal
// unit HtmlView
procedure LoadFromFile(const FileName: ThtString; DocType: THtmlFileType = HTMLType);
procedure LoadFromString(const S: ThtString; const Reference: ThtString;
  DocType: THtmlFileType);
procedure Load(const Url: ThtString);
property Text: ThtString;                        // загрузка HTML-строки

property OnHotSpotClick: THotSpotClickEvent;     // (Sender; const SRC: ThtString; var Handled: Boolean)
property OnImageRequest;                         // (Sender; const SRC: String; var Stream: TMemoryStream)
property OnStreamRequest;                        // (Sender; const SRC: String; var Stream: TStream)

property DefFontName, DefPreFontName: ThtString;
property CharSet: TFontCharSet;
```

`Reference` у `LoadFromString` — базовый URL для относительных ссылок; у
`LoadFromFile` база — сам файл. Поэтому проще всего писать HTML и картинки на
диск (это уже умеет `TFb2ToHtmlConverter.Write`) и звать `LoadFromFile`.

## Готовый компонент

`pas/fb2viewer.pas` — класс `TFb2Viewer` (наследник `TCustomPanel`), который
держит внутри `THtmlViewer` и умеет:

- `FileName: TFileName` — загрузка FB2 (установка пути сразу конвертирует и
  показывает книгу); ZIP-архив (`.fb2.zip`), EPUB (`.epub`), Markdown
  (`.md`/`.markdown`) и DOCX (`.docx`) открываются так же — см. «Архивы
  `.fb2.zip`» и «EPUB, Markdown и DOCX» ниже;
- `LoadFromZip(AZipFile)` — открыть архив напрямую; `ZipEntry` — какую запись
  брать (по умолчанию автоматически), `ZipEntryName` — из какой загружено;
  `LoadFromEpub(AFileName)`, `LoadFromMarkdown(AFileName)`,
  `LoadFromDocx(AFileName)` — те же форматы напрямую, без угадывания по
  расширению;
- `Reload` — перечитать текущий файл (архив — распаковать заново);
- `ImageDir`, `HeadingOffset`, `MaxHeadingLevel`, `IncludeToc`, `TocTitle`,
  `IncludeAnnotation`, `IncludeEpigraphs`, `IncludeCover`, `NoteLinks`,
  `InlineImages` — проброс параметров в `TFb2ToHtmlConverter`;
- `Viewer: THtmlViewer` — доступ к движку (шрифты, печать, поиск);
- `Css` / `CssFile` — оформление документа (см. раздел «CSS» ниже);
- `GoToAnchor(Anchor)` — переход к заголовку/сноске по якорю;
- `HandleInternalLink(Src)` — обработка клика по внутренней ссылке; обратные
  ссылки сносок (`#noteref-…`) компонент обрабатывает сам, возвращая читателя
  туда, откуда он пришёл (см. про якоря сносок ниже);
- `Converter` — конвертер последнего документа (`TocEntries`, `Binaries`, …);
- `OnDocumentLoad` — событие после загрузки (его использует дерево заголовков);
- `OnLoadProgress` / `AddLoadProgressListener` — ход загрузки: этап и процент
  0..100 (см. «Прогресс загрузки» ниже); `ProcessMessagesOnLoad` — опционально
  прокачивать сообщения между этапами (по умолчанию выключено);
- `SaveSessionToFile` / `LoadSessionFromFile` и `SessionToJson` / `ApplySession`
  — сохранение имени файла и позиции чтения в JSON (см. «Сохранение позиции
  чтения» ниже).

> **Сноски и якоря.** HtmlViewer неверно определяет Y у **инлайновых** якорей
> (`id` на `<a>`/`<span>` внутри абзаца) — он отдаёт конец документа. Поэтому
> `fb2_html.pas` вешает якорь обратной ссылки на **блок** — абзац с первой
> ссылкой на сноску (`<p id="noteref-nN">`), и обратные ссылки ведут на него:
> блочные якоря движок позиционирует корректно. Дополнительно `TFb2Viewer`
> запоминает точную позицию чтения при клике по ссылке-сноске и возвращает к ней
> при клике по обратной ссылке (`HandleInternalLink`; состояние — `FNoteBackPos`,
> сбрасывается при загрузке книги). Если позиция не запоминалась (читатель ушёл
> в сноски напрямую), возврат выполняет движок по блочному якорю — то есть в
> абзац со ссылкой.

Ключевой метод (запись во временный каталог + `LoadFromFile`):

```pascal
Conv := TFb2ToHtmlConverter.Create(nil, FImageDir, FHeadingOffset,
  FMaxHeadingLevel, FIncludeToc, FTocTitle, FIncludeAnnotation,
  FIncludeEpigraphs, FIncludeCover, FInlineImages, FNoteLinks,
  EffectiveCss);   { последний параметр — CSS (<style> в <head>) }
try
  HtmlPath := Conv.Write(AFileName,
    IncludeTrailingPathDelimiter(FTempDir) + 'book.html');   { HTML + картинки }
finally
  Conv.Free;
end;
FViewer.LoadFromFile(HtmlPath);
```

Внешние ссылки перехватываются через `OnHotSpotClick` и уходят в системный
браузер (`LCLIntf.OpenURL`), а внутренние якоря (`#sec-N`, `#n_1`,
`#noteref-n_1`) отдаются движку — оглавление и двусторонние переходы к сноскам
работают сами.

## CSS

Оформление книги задаётся CSS: `fb2_html.pas` кладёт его в `<style>` внутри
`<head>`, а `THtmlViewer` разбирает этот блок и применяет свойства при
отрисовке (проверено на реальном `test.fb2`: документ с `DEFAULT_CSS` имеет
длину 394 886, без CSS — 408 279).

`TFb2Viewer` даёт два способа подменить оформление:

```pascal
V.Css := 'p { text-indent: 1.2em; } body { font-family: Georgia, serif; }';
V.LoadCssFromFile('C:\themes\sepia.css');   { внешняя тема }
V.LoadCssFromString('p { margin: 0; }');    { то же, что V.Css := ... }
V.ResetCss;                                 { вернуться к DEFAULT_CSS }
```

| Свойство / метод | Что делает |
|---|---|
| `Css: UnicodeString` | CSS-текст (содержимое `<style>`). Пусто (по умолчанию) — используется встроенный `DEFAULT_CSS` из `fb2_html.pas` |
| `CssFile: TFileName` | внешний `.css`-файл (UTF-8/UTF-16 с BOM или без). Если задан и читается — используется **вместо** `Css` |
| `EffectiveCss: UnicodeString` | итоговый CSS: файл → `Css` → `DEFAULT_CSS` |
| `LoadCssFromString(ACss)` | задать текст и перерисовать (отключает `CssFile`) |
| `LoadCssFromFile(AFileName)` | подключить файл и перерисовать (нет файла — исключение; содержимое кэшируется) |
| `ResetCss` | вернуться к `DEFAULT_CSS` |

При смене CSS документ **перерисовывается без повторного чтения и разбора
FB2**: `TFb2ToHtmlConverter.RenderHtml` пересобирает HTML из уже разобранного
дерева (текст, якоря `sec-N`, ссылки сносок и оглавление остаются теми же,
меняется только `<style>`), поэтому `DocumentSerial` не растёт и
`TFb2Outline` не перестраивает дерево, а позиция чтения сохраняется. В
файловом режиме заново пишется и `book.html` во временном каталоге. CSS можно
задать и до открытия книги — он применится при загрузке (`Css` учитывается в
момент создания конвертера).

### Что движок реально применяет

Проверено на `THtmlViewer` 11 (загрузка `LoadFromString`, как это делает
`TFb2Viewer`):

| Работает | Игнорируется |
|---|---|
| селекторы по тегу, классу (`.toc`), id, `p.subtitle`, потомки (`.toc a`, `section.footnote p`), групповые (`h1, h2`) | `max-width` |
| `font-family`, `font-size`, `font-style`, `font-weight`, `line-height` | `text-indent` |
| `margin`, `padding`, `border`, `background`, `color` | `border-radius` |
| `text-align`, `:hover` (в подсказках ссылок), таблицы (`border-collapse`) | `@media`/`@import` — частично |

Поэтому `DEFAULT_CSS` (вёрстка «как в Python-версии») в движке работает не
целиком: `max-width: 42em` и `text-indent` он игнорирует, зато шрифты,
интерлиньяж, отступы блоков и рамки применяются. Если нужен предсказуемый
результат — задайте свой `Css`, опираясь на левую колонку таблицы.

## Загрузка из потока (без временных файлов)

`TFb2Viewer.LoadFromStream(AStream: TStream)` — временный каталог **не
используется**: HTML держится в памяти, а картинки отдаются из `<binary>` через
`OnImageRequest` (потоком, без записи файлов на диск).

```pascal
FS := TFileStream.Create('book.fb2', fmOpenRead or fmShareDenyWrite);
try
  V.LoadFromStream(FS);          { результат тот же, что и у LoadFromFile }
finally
  FS.Free;
end;
```

Под капотом:

- конвертер получил `ConvertStream(AStream)` / `WriteStream(AStream, HtmlPath)`;
- `TFb2ToHtmlConverter.BinaryByFilename('images/cover.jpg')` находит `<binary>`
  по имени файла из `<img src>` (нужно для отдачи картинок из памяти);
- `TFb2Viewer` подписывает `OnImageRequest` и возвращает `TMemoryStream` с
  байтами картинки (поток принадлежит компоненту, HtmlViewer его не
  освобождает — как в официальном демо `Demos/Other Demos/OnStreamRequest`).

Файловый режим (`LoadFromFile`) пишет во временный каталог HTML и **только те
картинки, что реально попали в HTML** (`TFb2ToHtmlConverter.OnlyUsedImages`):
книги с большим числом неиспользуемых `<binary>` не заваливают temp-каталог
(пример — `test.fb2`: 525 бинарников, а ссылка в тексте только на обложку).
`OnImageRequest` в этом режиме снимается.

## Архивы `.fb2.zip`

Многие библиотеки хранят книги «однокнижными» архивами `book.fb2.zip` (внутри
одна запись `.fb2`). `TFb2Viewer` открывает их так же, как обычный FB2:

```pascal
V.FileName := 'C:\Books\Лем Станислав\Солярис.fb2.zip';
```

Под капотом:

- `LoadFromFile` (и установка `FileName`) распознаёт ZIP по расширению и
  вызывает `LoadFromZip`;
- из архива читается **только запись с книгой** (оглавление ZIP читается без
  распаковки остальных файлов, см. `fb2_archive.ReadFb2FromZip`), поэтому
  многокнижный архив не разворачивается в память целиком;
- книга грузится **потоковым** режимом (путь `LoadFromStream`): временный
  каталог не создаётся, картинки отдаются из `<binary>` через `OnImageRequest`;
- `FileName` остаётся **путём к архиву** — по нему работают JSON-сессия чтения
  (`SessionToJson`/`ApplySession`) и слежение `TFb2FileTreeView.FollowViewer`;
- `ZipEntryName` — из какой записи загружена книга (`''` — книга не из архива).

Какую запись брать, решает `fb2_archive.SelectFb2Entry`:

1. запись, имя которой совпадает с именем архива без `.zip`
   (`book.fb2.zip` → `book.fb2`);
2. иначе первая запись с расширением `.fb2`;
3. иначе единственная запись, если у неё нет расширения (`book.zip` → `book`).

Для многокнижного архива (например, архив со всеми книгами автора) запись можно
задать явно:

```pascal
V.ZipEntry := 'sub/second.fb2';   { полное имя или только базовое: 'second.fb2' }
V.FileName := 'C:\Books\Лем Станислав.fb2.zip';
V.ZipEntry := '';                 { дальше — снова автовыбор }
```

Если записи с таким именем нет, или в архиве вообще нет FB2, — исключение
(компонент остаётся с прежним документом). Общие помощники (`IsZipArchive`,
`SelectFb2Entry`, `ReadFb2FromZip`, `TEpubArchive.ListNames`) живут в
`pas/fb2_archive.pas`; тот же модуль читает EPUB в конвертере EPUB → FB2.

> **Карточка книги.** `TFb2MetadataPanel` работает по пути к файлу
> (`FileName`) и читает сам FB2 — архив `.fb2.zip`, EPUB, Markdown и DOCX она
> не открывает и не сохраняет: для правки метаданных передавайте ей обычный
> `.fb2`.

## EPUB, Markdown и DOCX

Читалка открывает не только FB2, но и EPUB, Markdown и DOCX — диспетчеризация
по расширению в `LoadFromFile` (и в свойстве `FileName`):

```pascal
V.FileName := 'C:\Books\Лем Станислав\Солярис.epub';
V.FileName := 'C:\Заметки\конспект.md';
V.FileName := 'C:\Документы\реферат.docx';
```

Как это работает:

- EPUB разбирается `TEpubToFb2Converter` (`epub_to_fb2.pas`), Markdown —
  `TMarkdownToFb2Converter` (`markdown_to_fb2.pas`), DOCX —
  `TDocxToFb2Converter` (`docx_to_fb2.pas`): все три отдают структуры FB2 и
  XML через `TFb2Writer.ToXml` — **в памяти**, без записи файлов;
- Markdown можно показать и без файла — `LoadMarkdownText(AMarkdown,
  AFileName = '')`: текст конвертируется в FB2 в памяти, `AFileName` —
  необязательное имя-источник для свойства `FileName` (сессия чтения,
  слежение дерева). Картинки при этом не подгружаются — у строки нет
  каталога; для файла используйте `LoadFromMarkdown` или `FileName`;
- дальше XML грузится обычным потоковым путём (`LoadStream`), поэтому
  работают оглавление (`TFb2Outline`), сноски, картинки из `<binary>`
  (`OnImageRequest`), CSS (`Css`/`CssFile`) и `ReRender`;
- `FileName` остаётся путём к исходному файлу (`.epub`/`.md`/`.docx`), поэтому
  JSON-сессия чтения, `Reload` (повторная конвертация) и слежение дерева
  (`TFb2FileTreeView.FollowViewer`) работают как с FB2;
- ошибки разбора/конвертации — исключение; текущий документ не меняется.

Что поддерживается:

| Формат | Метаданные | Структура | Прочее |
|---|---|---|---|
| EPUB | `dc:title/creator/language/identifier/date/description/subject` | spine → `body/section`, `h1–h6` → заголовки, оглавление из `nav.xhtml`/`toc.ncx` | обложка, картинки из manifest → `<binary>`, `p/em/strong/a/img/sub/sup/code/blockquote/ul/ol/table/pre/hr` |
| Markdown | `# Заголовок`, `Автор:`, `Жанры:`, `Дата:`, `Язык:` | `#`/`##`/… → секции, списки, цитаты, таблицы, стихи; блоки кода в заборах (тройные обратные кавычки или тильды) → абзац со стилем `pre`; callout'ы Obsidian (`> [!NOTE] Заголовок`) → таблица 1×2 | картинки рядом с `.md` → `<binary>`, инлайн-разметка (`**жирный**` → `<strong>`, `*курсив*` → `<em>`, `~~зачёркнутый~~` → `<del>`, `` `код` `` → `<code>`) |
| DOCX | `docProps/core.xml`: `dc:title/creator/language/description`, дата | абзацы стилей `HeadingN` → секции, таблицы, списки | картинки из `word/media` → `<binary>`, гиперссылки, полужирный/курсив/подчёркивание |

Блоки кода в заборах (```` ``` ```` и `~~~`) сохраняются как есть: конвертер
пишет FB2-абзац `<p style="pre">`, а `fb2_html` отдаёт его как HTML `<pre>` —
движок HtmlViewer сохраняет в нём пробелы и переводы строк (моноширинный
шрифт, отступы не «схлопываются»). Info-string после забора (` ```pascal `)
игнорируется; незакрытый блок продолжается до конца файла.

Callout'ы (выноски) Obsidian — `> [!TYPE] Заголовок` и следующие строки цитаты —
конвертер оформляет таблицей 1×2: первая строка служит заголовком жирным
(`<th><strong>`), вторая хранит текст (`<td>`); строки текста склеиваются через
пробел — в ячейках `td`/`th` по FB2 допустима только inline-разметка. Названия
типов регистронезависимы, понимаются все встроенные типы и их синонимы:

| Тип (`> [!тип]`) | Заголовок по умолчанию | Оформление заголовка |
|---|---|---|
| `note`, `info`, `abstract`, `summary`, `todo` | Примечание, Информация, Кратко, Итог, Сделать | синий (`callout-note`) |
| `tip`, `hint`, `important` | Совет, Подсказка, Важно | бирюзовый (`callout-tip`) |
| `warning`, `caution`, `attention` | Предупреждение, Осторожно, Внимание | жёлтый (`callout-warning`) |
| `error`, `danger`, `failure`, `fail`, `bug` | Ошибка, Опасно, Провал, Провал, Ошибка | красный (`callout-error`) |
| `question`, `help`, `faq` | Вопрос, Справка, Вопросы и ответы | оранжевый (`callout-question`) |
| `success`, `check`, `done` | Успех, Готово, Выполнено | зелёный (`callout-success`) |
| `example` | Пример | сиреневый (`callout-example`) |
| `quote`, `cite` | Цитата | серый (`callout-quote`) |

Свой заголовок после маркера (`> [!TIP] Смотрите сюда`) важнее названия по
умолчанию; неизвестный тип выводится сам с заглавной буквы (`> [!CUSTOM]` →
«Custom») и получает синее оформление. Тип сохраняется в атрибуте `style`
таблицы (`<table style="callout callout-warning">`), а `fb2_html` отдаёт его
CSS-классами — `class="callout"` у таблицы и `class="callout-warning"` у ячейки
заголовка — и красит строку заголовка: светлый фон цвета типа + полоса 4 px
слева (селекторы `table.callout` и `th.callout-<группа>`, поддержаны движком
HtmlViewer). Обычная цитата без маркера остаётся `<cite>` → `<blockquote>`.

Проверить формат можно функциями `IsEpubFile`, `IsMarkdownFile`, `IsDocxFile`
и `IsViewableBookFile` (последняя — «это вообще открывается читалкой»: `.fb2`,
`.zip`, `.epub`, `.md`, `.markdown`, `.docx`). Они же — для фильтров в диалогах
открытия.

> Конвертация синхронная и выполняется до первой отрисовки (как и чтение FB2):
> на очень больших EPUB окно может «задуматься» на доли секунды. Полосу
> прогресса конвертеры не отдают — `OnLoadProgress` показывает этапы
> отрисовки уже готового FB2.

## Готовое приложение (`pas/demo`)

Чтобы не собирать читалку из компонентов вручную, в репозитории лежит готовое
окно — `pas/demo/fb2viewer_app.lpi` (файлы `fb2viewer_app.lpr` и
`fb2viewer_app_main.pas`/`.lfm`). Раскладка ровно как в «Проводнике чтения»:

```
+----------------+---------------------------+---------------------+
| TFb2FileTree-  | TFb2Viewer — FB2, .fb2.zip| TFb2Outline         |
| View           | EPUB, Markdown, DOCX      | (главы книги)       |
| .fb2, .fb2.zip | либо                      | либо                |
| .epub, .md,    | TFb2PdfView — PDF (pdfium)| TFb2PdfOutline      |
| .docx, .pdf    |                           | (закладки PDF)      |
+----------------+---------------------------+---------------------+
   TSplitter ^                                        ^ TSplitter
```

- **Слева** — дерево файлов с маской `DefaultBookFileMask + ';*.pdf'`: видно
  книги всех поддерживаемых форматов и PDF; `FollowViewer` подсвечивает файл,
  открытый читалкой, `QuickSearch` даёт быстрый переход по буквам.
- **В центре** — два просмотрщика в одной панели (`Align = alClient`): для PDF
  виден `TFb2PdfView`, для остальных форматов — `TFb2Viewer`. Переключение
  делает приложение по расширению (`IsPdfFile` / `IsViewableBookFile`), окна не
  пересоздаются.
- **Справа** — оглавление: `TFb2Outline` для книги (главы, подсветка текущей
  при прокрутке) и `TFb2PdfOutline` для PDF (закладки документа).
- **Сплиттеры** — `alLeft` у дерева и `alRight` у оглавления; тянутся в обе
  стороны, `MinSize = 120`, центральная область подстраивается автоматически.
- **Статус-бар** — имя файла, название книги из метаданных, для PDF — «страница
  N из M», там же сообщения об ошибках открытия. `F5` — перечитать файл.

Запуск:

```sh
lazbuild pas/demo/fb2viewer_app.lpi
pas/demo/fb2viewer_app.exe "D:\Книги"          # каталог
pas/demo/fb2viewer_app.exe "D:\Книги\роман.fb2"  # файл (или .pdf)
```

Зависимости заданы в `.lpi` путями к юнитам (`pas`, `thirdparty/PdfiumLib`,
`thirdparty/PdfiumPascal`), поэтому установка пакетов не требуется — нужны
только `LCL` и `FrameViewer09`. Для PDF нужен движок `pdfium.dll` рядом с
`.exe` (или `PdfViewer.PdfiumDllFile`); без него книги открываются, а PDF
показывает причину в статус-баре.

Рядом лежит второе демо — `pas/demo/fb2headingeditor_app.lpi` (редактор
вложенности заголовков на `TFb2HeadingEditor`, см. раздел
[«Редактор вложенности заголовков»](#редактор-вложенности-заголовков-tfb2headingeditor)).

Две тонкости, на которые легко наступить при собственной сборке такой формы:

1. **Порядок выравнивания.** LCL сортирует `alLeft`/`alRight`-контролы по их
   текущим координатам (как дизайнер форм), поэтому `Left`/`Width` нужно задать
   до присваивания `Align` — иначе дерево и сплиттер «поменяются местами».
2. **PDF до появления окна.** `TFb2PdfView` создаёт контрол pdfium при первой
   загрузке, и тому нужен оконный дескриптор: путь из командной строки
   открывается в `FormShow`, а не до `Application.Run`.

## Дерево заголовков (`TFb2Outline`)

`pas/fb2outline.pas` — компонент на `TTreeView`, связанный с `TFb2Viewer`:

```pascal
O := TFb2Outline.Create(Self);
O.Parent := LeftPanel;  O.Align := alClient;
O.Viewer := V;                 { связать с просмотрщиком }
V.FileName := 'book.fb2';      { дерево построится само; выбор узла -> переход }
```

- источник данных — `TFb2ToHtmlConverter.TocEntries` (тот же список
  `level`/`anchor`/`title`, из которого строится `<nav class="toc">`);
  дерево собирается **тем же стековым алгоритмом**, что и `BuildTocTree`
  (родитель записи — ближайший предыдущий заголовок с меньшим `level`),
  поэтому вложенность всегда совпадает с оглавлением в документе — в том
  числе когда у `<body>` нет `<title>` (первая запись идёт с `level = 1`),
  у промежуточной секции нет заголовка (`level` «перепрыгивает» ступень) или
  в книге несколько тел без `<title>`;
- связь — через `TFb2Viewer.AddDocumentLoadListener` (подписчиков может быть
  несколько, см. ниже): после загрузки книги дерево перестраивается
  автоматически. «Новый документ или тот же» подписчик определяет по
  `TFb2Viewer.DocumentSerial` — счётчику, который растёт при каждой загрузке
  (сравнивать указатель `Converter` нельзя: конвертер пересоздаётся, и
  аллокатор может вернуть тот же адрес — тогда новый документ выглядел бы как
  прежний, и дерево не обновилось бы);
- выбор узла вызывает `TFb2Viewer.GoToAnchor('sec-N')`;
- **обратная связь**: при ручной прокрутке текста (колесо, клавиши, полоса
  прокрутки) или переходе по внутренней ссылке дерево подсвечивает текущую
  главу — узел с наибольшей позицией, не выходящей за верхнюю границу области
  чтения (`TrackMargin`, по умолчанию 16 px). Свойства `AutoTrackScroll`
  (по умолчанию `True`) и `TrackMargin`, метод `CurrentIndex`, метод
  `UpdateCurrent` (пересчитать вручную);
- свойство `Visible` переопубликовано (у `TCustomTreeView` оно объявлено
  `public`) — дерево можно скрывать/показывать из инспектора объектов или в
  коде; так же переопубликованы `Align` и `Anchors`.

### Картинки узлов (`TImageList`)

`TImageList` подключается свойством **`Images`** (переопубликовано: у
`TCustomTreeView` `Images`/`StateImages` объявлены только `public`, поэтому в
инспекторе объектов и в `.lfm` их не было). Компонент сам раздаёт картинки
узлам по уровню заголовка:

| Свойство | Что задаёт |
|---|---|
| `Images` | список картинок — «поставщик» для узлов |
| `StateImages` | второй список: маркер текущей главы |
| `AutoImages` (по умолчанию `True`) | раздавать картинки автоматически |
| `BodyImageIndex` | картинка тела книги (level 0), по умолчанию `-1` |
| `ChapterImageIndex` | картинка глав (level 1) |
| `SubchapterImageIndex` | картинка подглав (level ≥ 2) |
| `CurrentImageIndex` | картинка текущей (подсвеченной) главы; `-1` — как у уровня |
| `CurrentStateIndex` | номер картинки-маркера текущей главы в `StateImages` |

```pascal
O.Images := ImageList1;          { TImageList с картинками }
O.BodyImageIndex := 0;           { тело книги }
O.ChapterImageIndex := 1;        { главы }
O.SubchapterImageIndex := 2;     { подглавы }
O.CurrentImageIndex := 3;        { текущая глава }
O.StateImages := ImageList2;     { второй список — маркер }
O.CurrentStateIndex := 1;
```

Детали:

- картинка назначается и в `ImageIndex`, и в `SelectedIndex`: LCL рисует у
  **выделенного** узла именно `SelectedIndex`, а текущая глава выделяется
  программно — иначе её картинка просто исчезала бы;
- при смене текущей главы (прокрутка текста, переход по ссылке, клик по узлу)
  картинки переставляются: прежняя глава получает картинку своего уровня,
  новая — `CurrentImageIndex` (и маркер в `StateImages`);
- индексы по умолчанию `-1` — пока не назначен `Images`, вид дерева не
  меняется (обратная совместимость);
- `AutoImages = False` — индексы не трогаются вовсе: картинки можно задавать
  самому в событиях LCL `OnGetImageIndex` / `OnGetSelectedIndex` (тоже
  переопубликованы; LCL вызывает их при отрисовке каждого узла, и обработчик
  может менять `Node.ImageIndex`/`Node.SelectedIndex`);
- если `Images`/`StateImages` назначаются **после** построения дерева, индексы
  узлов уже проставлены — достаточно вызвать `ApplyImages` (публичный метод),
  чтобы пересобрать картинки и маркеры под новый список.

### Как работает обратная связь

`THtmlViewer` не сообщает о прокрутке колесом, клавишами и программной
прокрутке — событие `OnScroll` есть только у полосы прокрутки. Поэтому
`TFb2Viewer`:

1. отдаёт позицию чтения (`ScrollPosition` — это `VScrollBarPosition`) и
   Y-позицию якоря (`AnchorPosition` — `NameList.Objects[IndexOf(anchor)].YPosition`):
   объект берётся из `NameList` (это `IDNameList` движка) и читается `YPosition`
   — ровно так же, как сам HtmlViewer делает в `PositionTo` при переходе к
   якорю. Важно: публичное `IDControl[]` тут **не подходит** — оно возвращает
   объект только для элементов форм (`TFormControlObj`) и картинок
   (`TImageObj`), а для текстовых якорей (наши `sec-N` у заголовков) всегда
   `nil`;
2. опрашивает позицию таймером (250 мс) и, если она изменилась, уведомляет
   подписчиков `AddScrollListener`; таймер работает **только** когда есть
   загруженный документ и хотя бы один подписчик.

`TFb2Outline` подписывается на это уведомление, кэширует `Y` всех якорей на
документ/раскладку (чтобы не искать их на каждом тике; кэш сбрасывается, когда
меняется высота документа — асинхронная подгрузка картинок или изменение
размера окна), и при изменении позиции выделяет нужный узел. Если документ тот
же (переход по якорю, смена размера шрифта), дерево не перестраивается — только
пересчитываются позиции.

Тонкость с программной подсветкой: LCL `TTreeView` шлёт `OnChange` **отложенно**
— `InternalSelectionChanged` включает таймер (интервал 1 мс), и только потом
`ChangeTimer` вызывает `Change(Node)` → `OnChange`. Поэтому недостаточно
заглушить `OnChange` флагом на время присваивания `Node.Selected` (к моменту
события флаг уже сброшен) — дерево запоминает узел, выделенный программно
(`FIgnoreChange`), и игнорирует ровно его `OnChange`. Без этого после перехода к
сноске (или обратно в текст) вид «прыгал» бы к началу текущей главы.

Навигация выполняется **без перезагрузки документа**: `TFb2Viewer.GoToAnchor`
берёт Y якоря (`AnchorPosition`) и присваивает его `VScrollBarPosition` — это
ровно то, что делает сам HtmlViewer в `PositionTo` (`ScrollTo(YPosition)`),
поэтому позиция совпадает с прежним поведением, но нет повторного разбора и
раскладки (на больших книгах это заметная экономия, а ещё исчезает «мигание»).
Если якоря в разобранном документе нет, остаётся прежний путь — перезагрузка
строки с `'#anchor'` (`LoadFromString(HTML, Path + '#' + Anchor)` → внутренний
`SplitDest`).

## Панель читалки (`TFb2ViewerToolbar`)

`pas/fb2viewertoolbar.pas` — компонент на `TToolBar`, который подключает к
`TFb2Viewer` то, что уже умеет движок, но раньше не было задействовано:
историю переходов, размер шрифта, поиск, буфер обмена и печать. Никаких
дополнительных портов библиотеки для него не нужно.

```pascal
V := TFb2Viewer.Create(Self);
V.Parent := MainPanel;   V.Align := alClient;
T := TFb2ViewerToolbar.Create(Self);
T.Parent := Self;        T.Align := alTop;
T.Viewer := V;                 { кнопки включатся сами после загрузки книги }
V.FileName := 'book.fb2';
```

Что внутри:

| Кнопка / метод | Через что | Примечание |
|---|---|---|
| `◀` `GoBack` / `▶` `GoForward` | `THtmlViewer.HistoryIndex` + `History.Count` | доступность обновляется по `OnHistoryChange` движка |
| `⌂` `GoToTop` | `Position := 0` | прокрутка к началу документа |
| `A−` / `A+` / `A` `ZoomOut/ZoomIn/ZoomReset` | `DefFontSize` + `Font.Size` | после смены размера вызывается `TFb2Viewer.ReRender` (перерисовка без повторного разбора FB2), позиция чтения сохраняется |
| `Найти` `ShowFindDialog` | `TFindDialog` → `FindEx` | встроенный диалог; `frMatchCase`/`frDown` учитываются |
| `Далее` `FindNext` | `FindEx(S, ..., False)` | при новом запросе поиск начинается с начала документа (`CaretPos := 0`) |
| `Копировать` `CopySelection` | `THtmlViewer.CopyToClipboard` | `SelectAllText` — выделить всё |
| `Печать` `PrintDocument` | `TPrintDialog` + `TvwPrinter` | диапазон страниц из диалога, `ppSinglePrint` |
| — `PrintPreview(Prn)` | `THtmlViewer.PrintPreview` + `TMetaFilePrinter` | рендерит страницы в переданный принтер и возвращает их число; **окно** предпросмотра — задача приложения (в HtmlViewer оно реализовано отдельной формой) |

Настройки: `Commands` (набор кнопок `[tcBack, tcForward, …]`), `FontSize`,
`MinFontSize`/`MaxFontSize`/`FontStep`, `SearchText`, `FindDialog`,
`PrintDialog`, событие `OnStateChange` (для статус-бара).

### Подписка на загрузку документа

`TFb2Viewer.OnDocumentLoad` — обычное свойство, и два компонента (дерево и
панель) перекрывали бы его друг другу. Поэтому добавлены
`AddDocumentLoadListener` / `RemoveDocumentLoadListener` — подписчиков может
быть сколько угодно; `TFb2Outline`, `TFb2ViewerToolbar` и `TFb2StatusBar`
используют именно их, так что дерево, панель и статус-бар спокойно работают
вместе.

## Статус-бар (`TFb2StatusBar`)

`pas/fb2statusbar.pas` — компонент на `TStatusBar`; подписывается на те же
события просмотрщика, что и дерево, поэтому значения обновляются и при
ручном чтении, и при переходе по ссылкам.

```pascal
S := TFb2StatusBar.Create(Self);
S.Parent := Self;   S.Align := alBottom;
S.Viewer := V;      { панели обновляются при загрузке книги и прокрутке }
S.ShowProgress := True;   { полоса прогресса по умолчанию скрыта }
```

| Панель | Содержимое | Свойство |
|---|---|---|
| 1 | «Название — Автор» (из `<description>`) | `ShowBook` |
| 2 | текущая глава | `ShowChapter` |
| 3 | «N / M» (номер главы / всего заголовков) | `ShowCounter` |
| 4 | полоса прогресса: при загрузке книги — 0..100 %, после — прогресс чтения | `ShowProgress` |

Панель прогресса (четвёртая) по умолчанию **скрыта** (`ShowProgress = False`):
она занимает место и нужна не всем. Включается `S.ShowProgress := True`.

Ширина панели счётчика не фиксированная: она считается по шрифту самой панели
(`CounterWidth`) под самый длинный счётчик книги — число разрядов `Total`, но не
меньше трёх, с базовым минимумом 110 px. Поэтому «100 / 250» и счётчики в книгах
с тысячами заголовков не обрезаются, а ширина не «дёргается» при переходе с
главы 9 на 10 и с 99 на 100. При смене `Font` (в том числе масштаба экрана)
ширина пересчитывается.

Четвёртая панель рисуется самим компонентом (`psOwnerDraw`): дорожка, заливка
и процент справа. Во время `TFb2Viewer.LoadFromFile` / `LoadFromStream` она
показывает прогресс загрузки (см. ниже), после `lsDone` — прогресс чтения.
Панель перерисовывается через `Invalidate` + `Update`, поэтому полоса видна
даже при синхронной загрузке в главном потоке. `Loading` (только чтение) —
признак того, что сейчас показывается загрузка.

Ширины панелей пересчитываются при изменении размера; `TrackMargin` — тот же
смысл, что у `TFb2Outline.TrackMargin`; `Refresh` — принудительное обновление.

### Прогресс загрузки

`TFb2Viewer` сообщает о начале и этапах загрузки. Подписчиков может быть
несколько (как и у `AddDocumentLoadListener`):

```pascal
procedure TForm1.ViewerProgress(Sender: TObject; Stage: TFb2LoadStage;
  Percent: Integer);
begin
  case Stage of
    lsDone:   Caption := 'Готово';
    lsFailed: Caption := 'Ошибка загрузки';
  else
    Caption := Format('Загрузка: %d %%', [Percent]);
  end;
end;

V.AddLoadProgressListener(@ViewerProgress);
```

Этапы: `lsStarting` (0 %), `lsReading`, `lsParsing`, `lsRendering`,
`lsImages`, `lsLayout` (перед раскладкой в `THtmlViewer`), `lsDone` (100 %) и
`lsFailed`. Проценты монотонны. Событие `OnLoadProgress` — то же самое для
одного обработчика.

Источник процентов — `TFb2ToHtmlConverter.OnProgress` (`0..100`, без GUI):
0 — старт, 40 — XML прочитан и разобран DOM, 50 — структуры FB2 готовы,
50..75 — отрисовка секций (шаг зависит от их числа), 80 — HTML собран,
80..100 — выгрузка `<binary>` в `SaveImages`. `TFb2Viewer` отображает этот
диапазон в первые 90 % загрузки, оставляя 10 % на запись HTML и раскладку.

`ProcessMessagesOnLoad` (по умолчанию `False`) позволяет вызывать
`Application.ProcessMessages` между этапами — окно остаётся отзывчивым, но
появляется риск реентерабельности (повторный `LoadFromFile` игнорируется,
пока идёт текущая загрузка). Статус-бару это не нужно: он перерисовывается
сам через `Update`.

### Сохранение позиции чтения (JSON)

`TFb2Viewer` умеет сохранять имя просматриваемого файла и позицию чтения в
JSON и применять их обратно:

```pascal
procedure TForm1.FormCreate(Sender: TObject);
begin
  try
    V.LoadSessionFromFile('reader-session.json');
  except
    on E: Exception do
    begin
      { первого запуска файла ещё нет — это нормально }
    end;
  end;
end;

procedure TForm1.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  V.SaveSessionToFile('reader-session.json');
end;
```

| Метод | Назначение |
|---|---|
| `SaveSessionToFile(FileName)` | записать состояние в JSON-файл (UTF-8 без BOM, каталог создаётся) |
| `LoadSessionFromFile(FileName)` | прочитать JSON, загрузить книгу (если она другая) и восстановить позицию |
| `SessionToJson: UnicodeString` | состояние строкой — удобно хранить в конфиге приложения |
| `ApplySession(AJson)` | применить состояние из строки |

Формат (лишние поля игнорируются, отсутствующие считаются нулевыми):

```json
{
  "version": 1,
  "file": "C:\\Books\\book.fb2",
  "position": 68234,
  "scroll_range": 136468,
  "percent": 50,
  "anchor": "sec-185",
  "anchor_offset": 71
}
```

`position` — абсолютная позиция `VScrollBarPosition`, `scroll_range` — высота
документа на момент сохранения, `percent` — процент прочитанного. Если при
восстановлении диапазон изменился не более чем на 20 %, используется
абсолютная позиция; иначе — процент. Дополнительно сохраняется якорь текущей
главы (`anchor`) и смещение от него (`anchor_offset`) — это самый устойчивый
вариант при смене размера окна, шрифта или асинхронной догрузке картинок.

Если раскладка после загрузки ещё не готова (`VScrollBarRange = 0`), позиция
восстанавливается отложенно: таймер опроса пробует снова до ~10 секунд.
Ручной переход (`GoToAnchor`, клик по внутренней ссылке) отменяет отложенное
восстановление. Если поле `file` пустое, позиция применяется к уже открытому
документу. Ошибки разбора JSON и загрузки книги выбрасываются исключением.
Для книги, загруженной через `LoadFromStream`, имя файла неизвестно, поэтому
в JSON будет пустое `file` (восстанавливается только позиция текущего
документа).

## Карточка книги (`TFb2MetadataPanel`)

`pas/fb2metadatapanel.pas` — панель-редактор `<description>`: показывает
метаданные книги и записывает правки обратно в FB2 через `fb2_writer`
(порты модулей не нужны — `fb2_parser`/`fb2_writer`/`fb2_genres` уже есть).

```pascal
M := TFb2MetadataPanel.Create(Self);
M.Parent := LeftPanel;   M.Align := alClient;
M.FileName := 'book.fb2';       { загрузка и заполнение полей }
... правки в полях ...
M.SaveToFile;                   { запись (по умолчанию — в исходный файл) }
if M.Modified then ...;         { есть несохранённые правки }
```

Что редактируется:

- **название** (`<book-title>`), **дата** (`<date>`), **язык** (`<lang>`),
  **ключевые слова** (`<keywords>`);
- **авторы**: список + поля «Имя / Отчество / Фамилия / Псевдоним» и кнопки
  «Добавить / Заменить / Удалить»;
- **жанры**: список текущих + выпадающий список всех 110 жанров из
  `fb2_genres.pas` (можно и ввести код или название вручную);
- **аннотация**: многострочное поле, один абзац на строку (при записи каждой
  непустой строке соответствует `<p>` внутри `<annotation>`);
- **идентификатор и версия** из `document-info`;
- **обложка**: превью из `<binary>` + кнопка «Убрать обложку».

Кнопки панели: «Открыть…», «Сохранить», «Сохранить как…», «Отменить»
(перечитать файл). Свойства: `FileName`, `ShowButtons`, `OnModifiedChange`,
`Book`, `Modified`; методы: `LoadFromFile`, `SaveToFile`, `Revert`,
`ApplyToBook`, `Refresh`.

Два важных момента:

1. **Правки применяются к структуре сразу** — при каждом изменении поля
   (метод `Changed` → `ApplyToBook`), а `SaveToFile` только пишет файл.
   Поэтому изменения, сделанные приложением напрямую в `Book`, не затираются
   при сохранении.
2. **Текст и `<binary>` сохраняются как есть**, правится только описательная
   часть; но файл перезаписывается целиком средствами `fb2_writer`, поэтому
   форматирование исходного файла может измениться (отступы, порядок
   атрибутов) — это ожидаемо.

## Редактор вложенности заголовков (`TFb2HeadingEditor`)

`pas/fb2headingeditor.pas` — визуальный компонент на основе `TTreeView` для
исправления перепутанной вложенности глав (например, когда «Глава 1» случайно
оказалась подразделом «Введения»). Показывает структуру книги: тела `<body>` —
корневые узлы, секции `<section>` — вложенные узлы; заголовок берётся из
`<title>`, у секции без заголовка подпись «(без заголовка)».

```pascal
E := TFb2HeadingEditor.Create(Self);
E.Parent := Self;   E.Align := alClient;
E.FileName := 'book.fb2';   { загрузка и построение дерева }
{ выбрать узел, затем: }
E.IndentSelected;           { → вложить в предыдущий заголовок того же уровня }
E.OutdentSelected;          { ← вынести на уровень выше (после родителя) }
E.SaveToFile;               { запись (по умолчанию — в исходный файл) }
if E.Modified then ...;     { есть несохранённые правки }
```

Как работает:

- **→ (вложить)**: выбранная секция со всем поддеревом становится последним
  ребёнком предыдущего узла того же уровня. Недоступно для первого ребёнка
  (нет предыдущего заголовка) и для корневого узла тела.
- **← (вынести)**: секция выносится из родительской секции на её уровень и
  вставляется сразу после родителя; оставшиеся подсекции родителя остаются
  его детьми. Недоступно для заголовков верхнего уровня.
- дерево и структура `TFictionBook` меняются синхронно: секция переносится
  между `Body.Sections` / `Section.Sections` и узлами дерева
  (`TTreeNode.MoveTo`), поэтому сохранение через `fb2_writer` пишет ровно то,
  что видно в дереве; описание, тела, `<binary>` и `<stylesheet>` сохраняются.
- кнопки панели: «Открыть…», «←», «→», «Сохранить», «Сохранить как…»,
  «Отменить» (перечитать файл). В дереве те же операции доступны с клавиатуры:
  `Ctrl+←` / `Ctrl+→` (обычные стрелки по-прежнему сворачивают/разворачивают
  узлы). Кнопки `←`/`→` неактивны, когда перенос невозможен; причина
  показывается в строке состояния.

Свойства: `FileName`, `ShowButtons`, `Modified`, `Book`, `Tree`,
`OnModifiedChange`. Методы: `LoadFromFile`, `SaveToFile` (возвращают `Boolean`),
`Revert`, `Rebuild`, `IndentSelected`, `OutdentSelected`,
`CanIndentSelected`, `CanOutdentSelected`.

Особенность XSD FB2: если у секции есть и текст, и подсекции, `fb2_writer`
оборачивает текст в анонимную вложенную `<section>` (как и Python-версия).
Поэтому после сохранения и повторного чтения такая обёртка видна в дереве как
секция «(без заголовка)» — это нормально и не ломает структуру.

Готовое окно — **`pas/demo/fb2headingeditor_app.lpi`**: компонент на всю
клиентскую область (со своей панелью кнопок), кнопка «Пример» (создаёт во
временном каталоге учебную книгу с перепутанной вложенностью глав и открывает
её), флажок `ShowButtons`, статус-бар с автором/названием книги и числом
заголовков, `F5` — `Revert`; путь к книге можно передать аргументом командной
строки. Сборка и описание — в [`pas/demo/README.md`](../pas/demo/README.md).

## Переименование книг (`TFb2RenameList`)

`pas/fb2renamelist.pas` — предпросмотр переименования «было → станет» поверх
`fb2_renamer`/`fb2_group_renamer` (порты не нужны — модули уже есть). На диске
ничего не меняется, пока не нажата кнопка «Переименовать».

```pascal
R := TFb2RenameList.Create(Self);
R.Parent := Self;   R.Align := alClient;
R.StartDir := 'C:\Books';
R.Template := '$Al - $Tt';      { шаблон имени, см. fb2_renamer }
R.OutDir := '$Al';              { необязательный подкаталог }
R.Recursive := True;
R.BuildPreview;                 { таблица «Было» → «Станет» + «Примечание» }
R.RenameAll;                    { выполнить; результат — в строке состояния }
```

Как это работает:

- предпросмотр обходит **тот же набор файлов**, что и
  `TFB2GroupRenamer.RenameAll` (`ListFiles`/`ListFilesRecursive`, маска
  `*.fb2`), и для каждого создаёт `TFB2Renamer` — то есть в таблице показано
  ровно то имя, которое получится на диске;
- файлы, которые прочитать нельзя (нет `<title-info>` и т. п.), попадают в
  таблицу с причиной в колонке «Примечание» и пропускаются при переименовании;
- «Переименовать» вызывает `TFB2Renamer.Rename` по каждому файлу; ошибка
  отдельного файла не прерывает обработку (как в групповом переименователе).

Свойства: `StartDir`, `Template`, `OutDir`, `Recursive`, `OnRenamed`. Методы:
`BuildPreview` (возвращает число готовых к переименованию), `RenameAll`
(возвращает число переименованных), `PreviewCount`, `PreviewErrors`,
`EntryAt` (запись `TFb2RenameEntry`: `OldPath`/`NewName`/`NewPath`/`Error`).

Доступные в шаблоне параметры — `$AL $AF $AM`, `$Al $Af $Am`, `$al $af $am`,
`$F $M`, `$T $t $Tt`, `$S $SN` (подробно — в `fb2_renamer.pas`).

## Дерево файлов FB2 (`TFb2FileTreeView`)

`pas/fb2filetreeview.pas` — наследник `TShellTreeView` (unit `ShellCtrls`,
входит в LCL), который показывает книги, которые открывает читалка: FB2,
«однокнижные» архивы `.fb2.zip`, EPUB, Markdown и DOCX (и каталоги, чтобы по
ним перемещаться):

```pascal
T := TFb2FileTreeView.Create(Self);
T.Parent := LeftPanel;   T.Align := alClient;
T.Root := 'C:\Books';              { '' — вся файловая система }
T.FileMask := DefaultBookFileMask;   { по умолчанию уже так }
T.HideEmptyDirs := True;           { каталоги без книг не показывать }
T.Viewer := Viewer;                { книга откроется по двойному щелчку / Enter }
T.OnChange := @FileTreeChanged;
...
if T.SelectedFilePath <> '' then   { полный путь выбранного файла }
  StatusBar.Caption := T.SelectedFilePath;
...
T.SelectFile('C:\Books\Лем\Солярис.epub');   { раскрыть и выделить книгу }
T.QuickSearch := True;             { быстрый переход по буквам — по умолчанию так }
```

- `FileMask` — маска файлов; несколько шаблонов через `;`. По умолчанию
  `DefaultBookFileMask = '*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx'` —
  всё, что открывает читалка (только FB2 — `DefaultFb2FileMask =
  '*.fb2;*.fb2.zip'`). Маска Markdown вынесена в константу
  `MarkdownFileMask = '*.md;*.markdown'` — её можно добавить к своей маске
  (`FileMask := '*.mybook;' + MarkdownFileMask`);
  регистр не важен (`*.FB2` тоже подойдёт);
- `Viewer` — связанная читалка `TFb2Viewer`: при `AutoOpen = True` (по
  умолчанию) выбранная книга открывается **по двойному щелчку мышью или по
  Enter** (одиночное выделение книгу не открывает). События `OnDblClick` и
  `OnKeyDown` при этом работают как обычно: ваш `OnKeyDown` вызывается первым
  и может «съесть» клавишу (`Key := 0`) — тогда открытия не будет;
- `OpenSelectedFile` — открыть выделенный файл в `Viewer` вручную (например,
  по кнопке или пункту меню); `False` — читалка не задана, ничего не выделено
  или выделен каталог;
- `SelectedFilePath` — полный путь выбранного файла (`''`, если выбран
  каталог или ничего не выбрано);
- `HideEmptyDirs` (по умолчанию `False`) — не показывать каталоги, в которых
  нет ни одного подходящего файла ни прямо, ни в подкаталогах. Результаты
  сканирования кэшируются: после изменения содержимого каталогов на диске
  вызывайте `ClearDirCache` (смена `FileMask`/`HideEmptyDirs` сбрасывает кэш
  сама);
- `HideEmptyDirsScanLimit` (по умолчанию `100000`, `0` — без ограничения) —
  сколько элементов разрешено просмотреть при такой проверке. Когда бюджет
  исчерпан, каталоги считаются непустыми (дерево ведёт себя как при
  `HideEmptyDirs = False`) — так приложение не «зависает» на гигантских
  деревьях. По символическим ссылкам/junction'ам обход не идёт (на Windows их
  циклы вида `Application Data` раздувают его в разы) — такой каталог тоже
  считается непустым. **Если `Root` указывает на огромное дерево (например,
  `C:\` или диск целиком), `HideEmptyDirs` лучше выключить** либо задать
  `Root` по библиотеке: иначе первый же обход может надолго занять UI;
- `SelectFile(путь)` — раскрыть дерево до файла и выделить его (для каталога —
  просто перейти в него); `False` — пути нет или файл отсеян маской. Удобно,
  чтобы открыть текущую книгу при старте приложения;
- каталоги показываются всегда (иначе до файлов не добраться); скрытые
  элементы — по унаследованному `ObjectTypes`; `Root`, `Path`, `OnChange`,
  `Visible` (переопубликовано явно) и прочее наследуются от `TShellTreeView`;
- `OnAddItem` работает как обычно: пользовательский обработчик вызывается
  **после** фильтра по маске и может дополнительно запретить элемент
  (`CanAdd := False`);
- **быстрый переход по буквам** (`QuickSearch`, по умолчанию включён): когда
  дерево в фокусе, набранные символы накапливаются в префикс и выделяют
  следующий **видимый** узел, имя которого начинается с этого префикса
  (регистр не важен, кириллица работает). Пауза больше `QuickSearchTimeout`
  (по умолчанию `1000` мс, минимум `100`) сбрасывает набранное, `Backspace`
  убирает последний символ, `Esc` сбрасывает целиком; повторное нажатие той же
  буквы перебирает совпадения (как в Проводнике), а если по полному префиксу
  ничего нет — поиск начинается с последнего символа. Уход фокуса, `Enter`
  (открытие книги) и перестройка дерева (`FileMask`/`HideEmptyDirs`) префикс
  тоже сбрасывают. Программный поиск — `SelectByPrefix(префикс,
  IncludeCurrent)`, сброс — `ResetQuickSearch`, набранный префикс —
  `QuickSearchText` (удобно показывать в статус-баре). Символы поглощаются
  компонентом (`UTF8Key`): ваш `OnUTF8KeyPress` вызывается первым и может
  «съесть» ввод.

Как это устроено: у `TShellTreeView` единственная точка фильтрации — событие
`OnAddItem` (`DoAddItem`/`PopulateTreeNodeWithFiles` не виртуальны), поэтому
компонент сам подписывается на него, хранит пользовательский обработчик
отдельно и вызывает его из своего фильтра. Заодно конструктор включает
`ObjectTypes := [otFolders, otNonFolders]` — по умолчанию `TShellTreeView`
показывает только каталоги. Для `HideEmptyDirs` каталог проверяется
рекурсивным обходом; вердикт «пусто / не пусто» запоминается, поэтому каждый
каталог сканируется один раз за проход, а объём обхода ограничен бюджетом
`HideEmptyDirsScanLimit`. При исчерпании бюджета (или на глубине больше 64,
или при встрече junction'а) каталог считается непустым — лучше показать
лишний каталог, чем подвесить приложение.

## Список файлов FB2 (`TFb2FileListView`)

`pas/fb2filelistview.pas` — парный компонент на `TShellListView`: показывает
файлы каталога, отсеивая всё, что не подходит под маску. По умолчанию маска —
`DefaultBookFileMask = '*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx'` (всё,
что открывает читалка), как у дерева:

```pascal
L := TFb2FileListView.Create(Self);
L.Parent := RightPanel;   L.Align := alClient;
L.Path := 'C:\Books';              { синоним унаследованного Root }
L.ShellTreeView := FileTree;       { необязательно: следовать за деревом }
L.MultiSelect := True;
L.OnSelectItem := @FileSelected;
...
if L.SelectedFilePath <> '' then   { первый выделенный файл }
  Viewer.FileName := L.SelectedFilePath;
```

- `Mask` (унаследовано) — маска файлов; по умолчанию, как у дерева,
  `DefaultBookFileMask` (FB2, `.fb2.zip`, EPUB, Markdown, DOCX); маска
  Markdown — константа `MarkdownFileMask = '*.md;*.markdown'`; несколько
  шаблонов через `;`;
- `Path` — каталог, содержимое которого показывается (синоним `Root` — для
  единообразия с `TFb2FileTreeView`);
- `SelectedFilePath` — полный путь выделенного файла; `SelectedFilePaths(список)`
  — все выделенные файлы (нужен `MultiSelect := True`);
- `ShellTreeView` — связь с деревом: список следует за выделением в дереве
  (при выборе файла показывается его каталог). Механизм штатный, из
  `TShellListView`.

Каталоги список не показывает (`ObjectTypes` по умолчанию `[otNonFolders]`).

## Подводные камни

| Тема | Что учесть |
|---|---|
| **Кодировка** | Движок Unicode/UTF-8, наш HTML — UTF-8 с `<meta charset="utf-8">`, так что при `LoadFromFile` вопросов нет. При `LoadFromString` строка должна быть в ожидаемом типе (`ThtString`) |
| **Кодировка строк LCL** | На русской Windows `DefaultSystemCodePage = 1251`, а строки LCL (`Caption`, `Text`, `Items`) — UTF-8. Неявная конверсия `UnicodeString → AnsiString` испортила бы кириллицу, поэтому в компонентах везде явные `UTF8Encode`/`UTF8ToString` (и `UTF8ToSys` для путей, которые уходят в RTL/конвертер) |
| **CSS** | Движок применяет лишь часть CSS: селекторы (тег/класс/id/потомки/группы), шрифты, интерлиньяж, отступы, рамки — работают; `max-width`, `text-indent`, `border-radius` — игнорируются (таблица — в разделе «CSS»). `TFb2Viewer` отдаёт движку `Css`/`CssFile` и при их смене пересобирает HTML из уже разобранного FB2 (`RenderHtml`) — без повторного чтения книги |
| **Картинки** | `InlineImages = True` (data-URI) движок **поддерживает** — `data:image/…;base64,` декодируется в `THtmlDocument.GetTheBase64` (HTMLSubs.pas), режим рабочий; минус — HTML раздувается base64. По умолчанию (False) картинки выгружаются на диск в `ImageDir`, пути относительные от каталога HTML-файла |
| **Неиспользуемые `<binary>`** | Бывает, что `<binary>` в файле есть, а ссылок на них в тексте нет (пример — `test.fb2`: 525 бинарников, `<image>` только для обложки). `TFb2Viewer` пишет на диск лишь фактически используемые картинки (`OnlyUsedImages := True`); сам конвертер по умолчанию выгружает все `<binary>` (как `save_binaries` в Python) |
| **Якоря / TOC / сноски** | Внутренние ссылки работают штатно; `OnHotSpotClick` нужен только для перехвата (например, внешних ссылок) |
| **Временные файлы** | Нужен жизненный цикл temp-каталога (в компоненте — `ClearTempDir`) |
| **Поток** | `Convert/Write` синхронны и CPU-bound; для толстых книг — в отдельном потоке, `LoadFromFile` — в главном |
| **Свойства на этапе дизайна** | `TFb2Viewer`/`TFb2Outline` унаследованы от «Custom»-базовых классов (`TCustomPanel`/`TCustomTreeView`), у которых `Align`/`Anchors`/`Visible` — только `public`. В компонентах они переопубликованы (`published`), поэтому видны в инспекторе объектов (у `TFb2Outline` — в т. ч. `Visible`, чтобы скрывать/показывать дерево, и `Images`/`StateImages`/`OnGetImageIndex`/`OnGetSelectedIndex` — поставщики картинок для узлов, см. «Картинки узлов»; у `TFb2FileTreeView` `Visible` и так наследуется `published` от `TShellTreeView`); остальные унаследованные свойства (например, `Caption`, `Color`, `PopupMenu`) остаются `public` и задаются только в коде |

## Итог

**Технически и архитектурно — да.** `fb2_html.pas` закрывает всю работу с FB2,
а `THtmlViewer` даёт готовый рендеринг, навигацию по якорям и печать. Главные
грабли — урезанный CSS (что именно поддерживается — в разделе «CSS» выше) и
(при загрузке «в память») тип строки; при подходе
через временный файл (`LoadFromFile`) оба обходятся.

> Замечание: `pas/fb2viewer.pas`, `pas/fb2outline.pas`,
> `pas/fb2viewertoolbar.pas`, `pas/fb2statusbar.pas`,
> `pas/fb2metadatapanel.pas`, `pas/fb2renamelist.pas`,
> `pas/fb2filetreeview.pas`, `pas/fb2filelistview.pas` и `pas/fb2viewer_reg.pas`
> собраны в **пакет `pas/pyfb2viewer.lpk`** (тип RunAndDesignTime; вкладка
> «FB2»; файл `pyfb2viewer.pas` — служебный, его генерирует Lazarus). Это
> GUI-модули: они не входят в состав библиотечных `.pas` и не собираются одним
> `fpc`/`make` — их подключают в Lazarus, установив пакет (который, в свою
> очередь, требует пакеты HtmlViewer `FrameViewer09` и `printer4lazarus`).
>
> Пакет проверен сборкой: `lazbuild pas/pyfb2viewer.lpk` компилирует все
> юниты без ошибок (`fb2_structures`, `fb2_parser`, `fb2_html`, `fb2viewer`,
> `fb2outline`, `fb2viewertoolbar`, `fb2statusbar`, `fb2metadatapanel`,
> `fb2renamelist`, `fb2filetreeview`, `fb2filelistview`, `fb2viewer_reg`).
