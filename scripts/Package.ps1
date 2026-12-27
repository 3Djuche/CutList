$ErrorActionPreference = 'Stop'
# Builds the Windows setup program, build\AutoCutList-setup-<version>.exe, from what Build.cmd put in build\.
# Needs Inno Setup 6 (free): https://jrsoftware.org/isdl.php, or: winget install JRSoftware.InnoSetup
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'build'
$dll = Join-Path $out 'SheetMetalCutList.dll'
$exe = Join-Path $out 'cut-list-settings.exe'
foreach ($path in @($dll, $exe)) {
    if (!(Test-Path -LiteralPath $path)) { throw "Missing $path. Run Build.cmd first." }
}

# One version for everything: tauri.conf.json, Cargo.toml, AutoCutList.cs (Version and AssemblyVersion) and the built DLL.
$version = (Get-Content -Raw (Join-Path $root 'window\tauri.conf.json') | ConvertFrom-Json).version
$cargo = Get-Content -Raw (Join-Path $root 'window\Cargo.toml')
$cargoMatch = [regex]::Match($cargo, '(?m)^version\s*=\s*"([^"]+)"')
if (!$cargoMatch.Success -or $cargoMatch.Groups[1].Value -ne $version) {
    throw "Version mismatch: tauri.conf.json says $version but window\Cargo.toml says $($cargoMatch.Groups[1].Value). Make them the same and rebuild."
}
$source = Get-Content -Raw (Join-Path $root 'addin\AutoCutList.cs')
$match = [regex]::Match($source, 'const string Version = "([^"]+)"')
if (!$match.Success -or $match.Groups[1].Value -ne $version) {
    throw "Version mismatch: tauri.conf.json says $version but AutoCutList.cs says $($match.Groups[1].Value). Make them the same and rebuild."
}
$assemblyMatch = [regex]::Match($source, 'AssemblyVersion\("([^"]+)"\)')
if (!$assemblyMatch.Success -or $assemblyMatch.Groups[1].Value -ne "$version.0") {
    throw "Version mismatch: tauri.conf.json says $version but AssemblyVersion in AutoCutList.cs says $($assemblyMatch.Groups[1].Value). Make them the same and rebuild."
}

# The setup program installs only the add-in, never SolidWorks' own interop DLLs, so the add-in must have SolidWorks'
# API types built in. Build.ps1 does that unless the compiler can't, in which case it warns.
$assembly = [Reflection.Assembly]::ReflectionOnlyLoadFrom($dll)
if ($assembly.GetName().Version.ToString() -ne "$version.0") {
    throw "Stale build: $dll has version $($assembly.GetName().Version), expected $version.0. Run Build.cmd first."
}
$referenced = @($assembly.GetReferencedAssemblies() |
    Where-Object { $_.Name -like 'SolidWorks.Interop.*' })
if ($referenced.Count -gt 0) {
    throw 'This build references SolidWorks interop DLLs instead of having their types built in (see the warning in build\build.log), so it can''t be packaged.'
}

$compiler = @(
    (Get-Command ISCC.exe -ErrorAction SilentlyContinue | ForEach-Object Source),
    (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (!$compiler) {
    throw 'Inno Setup 6 is not installed. Install it from https://jrsoftware.org/isdl.php (or run: winget install JRSoftware.InnoSetup), then run Package.cmd again.'
}

& $compiler /Q "/DAppVersion=$version" (Join-Path $root 'installer\AutoCutList.iss')
if ($LASTEXITCODE) { throw 'Inno Setup could not build the setup program.' }
$setup = Join-Path $out "AutoCutList-setup-$version.exe"
Write-Host "Built $setup"
