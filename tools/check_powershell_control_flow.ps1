param([Parameter(Mandatory = $true)][string]$Path)

$ErrorActionPreference = 'Stop'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
	[System.IO.Path]::GetFullPath($Path), [ref]$tokens, [ref]$errors)
if ($errors.Count -gt 0) {
	foreach ($parseError in $errors) {
		[Console]::Error.WriteLine("$($parseError.Extent.StartLineNumber): $($parseError.Message)")
	}
	exit 2
}

$branches = @(
	'IfStatementAst', 'ForStatementAst', 'ForEachStatementAst', 'WhileStatementAst',
	'DoWhileStatementAst', 'DoUntilStatementAst', 'SwitchStatementAst', 'TryStatementAst',
	'TrapStatementAst'
)
$functionBoundaries = @('FunctionDefinitionAst', 'FunctionMemberAst', 'ScriptBlockExpressionAst')
$nodes = $ast.FindAll({
	param($node)
	$node.GetType().Name -in $branches -or $node.GetType().Name -eq 'TernaryExpressionAst'
}, $true)

foreach ($node in $nodes) {
	if ($node.GetType().Name -eq 'TernaryExpressionAst') {
		Write-Output "ternary|$($node.Extent.StartLineNumber)"
		continue
	}
	$depth = 1
	$parent = $node.Parent
	while ($null -ne $parent) {
		if ($parent.GetType().Name -in $functionBoundaries) {
			if ($depth -eq 4) {
				Write-Output "nesting|$($node.Extent.StartLineNumber)"
			}
			break
		}
		if ($parent.GetType().Name -in $branches) {
			$depth++
		}
		$parent = $parent.Parent
	}
}
