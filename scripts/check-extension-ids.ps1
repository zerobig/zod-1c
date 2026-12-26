<#
.SYNOPSIS
Проверяет уникальность внутренних идентификаторов выгрузок расширений 1С.

.DESCRIPTION
Выгрузки `src/` (расширение zod_1c) и `tests/` (расширение zod_1c_tests) собраны
без Конфигуратора, поэтому идентификаторы метаданных в них расставляются вручную.
Платформа считает внутренние идентификаторы объектов общими для всех расширений
информационной базы: если два расширения объявляют объект с одним и тем же
идентификатором (например, заимствованный `Язык.Русский` с одинаковым `uuid`),
`ibcmd infobase config import --extension=…` падает с ошибкой «Конфликт внутренних
идентификаторов у объекта …».

Скрипт собирает из XML-выгрузок значения атрибута `uuid` и элементов
`xr:ObjectId` и падает, если одно значение встречается дважды — внутри одной
выгрузки или в разных выгрузках.

`ExtendedConfigurationObject` заимствованного объекта (ссылка на объект
расширяемой конфигурации) тоже должен быть свой у каждого расширения: если он
совпадает, расширения делят один и тот же объект и `ibcmd infobase config
import --extension=…` падает с тем же «Конфликт внутренних идентификаторов»
(проверено на заимствованном `Язык.Русский`, см. tests/README.md). Поэтому
элементы `ExtendedConfigurationObject` проверяются на уникальность так же, как
`uuid`.

.PARAMETER Roots
Каталоги выгрузок, по умолчанию `src` и `tests` в корне репозитория.

.EXAMPLE
pwsh scripts/check-extension-ids.ps1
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
    $Roots = @('src', 'tests')
}

$uuidPattern = 'uuid="([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})"'
$objectIdPattern = '<xr:ObjectId>([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})</xr:ObjectId>'
$adoptedPattern = '<ExtendedConfigurationObject>([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})</ExtendedConfigurationObject>'

$owners = @{}
$problems = New-Object System.Collections.Generic.List[string]

foreach ($root in $Roots) {
    $dir = if ([IO.Path]::IsPathRooted($root)) { $root } else { Join-Path $repoRoot $root }
    if (-not (Test-Path -LiteralPath $dir)) {
        $problems.Add("нет каталога выгрузки: $root")
        continue
    }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -File -Filter '*.xml')
    foreach ($file in $files) {
        $text = [IO.File]::ReadAllText($file.FullName)
        $rel = $root + '/' + $file.FullName.Substring($dir.Length).TrimStart('\', '/') -replace '\\', '/'
        foreach ($pattern in @(@{ Kind = 'uuid'; Rx = $uuidPattern }, @{ Kind = 'ObjectId'; Rx = $objectIdPattern }, @{ Kind = 'ExtendedConfigurationObject'; Rx = $adoptedPattern })) {
            foreach ($match in [regex]::Matches($text, $pattern.Rx)) {
                $id = $match.Groups[1].Value.ToLowerInvariant()
                if ($owners.ContainsKey($id)) {
                    $problems.Add("идентификатор $id ($($pattern.Kind)) встречается дважды: $($owners[$id]) и $rel")
                }
                else {
                    $owners[$id] = "$rel ($($pattern.Kind))"
                }
            }
        }
    }
}

if ($problems.Count -gt 0) {
    $problems | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    Write-Host 'Ошибка: внутренние идентификаторы расширений должны быть уникальны' -ForegroundColor Red
    exit 1
}

Write-Host "Идентификаторы уникальны: $($owners.Count) шт. в выгрузках $($Roots -join ', ')"
