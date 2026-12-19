# FB2 — версия на FreePascal

Порт Python-модулей библиотеки **pyFB2** на FreePascal. Разбор и сборка XML
выполняются через **fcl-xml** (DOM), входящую в стандартную поставку
FreePascal, — внешних зависимостей нет.

> **Статус: частичный порт.** Портированы базовые модули (структуры, парсер,
> writer, markdown и Markdown → HTML), конвертер HTML, а также библиотечные
> утилиты (иерархия исключений, сканеры кодировок и авторов, перекодировка,
> переименование).
> Валидатор, нормализатор, индекс и конвертеры Python-версии пока не
> портированы — см. матрицу ниже.

## Состав

| Файл                  | Соответствие в Python  | Статус | Назначение |
|-----------------------|------------------------|--------|----------------------------------------------|
| `fb2_structures.pas`  | `fb2_structures.py`    | готов  | структуры данных (классы/перечисления)       |
| `fb2_parser.pas`      | `fb2_parser.py`        | готов  | разбор FB2 в структуры, идентификаторы глав  |
| `fb2_writer.pas`      | `fb2_writer.py`        | готов  | **сборка FB2 из структур (round-trip, lossless)**; Python-writer приведён к паритету по известной схеме и inline-passthrough |
| `fb2_clone.pas`       | — (инфраструктура)     | готов  | глубокая копия структур (undo/redo, split/merge, passthrough) |
| `fb2_inline.pas`      | — (редактор)           | готов  | inline-содержимое: плоский текст, правка по диапазонам, `InlineNodeAt` |
| `fb2_edit.pas`        | — (редактор)           | готов (M1–M4) | `TFb2Document`: команды, undo/redo, валидация, `ToXml`/`ApplyXml`, поиск/замена, `NewBook`, обложка/inline-картинка, блоки/секции/контейнеры/сноски/картинки, пакетные транзакции |
| `fb2blocklist.pas`    | — (редактор, GUI)      | готов (M2–M4) | виртуализированный список блоков секции (пул видов, распорный spacer), рендер inline-разметки, in-place `TMemo`, стили по выделению, drag&drop блоков, inline-картинка под курсором, сводки сложных блоков |
| `fb2blockeditors.pas` | — (редактор, GUI)      | готов (M3–M4) | диалоги cite/epigraph (вложенные poem/table/cite), poem (эпиграфы/подзаголовок строфы), table (`TStringGrid`), image, обложка |
| `fb2bookeditor.pas`   | — (редактор, GUI)      | готов (M2–M4) | `TFb2BookEditor`: структура/секции + drag&drop, блоки, поиск/замена, исходник XML (SynEdit), предпросмотр с якорями/«только секция»/синхронизацией, обложка, описание, команды блоков/секций, новая книга |
| `fb2_markdown.pas`    | `fb2_to_markdown.py`   | готов  | экспорт в Markdown + выгрузка изображений    |
| `fb2_images.pas`      | `fb2_images.py`        | готов  | тип/размеры изображений (для конвертеров)    |
| `fb2_to_txt.pas`      | `fb2_to_txt.py`        | готов  | экспорт в обычный текст (TXT)                |
| `fb2_to_epub.pas`     | `fb2_to_epub.py`       | готов  | EPUB 2.0/3.0 (ZIP: OPF, NCX, nav, XHTML)     |
| `epub_to_fb2.pas`     | `epub_to_fb2.py`       | готов  | EPUB → FB2 (OPF, spine, XHTML → структуры)   |
| `fb2_archive.pas`     | — (`zipfile`)          | готов  | чтение ZIP (EPUB, `.fb2.zip`) в память (TUnZipper) |
| `fb2_genres.pas`      | `resources/genres.json` | готов | справочник жанров FictionBook (110)         |
| `fb2_html.pas`        | `fb2_to_html.py`       | готов  | экспорт в HTML (TOC, сноски) + изображения   |
| `fb2_errors.pas`      | `fb2_errors.py`        | готов  | единая иерархия исключений (`EFb2Error`)     |
| `fb2_files.pas`       | — (инфраструктура)     | готов  | обход каталогов, чтение/запись файлов        |
| `fb2_encoding_scanner.pas` | `fb2_encoding_scanner.py` | готов | поиск каталогов с разными кодировками   |
| `fb2_author_scanner.pas`   | `fb2_author_scanner.py`   | готов | поиск каталогов с разными авторами      |
| `fb2_transcoder.pas`  | `fb2_transcoder.py`    | готов  | перекодировка FB2 в UTF-8                    |
| `fb2_renamer.pas`     | `fb2_renamer.py`       | готов  | переименование файла по шаблону              |
| `fb2_group_renamer.pas` | `fb2_group_renamer.py` | готов | групповое переименование                     |
| `fb2_index.pas`       | `fb2_index.py`         | готов  | SQLite-индекс библиотеки, поиск (FTS5, BM25) |
| `fb2_split_merge.pas` | `fb2_split_merge.py`   | готов  | разбиение книги на части и слияние книг      |
| `fb2_normalizer.pas`  | `fb2_normalizer.py`    | готов  | нормализация и авто-исправление FB2          |
| `fb2parser_cli.pas`   | `main()` в парсере     | готов  | CLI: метаданные и дерево заголовков          |
| `fb2markdown_cli.pas` | `main()` в markdown    | готов  | CLI: конвертация в `.md`                     |
| `fb2writer_cli.pas`   | `main()` в writer      | готов  | CLI: round-trip FB2 → структуры → FB2        |
| `fb2html_cli.pas`     | `main()` в `fb2_to_html` | готов | CLI: конвертация в `.html`                   |
| `fb2index_cli.pas`    | `main()` в `fb2_index` | готов  | CLI: build/stats/authors/search/find/dups    |
| `fb2splitmerge_cli.pas` | `main()` в `fb2_split_merge` | готов | CLI: split/merge                     |
| `fb2normalizer_cli.pas` | `main()` в `fb2_normalizer` | готов | CLI: нормализация файла/каталога     |
| `fb2txt_cli.pas`      | `main()` в `fb2_to_txt` | готов | CLI: экспорт в TXT                  |
| `fb2epub_cli.pas`     | `main()` в `fb2_to_epub` | готов | CLI: конвертация в `.epub`          |
| `fb2fromepub_cli.pas` | `main()` в `epub_to_fb2` | готов | CLI: конвертация из `.epub`         |
| `fb2_to_fb3.pas`      | `fb2_to_fb3.py`        | готов  | FB3-контейнер (ZIP: OPC, description, body)  |
| `fb3_to_fb2.pas`      | `fb3_to_fb2.py`        | готов  | FB3 → FB2 (OPC, description, body)           |
| `fb2tofb3_cli.pas`    | `main()` в `fb2_to_fb3` | готов | CLI: конвертация в `.fb3`           |
| `fb3tofb2_cli.pas`    | `main()` в `fb3_to_fb2` | готов | CLI: конвертация из `.fb3`          |
| `fb2_to_docx.pas`     | `fb2_to_docx.py`       | готов  | DOCX (OOXML: document.xml, styles.xml)       |
| `docx_to_fb2.pas`     | `docx_to_fb2.py`       | готов  | DOCX → FB2 (OOXML, HeadingN, таблицы)        |
| `fb2todocx_cli.pas`   | `main()` в `fb2_to_docx` | готов | CLI: конвертация в `.docx`          |
| `docxtofb2_cli.pas`   | `main()` в `docx_to_fb2` | готов | CLI: конвертация из `.docx`         |
| `fb2_to_odt.pas`      | `fb2_to_odt.py`        | готов  | ODT (OpenDocument 1.2: content/styles/meta)  |
| `odt_to_fb2.pas`      | `odt_to_fb2.py`        | готов  | ODT → FB2 (content.xml, стили, таблицы)      |
| `fb2toodt_cli.pas`    | `main()` в `fb2_to_odt` | готов | CLI: конвертация в `.odt`           |
| `odttofb2_cli.pas`    | `main()` в `odt_to_fb2` | готов | CLI: конвертация из `.odt`          |
| `html_to_fb2.pas`     | `html_to_fb2.py`       | готов  | HTML → FB2 (парсер HTML, стили, картинки)    |
| `htmltofb2_cli.pas`   | `main()` в `html_to_fb2` | готов | CLI: конвертация из `.html`         |
| `fb2_to_mobi.pas`     | `fb2_to_mobi.py`       | готов  | MOBI (PalmDB, PalmDOC, MOBI/EXTH)            |
| `mobi_to_fb2.pas`     | `mobi_to_fb2.py`       | готов  | MOBI → FB2 (PalmDB, PalmDOC, EXTH, HTML)     |
| `fb2tomobi_cli.pas`   | `main()` в `fb2_to_mobi` | готов | CLI: конвертация в `.mobi`          |
| `mobitofb2_cli.pas`   | `main()` в `mobi_to_fb2` | готов | CLI: конвертация из `.mobi`         |
| `markdown_to_fb2.pas` | `markdown_to_fb2.py`   | готов  | Markdown → FB2 (заголовки, метаданные, разметка, callout'ы Obsidian) |
| `markdowntofb2_cli.pas` | `main()` в `markdown_to_fb2` | готов | CLI: конвертация из `.md`      |
| `markdown_to_html.pas` | `markdown_to_html.py` | готов | Markdown → HTML (оглавление, выноски, блоки кода, картинки) |
| `markdowntohtml_cli.pas` | `main()` в `markdown_to_html` | готов | CLI: конвертация из `.md` в `.html` |
| `Makefile`, `build_pascal.bat` | —             | готов  | сборка                                       |

## Чего в порте пока нет

| Модуль Python | Что делает |
|---|---|
| `fb2_validator.py` | валидация по XSD |
| `fb2_to_pdf.py`, `pdf_to_fb2.py` | PDF (нужны reportlab/pypdf) |
| `fb2_web_metadata.py` | обложки/аннотации из Open Library, Google Books, FantLab |
| `fb2_wiki.py` | статья об авторе |

Предлагаемый порядок дальнейшей синхронизации: `fb2_web_metadata`,
`fb2_wiki`. PDF-конвертеры (`fb2_to_pdf`, `pdf_to_fb2`) зависят от сторонних
библиотек (reportlab/pypdf). Для **записи** PDF внешний движок не нужен: в
поставке FPC есть пакет `fcl-pdf` (юнит `fppdf` — страницы, канва, шрифты
TrueType, картинки), так что `fb2_to_pdf` реализуем штатными средствами. Для
**чтения** PDF нужен разбор формата — его даёт движок pdfium: просмотр уже
реализован компонентом `TFb2PdfView` (раздел «Опциональный компонент
просмотра PDF»), а текст доступен через `TPdfDocument`/`TPdfPage`.

`fb2_validator.py` (валидация по XSD) — отдельный случай: в fcl-xml нет
XSD-валидатора, поэтому порт потребует внешней библиотеки либо собственной
проверки схемы.

## Сборка

```sh
# Linux/macOS
make

# Windows
build_pascal.bat
```

Либо вручную:

```sh
fpc -Mobjfpc -Sh -O2 fb2parser_cli.pas
fpc -Mobjfpc -Sh -O2 fb2markdown_cli.pas
fpc -Mobjfpc -Sh -O2 fb2writer_cli.pas
fpc -Mobjfpc -Sh -O2 fb2html_cli.pas
```

## Запуск

```sh
# метаданные + дерево заголовков (+ сохранение картинок в каталог)
fb2parser_cli test_book.fb2 images

# конвертация в Markdown
fb2markdown_cli test_book.fb2 book.md images

# round-trip: FB2 -> структуры -> FB2 (проверка парсера и writer)
fb2writer_cli test_book.fb2 out.fb2
fb2writer_cli test_book.fb2            # XML в stdout

# конвертация в HTML (с оглавлением и сносками) + выгрузка картинок
fb2html_cli test_book.fb2 book.html images
```

## Опциональные GUI-компоненты (читалка, карточка, переименование)

`fb2viewer.pas` (`TFb2Viewer`) — тонкая обёртка «FB2 → HTML → просмотрщик»
поверх [BerndGabriel/HtmlViewer](https://github.com/BerndGabriel/HtmlViewer)
(unit `HtmlView`, компонент `THtmlViewer`).

- **Это GUI-модули**, они не входят в состав библиотечных `.pas` и **не
  собираются** одной командой `fpc`/`make`. Они собраны в пакет Lazarus
  **`pyfb2viewer.lpk`** (тип RunAndDesignTime, вкладка «FB2»). Пакет зависит от
  `LCL`, `FrameViewer09` (HtmlViewer) и `printer4lazarus`.
  > Имя пакета — `pyfb2viewer`, а не `fb2viewer`: Lazarus для каждого пакета
  > генерирует служебный юнит `<имя пакета>.pas` и при совпадении перезаписал бы
  > компонент `fb2viewer.pas`.
- Установка: `Package → Open Package File → pas/pyfb2viewer.lpk → Compile →
  Install`; после этого на палитре (вкладка «FB2») появятся `TFb2Viewer`,
  `TFb2Outline`, `TFb2HeadingEditor`, `TFb2ViewerToolbar`, `TFb2StatusBar`,
  `TFb2MetadataPanel`, `TFb2RenameList`, `TFb2FileTreeView`,
  `TFb2FileListView`.
- GUI-модули WYSIWYG-редактора собраны в отдельный пакет
  **`pas/pyfb2editor.lpk`** (RunAndDesignTime): `fb2_inline`, `fb2_clone`,
  `fb2_writer`, `fb2_edit`, `fb2blocklist`, `fb2blockeditors`,
  `fb2bookeditor`. Зависит от `pyfb2viewer` (оттуда `fb2_structures`,
  `fb2_parser`, `fb2_html`, `fb2viewer`, `fb2metadatapanel`), `LCL`,
  `FrameViewer09` и `SynEdit`. Сборка:
  `lazbuild pas/pyfb2editor.lpk`; установка — как у `pyfb2viewer`.
- Использование: положить на форму `TFb2Viewer` и `TFb2Outline`, связать
  (`Outline.Viewer := Viewer`) и задать `Viewer.FileName` — компонент
  сконвертирует книгу во временный каталог и откроет её в `THtmlViewer`
  (оглавление, сноски и картинки — как в HTML-выводе), а дерево построится само
  (клик по узлу — переход к главе).
- Готовое окно-читалка (без сборки формы руками) — **`pas/demo/fb2viewer_app.lpi`**:
  слева `TFb2FileTreeView`, в центре `TFb2Viewer` **или** `TFb2PdfView`, справа
  `TFb2Outline` / `TFb2PdfOutline`, между областями — сплиттеры. Подробности,
  сборка и требования (в т.ч. `pdfium.dll`) — в
  [`demo/README.md`](demo/README.md) и `doc/fb2_viewer.md`.
- `TFb2Viewer` поддерживает **CSS**: свойства `Css` (свой CSS-текст; пусто —
  встроенный `DEFAULT_CSS` из `fb2_html`) и `CssFile` (внешний `.css`, UTF-8/
  UTF-16 с BOM или без; приоритет над `Css`), методы `LoadCssFromString`,
  `LoadCssFromFile`, `ResetCss` и функция `EffectiveCss`. Смена CSS
  перерисовывает документ **без повторного разбора книги**:
  `TFb2ToHtmlConverter.RenderHtml` пересобирает HTML из уже разобранного дерева
  (якоря, сноски и оглавление те же), позиция чтения сохраняется. Что именно
  из CSS понимает движок — в таблице `doc/fb2_viewer.md`.
- `fb2outline.pas` (`TFb2Outline`) — дерево заголовков на `TTreeView`, связанное
  с `TFb2Viewer`: показывает оглавление книги и выполняет навигацию по выбору
  узла (`TFb2Viewer.GoToAnchor`). Источник — `TFb2ToHtmlConverter.TocEntries`;
  дерево собирается из `level` тем же стековым алгоритмом, что
  `<nav class="toc">` (корректно, если у тела нет `<title>` и первая запись
  идёт с `level = 1`, при пропуске уровня из-за секции без заголовка и при
  нескольких телах без титула).
  Картинки узлов — из `TImageList`: свойства `Images`/`StateImages` и события
  `OnGetImageIndex`/`OnGetSelectedIndex` переопубликованы (у `TCustomTreeView`
  они только `public`), компонент сам раздаёт картинки по уровню заголовка
  (`BodyImageIndex`, `ChapterImageIndex`, `SubchapterImageIndex`), а текущей
  главе — `CurrentImageIndex` и маркер `CurrentStateIndex` в `StateImages`
  (отключается `AutoImages`; пересобрать — `ApplyImages`).
- `fb2viewertoolbar.pas` (`TFb2ViewerToolbar`) — панель читалки: история
  (назад/вперёд), размер шрифта, поиск, копирование, печать и предпросмотр.
  Готовый набор монохромных иконок для её кнопок (PNG 16/24/32/48/64 px,
  MIT — Bootstrap Icons) лежит в [`icons/`](icons/README.md) вместе с
  таблицей «команда → иконка» и скриптом перегенерации.
- `fb2statusbar.pas` (`TFb2StatusBar`) — статус-бар: книга, текущая глава,
  «N / M», полоса прогресса (загрузка книги, затем прогресс чтения). Панель
  прогресса по умолчанию скрыта (`ShowProgress = False`), включает её
  приложение. Ширина панели счётчика считается по шрифту (`CounterWidth`) под
  самый длинный счётчик книги (не меньше трёх разрядов, минимум 110 px), поэтому
  «100 / 250» не обрезается, а при смене `Font`/DPI пересчитывается.
  Прогресс загрузки: `TFb2ToHtmlConverter.OnProgress` (0..100),
  `TFb2Viewer.OnLoadProgress` / `AddLoadProgressListener` (этапы
  `TFb2LoadStage`); подписчиков может быть несколько.
- `TFb2Viewer` сохраняет состояние чтения в JSON: `SaveSessionToFile` /
  `LoadSessionFromFile` (UTF-8 без BOM), а также `SessionToJson` /
  `ApplySession` для хранения строки в конфиге приложения. В JSON — имя файла,
  абсолютная позиция, диапазон прокрутки, процент, якорь текущей главы и
  смещение от него; при восстановлении позиция подстраивается под изменившуюся
  раскладку.
- `fb2metadatapanel.pas` (`TFb2MetadataPanel`) — карточка книги: просмотр и
  правка `<description>` с записью обратно в FB2 через `fb2_writer`.
  `BindBook(ABook, AFileName)` привязывает панель к внешней книге без
  владения (правки идут прямо в общую книгу; панель её не освобождает) —
  так «Описание…» в редакторе работает с книгой `TFb2Document`.
- `fb2headingeditor.pas` (`TFb2HeadingEditor`) — редактор уровня вложенности
  заголовков на `TTreeView`: тела книги и секции показаны деревом, кнопки
  «←» / «→» (и `Ctrl+←` / `Ctrl+→`) выносят секцию на уровень выше или вкладывают
  в предыдущий заголовок (поддерево переезжает целиком), «Сохранить» пишет FB2
  через `fb2_writer`. Свойства `FileName`, `ShowButtons`, `Modified`, `Book`,
  `Tree`; методы `LoadFromFile`, `SaveToFile`, `Revert`, `IndentSelected`,
  `OutdentSelected`. Готовое демо-окно — **`pas/demo/fb2headingeditor_app.lpi`**:
  кнопка «Пример» создаёт учебную книгу с перепутанной вложенностью глав, а
  флажок `ShowButtons` и статус-бар показывают свойства компонента (подробности
  — [`demo/README.md`](demo/README.md)).
- `fb2blocklist.pas` (`TFb2BlockList`, `TFb2BlockView`, `TFb2BlockItem`) —
  виртуализированный список блоков выбранной секции (M2–M4): отрисовка
  inline-разметки на `TCanvas` (`strong`/`emphasis`/`strikethrough`/`sub`/
  `sup`/`code`/ссылки, inline-картинка как `□`, перенос по словам); двойной
  клик/`Enter` открывает поверх блока `TMemo` с плоским текстом для абзацев/
  подзаголовков/заголовка (правка сразу идёт в `TFb2Document`, серия вводов
  одного блока — один шаг Undo); стили по выделению
  (`ApplyStyleToSelection`/`RemoveStyleFromSelection`); эпиграфы секции и
  сложные блоки (`cite`/`poem`/`table`/`image`/`empty-line`) показываются
  сводками, двойной клик по ним вызывает `OnEditComplex`; `InsertNoteLink`
  делает сноску из выделения; `InlineImageAtCaret`/`SetInlineImageAtCaret`
  правят inline-картинку под курсором. Для больших секций создаются только
  видимые `TFb2BlockView` (+буфер), скрытые виды переиспользуются из пула,
  высоты считает скрытый вид-измеритель, диапазон прокрутки держит распорный
  `TPanel`, `ScrollBy` обновляет видимые виды; `DragMoveBlock` — drag&drop
  блоков.
- `fb2blockeditors.pas` — диалоги сложных блоков (M3–M4): cite/epigraph
  (список абзацев/подзаголовков/пустых строк + вложенные poem/table/cite,
  открытие вложенного редактора, текст, авторы), poem (заголовок, строфы и
  строки стихов, эпиграфы через менеджер «Эпиграфы…», подзаголовок строфы,
  авторы, дата), table (`TStringGrid`, +/− строк и столбцов, шапка `th`),
  image (`href` из `<binary>` или импорт файла, alt/title), обложка
  (`EditCoverBlock`). Пишут в `TFb2Document` внутри пакетной транзакции
  `BeginBatch`/`CommitBatch`/`RollbackBatch`.
- `fb2bookeditor.pas` (`TFb2BookEditor`) — GUI-редактор FB2 (M2–M4):
  слева дерево тел/секций (`TTreeView`) с кнопками секций (`+`, `−`, `↑`, `↓`,
  вложить/вынести) и drag&drop секций (на секцию — вложить, на тело — верхний
  уровень), по центру вкладки «Блоки» (`TFb2BlockList`, панель стилей
  `Ж/К/З/Код/Верх/Низ/Ссылка…/Карт.▣` и панель блоков `+Абз/+Подзаг/+Цитата/
  +Стихи/+Табл/+Картинка/+Пустая/+Эпигр`, «Удалить», `↑/↓`, «В цитату»,
  «Развернуть», «Сноска…»; drag&drop блоков) и «Исходник XML» (`TSynEdit` +
  `TSynXMLSyn`, уход с вкладки применяет XML через `TFb2Document.ApplyXml`,
  ошибка не пускает уйти и сохраняет текст), справа предпросмотр (`TFb2Viewer`,
  debounce 400 мс) с якорями `blk-N`, флажками «Только секция» и
  «Синхронизация с блоком» (клик по блоку переходит к якорю, прокрутка
  предпросмотра выбирает блок/секцию). Верхняя панель: «Новый»,
  «Открыть…», «Сохранить», «Сохранить как…», «Отменить», «Повторить»,
  «Проверить», «Описание…», «Обложка…», «Найти…» (диалог поиска/замены по
  книге с переходом к вхождению). Команды `LoadBook`, `SaveBook` (с
  `NormalizeForSave` и проверкой), `RevertBook`, `Undo`, `Redo`, `Validate`,
  `RefreshPreview`, `ConfirmDiscard`, `NewBook`, `GoToSearchMatch`,
  `RefreshAfterSearchReplace`, `SetPreviewSectionOnly`, `DragMoveSection`,
  команды блоков/секций (`AddBlock`, `DeleteSelectedBlock`,
  `MoveSelectedBlock`, `WrapSelectedInCite`, `UnwrapSelectedCite`,
  `InsertNoteForSelection`, `EditComplexBlock`, `SelectSection`,
  `AddSectionToSelected`, `DeleteSelectedSection`, `MoveSelectedSection`,
  `IndentSelectedSection`, `OutdentSelectedSection`); «Описание…» — модальное
  окно с `TFb2MetadataPanel.BindBook` в транзакции
  `BeginEdit`/`Commit`/`Rollback`. Требует `SynEdit` (штатный пакет Lazarus),
  `FrameViewer09` и `pyfb2viewer`; собирается в `pyfb2editor.lpk` или из
  исходников (демо **`pas/demo/fb2bookeditor_app.lpi`**, см.
  [`demo/README.md`](demo/README.md)).
- `fb2renamelist.pas` (`TFb2RenameList`) — предпросмотр переименования «было →
  станет» по шаблону (`fb2_renamer`/`fb2_group_renamer`) с выполнением по кнопке.
- `fb2filetreeview.pas` (`TFb2FileTreeView`) — дерево файловой системы
  (`TShellTreeView`), в котором видны только книги, которые открывает читалка:
  маска `FileMask` (по умолчанию
  `DefaultBookFileMask = '*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx'`), `HideEmptyDirs`
  (не показывать каталоги без книг;
  объём проверки ограничен `HideEmptyDirsScanLimit`), `SelectedFilePath`
  и `SelectFile` (раскрыть дерево до книги и выделить её).
  Связывается с читалкой свойством `Viewer`: книга открывается по двойному
  щелчку или Enter (`AutoOpen`, по умолчанию включено), вручную —
  `OpenSelectedFile`. Быстрый переход по буквам (`QuickSearch`, по умолчанию
  включён): набор символов выделяет следующий видимый узел, имя которого
  начинается с префикса (регистр не важен, кириллица работает); пауза
  `QuickSearchTimeout` (1000 мс), `Backspace` и `Esc` управляют префиксом,
  программно — `SelectByPrefix`/`ResetQuickSearch`/`QuickSearchText`.
- **Обратное слежение за читалкой** (`FollowViewer`, по умолчанию True):
  дерево подписывается на `TFb2Viewer.AddDocumentLoadListener` и при открытии
  книги само переходит к её файлу — раскрывает каталог и выделяет файл
  (`SelectFile`), в том числе для вложенных каталогов. Слежение идёт по
  `TFb2Viewer.DocumentSerial`, поэтому повторные события того же документа
  (`ReRender` после смены CSS, `Reload`) дерево не дёргают; рекурсия
  «выделение → открытие → выделение» заблокирована, а уже выделенный файл
  повторно не выбирается (сохраняются прокрутка и раскрытые ветки). Включение
  свойства на лету сразу переводит дерево к текущей книге. Вручную —
  `FollowFile(FileName)`. Парный `TFb2FileListView` при связке через
  `ShellTreeView` показывает каталог книги автоматически.
- `fb2filelistview.pas` (`TFb2FileListView`) — парный список файлов каталога
  (`TShellListView`) с той же маской; связывается с деревом через
  `ShellTreeView`, есть `Path`, `SelectedFilePath`, `SelectedFilePaths`.
- Загрузка из потока: `Viewer.LoadFromStream(Stream)` — временный каталог не
  используется, картинки отдаются из памяти через `OnImageRequest` (в конвертере
  для этого есть `ConvertStream`/`WriteStream` и `BinaryByFilename`).
- **Архивы `.fb2.zip`**: `Viewer.FileName := 'book.fb2.zip'` (или
  `Viewer.LoadFromZip(...)`) открывает книгу прямо из архива без временного
  каталога; из ZIP читается только запись с FB2 (`fb2_archive.ReadFb2FromZip`),
  `FileName` остаётся путём к архиву — поэтому работают JSON-сессия и слежение
  дерева. Свойство `ZipEntry` задаёт запись для многокнижного архива
  (по умолчанию автовыбор), `ZipEntryName` сообщает, из какой записи загружено.
  Дерево и список по умолчанию показывают и этот вид, и остальные (см. ниже).
- **EPUB, Markdown и DOCX**: `Viewer.FileName := 'book.epub'` (или `'notes.md'`,
  `'реферат.docx'`) — книга конвертируется в FB2 в памяти (`epub_to_fb2` /
  `markdown_to_fb2` / `docx_to_fb2`) и показывается обычным потоковым путём
  (оглавление, сноски, картинки из `<binary>`); `FileName` остаётся путём к
  исходному файлу, поэтому работают сессия чтения, `Reload` и слежение дерева.
  Методы `LoadFromEpub` / `LoadFromMarkdown` / `LoadFromDocx`, просмотр Markdown
  из строки — `LoadMarkdownText` (картинки у строки не подгружаются), функции
  `IsEpubFile`, `IsMarkdownFile`, `IsDocxFile`, `IsViewableBookFile`.
  Дерево и список по умолчанию показывают и эти форматы
  (`DefaultBookFileMask`; маска Markdown — `MarkdownFileMask = '*.md;*.markdown'`).
  Markdown-конвертер понимает и callout'ы (выноски)
  Obsidian (`> [!NOTE] Заголовок` + строки цитаты) — они отдаются таблицей 1×2
  (жирный заголовок + текст); поддерживаются все встроенные типы и синонимы
  (`note`/`info`/`abstract`/`summary`/`todo`, `tip`/`hint`/`important`,
  `warning`/`caution`/`attention`, `error`/`danger`/`failure`/`fail`/`bug`,
  `question`/`help`/`faq`, `success`/`check`/`done`, `example`,
  `quote`/`cite`), а `fb2_html` красит заголовок в цвет группы типа. Сырой
  `[!NOTE]` в текст не попадает.
- Подробности и подводные камни — в [`doc/fb2_viewer.md`](../doc/fb2_viewer.md).

### Если при прокрутке возникает `ERangeError: Range check error`

Наблюдаемый случай (разобран на книге Платонова, 8,6 МБ, ~216 глав): ошибка
возникает **только при быстром перетаскивании ползунка** полосы прокрутки, а при
переходе по оглавлению — нет. Источник — **не** модули этой библиотеки, а
`HtmlViewer` (пакет `FrameViewer09`), собранный **с проверкой диапазона** (`-Cr`).

Ход диагностики:

- В объектниках пакета HtmlViewer (`package\lib\...\htmlview.o`) — **262** вызова
  `fpc_rangeerror`; в объектниках `pyfb2viewer` таких вызовов нет. Значит,
  проверки включены именно у HtmlViewer (например, при его пересборке в IDE
  с включённым «Range checking» или с `-dDEBUG`, где `fpc.cfg` добавляет
  `-gl -Crtoi`).
- Стек исключения (сборка с `-gl`):

  ```
  ERangeError: Range check error
    CHARACTERJUSTIFICATION, line 13336 of HTMLSubs.pas
    DRAWTHETEXT,      13765
    DODRAW,           13864
    DRAW1,            13914
    DRAWTHELIST,       6282  (и далее вложенные DRAWBLOCK/DRAWASBLOCK)
  ```

- Виновник — `HTMLSubs.pas:13335-13336`:

  ```pascal
  SetLength(Dx, N);
  pDx := @Dx[0];        { при N = 0 это выход за границы Dx -> ERangeError, если -Cr }
  ```

  То есть `CharacterJustification` вызывается с пустым фрагментом текста
  (`N = 0`), но с ненулевыми `LR.Spaces`/`LR.Extra` (выравнивание «по ширине»).
  Без `-Cr` проверка не срабатывает — читается «мусор», и всё визуально работает.
  Поэтому баг десятилетиями незаметен и проявляется только в сборках с проверками
  и только на строках, до которых доходит отрисовка именно при быстрой прокрутке.

- Проверено бисекцией CSS (`TFb2Viewer.CssFile`): с `text-align: justify` в
  `book.css` — падение; тот же CSS **без** `text-align: justify` — ошибки нет
  (диапазон прокрутки не меняется); без CSS — ошибки нет. Библиотека сама
  `justify` не задаёт — это исключительно пользовательский CSS.

Способы устранения (любой из них):

1. **Пересобрать `FrameViewer09` без проверок** (рекомендуется): в Lazarus открыть
   пакет `FrameViewer09.lpk` → «Параметры» → «Компиляция» → убрать «Проверку
   диапазона», «Проверку переполнения» и «Проверку стека» → «Собрать». Затем
   пересобрать приложение. Проверить можно так: в объектнике не должно остаться
   ссылок на проверки — `objdump -t htmlview.o | findstr /i rangeerror` пусто.
2. **Убрать `text-align: justify`** из своего `book.css` (проверено: ошибка
   исчезает, остальная вёрстка не меняется).
3. **Патч HtmlViewer** (если нужны и проверки, и выравнивание) — защита от пустого
   фрагмента в `HTMLSubs.pas`:

   ```pascal
   begin
     if N <= 0 then
     begin
       pDx := nil;
       Result := 0;
       Exit;
     end;
     SetLength(Dx, N);
     pDx := @Dx[0];
   ```

Если `ERangeError` приходит из **своего** кода (проект собран с проверками), найти
строку проще всего в IDE: «Проект → Параметры проекта… → Отладка» → остановка на
исключениях (`Break on exceptions`), повторить действие — IDE остановится на
месте. Для уже собранного приложения можно временно добавить обработчик:

```pascal
procedure TForm1.AppException(Sender: TObject; E: Exception);
begin
  Application.OnException := nil;      { без рекурсии }
  ShowMessage(E.ClassName + ': ' + LineEnding + E.Message + LineEnding +
    BackTraceStrFunc(ExceptAddr));     { нужна сборка с -gl }
end;
```

## Опциональный компонент просмотра PDF

`fb2pdfview.pas` (`TFb2PdfView`) — панель просмотра PDF поверх
[PdfiumPascal](https://github.com/DomenicoMammola/PdfiumPascal) (LCL-контролы
`TPdfPageViewControl` и `TPdfThumbnailsControl`) и
[PdfiumLib](https://github.com/ahausladen/PdfiumLib) (привязки к движку
**pdfium** — тому же, что рисует PDF в Chrome/Edge).

В пакете три компонента и вспомогательный модуль:

| Файл | Компонент | Назначение |
|---|---|---|
| `fb2pdfview.pas` | `TFb2PdfView` | просмотр PDF (+ встроенный сайдбар) |
| `fb2pdfoutline.pas` | `TFb2PdfOutline` | дерево оглавления (закладки PDF) |
| `fb2pdfthumbnails.pas` | `TFb2PdfThumbnails` | лента миниатюр страниц |
| `fb2pdfbookmarks.pas` | — | чтение закладок (`FPDFBookmark_*`) |

- Отдельный пакет **`pyfb2pdfview.lpk`** (RunAndDesignTime, вкладка «FB2»,
  компонент `TFb2PdfView`), а не часть `pyfb2viewer.lpk`: он тянет сторонние
  исходники (MPL-2.0) и нативную библиотеку, поэтому нужен только тем, кто
  действительно показывает PDF. Имя пакета отличается от имени компонентного
  юнита по той же причине, что и у `pyfb2viewer` (Lazarus генерирует служебный
  юнит `<имя пакета>.pas`).
- Установка — сначала исходники зависимостей в `pas/thirdparty`:
  ```sh
  git clone https://github.com/ahausladen/PdfiumLib      pas/thirdparty/PdfiumLib
  git clone https://github.com/DomenicoMammola/PdfiumPascal pas/thirdparty/PdfiumPascal
  ```
  затем `Package → Open Package File → pas/pyfb2pdfview.lpk → Compile → Install`.
  Пакет ищет юниты по путям `thirdparty\PdfiumLib\Source` и
  `thirdparty\PdfiumPascal\source` (`OtherUnitFiles` в `.lpk`).
- Движок — `pdfium.dll` (Windows) / `libpdfium.so` (Linux), лицензия BSD-3:
  положить рядом с `.exe` (тогда настраивать нечего) либо задать `PdfiumDllFile`.
  Библиотека грузится один раз на процесс в конструкторе `TPdfDocument`,
  поэтому путь имеет смысл задавать до первой загрузки документа.
- Просмотр: прокрутка внутри страницы, режимы масштаба `ScaleMode`
  (`smFitAuto`/`smFitWidth`/`smFitHeight`/`smZoom`), `ZoomPercentage`,
  `ZoomStep`, `ZoomIn`/`ZoomOut`/`ZoomReset`, поворот `Rotation` и
  `RotateLeft`/`RotateRight`/`RotateReset`, подсветка поиска `FindText` /
  `ClearSearch`, формы и внешние ссылки (`AllowFormEvents`, `OnLinkClick`,
  `OpenLinks`), пароль (`Password`), оформление (`PageBackgroundColor`,
  `DrawOptions`, `HighlightTextColor`).
- Навигация: `PageCount`, `PageIndex` (0-based), `PageNumber` (1-based),
  `GoToPage`/`GoToPageNumber` (индекс прижимается к границам), `FirstPage`,
  `LastPage`, `NextPage`, `PrevPage`, `CanGoNext`, `CanGoPrev`.
- **Оглавление и миниатюры.** У `TFb2PdfView` есть встроенная колонка с
  вкладками: `ShowOutline` («Содержание» — дерево закладок PDF) и
  `ShowThumbnails` («Миниатюры» — лента `TPdfThumbnailsControl`), ширина
  `SidebarWidth` (по умолчанию 220, тянется сплиттером), сторона —
  `SidebarPosition` (`spLeft` по умолчанию или `spRight`; переключается и на
  лету, и в инспекторе объектов). Клик по закладке или миниатюре переходит на
  страницу; смена страницы подсвечивает текущий раздел (закладка «не позже»
  страницы) и прокручивает ленту. Доступ к внутренним контролам —
  `OutlineTree`, `ThumbnailsControl`, прочитанные закладки — `Bookmarks`.
- Для собственной раскладки те же возможности есть отдельными компонентами:
  `TFb2PdfOutline` (`TCustomTreeView`, свойство `Viewer`, `AutoOpenLinks`,
  `Images`/`StateImages`/`AutoImages`, `BookmarkImageIndex`, `CurrentImageIndex`,
  `CurrentStateIndex`, методы `Rebuild`/`Refresh`/`CurrentNode`/`CurrentIndex`,
  клик по узлу = переход) и `TFb2PdfThumbnails` (`TCustomPanel`, свойство
  `Viewer`, `Orientation` (`tcVertical`/`tcHorizontal`), `TextColor`,
  `AllowMovePages` — перетаскивание меняет порядок страниц, по умолчанию выкл.).
- Источник оглавления — **только закладки PDF** (`fb2pdfbookmarks.pas` обходит
  `FPDFBookmark_GetFirstChild/GetNextSibling/GetTitle/GetCount/GetDest/GetAction`
  + `FPDFDest_GetDestPageIndex`, текст читается как UTF-16LE). Если в файле
  закладок нет — дерево пустое. Внешние закладки (URI/файл) открываются в
  системном браузере (`AutoOpenLinks`).
- События и подписки — как у `TFb2Viewer`: `OnDocumentLoad` /
  `AddDocumentLoadListener`, `OnPageChange` / `AddPageChangeListener`,
  `OnLoadError` (нет файла, нет `pdfium.dll`, битый или защищённый PDF),
  `DocumentSerial`. Исключения при открытии наружу не выбрасываются — причина
  в `LastError`, поэтому `FileName` безопасно задавать в инспекторе объектов.
- Состояние чтения: `SessionToJson` / `ApplySession` и
  `SaveSessionToFile` / `LoadSessionFromFile` (файл, страница, масштаб,
  поворот; UTF-8 без BOM).
- Доступ к движку: `Document` (`TPdfDocument` — страницы, текст, вложения,
  метаданные, печать через `TPdfDocumentPrinter` в Windows) и `Viewer`
  (`TPdfPageViewControl`). Вложенный контрол создаётся лениво (или явно —
  `InitViewer`), чтобы компонент ставился на форму и без `pdfium.dll`.
- Ограничения: поиск и подсветка — только по текущей странице (особенность
  `TPdfPageViewControl`); встроенной печати нет — используйте `Document`;
  миниатюры рисуются на лету и кэшируются до перезагрузки документа
  (встроенные в PDF превью `FPDFPage_GetThumbnailAsBitmap` обычно отсутствуют —
  на тестовых файлах их нет); лента миниатюр не держит постоянную подсветку
  текущей страницы (в `TPdfThumbnailsControl` подсветка только при наведении,
  зато лента прокручивается к текущей странице).
- Лицензии: `fb2pdfview.pas` — MIT (как и весь pyFB2), PdfiumLib и
  PdfiumPascal — MPL-2.0 (файловый копилефт: их файлы остаются под MPL),
  `pdfium.dll` — BSD-3-Clause.

## Использование как библиотеки

```pascal
uses fb2_structures, fb2_parser, fb2_writer, fb2_markdown, fb2_html;

var
  P: TFb2Parser;
  W: TFb2Writer;
  H: TFb2ToHtmlConverter;
  Book: TFictionBook;
begin
  P := TFb2Parser.Create;
  Book := TFictionBook.Create;
  W := TFb2Writer.Create;
  try
    P.LoadFile('book.fb2');
    Book.Description := P.Parse;
    Book.Bodies.Free;   Book.Bodies := P.ParseBodies;
    Book.Binaries.Free; Book.Binaries := P.ParseBinaries;

    WriteLn(P.Describe(Book.Description));   { метаданные }
    W.Write(Book, 'out.fb2');                { запись FB2 }
    WriteLn(W.ToXML(Book));                  { или строка XML }
  finally
    W.Free;
    Book.Free;
    P.Free;
  end;

  { FB2 -> HTML (оглавление, сноски) + выгрузка картинок }
  H := TFb2ToHtmlConverter.Create(nil, 'images', 1, 6, True, 'Оглавление');
  try
    H.Write('book.fb2', 'book.html');        { файл + изображения }
    WriteLn(H.Convert('book.fb2'));          { или только строка HTML }
  finally
    H.Free;
  end;
end;
```

## Ключевые отличия от Python-версии

- **Владение памятью.** Все структуры — классы, наследники `TFb2Object`.
  Коллекции `TFb2ObjectList` (`TFPGObjectList`) владеют объектами и
  освобождают их автоматически. `TTextList` — список строк `UnicodeString`.
- **Optional-значения.** Вместо `None` для ссылок используется `nil`, для
  чисел — константа `NO_VALUE` (-1), для перечислений — варианты `alNone` /
  `vaNone`; для необязательных `float` (`version`, `price`) — пара «значение +
  флаг `Has…`».
- **Пространства имён.** Парсер сопоставляет имена по локальному имени
  (`LocalName`), что одинаково работает и для документов с `xmlns`, и без
  него. Writer, наоборот, **строит** документ с пространствами имён через
  `CreateElementNS`, а `xmlns:xlink` объявляется один раз на корне.
- **base64.** Декодер реализован вручную (`Base64DecodeString`), чтобы не
  зависеть от дополнительных модулей.
- **Целочисленные идентификаторы заголовков** (`HeadingId`/`ParentId`)
  проставляются методом `AssignHeadingIds`, который вызывается из
  `ParseBodies` — поведение полностью совпадает с Python-версией.
- **Кодировка вывода.** Markdown, HTML и FB2 записываются в UTF-8 без BOM
  (`WriteUtf8File`).
- **Секции с контентом и подсекциями.** Как и в Python, при наличии И
  контента, И подсекций контент оборачивается в анонимную вложенную
  `<section>` (требование XSD: `choice(section+ | контент)`).
- **Конвертер HTML** (`fb2_html.pas`). Повторяет `Fb2ToHtmlConverter`:
  оглавление (вложенный `<ul>`), якоря `sec-N`, двусторонние ссылки сносок
  (`note-ref` ↔ `footnote-back`), режим `InlineImages` (data-URI через
  `Base64EncodeBytes`), встроенный CSS (`DEFAULT_CSS`). Секции-сноски
  определяются как по `type="note"`, так и по принадлежности к телам
  примечаний (`<body name="notes|footnotes|...">`) — как в Python.
- **Индекс библиотеки** (`fb2_index.pas`). Повторяет `Fb2Index`: схема SQLite
  (`books`/`authors`/`titles`/`genres`/`author_facts`/`book_text`),
  инкрементальный обход, поиск по метаданным (SQL-функция `fb2_norm` —
  регистро- и ё-независимо) и полнотекстовый поиск FTS5 с BM25 и сниппетами.
  Использует FPC-юнит `sqlite3` (статическая линковка) — для работы нужен
  **`sqlite3.dll`** в PATH. Если сборка SQLite без FTS5, полнотекстовый поиск
  отключается (`TFb2Index.TextSearch = False`). `fb2index_cli` — CLI
  (build/stats/authors/books/search/find/dups).
- **Разбиение и слияние** (`fb2_split_merge.pas`). Повторяет `Fb2Splitter`
  (режимы `sections`/`size`/`parts`, обновление `<title-info>`/`<document-info>`,
  копирование только используемых `<binary>`) и `Fb2Merger` (объединение
  авторов/жанров, единый `<body>` с заголовками-обёртками, разрешение
  конфликтов `id` у `<binary>` с перепривязкой ссылок). `copy.deepcopy` заменён
  явным клонированием структур. CLI `fb2splitmerge_cli` — подкоманды
  `split`/`merge`.
- **Нормализация** (`fb2_normalizer.pas`). Повторяет `Fb2Normalizer`:
  приведение к UTF-8 (BOM, XML-декларация, переводы строк, управляющие
  символы), порядок дочерних элементов по XSD, добавление обязательных полей
  (`description`/`title-info`/`document-info`/`body`/`section`, `genre`,
  `author`, `book-title`, `lang`, `id`, `version`, `date`), удаление
  дубликатов `<binary>` и (опционально) битых `<image>`, схлопывание пробелов
  в текстовых полях; отчёт о правках (`TNormalizationResult.Fixes`).
  Вместо lxml используется fcl-xml: восстановление ограничено экранированием
  «голых» `&`, а проверка по XSD недоступна (нет валидатора) — как в Python
  при отсутствующем `Fb2Validator`. CLI `fb2normalizer_cli`.
- **Экспорт в TXT** (`fb2_to_txt.pas`, класс `TFb2ToTxtConverter`) и помощник
  для конвертеров `fb2_images.pas` (`DetectImageType`/`ExtensionForMediaType`/
  `ImageSize`/`ScaleToWidth`). Вывод `fb2_to_txt` **побайтово совпадает** с
  Python-версией (после нормализации переводов строк: Python `write_text`
  в текстовом режиме превращает `\n` в CRLF). Важная деталь: для снятия
  пробелов используется собственный `PyStrip` — Pascal-овский `Trim`
  не убирает NBSP (`U+00A0`), который `str.strip()` в Python убирает.
  CLI `fb2txt_cli`.
- **EPUB** (`fb2_to_epub.pas`, класс `TFb2ToEpubConverter`). Повторяет
  `Fb2ToEpubConverter`: промежуточное представление `TEpubBook`
  (метаданные + `TEpubDocument` + `TEpubResource`), обложка, `mimetype` +
  `META-INF/container.xml` + OPF (2.0 или 3.0) + `toc.ncx` + `nav.xhtml`
  (EPUB 3) + `style.css` + XHTML-документы (по секции верхнего уровня) +
  изображения. ZIP пишется через `TZipper` (paszlib); `mimetype` — первым и
  без сжатия. Проверено на реальной книге: **35 из 36 записей архива
  побайтово совпали** с Python-версией (имена и порядок — полностью).
  Отличие — 2 байта в `content.opf`: fcl-xml отбрасывает текстовые узлы из
  одних пробелов (в т.ч. в начале `<p>`), а `lxml` их сохраняет, поэтому
  ведущие `\n\t` в `<dc:description>` теряются. CLI `fb2epub_cli`
  (флаг `--epub3`).
- **EPUB → FB2** (`epub_to_fb2.pas`, класс `TEpubToFb2Converter`). Повторяет
  `EpubToFb2Converter`: чтение ZIP в память (`fb2_archive.pas` на `TUnZipper`
  с `OnCreateStream`/`OnDoneStream`), поиск OPF по `META-INF/container.xml`
  (с фолбэком на первый `*.opf`), чтение `dc:*` метаданных, манифест,
  изображения → `<binary>` (base64), обложка (EPUB3 `meta name="cover"` /
  EPUB2 `guide/reference`), обход `spine` с построением иерархии
  `<section>`/`<title>` по `h1`–`h6`, `p`/`blockquote`/`table`/`ul`/`ol`/
  `pre`/`hr`/`figure`/`img` и инлайн-разметка (`strong`, `em`, `sub`, `sup`,
  `code`, `strike`, `a`, `img`, `br`, `span`…). Жанры сопоставляются по
  справочнику `fb2_genres.pas` (110 записей из `resources/genres.json`),
  фолбэк — `prose`. CLI `fb2fromepub_cli`.
  Проверено на реальной книге (EPUB 2.0 и 3.0): число строк совпадает с
  Python (3434), метаданные (title, авторы, жанры, аннотация, дата, язык, id,
  обложка), структура тела и **все 7 `<binary>` побайтово совпадают**.
  Остаточные отличия — только сериализация `fb2_writer.pas` (см. ниже).
- **Сериализация XML.** `fb2_writer.pas` пишет `xmlns:xlink`/`xlink:href`,
  а Python (`xmlns:l`/`l:href`), иначе упорядочивает атрибуты
  (`<binary id=... content-type=...>` вместо `<binary content-type=... id=...>`)
  и не ставит пробел перед `/>`. Это **общее** расхождение для всего вывода
  писателя (round-trip, нормализатор, split/merge), а не особенность
  EPUB-конвертера; XML при этом эквивалентен (префикс и порядок атрибутов
  не значимы). Приведение к Python требует правки `fb2_writer.pas`.

## Проверка

- Все модули компилируются FPC 3.2.2 (`-Mobjfpc -Sh -O2 -vw`) без ошибок.
- Round-trip проверен на книге с кириллицей, разметкой (`strong`/`emphasis`/
  `code`/`strikethrough`/`a`), вложенными секциями, эпиграфом, цитатой,
  стихами, таблицей (`colspan`), обложкой и двумя `<binary>`.
- **Результат совпадает с Python-версией**: текстовое содержимое и набор
  тегов идентичны (`fb2writer_cli` vs `Fb2Writer` на одном и том же файле).
- **HTML-конвертер сверен с Python** на книге с оглавлением, 16 сносками
  (`<body name="notes">`) и 7 `<binary>`: набор тегов, атрибутов, якорей,
  ссылок оглавления и сносок совпадает символ-в-символ (совпадение при
  игнорировании пробелов — 100 %). Отличия носят чисто оформительский
  характер и объясняются базовым модулем/средой, а не логикой конвертера:
  * **Перевод строки.** Python (`Path.write_text` в Windows) пишет `CRLF`,
    Pascal — `LF` (как и Markdown-модуль).
  * **Пробелы в текстовых узлах.** `fcl-xml` (DOM) отбрасывает ведущий
    пробельно-переводной фрагмент текстового узла (например, `"\n\t "` →
    `" "`), тогда как `xml.etree` сохраняет его целиком. Это поведение
    `fb2_parser.pas`; на структуру HTML оно не влияет.
- Консольные тесты `pas/tests/test_edit` — 251 проверка (M1–M4): inline-правка
  с сохранением разметки, undo/redo, слияние правок, rollback,
  сохранение/перечитывание, revert, стили по диапазону, ссылка/вставка в
  emphasis, секции, `ValidateBook`, `ToXml`/`ApplyXml` (включая ошибку
  разбора без изменения книги/истории), M3: пакетные транзакции, блоки и
  контейнеры (cite/epigraph/poem/stanza), таблицы, стихи, картинка/бинарники,
  сноски, `UniqueId`, `PruneUnusedBinaries`, `NormalizeForSave`, операции
  секций; M4: `NewBook`, поиск/замена (регистр, `ё`, сохранение стиля,
  отмена), обложка, inline-картинка, `MoveSectionTo`, эпиграфы стихотворения
  и подзаголовок строфы, passthrough неизвестных атрибутов/inline/блоков/детей
  body и копирование passthrough клоном.
- Постоянный GUI-самотест `pas/tests/gui_selftest_m4` (LCL, 40 проверок; лог
  `%TEMP%\pyfb2-m4-selftest.log`): виртуализация секции из 251 блока (создано
  ~27 видов, прокрутка переиспользует пул), якоря `blk-N` и синхронизация
  предпросмотра в обе стороны, предпросмотр только секции, drag&drop блоков и
  секций, новая книга, диалоги поиска/обложки/poem/container с
  авто-подтверждением, smoke на `roundtrip_all.fb2` и «Атомной базе.fb2».
  Сборка: `lazbuild pas/tests/gui_selftest_m4.lpi` (запускать из корня
  репозитория). Сборка демо: `lazbuild pas/demo/fb2bookeditor_app.lpi`.
- Python `fb2_writer.py` синхронизирован с Pascal-writer по известной схеме
  FB2 (stylesheets, полное `description`, `output`, все языковые/табличные/
  блочные атрибуты, `author/id` как дочерний элемент, `translator`/`publisher`,
  даты с `xml:lang`) и inline-passthrough (неизвестные inline-теги и их
  атрибуты через `StyleNode.extra_attrs`); проверено на «полигоне»
  (`roundtrip_all.fb2`): разбор → запись → повторный разбор → запись даёт
  идентичный XML. Ограничение: неизвестные блочные элементы в Python-парсере
  по-прежнему отбрасываются (в Pascal — `TUnknownBlock`).
- Известное ограничение (Pascal и Python): `colspan`/`rowspan` в редакторе
  таблиц сохраняются, пока размер таблицы не меняется; при изменении размера
  таблица выравнивается по сетке.
- **Исправлено в Pascal-версии (lossless round-trip, M0 редактора):**
  `fb2_writer.pas` и `fb2_parser.pas` теперь сохраняют/разбирают всё
  смоделированное подмножество FB2: `src-title-info`, `publish-info`,
  `custom-info`, `output` (`part`, `output-document-class`), `keywords`,
  `src-lang`, `translators`, `history`, `publishers`, `src-url`, `src-ocr`,
  `home-page`/`email` автора, `id` автора (дочерний элемент, а не атрибут),
  `xml:lang`/`id`/`style`/`xlink:type`/`type` у блоков и inline-разметки,
  атрибуты таблиц (`tr@align`, `td/th@align|valign|style|id|xml:lang`),
  `text-author`/`v`/`p` в заголовках, даты с `xml:lang`; парсер читает XML с
  `PreserveWhitespace = True` (иначе fcl-xml терял значимые пробелы между
  inline-элементами). Проверено консольными тестами `pas/tests/test_roundtrip`
  (полигон `pas/tests/data/roundtrip_all.fb2` + «Атомная база.fb2»: каноническое
  сравнение XML и идемпотентность; вывод валиден по XSD). Python-версия
  (`fb2_writer.py`) этим расширением пока не догнала Pascal.
