BeforeAll {
    $helperPath = Join-Path $PSScriptRoot 'helpers/ContractTestHelpers.ps1'
    . $helperPath

    $script:RepoRoot = Get-RepoRoot -TestsRoot $PSScriptRoot
    $script:VbaMainRelativePath = 'src/vba/main.bas'
    $script:VbaFuncRelativePath = 'src/vba/func.bas'
    $script:LegacyVbaMainRelativePath = 'main.bas'
    $script:LegacyVbaFuncRelativePath = 'func.bas'
    # Pre-move blob IDs from commit 54f798a (immutable; survive main merge).
    $script:ExpectedVbaMainBlob = '19152c972bf4567b03e1d543b8972261bf32078a'
    $script:ExpectedVbaFuncBlob = '2d05ffda0b0664455b0fabf14346f6b6952a4c66'
}

Describe 'repository layout contract for VBA sources' {
    It 'should place main.bas under src/vba' {
        $fullPath = Join-Path $RepoRoot $script:VbaMainRelativePath
        Test-Path -LiteralPath $fullPath | Should -Be $true
    }

    It 'should place func.bas under src/vba' {
        $fullPath = Join-Path $RepoRoot $script:VbaFuncRelativePath
        Test-Path -LiteralPath $fullPath | Should -Be $true
    }

    It 'should not leave main.bas at repository root' {
        $fullPath = Join-Path $RepoRoot $script:LegacyVbaMainRelativePath
        Test-Path -LiteralPath $fullPath | Should -Be $false
    }

    It 'should not leave func.bas at repository root' {
        $fullPath = Join-Path $RepoRoot $script:LegacyVbaFuncRelativePath
        Test-Path -LiteralPath $fullPath | Should -Be $false
    }

    It 'should keep main.bas content identical to the pre-move blob after the move' {
        $fullPath = Join-Path $RepoRoot $script:VbaMainRelativePath
        $currentHash = (& git -C $RepoRoot hash-object -- $fullPath).Trim()
        $currentHash | Should -Be $script:ExpectedVbaMainBlob
    }

    It 'should keep func.bas content identical to the pre-move blob after the move' {
        $fullPath = Join-Path $RepoRoot $script:VbaFuncRelativePath
        $currentHash = (& git -C $RepoRoot hash-object -- $fullPath).Trim()
        $currentHash | Should -Be $script:ExpectedVbaFuncBlob
    }
}
