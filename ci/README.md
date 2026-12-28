# `ci/base-config` — минимальная базовая конфигурация для YaxUnit в CI

Расширение `zod_1c` заимствует `Язык.Русский`: в его выгрузке
(`src/Languages/Русский.xml`) объект помечен `ObjectBelonging = Adopted` с
`ExtendedConfigurationObject = 0663bf5b-bcba-4a40-a862-a0b3baa2d884`, а у
конфигурации заданы `ОсновнойЯзык = Language.Русский` и
`РежимСовместимостиИнтерфейса = TaxiEnableVersion8_2`.

К пустой ИБ (`ibcmd infobase create`) такое расширение применяется только с
`--force`: `ibcmd infobase config apply --extension=zod_1c` без него падает на
«Object not found: Language.Русский» и «Value of DefaultLanguage property …
does not match the value in the extended configuration». Поэтому job `yaxunit`
(.github/workflows/release.yml) сначала загружает в ИБ эту базовую
конфигурацию — тогда `Language.Русский` существует по-настоящему и заимствование
совпадает по `uuid`.

## Как запускается прогон

Схема повторяет CI самого YaxUnit (`bia-technologies/yaxunit`,
`.github/workflows/step-run-tests.yml` и `1CDevFlow/workflows/actions/load-extension`):

1. `ibcmd infobase create --db-path=<абсолютный путь>` (абсолютный — потому что
   `ibcmd.exe` на Windows разрешает относительный `--db-path` не от cwd);
2. импорт `ci/base-config` и `ibcmd infobase config apply --force`;
3. для каждого расширения — `config load/import` → `config apply --force` →
   `config extension update --safe-mode=no --unsafe-action-protection=no`;
4. `ibsrv --db-path=file-db` + `1cv8c /WS "http://localhost:8314" /C"RunUnitTests=…"`.

Безопасный режим снимается обязательно: в нём ЮТ не читает `yaxunit-config.json`
(«Расширение подключено в безопасном режиме»).

Запуск **не** в файловом режиме: `1cv8c /F file-db` на ИБ, собранной `ibcmd`,
завершается кодом 1 с «Цифровая подпись конфигурации неверна» ещё до старта ЮТ —
и с базовой конфигурацией, и без неё, и с `--force`, и без. Пересчитать подпись
Конфигуратором (`1cv8.exe DESIGNER /UpdateDBCfg`) на раннере нельзя: лицензии 1С
там нет («License not found»). Через `ibsrv` + `/WS` прогон идёт.

## Что внутри

- `Configuration.xml` — пустая конфигурация: `DefaultLanguage = Language.Русский`,
  `InterfaceCompatibilityMode = TaxiEnableVersion8_2`,
  `CompatibilityMode = Version8_3_27`, `ConfigurationExtensionCompatibilityMode =
  Version8_3_27`, единственный объект — `Language.Русский`.
- `Languages/Русский.xml` — язык с `uuid = 0663bf5b-bcba-4a40-a862-a0b3baa2d884`.
  Именно этот идентификатор указан в `ExtendedConfigurationObject` расширения
  `zod_1c`, поэтому он и взят для базы.

`ConfigDumpInfo.xml` не хранится (в `.gitignore`, как и у `src/`, `tests/`):
проверено, что импорт и загрузка выгрузки без него проходят.

## Проверено

В CI (job `yaxunit` в `.github/workflows/release.yml`, run 52202035604):
`ibcmd` собрал ИБ из `ci/base-config`, применил три расширения, `ibsrv` +
`1cv8c /WS` прогнали набор — 30 наборов, 380 тестов, 0 падений, 0 ошибок,
`exit-code.txt` = 0.

Локально, платформа 8.3.27.2130, ИБ создана `CREATEINFOBASE`, далее
`1cv8.exe DESIGNER /F … /LoadConfigFromFiles … /UpdateDBCfg`:

| Шаг | Результат |
| --- | --- |
| `ci/base-config` → ИБ | `Обновление конфигурации успешно завершено` |
| `src` (`-Extension zod_1c`) → применение | код 0 |
| `tests` (`-Extension zod_1c_tests`) → применение | код 0 |
| `YAxUnit.cfe` (`-Extension YAXUNIT`) → применение | код 0 |
| `1cv8c /F … /C"RunUnitTests=…"` | YaxUnit стартует и читает `yaxunit-config.json` |

## Как обновлять

Выгрузку пишет Конфигуратор 8.5 в формате 2.21 (`Version8_5_1`, `<Caption/>`,
`<ShortCaption/>`), который 8.3.27 не читает — файлы приведены к формату 2.20:
убраны свойства `Auxiliary*`, `MainClientApplicationWindowInterfaceVariant`,
`ClientApplicationTheme`, `ClientApplicationWindowsOpenVariant`,
`Version85InterfaceMigrationMode`, значения `Version8_5_1` заменены на
`Version8_3_27`. Регрессию ловит `scripts/check-dump-format.ps1` (каталог
`ci/base-config` входит в проверяемые корни).
