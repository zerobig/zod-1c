<#
.SYNOPSIS
Вырезает из `CHANGELOG.md` секцию нужной версии — тело release notes.

.DESCRIPTION
Формат `CHANGELOG.md` — Keep a Changelog: секция начинается заголовком
`## [<версия>] - <дата>` и идёт до следующего заголовка второго уровня.
Заголовок в тело не попадает (GitHub показывает имя релиза отдельно).
Если секции нет — ошибка: релиз без release notes не публикуется.

.PARAMETER Version
Версия без префикса `v`, например `0.5.0`.

.PARAMETER OutFile
Куда записать тело release notes (UTF-8 без BOM).

.PARAMETER Changelog
Путь к CHANGELOG.md. По умолчанию — в корне репозитория.

.EXAMPLE
pwsh scripts/changelog-section.ps1 -Version 0.5.0 -OutFile build/release-notes.md
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Version,

    [Parameter(Mandatory = $true)]
    [string]$OutFile,

    [string]$Changelog
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# $PSScriptRoot в Windows PowerShell 5.1 пуст при запуске относительным путём
# через -File — путь к скрипту определяем с запасным вариантом.
$here = $PSScriptRoot
if (-not $here) {
    $here = Split-Path -Parent $MyInvocation.MyCommand.Path
}
if (-not $Changelog) {
    $Changelog = Join-Path (Split-Path -Parent $here) 'CHANGELOG.md'
}

if ($Version -notmatch '^[0-9A-Za-z._-]+$') {
    Write-Host "Ошибка: недопустимая версия '$Version'" -ForegroundColor Red
    exit 1
}
$changelogPath = (Resolve-Path -LiteralPath $Changelog).Path
$headingRx = '^##\s+\[' + [regex]::Escape($Version) + '\]'

$body = New-Object System.Collections.Generic.List[string]
$started = $false
foreach ($line in [IO.File]::ReadAllLines($changelogPath)) {
    if (-not $started) {
        if ($line -match $headingRx) {
            $started = $true
        }
        continue
    }
    if ($line -match '^##\s') {
        break
    }
    $body.Add($line)
}

if (-not $started) {
    Write-Host "Ошибка: в $changelogPath нет секции '$Version' (заголовок '## [$Version]')" -ForegroundColor Red
    exit 1
}

$text = ($body -join "`n").Trim()
if ([string]::IsNullOrWhiteSpace($text)) {
    Write-Host "Ошибка: секция '$Version' в $changelogPath пустая" -ForegroundColor Red
    exit 1
}

$outFull = [IO.Path]::GetFullPath($OutFile)
$outDir = Split-Path -Parent $outFull
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}
[IO.File]::WriteAllText($outFull, $text + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Release notes для ${Version}: $outFull ($($text.Length) символов)"
