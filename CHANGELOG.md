# История изменений

Формат основан на [Keep a Changelog](https://keepachangelog.com/ru/1.1.0/),
версии — по [семантическому версионированию](https://semver.org/lang/ru/).

## [Unreleased]

### Добавлено
- **Lossless round-trip FB2 в Pascal-версии (M0 редактора).** `fb2_parser.pas`
  и `fb2_writer.pas` расширены до полного смоделированного подмножества FB2:
  разбор/запись `output` (`part`/`output-document-class`), `src-title-info`,
  `publish-info`, `custom-info`, `keywords`, `src-lang`, `translators`,
  `history`, `publishers`, `src-url`, `src-ocr`, `home-page`/`email` автора,
  `id` автора (дочерний элемент, а не атрибут), `xml:lang`/`id`/`style`/
  `xlink:type`/`type` у блоков и inline-разметки, атрибуты таблиц
  (`tr/td/th`), `text-author`/`v`/`p` в заголовках, даты с `xml:lang`,
  корректные теги `translator`/`publisher`, `text-author` в `cite`, точное
  форматирование `version`/`price`. Парсер читает XML с
  `PreserveWhitespace = True` — fcl-xml по умолчанию отбрасывал пробельные
  узлы и терял значимые пробелы между inline-элементами. Клонирование
  структур вынесено в `pas/fb2_clone.pas`. Тесты: `pas/tests/test_roundtrip`
  + полигон `pas/tests/data/roundtrip_all.fb2` (каноническое сравнение XML,
  идемпотентность; проверено на полигоне и «Атомной базе», вывод валиден по
  XSD). Документация — `pas/README_PASCAL.md`, `doc/fb2_editor.md`.
- **Ядро редактора FB2 (M1): `fb2_inline.pas` и `fb2_edit.pas`.** `fb2_inline`
  — плоский текст inline-содержимого (inline-картинка = `#$FFFC`) и правка
  по диапазонам с сохранением разметки: вставка/удаление/замена, `InlineSetText`
  (общий префикс/суффикс не трогаются; замена в одном текстовом узле
  сохраняет стиль), `InlineApplyStyle`/`InlineRemoveStyle` (разрезание
  стилевых узлов по границам диапазона). `fb2_edit` — `TFb2Document`:
  загрузка/сохранение/перечитывание, транзакции `BeginEdit`/`Commit`/
  `Rollback`, `Undo`/`Redo` (снимки книги, серийные номера состояний,
  `Modified`, слияние быстрых правок по `AMergeKey`), правка текста/стилей,
  `SetSectionTitle`, автообёртка контента смешанной секции в анонимную первую
  подсекцию (`FixMixedSection`/`WrapSectionContent`) и `ValidateBook`
  (обязательные поля description, уникальность id, ссылки на изображения и
  сноски, смешанные секции — предупреждение). Тесты: `pas/tests/test_edit`
  (86 проверок). План/статус — `doc/fb2_editor.md`.
- **GUI-каркас редактора FB2 (M2): `fb2blocklist.pas`, `fb2bookeditor.pas`,
  демо `fb2bookeditor_app`.** `TFb2BlockList`/`TFb2BlockView`/`TFb2BlockItem`
  — блоки выбранной секции: отрисовка inline-разметки на `TCanvas`
  (`strong`/`emphasis`/`strikethrough`/`sub`/`sup`/`code`/ссылки, картинка
  как `□`), двойной клик/`Enter` — in-place `TMemo` с плоским текстом (правка
  сразу в модель, серия вводов одного блока — один шаг Undo), стили по
  выделению через `ApplyStyleToSelection`/`RemoveStyleFromSelection`; абзацы,
  подзаголовки и заголовок из одного абзаца; `cite`/`epigraph`/`poem`/
  `table`/`image`/`empty-line` — сводками (M3). `TFb2BookEditor`: дерево
  тел/секций, вкладки «Блоки» и «Исходник XML» (`SynEdit` + `TSynXMLSyn`,
  уход с вкладки применяет XML через `ApplyXml`, ошибка не пускает уйти и
  сохраняет текст, неизменённый XML не создаёт транзакцию), предпросмотр
  всей книги (`TFb2Viewer` из `ToXml`, debounce 400 мс), команды
  `LoadBook`/`SaveBook`/`RevertBook`/`Undo`/`Redo`/`Validate`/`RefreshPreview`/
  `ConfirmDiscard`, модальное «Описание…» с `TFb2MetadataPanel.BindBook` в
  транзакции `BeginEdit`/`Commit`/`Rollback`. `fb2_edit`: `ToXml` и
  `ApplyXml` (разбор XML в памяти; при ошибке книга/история не меняются).
  `fb2metadatapanel`: `BindBook` — работа с внешней книгой без владения.
  Демо `pas/demo/fb2bookeditor_app`: «Пример», `F5` — перечитать,
  подтверждение закрытия, заголовок с `*`. Тесты: `test_edit` — 86 проверок
  (+13 на `ToXml`/`ApplyXml`); временный GUI-самотест — 57 проверок (включая
  smoke на `roundtrip_all.fb2` и «Атомной базе.fb2»). Документация —
  `doc/fb2_editor.md`, `pas/README_PASCAL.md`, `pas/demo/README.md`.
- **Редактор FB2 — блоки-редакторы и полный охват (M3).** `fb2_edit.pas`:
  пакетные транзакции `BeginBatch`/`CommitBatch`/`RollbackBatch`; команды
  блоков (`AddBlock`, `DeleteBlock`, `MoveBlock`, `WrapBlockInCite`/
  `UnwrapCite`), эпиграфы секций, контейнеры (`AddContainerBlock`,
  `DeleteContainerItem`, `MoveContainerItem`, `SetContainerTextAuthors`),
  стихи (`SetPoemTitle`, `SetPoemDate`, `SetStanzaVerses`), таблицы
  (`SetTableSize`, `SetTableCellText`, `SetTableHeaderRow`), картинки
  (`SetImageAttrs`, `AddImageFromFile` с base64 и типом по сигнатуре,
  `UniqueId`, `PruneUnusedBinaries`), сноски (`InsertNoteLink`,
  `FindNotesBody`), секции (`AddSection` с автообёрткой контента,
  `DeleteSection`, `MoveSection`, `IndentSection`, `OutdentSection`),
  `NormalizeForSave`. Новый `pas/fb2blockeditors.pas` — диалоги cite/epigraph
  (элементы + авторы), poem (заголовок, строфы, строки, авторы, дата), table
  (`TStringGrid`, размер, шапка), image (`href` из `<binary>`/импорт файла,
  alt/title), работающие в пакетной транзакции. `fb2blocklist.pas`:
  эпиграфы секции, виды сложных блоков и сводки, `OnEditComplex`,
  `SelectedItem`/`IndexOfBlock`/`SelectBlockIndex`, `InsertNoteLink`, защита
  `ShowSection` от раскладки устаревших видов после удаления/Undo.
  `fb2bookeditor.pas`: панель команд блоков (`+Абз/+Подзаг/+Цитата/+Стихи/
  +Табл/+Картинка/+Пустая/+Эпигр`, удалить, переместить, в цитату/развернуть,
  сноска), кнопки секций в дереве (`+`, `−`, `↑`, `↓`, вложить/вынести),
  открытие диалогов сложных блоков, нормализация и проверка при сохранении,
  публичные команды блоков/секций. Демо `fb2bookeditor_app` дополнено
  эпиграфом, стихотворением и таблицей. Тесты: `test_edit` — 190 проверок;
  временный GUI-самотест — 87 проверок (включая диалоги с авто-подтверждением,
  сноску, нормализацию и smoke на `roundtrip_all.fb2` и «Атомной базе.fb2»).
  Документация — `doc/fb2_editor.md`, `pas/README_PASCAL.md`,
  `pas/demo/README.md`.
- **Редактор вложенности заголовков FB2 `TFb2HeadingEditor`**
  (`pas/fb2headingeditor.pas`, пакет `pyfb2viewer.lpk`, вкладка «FB2»):
  визуальный компонент на основе `TTreeView` для исправления перепутанной
  вложенности глав. Тела книги — корневые узлы (с названием из `<body><title>`,
  `name="notes"` → «Примечания»), секции — вложенные узлы; кнопка **→** делает
  выбранную секцию последним ребёнком предыдущего заголовка того же уровня,
  кнопка **←** выносит её на уровень выше (сразу после родительской секции);
  поддерево переезжает целиком. Дерево и структура `TFictionBook` меняются
  синхронно (`TTreeNode.MoveTo` + `Body.Sections`/`Section.Sections`), поэтому
  `SaveToFile` пишет согласованный FB2 через `fb2_writer` (описание, тела,
  `<binary>`, `<stylesheet>` сохраняются). Кнопки «Открыть…», «Сохранить»,
  «Сохранить как…», «Отменить»; клавиши `Ctrl+←` / `Ctrl+→`; свойства
  `FileName`, `ShowButtons`, `Modified`, `Book`, `Tree`, `OnModifiedChange`;
  методы `LoadFromFile`, `SaveToFile`, `Revert`, `IndentSelected`,
  `OutdentSelected`. Если у секции есть и текст, и подсекции, `fb2_writer`
  оборачивает текст в анонимную вложенную секцию (требование XSD FB2) — после
  повторного чтения она видна в дереве как «(без заголовка)». Документация —
  `doc/fb2_viewer.md`, проверено тестом (53 проверки: переносы, поддерево,
  сохранение и повторное чтение).
- **Демо-приложение редактора заголовков `pas/demo/fb2headingeditor_app`**
  (Lazarus/LCL): окно для `TFb2HeadingEditor` — компонент на всю клиентскую
  область со своей панелью кнопок. Сверху кнопка «Пример» (создаёт во
  временном каталоге учебную книгу `pyfb2-heading-editor-sample.fb2` с
  намеренно перепутанной вложенностью глав и открывает её через
  `LoadFromFile`) и флажок «Панель кнопок компонента» (`ShowButtons`); снизу
  статус-бар: имя файла, автор и название из `Book.Description`, число
  заголовков по `Tree` и состояние `Modified` — обновляется по
  `OnModifiedChange`, `Tree.OnChange` и при возврате фокуса после встроенных
  диалогов компонента; в заголовке окна при несохранённых правках — звёздочка.
  `F5` — `Revert`, путь к книге — аргументом командной строки. В примере текст
  есть только у листовых глав, поэтому при сохранении `fb2_writer` не создаёт
  анонимных секций-обёрток и дерево после повторного чтения не меняется.
  Пакеты устанавливать не нужно (`LCL`, путь к `pas` задан в `.lpi`).
  Документация — `pas/demo/README.md`, `doc/fb2_viewer.md`, `README_PASCAL.md`;
  проверено GUI-тестом (73 проверки: раскладка, пример, переносы ←/→,
  сохранение и повторное чтение, `ShowButtons`, `Revert`, отсутствующий файл,
  обновление подписей, путь из командной строки).
- **Проверка готовности PDF к преобразованию без OCR** (`pyFB2/pdf_readiness.py`,
  extra `[pdf]`): `check_pdf_readiness(source)` / `check_reader_readiness(reader)`
  возвращают `PdfReadiness` с вердиктом `ready` / `partial` / `needs_ocr` /
  `broken_text`. Проверяются текстовый слой (`pypdf`), страницы-сканы
  (`/Subtype /Image` без текста), мусор/битая кодировка (PUA, `U+FFFD`,
  латиница с диакритикой, текст по буквам), признаки уже выполненного OCR
  (`/Producer`/`/Creator`, невидимый текст `3 Tr`), выборка до 30 страниц,
  отчёт `to_dict()` / `format_readiness()`. `PdfToFb2Converter(check_readiness=True)`
  теперь падает с `Fb2ConversionError` на скане без текстового слоя (вместо
  пустого FB2), предупреждает в `logging` о `partial`/`broken_text` и отдаёт
  отчёт в свойстве `readiness`; отключается `check_readiness=False`. CLI:
  `pyfb2 pdf-check book.pdf [--json] [--sample N]` и `pyfb2-pdf-check`.
  Документация — `doc/pdf_readiness.md`; тесты — `pyFB2/tests/test_pdf_readiness.py`
  (22 теста).
- **Конвертер Markdown → HTML** (`pyFB2/markdown_to_html.py`,
  `pas/markdown_to_html.pas`): классы `MarkdownToHtmlConverter` /
  `TMarkdownToHtmlConverter` собирают самостоятельный HTML5-документ
  (doctype, `<head>` с встроенным CSS, `<body>`). Разбор Markdown выполняет
  существующий `MarkdownToFb2Converter`, а полученные структуры FB2
  рендерятся в HTML: шапка книги (название, авторы, жанры, обложка,
  аннотация), вложенное оглавление `<nav class="toc">`, секции
  `<section>` с заголовками `<h2>`…`<h6>`, цитаты, стихи, таблицы, эпиграфы,
  inline-разметка (`<strong>`, `<em>`, `<del>`, `<code>`, `<sub>`/`<sup>`,
  ссылки). Блоки кода в заборах отдаются как `<pre>` (сохраняют пробелы),
  Obsidian-выноски — как `<table class="callout">` с цветным заголовком
  `<th class="callout-<тип>">`. Изображения выгружаются в `image_dir`
  (или встраиваются `data:`-URI при `inline_images=True`). API повторяет
  `Fb2ToHtmlConverter`: `convert()`, `write()`, `save_images()`, параметры
  `include_toc`, `toc_title`, `heading_offset`, `max_heading_level`, `css`.
  CLI: `pyfb2-md2html` (Python) и `markdowntohtml_cli` (`make mdhtml`).
- **Python-версия `markdown_to_fb2` догнала Pascal**: блоки кода в заборах
  ``` / ~~~ (стиль `STYLE_PRE` → `<p style="pre">`) и callout'ы Obsidian
  (`> [!TYPE] Заголовок` → таблица 1×2 со стилем `callout callout-<группа>`).
  `fb2_writer` теперь сохраняет атрибут `style` у `<p>` и `<table>`, поэтому
  разметка не теряется при сериализации FB2. `fb2_to_html.py` тоже понимает
  `style="pre"` и таблицы-выноски, так что цепочка Markdown → FB2 → HTML
  сохраняет блоки кода и цветные заголовки выносок.
- **`TFb2Viewer.LoadMarkdownText`** (`pas/fb2viewer.pas`): просмотр Markdown из
  строки — текст конвертируется в FB2 в памяти и показывается обычным потоковым
  путём (оглавление, таблицы, выноски, `<pre>`); файл по-прежнему открывается
  через `LoadFromMarkdown`/`FileName` (`.md`/`.markdown`). Картинки у строки не
  подгружаются — нет каталога. В `fb2filetreeview.pas`/`fb2filelistview.pas`
  маска Markdown вынесена в константу
  `MarkdownFileMask = '*.md;*.markdown'`, а `DefaultBookFileMask` собирается
  из неё, поэтому `.md`/`.markdown` по умолчанию видны в дереве и списке.
- **Приложение-просмотрщик `pas/demo/fb2viewer_app`** (Lazarus/LCL): готовое окно
  «дерево — просмотрщик — оглавление», чтобы не собирать читалку из компонентов
  вручную. Слева `TFb2FileTreeView` с маской `DefaultBookFileMask` + `*.pdf`
  (книги всех поддерживаемых форматов и PDF, `FollowViewer`, быстрый переход по
  набранным буквам); в центре два просмотрщика в одной панели — `TFb2PdfView`
  для PDF (движок pdfium) и `TFb2Viewer` для FB2/`.fb2.zip`/EPUB/Markdown/DOCX
  (переключение по расширению, окна не пересоздаются); справа оглавление —
  `TFb2Outline` для книги и `TFb2PdfOutline` для закладок PDF. Области разделены
  `TSplitter` (`alLeft`/`alRight`, `MinSize = 120`) и тянутся мышью. В
  статус-баре — имя файла, название книги из метаданных, «страница N из M» для
  PDF и сообщения об ошибках; `F5` перечитывает файл. Открытие — кнопками
  «Папка…»/«Файл…» или аргументом командной строки (файл либо каталог).
  Пакеты устанавливать не нужно: пути к `pas` и `thirdparty` заданы в `.lpi`
  (`LCL` + `FrameViewer09`); для PDF нужен `pdfium.dll` рядом с `.exe` — без
  него книги открываются, а PDF пишет причину в статус-бар. Проверено GUI-тестом
  (68 проверок: раскладка и сплиттеры, переключение режимов, открытие
  Markdown/FB2/PDF, наполнение оглавлений, слежение дерева, ошибки форматов).
- **Callout'ы Obsidian в Markdown** (`pas/markdown_to_fb2.pas`, `pas/fb2_html.pas`):
  конструкция `> [!NOTE] Заголовок` + следующие строки цитаты превращается в
  FB2-таблицу 1×2 — первая строка служит заголовком
  (`<th><strong>…</strong></th>`), вторая хранит текст (`<td>`); строки текста
  склеиваются через пробел, потому что в ячейках `td`/`th` по FB2 допустима
  только inline-разметка. Понимаются **все встроенные типы и синонимы**
  Obsidian (названия регистронезависимы): `note`/`info`/`abstract`/`summary`/
  `todo`, `tip`/`hint`/`important`, `warning`/`caution`/`attention`,
  `error`/`danger`/`failure`/`fail`/`bug`, `question`/`help`/`faq`,
  `success`/`check`/`done`, `example`, `quote`/`cite`. Без своего заголовка
  подставляется русское название типа («Примечание», «Совет», «Подсказка»,
  «Важно», «Предупреждение», «Осторожно», «Внимание», «Ошибка», «Опасно»,
  «Провал», «Вопрос», «Справка», «Вопросы и ответы», «Успех», «Готово»,
  «Выполнено», «Пример», «Цитата»); неизвестный тип выводится сам с заглавной
  буквы. Тип сохраняется в атрибуте `style` таблицы
  (`<table style="callout callout-warning">`), а `fb2_html` отдаёт его
  CSS-классами `callout` / `callout-<группа>` и красит строку заголовка
  (цветная полоса слева 4 px + светлый фон): note — синий, tip — бирюзовый,
  warning — жёлтый, error — красный, question — оранжевый, success — зелёный,
  example — сиреневый, quote — серый. Маркер `[!TYPE]` больше не попадает в
  текст, а обычная цитата без маркера остаётся `<cite>` → `<blockquote>`.
  Проверено тестами `mdtest` (23 типа/синонима, стиль и CSS-классы + прежние
  проверки заборов и `~~зачёркивания~~`) и GUI-тестом читалки (110 проверок).
- **EPUB, Markdown и DOCX в читалке** (`pas/fb2viewer.pas`):
  `LoadFromFile`/`FileName` распознают `.epub`, `.md`/`.markdown` и `.docx` —
  книга конвертируется в FB2 в памяти (`epub_to_fb2` / `markdown_to_fb2` /
  `docx_to_fb2` + `TFb2Writer.ToXml`) и показывается обычным потоковым путём
  (оглавление, сноски, картинки из `<binary>`), без временного каталога;
  `FileName` остаётся путём к исходному файлу, поэтому работают JSON-сессия,
  `Reload` и слежение дерева. Новые `LoadFromEpub`, `LoadFromMarkdown`,
  `LoadFromDocx` и функции `IsEpubFile`, `IsMarkdownFile`, `IsDocxFile`,
  `IsViewableBookFile`; `TFb2FileTreeView`/`TFb2FileListView` по умолчанию
  показывают `DefaultBookFileMask =
  '*.fb2;*.fb2.zip;*.epub;*.md;*.markdown;*.docx'` (`DefaultFb2FileMask` с
  прежним значением сохранена). Сборка `pyfb2viewer.lpk` компилирует
  `epub_to_fb2`, `markdown_to_fb2`, `docx_to_fb2` и их зависимости
  (`fb2_writer`, `fb2_genres`, `fb2_files`). Проверено GUI-тестом (103 проверки).
- **Быстрый переход по буквам в `TFb2FileTreeView`** (`pas/fb2filetreeview.pas`):
  когда дерево в фокусе, набранные символы накапливаются в префикс и выделяют
  следующий видимый файл/каталог, имя которого начинается с этого префикса
  (регистр не важен, кириллица через `UTF8KeyPress`). Пауза больше
  `QuickSearchTimeout` (по умолчанию 1000 мс) сбрасывает набранное, `Backspace`
  убирает последний символ, `Esc` — сбрасывает целиком, повторное нажатие той
  же буквы перебирает совпадения (как в Проводнике). Настройка `QuickSearch`
  (по умолчанию включена); программно — `SelectByPrefix`, `ResetQuickSearch`,
  `QuickSearchText`. Проверено GUI-тестом (28 проверок: выбор по префиксу,
  уточнение, перебор, `Backspace`, таймаут, отключение, `Enter`, кириллица).
- **Читалка `.fb2.zip`** (`pas/fb2viewer.pas`, `pas/fb2_archive.pas`):
  `TFb2Viewer.FileName` и `LoadFromFile` распознают ZIP и открывают книгу прямо
  из архива — без временного каталога, картинки отдаются из `<binary>` через
  `OnImageRequest`. Из архива читается только запись с FB2 (сначала читается
  оглавление ZIP — многокнижный архив в память не разворачивается);
  `FileName` остаётся путём к архиву, поэтому работают JSON-сессия чтения и
  слежение дерева. Новые `LoadFromZip`, `ZipEntry` (выбор записи, по умолчанию
  автовыбор) и `ZipEntryName`. Общие помощники — `IsZipArchive`,
  `SelectFb2Entry`, `ReadFb2FromZip`, `TEpubArchive.ListNames` и
  `TEpubArchive.LoadFromFile(..., OnlyEntry)`; `TFb2FileTreeView` и
  `TFb2FileListView` по умолчанию показывают
  `DefaultFb2FileMask = '*.fb2;*.fb2.zip'`. Проверено GUI-тестом (28 проверок:
  открытие, `ReRender`, `Reload`, сессия, многокнижный архив, список/дерево).
- **`tools/fb2_author_from_dir.py`** — простановка автора FB2 по имени каталога:
  каждый подкаталог первого уровня считается именем автора («Фамилия Имя» или
  «Фамилия Имя Отчество»), и всем FB2-файлам в нём (рекурсивно) в
  `<title-info>` записываются `<last-name>`, `<first-name>` и `<middle-name>`.
  Файлы с несколькими авторами (`<author>` больше одного) не трогаются,
  отсутствующий `<author>` добавляется после `<genre>`, порядок полей
  приводится к XSD. Сохраняются кодировка (в том числе windows-1251),
  DOCTYPE, комментарии и секции CDATA; есть `--dry-run`, `--backup`
  (копия `*.bak`) и `--clear-middle-name`.
- **Набор иконок для панели читалки** — `pas/icons/`: 10 монохромных иконок
  (PNG 16/24/32/48/64 px, прозрачный фон) для команд `TFb2ViewerToolbar`
  (`arrow-left`, `arrow-right`, `arrow-up`, `zoom-out`, `zoom-in`,
  `arrow-counterclockwise`, `search`, `chevron-down`, `clipboard`, `printer`).
  Источник — **Bootstrap Icons** (MIT, текст лицензии в
  `pas/icons/LICENSE-bootstrap-icons.txt`). Там же `pas/icons/README.md`
  (таблица «команда → иконка», пример загрузки в `TImageList`) и
  `pas/icons/tools/svg2png.py` для перегенерации из SVG (учтены
  `currentColor` и `viewBox` Bootstrap Icons).
- **Слежение дерева файлов за читалкой**: у `TFb2FileTreeView`
  (`pas/fb2filetreeview.pas`) новое свойство `FollowViewer` (по умолчанию
  `True`) — при открытии книги в связанном `TFb2Viewer` дерево само переходит
  в каталог файла и выделяет его (в т. ч. через несколько уровней вложенности),
  а парный `TFb2FileListView` показывает этот каталог. Реализовано подпиской на
  `AddDocumentLoadListener` с фильтром по `DocumentSerial` (повторные события
  того же документа не срабатывают), защитой от рекурсии «выделение → открытие
  → выделение» и пропуском повторного выбора уже выделенного файла; добавлен
  публичный метод `FollowFile(FileName)`. Проверено GUI-тестом на трёх
  каталогах (18 проверок).
- **Просмотр PDF в Lazarus** (`pas/fb2pdfview.pas`, компонент `TFb2PdfView`;
  отдельный пакет `pas/pyfb2pdfview.lpk`, вкладка «FB2»): постраничный просмотр
  на движке **pdfium** через PdfiumPascal (`TPdfPageViewControl`) и PdfiumLib
  (MPL-2.0; `pdfium.dll` — BSD-3-Clause). Возможности: режимы масштаба
  (`smFitAuto`/`smFitWidth`/`smFitHeight`/`smZoom`, `ZoomIn`/`ZoomOut`/
  `ZoomReset`), поворот, подсветка поиска по текущей странице, формы и внешние
  ссылки, пароль, JSON-сессия чтения (файл/страница/масштаб/поворот), подписки
  на загрузку документа и смену страницы (как у `TFb2Viewer`). Ошибки открытия
  не выбрасывают исключений — `LastError`/`OnLoadError`; вложенный контрол
  движка создаётся лениво, поэтому компонент ставится на форму и без
  `pdfium.dll`. Доступны `Document` (`TPdfDocument`) и `Viewer`
  (`TPdfPageViewControl`).
- **Оглавление и миниатюры PDF**: встроенный сайдбар `TFb2PdfView`
  (`ShowOutline`, `ShowThumbnails`, `SidebarWidth`, `SidebarPosition` — вкладки
  «Содержание» и «Миниатюры», сторона `spLeft`/`spRight`, сплиттер) плюс
  отдельные компоненты `TFb2PdfOutline`
  (`pas/fb2pdfoutline.pas` — дерево закладок с подсветкой текущего раздела) и
  `TFb2PdfThumbnails` (`pas/fb2pdfthumbnails.pas` — лента миниатюр, вертикальная
  или горизонтальная). Чтение закладок — новый модуль `pas/fb2pdfbookmarks.pas`
  (обход `FPDFBookmark_*`/`FPDFDest_GetDestPageIndex`, UTF-16LE заголовки,
  внешние ссылки). Клик по закладке/миниатюре переходит на страницу, смена
  страницы подсвечивает раздел и прокручивает ленту. Оба компонента
  зарегистрированы в палитре «FB2».
- `pas/README_PASCAL.md`: раздел об установке компонентов PDF (клонирование
  PdfiumLib/PdfiumPascal в `pas/thirdparty`), об их API и ограничениях, а также
  уточнение: `fb2_to_pdf` в FPC реализуем штатным `fcl-pdf` (`fppdf`) —
  внешний движок нужен только для **чтения** PDF.

- **Редактор FB2 — M4 и закрытие хвостов M3.** `fb2_edit.pas`: поиск/замена
  по книге (`FindAll` с контекстом, `ReplaceRange` с сохранением inline-стилей,
  `ReplaceAll` одной транзакцией), `NewBook` (минимальная валидная книга с
  `Modified=True`), обложка (`SetCoverImage`), inline-картинка
  (`SetInlineImageHref`), `MoveSectionTo` (перенос секции в другого родителя,
  вложить/вынести), эпиграфы стихотворения (`AddContainerBlock`/`Delete`/
  `MoveContainerItem` для `TPoem.Epigraphs`, текст эпиграфа). Passthrough
  неизвестного XML: `ExtraAttrs`/`ExtraChildren` в `TFb2Object`, неизвестные
  атрибуты, inline-элементы (`TStyleNode` с атрибутами), блочные
  (`TUnknownBlock`, сырой XML) и дочерние элементы `body`/`description`/
  `title`/`stanza`/`poem`; `CaptureBookRoot` для корня; `CloneObject` копирует
  passthrough. `fb2blocklist.pas`: виртуализация больших секций (виды только
  для видимой области, пул переиспользуемых `TFb2BlockView`, скрытый
  вид-измеритель, распорный `TPanel` для диапазона прокрутки, `ScrollBy`),
  drag&drop блоков (`DragMoveBlock`), `OnSelect`, inline-картинка под
  курсором (`InlineImageAtCaret`/`SetInlineImageAtCaret`). `fb2blockeditors.pas`:
  вложенные `poem`/`table`/`cite` в cite/epigraph, эпиграфы стихотворения
  (менеджер), подзаголовок строфы, диалог обложки `EditCoverBlock`.
  `fb2bookeditor.pas`: диалог поиска/замены с переходом к вхождению,
  «Новый», «Обложка…», «Карт.▣», drag&drop секций в дереве, предпросмотр с
  якорями `blk-N` (`fb2_html` выводит id блоков), «Только секция» (клон
  выбранной секции) и синхронизация в обе стороны, `pyfb2editor.lpk`
  (units редактора + `fb2_edit`/`fb2_inline`/`fb2_clone`/`fb2_writer`;
  зависит от `pyfb2viewer`, `FrameViewer09`, `SynEdit`). Тесты:
  `test_edit` — 251 проверка, `test_roundtrip` — 2, постоянный GUI-самотест
  `pas/tests/gui_selftest_m4` — 40 проверок (виртуализация, якоря/синхро,
  drag&drop, новая книга, диалоги с авто-подтверждением, smoke на
  `roundtrip_all.fb2` и «Атомной базе»). Python `fb2_writer.py` приведён к
  паритету по известной схеме FB2 и inline-passthrough (неизвестные inline-
  теги/атрибуты через `StyleNode.extra_attrs`); неизвестные блочные элементы
  в Python-парсере по-прежнему отбрасываются. Документация — `doc/fb2_editor.md`,
  `pas/README_PASCAL.md`, `pas/demo/README.md`, `doc/index.md`.

### Удалено
- **Мёртвый дубль в `pas/epub_to_fb2.pas`**: после финального `end.` лежала
  устаревшая копия реализаций `TEpubToFb2Converter` (`Create`, `Destroy`,
  `Reset`, `Convert`, `ToXml`, `Write`, 107 строк) — компилятор её игнорировал,
  но файл вводил в заблуждение (отличалась именами локальных переменных).
  Удалена; живой код не менялся, `fb2fromepub_cli` и пакет `pyfb2viewer`
  собираются, конвертеры и GUI-тест читалки проходят.

### Исправлено
- **`TFb2Outline`: неверная вложенность глав, если у `<body>` нет `<title>`.**
  Дерево оглавления строилось массивом `Parents` с принудительным
  «подтягиванием» уровня к уже накопленной глубине; когда первая запись
  `TocEntries` приходила с `level = 1` (у тела книги нет `<title>`, а титул
  свёрстан `<section>` — например, «Атомная база»), главы следующего уровня
  оказывались детьми первой главы, а соседние подразделы последнего уровня
  вкладывались друг в друга. Теперь `Rebuild` собирает дерево тем же стековым
  алгоритмом, что `TFb2ToHtmlConverter.BuildTocTree` (`<nav class="toc">`):
  родитель записи — ближайший предыдущий заголовок с меньшим `level`;
  корректно обрабатываются отсутствие `level 0`, пропуск уровня (секция без
  заголовка) и несколько тел без `<title>`. Проверено GUI-тестом на «Атомной
  базе» (86 узлов: полное дерево совпало с эталоном по XML, 27 глав уровня 1
  и 57 подразделов уровня 2, «Глава вторая» — снова соседка «Главы первой»)
  и синтетике (тело с `<title>`, пропуск уровня, два тела без титула;
  37 проверок).
- **`TFb2StatusBar`: счётчик глав обрезался в панели фиксированной ширины.**
  Панель «N / M» имела жёсткие 90 px — этого хватало только на двузначные
  числа, и в книгах с сотнями заголовков («100 / 250»), а также при крупном
  шрифте или высоком DPI текст обрезался. Теперь ширина считается по шрифту
  самой панели (`CounterWidth` через `TBitmap.Canvas`, безопасно до создания
  окна): базовый минимум поднят до 110 px, образец для измерения — самый
  длинный счётчик книги (число разрядов `Total`, но не меньше трёх), поэтому
  ширина не «дёргается» при переходе с главы 9 на 10 и с 99 на 100. Пересчёт
  выполняется и при смене `Font` (`FontChanged`), так что масштаб экрана учтён.
  Проверено GUI-тестом (20 проверок: базовые 110 px, трёхзначный счётчик
  влезает, раскладка не выходит за клиентскую ширину, крупный шрифт → 119 px).
- **Markdown: блоки кода в заборах больше не показываются как текст**.
  Fenced-блоки (тройные обратные кавычки и/или тильды) раньше не распознавались:
  строки `~~~` выводились обычными абзацами. Теперь `markdown_to_fb2`
  (`pas/markdown_to_fb2.pas`) собирает их в один абзац со стилем `pre`
  (`STYLE_PRE` из `fb2_structures.pas`, отступ забора снимается, как в GFM),
  `fb2_writer` сохраняет атрибут `style` у `<p>` (раньше терялся при
  сериализации), а `fb2_html` отдаёт `<p style="pre">` как HTML `<pre>` —
  движок сохраняет пробелы и переводы строк. Зачёркивание `~~текст~~`
  работало и раньше (`<style name="strikethrough">` → `<del>`). Проверено
  тестом Markdown→FB2→HTML (зачёркивание, `~~~`, ```` ``` ````, отступы в коде).
- **`TFb2ViewerToolbar` — совместимость с разными версиями HtmlViewer**:
  `ParentFont` в LCL объявлено `protected`, и одни сборки FrameViewer09
  публикуют его (тогда `FViewer.Viewer.ParentFont := False` компилировалось),
  а другие — нет (пакет не собирался: `identifier idents no member "ParentFont"`).
  Теперь доступ идёт через наследник `TFb2HtmlViewerAccess` (приведение типа,
  экземпляр не создаётся), поэтому `fb2viewertoolbar.pas` собирается с любой
  копией HtmlViewer.
- **Прокрутка очень длинных книг: переполнение при расчёте процента**. Процент
  чтения считался как `Pos * 100 div Range` в 32-битном `Integer`; при высоте
  документа больше ~21 млн px (тысячи глав + крупный шрифт) произведение
  переполнялось — в сборках с `-Cr`/`-Co` это `ERangeError`, без проверок —
  тихо неверный процент. Арифметика переведена на `Int64` в
  `TFb2Viewer.SessionToJson`, `TFb2Viewer.TryApplyPendingScroll` (там же
  `Abs(Int64(...))` для разницы диапазонов) и
  `TFb2StatusBar.ReadingProgressPercent`.
- **Диагностика `ERangeError` при быстром перетаскивании полосы прокрутки**
  (раздел «Если при прокрутке возникает `ERangeError`» в
  `pas/README_PASCAL.md`). Ошибка приходит **не** из модулей библиотеки, а из
  `HtmlViewer`, если пакет `FrameViewer09` собран с проверкой диапазона
  (`-Cr`): в `HTMLSubs.pas:13335` вызов `SetLength(Dx, N); pDx := @Dx[0];`
  выполняется для пустого фрагмента текста (`N = 0`) при включённом выравнивании
  `text-align: justify` — выход за границы `Dx`. Воспроизведено на книге
  Платонова (8,6 МБ) шквалом крупных прыжков по полосе; бисекцией CSS
  подтверждено, что триггер именно `justify` (без него ошибки нет). В README
  описаны три способа устранения (пересборка `FrameViewer09` без проверок;
  удаление `justify` из пользовательского CSS; патч `HTMLSubs.pas`), а также
  как отличить ошибку в своём коде от ошибки в стороннем пакете
  (`objdump -t ... | findstr rangeerror` и стек из сборки с `-gl`).
- **FB2 → DOCX/EPUB/HTML/MOBI/ODT**: заголовок `<title>`, состоящий из
  нескольких `<p>` (разные строки), больше не склеивается без разделителя —
  строки соединяются пробелом (в DOCX/EPUB/HTML — один заголовок со строками
  через пробел; в MOBI/ODT — один `<hN>`/`<text:h>` вместо нескольких).
  Затронуты `fb2_to_docx.py`, `fb2_to_epub.py`, `fb2_to_html.py`,
  `fb2_to_mobi.py`, `fb2_to_odt.py` и их Pascal-порты; добавлен тест
  `test_roundtrip.py::test_multiline_title_not_merged`.
- **CLI (Pascal)**: `fb2html_cli` и `fb2markdown_cli` теперь используют явно
  заданный выходной файл (2-й аргумент) и каталог изображений (3-й) — раньше
  из-за условия `ParamCount > 2` / `> 3` эти аргументы игнорировались.
- **EPUB → FB2**: разделы FB2 теперь строятся по оглавлению EPUB
  (`nav.xhtml` для EPUB3 либо `toc.ncx` для EPUB2), а не только по
  заголовкам `<h1>`–`<h6>` в XHTML. Раньше при отсутствии заголовков
  получался один безымянный `<section>` (оглавление терялось), а при
  наличии «служебных» заголовков (титульный лист и т. п.) оглавление
  засорялось лишними разделами. Заголовки, дублирующие название раздела из
  оглавления, пропускаются; вложенные заголовки дают подсекции.
  Дополнительно: пустые секции (в т. ч. только с изображением) получают
  `<empty-line>` — вывод снова валиден по XSD; `<date value>` пишется
  только для полной даты `ГГГГ-ММ-ДД`; названия разделов из NCX очищаются от
  сносочного маркера « *» и лишних пробелов. Затронуты `epub_to_fb2.py` и
  Pascal-порт `epub_to_fb2.pas`; добавлены тесты в `test_epub3.py`.
- **EPUB → FB2**: текст книги больше не теряется, если EPUB (собранный из FB2
  сторонним конвертером, например FB2EPUB) заворачивает блочное содержимое
  главы в `<span>`: такие «обёртки» теперь обходятся как контейнер, иначе
  получался FB2 с оглавлением, но без текста. Дополнительно:
  документы `spine` без записи в оглавлении распределяются по порядку
  чтения — продолжения глав (документ разбит на несколько XHTML) дописываются
  в текущую секцию, а документы после последнего раздела (сноски, приложения)
  образуют завершающую секцию; заголовок секции, продублированный в тексте
  (`<div class="title1"><p>Глава 1</p><p>КТО СУДЬИ…</p></div>`) не повторяется;
  пустой `<p/>` (`<p class="empty-line"/>`) превращается в `<empty-line>`.
  Затронуты `epub_to_fb2.py` и Pascal-порт `epub_to_fb2.pas`; добавлены тесты
  в `test_epub3.py`.


### Добавлено
- **Нормализация и пересборка: пространство имён FB2 приводится к 2.0.**
  Файлы с `http://www.gribuser.ru/xml/fictionbook/2.1` (и другими версиями
  в URI) раньше не проходили XSD-валидацию («No matching global declaration
  available for the validation root»), а `rewrite` падал с «В документе
  отсутствует элемент `<description>`». Теперь `Fb2Normalizer` заменяет
  объявления `xmlns` на 2.0 и сообщает правку `[namespace-fixed]`
  (`doc/fb2_normalizer.md`), а `Fb2Rewriter` читает такие файлы и записывает
  результат уже в пространстве 2.0 (`doc/fb2_rewrite.md`). Общая логика —
  новый модуль `fb2_namespaces.py` (`normalize_namespace_uri`,
  `normalize_namespace_declarations`, `normalize_tree_namespaces`).
- **GUI: прогресс загрузки больших книг.** `TFb2ToHtmlConverter.OnProgress`
  отдаёт 0..100 по этапам (чтение/разбор XML, отрисовка секций, выгрузка
  картинок); `TFb2Viewer.OnLoadProgress` / `AddLoadProgressListener` сообщают
  этап (`TFb2LoadStage`) и процент, `ProcessMessagesOnLoad` опционально
  прокачивает сообщения между этапами. `TFb2StatusBar` четвёртую панель теперь
  рисует как полосу прогресса: во время загрузки — прогресс загрузки, после —
  прогресс чтения; панель обновляется через `Invalidate`+`Update`, поэтому
  видна и при синхронной загрузке в главном потоке.
- **GUI: JSON-сессия чтения `TFb2Viewer`.** `SaveSessionToFile` /
  `LoadSessionFromFile` сохраняют и восстанавливают имя файла и позицию чтения
  (UTF-8 без BOM); `SessionToJson` / `ApplySession` делают то же со строкой
  JSON. Кроме абсолютной позиции и процента сохраняется якорь текущей главы со
  смещением, поэтому позиция корректно восстанавливается при изменившейся
  раскладке; если `VScrollBarRange` ещё не готов, восстановление отложенное
  (до ~10 секунд), а ручной переход его отменяет.

- **Архивы FB2** — новые модули `fb2_zip.py` (`FB2Zip`) и `fb2_unzip.py`
  (`FB2Unzip`), включённые в пакет: упаковка книг в «однокнижные» ZIP-архивы
  (`book.fb2.zip`) и распаковка архивов (извлекаются только записи `.fb2`,
  остальные игнорируются). Есть атомарная запись архива, защита от «Zip Slip»
  (`os.path.commonpath` + нормализация регистра), удаление исходников
  (`remove_source`), пропуск существующих архивов (`overwrite`), предпросмотр
  (`dry_run`), обработка файла или каталога (рекурсивно, с сохранением
  структуры через `out_dir`). Диагностика — через `logging`
  (`pyFB2.fb2_zip` / `pyFB2.fb2_unzip`), результат — `Fb2ZipResult` /
  `Fb2UnzipResult`; классы и результаты экспортируются из `pyFB2`.
  Новые подкоманды `pyfb2 zip` / `pyfb2 unzip` (всего 16) и console-scripts
  `pyfb2-zip` / `pyfb2-unzip`; тесты — `tests/test_zip_unzip.py`.

- **Порт на FreePascal** (`pas/`): портирован конвертер **Markdown → FB2** —
  `markdown_to_fb2.pas` (`TMarkdownToFb2Converter`): разбор Markdown
  (заголовки `#`/`##`/…, метаданные `**Автор:**`/`**Жанры:**`/`**Дата:**`/
  `**Язык:**`, цитаты `>`, таблицы `| … |`, стихи, изображения из файлов →
  `<binary>`) и inline-разметка (`**жирный**`, `*курсив*`, `~~зачёркнутый~~`,
  `` `код` ``, `<sub>`/`<sup>`, ссылки, картинки); сборка `TFictionBook` и
  сериализация через `TFb2Writer`. Сопоставление жанров — через
  `fb2_genres` (`GenreCodeExists`/`GenreCodeByName`, исправлен на
  `WideLowerCase` для кириллицы). CLI — `markdowntofb2_cli`; обновлены
  `Makefile` и `build_pascal.bat`. Проверено round-trip FB2 → Markdown
  (`fb2markdown_cli`) → FB2 и кросс-совместимость с Python (одинаковая
  структура для метаданных, жанров, обложки и изображений).

- **Порт на FreePascal** (`pas/`): портирована пара конвертеров **FB2 ↔ MOBI**
  (Mobipocket/Kindle KF7): `fb2_to_mobi.pas` (`TFb2ToMobiConverter`) —
  разметка текста простым HTML (Mobi7), сжатие PalmDOC (LZ77), упаковка в базу
  данных Palm (PalmDOC/MOBI/EXTH-заголовки, обложка через EXTH
  coveroffset/thumboffset) и `mobi_to_fb2.pas` (`TMobiToFb2Converter`) —
  разбор PDB, распаковка PalmDOC, встраивание изображений (`recindex` → data
  URI) и разбор HTML через `html_to_fb2`; метаданные (заголовок, авторы,
  жанры, язык, обложка) восстанавливаются из EXTH. CLI — `fb2tomobi_cli`,
  `mobitofb2_cli`; обновлены `Makefile` и `build_pascal.bat`. Проверено:
  round-trip FB2 → MOBI → FB2, байт-в-байт совпадение текстовых и
  графических записей с Python-версией (кроме случайного UID) и
  кросс-разбор MOBI обеими реализациями.

- **Порт на FreePascal** (`pas/`): портирован конвертер **HTML → FB2** —
  `html_to_fb2.pas` (`THtmlToFb2Converter`): собственный толерантный
  HTML-парсер (аналог HTMLParser, декодирование сущностей), сборка
  `TFictionBook` (заголовок/автор/жанры/обложка/аннотация из
  `<header class="book-header">`, иерархия секций по `<h1>`-`<h6>`, абзацы,
  разметка, цитаты/эпиграфы, стихи, таблицы, изображения из файлов и
  data-URI) и сериализация через `TFb2Writer`. CLI — `htmltofb2_cli`;
  обновлены `Makefile` и `build_pascal.bat`. Проверено round-trip
  FB2 → HTML (`fb2html_cli`) → FB2 и кросс-совместимость с Python (тот же HTML
  разбирается обеими реализациями).

- **Порт на FreePascal** (`pas/`): портированы конвертеры **FB2 ↔ ODT** —
  `fb2_to_odt.pas` (`TFb2ToOdtConverter`: ODF 1.2 ZIP с `mimetype` без сжатия,
  `META-INF/manifest.xml`, `content.xml`, `styles.xml`, `meta.xml`, изображения
  `Pictures/*`; заголовки `text:h`, автоматические текстовые стили, таблицы,
  картинки `draw:frame`) и `odt_to_fb2.pas` (`TOdtToFb2Converter`: чтение ODF
  через `TEpubArchive`, разбор DOM-парсером fcl-xml, стек секций по
  `text:outline-level`, стили span, таблицы, изображения → `<binary>`). CLI —
  `fb2toodt_cli` и `odttofb2_cli`; обновлены `Makefile` и `build_pascal.bat`.
  Проверено round-trip `test.fb2` и кросс-совместимость с Python (ODT-архивы
  совпадают по составу и размерам записей; Pascal читает ODT из Python и
  наоборот).

- **Порт на FreePascal** (`pas/`): портированы конвертеры **FB2 ↔ DOCX** —
  `fb2_to_docx.pas` (`TFb2ToDocxConverter`: OOXML-архив ZIP с
  `[Content_Types].xml`, `_rels/.rels`, `word/document.xml`, `word/styles.xml`,
  `word/_rels/document.xml.rels`, `docProps/core.xml`, `docProps/app.xml`,
  изображения `word/media/*`; заголовки HeadingN, таблицы, гиперссылки,
  DrawingML-картинки) и `docx_to_fb2.pas` (`TDocxToFb2Converter`: чтение
  OOXML через `TEpubArchive`, разбор DOM-парсером fcl-xml, стили HeadingN ->
  иерархия секций, таблицы, изображения -> `<binary>`, сопоставление жанров
  через `fb2_genres`). CLI — `fb2todocx_cli` и `docxtofb2_cli`; обновлены
  `Makefile` и `build_pascal.bat`. Проверено round-trip `test.fb2` и
  кросс-совместимость с Python (сгенерированный DOCX совпадает с Python
  по составу и размерам записей; Pascal читает DOCX из Python и наоборот).

- **Порт на FreePascal** (`pas/`): портированы конвертеры **FB2 ↔ FB3** —
  `fb2_to_fb3.pas` (`TFb2ToFb3Converter`: OPC-контейнер ZIP с
  `[Content_Types].xml`, `_rels/.rels`, `fb3/description.xml`, `fb3/body.xml`,
  `fb3/meta/core.xml`, связи `*.rels` и изображения `fb3/img/*`; UUID для секций
  и субъектов) и `fb3_to_fb2.pas` (`TFb3ToFb2Converter`: чтение OPC-контейнера
  через `TEpubArchive`, разбор частей DOM-парсером fcl-xml, сборка
  `TFictionBook`). CLI — `fb2tofb3_cli` и `fb3tofb2_cli`; обновлены `Makefile`
  и `build_pascal.bat`. Проверено round-trip `test.fb2` и кросс-совместимость с
  Python-версией (Pascal читает FB3 из Python и наоборот).

- **GUI: `TFb2Outline` и `TFb2FileTreeView` — свойство `Visible` в `published`.**
  У `TFb2Outline` (наследник `TCustomTreeView`, где `Visible` объявлено только
  `public`) свойство переопубликовано — теперь его можно задавать в инспекторе
  объектов и в `.lfm` (скрывать/показывать дерево). У `TFb2FileTreeView`
  (наследник `TShellTreeView`, где `Visible` уже `published`) свойство указано
  явно — для наглядности и единообразия с остальными компонентами.

- **Порт на FreePascal** (`pas/`): конвертер **FB2 → HTML** (`fb2_html.pas`,
  класс `TFb2ToHtmlConverter`) и CLI `fb2html_cli` — оглавление, двусторонние
  ссылки сносок, режим data-URI (`InlineImages`), встроенный CSS; обновлены
  `Makefile`, `build_pascal.bat`, `README_PASCAL.md`. Вывод совпадает с
  Python-версией по составу тегов, атрибутов, якорей и ссылок. Плюс
  опциональный GUI-пакет Lazarus **`fb2viewer.lpk`** (вкладка «FB2»):
  `fb2viewer.pas` (`TFb2Viewer` — просмотр FB2 на `THtmlViewer`),
  `fb2outline.pas` (`TFb2Outline` — дерево заголовков на `TTreeView` с
  навигацией) и `fb2viewer_reg.pas` (регистрация); заметка —
  `doc/fb2_viewer.md`. Конвертер `fb2_html.pas` получил потоковый вход
  (`ConvertStream`/`WriteStream`) и `BinaryByFilename`; `TFb2Viewer.LoadFromStream`
  грузит книгу без временного каталога (картинки — из памяти через
  `OnImageRequest`).
- **Порт на FreePascal** (`pas/`, продолжение): портированы библиотечные
  утилиты — `fb2_errors.pas` (иерархия `EFb2Error`), `fb2_files.pas`
  (инфраструктура обхода каталогов, чтения/записи), `fb2_encoding_scanner.pas`
  (поиск каталогов с разными кодировками), `fb2_author_scanner.pas` (поиск
  каталогов с разными авторами), `fb2_transcoder.pas` (перекодировка FB2 в
  UTF-8), `fb2_renamer.pas` и `fb2_group_renamer.pas` (переименование по
  шаблону). Модули собраны и проверены на временном дереве FB2.
- **Порт на FreePascal** (`pas/`, продолжение): портирован **SQLite-индекс
  библиотеки** — `fb2_index.pas` (класс `TFb2Index`: схема `books`/`authors`/
  `titles`/`genres`/`author_facts`/`book_text`, инкрементальный обход по
  size/mtime, поиск по метаданным через SQL-функцию `fb2_norm` — регистро- и
  ё-независимо, полнотекстовый поиск FTS5 с ранжированием BM25 и сниппетами) и
  CLI `fb2index_cli` (build/stats/authors/books/search/find/dups). Проверено на
  дереве FB2: добавление, пропуск без изменений, поиск по автору/тексту, дубли
  по SHA-1. Для работы требуется `sqlite3.dll`; FTS5 берётся из той же
  библиотеки (при её отсутствии полнотекстовый поиск отключается).
- **Порт на FreePascal** (`pas/`, продолжение): портирован **`fb2_split_merge`** —
  `fb2_split_merge.pas` (классы `TFb2Splitter`: разбиение по секциям, размеру
  или на N частей с обновлением `<title-info>`/`<document-info>` и копированием
  только используемых `<binary>`; `TFb2Merger`: слияние книг с объединением
  авторов/жанров, единым `<body>` и разрешением конфликтов `id` у `<binary>` с
  перепривязкой ссылок) и CLI `fb2splitmerge_cli` (подкоманды `split`/`merge`).
  `copy.deepcopy` заменён явными функциями клонирования структур. Проверено на
  реальной книге: разбиение в трёх режимах, повторный разбор части, слияние
  частей и слияние книги с самой собой (дубли `<binary>` получают суффикс `_N`).
- **Порт на FreePascal** (`pas/`, продолжение): портирован **`fb2_normalizer`** —
  `fb2_normalizer.pas` (класс `TFb2Normalizer`: приведение к UTF-8, порядок
  элементов по XSD, добавление обязательных полей, удаление дубликатов
  `<binary>` и битых `<image>`, схлопывание пробелов, отчёт о правках
  `TNormalizationResult`) и CLI `fb2normalizer_cli`. Вместо lxml — fcl-xml;
  восстановление XML ограничено экранированием «голых» `&`, проверка по XSD
  недоступна (в fcl-xml нет валидатора). Проверено на «грязном» файле (1251,
  CRLF, неправильный порядок, дубликаты `<binary>`, лишние пробелы — 9 правок)
  и на реальной книге (идемпотентность: повторная нормализация даёт 0 правок,
  переводы строк — LF).
- **Порт на FreePascal** (`pas/`, продолжение): начат перенос конвертеров.
  Добавлены `fb2_images.pas` (тип, расширение и размеры изображений —
  `DetectImageType`, `ImageSize`, `ScaleToWidth`; нужен конвертерам в
  контейнерные форматы) и `fb2_to_txt.pas` (`TFb2ToTxtConverter` — экспорт в
  обычный текст: метаданные, заголовки, абзацы, эпиграфы/цитаты, стихи,
  таблицы, заглушки изображений, оглавление) с CLI `fb2txt_cli`. Вывод TXT
  побайтово совпал с Python-версией; попутно найден важный нюанс — Pascal
  `Trim` не снимает NBSP, поэтому добавлен Python-совместимый `PyStrip`.
- **Порт на FreePascal** (`pas/`, продолжение): портирован конвертер в EPUB —
  `fb2_to_epub.pas` (класс `TFb2ToEpubConverter`: `TEpubBook`/`TEpubDocument`/
  `TEpubResource`, OPF 2.0 и 3.0, `toc.ncx`, `nav.xhtml`, `style.css`,
  XHTML по секциям, обложка, изображения) и CLI `fb2epub_cli` (`--epub3`).
  ZIP собирается через `TZipper` (paszlib), `mimetype` кладётся первым и без
  сжатия. Проверено на реальной книге: 36 записей архива, имена и порядок
  совпадают с Python, 35 записей побайтово идентичны; единственное отличие
  (2 байта в `content.opf`) — fcl-xml отбрасывает пробельные текстовые узлы,
  которые lxml сохраняет. Попутно выяснено: `zbase` из paszlib экспортирует
  значение `COPY` (enum `inflate_codes_mode`), перекрывающее встроенный
  `Copy`, поэтому подключать его нельзя — нужен `zstream`.
- **Порт на FreePascal** (`pas/`, продолжение): портирован обратный конвертер
  `epub_to_fb2.pas` (класс `TEpubToFb2Converter`) + два вспомогательных
  юнита: `fb2_archive.pas` (чтение ZIP в память через `TUnZipper` с
  `OnCreateStream`/`OnDoneStream` — без распаковки на диск) и
  `fb2_genres.pas` (справочник из 110 жанров, сгенерирован из
  `resources/genres.json`). Поддерживаются EPUB 2.0 и 3.0: container.xml →
  OPF, dc-метаданные, манифест, изображения → `<binary>`, обложка, обход
  spine с иерархией секций по h1–h6, таблицы, списки, pre/hr/figure,
  инлайн-разметка. CLI `fb2fromepub_cli`. Проверено на реальной книге:
  результат совпадает с Python построчно (3434 строки), все 7 бинарников
  побайтово идентичны; остаются только различия сериализации
  `fb2_writer.pas` (префикс `xlink` против `l`, порядок атрибутов, пробел
  перед `/>`) — они общие для всего вывода писателя и не влияют на XML-смысл.
  Попутно выяснено: fcl-xml НЕ заполняет `NamespaceURI`/`Prefix`/`LocalName`
  (они пусты), поэтому пространство имён Dublin Core определяется по
  `NodeName` вида `dc:title`.
- **GUI: компонент `TFb2ViewerToolbar`** (`pas/fb2viewertoolbar.pas`,
  наследник `TToolBar`) — панель читалки поверх уже готового `TFb2Viewer`:
  назад/вперёд по истории (`HistoryIndex`, доступность по `OnHistoryChange`
  движка), в начало, размер шрифта (`DefFontSize` + `Font.Size` с перерисовкой
  и сохранением позиции), поиск (`TFindDialog` + `FindEx`, вперёд/назад,
  регистр), копирование, печать (`TPrintDialog` + `TvwPrinter`) и
  `PrintPreview` в `TMetaFilePrinter`. Кнопки собираются по набору `Commands`,
  состояние — через событие `OnStateChange`.
- **GUI: доработки `TFb2Viewer`.** Добавлен `ReRender` (перерисовка текущего
  документа без повторного разбора FB2 — нужна для смены размера шрифта) и
  множественная подписка `AddDocumentLoadListener` /
  `RemoveDocumentLoadListener`; `TFb2Outline` и `TFb2ViewerToolbar` теперь
  используют её и не перекрывают друг другу `OnDocumentLoad`.
- **GUI: исправлены и проверены сборкой.** Обработчик
  `TFb2Viewer.ViewerImageRequest` имел неверную сигнатуру (`var TMemoryStream`
  вместо `var TStream`), из-за чего модуль вообще не компилировался —
  исправлено на `const SRC: ThtString; var Stream: TStream` (тип `TGetImageEvent`
  из HtmlViewer). Пакет переименован `fb2viewer.lpk` → `pyfb2viewer.lpk`:
  Lazarus для каждого пакета генерирует служебный юнит `<имя пакета>.pas` и при
  совпадении с именем компонента перезаписывает его. Теперь
  `lazbuild pas/pyfb2viewer.lpk` собирает все семь юнитов без ошибок
  (`fb2_structures`, `fb2_parser`, `fb2_html`, `fb2viewer`, `fb2outline`,
  `fb2viewertoolbar`, `fb2viewer_reg`); в пакет добавлены `printer4lazarus`
  (для `PrintersDlgs`/`vwPrint`) и регистрация `TFb2ViewerToolbar`.
- **GUI: синхронизация `TFb2Outline` ↔ `TFb2Viewer`.** Дерево заголовков теперь
  подсвечивает текущую главу при ручной прокрутке текста (колесо, клавиши,
  полоса прокрутки) и при переходе по внутренней ссылке. Обратный канал:
  `TFb2Viewer.ScrollPosition` (`VScrollBarPosition`), `TFb2Viewer.AnchorPosition`
  (`IDControl[anchor].YPosition` — та же величина, что движок использует в
  `ScrollTo` при переходе к якорю) и подписка `AddScrollListener`/
  `RemoveScrollListener`; позиция опрашивается таймером (250 мс, включён только
  при наличии документа и подписчиков), потому что HtmlViewer не сообщает о
  прокрутке колесом, клавишами и программной (событие `OnScroll` есть лишь у
  полосы прокрутки). `TFb2Outline` считает Y всех якорей один раз после
  загрузки, выделяет узел с наибольшей позицией выше верхней границы области
  чтения (`TrackMargin`, `AutoTrackScroll`), при программном выделении глушит
  `OnChange` (цикл невозможен), а при том же документе (переход по якорю, смена
  размера шрифта) не перестраивает дерево, а только пересчитывает позиции.
  Общие помощники списков подписчиков (`ListAddListener`/`ListFire`/…) вынесены
  в `fb2viewer.pas`; для `TIDObject` в uses добавлен unit `HTMLUn2`.
- **GUI: компонент `TFb2StatusBar`** (`pas/fb2statusbar.pas`, наследник
  `TStatusBar`) — статус-бар читалки: книга («Название — Автор» из
  `<description>`), текущая глава, «N из M» (номер главы / всего заголовков),
  прогресс чтения в процентах. Подписывается на загрузку документа и на
  прокрутку (как дерево), панели включаются `ShowBook`/`ShowChapter`/
  `ShowCounter`/`ShowProgress`, отступ определения главы — `TrackMargin`.
- **GUI: компонент `TFb2MetadataPanel`** (`pas/fb2metadatapanel.pas`,
  наследник `TCustomPanel`) — карточка книги: просмотр и правка `<description>`
  с записью обратно в FB2 через `fb2_writer`. Редактируются название, авторы
  (список + Имя/Отчество/Фамилия/Псевдоним, кнопки Добавить/Заменить/Удалить),
  жанры (список + выпадающий список всех 110 жанров из `fb2_genres.pas`),
  аннотация (абзац на строку), дата, язык, ключевые слова, идентификатор,
  версия и обложка (превью из `<binary>` + «Убрать обложку»). Кнопки «Открыть…/
  Сохранить/Сохранить как…/Отменить». Правки переносятся в структуру сразу при
  изменении поля, поэтому `SaveToFile` только пишет файл и не затирает правки,
  сделанные приложением напрямую в `Book`. Текст и `<binary>` сохраняются как
  есть; файл перезаписывается целиком (форматирование может измениться).
  Проверено end-to-end: загрузка `test.fb2` (кириллица корректна) → правка →
  запись → разбор результата Python-парсером (название/язык/авторы/жанры/
  обложка/2 тела/7 бинарников на месте).
- **GUI: вычисление текущей главы вынесено в `TFb2Viewer`**
  (`TocIndexOfCurrent`, `TocEntryPosition`, кэш `Y`-позиций якорей TocEntries,
  обновляется при загрузке документа) — дерево заголовков и статус-бар больше
  не дублируют эту логику (`TFb2Outline.UpdateCurrent` стал однострочным).
- **GUI: исправлена кодировка строк LCL.** На русской Windows
  `DefaultSystemCodePage = 1251`, а строки LCL — UTF-8, поэтому неявные
  конверсии `UnicodeString → AnsiString` портили кириллицу. Теперь везде явные
  `UTF8Encode`/`UTF8ToString` (тексты дерева, панели статус-бара, сообщения,
  поля карточки), а пути — через `UTF8ToSys` (иначе кириллические имена файлов
  не открывались). Также уточнено: `TImage` из `fb2_structures` перекрывает
  LCL-овский (в FPC побеждает последний юнит в `uses`) — используется
  квалифицированный `ExtCtrls.TImage`.
- Конвертер **PDF → FB2** (`pdf_to_fb2.PdfToFb2Converter`, extra `[pdf]`):
  извлекает текст через `pypdf`, восстанавливает главы по закладкам PDF,
  читает метаданные `/Info`, группирует абзацы по отступу первой строки и
  вертикальному интервалу (с переносами слов), а при отсутствии закладок
  определяет заголовки по размеру шрифта. Структура и абзацы эвристические;
  результат проходит XSD-валидацию. Подключено к CLI
  (`pyfb2 convert book.pdf book.fb2`, `pyfb2-pdf2fb2`).
- `fb2_to_pdf`: закладки PDF (outline) по заголовкам книги для быстрой
  навигации в боковой панели просмотрщика (`include_bookmarks=True` по
  умолчанию, `Fb2ToPdfConverter(include_bookmarks=False)` отключает).
  Иерархия закладок повторяет структуру секций; заголовки тел примечаний
  (сноски) в закладки не попадают.
- Двусторонние ссылки сносок в экспорте FB2 → HTML: ссылка из текста
  (``<a class="note-ref" id="noteref-…">``) и обратный переход из сноски
  (``<a class="footnote-back">↩</a>``), секции-сноски получают ``id`` из FB2
  (``Fb2ToHtmlConverter(note_links=True)`` — включено по умолчанию;
  ``note_targets()`` отдаёт список id). Обратная конвертация понимает эту
  разметку, поэтому round-trip не теряет сноски. Сносками считаются не
  только ссылки с ``type="note"``, но и любые ссылки на секции тел
  примечаний (``<body name="notes">``) — так работают файлы, где ``type``
  опущен (например, ``<a l:href="#n_2">[2]</a>``); заголовки сносок больше
  не попадают в оглавление (16 тестов).
- Поиск в индексе библиотеки: команда `pyfb2 index search` ищет по всем
  полям метаданных (автор, название, серия, жанр, год; `--by` ограничивает
  поле), регистро- и ё-независимо — `Fb2Index.search_books` возвращает
  `BookHit`.
- Полнотекстовый поиск по содержимому книг: FTS5-таблица `book_text`
  (`Fb2Index.search_text`, `pyfb2 index find`) со сниппетами и подсветкой
  совпадений, ранжированием BM25 и префиксным поиском слов (компенсация
  отсутствия русского стеммера). Текст индексируется при `build`
  (`--no-text` отключает, `--text-limit` ограничивает объём) и
  дозаполняется автоматически, если база собрана без текста.
  В `stats` добавлен счётчик «с текстом в индексе».
  Всего по обоим видам поиска — 41 тест.
- Конвертеры **FB2 ↔ ODT, FB2 ↔ MOBI, FB2 ↔ FB3** — шесть модулей
  (`fb2_to_odt`, `odt_to_fb2`, `fb2_to_mobi`, `mobi_to_fb2`, `fb2_to_fb3`,
  `fb3_to_fb2`) без внешних зависимостей:
  - **ODT** — OpenDocument 1.2: ZIP с `mimetype` (первым, без сжатия),
    `content.xml`/`styles.xml`/`meta.xml`, автоматические стили для
    разметки, изображения в `Pictures/`;
  - **MOBI** — база данных Palm: запись 0 (PalmDOC + MOBI + EXTH), текст
    блоками по 4096 байт со сжатием PalmDOC LZ77, изображения отдельными
    записями, обложка через `coveroffset`;
  - **FB3** — OPC-пакет (`[Content_Types].xml`, `_rels/*.rels`,
    `fb3/description.xml`, `fb3/body.xml`, `fb3/meta/core.xml`,
    UUID-идентификаторы секций и субъектов).
  Команда `pyfb2 convert` понимает форматы `odt`, `mobi`/`prc` и `fb3`;
  добавлены узкие скрипты `pyfb2-to-odt`, `pyfb2-odt2fb2`, `pyfb2-to-mobi`,
  `pyfb2-mobi2fb2`, `pyfb2-to-fb3`, `pyfb2-fb32fb2` (94 теста).
- Модуль `fb2_images` — определение типа и размеров изображений
  (PNG/JPEG/GIF/BMP) и масштабирование; на него переведён `fb2_web_metadata`
  (устранено дублирование `detect_image_type`).
- Команда **`rewrite`** (CLI `pyfb2 rewrite`, скрипт `pyfb2-rewrite`, класс
  `Fb2Rewriter`): пересборка FB2 «файл → структуры → файл» — канонизация
  формы (единая декларация UTF-8, отступы, порядок по XSD, удаление
  комментариев и служебных узлов). Опции: `--out`, `--out-dir`, `--suffix`,
  `--no-indent`, `--dry-run`, `--validate` (XSD-проверка **до** записи),
  `--force`, атомарная запись, пропуск неизменённых файлов (38 тестов).
- Провайдер **FantLab** в `Fb2MetadataFetcher` (библиография фантастики,
  ключ API не нужен): поиск через `search-works`, аннотация и обложка —
  через `/work/{id}`; относительные ссылки на картинки абсолютизируются
  (`absolute_image_url`). FantLab добавлен в список провайдеров по умолчанию
  (`openlibrary`, `google`, `fantlab`) и в `--provider` CLI (11 тестов).
- Единая иерархия исключений (`fb2_errors`): база `Fb2Error` и подклассы
  `Fb2ParseError`, `Fb2ValidationError`, `Fb2ConversionError`,
  `Fb2OperationError`, `Fb2NotFoundError`, `Fb2NetworkError`, `Fb2XmlError`.
  Все ошибки чтения, валидации, конвертации и операций ловятся одним
  `except Fb2Error`, при этом классы наследуют `ValueError`/`RuntimeError`/
  `LookupError`, поэтому старые обработчики продолжают работать.
  Все классы экспортируются из `pyFB2` (13 тестов).
- Тесты для ранее непокрытых модулей: `fb2_index` (27), `fb2_transcoder` (34),
  `fb2_renamer`/`fb2_group_renamer` (18), `fb2_author_scanner`/
  `fb2_encoding_scanner` (24), `fb2_wiki` (28).
- Модуль `fb2_xml` — безопасный разбор XML (`parse_xml`, `parse_xml_text`,
  `Fb2XmlError`), 19 тестов.
- **GUI: компонент `TFb2RenameList`** (`pas/fb2renamelist.pas`, наследник
  `TCustomPanel`) — предпросмотр переименования FB2 «было → станет» поверх
  `fb2_renamer`/`fb2_group_renamer`. Выбирается каталог (кнопка «Обзор…»),
  задаются шаблон имени, при желании — шаблон подкаталога и флаг «Рекурсивно».
  Кнопка «Предпросмотр» обходит тот же набор файлов, что и
  `TFB2GroupRenamer.RenameAll`, и строит таблицу (`TListView`: «Было»,
  «Станет», «Примечание») теми же объектами `TFB2Renamer`, что и настоящее
  переименование, — на диске при этом ничего не меняется. Файлы, которые
  прочитать/переименовать нельзя (нет `<title-info>` и т. п.), показываются с
  причиной в колонке «Примечание». Кнопка «Переименовать» выполняет
  переименование (по каждому файлу — `TFB2Renamer.Rename`; ошибки не прерывают
  обработку), результат отражается в таблице и в строке состояния. Свойства:
  `StartDir`, `Template`, `OutDir`, `Recursive`, `OnRenamed`; методы
  `BuildPreview`, `RenameAll`, `PreviewCount`, `PreviewErrors`, `EntryAt`.
  Компонент добавлен в пакет `pyfb2viewer.lpk` (вкладка «FB2»).
- **GUI: `TFb2Viewer` пишет на диск только используемые картинки.**
  `TFb2ToHtmlConverter` получил свойство `OnlyUsedImages` (по умолчанию `False` —
  выгружаются все `<binary>`, как `save_binaries` в Python); просмотрщик
  включает его, поэтому во временный каталог попадают лишь те картинки, что
  реально оказались в `<img src>`. Для книг с большим числом неиспользуемых
  `<binary>` это экономит десятки мегабайт и время (пример — `test.fb2`: 525
  бинарников, а ссылка в тексте только на обложку). Уточнено и в
  `doc/fb2_viewer.md`, что HtmlViewer **поддерживает** `data:`-URI
  (`data:image/…;base64,` декодируется в `THtmlDocument.GetTheBase64`), то есть
  `InlineImages = True` рабочий.
- **GUI: компоненты `TFb2FileTreeView` и `TFb2FileListView`** — навигация по
  библиотеке FB2 на базе shell-компонентов LCL; оба в пакете `pyfb2viewer.lpk`
  (вкладка «FB2»).
  - `pas/fb2filetreeview.pas` (`TShellTreeView`) — дерево файловой системы,
    показывающее только FB2-файлы: каталоги видны всегда (иначе до файлов не
    добраться), файлы фильтруются по маске `FileMask` (по умолчанию `*.fb2`,
    несколько шаблонов через `;`, регистр не важен); пользовательский
    `OnAddItem` вызывается после фильтра. Есть `SelectedFilePath` (путь
    выбранного файла), `HideEmptyDirs` (не показывать каталоги без FB2 — ни
    прямо, ни в подкаталогах; результат обхода кэшируется, сброс —
    `ClearDirCache`, объём обхода ограничен `HideEmptyDirsScanLimit`, по
    умолчанию 100000 — чтобы не «зависать» на гигантских деревьях) и
    `SelectFile` (раскрыть дерево до книги и выделить её).
    Свойство `Viewer` связывает дерево с читалкой `TFb2Viewer`: при
    `AutoOpen = True` (по умолчанию) книга открывается по двойному щелчку или
    Enter, вручную — `OpenSelectedFile`. Конструктор включает
    `ObjectTypes := [otFolders, otNonFolders]` (по умолчанию `TShellTreeView`
    показывает только каталоги).
  - `pas/fb2filelistview.pas` (`TShellListView`) — парный список файлов
    каталога с той же маской (по умолчанию `*.fb2`): `Path` (синоним `Root`),
    `SelectedFilePath`, `SelectedFilePaths` (для `MultiSelect`); связывается с
    деревом через унаследованное `ShellTreeView`.

- **GUI: CSS в `TFb2Viewer`.** У компонента появились свойства `Css` (свой
  CSS-текст; пусто по умолчанию — используется встроенный `DEFAULT_CSS`) и
  `CssFile` (внешний `.css`-файл, UTF-8/UTF-16 с BOM или без; если задан и
  читается — применяется вместо `Css`), методы
  `LoadCssFromString`/`LoadCssFromFile`/`ResetCss` и функция `EffectiveCss`
  (приоритет: файл → `Css` → `DEFAULT_CSS`). Смена CSS перерисовывает документ
  **без повторного чтения и разбора FB2**: в `fb2_html.pas` добавлены
  `TFb2ToHtmlConverter.RenderHtml` (пересборка HTML из уже разобранного дерева)
  и свойство `Css` — текст, якоря `sec-N`, ссылки сносок и оглавление остаются
  теми же, `DocumentSerial` не растёт (дерево заголовков не перестраивается),
  позиция чтения сохраняется, а в файловом режиме заново пишется `book.html`.
  Проверено сборкой пакета (`lazbuild pas/pyfb2viewer.lpk`) и функциональным
  тестом на `test.fb2`: высота документа 394 886 с `DEFAULT_CSS` против
  1 135 631 со своим CSS; `RenderHtml` идемпотентен, а при смене `Css`
  отличается только блоком `<style>`. Заодно уточнено, что именно из CSS
  понимает движок: селекторы (тег/класс/id/потомки/группы), шрифты,
  интерлиньяж, отступы и рамки — применяются, а `max-width`, `text-indent` и
  `border-radius` игнорируются (таблица — в `doc/fb2_viewer.md`).

- **GUI: `TFb2Outline` — `TImageList` как поставщик картинок для узлов.**
  У `TCustomTreeView` свойства `Images`/`StateImages` и события
  `OnGetImageIndex`/`OnGetSelectedIndex` объявлены только `public`, поэтому в
  инспекторе объектов (и в `.lfm`) их не было — теперь они переопубликованы.
  Компонент сам раздаёт картинки по уровню заголовка: `BodyImageIndex`
  (тело книги, level 0), `ChapterImageIndex` (главы, level 1),
  `SubchapterImageIndex` (подглавы, level ≥ 2), текущая (подсвеченная) глава
  получает `CurrentImageIndex`, а её маркер в `StateImages` —
  `CurrentStateIndex`; `AutoImages` (по умолчанию `True`) отключает автораздачу,
  публичный `ApplyImages` пересобирает картинки после смены списков. Индекс
  присваивается и в `ImageIndex`, и в `SelectedIndex`: LCL рисует у
  **выделенного** узла именно `SelectedIndex`, а текущая глава выделяется
  программно — иначе её картинка исчезала бы. Индексы по умолчанию `-1`, так
  что вид дерева без назначенного `Images` не меняется. Проверено сборкой
  пакета (`lazbuild pas/pyfb2viewer.lpk`) и функциональным тестом на
  `test.fb2`: все 10 свойств/событий опубликованы, у 174 узлов картинки
  соответствуют уровням (1/108/65), при переходе по якорю картинка текущей
  главы переставляется ровно на один узел, `AutoImages = False` не трогает
  индексы, сброс `StateImages` + `ApplyImages` снимает маркеры.

### Безопасность
- Защита от «XML-бомб» (`billion laughs`): `xml.etree.ElementTree` раскрывает
  сущности из внутреннего подмножества DTD, поэтому перед разбором объявление
  `<!DOCTYPE ...>` вырезается (объявить сущности без DTD невозможно). На
  `fb2_xml` переведены `fb2_parser`, `fb2_split_merge`, `fb2_web_metadata`,
  конвертеры (`fb2_to_html/markdown/pdf/txt`, `epub_to_fb2`, `docx_to_fb2`).
  Обычные FB2 с `<!DOCTYPE FictionBook SYSTEM "FictionBook.dtd">` читаются
  как раньше.
- `fb2_normalizer`: проверка результата по XSD выполняется парсером
  с `resolve_entities=False`/`no_network=True`.

### Изменено
- **GUI: `TFb2StatusBar.ShowProgress` по умолчанию `False`.** Панель прогресса
  (загрузка книги, затем прогресс чтения) больше не занимает место по
  умолчанию — её включает `S.ShowProgress := True`. Остальные панели (книга,
  текущая глава, счётчик «N / M») видны, как и раньше.
- Диагностика библиотеки переведена с `print` на `logging` (логгеры
  `pyFB2.<модуль>`, `NullHandler` в `pyFB2/__init__.py`): `Fb2Index`,
  `Fb2AuthorScanner`, `Fb2EncodingScanner`, `FB2GroupRenamer`,
  `Fb2MetadataFetcher`. Без настройки логирования библиотека молчит; CLI
  настраивает вывод сам (`pyfb2 index -v`), в README добавлен раздел
  «Логирование».
- **GUI: `TFb2Viewer` и `TFb2Outline` — переопубликованы `Align` и `Anchors`.**
  Унаследованные от «Custom»-базовых классов (`TCustomPanel`/`TCustomTreeView`)
  эти свойства были только `public` (доступны в коде, но не видны в инспекторе
  объектов Lazarus). Теперь они в `published`-секции компонентов — задаются на
  этапе дизайна и сохраняются в `.lfm`. Поведение в рантайме не изменилось.

### Исправлено
- **`TFb2Outline` не перестраивался при загрузке новой книги.** Дерево решало,
  «тот же это документ или новый», сравнивая **указатель** конвертера
  (`FViewer.Converter = FLastConverter`), а `TFb2Viewer.LoadFromFile`
  освобождает и создаёт конвертер заново — аллокатор возвращает тот же адрес
  (проверено: `FreeAndNil` + `Create` дают тот же указатель), поэтому новый
  документ выглядел как прежний и оглавление оставалось от предыдущей книги.
  В `TFb2Viewer` добавлен счётчик документа `DocumentSerial` (растёт при каждой
  загрузке), и `TFb2Outline` сравнивает его. Та же замена сделана во внутреннем
  кэше позиций заголовков (`TocPositionsValid`), страдавшем тем же дефектом.
- `fb2_writer`: атрибут ``type`` у ссылок (``<a type="note" l:href="#…">``)
  больше не теряется при сериализации — сноски и другие типизированные
  ссылки переживают round-trip «структуры → XML».
- `fb2_parser`: текст внутри `<td><p>…</p></td>` (ячейка таблицы с абзацем —
  частый вариант в реальных файлах) больше не теряется: новый
  `_parse_cell_markup` переносит содержимое вложенных блоков, поэтому
  таблицы перестали быть пустыми и в DOCX/ODT-экспорте, и в индексе.
- `FB2Renamer`: ошибки чтения/разбора FB2 теперь поднимаются как `RuntimeError`
  с понятным сообщением (раньше наружу летел необработанный `ParseError`).
- `FB2GroupRenamer.rename_all`: повреждённый FB2-файл больше не прерывает
  групповое переименование — ошибка сообщается, остальные файлы обрабатываются.
- `FB2Renamer`: в шаблоне `outdir` разделители каталогов (`/`, `\`) больше не
  удаляются — работает вложенная раскладка вида `${Al}/${S}`.
- `fb2_to_pdf`: внутренние ссылки (сноски вида ``<a l:href="#n_1">``) больше
  не роняют сборку PDF с ошибкой «format not resolved, probably missing URL
  scheme or undefined destination target». Для секций с ``id`` теперь
  регистрируются именованные назначения (``<a name="…"/>``), внутренние
  ссылки на них становятся кликабельными, а ссылка на отсутствующую цель
  выводится обычным текстом.
- **GUI: `TFb2Outline` не подсвечивал текущую главу при прокрутке.** Причина —
  `TFb2Viewer.AnchorPosition` использовал публичное `THtmlViewer.IDControl[]`,
  а оно возвращает объект только для элементов форм (`TFormControlObj`) и
  картинок (`TImageObj`); для текстовых якорей заголовков (`<hN id="sec-N">`)
  всегда `nil`, поэтому позиции всех глав были `-1` и слежение не срабатывало.
  Теперь объект берётся из `THtmlViewer.NameList` (это `IDNameList` движка) с
  чтением `YPosition` — так же, как сам движок делает в `PositionTo`. Заодно
  кэш позиций якорей сбрасывается при изменении высоты документа (асинхронная
  подгрузка картинок, изменение размера окна), чтобы `Y` заголовков не
  «уезжали».
- **Потеря иллюстраций при `normalize`/`rewrite`.** Блочные `<image>` внутри
  `<section>`/`<body>` терялись: парсер складывал все `<image>` секции в одно
  поле `Section.image` (перезапись — выживала только последняя), а
  `Fb2Writer._build_section`/`_build_body` это поле вообще не выводили. В
  реальной книге (525 иллюстраций) после обработки оставалась только обложка.
  Теперь парсер читает «главную» картинку секции в `Section.image`, а все
  остальные — блочным контентом (`Section.content`); писатель выводит `image`
  (для `body` — первым, для `section` — после эпиграфов) и `annotation` секции.
  Заодно `Fb2Normalizer` больше не включает `image` в порядок элементов секции
  — иначе сортировка сдвигала все иллюстрации в начало секции. Исправлено и в
  Pascal-порте (`fb2_parser.pas`, `fb2_writer.pas`, `fb2_normalizer.pas`).
  Проверено на книге из 525 иллюстраций: `normalize` → `rewrite` сохраняет все
  картинки в исходном порядке, в HTML — 525 `<img>` (было 1).
- **GUI: переход по ссылке «прыгал» к началу главы.** После клика по ссылке на
  сноску (или обратно в текст) вид сначала перемещался к сноске, а затем
  внезапно уезжал к началу текущей главы (в книге со сносками — к «Примечания»).
  Причина: `TFb2Outline` подсвечивает текущую главу программно
  (`Node.Selected := True`), но LCL `TTreeView` шлёт `OnChange` **отложенно** —
  `InternalSelectionChanged` включает таймер (1 мс), и только потом
  `ChangeTimer` вызывает `Change(Node)` → `OnChange`. Флаг `FUpdating` к этому
  моменту уже сброшен, поэтому `TreeChange` вызывал `GoToAnchor` и уводил вид к
  главе. Теперь дерево запоминает узел, выделенный программно
  (`FIgnoreChange`), и игнорирует ровно его `OnChange`.
- **GUI: навигация по оглавлению без перезагрузки документа.** `TFb2Viewer.GoToAnchor`
  теперь берёт Y якоря (`AnchorPosition`) и присваивает его `VScrollBarPosition`
  (движок внутри делает `ScrollTo(YPosition)` — ровно то же, что и `PositionTo`
  при переходе по `#anchor`), поэтому нет повторного разбора и раскладки HTML:
  переход мгновенный и без «мигания». Прежний путь (перезагрузка строки с
  `'#anchor'`) остался как фолбэк для якоря, которого нет в разобранном
  документе. Проверено на тестовой книге: `AnchorPosition('sec-2')=1127`,
  `GoToAnchor('sec-2')` → позиция `1127` (было `0`), текущая глава определяется
  верно; переход назад к `sec-1` и неизвестный якорь отрабатывают корректно.
- **GUI: возврат «из сноски в текст» уезжал в конец книги.** Причина —
  HtmlViewer неверно определяет Y у **инлайновых** якорей (`id` на `<a>`/`<span>`
  внутри абзаца): для них создаётся `TChPosObj`, `FindDocPos` не находит позицию
  и `ThtDocument.FindDocPos` возвращает `Len` (конец документа) — поэтому все
  обратные ссылки сносок вели в конец книги. Исправлено с двух сторон:
  (1) `fb2_html.pas` больше не вешает `id` на саму ссылку-сноску, а даёт
  **блочный** якорь абзацу с первой ссылкой на сноску (`<p id="noteref-nN">`) и
  ведёт обратные ссылки на него — блочные якоря HtmlViewer позиционирует
  корректно; (2) `TFb2Viewer` (`HandleInternalLink`) при клике по ссылке-сноске
  запоминает точную позицию чтения и при клике по обратной ссылке возвращает к
  ней (если позиция не запоминалась, переход делает движок по блочному якорю).
  Проверено на книге со 107 сносками: все обратные ссылки указывают на
  существующие блочные якоря (0 «висячих»); «из сноски 43 в текст» → y=19330
  (абзац со ссылкой), а не 56838 (конец); при предварительном клике по ссылке
  возврат точный (`saved=1087` → `back pos=1087`, `exact=TRUE`).

## [0.1.2] — 2026-10-04

Первая зафиксированная версия библиотеки.

### Добавлено
- **Разбор и запись FB2**: `Fb2Parser` (структуры по XSD FictionBook 2.0,
  идентификаторы глав) и `Fb2Writer` (сериализация, round-trip).
- **Валидация** по XSD — `Fb2Validator` (lxml), подробный отчёт об ошибках.
- **Нормализация/авто-исправление** — `Fb2Normalizer`: приведение к UTF-8,
  порядок элементов по XSD, обязательные поля, дубликаты `<binary>`,
  пробелы, битые ссылки на изображения, восстановление некорректного XML.
- **Конвертеры**: EPUB 2.0/3.0, DOCX, Markdown, HTML (в обе стороны);
  экспорт в TXT и PDF (reportlab).
- **Индекс библиотеки** — `Fb2Index` (SQLite): сбор, статистика, топ авторов,
  жанры, дубликаты, поиск по автору.
- **Перекодировка** — `Fb2Transcoder` (например, windows-1251 → UTF-8).
- **Переименование** — `FB2Renamer` и `FB2GroupRenamer` (шаблоны `${Al}`, `${Tt}`, …).
- **Сканеры** — авторов (`Fb2AuthorScanner`) и кодировок (`Fb2EncodingScanner`).
- **Разбиение и слияние** — `Fb2Splitter` (по главам, размеру, на N частей) и
  `Fb2Merger` (объединение метаданных, разрешение конфликтов `<binary>`).
- **Сетевые функции**: `Fb2MetadataFetcher` — обложки и аннотации из
  Open Library и Google Books (только стандартная библиотека);
  `WikipediaAuthor` — статья об авторе в Markdown.
- **CLI**: единая команда `pyfb2` (`fb2tools`, 13 подкоманд) и узкие
  console-scripts (`pyfb2-to-epub`, `pyfb2-validate`, …).
- **Инфраструктура**: `py.typed` (PEP 561), проверка типов mypy,
  сборка sdist/wheel, тесты (151), CI (ruff + pytest на Python 3.11–3.13).
- **Документация** (`doc/`) и **частичный порт на FreePascal** (`pas/`):
  структуры, парсер, writer, markdown.

### Изменено
- Версия берётся из `pyFB2.__version__` (единый источник, `dynamic` в pyproject).

### Исправлено
- `fb2_group_renamer`: файлы искались по одному имени вместо полного пути —
  групповое переименование работало лишь при совпадении рабочего каталога.
- `Fb2MetadataFetcher.save_cover`: путь без расширения теперь трактуется
  как каталог (раньше создавался файл с именем каталога).
- `strip_html`: `&nbsp;` не нормализовался (неверный порядок операций).
- Уточнены аннотации типов в парсере и конвертерах (mypy без замечаний).
