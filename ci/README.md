# `ci/base-config` — минимальная базовая конфигурация для YaxUnit в CI

Расширению `zod_1c` нужен заимствованный `Язык.Русский`: в его выгрузке
(`src/Languages/Русский.xml`) объект помечен `ObjectBelonging = Adopted` с
`ExtendedConfigurationObject = 0663bf5b-bcba-4a40-a862-a0b3baa2d884`, а у
конфигурации заданы `ОсновнойЯзык = Language.Русский` и
`РежимСовместимостиИнтерфейса = TaxiEnableVersion8_2`.

К пустой ИБ (`ibcmd infobase create`) такое расширение применяется только с
`--force`: `ibcmd infobase config apply --extension=zod_1c` без него падает на
«Object not found: Language.Русский» и «Value of DefaultLanguage property …
does not match the value in the extended configuration». Применение с `--force`
оставляет конфигурацию БД с неверной цифровой подписью, и `1cv8c` завершается
кодом 1 с сообщением «Цифровая подпись конфигурации неверна» — прогон YaxUnit
не начинается.

Поэтому job `yaxunit` (.github/workflows/release.yml) сначала загружает в ИБ
эту базовую конфигурацию, а затем применяет расширения штатно, без `--force`.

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
