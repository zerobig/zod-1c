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

Тем же правилом проверяются исходники `.tbsl` (`typedbsl/src`, `typedbsl/tests`)
— до сборки выгрузки. Так поймана регрессия набора тестов
`ТестыПоУмолчаниюПоймать`: `Перем ОбщийМассивФункции` в `.tbsl`-модуле с
`--module-type=server-common` попадал в `Module.bsl` только после
`build-ext.ps1`, а платформа такой модуль не компилирует. Файлы с
`--module-type=object-module` (`Zod_Схема.tbsl`) пропускаются: в объектном
модуле состояние в переменной модуля разрешено.

.PARAMETER Roots
Каталоги с общими модулями. По умолчанию `tests/CommonModules`,
`src/CommonModules` и `build/ext/CommonModules` (сгенерированные модули
поставки); отсутствующие каталоги пропускаются.

.PARAMETER TbslRoots
Каталоги с исходниками `.tbsl`. По умолчанию `typedbsl/src` и `typedbsl/tests`;
отсутствующие каталоги пропускаются.

.EXAMPLE
pwsh scripts/check-common-module-vars.ps1
#>
[CmdletBinding()]
param(
    [string[]]$Roots,
    [string[]]$TbslRoots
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
if (-not $TbslRoots -or $TbslRoots.Count -eq 0) {
    $TbslRoots = @('typedbsl/src', 'typedbsl/tests')
}

$problems = New-Object System.Collections.Generic.List[string]
$checked = 0

# Ищет `Перем` вне процедуры/функции в тексте модуля: вложенность считается по
# строкам `Функция`/`Процедура` и `КонецФункции`/`КонецПроцедуры` — для BSL и
# .tbsl этого достаточно.
function Test-ModuleVars {
    param(
        [string]$Path,
        [string]$Rel
    )
    $depth = 0
    $lineNo = 0
    foreach ($line in [IO.File]::ReadAllLines($Path, [Text.Encoding]::UTF8)) {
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
            $problems.Add("${Rel}:${lineNo}: переменная модуля в общем модуле — $code")
        }
    }
}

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
        Test-ModuleVars -Path $file.FullName -Rel $rel
    }
}

# Исходники TypedBSL проверяются до сборки выгрузки, чтобы `Перем` в общем модуле
# был виден сразу, а не на загрузке расширения. Объектные модули (заголовок
# `--module-type=object-module`) пропускаются: там переменные модуля разрешены.
foreach ($root in $TbslRoots) {
    $dir = Join-Path $repoRoot $root
    if (-not (Test-Path -LiteralPath $dir)) {
        Write-Host "  пропущен (нет каталога): $root"
        continue
    }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter '*.tbsl')
    foreach ($file in $files) {
        $header = ([IO.File]::ReadAllLines($file.FullName, [Text.Encoding]::UTF8) | Select-Object -First 5) -join "`n"
        if ($header -match '--module-type=object-module') {
            continue
        }
        $checked++
        $rel = $root + '/' + $file.FullName.Substring($dir.Length).TrimStart('\', '/') -replace '\\', '/'
        Test-ModuleVars -Path $file.FullName -Rel $rel
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Write-Host 'Ошибка: общий модуль может содержать только определения процедур и функций' -ForegroundColor Red
    exit 1
}

Write-Host "Переменных модуля в общих модулях нет: проверено модулей — $checked (bsl: $($Roots -join ', '); tbsl: $($TbslRoots -join ', '))"
