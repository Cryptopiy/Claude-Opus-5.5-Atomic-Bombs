# Atomic Bombs 3.4 · Запуск и управление / Launch guide

**[Скачать игру · Windows x64](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/AtomicBombs-3.4-Windows-x64.zip)** · [Русский](#русский) · [English](#english)

## Русский

### Установка и первый запуск

1. Скачайте **[AtomicBombs-3.4-Windows-x64.zip](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/AtomicBombs-3.4-Windows-x64.zip)**. Если видите только `games`, `docs` и `prompts`, у вас исходники. Для игры выберите архив **Windows x64** в [релизе 3.4](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/tag/v3.4.0).
2. В Проводнике нажмите правой кнопкой на ZIP → **Извлечь всё…**. Выберите папку, куда можно сохранять файлы. Оставьте оба EXE, `runtime` и `tools` рядом с файлом запуска.
3. Внутри `AtomicBombs-3.4` дважды нажмите **`Play v3.bat`**. Godot, Python и дополнительные модули отдельно устанавливать не нужно. Оставьте окно запуска открытым до выхода из игры.
4. Дождитесь подготовки города. При первом запуске это может занять время. В меню нажмите **F9**, чтобы настроить вспышки и звук. Начните с небольшой громкости. **L** меняет язык меню.

![Стартовое меню версии 3.4](docs/v3/menu.png)

### Куда идти

| Режим | Первые действия |
|---|---|
| Бункер | «Последний фонарь» открывает ночную смену. Для свободного наблюдения выберите «Открыть полигон» |
| Город | **F8**, затем **4**. Идите по улице с помощью **WASD**, осматривайтесь правой кнопкой мыши. **Enter** запускает сцену. Нажмите **Пробел**, чтобы гулять на паузе |
| Восстановление города | **Home** возвращает целые здания. **Tab** открывает список районов. **L** в городе меняет время суток |
| Кино | **F10**, затем **Пробел**. Нажмите **T**, сравните виды на одной секунде и спрячьте интерфейс клавишей **H**. **Esc** возвращает в меню |

**Запись.** В «Кино» выберите начало и конец отрывка клавишами **I** и **O**. **Ctrl+R** сохраняет серию PNG и отдельный WAV. Начните с короткого отрывка. Полный дубль 4K при обычной скорости может потребовать до 49 ГБ свободного места. [Подробно о камерах, сохранении и записи](games/atomic-bombs/HOW_TO_RUN_RU.md).

### Если игра не открывается

- Нужна 64-разрядная Windows 10 или 11 и видеокарта с поддержкой DirectX 12. Обновите драйвер видеокарты. При нехватке памяти закройте тяжёлые приложения и повторите запуск.
- Если нет `Play v3.bat` или `runtime`, проверьте название архива и распакуйте его заново. При предупреждении Windows проверьте источник и контрольную сумму. Сборка без цифровой подписи.
- Запускайте одну копию. Последний журнал находится в `logs` рядом с игрой. Если сообщаете об ошибке, скопируйте только строку ошибки и уберите из неё имя пользователя и личные пути.

### Проверка загрузки

В PowerShell из папки с архивом выполните команду ниже. Сравните результат со строкой для этого же файла в [SHA256SUMS.txt](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/SHA256SUMS.txt).

```powershell
Get-FileHash .\AtomicBombs-3.4-Windows-x64.zip -Algorithm SHA256
```

### Исходники

Скачайте **Code → Download ZIP** со страницы репозитория и распакуйте. В [Godot 4.7.2 Standard](https://godotengine.org/download/archive/4.7.2-stable/) выберите **Import** → `games/atomic-bombs/project.godot`. Дождитесь окончания импорта и нажмите **F5**. [Сборка из первого ролика](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/tag/v1.0) доступна отдельно.

---

## English

### First launch

1. Download **[AtomicBombs-3.4-Windows-x64.zip](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/AtomicBombs-3.4-Windows-x64.zip)** from [Releases](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/tag/v3.4.0). The GitHub **Source code** archives contain the editor project.
2. Right-click the ZIP → **Extract All…** to a writable folder. Keep both EXEs, `runtime` and `tools` together.
3. Open `AtomicBombs-3.4` and double-click **`Play v3.bat`**. Leave the launcher open while playing. Godot and Python require no separate installation.
4. Let the city load. Press **L** at the title to switch to English. Start at low volume. **F9** opens flash and audio options.

| Mode | First steps |
|---|---|
| Bunker | Choose the first menu item for the night watch or the second for the observation range |
| City | **F8 → 4** opens Towers. **WASD** moves, hold the right mouse button to look around. **Enter** starts the scene. **Space** pauses time while you walk |
| Reset | **Home** restores the city. **Tab** selects a district. **L** switches day and night |
| Cinema | **F10 → Space** plays the sequence. **T** holds a frame for comparing cameras. **H** hides the controls. **Esc** returns to the menu |

Set a short range with **I** and **O**, then press **Ctrl+R** for an offline PNG sequence and WAV soundtrack. Allow up to 49 GB for a full 4K take at normal speed. [Camera and capture manual](games/atomic-bombs/HOW_TO_RUN_EN.md).

### Troubleshooting and source

- Use 64-bit Windows 10 or 11 with a DirectX 12 GPU and current graphics drivers. Close memory-intensive apps and run one copy at a time.
- The build is unsigned. Check the download source and compare `Get-FileHash .\AtomicBombs-3.4-Windows-x64.zip -Algorithm SHA256` with [SHA256SUMS.txt](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/download/v3.4.0/SHA256SUMS.txt). Extract the full archive again if files are missing.
- Local logs are in `logs`. Remove personal paths and account names before sharing an error message.
- For development use **Code → Download ZIP**. In [Godot 4.7.2 Standard](https://godotengine.org/download/archive/4.7.2-stable/), import `games/atomic-bombs/project.godot`, let the import finish and press **F5**. [Original build](https://github.com/Cryptopiy/Claude-Opus-5.5-Atomic-Bombs/releases/tag/v1.0).
