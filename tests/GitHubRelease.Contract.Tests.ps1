BeforeAll {
    $contractHelperPath = Join-Path $PSScriptRoot 'helpers/ContractTestHelpers.ps1'
    $releaseHelperPath = Join-Path $PSScriptRoot 'helpers/ReleaseContractHelpers.ps1'
    . $contractHelperPath
    . $releaseHelperPath

    $script:ForbiddenGenerateReleaseNotesKeyPattern = '(["'']?)generate_release_notes\1\s*:'
    $script:ForbiddenMaxCompletionTokensKeyPattern = '(["'']?)max-completion-tokens\1\s*:'
    $script:ForbiddenMaxCompletionTokensOptionPattern = '(?<![\w-])--max-completion-tokens(?![\w-])'

    function script:Get-ReleaseContractScanText {
        param(
            [Parameter(Mandatory)]
            [string]$Content
        )

        $builder = [System.Text.StringBuilder]::new()
        $i = 0
        $length = $Content.Length

        while ($i -lt $length) {
            $ch = $Content[$i]

            if ($ch -eq '/' -and ($i + 1) -lt $length -and $Content[$i + 1] -eq '*') {
                $i += 2
                while (($i + 1) -lt $length -and -not ($Content[$i] -eq '*' -and $Content[$i + 1] -eq '/')) {
                    $i++
                }
                if (($i + 1) -lt $length) {
                    $i += 2
                }
                else {
                    $i = $length
                }
                [void]$builder.Append(' ')
                continue
            }

            if ($ch -eq '/' -and ($i + 1) -lt $length -and $Content[$i + 1] -eq '/') {
                while ($i -lt $length -and $Content[$i] -ne "`n") {
                    $i++
                }
                continue
            }

            if ($ch -eq '#') {
                while ($i -lt $length -and $Content[$i] -ne "`n") {
                    $i++
                }
                continue
            }

            if ($ch -eq '"' -or $ch -eq "'") {
                $quote = $ch
                $start = $i
                $i++
                while ($i -lt $length -and $Content[$i] -ne $quote) {
                    if ($Content[$i] -eq '\' -and ($i + 1) -lt $length) {
                        $i += 2
                        continue
                    }
                    $i++
                }
                if ($i -lt $length) {
                    $i++
                }

                $j = $i
                while ($j -lt $length -and [char]::IsWhiteSpace($Content[$j]) -and $Content[$j] -ne "`n") {
                    $j++
                }
                if ($j -lt $length -and $Content[$j] -eq ':') {
                    [void]$builder.Append($Content.Substring($start, $i - $start))
                }
                else {
                    [void]$builder.Append(' ')
                }
                continue
            }

            [void]$builder.Append($ch)
            $i++
        }

        return $builder.ToString()
    }

    function script:Test-ForbiddenGenerateReleaseNotesKeyUsage {
        param(
            [Parameter(Mandatory)]
            [string]$Content
        )

        $scanText = Get-ReleaseContractScanText -Content $Content
        return [bool]($scanText -match $script:ForbiddenGenerateReleaseNotesKeyPattern)
    }

    function script:Test-ForbiddenMaxCompletionTokensKeyUsage {
        param(
            [Parameter(Mandatory)]
            [string]$Content
        )

        $scanText = Get-ReleaseContractScanText -Content $Content
        if ($scanText -match $script:ForbiddenMaxCompletionTokensKeyPattern) {
            return $true
        }
        return [bool]($scanText -match $script:ForbiddenMaxCompletionTokensOptionPattern)
    }

    $script:RepoRoot = Get-RepoRoot -TestsRoot $PSScriptRoot
    $script:AssetFileNames = Get-ReleaseAssetFileNames -RepoRoot $RepoRoot
    $script:WorkflowContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseWorkflowRelativePath)
    $script:MetadataScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseMetadataScriptRelativePath)
    $script:ZipScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseZipScriptRelativePath)
    $script:ZipPythonContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseZipPythonRelativePath)
    $script:BodyScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseBodyScriptRelativePath)
    $script:MergeScriptContent = Get-RepoFileContent -RepoRoot $RepoRoot -RelativePath (Get-ReleaseMergeScriptRelativePath)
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

    It 'should generate the Japanese release body from the commit diff' {
        $escapedBody = [regex]::Escape((Get-ReleaseBodyScriptRelativePath))
        $script:WorkflowContent | Should -Match $escapedBody
        $script:WorkflowContent | Should -Match 'fetch-depth:\s*0'
        $script:BodyScriptContent | Should -Match 'git describe --tags --abbrev=0 --exclude'
        $script:BodyScriptContent | Should -Match 'git log --no-merges'
        $script:BodyScriptContent | Should -Match 'core\.quotePath=false'
        $script:BodyScriptContent | Should -Match '## 改修内容'
        $script:BodyScriptContent | Should -Match '## 変更ファイル'
    }

    It 'should invoke createOrUpdateRelease from the shared node script' {
        $script:WorkflowContent | Should -Match 'createOrUpdateRelease'
        $script:WorkflowContent | Should -Match 'create-or-update-release\.js'
        $script:WorkflowContent | Should -Match 'RELEASE_BODY_PATH:'
        $script:WorkflowContent | Should -Match 'PREVIOUS_TAG:'
        $script:ReleaseScriptContent | Should -Match 'getReleaseByTag\('
        $script:ReleaseScriptContent | Should -Match 'createRelease\('
        $script:ReleaseScriptContent | Should -Match 'updateRelease\('
        $script:ReleaseScriptContent | Should -Match 'error\.status\s*!==\s*404'
        $script:ReleaseScriptContent | Should -Match 'deleteReleaseAsset\('
        $script:ReleaseScriptContent | Should -Match 'uploadReleaseAsset\('
    }

    It 'should prepend the summary to the auto-generated notes on both paths' {
        $script:ReleaseScriptContent | Should -Match 'generateReleaseNotes\('
        $script:ReleaseScriptContent | Should -Match 'RELEASE_BODY_PATH'
        $script:ReleaseScriptContent | Should -Match '(?s)createRelease\(\{[^}]*body,'
        $script:ReleaseScriptContent | Should -Match '(?s)updateRelease\(\{[^}]*body,'
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $script:ReleaseScriptContent |
            Should -Be $false
    }

    It 'should move the date tag to HEAD on the same-day update path' {
        $script:ReleaseScriptContent | Should -Match 'git\.updateRef\('
        $script:ReleaseScriptContent | Should -Match 'ref:\s*`tags/'
        $script:ReleaseScriptContent | Should -Match 'force:\s*true'
    }

    It 'should attempt a best-effort AI overview with deterministic fallback' {
        # Free-tier GitHub Models via the built-in token, never failing the run.
        $script:WorkflowContent | Should -Match '(?m)^\s+models:\s+read\s*$'
        $script:WorkflowContent | Should -Match 'actions/ai-inference@'
        $script:WorkflowContent | Should -Match 'openai/gpt-4o-mini'
        # ai-inference@v1 reads 'max-tokens', not 'max-completion-tokens'.
        $script:WorkflowContent | Should -Match '(?m)^\s+max-tokens:'
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $script:WorkflowContent |
            Should -Be $false
        $script:WorkflowContent | Should -Match 'continue-on-error:\s*true'
        $script:WorkflowContent | Should -Match "steps\.body\.outputs\.prev_tag != ''"
        $escapedMerge = [regex]::Escape((Get-ReleaseMergeScriptRelativePath))
        $script:WorkflowContent | Should -Match $escapedMerge
        # The merge is additive and must fall back to the deterministic body.
        $script:BodyScriptContent | Should -Match 'digest_path'
        $script:MergeScriptContent | Should -Match 'AI_OK'
        $script:MergeScriptContent | Should -Match 'keep_deterministic'
        $script:MergeScriptContent | Should -Match '## 概要'
    }

    It 'should be hardened for public-repo use' {
        # Every third-party action is pinned to a full commit SHA (40 hex),
        # never a mutable tag.
        $script:WorkflowContent | Should -Match 'uses:\s*actions/checkout@[0-9a-f]{40}'
        $script:WorkflowContent | Should -Match 'uses:\s*actions/ai-inference@[0-9a-f]{40}'
        $script:WorkflowContent | Should -Match 'uses:\s*actions/github-script@[0-9a-f]{40}'
        $script:WorkflowContent | Should -Not -Match 'uses:\s*actions/[^@\s]+@v\d'
        # Checkout does not persist credentials in the local git config.
        $script:WorkflowContent | Should -Match 'persist-credentials:\s*false'
        # Release runs are serialized without cancelling an in-progress run.
        $script:WorkflowContent | Should -Match '(?m)^concurrency:'
        $script:WorkflowContent | Should -Match 'cancel-in-progress:\s*false'
    }
}

Describe 'forbidden release setting key contract' {
    It 'should ignore generate_release_notes mentioned only in line comments' {
        $commentOnly = @"
// update paths identical — the update endpoint has no generate_release_notes
const body = notes;
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $commentOnly | Should -Be $false
    }

    It 'should ignore generate_release_notes with a colon inside a line comment' {
        $commentWithColon = @"
// documented: generate_release_notes: true is not used
const body = notes;
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $commentWithColon | Should -Be $false
    }

    It 'should ignore generate_release_notes inside a block comment' {
        $blockComment = @"
/* generate_release_notes: true is forbidden */
const body = notes;
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $blockComment | Should -Be $false
    }

    It 'should ignore generate_release_notes inside an explanation string' {
        $explanation = @"
const explanation = "generate_release_notes: true is not used";
const body = notes;
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $explanation | Should -Be $false
    }

    It 'should reject generate_release_notes used as a createRelease option key' {
        $optionKey = @"
await octokit.rest.repos.createRelease({
  generate_release_notes: true,
});
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $optionKey | Should -Be $true
    }

    It 'should reject quoted generate_release_notes used as a setting key' {
        $quotedKey = @"
await octokit.rest.repos.createRelease({
  "generate_release_notes": true,
});
"@
        Test-ForbiddenGenerateReleaseNotesKeyUsage -Content $quotedKey | Should -Be $true
    }

    It 'should ignore max-completion-tokens mentioned only in line comments' {
        $commentOnly = @"
# ai-inference@v1 reads 'max-tokens' (max-completion-tokens exists only
# on the OpenAI Responses API)
          max-tokens: 1000
"@
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $commentOnly | Should -Be $false
    }

    It 'should ignore max-completion-tokens with a colon inside a line comment' {
        $commentWithColon = @"
# documented: max-completion-tokens: 1000 is not used
          max-tokens: 1000
"@
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $commentWithColon | Should -Be $false
    }

    It 'should ignore max-completion-tokens inside a trailing comment' {
        $trailingComment = 'inference --model gpt # --max-completion-tokens is forbidden'
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $trailingComment | Should -Be $false
    }

    It 'should ignore max-completion-tokens inside an explanation string' {
        $explanation = @"
const note = "max-completion-tokens: 1000 is not used";
with:
  max-tokens: 1000
"@
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $explanation | Should -Be $false
    }

    It 'should reject max-completion-tokens used as a workflow input key' {
        $optionKey = @"
        with:
          max-completion-tokens: 1000
"@
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $optionKey | Should -Be $true
    }

    It 'should reject quoted max-completion-tokens used as a setting key' {
        $quotedKey = @"
        with:
          "max-completion-tokens": 1000
"@
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $quotedKey | Should -Be $true
    }

    It 'should reject max-completion-tokens used as a CLI option' {
        $cliOption = 'inference --max-completion-tokens 1000 --model gpt'
        Test-ForbiddenMaxCompletionTokensKeyUsage -Content $cliOption | Should -Be $true
    }
}
