"""Преобразование Markdown в самостоятельный HTML-документ.

Модуль предоставляет класс :class:`MarkdownToHtmlConverter`. Разбор Markdown
выполняет :class:`~markdown_to_fb2.MarkdownToFb2Converter` (заголовки,
метаданные, цитаты и выноски Obsidian, таблицы, стихи, блоки кода,
изображения и inline-разметка), после чего полученные структуры FB2
рендерятся в HTML5:

    * ``# Заголовок``              -> ``<title>`` и ``<h1 class="book-title">``;
    * ``**Автор:**``, ``**Жанры:**`` -> шапка книги (автор, жанры, обложка,
      аннотация);
    * ``##`` и глубже              -> ``<section>`` + ``<h2>``…``<h6>`` +
      автоматическое оглавление (``<nav class="toc">``);
    * ``> цитата``                 -> ``<blockquote>``; ``> [!NOTE] …`` ->
      ``<table class="callout">`` с цветным заголовком по типу;
    * блоки кода в заборах ``` или ~~~ -> ``<pre>``;
    * ``**жирный**``, ``*курсив*``, ``~~зачёркнутый~~``, `` `код` ``,
      ``<sub>``/``<sup>``, ``[текст](url)`` -> inline-разметка;
    * ``| … |``                    -> ``<table>``;
    * строки с двумя пробелами в конце -> стихи (``div.poem``);
    * ``![alt](src)``              -> ``<img>``: файлы в ``image_dir`` или
      встроенные ``data:``-URI (режим ``inline_images=True``).

Пример::

    >>> from markdown_to_html import MarkdownToHtmlConverter
    >>> converter = MarkdownToHtmlConverter(image_dir="images")
    >>> converter.write("book.md", "book.html")
    WindowsPath('book.html')
    >>> html = converter.convert("book.md")   # только HTML-строка
"""

from __future__ import annotations

import base64
import binascii
import sys
from dataclasses import dataclass, field
from html import escape as html_escape
from pathlib import Path
from typing import Dict, List, Optional, Union

from .fb2_errors import Fb2ConversionError
from .fb2_structures import (
    STYLE_PRE,
    Annotation,
    Binary,
    Body,
    Cite,
    EmptyLine,
    Epigraph,
    FictionBook,
    Image,
    Paragraph,
    Poem,
    Section,
    Stanza,
    StyleNode,
    Subtitle,
    Table,
    Title,
)
from .fb2_writer import TEXT_NODE
from .markdown_to_fb2 import DEFAULT_GENRE, MarkdownToFb2Converter


#: Встроенный CSS для HTML-документа (можно заменить через ``css=``).
DEFAULT_CSS = """\
body { font-family: Georgia, 'Times New Roman', serif; line-height: 1.5;
       max-width: 42em; margin: 0 auto; padding: 1em; }
h1, h2, h3, h4, h5, h6 { line-height: 1.25; }
.book-header { text-align: center; margin-bottom: 2em; }
.book-title { font-size: 1.8em; margin-bottom: 0.2em; }
.book-author { font-style: italic; margin: 0; }
.book-genres { color: #666; font-size: 0.9em; }
.toc { border: 1px solid #ccc; border-radius: 4px; padding: 1em 1.5em;
       margin: 1em 0 2em; background: #f9f9f9; }
.toc h2 { margin-top: 0; font-size: 1.2em; }
.toc ul { list-style: none; padding-left: 1.2em; margin: 0.3em 0; }
.toc a { text-decoration: none; color: #0645ad; }
.toc a:hover { text-decoration: underline; }
p { margin: 0; text-indent: 1.2em; }
p.subtitle { text-align: center; font-weight: bold; text-indent: 0; margin: 1em 0; }
p.empty-line { text-indent: 0; height: 1em; }
pre { margin: 0.6em 0; font-size: 0.92em; overflow-x: auto; }
blockquote { margin: 1em 2em; }
blockquote.epigraph { font-style: italic; }
.poem { margin: 1em 2em; }
.poem .verse { text-indent: 0; }
.poem .poem-title { text-align: center; font-weight: bold; text-indent: 0; }
.text-author { text-align: right; font-style: italic; text-indent: 0; }
.annotation { border-left: 3px solid #ccc; padding-left: 1em;
              margin: 1em 0; font-style: italic; }
table { border-collapse: collapse; margin: 1em auto; }
td, th { border: 1px solid #888; padding: 0.2em 0.5em; }
th { background: #eee; }
table.callout { margin: 1em 0; }
th.callout-note { background: #e8f0fe; border-left: 4px solid #4a6fd4; }
th.callout-tip { background: #e6f6f2; border-left: 4px solid #2aa889; }
th.callout-warning { background: #fdf3e0; border-left: 4px solid #d99b28; }
th.callout-error { background: #fdeaea; border-left: 4px solid #d64545; }
th.callout-question { background: #fff3e6; border-left: 4px solid #e08a2e; }
th.callout-success { background: #eaf7ea; border-left: 4px solid #3aa03a; }
th.callout-example { background: #f3ecfb; border-left: 4px solid #8a5cd1; }
th.callout-quote { background: #f1f1f1; border-left: 4px solid #999999; }
img { max-width: 100%; height: auto; }
.cover { text-align: center; margin: 1em 0; }
.image { text-align: center; margin: 1em 0; }
"""


@dataclass
class _TocNode:
    """Узел дерева оглавления."""

    anchor: Optional[str]
    title: Optional[str]
    children: List["_TocNode"] = field(default_factory=list)



class MarkdownToHtmlConverter:
    """Преобразование Markdown в HTML-документ (+ выгрузка картинок).

    :param source: путь к ``.md`` (``str``/``Path``) либо сам Markdown-текст.
    :param image_dir: подкаталог для изображений относительно .html-файла
        (пустая строка — складывать изображения рядом с .html).
    :param heading_offset: уровень заголовка для секций верхнего уровня
        (2 -> ``<h2>``, чтобы не спорить с ``<h1>`` названия книги).
    :param max_heading_level: максимальная глубина заголовков (1..6).
    :param include_toc: вставлять ли оглавление.
    :param toc_title: заголовок блока оглавления.
    :param include_annotation: выводить ли аннотацию книги.
    :param include_epigraphs: выводить ли эпиграфы.
    :param include_cover: выводить ли обложку.
    :param inline_images: встраивать изображения как data-URI (единый файл).
    :param css: содержимое ``<style>`` (по умолчанию :data:`DEFAULT_CSS`).
    :param default_genre: жанр FB2 по умолчанию (если в Markdown его нет).
    :param program_used: значение ``<program-used>`` в метаданных.
    """

    def __init__(
        self,
        source: Optional[Union[str, Path]] = None,
        image_dir: str = "images",
        heading_offset: int = 2,
        max_heading_level: int = 6,
        include_toc: bool = True,
        toc_title: str = "Оглавление",
        include_annotation: bool = True,
        include_epigraphs: bool = True,
        include_cover: bool = True,
        inline_images: bool = False,
        css: str = DEFAULT_CSS,
        default_genre: str = DEFAULT_GENRE,
        program_used: str = "pyFB2",
    ) -> None:
        self.source = source
        self.image_dir = image_dir
        self.heading_offset = heading_offset
        self.max_heading_level = max_heading_level
        self.include_toc = include_toc
        self.toc_title = toc_title
        self.include_annotation = include_annotation
        self.include_epigraphs = include_epigraphs
        self.include_cover = include_cover
        self.inline_images = inline_images
        self.css = css
        self.markdown = MarkdownToFb2Converter(
            default_genre=default_genre, program_used=program_used
        )

        # Заполняется в _prepare().
        self.book: Optional[FictionBook] = None
        self._image_files: Dict[str, str] = {}
        self._binary_by_id: Dict[str, Binary] = {}

        # Заполняется в _build_html().
        self._toc_entries: List = []  # (level, anchor, title)
        self._anchor_counter: int = 0

    # --- Публичный API -----------------------------------------------------
    def convert(self, source: Optional[Union[str, Path]] = None) -> str:
        """Вернуть HTML-документ для Markdown-источника (файлы не создаются).

        :param source: путь к .md или Markdown-текст (иначе ``self.source``).
        """
        self._prepare(source)
        return self._build_html()


    def write(
        self,
        source: Optional[Union[str, Path]] = None,
        output: Optional[Union[str, Path]] = None,
        encoding: str = "utf-8",
    ) -> Path:
        """Сохранить Markdown как HTML и выгрузить изображения.

        Изображения записываются в ``<каталог .html>/<image_dir>`` (если
        ``image_dir`` не пуст) или рядом с .html-файлом.

        :param source: путь к .md или Markdown-текст (иначе ``self.source``).
        :param output: путь к выходному ``.html``; по умолчанию — рядом с
            исходным ``.md`` (или ``book.html``, если источник — текст).
        :return: путь к записанному .html-файлу.
        """
        self._prepare(source)
        html = self._build_html()

        if output is None:
            src = source if source is not None else self.source
            if isinstance(src, (str, Path)):
                output = Path(src).with_suffix(".html")
            else:
                output = Path("book.html")
        output = Path(output)
        output.parent.mkdir(parents=True, exist_ok=True)
        self.save_images(output.parent)
        output.write_text(html, encoding=encoding)
        return output

    def save_images(self, base_dir: Union[str, Path]) -> List[Path]:
        """Выгрузить изображения из ``<binary>`` в каталог.

        :param base_dir: каталог, относительно которого берётся ``image_dir``.
        :return: список путей к записанным файлам.
        """
        if self.book is None or not self.book.binaries:
            return []

        base_dir = Path(base_dir)
        target_dir = base_dir / self.image_dir if self.image_dir else base_dir
        target_dir.mkdir(parents=True, exist_ok=True)

        written: List[Path] = []
        for binary in self.book.binaries:
            filename = self._image_files.get(binary.id)
            if not filename:
                continue
            path = target_dir / filename
            try:
                path.write_bytes(base64.b64decode(binary.data))
            except (binascii.Error, ValueError):
                continue
            written.append(path)
        return written

    @property
    def toc_entries(self) -> List:
        """Плоский список заголовков последнего :meth:`convert`."""
        return list(self._toc_entries)

    # --- Подготовка --------------------------------------------------------
    def _prepare(self, source: Optional[Union[str, Path]]) -> None:
        """Разобрать Markdown и построить карту изображений."""
        if source is not None:
            self.source = source
        if self.source is None:
            raise Fb2ConversionError("Не задан источник Markdown (source)")
        self.book = self.markdown.convert(self.source)
        self._register_images(self.book.binaries)

    def _register_images(self, binaries: List[Binary]) -> None:
        """Сопоставить id ``<binary>`` уникальным именам файлов."""
        self._image_files = {}
        self._binary_by_id = {}
        used = set()
        for index, binary in enumerate(binaries):
            filename = Path(binary.id).name if binary.id else ""
            if not filename:
                filename = f"image-{index + 1}"
            stem, suffix = Path(filename).stem, Path(filename).suffix
            candidate, counter = filename, 1
            while candidate in used:
                candidate = f"{stem}_{counter}{suffix}"
                counter += 1
            used.add(candidate)
            self._image_files[binary.id] = candidate
            self._binary_by_id[binary.id] = binary


    # --- Сборка документа --------------------------------------------------
    def _build_html(self) -> str:
        """Собрать полный HTML-документ."""
        self._anchor_counter = 0
        self._toc_entries = []
        content = self._render_bodies()

        toc_html = ""
        if self.include_toc:
            tree = self._build_toc_tree(self._toc_entries)
            toc_html = self._render_toc(tree)

        parts = [
            self._html_head(),
            "<body>",
            self._render_description(),
            toc_html,
            content,
            "</body>",
            "</html>",
        ]
        return "\n".join(p for p in parts if p)

    def _html_head(self) -> str:
        """Собрать <head> с заголовком и встроенным CSS."""
        info = self.book.description.title_info if self.book and self.book.description else None
        title = info.book_title.value if info and info.book_title else "Markdown"
        lang = html_escape((info.lang if info and info.lang else "ru"), quote=True)
        return (
            "<!DOCTYPE html>\n"
            f'<html lang="{lang}">\n'
            "<head>\n"
            '<meta charset="utf-8"/>\n'
            f"<title>{html_escape(title)}</title>\n"
            f"<style>\n{self.css}</style>\n"
            "</head>"
        )

    def _render_description(self) -> str:
        """Заголовок книги, автор, жанры, обложка, аннотация."""
        info = self.book.description.title_info if self.book and self.book.description else None
        if info is None:
            return ""

        parts: List[str] = ['<header class="book-header">']
        if info.book_title is not None and info.book_title.value:
            parts.append(f'<h1 class="book-title">{html_escape(info.book_title.value)}</h1>')

        authors = "; ".join(filter(None, (self._format_author(a) for a in info.authors)))
        if authors:
            parts.append(f'<p class="book-author">{html_escape(authors)}</p>')

        if info.genres:
            genres = ", ".join(g.value for g in info.genres if g.value)
            if genres:
                parts.append(f'<p class="book-genres">{html_escape(genres)}</p>')

        if self.include_cover and info.coverpage is not None:
            for image in info.coverpage.images:
                src = self._image_src(image.href)
                if src:
                    alt = html_escape(image.alt or "Обложка", quote=True)
                    parts.append(f'<div class="cover"><img src="{src}" alt="{alt}"/></div>')

        if self.include_annotation and info.annotation is not None:
            parts.append(self._render_annotation(info.annotation))

        parts.append("</header>")
        return "\n".join(parts)

    # --- Оглавление --------------------------------------------------------
    def _new_anchor(self) -> str:
        """Выделить якорь для заголовка."""
        self._anchor_counter += 1
        return f"sec-{self._anchor_counter}"

    def _clamp_heading(self, level: int) -> int:
        """Ограничить уровень заголовка диапазоном 1..max_heading_level."""
        return min(max(level, 1), self.max_heading_level)

    @staticmethod
    def _build_toc_tree(entries: List) -> _TocNode:
        """Построить дерево оглавления из плоского списка (level, anchor, title)."""
        root = _TocNode(None, None)
        stack: List = [(0, root)]
        for level, anchor, title in entries:
            while len(stack) > 1 and stack[-1][0] >= level:
                stack.pop()
            node = _TocNode(anchor, title)
            stack[-1][1].children.append(node)
            stack.append((level, node))
        return root

    def _render_toc(self, root: _TocNode) -> str:
        """Отрисовать блок оглавления (или пустую строку)."""
        if not root.children:
            return ""
        inner = self._render_toc_tree(root)
        return (
            '<nav class="toc">\n'
            f"<h2>{html_escape(self.toc_title)}</h2>\n"
            f"{inner}\n"
            "</nav>"
        )

    def _render_toc_tree(self, node: _TocNode) -> str:
        """Рекурсивно отрисовать вложенный список оглавления."""
        if not node.children:
            return ""
        items: List[str] = []
        for child in node.children:
            sub = self._render_toc_tree(child)
            link = f'<a href="#{child.anchor}">{html_escape(child.title or "")}</a>'
            items.append(f"<li>{link}{sub}</li>")
        return "<ul>" + "".join(items) + "</ul>"


    # --- Тело книги --------------------------------------------------------
    def _render_bodies(self) -> str:
        """Отрисовать все <body> книги."""
        if self.book is None:
            return ""
        parts = [self._render_body(body) for body in self.book.bodies]
        return "\n".join(p for p in parts if p)

    def _render_body(self, body: Body) -> str:
        """Отрисовать один <body>."""
        parts: List[str] = ['<div class="body">']

        if body.title is not None:
            anchor = self._new_anchor()
            self._toc_entries.append((0, anchor, self._title_text(body.title)))
            level = self._clamp_heading(self.heading_offset)
            parts.append(
                f'<h{level} id="{anchor}">{self._render_title_html(body.title)}</h{level}>'
            )

        if self.include_epigraphs:
            for epigraph in body.epigraphs:
                parts.append(self._render_epigraph(epigraph))

        if body.image is not None:
            src = self._image_src(body.image.href)
            if src:
                parts.append(self._render_image_tag(src, body.image.alt))

        for section in body.sections:
            parts.append(self._render_section(section, self.heading_offset))

        parts.append("</div>")
        return "\n".join(p for p in parts if p)

    def _render_section(self, section: Section, level: int) -> str:
        """Отрисовать секцию с рекурсивным обходом вложенных."""
        attrs = ""
        if section.id:
            attrs += f' id="{html_escape(section.id, quote=True)}"'
        parts: List[str] = [f"<section{attrs}>"]

        if section.title is not None:
            anchor = self._new_anchor()
            self._toc_entries.append((level, anchor, self._title_text(section.title)))
            tag = f"h{self._clamp_heading(level)}"
            parts.append(
                f'<{tag} id="{anchor}">{self._render_title_html(section.title)}</{tag}>'
            )

        if self.include_epigraphs:
            for epigraph in section.epigraphs:
                parts.append(self._render_epigraph(epigraph))

        if section.image is not None:
            src = self._image_src(section.image.href)
            if src:
                parts.append(self._render_image_tag(src, section.image.alt))

        if self.include_annotation and section.annotation is not None:
            parts.append(self._render_annotation(section.annotation))

        for block in section.content:
            parts.append(self._render_block(block))

        for child in section.sections:
            parts.append(self._render_section(child, level + 1))

        parts.append("</section>")
        return "\n".join(p for p in parts if p)

    def _render_image_tag(self, src: str, alt: Optional[str]) -> str:
        """Блочное изображение по центру."""
        alt_attr = html_escape(alt or "", quote=True)
        return f'<div class="image"><img src="{src}" alt="{alt_attr}"/></div>'

    # --- Блочные элементы --------------------------------------------------
    def _render_block(self, block) -> str:
        """Отрисовать блочный элемент FB2 в HTML."""
        if isinstance(block, Paragraph):
            inner = self._render_inline(block.content)
            if block.style == STYLE_PRE:
                return f"<pre>{inner}</pre>"
            return f"<p>{inner}</p>"
        if isinstance(block, Subtitle):
            return f'<p class="subtitle">{self._render_inline(block.content)}</p>'
        if isinstance(block, EmptyLine):
            return '<p class="empty-line">&#160;</p>'
        if isinstance(block, Cite):
            return self._render_cite(block)
        if isinstance(block, Epigraph):
            return self._render_epigraph(block)
        if isinstance(block, Poem):
            return self._render_poem(block)
        if isinstance(block, Table):
            return self._render_table(block)
        if isinstance(block, Image):
            src = self._image_src(block.href)
            return self._render_image_tag(src, block.alt) if src else ""
        return ""


    def _render_cite(self, cite: Cite) -> str:
        """Цитата <cite> -> <blockquote>."""
        parts: List[str] = ["<blockquote>"]
        for item in cite.items:
            parts.append(self._render_block(item))
        for author in cite.text_author:
            parts.append(f'<p class="text-author">{self._render_inline(author.content)}</p>')
        parts.append("</blockquote>")
        return "\n".join(p for p in parts if p)

    def _render_epigraph(self, epigraph: Epigraph) -> str:
        """Эпиграф -> <blockquote class="epigraph">."""
        parts: List[str] = ['<blockquote class="epigraph">']
        for item in epigraph.items:
            parts.append(self._render_block(item))
        for author in epigraph.text_author:
            parts.append(f'<p class="text-author">{self._render_inline(author.content)}</p>')
        parts.append("</blockquote>")
        return "\n".join(p for p in parts if p)

    def _render_annotation(self, annotation: Annotation) -> str:
        """Аннотация -> <div class="annotation">."""
        parts: List[str] = ['<div class="annotation">']
        for item in annotation.items:
            parts.append(self._render_block(item))
        parts.append("</div>")
        return "\n".join(p for p in parts if p)

    def _render_poem(self, poem: Poem) -> str:
        """Стихотворение -> <div class="poem">."""
        parts: List[str] = ['<div class="poem">']
        if poem.title is not None:
            parts.append(f'<p class="poem-title">{self._render_title_html(poem.title)}</p>')
        for epigraph in poem.epigraphs:
            parts.append(self._render_epigraph(epigraph))
        for item in poem.items:
            if isinstance(item, Stanza):
                parts.append(self._render_stanza(item))
            elif isinstance(item, Subtitle):
                parts.append(f'<p class="subtitle">{self._render_inline(item.content)}</p>')
        for author in poem.text_author:
            parts.append(f'<p class="text-author">{self._render_inline(author.content)}</p>')
        if poem.date is not None and poem.date.value:
            parts.append(f'<p class="text-author">{html_escape(poem.date.value)}</p>')
        parts.append("</div>")
        return "\n".join(p for p in parts if p)

    def _render_stanza(self, stanza: Stanza) -> str:
        """Строфа -> <div class="stanza"> со строками."""
        parts: List[str] = ['<div class="stanza">']
        if stanza.title is not None:
            parts.append(f'<p class="poem-title">{self._render_title_html(stanza.title)}</p>')
        if stanza.subtitle is not None:
            parts.append(f'<p class="subtitle">{self._render_inline(stanza.subtitle.content)}</p>')
        for verse in stanza.verses:
            parts.append(f'<p class="verse">{self._render_inline(verse.content)}</p>')
        parts.append("</div>")
        return "\n".join(p for p in parts if p)

    def _render_table(self, table: Table) -> str:
        """Таблица -> <table> (таблица-выноска получает class="callout")."""
        style = table.style or ""
        is_callout = style.lower().startswith("callout")
        rows: List[str] = []
        for row in table.rows:
            cells: List[str] = []
            for cell in row.cells:
                tag = "th" if cell.is_header else "td"
                attrs = ""
                if cell.colspan is not None:
                    attrs += f' colspan="{cell.colspan}"'
                if cell.rowspan is not None:
                    attrs += f' rowspan="{cell.rowspan}"'
                if is_callout and cell.is_header:
                    css_class = html_escape(style[7:].strip(), quote=True)
                    attrs += f' class="{css_class}"'
                cells.append(f"<{tag}{attrs}>{self._render_inline(cell.children)}</{tag}>")
            rows.append("<tr>" + "".join(cells) + "</tr>")
        open_tag = '<table class="callout">' if is_callout else "<table>"
        return open_tag + "".join(rows) + "</table>"


    # --- Inline-разметка ---------------------------------------------------
    def _render_inline(self, nodes: List[StyleNode]) -> str:
        """Собрать inline-разметку HTML из списка StyleNode."""
        parts: List[str] = []
        for node in nodes:
            tag = node.tag
            if tag == TEXT_NODE:
                parts.append(html_escape(node.text or "", quote=False))
            elif tag == "strong":
                parts.append(f"<strong>{self._render_inline(node.children)}</strong>")
            elif tag == "emphasis":
                parts.append(f"<em>{self._render_inline(node.children)}</em>")
            elif tag == "strikethrough":
                parts.append(f"<del>{self._render_inline(node.children)}</del>")
            elif tag in ("sub", "sup", "code"):
                parts.append(f"<{tag}>{self._render_inline(node.children)}</{tag}>")
            elif tag == "style":
                css_class = html_escape(node.name or "", quote=True)
                parts.append(
                    f'<span class="{css_class}">{self._render_inline(node.children)}</span>'
                )
            elif tag == "a":
                href = html_escape(node.href or "", quote=True)
                parts.append(f'<a href="{href}">{self._render_inline(node.children)}</a>')
            elif tag == "image":
                src = self._image_src(node.image_href)
                if src:
                    alt = html_escape(node.image_alt or "", quote=True)
                    parts.append(f'<img src="{src}" alt="{alt}"/>')
        return "".join(parts)

    def _render_title_html(self, title: Optional[Title]) -> str:
        """Заголовок с inline-разметкой."""
        if title is None:
            return ""
        parts: List[str] = []
        for item in title.items:
            if isinstance(item, Paragraph):
                parts.append(self._render_inline(item.content))
            elif isinstance(item, EmptyLine):
                parts.append(" ")
        return " ".join(p for p in parts if p.strip())

    # --- Изображения -------------------------------------------------------
    def _image_src(self, href: Optional[str]) -> str:
        """Получить src изображения (файл или data-URI)."""
        if not href:
            return ""
        image_id = href[1:] if href.startswith("#") else href
        if self.inline_images:
            return self._image_data_uri(image_id)
        filename = self._image_files.get(image_id, Path(image_id).name)
        src = f"{self.image_dir}/{filename}" if self.image_dir else filename
        return html_escape(src, quote=True)

    def _image_data_uri(self, image_id: str) -> str:
        """Встроить изображение как data-URI (base64)."""
        binary = self._binary_by_id.get(image_id)
        if binary is None:
            return ""
        try:
            data = base64.b64decode(binary.data)
        except (binascii.Error, ValueError):
            return ""
        encoded = base64.b64encode(data).decode("ascii")
        content_type = binary.content_type or "application/octet-stream"
        return f"data:{content_type};base64,{encoded}"

    # --- Утилиты -----------------------------------------------------------
    def _title_text(self, title: Optional[Title]) -> str:
        """Текст заголовка в одну строку (для оглавления)."""
        if title is None:
            return ""
        parts: List[str] = []
        for item in title.items:
            if isinstance(item, Paragraph):
                parts.append(self._nodes_text(item.content))
        return " ".join(p for p in parts if p)

    @staticmethod
    def _nodes_text(nodes: List[StyleNode]) -> str:
        """Собрать простой текст из списка StyleNode."""
        parts: List[str] = []
        for node in nodes:
            if node.tag == TEXT_NODE:
                parts.append(node.text or "")
            else:
                parts.append(MarkdownToHtmlConverter._nodes_text(node.children))
        return "".join(parts)

    @staticmethod
    def _format_author(author) -> str:
        parts = [author.first_name, author.middle_name, author.last_name]
        return " ".join(p for p in parts if p) or (author.nickname or "")



__all__ = ["MarkdownToHtmlConverter"]


def main(argv: List[str] | None = None) -> int:
    if argv is None:
        argv = sys.argv
    if len(argv) < 2:
        print(
            "Использование: python markdown_to_html.py <файл.md> "
            "[выход.html] [каталог_изображений]",
            file=sys.stderr,
        )
        return 2

    source = argv[1]
    output = argv[2] if len(argv) > 2 else str(Path(source).with_suffix(".html"))
    image_dir = argv[3] if len(argv) > 3 else "images"

    converter = MarkdownToHtmlConverter(image_dir=image_dir, include_toc=True)
    path = converter.write(source, output)

    print("HTML:", path)
    images = len(converter.book.binaries) if converter.book is not None else 0
    print("Изображений:", images)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
