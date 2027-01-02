<#
.SYNOPSIS
Проверяет, что выгрузки расширений `src/`, `tests/`, `ci/base-config` и вклад
метаданных пакета `typedbsl/metadata/` читаются платформой 8.3.27.

.DESCRIPTION
Платформа релизного конвейера (`.github/workflows/release.yml`,
`V8_VERSION: 8.3.27.2130`) понимает XML-выгрузку версии формата не выше 2.20:
файл с `version="2.21"` в `MetaDataObject` она отвергает с «Неизвестная версия
формата 2.21 загружаемого файла». Версию 2.21 пишет Конфигуратор 8.5 при
сохранении — вместе с ней в `Configuration.xml` появляются свойства, которых у
`Configuration` в 8.3.27 нет («Неверное свойство объекта метаданных. Свойство
Caption не входит в состав объекта метаданных Configuration»), и значение
`InterfaceCompatibilityMode` = `Version8_5EnableTaxi`.

Поэтому скрипт требует: во всех `*.xml` выгрузок `version="2.20"`, а в
`Configuration.xml` — ни `<Caption/>`, ни `<ShortCaption/>`, ни значений с
`Version8_5`. Проверено на 8.3.27.2130 (`1cv8.exe DESIGNER /LoadConfigFromFiles
… -Extension …`): выгрузки с форматом 2.20 без 8.5-свойств грузятся как
`zod_1c` и `zod_1c_tests` без ошибок.

.PARAMETER Roots
Каталоги выгрузок, по умолчанию `src`, `tests`, `ci/base-config` и
`typedbsl/metadata` в корне репозитория.

.EXAMPLE
pwsh scripts/check-dump-format.ps1
#>
[CmdletBinding()]
param(
    [string[]]$Roots
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$here = $PSScriptRoot
if (-not $here) {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$repoRoot = Split-Path -Parent $here
if (-not $Roots -or $Roots.Count -eq 0) {
    $Roots = @('src', 'tests', 'ci/base-config', 'typedbsl/metadata')
}

$expectedFormat = '2.20'
$formatPattern = 'MDClasses"[^>]*version="([0-9]+\.[0-9]+)"'
# Свойства `Configuration`, которых в 8.3.27 нет (появляются при сохранении в 8.5).
$forbiddenInConfiguration = @('Caption', 'ShortCaption')
# Значения перечислений, появившиеся в 8.5 (`Version8_5EnableTaxi` и подобные).
$forbiddenAnywhere = 'Version8_5'

$problems = New-Object System.Collections.Generic.List[string]
$checked = 0

foreach ($root in $Roots) {
    $dir = if ([IO.Path]::IsPathRooted($root)) { $root } else { Join-Path $repoRoot $root }
    if (-not (Test-Path -LiteralPath $dir)) {
        $problems.Add("нет каталога выгрузки: $root")
        continue
    }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter '*.xml' |
        Where-Object { $_.Name -ne 'ConfigDumpInfo.xml' })
    foreach ($file in $files) {
        $text = [IO.File]::ReadAllText($file.FullName)
        $rel = $root + '/' + $file.FullName.Substring($dir.Length).TrimStart('\', '/') -replace '\\', '/'
        $checked++

        $match = [regex]::Match($text, $formatPattern)
        if (-not $match.Success) {
            $problems.Add("${rel}: не найден атрибут version у MetaDataObject")
        }
        elseif ($match.Groups[1].Value -ne $expectedFormat) {
            $problems.Add("${rel}: формат $($match.Groups[1].Value), нужен $expectedFormat (платформа 8.3.27)")
        }

        if ($file.Name -eq 'Configuration.xml') {
            foreach ($name in $forbiddenInConfiguration) {
                if ($text.Contains("<$name/>")) {
                    $problems.Add("${rel}: свойство $name есть только в 8.5")
                }
            }
        }

        if ($text.Contains($forbiddenAnywhere)) {
            $problems.Add("${rel}: значение перечисления из 8.5 ($forbiddenAnywhere)")
        }
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Write-Host "Ошибка: выгрузки должны быть в формате $expectedFormat без конструкций 8.5" -ForegroundColor Red
    exit 1
}

Write-Host "Формат выгрузок в порядке: $checked файлов, $expectedFormat"
