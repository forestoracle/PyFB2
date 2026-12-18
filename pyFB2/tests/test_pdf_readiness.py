# -*- coding: utf-8 -*-
"""Тесты проверки готовности PDF к преобразованию без OCR (`pdf_readiness`)."""
from __future__ import annotations

import json
from pathlib import Path

import pytest

pytest.importorskip("pypdf")

from pypdf import PdfReader, PdfWriter  # noqa: E402
from pypdf.generic import (  # noqa: E402
    DecodedStreamObject,
    DictionaryObject,
    NameObject,
    NumberObject,
)

from pyFB2 import Fb2ConversionError, PdfReadiness, check_pdf_readiness  # noqa: E402
from pyFB2.fb2tools import (  # noqa: E402
    EXIT_ERRORS as TOOLS_ERRORS,
    EXIT_OK as TOOLS_OK,
    EXIT_USAGE as TOOLS_USAGE,
    main as tools_main,
)
from pyFB2.pdf_readiness import (  # noqa: E402
    EXIT_ERRORS,
    EXIT_OK,
    EXIT_USAGE,
    check_reader_readiness,
    format_readiness,
    main as readiness_main,
)
from pyFB2.pdf_to_fb2 import PdfToFb2Converter  # noqa: E402

#: Осмысленный английский текст (латиница в WinAnsi, без кириллицы).
GOOD_TEXT = b"Hello world. This is a born-digital PDF with a real text layer. " * 3
#: Кириллица cp1251, прочитанная как latin-1 (симптом битой кодировки).
BROKEN_TEXT = "Òåêñò ïåðåâîäà è ãîòîâíîñòü äîêóìåíòà ".encode("cp1252") * 3


def _add_text_page(
    writer: PdfWriter, data: bytes, render_mode: int = 0
) -> None:
    """Добавить страницу с текстом (шрифт Helvetica, WinAnsiEncoding)."""
    page = writer.add_blank_page(width=595, height=842)
    font = DictionaryObject(
        {
            NameObject("/Type"): NameObject("/Font"),
            NameObject("/Subtype"): NameObject("/Type1"),
            NameObject("/BaseFont"): NameObject("/Helvetica"),
            NameObject("/Encoding"): NameObject("/WinAnsiEncoding"),
        }
    )
    font_ref = writer._add_object(font)
    page[NameObject("/Resources")] = DictionaryObject(
        {NameObject("/Font"): DictionaryObject({NameObject("/F1"): font_ref})}
    )
    mode = f"{render_mode} Tr ".encode() if render_mode else b""
    content = DecodedStreamObject()
    content.set_data(b"BT /F1 12 Tf " + mode + b"72 760 Td (" + data + b") Tj ET")
    page[NameObject("/Contents")] = writer._add_object(content)


def _add_image_page(writer: PdfWriter) -> None:
    """Добавить страницу-«скан»: картинка 1×1 без текстового слоя."""
    page = writer.add_blank_page(width=595, height=842)
    image = DecodedStreamObject()
    image.set_data(b"\x00")
    image[NameObject("/Type")] = NameObject("/XObject")
    image[NameObject("/Subtype")] = NameObject("/Image")
    image[NameObject("/Width")] = NumberObject(1)
    image[NameObject("/Height")] = NumberObject(1)
    image[NameObject("/ColorSpace")] = NameObject("/DeviceGray")
    image[NameObject("/BitsPerComponent")] = NumberObject(8)
    image_ref = writer._add_object(image)
    page[NameObject("/Resources")] = DictionaryObject(
        {NameObject("/XObject"): DictionaryObject({NameObject("/Im0"): image_ref})}
    )
    content = DecodedStreamObject()
    content.set_data(b"q 595 0 0 842 0 0 cm /Im0 Do Q")
    page[NameObject("/Contents")] = writer._add_object(content)


def _make_pdf(path: Path, pages: list[str], producer: str | None = None) -> Path:
    """Собрать тестовый PDF: элементы списка — ``text``, ``broken`` или ``image``."""
    writer = PdfWriter()
    for kind in pages:
        if kind == "image":
            _add_image_page(writer)
        else:
            _add_text_page(writer, BROKEN_TEXT if kind == "broken" else GOOD_TEXT)
    if producer:
        writer.add_metadata({"/Producer": producer})
    with path.open("wb") as handle:
        writer.write(handle)
    return path


@pytest.fixture()
def text_pdf(tmp_path: Path) -> Path:
    """Три страницы с нормальным текстовым слоем."""
    return _make_pdf(tmp_path / "text.pdf", ["text", "text", "text"])


@pytest.fixture()
def scan_pdf(tmp_path: Path) -> Path:
    """Две страницы-картинки без текста."""
    return _make_pdf(tmp_path / "scan.pdf", ["image", "image"])


@pytest.fixture()
def mixed_pdf(tmp_path: Path) -> Path:
    """Три текстовые страницы и две страницы-скана."""
    return _make_pdf(tmp_path / "mixed.pdf", ["text", "text", "text", "image", "image"])


@pytest.fixture()
def broken_pdf(tmp_path: Path) -> Path:
    """Текст с битой кодировкой (cp1251 как latin-1)."""
    return _make_pdf(tmp_path / "broken.pdf", ["broken"])


def test_text_pdf_is_ready(text_pdf: Path) -> None:
    """PDF с текстовым слоем готов к конвертации без OCR."""
    report = check_pdf_readiness(text_pdf)
    assert isinstance(report, PdfReadiness)
    assert report.verdict == "ready"
    assert report.ready is True
    assert report.pages == 3
    assert report.sampled_pages == 3
    assert report.pages_with_text == 3
    assert report.image_only_pages == 0
    assert report.avg_token_len > 2.0
    assert report.reasons == []


def test_scan_pdf_needs_ocr(scan_pdf: Path) -> None:
    """Скан (страницы-картинки) требует OCR."""
    report = check_pdf_readiness(scan_pdf)
    assert report.verdict == "needs_ocr"
    assert report.ready is False
    assert report.pages_with_text == 0
    assert report.image_only_pages == 2
    assert report.scanned is True
    assert any("скан" in reason for reason in report.reasons)


def test_broken_text_pdf(broken_pdf: Path) -> None:
    """Текст с битой кодировкой помечается как broken_text."""
    report = check_pdf_readiness(broken_pdf)
    assert report.verdict == "broken_text"
    assert report.ready is False
    assert report.broken_text is True
    assert any("кодировк" in reason for reason in report.reasons)


def test_mixed_pdf_partial(mixed_pdf: Path) -> None:
    """Часть страниц — сканы, часть с текстом: вердикт partial."""
    report = check_pdf_readiness(mixed_pdf)
    assert report.verdict == "partial"
    assert report.ready is False
    assert report.pages_with_text == 3
    assert report.image_only_pages == 2
    assert report.scanned is False


def test_bytes_source(text_pdf: Path) -> None:
    """Проверка работает по байтам PDF, не только по пути."""
    report = check_pdf_readiness(text_pdf.read_bytes())
    assert report.ready is True


def test_missing_file(tmp_path: Path) -> None:
    """Отсутствующий файл — Fb2ConversionError."""
    with pytest.raises(Fb2ConversionError, match="не найден"):
        check_pdf_readiness(tmp_path / "nope.pdf")


def test_sampling(text_pdf: Path) -> None:
    """У большого документа анализируется выборка страниц."""
    report = check_pdf_readiness(text_pdf, max_sampled_pages=2)
    assert report.pages == 3
    assert report.sampled_pages == 2
    assert report.ready is True


def test_invalid_sampling(text_pdf: Path) -> None:
    """Нулевой лимит выборки — ValueError."""
    with pytest.raises(ValueError):
        check_pdf_readiness(text_pdf, max_sampled_pages=0)


def test_reader_check_with_page_texts(text_pdf: Path) -> None:
    """Готовый текст страниц используется вместо повторного извлечения."""
    reader = PdfReader(str(text_pdf))
    report = check_reader_readiness(reader, page_texts=["", "", ""])
    assert report.pages_with_text == 0
    assert report.verdict == "needs_ocr"


def test_ocr_hint_from_metadata(tmp_path: Path) -> None:
    """Producer с OCR-движком даёт подсказку, но не мешает вердикту ready."""
    path = _make_pdf(tmp_path / "ocr.pdf", ["text"], producer="ABBYY FineReader 15")
    report = check_pdf_readiness(path)
    assert report.ready is True
    assert any("ABBYY" in hint for hint in report.ocr_hints)
    assert any("OCR" in reason for reason in report.reasons)


def test_invisible_text_hint(tmp_path: Path) -> None:
    """Невидимый текст (``3 Tr``) фиксируется как признак OCR-слоя."""
    writer = PdfWriter()
    _add_text_page(writer, GOOD_TEXT, render_mode=3)
    path = tmp_path / "hidden.pdf"
    with path.open("wb") as handle:
        writer.write(handle)
    report = check_pdf_readiness(path)
    assert any("3 Tr" in hint for hint in report.ocr_hints)


def test_format_and_dict(text_pdf: Path) -> None:
    """Текстовый отчёт и словарь содержат вердикт и метрики."""
    report = check_pdf_readiness(text_pdf)
    text = format_readiness(report, source=text_pdf)
    assert "ready" in text
    assert str(text_pdf) in text
    data = report.to_dict()
    assert data["verdict"] == "ready"
    assert data["ready"] is True
    assert data["pages"] == 3


def test_converter_text_pdf(text_pdf: Path) -> None:
    """Конвертер сохраняет отчёт о готовности и извлекает текст."""
    converter = PdfToFb2Converter()
    book = converter.convert(text_pdf)
    assert book is not None
    assert converter.readiness is not None
    assert converter.readiness.ready is True
    assert "Hello world" in converter.to_xml(book)


def test_converter_scan_raises(scan_pdf: Path) -> None:
    """Скан без текста: понятная ошибка вместо пустого FB2."""
    converter = PdfToFb2Converter()
    with pytest.raises(Fb2ConversionError, match="текстовый слой"):
        converter.convert(scan_pdf)
    assert converter.readiness is not None
    assert converter.readiness.verdict == "needs_ocr"


def test_converter_scan_without_check(scan_pdf: Path) -> None:
    """check_readiness=False возвращает прежнее поведение."""
    converter = PdfToFb2Converter(check_readiness=False)
    book = converter.convert(scan_pdf)
    assert converter.readiness is None
    assert book is not None


def test_converter_warns_on_partial(mixed_pdf: Path, caplog: pytest.LogCaptureFixture) -> None:
    """Частично текстовый PDF конвертируется с предупреждением."""
    converter = PdfToFb2Converter()
    with caplog.at_level("WARNING", logger="pyFB2.pdf_to_fb2"):
        converter.convert(mixed_pdf)
    assert any("3 из 5" in record.getMessage() for record in caplog.records)


def test_converter_warns_on_broken_text(
    broken_pdf: Path, caplog: pytest.LogCaptureFixture
) -> None:
    """Битая кодировка текста — предупреждение в лог."""
    converter = PdfToFb2Converter()
    with caplog.at_level("WARNING", logger="pyFB2.pdf_to_fb2"):
        converter.convert(broken_pdf)
    assert any("кодировку" in record.getMessage() for record in caplog.records)


def test_fb2tools_pdf_check_ready(
    text_pdf: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """``pyfb2 pdf-check`` для готового PDF возвращает 0 и печатает отчёт."""
    assert tools_main(["pdf-check", str(text_pdf)]) == TOOLS_OK
    out = capsys.readouterr().out
    assert "ready" in out
    assert "страниц с текстом: 3" in out


def test_fb2tools_pdf_check_scan(
    scan_pdf: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """``pyfb2 pdf-check`` для скана возвращает 1."""
    assert tools_main(["pdf-check", str(scan_pdf)]) == TOOLS_ERRORS
    assert "needs_ocr" in capsys.readouterr().out


def test_fb2tools_pdf_check_json(
    text_pdf: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """``--json`` отдаёт машиночитаемый отчёт."""
    assert tools_main(["pdf-check", str(text_pdf), "--json"]) == TOOLS_OK
    payload = json.loads(capsys.readouterr().out)
    assert payload["source"] == str(text_pdf)
    assert payload["verdict"] == "ready"
    assert payload["ready"] is True
    assert payload["pages"] == 3


def test_fb2tools_pdf_check_errors(
    tmp_path: Path, text_pdf: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """Ошибки CLI: нет файла (1), неверный --sample (2)."""
    assert tools_main(["pdf-check", str(tmp_path / "nope.pdf")]) == TOOLS_ERRORS
    assert "не найден" in capsys.readouterr().err
    assert tools_main(["pdf-check", str(text_pdf), "--sample", "0"]) == TOOLS_USAGE
    assert "положительным" in capsys.readouterr().err


def test_narrow_cli(
    text_pdf: Path, scan_pdf: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    """Узкая команда ``pyfb2-pdf-check``: коды возврата и JSON."""
    assert readiness_main([str(text_pdf)]) == EXIT_OK
    assert "ready" in capsys.readouterr().out
    assert readiness_main([str(scan_pdf)]) == EXIT_ERRORS
    assert "needs_ocr" in capsys.readouterr().out
    assert readiness_main([str(text_pdf), "--sample", "0"]) == EXIT_USAGE
    assert readiness_main([str(text_pdf), "--json"]) == EXIT_OK
    payload = json.loads(capsys.readouterr().out)
    assert payload["verdict"] == "ready"
