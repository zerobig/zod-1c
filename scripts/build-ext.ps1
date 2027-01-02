<#
.SYNOPSIS
Собирает выгрузку расширения 1С (формат Конфигуратора) из каркаса `src/` и
скомпилированных модулей TypedBSL — вход для `ibcmd infobase config import`.

.DESCRIPTION
Каркас `src/` — выгрузка расширения `zod_1c`: метаданные и пустые тексты
модулей. Источник кода — `.tbsl` (папка `typedbsl/src`), поэтому тексты
модулей в `src/` не хранятся, а подставляются на сборке.

Скрипт:
  1. копирует каркас в `-OutDir` (сам `src/` не меняется);
  2. раскладывает `*.bsl` из `-CompiledDir`: файлы, лежащие в раскладке
     выгрузки (`DataProcessors/...`), — на то же место, остальные — в
     `CommonModules/<Имя модуля>/Ext/Module.bsl`; текст пишется в UTF-8 с BOM
     (без BOM платформа читает кириллицу в модулях неверно);
  3. подставляет `-Version` в `<Version>` конфигурации расширения — платформа
     не даст обновить расширение на версию, не большую установленной;
  4. проверяет полноту: у каждого общего модуля и обработки каркаса есть
     непустой текст, и ни один скомпилированный модуль не лёг «в пустоту»;
  5. сверяет вклад метаданных пакета `typedbsl/metadata/` с каркасом: файлы
     вклада — копии объектов `src/` (один объект, один `uuid`), поэтому
     разошедшийся файл — ошибка сборки.

.PARAMETER CompiledDir
Каталог, куда `typedbsl --project <...> --out-dir` положил сгенерированный BSL.

.PARAMETER Version
Версия расширения — из тега релиза, например `0.5.0`.

.PARAMETER SourceDir
Каркас расширения (выгрузка Конфигуратора). По умолчанию `src/` в корне репо.

.PARAMETER OutDir
Куда собрать выгрузку. По умолчанию `build/ext`.

.EXAMPLE
pwsh scripts/build-ext.ps1 -CompiledDir build/out -Version 0.5.0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$CompiledDir,

    [Parameter(Mandatory = $true)]
    [string]$Version,

    [string]$SourceDir,

    [string]$OutDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# $PSScriptRoot в Windows PowerShell 5.1 пуст, если скрипт запущен относительным
# путём через -File, поэтому путь к скрипту определяем с запасным вариантом.
$here = $PSScriptRoot
if (-not $here) {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$repoRoot = Split-Path -Parent $here
if (-not $SourceDir) {
    $SourceDir = Join-Path $repoRoot 'src'
}
if (-not $OutDir) {
    $OutDir = Join-Path (Join-Path $repoRoot 'build') 'ext'
}

function Fail([string]$Message) {
    Write-Host "Ошибка: $Message" -ForegroundColor Red
    exit 1
}

if ($Version -notmatch '^[0-9A-Za-z._-]+$') {
    Fail "недопустимая версия расширения: '$Version'"
}

$srcRoot = (Resolve-Path -LiteralPath $SourceDir).Path
if (-not (Test-Path -LiteralPath (Join-Path $srcRoot 'Configuration.xml'))) {
    Fail "в каркасе нет Configuration.xml: $srcRoot"
}
if (-not (Test-Path -LiteralPath $CompiledDir)) {
    Fail "нет каталога со скомпилированными модулями: $CompiledDir"
}
$compRoot = (Resolve-Path -LiteralPath $CompiledDir).Path
$outFull = [IO.Path]::GetFullPath($OutDir)

if ($outFull.TrimEnd('\', '/') -eq $srcRoot.TrimEnd('\', '/')) {
    Fail 'OutDir совпадает с SourceDir — сборка затёрла бы каркас'
}

if (Test-Path -LiteralPath $outFull) {
    Remove-Item -LiteralPath $outFull -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $outFull | Out-Null

# 1. Каркас: метаданные + пустые тексты модулей.
Copy-Item -Path (Join-Path $srcRoot '*') -Destination $outFull -Recurse -Force
$dumpInfo = Join-Path $outFull 'ConfigDumpInfo.xml'
if (Test-Path -LiteralPath $dumpInfo) {
    Remove-Item -LiteralPath $dumpInfo -Force
}

$commonDir = Join-Path $outFull 'CommonModules'
$bom = [byte[]](0xEF, 0xBB, 0xBF)

function Write-ModuleText([string]$Target, [string]$Source) {
    $bytes = [IO.File]::ReadAllBytes($Source)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if (-not $hasBom) {
        $bytes = $bom + $bytes
    }
    $dir = Split-Path -Parent $Target
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [IO.File]::WriteAllBytes($Target, $bytes)
}

# 2. Скомпилированные модули.
$placed = New-Object System.Collections.Generic.List[string]
$compiledFiles = @(Get-ChildItem -LiteralPath $compRoot -Recurse -File -Filter '*.bsl')
if ($compiledFiles.Count -eq 0) {
    Fail "в $compRoot нет ни одного .bsl — компиляция ничего не дала?"
}
foreach ($file in $compiledFiles) {
    $rel = $file.FullName.Substring($compRoot.Length).TrimStart('\', '/') -replace '\\', '/'
    if ($rel -match '^(DataProcessors|CommonModules|Catalogs|Documents|Reports|InformationRegisters)/') {
        $target = Join-Path $outFull $rel
        if (-not (Test-Path -LiteralPath $target)) {
            Fail "в каркасе нет файла для $rel"
        }
    }
    else {
        $name = [IO.Path]::GetFileNameWithoutExtension($file.Name)
        if (-not (Test-Path -LiteralPath (Join-Path $commonDir ($name + '.xml')))) {
            Fail "модуль '$name' скомпилирован, но в каркасе нет общего модуля CommonModules/$name.xml"
        }
        $target = Join-Path $commonDir (Join-Path $name (Join-Path 'Ext' 'Module.bsl'))
    }
    Write-ModuleText -Target $target -Source $file.FullName
    $placed.Add($rel)
}

# 3. Версия расширения.
$cfgPath = Join-Path $outFull 'Configuration.xml'
$cfgText = [IO.File]::ReadAllText($cfgPath)
if ($cfgText -notmatch '<Version>[^<]*</Version>') {
    Fail 'в Configuration.xml каркаса нет элемента <Version>'
}
$cfgNew = [regex]::Replace($cfgText, '<Version>[^<]*</Version>', "<Version>$Version</Version>", 1)
[IO.File]::WriteAllText($cfgPath, $cfgNew, (New-Object System.Text.UTF8Encoding($true)))
if ([IO.File]::ReadAllText($cfgPath) -notmatch ('<Version>' + [regex]::Escape($Version) + '</Version>')) {
    Fail 'не удалось подставить версию в Configuration.xml'
}

# 4. Полнота выгрузки.
$problems = New-Object System.Collections.Generic.List[string]
foreach ($xml in @(Get-ChildItem -LiteralPath $commonDir -Filter '*.xml' -File)) {
    $name = [IO.Path]::GetFileNameWithoutExtension($xml.Name)
    $text = Join-Path $commonDir (Join-Path $name (Join-Path 'Ext' 'Module.bsl'))
    if (-not (Test-Path -LiteralPath $text)) {
        $problems.Add("нет текста модуля: CommonModules/$name/Ext/Module.bsl")
    }
    elseif ((Get-Item -LiteralPath $text).Length -eq 0) {
        $problems.Add("пустой текст модуля: CommonModules/$name")
    }
}
$dpDir = Join-Path $outFull 'DataProcessors'
if (Test-Path -LiteralPath $dpDir) {
    foreach ($xml in @(Get-ChildItem -LiteralPath $dpDir -Filter '*.xml' -File)) {
        $name = [IO.Path]::GetFileNameWithoutExtension($xml.Name)
        $text = Join-Path $dpDir (Join-Path $name (Join-Path 'Ext' 'ObjectModule.bsl'))
        if (-not (Test-Path -LiteralPath $text)) {
            $problems.Add("нет текста модуля объекта: DataProcessors/$name/Ext/ObjectModule.bsl")
        }
        elseif ((Get-Item -LiteralPath $text).Length -eq 0) {
            $problems.Add("пустой текст модуля объекта: DataProcessors/$name")
        }
    }
}
# 5. Вклад метаданных пакета (provides.metadata) — копия объектов каркаса.
$contribCount = 0
$contribDir = Join-Path (Join-Path $repoRoot 'typedbsl') 'metadata'
if (Test-Path -LiteralPath $contribDir) {
    foreach ($file in @(Get-ChildItem -LiteralPath $contribDir -Recurse -File -Filter '*.xml')) {
        $contribCount++
        $rel = $file.FullName.Substring($contribDir.Length).TrimStart('\') -replace '\\', '/'
        $mirror = $srcRoot
        foreach ($part in $rel.Split('/')) {
            $mirror = Join-Path $mirror $part
        }
        if (-not (Test-Path -LiteralPath $mirror)) {
            $problems.Add("вклад метаданных: в каркасе нет объекта для $rel")
            continue
        }
        $inPackage = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        $inScaffold = (Get-FileHash -LiteralPath $mirror -Algorithm SHA256).Hash
        if ($inPackage -ne $inScaffold) {
            $problems.Add("вклад метаданных разошёлся с каркасом: $rel")
        }
    }
}
if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Fail 'выгрузка расширения неполная'
}

Write-Host "Выгрузка расширения собрана: $outFull"
Write-Host "  версия: $Version"
Write-Host "  разложено модулей: $($placed.Count)"
Write-Host "  вклад метаданных пакета: объектов $contribCount"
$placed | ForEach-Object { Write-Host "    $_" }
