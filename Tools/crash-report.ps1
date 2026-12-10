# Pathway crash report (user 2026-12-09: a friend's WoW crashed at the Auction House with Pathway open while
# alt-tabbing). An addon can't write files, and its saved data isn't written when the game crashes, so this runs
# outside the game: it gathers the game's own crash reports and logs, and the list of addons, into a zip on the
# Desktop to send to Pathway's author. Read-only: it changes nothing in the game folder.
#
# Run (game open or closed, best soon after a crash and before starting WoW again, since some logs restart then):
#   powershell -ExecutionPolicy Bypass -File "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Pathway\Tools\crash-report.ps1"
# Another install folder: add  -Wow "D:\Games\World of Warcraft\_forever_"
param([string]$Wow, [switch]$NoOpen)   # -NoOpen: don't show the zip in Explorer (for testing)

$ErrorActionPreference = "Stop"

# the game folder: given, else found from where this script sits (_forever_\Interface\AddOns\Pathway\Tools), else
# the usual place
if (-not $Wow -and $PSScriptRoot) {
  $up = Split-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot)))
  if ($up -and (Test-Path (Join-Path $up "Interface\AddOns"))) { $Wow = $up }
}
if (-not $Wow) { $Wow = "C:\Program Files (x86)\World of Warcraft\_forever_" }
if (-not (Test-Path (Join-Path $Wow "Interface\AddOns"))) {
  Write-Host "Couldn't find WoW Forever in $Wow. Run it again with -Wow and your _forever_ folder." -ForegroundColor Red
  exit 1
}

$stamp = Get-Date -Format "yyyy-MM-dd_HHmm"
$stage = Join-Path $env:TEMP "pathway-crash-$stamp"
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory $stage | Out-Null
New-Item -ItemType Directory (Join-Path $stage "crashes") | Out-Null
New-Item -ItemType Directory (Join-Path $stage "logs") | Out-Null
$summary = New-Object System.Collections.Generic.List[string]
function Add-Line([string]$s) { $summary.Add($s) }

Add-Line "Pathway crash report, made $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
Add-Line "Game folder: $Wow"

# Pathway's version
$toc = Join-Path $Wow "Interface\AddOns\Pathway\Pathway.toc"
$pwVersion = "not installed"
if (Test-Path $toc) {
  $v = Select-String -Path $toc -Pattern "^## Version:\s*(.+)$" | Select-Object -First 1
  if ($v) { $pwVersion = $v.Matches[0].Groups[1].Value.Trim() }
}
Add-Line "Pathway: $pwVersion"

# the PC: Windows, memory, graphics card and its driver (alt-tab crashes are often the graphics driver)
try {
  $os = Get-CimInstance Win32_OperatingSystem
  Add-Line ("Windows: {0} ({1})" -f $os.Caption, $os.Version)
  Add-Line ("Memory: {0:N1} GB, {1:N1} GB free now" -f ($os.TotalVisibleMemorySize / 1MB), ($os.FreePhysicalMemory / 1MB))
  foreach ($g in Get-CimInstance Win32_VideoController) {
    Add-Line ("Graphics: {0}, driver {1} ({2})" -f $g.Name, $g.DriverVersion, $(if ($g.DriverDate) { $g.DriverDate.ToString("yyyy-MM-dd") } else { "date unknown" }))
  }
} catch { Add-Line "PC details: couldn't read ($($_.Exception.Message))" }
Add-Line ""

# the game's crash reports from the last 14 days, newest first (at most 5). The .dmp memory dumps are left out:
# they're large and hold whatever was in the game's memory.
$errors = Join-Path $Wow "Errors"
$crashes = @()
if (Test-Path $errors) {
  $crashes = @(Get-ChildItem $errors -Filter "*.txt" | Where-Object { $_.LastWriteTime -gt (Get-Date).AddDays(-14) } |
    Sort-Object LastWriteTime -Descending | Select-Object -First 5)
}
Add-Line "Crashes in the last 14 days: $($crashes.Count)"
foreach ($c in $crashes) {
  Copy-Item $c.FullName (Join-Path $stage "crashes")
  $text = Get-Content $c.FullName -TotalCount 400
  $pick = {
    param($pattern)
    $m = $text | Select-String -Pattern $pattern | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value.Trim() } else { "?" }
  }
  Add-Line ""
  Add-Line ("  {0}" -f $c.LastWriteTime.ToString("yyyy-MM-dd HH:mm"))
  Add-Line ("    Error: {0}" -f (& $pick "^Exception:\s*(.+)$"))
  Add-Line ("    Addon memory (Lua): {0}" -f (& $pick "^Total lua memory:\s*(.+)$"))
  Add-Line ("    Addon running at the crash: {0}, {1}" -f (& $pick "^<Addons.Current>\s*(.+)$"), (& $pick "^<Addons.Current.Function>\s*(.+)$"))
  Add-Line ("    Game up for: {0}" -f (& $pick "^App Up Time:\s*(.+)$"))
  $loaded = @($text | Select-String -Pattern "^<Set.Addons.All.Loaded>\s*(.+)$" | ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() })
  $pw = $loaded | Where-Object { $_ -like "Pathway *" } | Select-Object -First 1
  Add-Line ("    Addons loaded: {0}; Pathway: {1}" -f $loaded.Count, $(if ($pw) { $pw } else { "not loaded" }))
}
if ($crashes.Count -eq 0) { Add-Line "  (none: the game writes one to its Errors folder when it crashes, unless it froze or closed without one)" }
Add-Line ""

# the game's logs from its last run: graphics (gx), general, addon loading (FrameXML), client, connection
$logs = Join-Path $Wow "Logs"
foreach ($n in "gx.log", "General.log", "FrameXML.log", "Client.log", "Connection.log", "cpu.log") {
  $p = Join-Path $logs $n
  if (Test-Path $p) { Copy-Item $p (Join-Path $stage "logs") }
}

# every addon in the AddOns folder with its version
$list = foreach ($d in Get-ChildItem (Join-Path $Wow "Interface\AddOns") -Directory) {
  $t = Get-ChildItem $d.FullName -Filter "*.toc" | Select-Object -First 1
  $ver = ""
  if ($t) {
    $m = Select-String -Path $t.FullName -Pattern "^## Version:\s*(.+)$" | Select-Object -First 1
    if ($m) { $ver = $m.Matches[0].Groups[1].Value.Trim() }
  }
  "{0}  {1}" -f $d.Name, $ver
}
$list | Set-Content -Encoding UTF8 (Join-Path $stage "addons.txt")
Add-Line "Addons in the AddOns folder: $(@($list).Count) (addons.txt)"
Add-Line ""
Add-Line "In this zip: this summary, the crash reports (they name your character, realm and its address, and the"
Add-Line "PC's hardware), the game's logs from its last run, and the addon list. No passwords or account details."

$summary | Set-Content -Encoding UTF8 (Join-Path $stage "summary.txt")

# the zip, on the Desktop (wherever Windows keeps it, OneDrive included)
$desktop = [Environment]::GetFolderPath("Desktop")
$zip = Join-Path $desktop "Pathway-crash-report-$stamp.zip"
Remove-Item $zip -Force -ErrorAction SilentlyContinue
Compress-Archive -Path (Join-Path $stage "*") -DestinationPath $zip
Remove-Item $stage -Recurse -Force

Write-Host ""
$summary | ForEach-Object { Write-Host $_ }
Write-Host ""
Write-Host "Saved: $zip" -ForegroundColor Green
Write-Host "Send that file to Pathway's author."
if (-not $NoOpen) { Start-Process explorer.exe "/select,`"$zip`"" }
