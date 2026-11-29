param(
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$DryRun,
    [string]$GamePath
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Mods = @(
    @{ Id = 'DiFFoZ/LethalPerformance';    Why = 'кэширует поиск объектов, меньше мусора в памяти и фризов' },
    @{ Id = 'fumiko/CullFactory';          Why = 'не рисует комнаты интерьера, которые не видно' },
    @{ Id = 'Zaggy1024/PathfindingLagFix'; Why = 'выносит поиск пути монстров в отдельные потоки' },
    @{ Id = 'mattymatty/AsyncLoggers';     Why = 'пишет логи в отдельном потоке (убирает микрофризы)' },
    @{ Id = 'Scoops/LethalSponge';         Why = 'меньше статтеров и утечек памяти при рендеринге' },
    @{ Id = 'mrov/LightsOut';              Why = 'выключает свет от предметов на корабле (больше FPS)' }
)

$Obsolete = @('AdiBTW-Loadstone')

$AppId    = '1966720'
$ExeName  = 'Lethal Company.exe'
$Api      = 'https://thunderstore.io/api/experimental/package'
$UA       = 'LC-Optimize-Installer'
$Marker   = 'lc-optimize-installed.txt'
$SkipRootFiles = @('manifest.json', 'icon.png', 'readme.md', 'changelog.md', 'license', 'license.md', 'license.txt')

function Say($text, $color = 'Gray') { Write-Host $text -ForegroundColor $color }

function Find-GamePath {
    $steamRoots = @()
    foreach ($key in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        $p = Get-ItemProperty $key -ErrorAction SilentlyContinue
        if ($p.SteamPath)   { $steamRoots += $p.SteamPath }
        if ($p.InstallPath) { $steamRoots += $p.InstallPath }
    }
    $steamRoots += "${env:ProgramFiles(x86)}\Steam"

    $libraries = @()
    foreach ($root in ($steamRoots | Select-Object -Unique)) {
        $root = $root -replace '/', '\'
        if (-not (Test-Path $root)) { continue }
        $libraries += $root
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libraries += ($m.Groups[1].Value -replace '\\\\', '\')
            }
        }
    }

    foreach ($lib in ($libraries | Select-Object -Unique)) {
        $acf = Join-Path $lib "steamapps\appmanifest_$AppId.acf"
        $dir = 'Lethal Company'
        if (Test-Path $acf) {
            $m = [regex]::Match((Get-Content $acf -Raw), '"installdir"\s+"([^"]+)"')
            if ($m.Success) { $dir = $m.Groups[1].Value }
        }
        $candidate = Join-Path $lib "steamapps\common\$dir"
        if (Test-Path (Join-Path $candidate $ExeName)) { return $candidate }
    }
    return $null
}

function Get-Package($id) {
    Invoke-RestMethod "$Api/$id/" -UserAgent $UA
}

function Resolve-Mods {
    $resolved = [ordered]@{}
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue('BepInEx/BepInExPack')
    foreach ($m in $Mods) { $queue.Enqueue($m.Id) }

    while ($queue.Count -gt 0) {
        $id = $queue.Dequeue()
        $key = $id.ToLower()
        if ($resolved.Contains($key)) { continue }
        $pkg = Get-Package $id
        $resolved[$key] = $pkg
        foreach ($dep in $pkg.latest.dependencies) {
            $m = [regex]::Match($dep, '^(.+?)-(.+)-\d+\.\d+\.\d+$')
            if ($m.Success) { $queue.Enqueue("$($m.Groups[1].Value)/$($m.Groups[2].Value)") }
        }
    }
    return $resolved.Values
}

function Copy-Merge($from, $to, [switch]$KeepExisting) {
    New-Item -ItemType Directory -Force $to | Out-Null
    foreach ($item in Get-ChildItem $from -Force) {
        $dest = Join-Path $to $item.Name
        if ($item.PSIsContainer) {
            Copy-Merge $item.FullName $dest -KeepExisting:$KeepExisting
        } elseif (-not ($KeepExisting -and (Test-Path $dest))) {
            Copy-Item $item.FullName $dest -Force
        }
    }
}

function Install-Tree($dir, $bepinex, $pkgName) {
    foreach ($item in Get-ChildItem $dir -Force) {
        $name = $item.Name.ToLower()
        if ($item.PSIsContainer) {
            switch ($name) {
                'bepinex'  { Install-Tree $item.FullName $bepinex $pkgName }
                'plugins'  { Copy-Merge $item.FullName (Join-Path $bepinex "plugins\$pkgName") }
                'patchers' { Copy-Merge $item.FullName (Join-Path $bepinex "patchers\$pkgName") }
                'config'   { Copy-Merge $item.FullName (Join-Path $bepinex 'config') -KeepExisting }
                'core'     { Copy-Merge $item.FullName (Join-Path $bepinex 'core') }
                default    { Copy-Merge $item.FullName (Join-Path $bepinex "plugins\$pkgName\$($item.Name)") }
            }
        } elseif ($SkipRootFiles -notcontains $name) {
            $dest = Join-Path $bepinex "plugins\$pkgName"
            New-Item -ItemType Directory -Force $dest | Out-Null
            Copy-Item $item.FullName (Join-Path $dest $item.Name) -Force
        }
    }
}

function Install-Package($pkg, $game, $tmp) {
    $full = $pkg.full_name
    $ver  = $pkg.latest.version_number
    Say "  > $full $ver" 'Cyan'

    $zip = Join-Path $tmp "$full.zip"
    $out = Join-Path $tmp $full
    Invoke-WebRequest $pkg.latest.download_url -OutFile $zip -UserAgent $UA -UseBasicParsing
    Expand-Archive $zip $out -Force

    $bepinex = Join-Path $game 'BepInEx'

    if ($full -eq 'BepInEx-BepInExPack') {
        $root = Get-ChildItem $out -Recurse -Filter 'winhttp.dll' | Select-Object -First 1
        if (-not $root) { throw 'В архиве BepInExPack не найден winhttp.dll' }
        $root = $root.DirectoryName
        foreach ($item in Get-ChildItem $root -Force) {
            if ($SkipRootFiles -contains $item.Name.ToLower()) { continue }
            $dest = Join-Path $game $item.Name
            if ($item.PSIsContainer -and $item.Name -eq 'BepInEx') {
                foreach ($sub in Get-ChildItem $item.FullName -Force) {
                    $subDest = Join-Path $dest $sub.Name
                    if (-not $sub.PSIsContainer) { Copy-Item $sub.FullName $subDest -Force }
                    else { Copy-Merge $sub.FullName $subDest -KeepExisting:($sub.Name -eq 'config') }
                }
            } elseif ($item.PSIsContainer) {
                Copy-Merge $item.FullName $dest
            } else {
                Copy-Item $item.FullName $dest -Force
            }
        }
        return
    }

    foreach ($sub in 'plugins', 'patchers') {
        $old = Join-Path $bepinex "$sub\$full"
        if (Test-Path $old) { Remove-Item $old -Recurse -Force }
    }
    Install-Tree $out $bepinex $full
}

function Assert-GameClosed {
    while (Get-Process -Name 'Lethal Company' -ErrorAction SilentlyContinue) {
        Say 'Игра сейчас запущена. Закрой Lethal Company и нажми Enter.' 'Yellow'
        [void](Read-Host)
    }
}

function Do-Install($game) {
    Say "`nПолучаю список модов с Thunderstore..." 'White'
    $packages = Resolve-Mods

    Say "`nБудет установлено:" 'White'
    foreach ($p in $packages) {
        $why = ($Mods | Where-Object { $_.Id.Replace('/', '-') -eq $p.full_name }).Why
        if (-not $why) { $why = if ($p.full_name -eq 'BepInEx-BepInExPack') { 'загрузчик модов' } else { 'нужен другим модам' } }
        Say ("  {0,-34} {1,-10} {2}" -f $p.full_name, $p.latest.version_number, $why)
    }

    if ($DryRun) { Say "`n[Пробный режим] Ничего не скачано и не изменено." 'Yellow'; return }

    Assert-GameClosed
    $tmp = Join-Path $env:TEMP ("LC-Optimize-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        Say "`nСкачиваю и устанавливаю в: $game" 'White'
        foreach ($p in $packages) { Install-Package $p $game $tmp }
        foreach ($o in $Obsolete) {
            foreach ($sub in 'plugins', 'patchers') {
                $old = Join-Path $game "BepInEx\$sub\$o"
                if (Test-Path $old) { Remove-Item $old -Recurse -Force; Say "  - удалён устаревший $o" 'DarkYellow' }
            }
        }
        $list = $packages | ForEach-Object { "$($_.full_name) $($_.latest.version_number)" }
        Set-Content (Join-Path $game "BepInEx\$Marker") ($list + "Установлено: $(Get-Date)") -Encoding UTF8
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    Say "`nГотово! Просто запускай игру из Steam, моды подхватятся сами." 'Green'
    Say 'Первый запуск после установки может быть чуть дольше обычного - это нормально.'
    Say 'Чтобы обновить моды до свежих версий, просто запусти этот установщик ещё раз.'
}

function Do-Uninstall($game) {
    Assert-GameClosed
    $bep = Join-Path $game 'BepInEx'
    $files = 'winhttp.dll', 'doorstop_config.ini', '.doorstop_version', 'changelog.txt'
    if (-not (Test-Path $bep) -and -not (Test-Path (Join-Path $game 'winhttp.dll'))) {
        Say 'Моды не установлены, удалять нечего.' 'Yellow'; return
    }
    $backup = "BepInEx_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
    Say "Отключаю моды. Папка BepInEx будет переименована в $backup (её можно удалить вручную)." 'White'
    if ((Read-Host 'Продолжить? (y/n)') -notmatch '^[yYдД]') { Say 'Отменено.'; return }
    foreach ($f in $files) { $p = Join-Path $game $f; if (Test-Path $p) { Remove-Item $p -Force } }
    if (Test-Path $bep) { Rename-Item $bep $backup }
    Say 'Готово. Игра снова запускается без модов.' 'Green'
}

function Test-Game($path) {
    return [bool]($path -and (Test-Path (Join-Path $path $ExeName)))
}

function Read-GamePath {
    while ($true) {
        $p = (Read-Host 'Вставь путь к папке с Lethal Company (пусто - отмена)').Trim('"', ' ')
        if (-not $p) { return $null }
        if ($p -like '*.exe') { $p = Split-Path $p }
        if (Test-Game $p) { return $p }
        Say "В этой папке нет файла $ExeName. Проверь путь и попробуй ещё раз." 'Yellow'
    }
}

function Get-SteamGame {
    if (Test-Game $GamePath) { return $GamePath }
    $found = Find-GamePath
    if ($found) { return $found }
    Say 'Не удалось найти игру в Steam автоматически.' 'Yellow'
    Say 'Steam -> ПКМ по игре -> Управление -> Просмотреть локальные файлы, скопируй путь из адресной строки.'
    return (Read-GamePath)
}

try {
    Say '=== Lethal Company: моды на оптимизацию ===' 'Magenta'

    $action = $null
    $game = $null

    if ($Install -or $DryRun) { $action = 'install' }
    elseif ($Uninstall)       { $action = 'uninstall' }

    if ($action) {
        $game = Get-SteamGame
    } else {
        Say "`n  1 - Установить / обновить моды (Steam, по умолчанию)"
        Say '  2 - Удалить (отключить) моды (Steam)'
        Say '  3 - Другая папка с игрой (не Steam): установить / удалить'
        Say '  0 - Выход'
        $choice = (Read-Host 'Выбор [1]').Trim()
        if (-not $choice) { $choice = '1' }

        switch ($choice) {
            '1' { $action = 'install';   $game = Get-SteamGame }
            '2' { $action = 'uninstall'; $game = Get-SteamGame }
            '3' {
                $game = Read-GamePath
                if ($game) {
                    Say "`n  1 - Установить / обновить моды"
                    Say '  2 - Удалить (отключить) моды'
                    $sub = (Read-Host 'Выбор [1]').Trim()
                    if (-not $sub -or $sub -eq '1') { $action = 'install' }
                    elseif ($sub -eq '2')           { $action = 'uninstall' }
                }
            }
            default { }
        }
    }

    if (-not $action -or -not $game) { Say 'Отменено.'; return }

    Say "Игра найдена: $game" 'Green'
    if ($action -eq 'install') { Do-Install $game } else { Do-Uninstall $game }
} catch {
    Say "`nОшибка: $($_.Exception.Message)" 'Red'
    Say 'Проверь интернет и что игра закрыта, затем попробуй ещё раз.' 'Red'
    exit 1
}
