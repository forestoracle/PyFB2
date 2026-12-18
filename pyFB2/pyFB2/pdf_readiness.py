# -*- coding: utf-8 -*-
"""Проверка готовности PDF к преобразованию без распознавания (OCR).

PDF бывает двух видов: «цифровой» (создан из Word/LaTeX/вёрстки) — в нём есть
текстовый слой, и скан — страницы-картинки без текста. Явного флага «готов к
конвертации» в формате нет, поэтому пригодность оценивается эвристически:

    * есть ли на страницах извлекаемый текст (``pypdf`` -> ``extract_text``);
    * как на страницах с текстом обстоят дела с картинками (скан = картинка
      ``/Subtype /Image`` без текста);
    * не является ли извлечённый текст мусором/битой кодировкой (Private Use,
      ``U+FFFD``, латиница с диакритикой вместо кириллицы, текст по буквам);
    * не наложен ли уже OCR-слой (метаданные ABBYY/Tesseract/CamScanner или
      невидимый текст ``3 Tr``) — это не блокер, но повод для предупреждения.

Итог — :class:`PdfReadiness` с вердиктом ``verdict``:

    * ``ready`` — текстовый слой есть почти на всех страницах, текст читаем;
    * ``partial`` — текст есть не на всех страницах (например, вперемешку
      пошли сканы), конвертация возможна частично;
    * ``needs_ocr`` — текстового слоя нет (скан/изображения) — нужен OCR;
    * ``broken_text`` — текст извлекается, но похож на мусор/битую кодировку.

Проверка отвечает на вопрос «можно ли конвертировать без распознавания», но
не гарантирует качество вёрстки: колонки, таблицы и порядок чтения — забота
эвристик конкретного конвертера (:class:`~pyFB2.pdf_to_fb2.PdfToFb2Converter`).

Требует пакет ``pypdf`` (extra ``pyFB2[pdf]``).

Пример::

    >>> from pyFB2 import check_pdf_readiness
    >>> report = check_pdf_readiness("book.pdf")
    >>> report.verdict
    'ready'
    >>> report.ready
    True
    >>> report.pages_with_text, report.sampled_pages
    (10, 10)
"""

from __future__ import annotations

import argparse
import io
import json
import re
import sys
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Union

from pypdf import PdfReader

from .fb2_errors import Fb2ConversionError

#: Минимум непробельных символов на странице, чтобы считать её текстовой.
MIN_CHARS_PER_PAGE = 40
#: Минимум букв на странице.
MIN_LETTERS_PER_PAGE = 25
#: Минимальная доля букв среди непробельных символов страницы.
MIN_LETTER_RATIO = 0.55
#: Доля текстовых страниц, при которой документ считается готовым.
READY_PAGE_RATIO = 0.8
#: Доля страниц «картинка без текста», при которой документ считается сканом.
SCAN_PAGE_RATIO = 0.5
#: Сколько страниц анализировать у больших документов (равномерная выборка).
MAX_SAMPLED_PAGES = 30
#: Минимальная средняя длина слова (меньше — текст рассыпан по буквам).
MIN_AVG_TOKEN_LEN = 2.0

#: Вердикты проверки.
VERDICT_READY = "ready"
VERDICT_PARTIAL = "partial"
VERDICT_NEEDS_OCR = "needs_ocr"
VERDICT_BROKEN = "broken_text"

_VERDICT_LABELS = {
    VERDICT_READY: "готов к конвертации без OCR",
    VERDICT_PARTIAL: "текстовый слой есть не на всех страницах (конвертация частичная)",
    VERDICT_NEEDS_OCR: "нужен OCR: текстового слоя нет или документ — скан",
    VERDICT_BROKEN: "текстовый слой нечитаем (мусор/битая кодировка) — нужен OCR",
}

#: Подсказки в метаданных о том, что текст уже распознан OCR-движком.
_OCR_RE = re.compile(
    r"(abbyy|finereader|tesseract|ocr|camscanner|adobe\s*scan)", re.IGNORECASE
)
#: Слова текста (последовательности букв любых алфавитов).
_TOKEN_RE = re.compile(r"[^\W\d_]+", re.UNICODE)

#: Коды возврата CLI.
EXIT_OK = 0
EXIT_ERRORS = 1
EXIT_USAGE = 2


@dataclass
class PageStats:
    """Метрики одной проанализированной страницы."""

    index: int
    chars: int
    letters: int
    suspicious: int
    latin_ext: int
    images: int
    tokens: int

    @property
    def has_text(self) -> bool:
        """Есть ли на странице осмысленный текстовый слой."""
        return (
            self.letters >= MIN_LETTERS_PER_PAGE
            and self.chars >= MIN_CHARS_PER_PAGE
            and self.letters / max(self.chars, 1) >= MIN_LETTER_RATIO
        )


@dataclass
class PdfReadiness:
    """Итог проверки готовности PDF к преобразованию без OCR.

    :ivar pages: всего страниц в документе;
    :ivar sampled_pages: сколько страниц реально проанализировано;
    :ivar pages_with_text: число проанализированных страниц с текстом;
    :ivar image_only_pages: число страниц «картинка без текста»;
    :ivar text_chars: непробельных символов на проанализированных страницах;
    :ivar text_letters: букв на проанализированных страницах;
    :ivar suspicious_chars: подозрительных символов (PUA, U+FFFD, control);
    :ivar latin_ext_chars: букв латиницы с диакритикой (симптом cp1251->latin-1);
    :ivar tokens: число слов на проанализированных страницах;
    :ivar min_text_page_ratio: порог доли текстовых страниц для ``ready``;
    :ivar ocr_hints: признаки уже выполненного OCR (метаданные, ``3 Tr``);
    :ivar reasons: человекочитаемые причины вердикта.
    """

    pages: int
    sampled_pages: int
    pages_with_text: int
    image_only_pages: int
    text_chars: int
    text_letters: int
    suspicious_chars: int
    latin_ext_chars: int
    tokens: int
    min_text_page_ratio: float = READY_PAGE_RATIO
    ocr_hints: List[str] = field(default_factory=list)
    reasons: List[str] = field(default_factory=list)

    @property
    def text_page_ratio(self) -> float:
        """Доля страниц с текстом среди проанализированных."""
        return self.pages_with_text / max(self.sampled_pages, 1)

    @property
    def avg_chars_per_page(self) -> float:
        """Среднее число непробельных символов на проанализированную страницу."""
        return self.text_chars / max(self.sampled_pages, 1)

    @property
    def avg_token_len(self) -> float:
        """Средняя длина слова (букв на слово)."""
        return self.text_letters / max(self.tokens, 1)

    @property
    def scanned(self) -> bool:
        """Похож ли документ на скан (большинство страниц — картинки без текста)."""
        return self.sampled_pages > 0 and (
            self.image_only_pages / self.sampled_pages >= SCAN_PAGE_RATIO
        )

    @property
    def broken_text(self) -> bool:
        """Извлекается ли текст, непохожий на нормальный (мусор/битая кодировка)."""
        if self.text_letters == 0:
            return False
        if self.suspicious_chars / max(self.text_chars, 1) > 0.05:
            return True
        if self.latin_ext_chars / self.text_letters > 0.2:
            return True
        return self.tokens >= 20 and self.avg_token_len < MIN_AVG_TOKEN_LEN

    @property
    def ready(self) -> bool:
        """Готов ли PDF к преобразованию без распознавания."""
        return (
            self.pages_with_text > 0
            and self.text_page_ratio >= self.min_text_page_ratio
            and not self.broken_text
        )

    @property
    def verdict(self) -> str:
        """Вердикт: ``ready`` / ``partial`` / ``needs_ocr`` / ``broken_text``."""
        if self.ready:
            return VERDICT_READY
        if self.scanned or self.pages_with_text == 0:
            return VERDICT_NEEDS_OCR
        if self.broken_text:
            return VERDICT_BROKEN
        return VERDICT_PARTIAL

    def to_dict(self) -> Dict[str, Any]:
        """Отчёт в виде обычного словаря (для JSON, логов, интеграций)."""
        return {
            "pages": self.pages,
            "sampled_pages": self.sampled_pages,
            "pages_with_text": self.pages_with_text,
            "image_only_pages": self.image_only_pages,
            "text_page_ratio": round(self.text_page_ratio, 3),
            "avg_chars_per_page": round(self.avg_chars_per_page, 1),
            "avg_token_len": round(self.avg_token_len, 2),
            "text_chars": self.text_chars,
            "text_letters": self.text_letters,
            "suspicious_chars": self.suspicious_chars,
            "latin_ext_chars": self.latin_ext_chars,
            "tokens": self.tokens,
            "ocr_hints": list(self.ocr_hints),
            "reasons": list(self.reasons),
            "ready": self.ready,
            "verdict": self.verdict,
        }


def _open_pdf(source: Union[str, Path, bytes]) -> PdfReader:
    """Открыть PDF (путь или байты), ошибки — :class:`Fb2ConversionError`."""
    if isinstance(source, bytes):
        stream: Union[str, io.BytesIO] = io.BytesIO(source)
    elif isinstance(source, (str, Path)):
        path = Path(source)
        if not path.is_file():
            raise Fb2ConversionError(f"PDF-файл не найден: {path}")
        stream = str(path)
    else:
        raise Fb2ConversionError(
            f"Неподдерживаемый тип источника: {type(source).__name__}"
        )
    try:
        return PdfReader(stream)
    except Exception as exc:  # noqa: BLE001 - pypdf поднимает разные ошибки
        raise Fb2ConversionError(f"Не удалось открыть PDF: {exc}") from exc


def _image_count(page: Any) -> int:
    """Число XObject-картинок на странице (без декодирования данных)."""
    try:
        resources = page.get_inherited("/Resources", {}) or {}
    except Exception:  # noqa: BLE001
        resources = page.get("/Resources", {}) or {}
    if hasattr(resources, "get_object"):
        resources = resources.get_object()
    xobjects = resources.get("/XObject", {}) if hasattr(resources, "get") else {}
    if hasattr(xobjects, "get_object"):
        xobjects = xobjects.get_object()
    count = 0
    try:
        for obj in xobjects.values():
            if obj.get_object().get("/Subtype") == "/Image":
                count += 1
    except Exception:  # noqa: BLE001 - битые ресурсы не должны ронять проверку
        pass
    return count


def _has_invisible_text(page: Any) -> bool:
    """Есть ли текст, нарисованный в невидимом режиме (``3 Tr``)."""
    try:
        contents = page.get_contents()
        raw = contents.get_data() if contents is not None else b""
    except Exception:  # noqa: BLE001
        return False
    return bool(re.search(rb"(?<!\S)3\s+Tr\b", raw))


def _page_stats(index: int, page: Any, text: Optional[str] = None) -> PageStats:
    """Посчитать метрики страницы (``text`` — уже извлечённый текст, если есть)."""
    if text is None:
        try:
            text = page.extract_text() or ""
        except Exception:  # noqa: BLE001 - повреждённые страницы не роняют проверку
            text = ""
    chars = letters = suspicious = latin_ext = 0
    for ch in text:
        if ch.isspace():
            continue
        chars += 1
        if ch.isalpha():
            letters += 1
            if "\u00c0" <= ch <= "\u024f":  # cp1251, прочитанная как latin-1
                latin_ext += 1
        if ch == "\ufffd" or unicodedata.category(ch) in ("Co", "Cn", "Cs", "Cc"):
            suspicious += 1
    return PageStats(
        index=index,
        chars=chars,
        letters=letters,
        suspicious=suspicious,
        latin_ext=latin_ext,
        images=_image_count(page),
        tokens=len(_TOKEN_RE.findall(text)),
    )


def _sample_indices(total: int, limit: int) -> List[int]:
    """Равномерно выбрать до ``limit`` индексов страниц из ``total``."""
    if limit < 1:
        raise ValueError("max_sampled_pages должен быть положительным")
    if total <= limit:
        return list(range(total))
    if limit == 1:
        return [0]
    return sorted(
        {round(i * (total - 1) / (limit - 1)) for i in range(limit)}
    )


def check_reader_readiness(
    reader: PdfReader,
    *,
    page_texts: Optional[Sequence[Optional[str]]] = None,
    max_sampled_pages: int = MAX_SAMPLED_PAGES,
) -> PdfReadiness:
    """Оценить готовность уже открытого PDF (без повторного разбора файла).

    :param reader: открытый :class:`pypdf.PdfReader`.
    :param page_texts: заранее извлечённый текст страниц (например, из
        :class:`~pyFB2.pdf_to_fb2.PdfToFb2Converter`), чтобы не извлекать его
        повторно; ``None`` — извлечь через ``extract_text()``.
    :param max_sampled_pages: сколько страниц анализировать у больших файлов.
    :return: :class:`PdfReadiness`.
    """
    total = len(reader.pages)
    indices = _sample_indices(total, max_sampled_pages)
    stats = [
        _page_stats(
            i,
            reader.pages[i],
            page_texts[i] if page_texts is not None and i < len(page_texts) else None,
        )
        for i in indices
    ]
    with_text = [s for s in stats if s.has_text]
    image_only = [s for s in stats if s.images > 0 and not s.has_text]
    report = PdfReadiness(
        pages=total,
        sampled_pages=len(stats),
        pages_with_text=len(with_text),
        image_only_pages=len(image_only),
        text_chars=sum(s.chars for s in stats),
        text_letters=sum(s.letters for s in stats),
        suspicious_chars=sum(s.suspicious for s in stats),
        latin_ext_chars=sum(s.latin_ext for s in stats),
        tokens=sum(s.tokens for s in stats),
    )

    info = reader.metadata
    if info is not None:
        for key in ("/Producer", "/Creator"):
            value = str(info.get(key) or "").strip()
            if value and _OCR_RE.search(value):
                report.ocr_hints.append(f"{key}: {value}")
    if any(_has_invisible_text(reader.pages[i]) for i in indices):
        report.ocr_hints.append("невидимый текстовый слой (3 Tr)")

    if report.pages_with_text == 0:
        report.reasons.append("текстового слоя нет (скан/изображения)")
    elif report.text_page_ratio < READY_PAGE_RATIO:
        report.reasons.append(
            f"текст есть только на {report.pages_with_text} из {report.sampled_pages} страниц"
        )
    if report.scanned:
        report.reasons.append(
            "страниц-сканов (картинка без текста): "
            f"{report.image_only_pages} из {report.sampled_pages}"
        )
    if report.broken_text:
        report.reasons.append(
            "текст извлекается, но похож на мусор/битую кодировку "
            f"(подозрительных символов {report.suspicious_chars}, "
            f"средняя длина слова {report.avg_token_len:.2f})"
        )
    if report.ocr_hints and report.ready:
        report.reasons.append("текст похож на OCR-слой: " + "; ".join(report.ocr_hints))
    return report


def check_pdf_readiness(
    source: Union[str, Path, bytes],
    *,
    max_sampled_pages: int = MAX_SAMPLED_PAGES,
) -> PdfReadiness:
    """Оценить, пригоден ли PDF к преобразованию без распознавания (OCR).

    :param source: путь к ``.pdf`` (``str``/``Path``) либо байты PDF.
    :param max_sampled_pages: сколько страниц анализировать у больших файлов
        (равномерная выборка; по умолчанию :data:`MAX_SAMPLED_PAGES`).
    :return: :class:`PdfReadiness` с вердиктом и причинами.
    :raises Fb2ConversionError: файл не найден или не открывается как PDF.
    """
    return check_reader_readiness(
        _open_pdf(source),
        max_sampled_pages=max_sampled_pages,
    )


def format_readiness(
    report: PdfReadiness, source: Optional[Union[str, Path]] = None
) -> str:
    """Отчёт :class:`PdfReadiness` в виде текста для консоли/логов."""
    label = _VERDICT_LABELS.get(report.verdict, report.verdict)
    prefix = f"{source}: " if source is not None else ""
    lines = [
        f"{prefix}{report.verdict} — {label}",
        f"  страниц: {report.pages} (проанализировано {report.sampled_pages})",
        f"  страниц с текстом: {report.pages_with_text}",
        f"  страниц-сканов: {report.image_only_pages}",
        f"  символов текста: {report.text_chars} (букв: {report.text_letters}, "
        f"средняя длина слова: {report.avg_token_len:.2f})",
    ]
    if report.ocr_hints:
        lines.append("  признаки OCR-слоя: " + "; ".join(report.ocr_hints))
    for reason in report.reasons:
        lines.append(f"  - {reason}")
    return "\n".join(lines)


def main(argv: Optional[List[str]] = None) -> int:
    """Точка входа CLI ``pyfb2-pdf-check``.

    :param argv: аргументы командной строки (по умолчанию ``sys.argv[1:]``).
    :return: код возврата: 0 — PDF готов к конвертации без OCR; 1 — не готов
        или ошибка; 2 — ошибка запуска (неверные параметры).
    """
    parser = argparse.ArgumentParser(
        prog="pyfb2-pdf-check",
        description="Проверить, готов ли PDF к преобразованию без распознавания (OCR).",
    )
    parser.add_argument("source", help="PDF-файл")
    parser.add_argument(
        "--sample",
        type=int,
        default=None,
        help=f"сколько страниц анализировать (по умолчанию {MAX_SAMPLED_PAGES})",
    )
    parser.add_argument("--json", action="store_true", help="вывести отчёт в JSON")
    args = parser.parse_args(argv)

    if args.sample is not None and args.sample < 1:
        print("Ошибка: --sample должен быть положительным", file=sys.stderr)
        return EXIT_USAGE
    try:
        report = check_pdf_readiness(
            args.source,
            max_sampled_pages=args.sample or MAX_SAMPLED_PAGES,
        )
    except Fb2ConversionError as exc:
        print(f"Ошибка: {exc}", file=sys.stderr)
        return EXIT_ERRORS

    if args.json:
        payload = report.to_dict()
        payload["source"] = args.source
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        print(format_readiness(report, source=args.source))
    return EXIT_OK if report.ready else EXIT_ERRORS


__all__ = [
    "PageStats",
    "PdfReadiness",
    "check_pdf_readiness",
    "check_reader_readiness",
    "format_readiness",
    "main",
]


if __name__ == "__main__":
    raise SystemExit(main())
