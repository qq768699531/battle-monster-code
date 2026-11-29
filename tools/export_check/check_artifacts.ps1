#Requires -Version 5.1
<#
.SYNOPSIS
    检查构建产物是否带「沙箱印记」：Low 完整性标签 / 沙箱 SID ACE。

.DESCRIPTION
    被沙箱（本仓库的代理会话就是）创建或写入的文件会继承两层印记：
      * `Mandatory Label\Low Mandatory Level` —— 启动该 exe 时 Windows 会把进程压到 Low，
        Low 进程只能读 `%APPDATA%`、不能创建/写入 => 表现为游戏写不了 `user://`
        （logs / shader_cache / 存档全部失败，连「以管理员身份运行」也没用）；
      * `S-1-4-...` 这类沙箱身份的 ACE —— 无功能影响，但说明这个目录是沙箱产出的。

    2026-11-29 实测：仓库根目录本身带 Low 标签，于是之后所有导出（包括在编辑器里导出的）
    都继承 Low，双击启动后 `%APPDATA%\...\logs` 一律 `ACCESS DENIED`。

.PARAMETER Path
    产物目录，默认 `export`。

.PARAMETER Fix
    发现 Low 标签时直接改成 Medium（需要写 OWNER 权限，管理员 PowerShell 下执行）。

.EXAMPLE
    .\tools\export_check\check_artifacts.ps1
    .\tools\export_check\check_artifacts.ps1 -Fix
#>
[CmdletBinding()]
param(
    [string]$Path = (Join-Path (Split-Path (Split-Path $PSScriptRoot)) 'export'),
    [switch]$Fix
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Path)) {
    Write-Host "产物目录不存在：$Path" -ForegroundColor Yellow
    exit 0
}

function Get-IntegrityState {
    param([string]$Target)
    $acl = (icacls $Target) -join "`n"
    [pscustomobject]@{
        Low    = $acl -match 'Mandatory Label\\Low'
        Sandbox = $acl -match 'S-1-4-[0-9]'
    }
}

$problems = @()

# 目录也要查：目录带 Low，(OI)(CI) 会让之后导出的每个文件都继承 Low。
foreach ($dir in Get-ChildItem -LiteralPath $Path -Recurse -Directory) {
    $state = Get-IntegrityState $dir.FullName
    if ($state.Low) {
        $problems += [pscustomobject]@{ Kind = 'dir'; Path = $dir.FullName }
    }
}

foreach ($file in Get-ChildItem -LiteralPath $Path -Recurse -File |
        Where-Object { $_.Extension -in '.exe', '.dll', '.pck', '.zip', '.msi' }) {
    $state = Get-IntegrityState $file.FullName
    if ($state.Low) {
        $problems += [pscustomobject]@{ Kind = 'file'; Path = $file.FullName }
    }
}

if ($problems.Count -eq 0) {
    Write-Host "OK：$Path 下没有 Low 完整性标签的目录/可执行产物。" -ForegroundColor Green
    exit 0
}

foreach ($problem in $problems) {
    Write-Host ("LOW({0}): {1}" -f $problem.Kind, $problem.Path) -ForegroundColor Red
}

if ($Fix) {
    Write-Host "`n正在改为 Medium ..." -ForegroundColor Cyan
    icacls $Path /setintegritylevel "(OI)(CI)Medium" /T /C | Out-Null
    Write-Host "完成；请重新运行本脚本确认。" -ForegroundColor Green
    exit 0
}

Write-Host @"

发现 $($problems.Count) 处带 Low 完整性标签的产物。
从这样的 exe 启动的进程会被压到 Low 完整性，写不了 %APPDATA%：
  游戏表现 = 建不出 logs\ shader_cache\，存档检查失败（启动页「(空间不足)」），
            「以管理员身份运行」同样无效。
修复（管理员 PowerShell）：
  icacls "$Path" /setintegritylevel "(OI)(CI)Medium" /T /C
或让本脚本代劳：
  .\tools\export_check\check_artifacts.ps1 -Fix
规避根因：不要用带 Low 标签的目录做导出目录（先用 -Fix 修好目录再导出）。
"@ -ForegroundColor Yellow

exit 1
