"""Сериализация структур FB2 (FictionBook) в XML FictionBook 2.0.

Модуль предоставляет класс :class:`Fb2Writer`, который принимает готовую
структуру :class:`~fb2_structures.FictionBook` и превращает её в
XML-документ FB2. Используется конвертерами (например,
``epub_to_fb2`` / ``docx_to_fb2``) как общий writer.

Пример::

    >>> from fb2_writer import Fb2Writer
    >>> xml = Fb2Writer().to_xml(book)      # строка XML
    >>> Fb2Writer().write(book, "book.fb2")  # запись в файл
    WindowsPath('book.fb2')
"""

from __future__ import annotations

import sys
import xml.etree.ElementTree as ET
from enum import Enum
from pathlib import Path
from typing import Dict, List, Optional, Union

from .fb2_structures import (
    NS_FB,
    NS_XLINK,
    NS_XML,
    Align,
    Annotation,
    Author,
    Binary,
    Body,
    Cite,
    CoverPage,
    CustomInfo,
    DateField,
    Description,
    DocGenerationInstruction,
    DocumentInfo,
    EmptyLine,
    Epigraph,
    FictionBook,
    Genre,
    Image,
    InlineImage,
    OutputDocument,
    Paragraph,
    PartShareInstruction,
    Poem,
    PublishInfo,
    Section,
    Sequence,
    ShareInstruction,
    ShareMode,
    Stanza,
    StyleNode,
    Stylesheet,
    Subtitle,
    Table,
    TextField,
    Title,
    TitleInfo,
    VAlign,
    EmptyLine as _EmptyLine,
)

#: Тег-заглушка для текстовых фрагментов внутри mixed-контента.
TEXT_NODE = "#text"

#: Регистрация пространств имён для корректной сериализации.
ET.register_namespace("", NS_FB)
ET.register_namespace("l", NS_XLINK)
ET.register_namespace("xml", NS_XML)

#: Теги с mixed/inline-контентом: их содержимое НЕ разбивается
#: переводами строк. Иначе закрывающий тег ``</a>`` (и вложенный ``<sup>``)
#: «повисает» на отдельной строке, а внутрь абзаца попадает лишний пробел.
_INLINE_TAGS = frozenset({
    "a",
    "code",
    "emphasis",
    "image",
    "p",
    "strikethrough",
    "strong",
    "style",
    "sub",
    "sup",
    "subtitle",
    "text-author",
    "v",
})


def _local_name(tag: object) -> str:
    """Вернуть локальное имя тега без пространства имён."""
    if not isinstance(tag, str):
        return ""
    return tag.rsplit("}", 1)[-1]


def _el(tag: str) -> ET.Element:
    """Новый элемент FB2 в пространстве имён по умолчанию."""
    return ET.Element(f"{{{NS_FB}}}{tag}")


def _sub(parent: ET.Element, tag: str) -> ET.Element:
    """Дочерний элемент FB2."""
    return ET.SubElement(parent, f"{{{NS_FB}}}{tag}")


def _set_attr(elem: ET.Element, name: str, value: object) -> None:
    """Установить строковый атрибут, если значение задано."""
    if value is None:
        return
    text = str(value)
    if text != "":
        elem.set(name, text)


def _set_lang(elem: ET.Element, lang: Optional[str]) -> None:
    """Установить xml:lang, если задан."""
    if lang:
        elem.set(f"{{{NS_XML}}}lang", lang)


def _enum_value(value: object) -> str:
    """Текст значения Enum (или строки)."""
    return value.value if isinstance(value, Enum) else str(value)


def _set_enum_attr(elem: ET.Element, name: str, value: object) -> None:
    """Установить атрибут-перечисление, если значение задано."""
    if value is not None:
        elem.set(name, _enum_value(value))


def _float_text(value: float) -> str:
    """Число для атрибута xs:float без лишних нулей."""
    text = f"{value:g}"
    return text


def _text_of(field: Optional[TextField], default: str = "") -> str:
    """Значение TextField или default."""
    return field.value if field is not None else default


def _indent_element(elem: ET.Element, space: str = "  ", level: int = 0) -> None:
    """Отформатировать *elem* отступами, не трогая inline/mixed-контент.

    В отличие от :func:`xml.etree.ElementTree.indent`, переводы строк НЕ
    вставляются внутрь inline-элементов (``<a>``, ``<sup>``, ``<strong>`` …)
    и элементов, содержащих текст (mixed content). Поэтому ссылка вида
    ``<a l:href="#n_1"><sup>1</sup></a>`` остаётся одной строкой, а не
    «развешивает» закрывающий тег ``</a>`` на отдельной строке.
    """
    if len(elem) == 0:
        return

    if _local_name(elem.tag) in _INLINE_TAGS or (
        elem.text is not None and elem.text.strip()
    ):
        # Inline- или mixed-контент: рекурсия без добавления пробелов.
        for child in elem:
            _indent_element(child, space, level + 1)
        return

    child_indent = "\n" + space * (level + 1)
    for child in elem:
        _indent_element(child, space, level + 1)
        if child.tail is None or not child.tail.strip():
            child.tail = child_indent

    if elem.text is None or not elem.text.strip():
        elem.text = child_indent

    last = elem[-1]
    if last.tail is None or not last.tail.strip():
        last.tail = "\n" + space * level


class Fb2Writer:
    """Сериализация :class:`FictionBook` в XML FB2.

    :param indent: форматировать ли XML отступами (по умолчанию да).
    """

    def __init__(self, indent: bool = True) -> None:
        self.indent = indent

    # --- Публичный API -----------------------------------------------------
    def to_element(self, book: FictionBook) -> ET.Element:
        """Вернуть корневой элемент <FictionBook>."""
        return self._build_root(book)

    def to_xml(self, book: FictionBook) -> str:
        """Сериализовать книгу в строку XML (с декларацией)."""
        root = self._build_root(book)
        if self.indent:
            _indent_element(root, space="  ", level=0)
        xml = ET.tostring(root, encoding="unicode")
        return '<?xml version="1.0" encoding="utf-8"?>\n' + xml

    def write(self, book: FictionBook, path: Union[str, Path]) -> Path:
        """Записать книгу в FB2-файл и вернуть путь."""
        target = Path(path)
        target.write_text(self.to_xml(book), encoding="utf-8")
        return target

    # --- Сериализация в XML ------------------------------------------------
    def _build_stylesheet(self, sheet: Stylesheet) -> ET.Element:
        """<stylesheet>."""
        elem = _el("stylesheet")
        _set_attr(elem, "type", sheet.type)
        elem.text = sheet.value
        return elem

    def _build_text_field(self, tag: str, field: Optional[TextField]) -> ET.Element:
        """textFieldType — текст + xml:lang."""
        elem = _el(tag)
        if field is not None:
            elem.text = field.value
            _set_lang(elem, field.lang)
        return elem

    def _build_date_field(self, tag: str, field: Optional[DateField]) -> ET.Element:
        """dateType — текст + value? + xml:lang."""
        elem = _el(tag)
        if field is not None:
            elem.text = field.value
            _set_attr(elem, "value", field.date_value)
            _set_lang(elem, field.lang)
        return elem

    def _build_genre(self, genre: Genre) -> ET.Element:
        """<genre match?>."""
        elem = _el("genre")
        elem.text = genre.value
        if genre.match != 100:
            elem.set("match", str(genre.match))
        return elem

    def _build_sequence(self, seq: Sequence) -> ET.Element:
        """<sequence name number? xml:lang? > + вложенные sequence*."""
        elem = _el("sequence")
        _set_attr(elem, "name", seq.name)
        if seq.number is not None:
            elem.set("number", str(seq.number))
        _set_lang(elem, seq.lang)
        for child in seq.sequences:
            elem.append(self._build_sequence(child))
        return elem

    def _build_cover_page(self, page: CoverPage) -> ET.Element:
        """<coverpage> с inline-картинками."""
        elem = _el("coverpage")
        for image in page.images:
            img = _sub(elem, "image")
            _set_attr(img, f"{{{NS_XLINK}}}href", image.href)
            _set_attr(img, f"{{{NS_XLINK}}}type", image.type)
            _set_attr(img, "alt", image.alt)
        return elem

    def _build_root(self, book: FictionBook) -> ET.Element:
        """Собрать корневой элемент <FictionBook>."""
        root = _el("FictionBook")
        for sheet in book.stylesheets:
            root.append(self._build_stylesheet(sheet))
        if book.description is not None:
            root.append(self._build_description(book.description))
        for body in book.bodies:
            root.append(self._build_body(body))
        for binary in book.binaries:
            root.append(self._build_binary(binary))
        return root

    def _build_description(self, desc: Description) -> ET.Element:
        """<description> — все секции описания в порядке XSD."""
        elem = _el("description")
        if desc.title_info is not None:
            elem.append(self._build_title_info(desc.title_info))
        if desc.src_title_info is not None:
            elem.append(self._build_title_info(desc.src_title_info,
                                              "src-title-info"))
        if desc.document_info is not None:
            elem.append(self._build_document_info(desc.document_info))
        if desc.publish_info is not None:
            elem.append(self._build_publish_info(desc.publish_info))
        for ci in desc.custom_infos:
            elem.append(self._build_custom_info(ci))
        for outp in desc.outputs:
            elem.append(self._build_output(outp))
        return elem

    def _build_title_info(self, ti: TitleInfo,
                          tag: str = "title-info") -> ET.Element:
        """<title-info> / <src-title-info>."""
        elem = _el(tag)
        for genre in ti.genres:
            elem.append(self._build_genre(genre))
        for author in ti.authors:
            elem.append(self._build_author(author))
        elem.append(self._build_text_field("book-title", ti.book_title))
        if ti.annotation is not None:
            elem.append(self._build_annotation(ti.annotation))
        if ti.keywords is not None:
            elem.append(self._build_text_field("keywords", ti.keywords))
        if ti.date is not None:
            elem.append(self._build_date_field("date", ti.date))
        if ti.coverpage is not None:
            elem.append(self._build_cover_page(ti.coverpage))
        lang = _sub(elem, "lang")
        lang.text = ti.lang or ""
        if ti.src_lang:
            src_lang = _sub(elem, "src-lang")
            src_lang.text = ti.src_lang
        for translator in ti.translators:
            elem.append(self._build_author(translator, "translator"))
        for seq in ti.sequences:
            elem.append(self._build_sequence(seq))
        return elem

    def _build_author(self, author: Author,
                      tag: str = "author") -> ET.Element:
        """<author> / <translator> / <publisher>."""
        elem = _el(tag)
        if author.first_name:
            e = _sub(elem, "first-name")
            e.text = author.first_name
        if author.middle_name:
            e = _sub(elem, "middle-name")
            e.text = author.middle_name
        if author.last_name:
            e = _sub(elem, "last-name")
            e.text = author.last_name
        if author.nickname:
            e = _sub(elem, "nickname")
            e.text = author.nickname
        for page in author.home_pages:
            e = _sub(elem, "home-page")
            e.text = page
        for email in author.emails:
            e = _sub(elem, "email")
            e.text = email
        # XSD authorType: id — дочерний элемент, не атрибут.
        if author.id:
            e = _sub(elem, "id")
            e.text = author.id
        return elem

    def _build_document_info(self, di: DocumentInfo) -> ET.Element:
        """<document-info>."""
        elem = _el("document-info")
        for author in di.authors:
            elem.append(self._build_author(author))
        if di.program_used is not None:
            elem.append(self._build_text_field("program-used", di.program_used))
        if di.date is not None:
            elem.append(self._build_date_field("date", di.date))
        for url in di.src_urls:
            e = _sub(elem, "src-url")
            e.text = url
        if di.src_ocr is not None:
            elem.append(self._build_text_field("src-ocr", di.src_ocr))
        if di.id:
            e = _sub(elem, "id")
            e.text = di.id
        version = _sub(elem, "version")
        version.text = str(di.version) if di.version is not None else "1.0"
        if di.history is not None:
            elem.append(self._build_annotation(di.history, "history"))
        for publisher in di.publishers:
            elem.append(self._build_author(publisher, "publisher"))
        return elem

    def _build_publish_info(self, pi: PublishInfo) -> ET.Element:
        """<publish-info>."""
        elem = _el("publish-info")
        if pi.book_name is not None:
            elem.append(self._build_text_field("book-name", pi.book_name))
        if pi.publisher is not None:
            elem.append(self._build_text_field("publisher", pi.publisher))
        if pi.city is not None:
            elem.append(self._build_text_field("city", pi.city))
        if pi.year:
            e = _sub(elem, "year")
            e.text = pi.year
        if pi.isbn is not None:
            elem.append(self._build_text_field("isbn", pi.isbn))
        for seq in pi.sequences:
            elem.append(self._build_sequence(seq))
        return elem

    def _build_custom_info(self, ci: CustomInfo) -> ET.Element:
        """<custom-info info-type>."""
        elem = _el("custom-info")
        _set_attr(elem, "info-type", ci.info_type)
        elem.text = ci.value
        return elem

    def _build_part_share(self, part: PartShareInstruction) -> ET.Element:
        """<part> (partShareInstructionType)."""
        elem = _el("part")
        _set_attr(elem, f"{{{NS_XLINK}}}href", part.href)
        _set_attr(elem, f"{{{NS_XLINK}}}type", part.type)
        _set_enum_attr(elem, "include", part.include)
        return elem

    def _build_output_document(self, doc: OutputDocument) -> ET.Element:
        """<output-document-class>."""
        elem = _el("output-document-class")
        _set_attr(elem, "name", doc.name)
        _set_enum_attr(elem, "create", doc.create)
        if doc.price is not None:
            elem.set("price", _float_text(doc.price))
        for part in doc.parts:
            elem.append(self._build_part_share(part))
        return elem

    def _build_output(self, outp: ShareInstruction) -> ET.Element:
        """<output> (shareInstructionType)."""
        elem = _el("output")
        _set_enum_attr(elem, "mode", outp.mode)
        _set_enum_attr(elem, "include-all", outp.include_all)
        if outp.price is not None:
            elem.set("price", _float_text(outp.price))
        _set_attr(elem, "currency", outp.currency)
        for part in outp.parts:
            elem.append(self._build_part_share(part))
        for doc in outp.output_documents:
            elem.append(self._build_output_document(doc))
        return elem

    def _build_annotation(self, annotation: Annotation,
                          tag: str = "annotation") -> ET.Element:
        """<annotation> / <history>."""
        elem = _el(tag)
        _set_attr(elem, "id", annotation.id)
        _set_lang(elem, annotation.lang)
        for block in annotation.items:
            built = self._build_block(block)
            if built is not None:
                elem.append(built)
        return elem

    # --- Содержимое книги ---------------------------------------------------
    def _build_body(self, body: Body) -> ET.Element:
        """<body>."""
        elem = _el("body")
        _set_attr(elem, "name", body.name)
        _set_lang(elem, body.lang)
        if body.image is not None:
            elem.append(self._build_image(body.image))
        if body.title is not None:
            elem.append(self._build_title(body.title))
        for epigraph in body.epigraphs:
            elem.append(self._build_epigraph(epigraph))
        for section in body.sections:
            elem.append(self._build_section(section))
        return elem

    def _build_section(self, section: Section) -> ET.Element:
        """<section> (рекурсивно).

        По XSD секция содержит либо вложенные ``<section>``, либо контент
        (``p``/``image``/...), но не то и другое одновременно. Поэтому при
        наличии и контента, и подсекций контент оборачивается в анонимную
        вложенную секцию, что сохраняет порядок и валидность схемы.
        """
        elem = _el("section")
        _set_attr(elem, "id", section.id)
        _set_lang(elem, section.lang)
        if section.title is not None:
            elem.append(self._build_title(section.title))
        for epigraph in section.epigraphs:
            elem.append(self._build_epigraph(epigraph))
        if section.image is not None:
            elem.append(self._build_image(section.image))
        if section.annotation is not None:
            elem.append(self._build_annotation(section.annotation))

        has_content = bool(section.content)
        has_sections = bool(section.sections)

        if has_content and has_sections:
            wrapper = _sub(elem, "section")
            for block in section.content:
                built = self._build_block(block)
                if built is not None:
                    wrapper.append(built)
            for child in section.sections:
                elem.append(self._build_section(child))
        else:
            for block in section.content:
                built = self._build_block(block)
                if built is not None:
                    elem.append(built)
            for child in section.sections:
                elem.append(self._build_section(child))
        return elem

    def _build_block(self, block) -> Optional[ET.Element]:
        """Блочный элемент FB2 -> XML (или None)."""
        if isinstance(block, Paragraph):
            return self._build_paragraph(block)
        if isinstance(block, Subtitle):
            return self._build_subtitle(block)
        if isinstance(block, EmptyLine):
            return _el("empty-line")
        if isinstance(block, Image):
            return self._build_image(block)
        if isinstance(block, Cite):
            return self._build_cite(block)
        if isinstance(block, Table):
            return self._build_table(block)
        if isinstance(block, Poem):
            return self._build_poem(block)
        if isinstance(block, Epigraph):
            return self._build_epigraph(block)
        return None

    def _fill_p_attrs(self, elem: ET.Element, p: Paragraph) -> None:
        """Атрибуты pType: id?, style?, xml:lang?."""
        _set_attr(elem, "id", p.id)
        _set_attr(elem, "style", p.style)
        _set_lang(elem, p.lang)

    def _build_paragraph(self, p: Paragraph) -> ET.Element:
        """<p>."""
        elem = _el("p")
        self._fill_p_attrs(elem, p)
        self._append_style(elem, p.content)
        return elem

    def _build_subtitle(self, s: Subtitle) -> ET.Element:
        """<subtitle>."""
        elem = _el("subtitle")
        _set_attr(elem, "id", s.id)
        _set_attr(elem, "style", s.style)
        _set_lang(elem, s.lang)
        self._append_style(elem, s.content)
        return elem

    def _build_title(self, title: Title) -> ET.Element:
        """<title>."""
        elem = _el("title")
        _set_lang(elem, title.lang)
        for item in title.items:
            if isinstance(item, Paragraph):
                p = _sub(elem, "p")
                self._fill_p_attrs(p, item)
                self._append_style(p, item.content)
            elif isinstance(item, EmptyLine):
                _sub(elem, "empty-line")
        return elem

    def _build_image(self, image: Image) -> ET.Element:
        """<image>."""
        elem = _el("image")
        _set_attr(elem, f"{{{NS_XLINK}}}href", image.href)
        _set_attr(elem, f"{{{NS_XLINK}}}type", image.type)
        _set_attr(elem, "alt", image.alt)
        _set_attr(elem, "title", image.title)
        _set_attr(elem, "id", image.id)
        return elem

    def _build_cite(self, cite: Cite) -> ET.Element:
        """<cite>."""
        elem = _el("cite")
        _set_attr(elem, "id", cite.id)
        _set_lang(elem, cite.lang)
        for block in cite.items:
            built = self._build_block(block)
            if built is not None:
                elem.append(built)
        for author in cite.text_author:
            elem.append(self._build_text_author(author))
        return elem

    def _build_table(self, table: Table) -> ET.Element:
        """<table>."""
        elem = _el("table")
        _set_attr(elem, "style", table.style)
        _set_attr(elem, "id", table.id)
        for row in table.rows:
            tr = _sub(elem, "tr")
            _set_enum_attr(tr, "align", row.align)
            for cell in row.cells:
                tag = "th" if cell.is_header else "td"
                td = _sub(tr, tag)
                if cell.colspan is not None:
                    td.set("colspan", str(cell.colspan))
                if cell.rowspan is not None:
                    td.set("rowspan", str(cell.rowspan))
                _set_enum_attr(td, "align", cell.align)
                _set_enum_attr(td, "valign", cell.valign)
                _set_attr(td, "style", cell.style)
                _set_attr(td, "id", cell.id)
                self._append_style(td, cell.children)
        return elem

    def _build_poem(self, poem: Poem) -> ET.Element:
        """<poem>."""
        elem = _el("poem")
        _set_attr(elem, "id", poem.id)
        _set_lang(elem, poem.lang)
        if poem.title is not None:
            elem.append(self._build_title(poem.title))
        for epigraph in poem.epigraphs:
            elem.append(self._build_epigraph(epigraph))
        for item in poem.items:
            if isinstance(item, Subtitle):
                elem.append(self._build_subtitle(item))
            elif isinstance(item, Stanza):
                elem.append(self._build_stanza(item))
        for author in poem.text_author:
            elem.append(self._build_text_author(author))
        if poem.date is not None:
            elem.append(self._build_date_field("date", poem.date))
        return elem

    def _build_stanza(self, stanza: Stanza) -> ET.Element:
        """<stanza>."""
        elem = _el("stanza")
        _set_lang(elem, stanza.lang)
        if stanza.title is not None:
            elem.append(self._build_title(stanza.title))
        if stanza.subtitle is not None:
            elem.append(self._build_subtitle(stanza.subtitle))
        for verse in stanza.verses:
            v = _sub(elem, "v")
            self._fill_p_attrs(v, verse)
            self._append_style(v, verse.content)
        return elem

    def _build_epigraph(self, epigraph: Epigraph) -> ET.Element:
        """<epigraph>."""
        elem = _el("epigraph")
        _set_attr(elem, "id", epigraph.id)
        for item in epigraph.items:
            built = self._build_block(item)
            if built is not None:
                elem.append(built)
        for author in epigraph.text_author:
            elem.append(self._build_text_author(author))
        return elem

    def _build_text_author(self, author: Paragraph) -> ET.Element:
        """<text-author>."""
        elem = _el("text-author")
        self._fill_p_attrs(elem, author)
        self._append_style(elem, author.content)
        return elem

    def _build_binary(self, binary: Binary) -> ET.Element:
        """<binary>."""
        elem = _el("binary")
        _set_attr(elem, "content-type", binary.content_type)
        _set_attr(elem, "id", binary.id)
        elem.text = binary.data
        return elem

    def _append_style(self, parent: ET.Element, nodes: List[StyleNode]) -> None:
        """Добавить mixed-содержимое (текст + разметку) в элемент.

        Текст до первого вложенного элемента идёт в ``parent.text``,
        текст между элементами — в ``tail`` предыдущего, сохраняя порядок.
        """
        for node in nodes:
            if node.tag == TEXT_NODE:
                text = node.text or ""
                if not text:
                    continue
                if len(parent):
                    last = parent[-1]
                    last.tail = (last.tail or "") + text
                else:
                    parent.text = (parent.text or "") + text
                continue
            child = self._build_style_node(node)
            if child is not None:
                parent.append(child)

    def _build_style_node(self, node: StyleNode) -> Optional[ET.Element]:
        """Один узел разметки -> XML (или None)."""
        xlink_type = getattr(node, "xlink_type", None)
        lang = getattr(node, "lang", None)

        def extra(elem: ET.Element) -> None:
            for key, value in getattr(node, "extra_attrs", {}).items():
                elem.set(key, value)

        if node.tag == "image":
            elem = _el("image")
            _set_attr(elem, f"{{{NS_XLINK}}}href", node.image_href)
            _set_attr(elem, f"{{{NS_XLINK}}}type", xlink_type)
            _set_attr(elem, "alt", node.image_alt)
            extra(elem)
            return elem
        if node.tag == "a":
            elem = _el("a")
            _set_attr(elem, "type", node.link_type)
            _set_attr(elem, f"{{{NS_XLINK}}}href", node.href)
            _set_attr(elem, f"{{{NS_XLINK}}}type", xlink_type)
            _set_lang(elem, lang)
            extra(elem)
            self._append_style(elem, node.children)
            return elem
        if node.tag in ("strong", "emphasis", "style", "strikethrough",
                        "sub", "sup", "code"):
            elem = _el(node.tag)
            if node.tag == "style" and node.name:
                elem.set("name", node.name)
            _set_lang(elem, lang)
            extra(elem)
            self._append_style(elem, node.children)
            return elem
        # Неизвестный/расширенный inline-элемент: passthrough тега и детей.
        if node.tag:
            elem = _el(node.tag)
            _set_attr(elem, f"{{{NS_XLINK}}}type", xlink_type)
            _set_lang(elem, lang)
            extra(elem)
            self._append_style(elem, node.children)
            return elem
        return None


__all__ = ["Fb2Writer", "TEXT_NODE"]


def main(argv: List[str] | None = None) -> int:
    if argv is None:
        argv = sys.argv
    if len(argv) < 2:
        print("Использование: python fb2_writer.py <файл.fb2>", file=sys.stderr)
        return 2
    from .fb2_parser import Fb2Parser

    parser = Fb2Parser(argv[1])
    book = FictionBook(
        stylesheets=parser.parse_stylesheets(),
        description=parser.parse(),
        bodies=parser.parse_bodies(),
        binaries=parser.parse_binaries(),
    )
    print(Fb2Writer().to_xml(book))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))



