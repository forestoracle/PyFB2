# Markdown → HTML

Конвертер собирает самостоятельный HTML5-документ из Markdown. Разбор
Markdown выполняет существующий `MarkdownToFb2Converter`, а полученные
структуры FB2 рендерятся в HTML — поэтому Markdown → HTML и Markdown → FB2
понимают разметку одинаково (`md → структуры FB2 → HTML`).

## Публичный API (в стиле `Fb2ToHtmlConverter`)

```python
from pyFB2.markdown_to_html import MarkdownToHtmlConverter

converter = MarkdownToHtmlConverter(image_dir="images", include_toc=True)
html = converter.convert("book.md")            # → HTML-строка
path = converter.write("book.md", "book.html")  # → файл + выгрузка картинок
converter.save_images("some_dir")             # отдельная выгрузка изображений

# единый самодостаточный файл (картинки — data-URI):
html = MarkdownToHtmlConverter(inline_images=True).convert("book.md")
```

В FreePascal API повторяет `fb2_html.pas`:

```pascal
var C: TMarkdownToHtmlConverter;
begin
  C := TMarkdownToHtmlConverter.Create('images');   // ImageDir
  try
    C.Write('book.md', 'book.html');
    WriteLn('Изображений: ', C.Images);
  finally
    C.Free;
  end;
end;
```

## Что поддерживается

| Markdown | HTML |
|---|---|
| `# Заголовок` | `<title>` и `<h1 class="book-title">` |
| `**Автор:**`, `**Жанры:**`, `**Дата:**`, `**Язык:**` | шапка книги (автор, жанры, `<html lang>`) |
| `##` … `######` | `<section>` + `<h2>`…`<h6>` + `<nav class="toc">` |
| `> цитата` | `<blockquote>` |
| `> [!NOTE] Заголовок` + строки | `<table class="callout">`, заголовок `th.callout-<группа>` |
| ` ``` ` / `~~~` | `<pre>` (пробелы и переводы строк сохраняются) |
| `**жирный**`, `*курсив*`, `~~зачёркнутый~~` | `<strong>`, `<em>`, `<del>` |
| `` `код` ``, `<sub>`, `<sup>` | `<code>`, `<sub>`, `<sup>` |
| `[текст](url)` | `<a href="url">` |
| `![alt](src)` | `<img>` (обложка — `div.cover`, внутри текста — `<img>`) |
| строки с двумя пробелами в конце | стихи: `div.poem > div.stanza > p.verse` |
| таблица `\| … \|` | `<table>` с `<th>` в первой строке |

Типы выносок Obsidian и их группы (цвет заголовка в `DEFAULT_CSS`): `note`,
`tip`, `warning`, `error`, `question`, `success`, `example`, `quote`.
Синонимы (`info`, `hint`, `caution`, `danger`, `faq`, `check`, …) сведены к
этим группам; неизвестный тип получает заголовок с заглавной буквы и группу
`note`.

## Параметры конструктора

| Параметр | По умолчанию | Назначение |
|---|---|---|
| `image_dir` | `"images"` | подкаталог для картинок относительно `.html` (`""` — рядом) |
| `heading_offset` | `2` | уровень `<hN>` для секций верхнего уровня (2 — под названием книги) |
| `max_heading_level` | `6` | максимальная глубина заголовков |
| `include_toc` | `True` | вставлять оглавление |
| `toc_title` | `"Оглавление"` | заголовок блока оглавления |
| `include_annotation` | `True` | выводить аннотацию (вводная цитата) |
| `include_epigraphs` | `True` | выводить эпиграфы |
| `include_cover` | `True` | выводить обложку (`![Обложка](…)`) |
| `inline_images` | `False` | встраивать картинки как `data:`-URI |
| `css` | `DEFAULT_CSS` | содержимое `<style>` |

В Pascal те же параметры идут в `constructor Create` (позиционно, как в
`TFb2ToHtmlConverter`); `DEFAULT_CSS` экспортируется из модуля.

## Оглавление

Заголовки получают якоря `sec-1`, `sec-2`, …; из них строится вложенный
список:

```html
<nav class="toc">
  <h2>Оглавление</h2>
  <ul><li><a href="#sec-1">Первая глава</a><ul><li><a href="#sec-2">Подглава</a></li></ul></li></ul>
</nav>
```

Плоский список заголовков последней конвертации доступен как
`converter.toc_entries` (Python) / `TocEntries` (Pascal).

## Изображения

* `image_dir` не пуст — файлы пишутся в `<каталог .html>/<image_dir>`, в
  HTML ссылки вида `images/cover.png`;
* `inline_images=True` — картинки встраиваются в HTML как
  `data:<content-type>;base64,…` (один файл, без каталога изображений);
* `save_images(base_dir)` — отдельная выгрузка (полезно, если HTML уже
  записан).

## Командная строка

```
pyfb2-md2html book.md [book.html] [images]
markdowntohtml_cli book.md [book.html] [images]
```

По умолчанию выходной файл создаётся рядом с исходным (расширение `.html`),
каталог изображений — `images`, оглавление включено. В Pascal сборка:
`make mdhtml` (или `build_pascal.bat`).

## Ограничения

* Это не полный CommonMark: поддерживается подмножество, которое понимает
  `markdown_to_fb2` (заголовки, выделения, ссылки, картинки, цитаты,
  выноски, таблицы, стихи, блоки кода). Списки, сноски и HTML-вставки не
  интерпретируются.
* Внутри цитаты (`>` ) разбираются только абзацы, таблицы, стихи и блоки
  кода — вложенные цитаты и выноски Obsidian остаются текстом (как и в
  `markdown_to_fb2`).
* Жанры в шапке выводятся кодами FB2 (например, `prose`) — так же, как их
  показывает `fb2_to_html`.
