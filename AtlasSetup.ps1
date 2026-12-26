# SPDX-License-Identifier: Apache-2.0
# Prospect Atlas 1.0.0 | Windows PowerShell 5.1
[CmdletBinding()]
param(
    [ValidateSet('Install','Rollback')] [string]$Action = 'Install',
    [string]$GamePath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$de = (Get-UICulture).TwoLetterISOLanguageName -eq 'de'
$zipName = 'UE4SS_v4.0.0.zip'
$url = "https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/$zipName"
$zipHash = '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45'
$proxyHash = '21FAFB3E49958E2B16721D57D5C1AF3EFCAAAE6D91A430BB6124A67E80F5FB42'
$loaderHash = '3843D81A8280096B0DE3C750EEBF15507E374C250DC551CBF07E7BE7ACC1E2BA'
$exe = 'Icarus-Win64-Shipping.exe'
$atlas = 'ue4ss\Mods\ProspectAtlas'
$list = 'ue4ss\Mods\mods.txt'
$utf8 = [Text.UTF8Encoding]::new($false)
$filesChecked = 0
$stamp = (Get-Date -Format 'yyyyMMdd-HHmmssfff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)

function T([string]$en,[string]$german) { if ($de) { $german } else { $en } }
function Confirm-Step([string]$en,[string]$german) {
    $reply = Read-Host ((T $en $german) + (T ' [y/N]' ' [j/N]'))
    if ($reply -notmatch '^(y|yes|j|ja)$') { throw (T 'Cancelled.' 'Abgebrochen.') }
}
function Assert-Closed {
    if (Get-Process -Name 'Icarus*' -ErrorAction SilentlyContinue) {
        throw (T 'Close ICARUS and wait for Steam to finish syncing first.' 'Zuerst ICARUS schließen und die Steam-Synchronisierung abwarten.')
    }
}
function Assert-Plain([string]$path) {
    if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
        throw ((T 'Linked file or folder' 'Verknüpfte Datei oder Ordner') + "  $path")
    }
}
function Assert-Path([string]$path) {
    while ($path) {
        if (Test-Path -LiteralPath $path) { Assert-Plain $path }
        $path = [IO.Path]::GetDirectoryName($path)
    }
}
function New-Folder([string]$path) { [void][IO.Directory]::CreateDirectory($path) }
function Get-Digest([string]$path) {
    Assert-Plain $path
    $hasher = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($path)
    try { [BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-','') }
    finally { $stream.Dispose(); $hasher.Dispose() }
}
function Copy-Checked([string]$from,[string]$to) {
    Assert-Plain $from
    if ([IO.Directory]::Exists($from)) {
        New-Folder $to
        foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($from)) {
            Copy-Checked $child ([IO.Path]::Combine($to,[IO.Path]::GetFileName($child)))
        }
    } else {
        [IO.File]::Copy($from,$to,$false)
        $script:filesChecked++
        if (($script:filesChecked % 500) -eq 0) { Write-Host ('  ' + $script:filesChecked + (T ' files' ' Dateien')) }
        if ((Get-Digest $from) -ne (Get-Digest $to)) {
            throw ((T 'Copy failed verification' 'Kopie stimmt nicht überein') + "  $to")
        }
    }
}

function Get-SteamRoots {
    foreach ($key in @('HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam')) {
        $reg = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if (!$reg) { continue }
        foreach ($name in @('SteamPath','InstallPath')) {
            $property = $reg.PSObject.Properties[$name]
            if (!$property) { continue }
            $p = $property.Value
            if ($p -and [IO.Directory]::Exists($p)) { [IO.Path]::GetFullPath($p).TrimEnd('\') }
        }
    }
    foreach ($p in @([Environment]::GetFolderPath('ProgramFilesX86'),[Environment]::GetFolderPath('ProgramFiles'))) {
        if ([IO.Directory]::Exists("$p\Steam")) { "$p\Steam" }
    }
}
function Get-Libraries([string]$steam) {
    $steam
    $vdf = "$steam\steamapps\libraryfolders.vdf"
    if ([IO.File]::Exists($vdf)) {
        foreach ($line in [IO.File]::ReadLines($vdf)) {
            if ($line -match '^\s*"(?:path|[0-9]+)"\s+"([A-Za-z]:[\\/][^"]*)"') {
                $matches[1].Replace('\\','\')
            }
        }
    }
}
function Get-GameBin([string]$path) {
    if (!$path) { return }
    $path = [IO.Path]::GetFullPath($path.Trim().Trim('"')).TrimEnd('\')
    if ([IO.File]::Exists($path)) { $path = [IO.Path]::GetDirectoryName($path) }
    foreach ($candidate in @("$path\Icarus\Binaries\Win64","$path\Binaries\Win64",$path)) {
        if ([IO.File]::Exists("$candidate\$exe")) { return $candidate }
    }
}
function Select-Game {
    if ($GamePath) { $found = Get-GameBin $GamePath }
    else {
        $found = @(foreach ($root in $steamRoots) {
            foreach ($lib in (Get-Libraries $root)) { Get-GameBin "$lib\steamapps\common\Icarus" }
        }) | Sort-Object -Unique
        if (@($found).Count -ne 1) {
            $found | ForEach-Object { Write-Host "  $_" }
            $found = Get-GameBin (Read-Host (T 'Paste the ICARUS folder from Steam → Manage → Browse local files' 'ICARUS-Ordner aus Steam → Verwalten → Lokale Dateien durchsuchen einfügen'))
        }
    }
    if (!$found) { throw (T "Cannot find $exe." "$exe wurde nicht gefunden.") }
    Assert-Path "$found\$exe"
    $found
}
function Save-Backup {
    $script:filesChecked = 0
    Write-Host (T 'Backing up saves and verifying SHA-256…' 'Sichere Spielstände und prüfe SHA-256…')
    Write-Host "  $saveBackup"
    Assert-Path $saveBackup
    New-Folder $saveBackup
    if ([IO.Directory]::Exists($saved)) {
        Assert-Path $saved
        Copy-Checked $saved "$saveBackup\Saved"
    } else { Write-Host (T 'No local Saved folder found.' 'Kein lokaler Saved-Ordner vorhanden.') }
    # Keep a snapshot of user changes in addition to the program rollback.
    # Do not duplicate multi-gigabyte relief tiles or the installed icons.
    if ([IO.Directory]::Exists("$bin\$atlas")) {
        Assert-Path "$bin\$atlas"
        foreach ($file in [IO.Directory]::EnumerateFiles("$bin\$atlas")) {
            $name = [IO.Path]::GetFileName($file)
            if ($name -match '\.(?:tsv|txt|route)(?:\.bak|\.new)?$') {
                New-Folder "$saveBackup\Atlas"
                Copy-Checked $file "$saveBackup\Atlas\$name"
            }
        }
    }
    $n = 0
    foreach ($steam in $steamRoots) {
        $n++
        $users = "$steam\userdata"
        if (![IO.Directory]::Exists($users)) { continue }
        foreach ($userDir in [IO.Directory]::EnumerateDirectories($users)) {
            $id = [IO.Path]::GetFileName($userDir)
            $app = "$userDir\1149460"
            if ($id -match '^[0-9]+$' -and [IO.Directory]::Exists($app)) {
                Assert-Path $app
                Copy-Checked $app "$saveBackup\Steam$n\$id\1149460"
            }
        }
    }
    Assert-Closed
}
function Get-Accounts {
    $playerData = "$saved\PlayerData"
    if (![IO.Directory]::Exists($playerData)) { return }
    foreach ($d in [IO.Directory]::EnumerateDirectories($playerData)) {
        $id = [IO.Path]::GetFileName($d)
        if ($id -match '^[0-9]+$') { $id }
    }
}

function Assert-Loader {
    if (![IO.File]::Exists("$bin\dwmapi.dll") -or ![IO.File]::Exists("$bin\ue4ss\UE4SS.dll") -or
        (Get-Digest "$bin\dwmapi.dll") -ne $proxyHash -or (Get-Digest "$bin\ue4ss\UE4SS.dll") -ne $loaderHash) {
        throw (T 'Existing loader differs from standard UE4SS 4.0.0. Check it manually.' 'Vorhandener Loader weicht von UE4SS 4.0.0 ab. Bitte manuell prüfen.')
    }
}
function Get-Mode {
    Assert-Path "$bin\$atlas"
    Assert-Path "$bin\$list"
    foreach ($file in @('UE4SS.dll','xinput1_3.dll','dinput8.dll','winmm.dll','version.dll','dxgi.dll')) {
        if (Test-Path -LiteralPath "$bin\$file") {
            throw (T "Possible additional loader ($file). Check manually." "Möglicher weiterer Loader ($file). Bitte manuell prüfen.")
        }
    }
    if (!(Test-Path -LiteralPath "$bin\ue4ss") -and !(Test-Path -LiteralPath "$bin\dwmapi.dll")) { return 'Fresh' }
    Assert-Loader
    $ini = "$bin\ue4ss\UE4SS-settings.ini"
    Assert-Plain $ini
    if (![IO.File]::Exists("$bin\$list") -or [IO.File]::ReadAllText($ini) -match '(?im)^\s*(ModsFolderPath|ControllingModsTxt)[ \t]*=[ \t]*[^ \t\r\n;]') {
        throw (T 'Nonstandard UE4SS configuration. Check your mod paths.' 'Abweichende UE4SS-Konfiguration. Bitte Modpfade prüfen.')
    }
    if (!(Test-Path -LiteralPath "$bin\$atlas")) { return 'Add' }
    if (![IO.File]::Exists("$bin\$atlas\Scripts\main.lua")) {
        throw (T 'Unrecognized ProspectAtlas folder. Check manually.' 'Unbekannter ProspectAtlas-Ordner. Bitte manuell prüfen.')
    }
    'Update'
}
function Set-ModList([string]$from,[string]$to,[bool]$fresh) {
    # Preserve all unrelated bytes, even ANSI comments and the UTF-8 BOM.
    $encoding = [Text.Encoding]::GetEncoding(28591)
    $raw = $encoding.GetString([IO.File]::ReadAllBytes($from))
    if ($raw.Contains([char]0)) { throw (T 'Unsupported mods.txt encoding.' 'Nicht unterstützte Kodierung von mods.txt.') }
    $bom = ''
    if ($raw.StartsWith($encoding.GetString([byte[]](239,187,191)))) {
        $bom = $raw.Substring(0,3)
        $raw = $raw.Substring(3)
    }
    $nl = if ($raw.Contains("`r`n")) { "`r`n" } else { "`n" }
    if ($fresh) { $raw = $raw -replace '(?m)^([a-zA-Z0-9_]+[ \t]*:[ \t]*)1(?=[ \t]*\r?$)','${1}0' }
    $raw = $raw -replace '(?im)^[ \t]*ProspectAtlas[ \t]*:[^\r\n]*(?:\r?\n|$)',''
    $key = [regex]::Match($raw,'(?im)^[ \t]*(?:;[ \t]*Built-in keybinds|Keybinds[ \t]*:)')
    if ($key.Success) { $raw = $raw.Insert($key.Index,"ProspectAtlas : 1$nl") }
    else {
        if ($raw -and !$raw.EndsWith("`n")) { $raw += $nl }
        $raw += "ProspectAtlas : 1$nl"
    }
    if ($fresh -and ($raw -replace '(?m)^ProspectAtlas : 1\r?$','') -match '(?m):\s*1\s*$') { throw 'mods.txt' }
    [IO.File]::WriteAllBytes($to,$encoding.GetBytes($bom+$raw))
}

function Assert-Package {
    $source = "$PSScriptRoot\ProspectAtlas"
    $scripts = @('atlas','atlasbearing','atlasextra','atlasicons','atlasimport','atlasinflate','atlaslang',
        'atlasmachines','atlasmissions','atlasprospect','atlasroute','atlassymbols','atlastiles','atlasui',
        'atlasveins','buildings','compass','compass_labels','fonts','identity','infrastructure','journal',
        'main','mapdata','overlay','settings','tracker','window')
    foreach ($module in $scripts) {
        if (![IO.File]::Exists("$source\Scripts\$module.lua")) {
            throw (T "Missing $module.lua. Extract the entire ZIP." "$module.lua fehlt. Das ZIP vollständig entpacken.")
        }
    }
    if (@([IO.Directory]::EnumerateFileSystemEntries("$source\Scripts")).Count -ne $scripts.Count) {
        throw (T 'Unexpected scripts. Extract this release to an empty folder.' 'Unerwartete Skripte. Das Paket in einen leeren Ordner entpacken.')
    }
    if (![IO.File]::Exists("$source\Scripts\atlasimport.lua") -or ![IO.File]::Exists("$source\Scripts\atlasprospect.lua")) {
        throw (T 'Missing save importer. Extract the full Windows package.' 'Der Import fehlt. Bitte das vollständige Windows-Paket entpacken.')
    }
    foreach ($path in @('LICENSE','NOTICE','ProspectAtlas\Scripts\main.lua','ProspectAtlas\Scripts\atlaslang.lua',
                         'ProspectAtlas\Scripts\atlasinflate.lua','ProspectAtlas\symbols\symbols.tsv',
                         'ProspectAtlas\symbols\LICENSE','ProspectAtlas\symbols\NOTICE')) {
        if (![IO.File]::Exists("$PSScriptRoot\$path")) {
            throw (T "Missing $path. Extract the full Windows package." "$path fehlt. Bitte das vollständige Windows-Paket entpacken.")
        }
    }
    $codes = @{}
    foreach ($row in [IO.File]::ReadLines("$source\symbols\symbols.tsv")) {
        $id = $row.Split([char]9)[0]
        if ($id -notmatch '^[0-9a-f]{4,5}$' -or $codes.ContainsKey($id) -or ![IO.File]::Exists("$source\symbols\$id.png")) {
            throw (T 'Missing or invalid symbol. Extract the Windows ZIP again.' 'Symbol fehlt oder ist ungültig. Bitte das Windows-ZIP erneut entpacken.')
        }
        $codes[$id] = $true
    }
    if ($codes.Count -ne 4004) { throw (T 'Incomplete symbol set.' 'Unvollständiger Symbolsatz.') }
}
function Get-Archive {
    $zip = "$PSScriptRoot\$zipName"
    if (![IO.File]::Exists($zip)) {
        Write-Host "  $url"
        Confirm-Step "Download UE4SS 4.0.0 from GitHub (8.35 MiB)? For offline use put $zipName next to Install.cmd." "UE4SS 4.0.0 von GitHub herunterladen (8,35 MiB)? Für die Offline-Installation $zipName neben Install.cmd ablegen."
        $download = "$env:LOCALAPPDATA\ProspectAtlas\Downloads\$stamp"
        Assert-Path $download
        New-Folder $download
        $zip = "$download\$zipName"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip
    }
    if ((Get-Digest $zip) -ne $zipHash) {
        throw (T "SHA-256 mismatch. Use the standard $zipName from $url" "SHA-256 stimmt nicht überein. Bitte die Standarddatei $zipName von $url verwenden.")
    }
    $zip
}
function Prepare-Install {
    $script:filesChecked = 0
    Write-Host (T 'Preparing and checking files…' 'Bereite Dateien vor und prüfe sie…')
    $target = "$staging\$atlas"
    if ($mode -eq 'Fresh') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($archive,$staging)
        if ((Get-Digest "$staging\dwmapi.dll") -ne $proxyHash -or (Get-Digest "$staging\ue4ss\UE4SS.dll") -ne $loaderHash) { throw 'UE4SS SHA-256' }
        $ini = "$staging\ue4ss\UE4SS-settings.ini"
        if ([IO.File]::ReadAllText($ini) -match '(?im)^(?:EnableHotReloadSystem|EnableAutoReloadingLuaMods)\s*=\s*1') { throw 'UE4SS hot reload' }
        Set-ModList "$staging\$list" "$staging\$list" $true
    }
    New-Folder $target
    if ($mode -ne 'Fresh') { Set-ModList "$bin\$list" "$staging\$list" $false }
    foreach ($sub in @('Scripts','symbols')) { Copy-Checked "$PSScriptRoot\ProspectAtlas\$sub" "$target\$sub" }
    foreach ($file in @('LICENSE','NOTICE')) { Copy-Checked "$PSScriptRoot\$file" "$target\$file" }
    [string[]]$ids = @(Get-Accounts | Sort-Object -Unique)
    [IO.File]::WriteAllLines("$target\accounts.txt",$ids,[Text.Encoding]::ASCII)
    if ($newLanguage) { [IO.File]::WriteAllText("$target\language.txt",(T 'en' 'de'),[Text.Encoding]::ASCII) }
    if (!$ids.Count) { Write-Warning (T 'No local account yet. If auto-import is unavailable in your first local world, run setup again after saving.' 'Noch kein lokales Konto. Falls der Auto-Import in der ersten lokalen Welt fehlt, nach dem Speichern das Setup erneut ausführen.') }
    Write-Host ((T 'Local accounts found' 'Gefundene lokale Konten') + "  $($ids.Count)")
}
function Get-Units {
    # Never use paths supplied by a rollback record.
    if ($mode -eq 'Fresh') { 'ue4ss'; 'dwmapi.dll'; return }
    if ($mode -eq 'Add') { $atlas }
    elseif ($mode -eq 'Update') {
        foreach ($name in @('Scripts','symbols','LICENSE','NOTICE','accounts.txt')) { "$atlas\$name" }
        if ($newLanguage) { "$atlas\language.txt" }
    } else { throw 'Unknown setup mode' }
    $list
}
function Move-Unit([string]$from,[string]$to) {
    New-Folder ([IO.Path]::GetDirectoryName($to))
    if ([IO.Directory]::Exists($from)) { [IO.Directory]::Move($from,$to) }
    else { [IO.File]::Move($from,$to) }
}
function Switch-Units([string]$source,[string]$store,[string]$record,[string]$finalRecord) {
    $moves = [Collections.Stack]::new()
    Assert-Closed
    try {
        foreach ($unit in $units) {
            $live = "$bin\$unit"
            if (Test-Path -LiteralPath $live) {
                Move-Unit $live "$store\$unit"
                $moves.Push(@("$store\$unit",$live))
            }
            if (Test-Path -LiteralPath "$source\$unit") {
                Move-Unit "$source\$unit" $live
                $moves.Push(@($live,"$source\$unit"))
            }
        }
        [IO.File]::Move($record,$finalRecord)
    } catch {
        $failure = $_
        while ($moves.Count) {
            $pair = $moves.Pop()
            try { Move-Unit $pair[0] $pair[1] }
            catch { Write-Warning (T "Could not undo a change. Check $job before playing." "Eine Änderung ließ sich nicht zurücknehmen. Vor dem Spielen $job prüfen.") }
        }
        throw $failure
    }
}
function Start-Install {
    Assert-Package
    $mode = Get-Mode
    if ($mode -ne 'Fresh') { $oldList = Get-Digest "$bin\$list" }
    $newLanguage = ![IO.File]::Exists("$bin\$atlas\language.txt")
    $units = @(Get-Units)
    $job = "$history\$stamp"
    $staging = "$job\New"
    if ($mode -eq 'Fresh') {
        Write-Host (T 'Install UE4SS 4.0.0 with only Prospect Atlas enabled.' 'UE4SS 4.0.0 installieren und nur Prospect Atlas aktivieren.')
    } else {
        Write-Host (T 'Use existing UE4SS 4.0.0. Keep other mods, tiles, settings and journals.' 'Vorhandenes UE4SS 4.0.0 verwenden. Andere Mods, Kacheln, Einstellungen und Journale bleiben erhalten.')
    }
    Write-Host (T 'Only local numeric account IDs go into accounts.txt for save import.' 'Für den Spielstandimport kommen nur lokale numerische Konto-IDs in accounts.txt.')
    Confirm-Step 'Back up saves and install Prospect Atlas here?' 'Spielstände sichern und Prospect Atlas hier installieren?'
    if ($mode -eq 'Fresh') { $archive = Get-Archive }
    Save-Backup
    Assert-Path $job
    New-Folder $job
    Prepare-Install
    if ($mode -ne (Get-Mode) -or ($mode -ne 'Fresh' -and $oldList -ne (Get-Digest "$bin\$list"))) { throw (T 'Installation changed. Try again.' 'Installation hat sich geändert. Bitte erneut versuchen.') }
    $before = @()
    foreach ($unit in $units) {
        Assert-Path "$bin\$unit"
        if (Test-Path -LiteralPath "$bin\$unit") { $before += $unit }
        if (!(Test-Path -LiteralPath "$staging\$unit")) { throw "Missing $unit" }
    }
    $manifest = @{
        Mode = $mode
        NewLanguage = $newLanguage
        Before = $before
        ModsHash = (Get-Digest "$staging\$list")
    }
    [IO.File]::WriteAllText("$job\Pending.json",($manifest | ConvertTo-Json),$utf8)
    Write-Host ((T 'Installation history' 'Installationssicherung') + "  $job")
    Switch-Units $staging "$job\Before" "$job\Pending.json" "$job\Installed.json"
    Write-Host (T 'Installed. Start ICARUS from Steam and press M in a world. Use Rollback.cmd to undo.' 'Installiert. ICARUS über Steam starten und in einer Welt M drücken. Rollback.cmd macht die Installation rückgängig.') -ForegroundColor Green
}
function Start-Rollback {
    $job = $null
    if ([IO.Directory]::Exists($history)) {
        $job = [IO.Directory]::EnumerateDirectories($history) |
            Where-Object { [IO.Path]::GetFileName($_) -match '^\d{8}-\d{9}-[a-f0-9]{8}$' -and [IO.File]::Exists("$_\Installed.json") } |
            Sort-Object -Descending | Select-Object -First 1
    }
    if (!$job) { throw (T 'No active installation by this setup was found.' 'Keine aktive Installation dieses Setups gefunden.') }
    Assert-Path "$job\Installed.json"
    $state = [IO.File]::ReadAllText("$job\Installed.json") | ConvertFrom-Json
    $mode = $state.Mode
    $newLanguage = $state.NewLanguage
    $units = @(Get-Units)
    Assert-Loader
    Assert-Path "$bin\$list"
    if ((Get-Digest "$bin\$list") -ne $state.ModsHash) {
        throw (T "mods.txt has changed. Check the backup manually to protect other mods. $job" "mods.txt wurde geändert. Zum Schutz anderer Mods die Sicherung manuell prüfen. $job")
    }
    if ($mode -eq 'Fresh') {
        $bundled = @('BPML_GenericFunctions','BPModLoaderMod','CheatManagerEnablerMod','ConsoleCommandsMod','ConsoleEnablerMod',
                     'Keybinds','LineTraceMod','SplitScreenMod','shared','ProspectAtlas','mods.txt')
        foreach ($p in [IO.Directory]::EnumerateFileSystemEntries("$bin\ue4ss\Mods")) {
            if ([IO.Path]::GetFileName($p) -notin $bundled) {
                throw (T 'Additional mods found. Keep UE4SS and remove Atlas manually.' 'Weitere Mods gefunden. UE4SS behalten und Atlas manuell entfernen.')
            }
        }
        [array]::Reverse($units)
    }
    foreach ($unit in $units) {
        Assert-Path "$bin\$unit"
        Assert-Path "$job\Before\$unit"
        if (!(Test-Path -LiteralPath "$bin\$unit") -or ((Test-Path -LiteralPath "$job\Before\$unit") -ne ($unit -in $state.Before))) {
            throw (T "Missing or unexpected files. Check $job" "Fehlende oder unerwartete Dateien. Bitte $job prüfen.")
        }
    }
    Write-Host "  $job"
    Write-Host (T 'The current files will be archived in After. Save progress stays untouched.' 'Die aktuellen Dateien werden in After archiviert. Der Spielfortschritt bleibt erhalten.')
    Confirm-Step 'Back up saves and undo this installation?' 'Spielstände sichern und diese Installation rückgängig machen?'
    Save-Backup
    Assert-Path "$job\After"
    Switch-Units "$job\Before" "$job\After" "$job\Installed.json" "$job\RolledBack.json"
    Write-Host (T 'Previous installation restored.' 'Vorherige Installation wiederhergestellt.') -ForegroundColor Green
}

try {
    Write-Host "Prospect Atlas 1.0.0   /   $Action" -ForegroundColor Cyan
    Assert-Closed
    $steamRoots = @(Get-SteamRoots | Sort-Object -Unique)
    $bin = Select-Game
    $saved = "$env:LOCALAPPDATA\Icarus\Saved"
    $saveBackup = "$env:LOCALAPPDATA\ProspectAtlas\Backups\$stamp"
    $history = "$bin\ProspectAtlas-Backups"
    Assert-Path $history
    Write-Host "  $bin"
    if ($Action -eq 'Install') { Start-Install } else { Start-Rollback }
} catch {
    Write-Host ((T 'Stopped' 'Abgebrochen') + "  $($_.Exception.Message)") -ForegroundColor Red
    exit 1
}
