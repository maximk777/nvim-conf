# Гайдбук по сбоям Neovim

Сюда попадает каждый сбой, который мы ловим в этом конфиге: как он выглядит в логах, чем вызван, как лечим и чем проверяем. Запись описывает класс проблемы целиком: системная часть в «Лечении» и команда в «Проверке».

Статусы:

- `вылечено`: изменение внесено и проверено.
- `лечится`: решение известно и описано ниже, но ещё не внесено.
- `шум`: сообщать об этом не о чем, действий не требует.

Состояние на 26.11.2026. Окружение: nvim 0.12.6 (Homebrew), LazyVim на lazy.nvim, macOS, терминал Ghostty. Разбор логов охватывает 18.11.2026 по 26.11.2026. В этот день внесены и проверены все записи со статусом `вылечено 26.11.2026`. Записи со статусом `вылечено 30.11.2026` добавлены по разбору жалоб 27.11.2026. Записи «gopls без единого view заливает экран ошибками» и «Сообщения серверов не доходят до экрана» внесены и проверены 11.12.2026. Записи «Обёртка логгера замкнула очередь уведомлений LazyVim» и «Небольшой JSON считался большим файлом» внесены и проверены 15.12.2026.

## Где искать следы

| Что | Где | Когда смотреть |
|---|---|---|
| Наш лог ошибок | `~/.local/state/nvim/nvim-errors.log`, из nvim `:ErrorLog`, сброс `:ErrorLogClear` | Первым делом |
| Языковые серверы | `~/.local/state/nvim/lsp.log` | LSP молчит, падает или ругается на настройки |
| TUI | `~/.local/state/nvim/nvim.log` | Практически не нужен |
| Go-тесты | `~/.local/state/nvim/neotest-golang.log` | neotest ведёт себя странно |
| Swap-файлы | `~/.local/state/nvim/swap/` | Ошибка E325 |

Лог пишет только `WARN` и `ERROR` из уведомлений и ошибки из `:messages`. Сессии без интерфейса (headless, `nvim --embed` без хоста) в него не пишут. Переменная `NVIM_ERRORLOG` подменяет путь к логу, её ставят в проверочных прогонах, чтобы они не оставляли следов в настоящем логе.

## Как разбираем

1. Собрать повторяющиеся сигнатуры из `nvim-errors.log`: строки с `E\d+`, `vim.schedule callback`, `Lua callback`, трейсбэками.
2. Отнести каждую к одной из групп: сбой конфига, сбой окружения (JDK, CLI, swap, чужой процесс), опечатка пользователя, шум.
3. Найти причину в исходниках плагина или Neovim и воспроизвести её, прежде чем что-то менять.
4. Лечить причину так, чтобы одно изменение закрыло все появления проблемы, включая будущие. Точечная правка без проверки смежных случаев не принимается.
5. Добавить проверку, которая заметит возврат: тест в `tests/` или пункт в `:ConfigDoctor`.
6. Записать сюда или обновить запись в тот же день.

Строки вида `<80>xy` в сообщениях это служебные коды клавиш. `i<80>kr` значит `i` и следом `<Right>`. Расшифровка:

```lua
:lua print(vim.fn.keytrans(string.char(128, 107, 114)))
```

### Как проверяем

- `:ConfigDoctor` в nvim: отчёт по всем классам сбоев из этого гайдбука. Запускаем после `brew upgrade`, после `:Lazy update` и при любом подозрении.
- `scripts/test.sh`: тесты конфига. В headless сессиях и в детях тестов конфиг не грузится, настоящий лог они не трогают.
- Headless-прогон не видит плагинов, которые грузятся по `UIEnter` и `VeryLazy` (`config.keymaps`, `config.autocmds`, хуки уведомлений). Их проверяем в настоящем TUI.
- Псевдотерминал через `script -q /dev/null nvim` годится для проб без ввода (открыть отчёт, проверить хук). Для проверок редактирования он не годится: nvim шлёт терминалу запросы, ответов нет, и в буфер попадают чужие нажатия. Правки с клавишами проверяем через `nvim_feedkeys` в headless, погрузив нужные плагины через `require("lazy").load`. Lua для такой пробы кладём в файл и запускаем через `-c "luafile <файл>"`. Внутри нужны `pcall` и `qa!`: ошибка в скрипте иначе оставляет сессию открытой. Состояние пишем в файл, уведомления читаем из лога `NVIM_ERRORLOG`.

## Языковые серверы

### KLS не стартовал на системном JDK 25

- Статус: `вылечено` 26.11.2026.
- Симптом: в `lsp.log` при открытии Kotlin-файла стек `java.lang.IllegalArgumentException: 25.0.2` в `com.intellij.util.lang.JavaVersion.parse`. Там было 14 таких крэшей: 24.03 (1), 30.09 (4), 19.11, 24.11 и 25.11.2026 (7). В Kotlin не было completion и диагностики.
- Причина: Mason запускает `kotlin-language-server` 1.3.13 (внутри Kotlin 2.1.0) через `java` из PATH. Homebrew держит там `openjdk` 25.0.2, а `$JAVA_HOME` не задан. KLS не разбирает такую строку версии и умирает до ответа на `initialize`.
- Второй дефект, увиденный после первого: nvim-lspconfig задаёт KLS `init_options = { storagePath = <корень проекта> }`. Над файлом без Gradle или Maven корня поле пустое, таблица пустая и уходит в RPC массивом `[]`. Сервер ждёт объект и отвечает `InternalError: Expected BEGIN_OBJECT but was BEGIN_ARRAY` в `Configuration.kt`. То же пустое `init_options` есть у `jdtls`.
- Лечение: `lua/plugins/kotlin.lua` задаёт серверу `cmd_env.JAVA_HOME`. Путь ищет `lua/util/java.lua`: кег Homebrew `openjdk@21`, затем ответ `/usr/libexec/java_home -v 21`; кег раскрывается по реальному пути `bin/java` до настоящего дома JDK и сверяется с файлом `release`. Нужная major-версия лежит в константе `M.kls_major` и меняется там же, когда обновится KLS. `before_init` всегда отправляет объект: `storagePath` из корня, найденного на момент старта, иначе `{}`. Общая страховка в `lua/plugins/lsp.lua`: конфиг `*` превращает пустые `initializationOptions` любого сервера в `{}`.
- Проверено 26.11.2026: на JDK 25.0.2 процесс падает с кодом 1, на JDK 21 отвечает на `initialize`. В nvim клиент `kotlin_language_server` инициализируется и вне корня, и в каталоге с `settings.gradle.kts`. На проводе сервер получает `{}` (без страховки `[]`).
- Проверка: `:ConfigDoctor`, пункт «LSP servers can start». Открыть `.kt`-файл, `:LspInfo` показывает attached клиент.

### gopls отклонял устаревшую настройку

- Статус: `вылечено` 26.11.2026.
- Симптом: при каждом старте gopls уведомление `LSP[gopls] Invalid settings: setting option "analyses": the 'fieldalignment' analyzer was removed in gopls/v0.17.0`.
- Причина: `lua/plugins/go.lua` включал анализатор `fieldalignment`, который gopls удалил. Установлен gopls v0.21.1.
- Лечение: строка удалена. Настройки сервера сверяем с его версией после каждого обновления.
- Проверка: при открытии Go-файла уведомления нет, в `:ErrorLog` строки `Invalid settings` нет.

### gopls без единого view заливает экран ошибками

- Статус: `вылечено` 11.12.2026.
- Симптом: в `nvim-errors.log` строки `gopls: 0: no views` и `[telescope.builtin.lsp_definitions]: textDocument/definition : no views`. В `lsp.log` десятки строк `{ code = 0, message = "no views" }` (44 за три минуты 11.12.2026). В `:messages` сотни строк `lsp_signature handler: RPC[Error] code_name = unknown, code = 0, message = "no views"`. На каждом открытом файле ложные диагностики `typecheck` и `go list: No active builds contain ...`.
- Причина: gopls не загрузил ни одного view и продолжает отвечать ошибкой на каждый запрос. В этот раз открыт клон репозитория Go на master: в `src/go.mod` стоит `go 1.28`, установлен go1.24.5, go1.28 не выпущен, и загрузка toolchain отвечает `toolchain not available`. gopls сообщает об этом уровнем Error (`Error loading workspace folders (expected 1, got 0)` и причина), повторяет сообщение для каждого нового каталога пакета. Каждый неуспешный запрос nvim превращает в уведомление (`runtime/lua/vim/lsp/handlers.lua:720-724`), `lsp_signature.nvim` печатает своё на каждый запрос. Тот же класс дают закрытый модуль без доступа, недоступный toolchain и битый `go.mod`.
- Лечение: `lua/config/lsp_workspace.lua`. Сообщение `Error loading workspace folders (expected N, got 0)` останавливает клиент штатным `client:stop()`, сразу отключает его от буферов и показывает одно уведомление с текстом сервера. Обработчики стоят в `vim.lsp.config("*").handlers`: клиент смотрит туда раньше, чем в `vim.lsp.handlers` (`runtime/lua/vim/lsp/client.lua:657`). Ошибки ответов и `textDocument/publishDiagnostics` мёртвого клиента отбрасываются, остальные ответы уходят в текущий глобальный обработчик, `window/showMessage` в штатный обработчик nvim, захваченный при старте конфига. Пара (сервер, `root_dir`) до конца сессии считается мёртвой: обёртка `vim.lsp.start` не запускает сервер для неё. Пара берётся в том виде, в каком её видит `vim.lsp.start`. Для серверов, у которых корень задан через `root_markers` и ищется внутри `vim.lsp.start`, блокировка не сработает. Сегодня отметку ставит только gopls, у него корень задаёт функция (`nvim-lspconfig/lsp/gopls.lua:108`). `:LspRetry` снимает отметки и запускает сервер для текущего буфера. `lsp_signature.nvim` не печатает ошибки мёртвого клиента: `hook_signature()` в `lua/plugins/lsp-signature.lua` добавляет правило в опцию `ignore_error` плагина. Перезапуск блокируется, потому что иначе каждый новый файл снова запускает gopls и снова получает отказ.
- Диагностика: причина приходит в уведомлении. В `:ErrorLog` она попадает, если сообщение пришло позже первых секунд сессии: логгер перецепляется к noice раз в 5 секунд (`flush_interval_ms` в `lua/config/errorlog.lua`), уведомления первых секунд остаются только на экране. Состояние живой сессии читается без изменений командой `nvim --headless --server <v:servername> --remote-expr '<выражение>'`. В Neovim 0.12 сессия состоит из двух процессов, TUI `nvim .` и сервер `nvim --embed .` (`:h ui-lifecycle`), Lua выполняется в сервере. Сирота из пункта «no orphan embedded nvim» это сервер, у которого умер TUI.
- Проверка: `:ConfigDoctor`, пункты «LSP dead-workspace guard armed» и «lsp_signature ignores dead clients». `tests/lsp_workspace_spec.lua`. Открыть Go-файл в репозитории, который gopls не грузит: одно уведомление с причиной, в `:messages` нет `no views`, второй файл не запускает gopls. Проверено 11.12.2026 прогоном на реальном конфиге в headless и пробой в псевдотерминале с noice и lsp_signature.

### Сообщения серверов не доходят до экрана

- Статус: `вылечено` 11.12.2026.
- Симптом: в настоящем TUI ни одно `window/showMessage` не показывается и не попадает в `nvim-errors.log`. 11.12.2026 gopls сообщил `Error loading workspace folders (expected 1, got 0)` с причиной сбоя, в логе сессии остались только `no views`. В headless то же сообщение показывается.
- Причина: noice.nvim (коммит `7bfd942`, `lua/noice/lsp/message.lua:20`) присваивает `vim.lsp.handlers["window/showMessage"] = M._on_message`, а `_on_message` в плагине не определён. Обработчик становится `nil`, и `Client:_notification` (`runtime/lua/vim/lsp/client.lua:1318-1325`) выбрасывает уведомление. Ветка `main` noice содержит тот же код. noice грузится вместе с интерфейсом, поэтому headless-прогоны этого не видят.
- Лечение: `window/showMessage` принимает клиентский обработчик из `vim.lsp.config("*").handlers` (`lua/config/lsp_workspace.lua`), глобальную таблицу noice больше не затрагивает. Фатальное сообщение gopls останавливает сервер, остальные уходят в штатный обработчик nvim и показываются через `vim.notify`.
- Проверка: в TUI в буфере с LSP выполнить `:lua for _, c in ipairs(vim.lsp.get_clients()) do c:_notification("window/showMessage", { type = 2, message = "probe" }) end`. Показывается уведомление `LSP[<сервер>] probe`, через 5 секунд строка `probe` есть в `:ErrorLog`. Проверено 11.12.2026 пробой в псевдотерминале.

## Treesitter

### Запросы новее парсеров

- Статус: `вылечено` 26.11.2026.
- Симптом: `vim.schedule callback: .../vim/treesitter/query.lua:374: Query error at 391:4. Invalid node type "interpolation_expression_start"` при полнотекстовом поиске через snacks picker. Для diff было `Invalid node type "change"`.
- Причина: парсеры в `~/.local/share/nvim/site/parser/*.so` собираются один раз и не пересобирались при обновлении nvim-treesitter. Запросы приезжают вместе с плагином, парсеры оставались старыми. 26.11.2026 из 48 парсеров 20 были устаревшими: c, diff, git_config, git_rebase, gitcommit, helm, json, json5, kotlin, luadoc, markdown, markdown_inline, nix, query, rst, rust, sql, vim, vimdoc, yaml.
- Почему не было пересборки: `:TSUpdate` требует CLI `tree-sitter`. CLI установлен в Mason (`tree-sitter-cli` 0.26.9), но Mason дописывает свой `bin` в PATH только внутри `require("mason").setup()`, а грузится лениво: по `:Mason` или вместе с nvim-lspconfig при открытии первого файла. В сессии без открытых файлов CLI невидим. Хук сборки LazyVim (`ensure_treesitter_cli`) в такой сессии не вызывает колбэк: пакет уже установлен, а в PATH его нет. Пересборка тихо пропускалась. 19.11 это видно по строке `[nvim-treesitter/install/kotlin] error: ... ENOENT (cmd): 'tree-sitter'`.
- Лечение: (1) `lua/config/options.lua` дописывает `mason/bin` в PATH при старте конфига, у Mason стоит `PATH = "skip"` (`lua/plugins/mason.lua`), чтобы путь не задваивался; (2) автокоманда на `User LazyUpdate` в `lua/config/autocmds.lua` запускает пересборку через `LazyVim.treesitter.build`, событие срабатывает и после `:Lazy sync`; (3) разово выполнен `:TSUpdate`, пересобраны 20 из 20. Копия прежних парсеров лежит в `~/.local/share/nvim/parser-backup-20261126` (31 МБ), её можно удалить.
- Проверка: `:ConfigDoctor`, пункты «treesitter parsers match pins» и «parser queries compile». Повторный `:TSUpdate` отвечает `All parsers are up-to-date` (подтверждено 26.11.2026: 48 из 48 в синхронизации).

## Лог ошибок

### Логгер не видел уведомления в настоящем TUI

- Статус: `вылечено` 26.11.2026.
- Симптом: в `nvim-errors.log` не было ни одной записи с уровнем `ERROR` или `WARN`, хотя уведомления об ошибках показывались. Строки `LSP[gopls] Invalid settings` в логе не было.
- Причина: `lua/config/errorlog.lua` оборачивал `vim.notify` при старте и один раз на `VimEnter`. noice.nvim подменяет `vim.notify` позже, и обёртка выпадала из цепочки. В headless обёртка на месте, поэтому дефект не виден в тестах.
- Обёртка поверх noice не годится: noice каждую секунду сверяет, что `vim.notify` это его функция, и при чужой обёртке показывает ошибку `vim.notify has been overwritten by another plugin`.
- Лечение в `errorlog.lua`: (1) на каждом тике таймера хук перецепляется за `vim.notify`, если его подменили; (2) когда noice владеет `vim.notify`, логгер цепляется к менеджеру сообщений noice (`Manager.add`) и читает уведомления оттуда; (3) пишутся только `WARN` и `ERROR`; (4) сессии без интерфейса не пишут ничего, ошибки до подключения интерфейса копятся в памяти; (5) из `:messages` остаются ошибки и трейсбэки, `N lines yanked` и сообщения об открытии файлов отбрасываются; окно с изменённым `v:errmsg` пишется целиком, чтобы не терять ошибки без кода; (6) путь можно подменить через `NVIM_ERRORLOG`.
- Проверено 26.11.2026 в TUI: `vim.notify` остаётся функцией noice, уведомление об ошибке попадает в лог с источником, информационное не попадает, ошибки «overwritten» нет. Headless-сессии оставляют лог без изменений.
- Проверка: `:ConfigDoctor`, пункт «error logger armed». В TUI выполнить `:lua vim.notify("probe", vim.log.levels.ERROR)`, через 5 секунд строка `probe` есть в `:ErrorLog`.

### Запуск тестов стирал настоящий лог

- Статус: `вылечено` 26.11.2026.
- Симптом: после `PlenaryBustedDirectory tests` в `nvim-errors.log` оставались только строки `=== session ===`, история была стёрта. 26.11.2026 это случилось при трёх прогонах. Лог восстановлен из сохранившейся выдачи `read`, размер совпал с исходным (34677 байт, 819 строк).
- Причина: plenary запускает каждый spec в дочернем nvim. Без опции `minimal_init` дочерний процесс стартует без `-u` и грузит весь конфиг (`lua/plenary/test_harness.lua:89-98`), внешний `-u tests/minimal_init.lua` на него не действует. В конфиге `errorlog.setup()` ставил путь на настоящий лог, затем `before_each` в `tests/errorlog_spec.lua` звал `errorlog.clear()`, а тот делал `os.remove(M.path)`.
- Вторая сторона той же ошибки: с `minimal_init` конфиг не грузится, `M.path` равен nil, и `clear()` падал с `bad argument #1 to 'remove'`. Тест проходил только тогда, когда удалял настоящий лог.
- Лечение: в `errorlog.lua` сброс состояния (`reset`) отделён от удаления файла (`clear`); `clear` удаляет файл только у команды `:ErrorLogClear` или когда файл не стандартный. Тест вызывает `setup()` с временным путём и никогда не зовёт `clear()` до него. Команда с `minimal_init` вынесена в `scripts/test.sh`. Плюс логгер в сессиях без интерфейса ничего не пишет, поэтому даже команда без `minimal_init` лог не трогает.
- Проверка: размер и контрольная сумма `nvim-errors.log` до и после прогона тестов совпадают (подтверждено 26.11.2026 для обеих команд, 63 теста проходят).

### Обёртка логгера замкнула очередь уведомлений LazyVim

- Статус: `вылечено` 15.12.2026.
- Симптом: сессия, начавшаяся с уведомления, около четырёх минут не отвечает, потом `vim.schedule callback: table overflow` со стеком `[C]: in function 'insert'`, `LazyVim/lua/lazyvim/util/init.lua:147: in function 'notify'`, выше `:165`. 15.12.2026 две сессии с предупреждением «Big file detected» при старте: 14:40:41 → 14:44:52 (`wallet_resp.json`) и 15:35:01 → 15:39:36 (`routeRights.json`). В псевдотерминале то же: сервер `nvim --embed` с `routeRights.json` за 16 секунд не ответил на `--remote-expr`, с обычным JSON отвечает сразу.
- Причина: `LazyVim.lazy_notify()` ставит на первые 500 мс временный `vim.notify`, тот копит уведомления в `notifs`, затем цикл `for _, notif in ipairs(notifs)` переигрывает их в текущий `vim.notify` (`lazyvim/util/init.lua:144-167`). `wrap_notify()` в `errorlog.lua` на `VimEnter` перецеплялся за текущий `vim.notify`, захватывал временную функцию в `base`, и каждое переигранное уведомление возвращалось в `notifs`: цикл шёл по таблице, в которую писал. В headless на реальном конфиге: без перецепления `M.log` вызван 1 раз, с перецеплением 200000 раз за 8 секунд (снял бюджетом пробы). Хватает одного уведомления в первые 500 мс.
- Лечение: `wrap_notify()` не оборачивает `vim.notify`, определённый в `lazyvim/util/init.lua` (`debug.getinfo(fn, "S").source`, без номера строки), и пробует снова на следующем тике. Без noice уведомление первых 500 мс доходит до лога через восстановленный `orig`. В TUI его переигрывает noice до того, как логгер цепляется к его менеджеру, поэтому оно остаётся на экране, как и любые уведомления первых секунд (см. «Сообщения серверов не доходят до экрана»). Очередь опознаётся по файлу: если LazyVim переведёт функцию в другой файл, зависание вернётся.
- Проверка: `tests/errorlog_spec.lua`, тест «does not wrap the LazyVim replay queue». Прогон на реальном конфиге в headless: `LazyVim.lazy_notify()`, тик логгера, одно уведомление, пауза 1 секунда: `M.log` вызван один раз. В TUI `nvim ~/programming/abs-new-era/routeRights.json`: сервер отвечает на `--remote-expr` в первую секунду (проверено 15.12.2026 в псевдотерминале).

## Русская раскладка

Раскладка обрабатывается на четырёх поверхностях ввода. Таблица одна, в `lua/util/ru_layout.lua`; из неё генерируются `langmap`, переводчик командной строки и обёртка запросов «нажмите клавишу».

| Поверхность | Механизм | Состояние |
|---|---|---|
| Встроенные команды Normal | `vim.opt.langmap` в `lua/config/options.lua` | `вылечено` 18.11.2026 |
| Маппинги плагинов | `Wansmer/langmapper.nvim`, правило «настоящий маппинг выигрывает» в `lua/util/langmapper_compat.lua` | `вылечено` 18.11.2026, коллизии закрыты 30.11.2026 |
| Командная строка `:` | переводчик в `options.lua`, переключатель `:RuCmdToggle` | `вылечено`, `E492` с кириллицей не повторяется после 18.11.2026 |
| Запросы «нажмите клавишу» через `getcharstr()` | обёртка `vim.fn.getcharstr`, триггеры which-key согласованы в `lua/util/which_key_compat.lua` | `вылечено` 26.11.2026, which-key согласован 30.11.2026 |

### mini.ai не понимал кириллицу после `i`/`a`

- Статус: `вылечено` 26.11.2026.
- Симптом: `(mini.ai) No textobject "aа" found covering region within 500 lines` на русской раскладке при попытке `af`. Три случая: 18.11 и 23.11.2026.
- Причина: `getcharstr()` не применяет `langmap`. Проверено 26.11.2026 в TUI на чистом nvim: с `langmap=аф;fa` функция вернула `а` вместо `f`. mini.ai читает символ ровно так (`lua/mini/ai.lua:2048`). То же делают snacks picker при выборе окна (`snacks/picker/util/init.lua:488`) и which-key (`which-key/state.lua:33`).
- Лечение: обёртка `vim.fn.getcharstr` переводит кириллицу в латиницу для всех таких запросов. mini.ai ищет функцию в момент вызова и получает обёртку. Заодно найдена спрятанная ошибка прежней таблицы: в строке заглавных первая буква была латинской `Ë` (U+00CB) вместо `Ё` (U+0401), поэтому Shift+`ё` в Normal режиме не транслировался. Клавиши `б` и `ю` теперь тоже в `langmap`.
- Проверка: `:ConfigDoctor`, пункт «Russian layout surfaces». На русской раскладке `ci` и клавиша `г` меняют вызов функции так же, как `ciu` на латинице (проверено 26.11.2026 через `nvim_feedkeys`).
- Заметка по клавишам: в этой версии LazyVim `f` в mini.ai это определение функции (treesitter), `u` это вызов функции. Кириллическая `а` соответствует клавише `f`, `г` соответствует `u`.

### Клик мышью при открытом меню which-key портит буфер

- Статус: `вылечено` 30.11.2026.
- Симптом: после `gr` и клика мышью вместо одного символа в строке появляется текст `<LeftMouse>`. Два случая того же корня: клик в меню `g` открывает сплит с `E426: Tag not found`, а `gr` и следующая клавиша молча заменяют символ под курсором.
- Причина: which-key читает следующую клавишу сам, через `getcharstr()`, и, не найдя её в дереве, досылает в nvim всю последовательность (`M.execute` в `which-key/state.lua`). Событие мыши для него тоже клавиша. В буфере без LSP `gr` не маппинг, меню ждёт, клик попадает в `gr<LeftMouse>`. Встроенный `gr` в 0.12.6 (`nv_vreplace`) кладёт символ в stuff-буфер и открывает Virtual Replace без проверки на спецклавишу. В пробе 27.11.2026 строка `getClientsBalanceByWallets` получила вместо `G` ASCII-байты 60, 76, 101, 102.
- Лечение: `lua/util/which_key_compat.lua` оборачивает `State.getchar`: событие мыши или колеса закрывает меню и отбрасывается. Глобальный маппинг `gr` в `lua/config/keymaps.lua` (`nowait`) закрывает встроенную замену в буферах без LSP: which-key видит настоящий маппинг и выполняет его сразу. Возвращать событие в nvim через `nvim_feedkeys` нельзя: нотация `<LeftMouse><20,2>` печатается как текст.
- Проверка: `:ConfigDoctor`, пункты «which-key pointer guard armed» и «gr never falls to the builtin». `tests/which_key_compat_spec.lua`, `tests/which_key_scenario_spec.lua`.

### Триггеры which-key спорят с переводами langmapper

- Статус: `вылечено` 30.11.2026.
- Симптом: на русской раскладке `пк` (`gr`) и `пв` (`gd`) через сессию ведут во встроенные команды вместо LSP. В 32 прогонах реального конфига порядок триггеров «g затем п» давал `feedkeys(пd)` без вызова маппинга, обратный порядок работал.
- Причина: langmapper переводит служебные триггеры which-key (`g` → `п`), а which-key заводит и собственный триггер на `п`: фильтр односимвольных префиксов в `which-key/buf.lua` (`is_safe`) пропускает всё, что не попадает под `[a-z]`. Последний созданный триггер перезаписывает второй, порядок зависит от хеша таблицы и меняется от сессии к сессии. Когда выигрывает `п`, меню открывается на узле `п`, обёртка `getcharstr` переводит `к` в `r`, под узлом `п` такого ребёнка нет, и which-key досылает `пr`. Встроенный `g` берёт `r` через `langmap`, маппинг `gr` не вызывается.
- Лечение: `lua/util/which_key_compat.lua` оборачивает `Triggers.update`: which-key создаёт триггеры только для ASCII-префиксов, кириллические приходят из переводов langmapper. В обеих раскладках which-key открывает латинское дерево, обёртка `getcharstr` переводит нажатия в латиницу. Проверено 27.11.2026 на реальном конфиге: `п`, пауза, `к` вызывает маппинг `gr` при обоих порядках триггеров.
- Проверка: `:ConfigDoctor`, пункт «which-key triggers stay ASCII». `tests/which_key_scenario_spec.lua`.

### Перевод langmapper занял lhs настоящего маппинга

- Статус: `вылечено` 30.11.2026.
- Симптом: `<leader>/` сплитит окно вправо, на русской раскладке та же клавиша открывает scratch-буфер.
- Причина: `langmapper.utils._map_for_layouts` регистрирует переведённый lhs без проверки, занят ли он. В русской раскладке `|` лежит на клавише `/`, поэтому перевод `<leader>|` («Split Window Right», `LazyVim/lua/lazyvim/config/keymaps.lua:200`) занял `" /"` у grep. Символы `.`, `,`, `/`, `|`, `?` есть в обеих раскладках на разных клавишах, и по символу nvim не узнаёт раскладку. Upstream знает о классе и закрыл его как not planned (Wansmer/langmapper.nvim#50).
- Лечение: `lua/util/langmapper_compat.lua` оборачивает `_map_for_layouts`: перевод не регистрируется, если на его lhs стоит настоящий маппинг (description без пометки `LM (`). Список `translated_wins` в `lua/plugins/langmapper.lua` отдаёт слот `.` маппингу `<leader>/`: после `VeryLazy` маппинг на слоте снимается, на его место встаёт перевод `<leader>/`. Scratch-буфер переехал на `<leader>p`. В латинице `<leader>.` теперь тоже grep.
- Проверка: `:ConfigDoctor`, пункт «langmapper keeps real mappings». `tests/langmapper_compat_spec.lua`.

## Буферы и файлы

### E325 при переходе по LSP

- Статус: `вылечено` 26.11.2026.
- Симптом: `vim.schedule callback: .../vim/lsp/util.lua:1049: Vim:E325: ATTENTION`. Стек: `nvim_win_set_buf`, над ней `show_document`, над ней `telescope/builtin/__lsp.lua:234`. Пять случаев: 20.11.2026 в `115fz-diff` и четыре за 40 секунд 25.11.2026 в `operations-register`. Рядом один случай `util.lua:1051: Invalid window id: 1012` 19.11, тот же путь.
- Причина: был включён `swapfile`. Когда ровно один результат у references, definitions или implementation, Telescope сразу открывает файл через `show_document`. Если у файла есть swap от другого nvim, открытие буфера требует диалога, а из колбэка диалог показать нельзя, и запрос падает. Второй nvim был осиротевшим процессом: `nvim --embed .` (PID 84170), запущен 25.11.2026 в 14:01 из Ghostty в `operations-register`, его stdio был отозван, хост мёртв. Он держал `swap/...router_test.go.swp` и gopls. Там же лежал swap от 10.06.2026 (`wb-bank-bff/.../service.go.swp`).
- Лечение: `opt.swapfile = false` в `options.lua`. История отмены персистентная (`undofile` включён), восстановление после падения через swap не используется, а конфликты между экземплярами nvim у нас регулярные. Разово 26.11.2026: сирота завершён сигналом TERM вместе с дочерними gopls и nvim, оба swap-файла удалены. Если swap когда-нибудь понадобится снова, диалог убирает `shortmess:append("A")`.
- Проверка: `:ConfigDoctor`, пункт «no leftover swap files». Один и тот же файл открыт в двух nvim, во втором `gr` на символе с единственным результатом проходит без ошибки.

### Небольшой JSON считался большим файлом

- Статус: `вылечено` 15.12.2026.
- Симптом: `Big file detected routeRights.json. Some Neovim features have been disabled` для файла в 10717 байт. Файл открыт с filetype `bigfile`: нет LSP, treesitter и автодополнения (`vim.b.completion = false`), подсветка регулярными выражениями. Предупреждение при старте сессии запускало зависание из записи «Обёртка логгера замкнула очередь уведомлений LazyVim».
- Причина: snacks помечает файл `bigfile`, если средняя длина строки больше `line_length`, по умолчанию 1000: `return (size - lines) / lines > opts.line_length and "bigfile" or nil` (`snacks/bigfile.lua:56`). В `routeRights.json` 3 строки, одна на 10712 символов, средняя 3571. Любой JSON в одну строку длиннее килобайта попадал под правило. На реальном конфиге однострочный JSON открывается за 2 мс (8 КБ) и за 6 мс (875 КБ), порог 1000 ничего не защищал.
- Лечение: `lua/plugins/snacks.lua` задаёт `bigfile.line_length = 262144`. Порог по размеру 1,5 МБ не менялся.
- Проверка: `:edit ~/programming/abs-new-era/routeRights.json` даёт `filetype=json`, предупреждения нет; JSON одной строкой в 262146 байт даёт `bigfile` (проверено 15.12.2026 в headless на реальном конфиге и в псевдотерминале).

### mini.ai получил стрелку или Backspace

- Статус: `шум`.
- Симптом: `(mini.ai) No textobject "i<80>kr" found ...`, два случая 20.11.2026 в `115fz-diff/main.go`, и `i<80>kb` 18.11.2026.
- Причина: `<80>kr` это `<Right>`, `<80>kb` это `<BS>` (проверено 26.11.2026 через `vim.fn.keytrans`). После `i` нажата не та клавиша. Псевдоклавиша CursorHold тут ни при чём: в 0.12.6 ядро создаёт её событием в очереди (`src/nvim/os/input.c`), а `getchar()` во время ожидания обрабатывает очередь и не возвращает её.

### `E211: File ... no longer available`

- Статус: `шум`.
- Файл удалили или переименовали снаружи (агент, git), nvim попытался его перечитать. Один случай 19.11.2026.

### `WARNING: The file has been changed since reading it!!!`

- Статус: `шум`.
- Файл изменили снаружи между чтением и записью. Так бывает при работе с агентом в одном проекте. Один случай 20.11.2026.

### `diagnostic.lua:1845: Index out of bounds`

- Статус: `вылечено` 18.11.2026.
- Причина: устаревшие диагностики LSP за концом буфера, баг Neovim #40838.
- Лечение: `lua/config/diagnostics.lua` отбрасывает и обрезает такие диапазоны перед показом подчёркиваний.
- Проверка: после 18.11.2026 в логе не повторялось.

## Командная строка

### `E492: Not an editor command: Qa`

- Статус: `вылечено` 26.11.2026.
- Симптом: три случая 20.11 и 23.11.2026. Похоже на задержанный Shift: набрано `:Qa` вместо `:qa`.
- Причина: ни одной из команд `Q`, `Qa`, `QA`, `W`, `Wa`, `Wq`, `WQ`, `X` в nvim не было.
- Лечение: `lua/config/commands.lua` заводит алиасы одним циклом по таблице пар «как могли набрать» и «что имели в виду». Аргументы и `!` передаются настоящей команде. Таблица расширяется одной строкой.
- Проверка: `:Qa` закрывает nvim; `tests/commands_spec.lua`.

### `E433: No tags file` и `E426: Tag not found`

- Статус: `вылечено` 26.11.2026.
- Симптом: один случай 19.11.2026 на символе `AccountStatementEntriesSql` в Go.
- Причина: `<C-]>` и `g<C-]>` не были переназначены и звали прыжок по тегам, а файла `tags` в проектах нет. Переход по коду делает gopls.
- Лечение: `lua/config/keymaps.lua`: `<C-]>` и `g<C-]>` идут через `vim.lsp.buf.definition()`, если к буферу прикреплён клиент с `textDocument/definition`, иначе остаётся нативный прыжок по тегам.
- Проверка: в Go-файле `Ctrl-]` открывает определение.

## `:ConfigDoctor`

Команда проверяет классы сбоев из этого гайдбука и открывает отчёт в сплите. Красные пункты попадают в `nvim-errors.log` как уведомление об ошибке.

| Пункт | Что проверяет |
|---|---|
| treesitter parsers match pins | `site/parser-info/*.revision` совпадают с версиями в плагине |
| parser queries compile | каждый `site/parser/*.so` грузится, запросы `highlights`, `injections`, `locals`, `folds` собираются |
| tree-sitter CLI and C compiler visible | `tree-sitter` и `cc` видны внутри nvim |
| no leftover swap files | каталог swap пуст |
| error logger armed | логгер включён и держит хук уведомлений |
| Russian layout surfaces | `langmap` задан, обёртка `getcharstr` стоит, langmapper загружен |
| LSP servers can start | у включённых серверов исполняется `cmd`, `JAVA_HOME` это настоящий JDK нужной версии |
| LSP dead-workspace guard armed | обработчик `window/showMessage` в `vim.lsp.config("*")` и обёртка `vim.lsp.start` стоят на месте |
| lsp_signature ignores dead clients | опция `ignore_error` плагина содержит правило мёртвого клиента |
| no orphan embedded nvim | нет процессов `nvim --embed` с мёртвым родителем |
| which-key pointer guard armed | событие мыши закрывает меню which-key, обёртка `State.getchar` на месте |
| which-key triggers stay ASCII | обёртка `Triggers.update` на месте, среди триггеров нет кириллицы |
| langmapper keeps real mappings | обёртка `_map_for_layouts` на месте, победители слота стоят на месте |
| gr never falls to the builtin | глобальный маппинг `gr` существует |

Код в `lua/util/doctor.lua`, тесты в `tests/doctor_spec.lua`.

## Шум в `lsp.log`

- `semantic tokens: range .../register-service/service.go too large (113932 > 100000)`: сервер не отдаёт семантические токены для этого файла. Подсветка через treesitter работает. Лечится делением файла в проекте, конфиг не при чём.
- `signature help failed: call operand is not a func or type`: диагностические строки gopls уровня INFO попадают в лог как `ERROR`.
- `The language server yamlls triggers a registerCapability handler ... despite dynamicRegistration set to false`: несогласованность nvim и yamlls, три случая.

## Прочий шум

- `nvim.log`, `TUI: terminal mode 69/2026/2027/2031/2048 detected`: согласование kitty keyboard protocol при старте, пять строк на сессию.
- `E481: No range allowed`, `Already at oldest change`, `E492: Not an editor command: LazySync`: одиночные опечатки и тайминг. `LazySync` было набрано до того, как lazy.nvim зарегистрировал команду.
- `neotest-golang.log`, `Found duplicate subtest names: TestFillPersonalData::override_receiver_by_client`: замечание относится к тестам проекта.

## Правила, чтобы не возвращаться

- Проверочный nvim запускаем с `--headless -n` и завершаем. `nvim --embed` без хоста остаётся сиротой и держит swap и языковые серверы.
- Любому проверочному nvim с интерфейсом ставим `NVIM_ERRORLOG` на временный файл.
- Тесты запускаем через `scripts/test.sh`.
- После `brew upgrade`, смены или удаления JDK, CLI и компилятора запускаем `:ConfigDoctor`.
- После `:Lazy update` парсеры пересобираются сами; сверки ради смотрим пункт деревьев в `:ConfigDoctor`.
- Новые настройки языкового сервера сверяем с документацией его установленной версии. Пустой `init_options` в Lua это массив на проводе, объектом его делает страховка из `lua/plugins/lsp.lua`.
- После обновления which-key или langmapper запускаем `:ConfigDoctor`: четыре обёртки стоят на внутренних функциях этих плагинов. После обновления lsp_signature тоже: его правило стоит в опции `ignore_error` и читает глобальную таблицу `_LSP_SIG_CFG`.
- После обновления LazyVim или snacks открываем JSON с длинной строкой при старте (`nvim <файл>`): файл получает `filetype=json`, редактор отвечает сразу. Очередь уведомлений LazyVim опознаётся по файлу `lazyvim/util/init.lua`, порог `bigfile` лежит в `lua/plugins/snacks.lua`.
- На Neovim 0.13 перевод n-маппингов в langmapper можно снять: PR neovim/neovim#40148 учит `'langmap'` запускать пользовательские маппинги для кириллицы. Перед этим ждём закрытия #43003 (многоклавишный маппинг не ждёт вторую клавишу) и проверки #42850 (Ctrl-маппинги).
