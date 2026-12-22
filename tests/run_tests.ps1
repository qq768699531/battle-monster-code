param(
	[string[]]$Tests,
	[string]$TestName = "",
	[switch]$List,
	[switch]$Full,
	[switch]$NativeLogic,
	[string]$Godot = "",
	[int]$TimeoutSec = 0
)

# 测试预算：单项 ≤ 100ms。实测见 .tmp/test_times.csv 的测量方式（逐项单跑减去约 430ms 固定开销）。
# 超预算的测试直接删掉，不要改成"只跑一次"或调小并行来掩盖。
#
# 结束策略（2026-11-30 改）：
#   1. 默认 -TimeoutSec 0 = **不按墙钟杀进程**。旧默认 180s 会在慢用例上整段砍掉，
#      表现为「GUT 每次都 TIMEOUT」，而且被砍的进程没清干净，下一次更慢。
#   2. 改成「出错即退」：盯 GUT 输出，出现用例失败／GUT 内部错误／脚本错误／崩溃就
#      立刻结束整个进程树并返回非 0，不再陪剩下的用例跑完。
#   3. 仍要墙钟兜底时显式传 -TimeoutSec <秒>（0 以外的值保持旧行为）。
$ErrorActionPreference = "Stop"
# cmd / powershell -File 会把 `-Tests a,b` 当一整个字符串传进来：这里统一按逗号拆开。
if ($Tests) {
	$Tests = @($Tests | ForEach-Object { $_ -split ',' } | Where-Object { $_ -ne '' })
}
$project = Split-Path -Parent $PSScriptRoot
$unit = Join-Path $PSScriptRoot "unit"

if ($List) {
	Get-ChildItem $unit -Filter "test_*.gd" | ForEach-Object { $_.BaseName } | Sort-Object
	exit 0
}

if (-not $Godot) {
	foreach ($candidate in @("godot_console", "godot")) {
		if (Get-Command $candidate -ErrorAction SilentlyContinue) {
			$Godot = $candidate
			break
		}
	}
}
if (-not $Godot) {
	throw "找不到 Godot 可执行文件；用 -Godot 指定路径。"
}

$gutArgs = @("--path", $project, "-s", "addons/gut/gut_cmdln.gd", "-gexit", "-gdisable_colors")
if ($NativeLogic) {
	$gutArgs += "-gpre_run_script=res://tests/native_logic/select_cases.gd"
}
if ($Tests -and $Tests.Count -gt 0) {
	foreach ($test in $Tests) {
		if ($test -notmatch '^test_[a-z0-9_]+$') {
			throw "只接受 test_xxx 形式的文件名（实际收到 '$test'）。"
		}
	}
	$targets = ($Tests | ForEach-Object { "res://tests/unit/$_.gd" }) -join ","
	$gutArgs += @("-gdir=", "-gtest=$targets")
	Write-Host "=== $($Tests -join ', ')（一次启动）==="
} else {
	$gutArgs += @("-gdir=res://tests/unit")
	Write-Host "=== 全部用例（单项 ≤ 100ms）==="
}
if ($TestName) {
	if (-not $Tests -or $Tests.Count -ne 1) {
		throw "-TestName 需要配合一个 -Tests 文件名。"
	}
	$gutArgs += "-gunit_test_name=$TestName"
}

# 一出现就结束整轮：用例失败、GUT 内部错误、脚本错误、脚本加载失败、引擎崩溃。
# 只匹配行首带标记的行，避免 `print()` 或 push_error 的正文里出现同名字样时误杀。
$fatalPatterns = @(
	@{ Name = "用例失败"; Pattern = '(?m)^\s*\[Failed\]' },
	@{ Name = "GUT 内部错误"; Pattern = '(?m)^\s*\[GUT ERROR\]' },
	@{ Name = "脚本错误"; Pattern = '(?m)^SCRIPT ERROR:' },
	@{ Name = "脚本加载失败"; Pattern = '(?m)^\s*(Failed to load script|Ignoring script)' },
	@{ Name = "引擎崩溃"; Pattern = '(?m)(handle_crash|Program crashed with signal|CrashHandlerException|Segmentation fault)' }
)

$outFile = Join-Path ([System.IO.Path]::GetTempPath()) ("gut-" + [guid]::NewGuid().ToString("N") + ".log")
$errFile = "$outFile.err"
$script:killedPids = @()

function Read-LogText([string]$path) {
	# 日志是 Godot 写的 UTF-8；PowerShell 5.1 默认按 ANSI 读会导致中文乱码。
	$raw = [string](Get-Content $path -Raw -Encoding UTF8 -ErrorAction Stop)
	# GUT 的终端打印器会给用例名套 ESC[0m，不剥掉会导致行首匹配失效。
	return [regex]::Replace($raw, "\x1b\[[0-9;]*[A-Za-z]", "")
}

# Godot 的 `godot_console` 启动器会再拉起真正的游戏进程：只 Stop-Process 父进程会留下
# 孤儿 Godot，下一次跑就抢 user:// 日志与窗口。这里按 ParentProcessId 递归整棵树。
# 不调 taskkill：`taskkill ... 2>&1 | Out-Null` 在沙箱里建不了管道，命令根本没执行。
function Stop-ProcessTree([int]$treeRoot) {
	$script:killedPids += $treeRoot
	if (Get-Command Get-CimInstance -ErrorAction SilentlyContinue) {
		$children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$treeRoot" -ErrorAction SilentlyContinue)
		foreach ($child in $children) {
			Stop-ProcessTree ([int]$child.ProcessId)
		}
	}
	Stop-Process -Id $treeRoot -Force -ErrorAction SilentlyContinue
}

# 杀掉后等进程真的消失：Godot 退出要 1 秒左右，残留进程会锁住 user:// 日志，
# 下一次跑就报 “Failed to open user://logs/...”。最多等 3 秒，留残也照实说出来。
function Wait-ProcessGone([int[]]$ids, [int]$milliseconds = 3000) {
	$deadline = [DateTime]::Now.AddMilliseconds($milliseconds)
	while ([DateTime]::Now -lt $deadline) {
		$alive = @($ids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
		if ($alive.Count -eq 0) { return $true }
		Start-Sleep -Milliseconds 100
	}
	return $false
}

# 从整段日志里找最后一次出现的某类行（当前用例文件名／用例名）与命中的那一行。
function Get-LastLine([string]$text, [string]$pattern) {
	$found = ""
	foreach ($line in ($text -split "\r?\n")) {
		if ($line -match $pattern) { $found = $line.Trim() }
	}
	return $found
}

function Get-LineAt([string]$text, [int]$index) {
	if ($index -lt 0) { return "" }
	$start = $text.LastIndexOf("`n", [Math]::Min($index, $text.Length - 1))
	$end = $text.IndexOf("`n", [Math]::Min($index, $text.Length - 1))
	if ($start -lt 0) { $start = 0 } else { $start += 1 }
	if ($end -lt 0) { $end = $text.Length }
	return $text.Substring($start, $end - $start).Trim()
}

# 失败时把日志尾巴打出来：旧版本超时路径什么都打不出来（stdout 还在缓冲），
# 只留一句 TIMEOUT，看不到卡在哪个用例。
function Show-Tail([string]$text, [int]$count = 40) {
	$lines = @($text -split "\r?\n" | Where-Object { $_ -notmatch '^\s*$' })
	if ($lines.Count -eq 0) {
		Write-Host "（日志是空的：Godot 很可能还没画出第一帧就退了）"
		return
	}
	$from = [Math]::Max(0, $lines.Count - $count)
	Write-Host ($lines[$from..($lines.Count - 1)] -join "`n")
}

# 打出命中行前后几行：这才是失败现场（用例名、上一条断言）。
function Show-Context([string]$text, [int]$index, [int]$before = 8, [int]$after = 2) {
	$head = $text.Substring(0, [Math]::Min([Math]::Max($index, 0), $text.Length))
	$lineAt = ($head -split "\r?\n").Count - 1
	$lines = @($text -split "\r?\n")
	$from = [Math]::Max(0, $lineAt - $before)
	$to = [Math]::Min($lines.Count - 1, $lineAt + $after)
	$slice = @($lines[$from..$to] | Where-Object { $_ -notmatch '^\s*$' })
	Write-Host ($slice -join "`n")
}

$process = Start-Process -FilePath $Godot -ArgumentList $gutArgs -NoNewWindow -PassThru `
	-RedirectStandardOutput $outFile -RedirectStandardError $errFile
$clock = [Diagnostics.Stopwatch]::StartNew()
$fatalName = $null
$fatalLine = ""
$fatalContext = ""
$fatalOffset = -1
$timedOut = $false

try {
	while (-not $process.HasExited) {
		Start-Sleep -Milliseconds 300
		$watched = (Read-LogText $outFile) + "`n" + (Read-LogText $errFile)
		foreach ($fatal in $fatalPatterns) {
			$hit = [regex]::Match($watched, $fatal.Pattern)
			if ($hit.Success) {
				$fatalName = $fatal.Name
				$fatalLine = Get-LineAt $watched $hit.Index
				$fatalContext = $watched
				$fatalOffset = $hit.Index
				break
			}
		}
		if ($fatalName) { break }
		if ($TimeoutSec -gt 0 -and $clock.Elapsed.TotalSeconds -ge $TimeoutSec) {
			$timedOut = $true
			break
		}
	}
} finally {
	# 正常跑完 HasExited 已经是 true；出错退出、超时、Ctrl+C 都要把 Godot 进程树带走。
	if ($process -and -not $process.HasExited) {
		Stop-ProcessTree ([int]$process.Id)
	}
}

$gone = Wait-ProcessGone @($script:killedPids)
$text = Read-LogText $outFile
$errText = Read-LogText $errFile
if (-not $text) { $text = $errText }

function Report-FailureLogs {
	if ($errText -and $errText -ne $text) {
		Write-Host "--- stderr ---"
		Write-Host $errText
	}
	Write-Host "完整日志：$outFile"
	Write-Host "完整错误日志：$errFile"
}

if ($fatalName -or $timedOut) {
	if ($fatalOffset -ge 0) {
		$scope = $fatalContext.Substring(0, [Math]::Min($fatalOffset, $fatalContext.Length))
	} else {
		$scope = $fatalContext
	}
	$currentFile = Get-LastLine $scope '^res://tests/unit/\S+\.gd$'
	$currentTest = Get-LastLine $scope '^\* \S'
	if ($timedOut) {
		Write-Host "TIMEOUT: 测试超过 ${TimeoutSec}s 未退出，已结束测试进程树 PID=$($process.Id)"
	} else {
		Write-Host "FAIL FAST: 检测到$fatalName，已结束测试进程树 PID=$($process.Id)（不再跑剩余用例）"
		if ($currentFile) { Write-Host "当前用例：$currentFile $currentTest" }
		if ($fatalLine) { Write-Host "命中：$fatalLine" }
	}
	if (-not $gone) { Write-Host "警告：PID $($process.Id) 在 3 秒内没退干净，可能还占着 user:// 日志" }
	if ($fatalOffset -ge 0) {
		Write-Host "--- 失败现场 ---"
		Show-Context $fatalContext $fatalOffset
	} else {
		Write-Host "--- 最后输出 ---"
		Show-Tail $text 25
	}
	Report-FailureLogs
	exit 1
}

function Select-Summary([string]$raw) {
	$lines = @($raw -split "\r?\n")
	if ($lines.Count -eq 0) { return "" }
	$start = 0
	for ($i = 0; $i -lt $lines.Count; $i++) {
		if ($lines[$i] -match 'Run Summary') { $start = [Math]::Max(0, $i - 1); break }
	}
	$failed = @($lines | Where-Object { $_ -match '\[Failed\]' } | Select-Object -First 12)
	$tail = @($lines[$start..($lines.Count - 1)])
	return (@($failed) + $tail | Where-Object { $_ -notmatch '^\s*$' -and $_ -notmatch 'is now available' }) -join "`n"
}

if ($Full) { Write-Host $text } else { Write-Host (Select-Summary $text) }

$passing = [regex]::Match($text, 'Passing Tests\s+(none|\d+)')
$failing = [regex]::Match($text, 'Failing Tests\s+(none|\d+)')
if (-not $passing.Success) {
	if ($text -match 'Failed to load script|Ignoring script|Nothing was run') {
		Write-Host "FAILED: 脚本没有被 GUT 执行（见上方 Failed to load script / Nothing was run）"
	} else {
		Write-Host "FAILED: 没抓到 GUT 汇总行，无法确认用例真的跑过"
	}
	Report-FailureLogs
	exit 1
}
$passingCount = if ($passing.Groups[1].Value -eq 'none') { 0 } else { [int]$passing.Groups[1].Value }
$failingCount = if ($failing.Success -and $failing.Groups[1].Value -ne 'none') {
	[int]$failing.Groups[1].Value
} else {
	0
}
if ($failingCount -gt 0) {
	Write-Host "FAILED: $failingCount 个用例失败"
	Report-FailureLogs
	exit 1
}
if ($passingCount -le 0) {
	Write-Host "FAILED: 汇总行里没有通过用例"
	Report-FailureLogs
	exit 1
}
# Start-Process -PassThru 偶尔拿不到 ExitCode（拿到 $null），这时只信汇总行。
$code = $process.ExitCode
if ($null -ne $code -and $code -ne 0) {
	Write-Host "FAILED: Godot 退出码 $code"
	Report-FailureLogs
	exit 1
}
Remove-Item $outFile, $errFile -ErrorAction SilentlyContinue
$elapsed = [int]$clock.Elapsed.TotalSeconds
Write-Host "OK: $($(if ($Tests -and $Tests.Count -gt 0) { $Tests -join ', ' } else { 'tests/unit 全部' }))（${elapsed}s）"
exit 0
