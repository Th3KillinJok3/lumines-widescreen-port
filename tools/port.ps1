<#
.SYNOPSIS
  Build a standalone, widescreen Android port from a J2ME jar you own.

.DESCRIPTION
  Prepares the J2ME Loader "port" flavor (one APK per game, cold start into
  the game), injects reconstructed widescreen backgrounds into the jar and
  assembles the APK.

  The widescreen mode keeps the game logic in its native coordinate space
  (240x320 for Lumines), renders it into a device-aspect virtual canvas and
  swaps full-screen background images for their reconstructed wide variants.
  No stretching, no black bars.

  The jar and the reconstructed art are never downloaded by this script.

.PARAMETER Action
  loader    clone/update the loader fork and copy the port overlay
  jar       copy the game jar and inject wide backgrounds from -Wide
  apk       write the port profile, generate icons and build the APK
  install   install the last built APK and launch it
  all       loader + jar + apk + install
  clean     delete build/ and out/

.PARAMETER Jar
  Path to the J2ME jar you own. Required for "jar" and "all".

.PARAMETER Wide
  Optional folder with reconstructed backgrounds. Each <name>.png becomes a
  "w<name>" entry in the jar, replacing the full-screen background <name>.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/port.ps1 -Action all `
      -Jar .\Lumines.jar -Name Lumines -Wide .\wide -Icon .\cover.png

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/port.ps1 -Action apk `
      -Jar .\Lumines.jar -Name Lumines -Width 240 -Height 320 -Install
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('loader', 'jar', 'apk', 'install', 'all', 'clean')]
    [string]$Action,

    [string]$Jar,
    [string]$Name,
    [string]$Id,
    [string]$Dir,

    [int]$Width = 240,
    [int]$Height = 320,
    [ValidateSet('auto', 'portrait', 'landscape')][string]$Orientation = 'auto',
    [ValidateSet('left', 'top', 'center', 'right', 'bottom')][string]$Gravity = 'center',
    [ValidateSet('auto', 'none', 'fit', 'fill')][string]$Scale = 'auto',
    [ValidateSet('auto', 'on', 'off')][string]$Filter = 'auto',
    [bool]$Gamepad = $true,
    [ValidateSet('auto', 'on', 'off')][string]$Keyboard = 'auto',
    [string]$Version = '1.0',

    [string]$Icon,
    [string]$Wide,

    [string]$Loader,
    [string]$OutDir,
    [string]$Adb,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$BoundName = $PSBoundParameters.ContainsKey('Name')
$BoundId = $PSBoundParameters.ContainsKey('Id')
$BoundDir = $PSBoundParameters.ContainsKey('Dir')
$BoundWidth = $PSBoundParameters.ContainsKey('Width')
$BoundHeight = $PSBoundParameters.ContainsKey('Height')

$Root = Split-Path $PSScriptRoot -Parent
if (-not $Loader) { $Loader = Join-Path $Root 'build\loader' }
if (-not $OutDir) { $OutDir = Join-Path $Root 'out' }
$BuildDir = Join-Path $Root 'build'
$LoaderRepo = 'https://github.com/nikita36078/J2ME-Loader.git'
$LoaderRef = '776f13e'
$LoaderSha = '776f13e364380583338ce73af0bc984a7409f676'
$PackageSuffix = '.debug'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Step([string]$text) {
    Write-Host ''
    Write-Host "==> $text" -ForegroundColor Cyan
}

function Get-Slug([string]$text) {
    return ($text -replace '[^A-Za-z0-9]+', '').ToLowerInvariant()
}

function Get-DefaultName {
    if ($Jar) { return [System.IO.Path]::GetFileNameWithoutExtension($Jar) }
    return 'Lumines'
}

function Resolve-PortName {
    if (-not $script:Name) { $script:Name = Get-DefaultName }
    if (-not $script:Id) { $script:Id = 'com.damndan.port.' + (Get-Slug $script:Name) }
    if (-not $script:Dir) { $script:Dir = ($script:Name -replace '[^A-Za-z0-9]+', '') }
    if (-not $script:Dir) { throw "Can't derive a directory name from '$($script:Name)'" }
}

function Invoke-Git {
    param([string[]]$Arguments)

    # Windows PowerShell turns a native command's stderr into a terminating
    # error under $ErrorActionPreference = Stop. Capture both streams with a
    # relaxed preference and decide from the exit code.
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = & git @Arguments 2>&1
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previous
    }
    if ($code -ne 0) {
        throw ("git {0} failed ({1})`n{2}" -f ($Arguments -join ' '), $code, ($output -join "`n"))
    }
    $output | ForEach-Object { Write-Host $_ }
}

function Ensure-Loader {
    Resolve-PortName

    if (Test-Path (Join-Path $Loader '.git')) {
        $head = (& git -C $Loader rev-parse HEAD).Trim()
        Write-Host "Using existing loader at $Loader (HEAD $($head.Substring(0, 7)))"
        if ($head -ne $LoaderSha) {
            Write-Warning "Loader HEAD is not the pinned $LoaderRef; the overlay is built for $LoaderRef. Use -Force to check it out."
        }
    } else {
        if ((Test-Path $Loader) -and ((Get-ChildItem $Loader -Force | Measure-Object).Count -gt 0)) {
            throw "Folder $Loader exists but is not a git checkout. Move it or pass -Loader <path>."
        }
        Write-Step "Cloning J2ME Loader ($LoaderRef)"
        New-Item -ItemType Directory -Force -Path (Split-Path $Loader -Parent) | Out-Null
        Invoke-Git @('clone', '--filter=blob:none', $LoaderRepo, $Loader)
    }

    $head = (& git -C $Loader rev-parse HEAD).Trim()
    if ($Force -or $head -ne $LoaderSha) {
        Push-Location $Loader
        try {
            Write-Host "Fetching $LoaderRef"
            Invoke-Git @('fetch', '--depth', '1', 'origin', $LoaderSha)
            Invoke-Git @('checkout', '--detach', 'FETCH_HEAD')
        } finally {
            Pop-Location
        }
    }

    Write-Step 'Initializing submodules'
    Push-Location $Loader
    try {
        Invoke-Git @('submodule', 'update', '--init', '--recursive', '--depth', '1')
    } finally {
        Pop-Location
    }

    Write-Step 'Applying the widescreen port overlay'
    $src = Join-Path $Root 'tools\overlay'
    Get-ChildItem $src -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($src.Length).TrimStart('\', '/')
        $dst = Join-Path $Loader $rel
        New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
        Copy-Item -LiteralPath $_.FullName -Destination $dst -Force
    }
    Write-Host "Overlay applied to $Loader"
}

function Get-JarPath {
    if (-not $Jar) { throw 'Pass -Jar <game.jar>.' }
    if (-not (Test-Path $Jar)) { throw "Jar not found: $Jar" }
    return (Resolve-Path $Jar).Path
}

function Add-WideBackgrounds {
    param([string]$JarPath, [string]$WideDir)

    if (-not (Test-Path $WideDir)) { throw "Wide art folder not found: $WideDir" }

    # Jar entry names are case sensitive on Android, but keep a lowercase map
    # so a pack authored on Windows still matches the original names.
    $entries = @{}
    $zip = [System.IO.Compression.ZipFile]::Open($JarPath, 'Update')
    try {
        foreach ($entry in $zip.Entries) {
            $entries[$entry.FullName.ToLowerInvariant()] = $entry.FullName
        }

        $added = 0
        $missing = 0
        $files = Get-ChildItem -LiteralPath $WideDir -Recurse -File |
                Where-Object { $_.Extension -match '^\.(png|jpe?g)$' }
        foreach ($file in $files) {
            $rel = $file.FullName.Substring($WideDir.Length).TrimStart('\', '/').Replace('\', '/')
            $slash = $rel.LastIndexOf('/')
            if ($slash -ge 0) {
                $dirPart = $rel.Substring(0, $slash + 1)
                $leaf = $rel.Substring($slash + 1)
            } else {
                $dirPart = ''
                $leaf = $rel
            }
            $base = [System.IO.Path]::GetFileNameWithoutExtension($leaf)

            # Find the original resource this wide image belongs to.
            $original = $null
            foreach ($key in $entries.Keys) {
                $value = $entries[$key]
                $valueSlash = $value.LastIndexOf('/')
                $valueDir = if ($valueSlash -ge 0) { $value.Substring(0, $valueSlash + 1) } else { '' }
                $valueLeaf = if ($valueSlash -ge 0) { $value.Substring($valueSlash + 1) } else { $value }
                if ($valueDir -eq $dirPart -and
                    [System.IO.Path]::GetFileNameWithoutExtension($valueLeaf) -eq $base) {
                    $original = $value
                    break
                }
            }
            if (-not $original) {
                Write-Warning "No jar resource named '$base' - skipping $rel"
                $missing++
                continue
            }

            $originalLeaf = if ($original.LastIndexOf('/') -ge 0) {
                $original.Substring($original.LastIndexOf('/') + 1)
            } else { $original }
            $entryName = $dirPart + 'w' + $originalLeaf
            if ($entries.ContainsKey($entryName.ToLowerInvariant())) {
                Write-Host "Already present: $entryName"
                continue
            }

            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $file.FullName, $entryName,
                [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
            $entries[$entryName.ToLowerInvariant()] = $entryName
            Write-Host "Added $entryName  <- $rel"
            $added++
        }
    } finally {
        $zip.Dispose()
    }

    Write-Host "Wide backgrounds: $added added, $missing skipped."
    if ($added -eq 0 -and $missing -gt 0) {
        throw 'None of the wide images matched a jar resource. Name each file after the game resource it replaces.'
    }
}

function Invoke-Jar {
    $src = Get-JarPath
    Resolve-PortName
    New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
    $dst = Join-Path $BuildDir 'game.jar'

    Write-Step 'Copying game jar'
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Write-Host "$src -> $dst"

    if ($Wide) {
        Write-Step 'Injecting reconstructed wide backgrounds'
        Add-WideBackgrounds -JarPath $dst -WideDir (Resolve-Path $Wide).Path
    } else {
        Write-Host 'No -Wide folder given: the port keeps the original 240x320 art.'
    }

    # Remember which package was built so "install" works without repeating args.
    @{ name = $script:Name; id = $script:Id; dir = $script:Dir; width = $Width; height = $Height } |
            ConvertTo-Json | Set-Content -LiteralPath (Join-Path $BuildDir 'port.json') -Encoding UTF8
}

function Test-HasWideEntries([string]$JarPath) {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($JarPath)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -match '(^|/)w[^/]+$') { return $true }
        }
        return $false
    } finally {
        $zip.Dispose()
    }
}

function Get-SquareIcon([string]$source, [int]$size) {
    $img = [System.Drawing.Image]::FromFile($source)
    try {
        $side = [Math]::Min($img.Width, $img.Height)
        $sx = [int](($img.Width - $side) / 2)
        $sy = [int](($img.Height - $side) / 2)
        $bmp = New-Object System.Drawing.Bitmap $size, $size
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        try {
            $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
            $g.DrawImage($img,
                (New-Object System.Drawing.Rectangle 0, 0, $size, $size),
                (New-Object System.Drawing.Rectangle $sx, $sy, $side, $side),
                [System.Drawing.GraphicsUnit]::Pixel)
        } finally { $g.Dispose() }
        return $bmp
    } finally { $img.Dispose() }
}

function Get-IconColor([System.Drawing.Bitmap]$bmp) {
    [long]$r = 0; [long]$g = 0; [long]$b = 0; [long]$n = 0
    $step = [Math]::Max(1, [int]($bmp.Width / 32))
    for ($y = 0; $y -lt $bmp.Height; $y += $step) {
        for ($x = 0; $x -lt $bmp.Width; $x += $step) {
            $c = $bmp.GetPixel($x, $y)
            if ($c.A -lt 128) { continue }
            $r += $c.R; $g += $c.G; $b += $c.B; $n++
        }
    }
    if ($n -eq 0) { return '#FF202020' }
    return ('#FF{0:X2}{1:X2}{2:X2}' -f [int]($r / $n * 0.55), [int]($g / $n * 0.55), [int]($b / $n * 0.55))
}

function Write-PortAssets {
    param([string]$JarPath)

    $assets = Join-Path $Loader 'app\src\port\assets'
    $res = Join-Path $Loader 'app\src\port\res'
    New-Item -ItemType Directory -Force -Path $assets | Out-Null

    Write-Step 'Writing port.properties'
    $scaleMode = $Scale
    if ($scaleMode -eq 'auto') {
        $scaleMode = if (Test-HasWideEntries $JarPath) { 'fill' } else { 'fit' }
    }
    @"
# Generated by tools/port.ps1 - re-run the script instead of editing.
dir=$Dir
title=$Name
width=$Width
height=$Height
orientation=$Orientation
gravity=$Gravity
scale=$scaleMode
filter=$Filter
gamepad=$($Gamepad.ToString().ToLowerInvariant())
keyboard=$Keyboard
"@ | Set-Content -LiteralPath (Join-Path $assets 'port.properties') -Encoding ASCII
    Get-Content (Join-Path $assets 'port.properties')

    Write-Step 'Copying jar into the APK assets'
    Copy-Item -LiteralPath $JarPath -Destination (Join-Path $assets 'game.jar') -Force

    Write-Step 'Generating launcher icons'
    $iconSource = $Icon
    $tempIcon = $null
    if (-not $iconSource) {
        try {
            $zip = [System.IO.Compression.ZipFile]::OpenRead($JarPath)
            try {
                $entry = $zip.Entries | Where-Object { $_.FullName -match '(^|/)icon\.png$' } | Select-Object -First 1
                if ($entry) {
                    $tempIcon = Join-Path ([System.IO.Path]::GetTempPath()) ('port-icon-' + [guid]::NewGuid() + '.png')
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tempIcon, $true)
                    $iconSource = $tempIcon
                    Write-Host "Using the MIDlet icon from the jar ($($entry.Length) bytes)."
                }
            } finally { $zip.Dispose() }
        } catch { }
    }
    if (-not $iconSource) {
        throw 'No icon available. Pass -Icon <png> (a square image works best).'
    }
    if (-not (Test-Path $iconSource)) { throw "Icon not found: $iconSource" }

    $square = Get-SquareIcon $iconSource 512
    $bg = Get-IconColor $square
    $densities = @{ 'mdpi' = 48; 'hdpi' = 72; 'xhdpi' = 96; 'xxhdpi' = 144; 'xxxhdpi' = 192 }
    foreach ($key in $densities.Keys) {
        $size = $densities[$key]
        $dirOut = Join-Path $res "mipmap-$key"
        New-Item -ItemType Directory -Force -Path $dirOut | Out-Null

        $bmp = New-Object System.Drawing.Bitmap $size, $size
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($square, 0, 0, $size, $size)
        $g.Dispose()
        $bmp.Save((Join-Path $dirOut 'ic_launcher.png'), [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()

        $fgSize = [int]($size * 2.25)
        $fg = New-Object System.Drawing.Bitmap $fgSize, $fgSize
        $g = [System.Drawing.Graphics]::FromImage($fg)
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $pad = [int]($fgSize * 0.17)
        $g.DrawImage($square, $pad, $pad, ($fgSize - 2 * $pad), ($fgSize - 2 * $pad))
        $g.Dispose()
        $fg.Save((Join-Path $dirOut 'ic_launcher_foreground.png'), [System.Drawing.Imaging.ImageFormat]::Png)
        $fg.Dispose()
    }
    $square.Dispose()
    if ($tempIcon) { Remove-Item -LiteralPath $tempIcon -Force -ErrorAction SilentlyContinue }

    New-Item -ItemType Directory -Force -Path (Join-Path $res 'values') | Out-Null
    @"
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="port_icon_background">$bg</color>
</resources>
"@ | Set-Content -LiteralPath (Join-Path $res 'values\colors.xml') -Encoding ASCII
}

function Set-BuildEnvironment {
    if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
        $java = Get-Command java -ErrorAction SilentlyContinue
        if ($java) {
            $env:JAVA_HOME = Split-Path (Split-Path $java.Source -Parent) -Parent
        }
    }
    if (-not $env:JAVA_HOME) { throw 'JDK not found. Set JAVA_HOME to a JDK 17+ installation.' }

    if (-not $env:ANDROID_HOME -and $env:ANDROID_SDK_ROOT) { $env:ANDROID_HOME = $env:ANDROID_SDK_ROOT }
    if (-not $env:ANDROID_HOME) {
        $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
        if (Test-Path $sdk) { $env:ANDROID_HOME = $sdk }
    }
    if (-not $env:ANDROID_HOME -or -not (Test-Path $env:ANDROID_HOME)) {
        throw 'Android SDK not found. Set ANDROID_HOME.'
    }
    Write-Host "JAVA_HOME=$env:JAVA_HOME"
    Write-Host "ANDROID_HOME=$env:ANDROID_HOME"
}

function Invoke-Apk {
    $builtJar = Join-Path $BuildDir 'game.jar'
    if (-not (Test-Path $builtJar)) { throw "No prepared jar. Run -Action jar -Jar <game.jar> first." }

    # Reuse the identity recorded by the "jar" step unless the caller was
    # explicit on this command line.
    $metaPath = Join-Path $BuildDir 'port.json'
    if (Test-Path $metaPath) {
        $meta = Get-Content $metaPath -Raw | ConvertFrom-Json
        if (-not $BoundName) { $script:Name = $meta.name }
        if (-not $BoundId) { $script:Id = $meta.id }
        if (-not $BoundDir) { $script:Dir = $meta.dir }
        if (-not $BoundWidth) { $script:Width = $meta.width }
        if (-not $BoundHeight) { $script:Height = $meta.height }
    }
    Resolve-PortName

    if (-not (Test-Path (Join-Path $Loader 'app\gradlew.bat'))) {
        Write-Host 'Loader is not prepared; preparing it now.'
        Ensure-Loader
    }
    Set-BuildEnvironment

    Write-PortAssets -JarPath $builtJar

    # resValue writes the label straight into strings.xml, so characters that
    # are special in XML resources (a plain apostrophe in "Assassin's Creed")
    # must be normalised. The typographic apostrophe renders identically.
    $gradleName = $script:Name.Replace("'", [string][char]0x2019).Replace('&', 'and')

    Write-Step "Building $($script:Name) ($($script:Id))"
    Push-Location $Loader
    try {
        $gradlew = if ($env:OS -eq 'Windows_NT') { '.\gradlew.bat' } else { './gradlew' }
        # --no-daemon: a lingering daemon keeps inherited stdio handles open,
        # which makes the script appear to hang when its output is piped.
        & $gradlew ':app:assemblePortDebug' '--console=plain' '--no-daemon' `
            "-PportId=$($script:Id)" "-PportName=$gradleName" "-PportVersion=$Version"
        if ($LASTEXITCODE -ne 0) { throw "Gradle build failed ($LASTEXITCODE)" }
    } finally {
        Pop-Location
    }

    $slug = $script:Name -replace '[^A-Za-z0-9._-]', '_'
    $apk = Join-Path $Loader "app\build\outputs\apk\port\debug\$slug-$Version-debug.apk"
    if (-not (Test-Path $apk)) {
        $apk = (Get-ChildItem (Join-Path $Loader 'app\build\outputs\apk\port\debug') -Filter '*.apk' -File |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
    }
    if (-not $apk -or -not (Test-Path $apk)) { throw 'APK not found after the build.' }

    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    $outApk = Join-Path $OutDir (Split-Path $apk -Leaf)
    Copy-Item -LiteralPath $apk -Destination $outApk -Force
    Write-Host ''
    Write-Host "APK: $outApk" -ForegroundColor Green

    @{ id = $script:Id; apk = $outApk; name = $script:Name } | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $OutDir 'last-build.json') -Encoding UTF8
}

function Get-AdbPath {
    if ($Adb -and (Test-Path $Adb)) { return $Adb }
    if ($env:ANDROID_HOME) {
        $candidate = Join-Path $env:ANDROID_HOME 'platform-tools\adb.exe'
        if (Test-Path $candidate) { return $candidate }
    }
    $candidate = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (Test-Path $candidate) { return $candidate }
    $cmd = Get-Command adb -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw 'adb not found. Set ANDROID_HOME or pass -Adb <path>.'
}

function Invoke-Install {
    $metaPath = Join-Path $OutDir 'last-build.json'
    if (-not (Test-Path $metaPath)) { throw 'Nothing built yet. Run -Action apk first.' }
    $meta = Get-Content $metaPath -Raw | ConvertFrom-Json
    $apk = $meta.apk
    if (-not (Test-Path $apk)) { throw "APK not found: $apk" }

    $adbPath = Get-AdbPath
    Write-Step "Installing $(Split-Path $apk -Leaf)"
    & $adbPath install -r $apk
    if ($LASTEXITCODE -ne 0) { throw "adb install failed ($LASTEXITCODE)" }

    $package = $meta.id + $PackageSuffix
    Write-Step "Launching $package"
    & $adbPath shell am start -n "$package/ru.playsoftware.j2meloader.port.PortActivity"
}

function Invoke-Clean {
    Write-Step 'Removing build output'
    foreach ($path in @($BuildDir, $OutDir)) {
        if (Test-Path $path) {
            Remove-Item -LiteralPath $path -Recurse -Force
            Write-Host "Removed $path"
        }
    }
}

switch ($Action) {
    'loader'  { Ensure-Loader }
    'jar'     { Invoke-Jar }
    'apk'     { Invoke-Apk }
    'install' { Invoke-Install }
    'all'     {
        Ensure-Loader
        Invoke-Jar
        Invoke-Apk
        Invoke-Install
    }
    'clean'   { Invoke-Clean }
}
