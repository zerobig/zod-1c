<#
.SYNOPSIS
Проверяет, что в общих модулях 1С нет объявлений переменных на уровне модуля.

.DESCRIPTION
Общий модуль платформы может содержать только процедуры и функции: `Перем` вне
процедуры/функции платформа не компилирует и роняет загрузку всего модуля
сообщением «Данный модуль может содержать только определения процедур и функций»
(`[ОшибкаКомпиляцииВстроенногоЯзыка]`). На этом упал первый прогон YaxUnit:
диспетчер легаси-правил держал аргумент вызова в переменной модуля, а журнал
вызовов правила — в переменной модуля `Zod_ТестыПравила`
(`typedbsl/docs/typedbsl-findings.md`, F-2).

Скрипт идёт по текстам модулей общих модулей (`*ОбщийМодуль/Ext/Module.bsl` и
`CommonModules/*/Ext/Module.bsl`), отслеживает вложенность процедур и функций и
падает на `Перем` вне процедуры/функции. Локальные `Перем` внутри процедур
допустимы и не проверяются. Объектные модули (`ObjectModule.bsl`) не входят в
проверку: там переменные модуля разрешены.

.PARAMETER Roots
Каталоги с общими модулями. По умолчанию `tests/CommonModules`,
`src/CommonModules` и `build/ext/CommonModules` (сгенерированные модули
поставки); отсутствующие каталоги пропускаются.

.EXAMPLE
pwsh scripts/check-common-module-vars.ps1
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
    $Roots = @('tests/CommonModules', 'src/CommonModules', 'build/ext/CommonModules')
}

$problems = New-Object System.Collections.Generic.List[string]
$checked = 0

foreach ($root in $Roots) {
    $dir = Join-Path $repoRoot $root
    if (-not (Test-Path -LiteralPath $dir)) {
        Write-Host "  пропущен (нет каталога): $root"
        continue
    }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter 'Module.bsl')
    foreach ($file in $files) {
        $checked++
        $rel = $root + '/' + $file.FullName.Substring($dir.Length).TrimStart('\', '/') -replace '\\', '/'
        $depth = 0
        $lineNo = 0
        foreach ($line in [IO.File]::ReadAllLines($file.FullName, [Text.Encoding]::UTF8)) {
            $lineNo++
            $code = ($line -replace '//.*$', '').Trim()
            if ($code -eq '') {
                continue
            }
            if ($code -match '^(Функция|Процедура)\s') {
                $depth++
                continue
            }
            if ($code -match '^(КонецФункции|КонецПроцедуры)') {
                if ($depth -gt 0) {
                    $depth--
                }
                continue
            }
            if ($depth -eq 0 -and $code -match '^Перем\s') {
                $problems.Add("${rel}:${lineNo}: переменная модуля в общем модуле — $code")
            }
        }
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Write-Host 'Ошибка: общий модуль может содержать только определения процедур и функций' -ForegroundColor Red
    exit 1
}

Write-Host "Переменных модуля в общих модулях нет: проверено модулей — $checked ($($Roots -join ', '))"
