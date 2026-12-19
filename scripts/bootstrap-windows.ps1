# Claude Desktop one-time Code component bootstrapper for Windows.
[CmdletBinding()]
param([switch]$Keep)
$ErrorActionPreference = 'Stop'
$ScriptPath = $MyInvocation.MyCommand.Path
$TempRoot = Join-Path $env:TEMP ("claude-desktop-bootstrap-" + [guid]::NewGuid())
New-Item -ItemType Directory -Force $TempRoot | Out-Null
try {
  function Fail([string]$Message) { throw "失败：$Message" }
  function Say([string]$Message) { Write-Host $Message }
  function Get-Text([string]$Uri) {
    for ($Attempt = 1; $Attempt -le 8; $Attempt++) {
      try { return (Invoke-WebRequest -UseBasicParsing -Uri $Uri).Content.Trim() }
      catch { if ($Attempt -eq 8) { throw }; Start-Sleep -Seconds ([Math]::Min($Attempt * 2, 10)) }
    }
  }
  function Get-File([string]$Uri, [string]$Path) {
    for ($Attempt = 1; $Attempt -le 8; $Attempt++) {
      try { Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $Path; return }
      catch { if ($Attempt -eq 8) { throw }; Start-Sleep -Seconds ([Math]::Min($Attempt * 2, 10)) }
    }
  }
  if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { Fail '这个工具只支持 Windows。' }
  $Arch = if ([Environment]::Is64BitOperatingSystem) { if ($env:PROCESSOR_ARCHITECTURE -match 'ARM') { 'arm64' } else { 'x64' } } else { Fail '只支持 64 位 Windows。' }
  $Platform = "win32-$Arch"
  $BaseUrl = 'https://downloads.claude.ai'
  $AppCandidates = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Claude\Claude.exe'),
    (Join-Path $env:LOCALAPPDATA 'Claude\Claude.exe'),
    (Join-Path $env:ProgramFiles 'Claude\Claude.exe')
  )
  $App = $AppCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $App) { Fail '没有找到 Claude Desktop。请先安装官方 Claude Desktop。' }
  $AppVersion = (Get-Item $App).VersionInfo.ProductVersion
  if (-not $AppVersion) { Fail '无法读取 Claude Desktop 版本。' }
  $VersionUrl = "$BaseUrl/releases/win32/$Arch/$AppVersion/claude_code_version"
  try { $CodeVersion = Get-Text $VersionUrl } catch { $CodeVersion = Get-Text "$BaseUrl/releases/darwin/universal/$AppVersion/claude_code_version" }
  $Manifest = Invoke-RestMethod -Uri "$BaseUrl/claude-code-releases/$CodeVersion/manifest.json"
  $Entry = $Manifest.platforms.$Platform
  if (-not $Entry) { Fail "官方清单没有 $Platform 组件。" }
  $VersionDir = Join-Path $env:APPDATA "Claude\claude-code\$CodeVersion"
  $Cache = Join-Path $VersionDir $Entry.checksum.Substring(0,12)
  $Bin = Join-Path $Cache 'claude.exe'
  Say "Claude Desktop：$AppVersion；Claude Code：$CodeVersion；架构：$Arch"
  if (-not ((Test-Path $Bin) -and (Test-Path (Join-Path $Cache '.verified')) -and ((Get-Content (Join-Path $Cache '.verified') -Raw).Trim() -eq $Entry.checksum))) {
    New-Item -ItemType Directory -Force $VersionDir | Out-Null
    $Archive = Join-Path $TempRoot 'claude.exe.zst'
    $Url = "$BaseUrl/claude-code-releases/$CodeVersion/$Platform/claude.exe.zst"
    Get-File $Url $Archive
    $ActualSize = (Get-Item $Archive).Length
    if ($ActualSize -ne [int64]$Entry.size) { Fail '归档大小不匹配。' }
    if (-not (Get-Command zstd.exe -ErrorAction SilentlyContinue)) { Fail '没有找到 zstd.exe。请先安装 zstd，并把它加入 PATH。' }
    $Stage = "$Cache.installing"
    Remove-Item $Stage -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $Stage | Out-Null
    $Payload = Join-Path $Stage 'claude.exe'
    & zstd.exe -d -f $Archive -o $Payload
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Payload)) { Fail 'zstd 解压失败。' }
    $Hash = (Get-FileHash $Payload -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($Hash -ne $Entry.checksum) { Fail '组件 SHA-256 校验失败。' }
    Set-Content -NoNewline -Path (Join-Path $Stage '.verified') -Value $Entry.checksum
    Remove-Item $Cache -Recurse -Force -ErrorAction SilentlyContinue
    Move-Item $Stage $Cache
  }
  & $Bin --version | Select-Object -First 1
  Say '初始化完成。Claude Desktop 下次打开 Code 工作区时无需重新下载组件。'
  if ($Keep) { Say '已保留工具文件，因为使用了 -Keep。' } else { Start-Process -WindowStyle Hidden -FilePath powershell -ArgumentList '-NoProfile','-Command',"Start-Sleep 1; Remove-Item -LiteralPath '$ScriptPath' -Force" }
} finally { Remove-Item $TempRoot -Recurse -Force -ErrorAction SilentlyContinue }
