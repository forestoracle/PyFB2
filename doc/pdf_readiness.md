# Проверка готовности PDF (`pdf_readiness`)

Модуль отвечает на вопрос: **можно ли преобразовать PDF в DOCX/FB2 без
распознавания (OCR)**. Явного флага «готов к конвертации» в PDF нет, поэтому
проверка эвристическая: анализируются текстовый слой, картинки и качество
извлечённого текста.

```python
from pyFB2 import check_pdf_readiness

report = check_pdf_readiness("book.pdf")
print(report.verdict)     # ready / partial / needs_ocr / broken_text
print(report.ready)       # True только для ready
print(report.reasons)     # человекочитаемые причины
```

Требует пакет `pypdf` (extra `pyFB2[pdf]`).

## Вердикты

| `verdict` | `ready` | Смысл |
|---|---|---|
| `ready` | `True` | текстовый слой есть почти на всех страницах, текст читаем |
| `partial` | `False` | текст есть не на всех страницах (часть — сканы/иллюстрации) |
| `needs_ocr` | `False` | текстового слоя нет (скан/изображения) |
| `broken_text` | `False` | текст извлекается, но похож на мусор/битую кодировку |

## Что проверяется

- **Текстовый слой** — `page.extract_text()`; страница считается текстовой при
  `MIN_LETTERS_PER_PAGE` букв, `MIN_CHARS_PER_PAGE` непробельных символов и
  доле букв не ниже `MIN_LETTER_RATIO`.
- **Выборка** — у документов длиннее `MAX_SAMPLED_PAGES` (30) страниц
  анализируется равномерная выборка, чтобы проверка была быстрой.
- **Страницы-сканы** — в `/Resources /XObject` есть `/Subtype /Image`, а текста
  нет; при доле таких страниц ≥ `SCAN_PAGE_RATIO` документ считается сканом.
- **Качество текста** — Private Use / `U+FFFD` / control-символы (> 5%),
  латиница с диакритикой (> 20% букв — симптом cp1251, прочитанной как latin-1),
  средняя длина слова < 2 символов (текст рассыпан по буквам).
- **OCR-слой** — метаданные `/Producer`/`/Creator` с ABBYY FineReader,
  Tesseract, CamScanner, Adobe Scan или невидимый текст (`3 Tr`). Это не
  блокер: документ получает `ready`, но с предупреждением в `reasons`.

## API

```python
from pyFB2 import PdfReadiness, check_pdf_readiness
from pyFB2.pdf_readiness import (
    check_reader_readiness,
    format_readiness,
)
```

| Сущность | Назначение |
|---|---|
| `check_pdf_readiness(source, *, max_sampled_pages=30)` | проверить PDF по пути (`str`/`Path`) или по байтам; ошибки открытия — `Fb2ConversionError` |
| `check_reader_readiness(reader, *, page_texts=None, max_sampled_pages=30)` | проверить уже открытый `PdfReader`; `page_texts` — готовый текст страниц, чтобы не извлекать его повторно |
| `PdfReadiness` | отчёт: `verdict`, `ready`, `pages`, `sampled_pages`, `pages_with_text`, `image_only_pages`, `text_chars`, `text_letters`, `avg_token_len`, `ocr_hints`, `reasons`, `to_dict()` |
| `PageStats` | метрики одной страницы (`has_text`) |
| `format_readiness(report, source=None)` | текстовый отчёт для консоли/логов |

Пороги заданы константами модуля: `MIN_CHARS_PER_PAGE`, `MIN_LETTERS_PER_PAGE`,
`MIN_LETTER_RATIO`, `READY_PAGE_RATIO`, `SCAN_PAGE_RATIO`,
`MAX_SAMPLED_PAGES`, `MIN_AVG_TOKEN_LEN`.

## Интеграция с `PdfToFb2Converter`

По умолчанию `PdfToFb2Converter(check_readiness=True)` проверяет PDF перед
разбором:

- скан без текстового слоя → `Fb2ConversionError` («В PDF не найден текстовый
  слой… требуется распознавание (OCR)») вместо пустого FB2;
- `partial` / `broken_text` → предупреждение в `logging`
  (логгер `pyFB2.pdf_to_fb2`), преобразование продолжается;
- результат проверки доступен в свойстве `converter.readiness`;
- прежнее поведение возвращает `PdfToFb2Converter(check_readiness=False)`.

## CLI

```sh
pyfb2 pdf-check book.pdf                 # вердикт и метрики
pyfb2 pdf-check book.pdf --json          # машиночитаемый отчёт
pyfb2 pdf-check book.pdf --sample 50     # своя глубина выборки
pyfb2-pdf-check book.pdf                 # узкая команда
```

Коды возврата: `0` — `ready`, `1` — не готов или ошибка, `2` — неверные
параметры.

## Ограничения

- Проверка отвечает на вопрос «нужен ли OCR», но не гарантирует качество
  вёрстки: колонки, таблицы и порядок чтения — забота эвристик конвертера.
- Страницы с малым объёмом текста (титул, оглавление, иллюстрации) могут не
  дотянуть до порога — тогда вердикт будет `partial`; пороги настраиваются.
- Текст, отрисованный кривыми (векторные глифы), текстового слоя не даёт.
- PDF с уже выполненным OCR получает `ready`, но распознанный текст может
  содержать ошибки.
