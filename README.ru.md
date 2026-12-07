**Русский** | [English](README.md)

# Godot MCP Bridge

Лёгкий MCP-мост из двух компонентов для подключения ИИ-агентов (Antigravity и любых других MCP-клиентов) к стандартному редактору Godot 4.2+. Плагин для Godot написан строго на чистом GDScript (без C# и .NET), а серверная часть представляет собой компактный Python-сервер на `FastMCP` поверх `stdio`.

## Архитектура

```mermaid
flowchart LR
    A["Antigravity / MCP-клиент"] -- "stdio JSON-RPC" --> B["godot_mcp_server.py"]
    B -- "TCP NDJSON 127.0.0.1:9080" --> C["Плагин редактора Godot"]
    C --> D["EditorInterface"]
```

## Доступные инструменты

| Инструмент | Параметры | Описание |
| --- | --- | --- |
| `get_scene_tree` | — | Возвращает иерархию нод текущей открытой сцены (`name`, `class`, `global_position`, `global_rotation_degrees`, `script`). |
| `run_scene` | `scene_path: str = ""` | Запускает указанную сцену (`res://...`), а если путь пуст — главную сцену проекта. |
| `stop_scene` | — | Останавливает сцену, запущенную из редактора. |
| `get_viewport_screenshot` | `save_path: str = "user://mcp_viewport.png"` | Сохраняет снимок активного 3D-вьюпорта редактора в PNG и возвращает абсолютный путь к файлу. |
| `get_editor_logs` | `lines: int = 50` | Читает последние `N` строк из `user://logs/godot.log`. |
| `run_editor_script` | `gdscript_code: str` | Оборачивает GDScript в тело функции (`EditorInterface` доступен) и выполняет его; используйте `return <значение>` для возврата результата. |

## Требования

- **Godot 4.2+** (обычная версия, только GDScript)
- **Python 3.10+**
- **Пакет `mcp` (ветка 1.x)** — в `mcp_server/requirements.txt` зафиксировано `<2`, так как в `mcp` 2.x класс `FastMCP` переименовали в `MCPServer`

## Установка

### 1. Плагин для Godot

1. Скопируйте папку `addons/godot_mcp` в каталог `<ваш_проект>/addons/godot_mcp`.
2. Откройте проект в Godot и перейдите в **Project → Project Settings → Plugins**.
3. Включите **Godot MCP**.
4. В панели **Output** должно появиться сообщение:
   ```text
   [GodotMCP] Listening on 127.0.0.1:9080
   ```

### 2. Python MCP-сервер

Клонируйте репозиторий в любую удобную папку и установите зависимость (при желании — в виртуальное окружение `venv`):

```bash
git clone <REPO_URL>
cd godot_mcp
pip install -r mcp_server/requirements.txt
```

Если используется `venv`, укажите в `"command"` путь к `python` внутри этого окружения.

### 3. Проверка TCP-соединения

При открытом редакторе Godot со включённым плагином выполните:

```bash
python mcp_server/test_connection.py
```

При успехе скрипт выведет JSON с деревом сцены и последними строками лога. Сообщение `Godot editor not running or plugin disabled` означает, что редактор закрыт или плагин не включён.

### 4. Настройка Antigravity

Откройте глобальный конфиг Antigravity:
- **Windows:** `%USERPROFILE%\.gemini\config\mcp_config.json`
- **macOS / Linux:** `~/.gemini/config/mcp_config.json`

> [!WARNING]
> **Не** добавляйте сервер в `~/.gemini/antigravity/mcp_config.json` — это устаревшая копия конфига, которую Antigravity не читает.

Добавьте секцию `"godot"` из [`mcp_config.example.json`](mcp_config.example.json) внутрь существующего объекта `"mcpServers"` (не перезаписывая остальные серверы):

```json
"godot": {
  "command": "python",
  "args": [
    "/ABSOLUTE/PATH/TO/godot_mcp/mcp_server/godot_mcp_server.py"
  ],
  "env": {
    "PYTHONUTF8": "1",
    "PYTHONIOENCODING": "utf-8",
    "PYTHONUNBUFFERED": "1"
  }
}
```

Важные детали по путям:
- В `"args"` всегда указывайте **абсолютный путь**. На Windows экранируйте обратные слеши (`C:\\path\\to\\...`) или используйте прямые (`C:/path/to/...`).
- Если `python` не прописан в `PATH`, укажите в `"command"` полный путь к интерпретатору (узнать можно через `where python` на Windows или `which python3` на macOS/Linux). На Windows не используйте заглушку `WindowsApps\python.exe` из Microsoft Store.
- После сохранения откройте **Additional Options (...) → MCP Servers** в Antigravity и обновите список (или перезапустите Antigravity).

### Другие MCP-клиенты

Тот же блок с `"command"`, `"args"` и `"env"` подходит для любого MCP-клиента с поддержкой `stdio` (например, Claude Desktop или Cursor).

## Протокол (NDJSON поверх TCP)

- Транспорт: TCP на `127.0.0.1:9080`, сообщения разделяются символом новой строки `\n`.
- Запрос: `{"command": "<имя>", "params": {...}}\n`
- Ответ: `{"ok": true, "result": ...}\n` или `{"ok": false, "error": "..."}\n`
- Python-сервер открывает новое TCP-соединение на каждый вызов инструмента с таймаутом 5 секунд.

## Решение проблем

- **Сервер не появляется в списке Antigravity:** проверьте, что редактировался `.gemini/config/mcp_config.json` (а не `.gemini/antigravity/mcp_config.json`), проверьте валидность JSON и запустите `<command> <args>` вручную в терминале — скрипт должен молча ждать ввода (`Ctrl+C` для выхода).
- **`Error: cannot connect to Godot editor at 127.0.0.1:9080`:** редактор Godot закрыт или плагин **Godot MCP** выключен в настройках проекта.
- **Порт 9080 занят:** при включении плагина Godot выведет ошибку в **Output**. Измените `PORT` одновременно в `addons/godot_mcp/plugin.gd` и `mcp_server/godot_mcp_server.py`.
- **`Viewport image is empty`:** переключитесь на вкладку **3D**-вьюпорта в редакторе Godot и повторите запрос.
- **`Log file not found`:** включите **Project → Project Settings → Debug → File Logging**.
- **`ModuleNotFoundError: No module named 'mcp.server.fastmcp'`:** установлен `mcp` версии 2.x; переустановите зависимости через `pip install -r mcp_server/requirements.txt`.

## Безопасность

- Плагин принимает подключения только на `127.0.0.1` (localhost).
- `run_editor_script` выполняет произвольный GDScript внутри редактора — включайте плагин только в тех проектах, где доверяете подключённому агенту.
- Ошибки времени выполнения (runtime) внутри `run_editor_script` не перехватываются движком GDScript — их можно увидеть через `get_editor_logs`, при этом сам инструмент вернёт `null`.

## Лицензия

[MIT](LICENSE)
