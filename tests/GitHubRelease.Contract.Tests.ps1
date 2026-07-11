BeforeAll {
    $contractHelperPath = Join-Path $PSScriptRoot 'helpers/ContractTestHelpers.ps1'
    $releaseHelperPath = Join-Path $PSScriptRoot 'helpers/ReleaseContractHelpers.ps1'
    . $contractHelperPath
    . $releaseHelperPath

    $script:RepoRoot = Get-RepoRoot -TestsRoot $PSScriptRoot
    $script:AssetFileNames = Get-ReleaseAssetFileNames -RepoRoot $RepoRoot
    $script:WorkflowContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseWorkflowRelativePath)
    $script:MetadataScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseMetadataScriptRelativePath)
    $script:ZipScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseZipScriptRelativePath)
    $script:ZipPythonContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseZipPythonRelativePath)
    $script:ReleaseScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseScriptRelativePath)
}

Describe 'release asset contract' {
    It 'should list ftp_func.ps1, the root xlsm workbook, and ip_check.ps1' {
        $rootXlsmNames = @(
            Get-ChildItem -LiteralPath $RepoRoot -Filter '*.xlsm' |
                Where-Object { $_.Name -like 'FTP*' } |
                Select-Object -ExpandProperty Name
        )
        $rootXlsmNames.Count | Should -Be 1

        $script:AssetFileNames | Should -Be @(
            'ftp_func.ps1',
            $rootXlsmNames[0],
            'ip_check.ps1'
        )
    }

    It 'should resolve each listed release asset under the repository root' {
        foreach ($assetFileName in $script:AssetFileNames) {
            $fullPath = Join-Path $RepoRoot $assetFileName
            Test-Path -LiteralPath $fullPath | Should -Be $true -Because "$assetFileName must exist for release packaging"
        }
    }
}

Describe 'release script wiring contract' {
    It 'should trigger on push to main with contents write' {
        $script:WorkflowContent | Should -Match '(?m)^\s+push:\s*$'
        $script:WorkflowContent | Should -Match '(?m)^\s+branches:\s*$'
        $script:WorkflowContent | Should -Match '(?m)^\s+-\s+main\s*$'
        $script:WorkflowContent | Should -Match '(?m)^\s+contents:\s+write\s*$'
    }

    It 'should resolve metadata through the shared metadata script using Asia/Tokyo date' {
        $escaped = [regex]::Escape((Get-ReleaseMetadataScriptRelativePath))
        $script:WorkflowContent | Should -Match $escaped
        $script:MetadataScriptContent | Should -Match 'TZ=Asia/Tokyo\s+date'
        $script:MetadataScriptContent | Should -Match '\+%Y_%m_%d'
        $script:MetadataScriptContent | Should -Match 'RELEASE_TITLE="ver \$\{DATE_TAG\}"'
        $script:MetadataScriptContent | Should -Match 'ZIP_PATH="\$\{RUNNER_TEMP\}/\$\{ZIP_NAME\}"'
        $script:MetadataScriptContent | Should -Match ([regex]::Escape((Get-ReleaseAssetsRelativePath)))
    }

    It 'should create the zip through the shared zip scripts' {
        $escapedSh = [regex]::Escape((Get-ReleaseZipScriptRelativePath))
        $script:WorkflowContent | Should -Match $escapedSh
        $script:ZipScriptContent | Should -Match 'create-release-zip\.py'
        $script:ZipPythonContent | Should -Match 'zipfile'
        $script:ZipPythonContent | Should -Match 'unzip'
    }

    It 'should invoke createOrUpdateRelease from the shared node script' {
        $script:WorkflowContent | Should -Match 'createOrUpdateRelease'
        $script:WorkflowContent | Should -Match 'create-or-update-release\.js'
        $script:ReleaseScriptContent | Should -Match 'getReleaseByTag\('
        $script:ReleaseScriptContent | Should -Match 'createRelease\('
        $script:ReleaseScriptContent | Should -Match 'updateRelease\('
        $script:ReleaseScriptContent | Should -Match 'error\.status\s*!==\s*404'
        $script:ReleaseScriptContent | Should -Match 'deleteReleaseAsset\('
        $script:ReleaseScriptContent | Should -Match 'uploadReleaseAsset\('
    }

    It 'should enable generate_release_notes only on createRelease' {
        $script:ReleaseScriptContent | Should -Match '(?s)createRelease\(\{[^}]*generate_release_notes:\s*true'
        if ($script:ReleaseScriptContent -match '(?s)updateRelease\(\{([^}]*)\}') {
            $Matches[1] | Should -Not -Match 'generate_release_notes'
        }
        else {
            throw 'updateRelease call not found'
        }
    }
}
