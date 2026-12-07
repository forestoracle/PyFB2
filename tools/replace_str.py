"""
    Скрипт заменяет строку в файлах в указанном каталоге.
    Настройки смотри в конце скрипта.
"""
from pathlib import Path


def replace_string_in_directory(
    directory_path, old_str, new_str, file_extension=None
):
  target_dir = Path(directory_path)

  # Проходим по всем файлам в каталоге и подкаталогах
  for file_path in target_dir.rglob("*"):
    # Пропускаем папки
    if not file_path.is_file():
      continue

    # Если задано расширение, фильтруем по нему (например, '.txt')
    if file_extension and file_path.suffix != file_extension:
      continue

    try:
      # Читаем содержимое файла с кодировкой UTF-8
      content = file_path.read_text(encoding="utf-8")

      if old_str in content:
        new_content = content.replace(old_str, new_str)
        file_path.write_text(new_content, encoding="utf-8")
        print(f"Обновлен файл: {file_path}")

    except UnicodeDecodeError:
      # Пропускаем бинарные файлы или файлы в другой кодировке
      print(f"Пропущен файл из-за ошибки кодировки: {file_path}")
    except Exception as e:
      print(f"Ошибка при обработке {file_path}: {e}")


# --- Настройки ---
directory = "."  # Путь к вашему каталогу
old_text = "<first-name>USER</first-name>"
new_text = "<first-name></first-name>"
extension = ".fb2"  # Укажите расширение (например, '.txt') или поставьте None для всех файлов

replace_string_in_directory(directory, old_text, new_text, extension)
