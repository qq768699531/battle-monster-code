#Requires -Version 5.1
<#
.SYNOPSIS
    一条命令出分发包：导出 Windows 发布版 → 检查/修复沙箱印记 → 冒烟跑一遍。

.DESCRIPTION
    发布版只用仓库里这份资源（`export_filter = all_resources`），不另备一套；
    `exclude_filter` 只排掉开发用目录（tests／tools／docs／export／addons/gut），
    它们运行时不会被加载，排除只是减小包体，不改变游戏内容。

    步骤：
      1. `godot --headless --export-release "Windows Desktop"`；
      2. `tools/export_check/check_artifacts.ps1`：Low 完整性标签会把双击启动的进程压到
         Low、写不了 `user://`（表现是启动页「空间不足」），发现就改成 Medium；
      3. 用 `--headless --quit-after 240` 跑一遍产物，回读日志，出现 ERROR／SCRIPT ERROR 即失败。

.PARAMETER SkipExport
    跳过导出，只做完整性检查与冒烟（产物已是最新时用）。

.PARAMETER Frames
    冒烟跑多少帧，默认 240（约 4 秒）。

.EXAMPLE
    .\tools\export_windows.ps1
    .\tools\export_windows.ps1 -SkipExport
#>
[CmdletBinding()]
param(
    [switch]$SkipExport,
    [int]$Frames = 240
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$artifact = Join-Path $root 'export/windows_x64/battle-monster.exe'
$checker = Join-Path $PSScriptRoot 'export_check/check_artifacts.ps1'

if (-not $SkipExport) {
    Write-Host '[1/3] 导出 Windows 发布版 ...' -ForegroundColor Cyan
    # `godot` 是 WinGet 的符号链接；直接调链接会让 `$LASTEXITCODE` 为空，解到真实 exe 再跑。
    $godot = (Get-Item -LiteralPath (Get-Command godot).Source)
    $godotExe = if ($godot.LinkType -and $godot.Target) { $godot.Target } else { $godot.FullName }
    & $godotExe --headless --export-release 'Windows Desktop' $artifact
    if ($LASTEXITCODE -ne 0) {
        throw "导出失败：godot exit $LASTEXITCODE"
    }
}

if (-not (Test-Path -LiteralPath $artifact)) {
    throw "找不到产物：$artifact"
}

Write-Host '[2/3] 检查沙箱完整性标签 ...' -ForegroundColor Cyan
& $checker | Out-Host
& $checker -Fix | Out-Host
& $checker | Out-Host

Write-Host "[3/3] 冒烟运行 $Frames 帧 ..." -ForegroundColor Cyan
# `--headless` 不写文件日志，所以直接跑窗口版并抓 stdout/stderr；4 秒左右的启动自检。
$output = & $artifact --quit-after $Frames 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    throw "冒烟运行失败：exe exit $LASTEXITCODE"
}
$errors = $output -split "`n" | Where-Object { $_ -match 'ERROR|SCRIPT ERROR' }
if ($errors) {
    $errors | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    throw '冒烟输出里有错误，发布版与调试版不一致。'
}

$info = Get-Item -LiteralPath $artifact
Write-Host ("OK：{0}（{1:N0} MB，{2}）" -f $info.FullName, ($info.Length / 1MB), $info.LastWriteTime) `
    -ForegroundColor Green
