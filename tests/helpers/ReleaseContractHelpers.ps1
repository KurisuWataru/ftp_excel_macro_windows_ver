$script:ReleaseAssetsRelativePath = '.github/release-assets.txt'
$script:ReleaseWorkflowRelativePath = '.github/workflows/release.yml'
$script:ReleaseMetadataScriptRelativePath = '.github/scripts/resolve-release-metadata.sh'
$script:ReleaseZipScriptRelativePath = '.github/scripts/create-release-zip.sh'
$script:ReleaseZipPythonRelativePath = '.github/scripts/create-release-zip.py'
$script:ReleaseBodyScriptRelativePath = '.github/scripts/generate-release-body.sh'
$script:ReleaseMergeScriptRelativePath = '.github/scripts/merge-ai-summary.sh'
$script:ReleaseScriptRelativePath = '.github/scripts/create-or-update-release.js'

function Get-ReleaseAssetsRelativePath {
    return $script:ReleaseAssetsRelativePath
}

function Get-ReleaseWorkflowRelativePath {
    return $script:ReleaseWorkflowRelativePath
}

function Get-ReleaseMetadataScriptRelativePath {
    return $script:ReleaseMetadataScriptRelativePath
}

function Get-ReleaseZipScriptRelativePath {
    return $script:ReleaseZipScriptRelativePath
}

function Get-ReleaseZipPythonRelativePath {
    return $script:ReleaseZipPythonRelativePath
}

function Get-ReleaseBodyScriptRelativePath {
    return $script:ReleaseBodyScriptRelativePath
}

function Get-ReleaseMergeScriptRelativePath {
    return $script:ReleaseMergeScriptRelativePath
}

function Get-ReleaseScriptRelativePath {
    return $script:ReleaseScriptRelativePath
}

function Get-ReleaseAssetFileNames {
    param(
        [Parameter(Mandatory)]
        [string]$RepoRoot
    )

    $assetsPath = Join-Path $RepoRoot (Get-ReleaseAssetsRelativePath)
    if (-not (Test-Path -LiteralPath $assetsPath)) {
        throw "Required file not found: $(Get-ReleaseAssetsRelativePath)"
    }

    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($line in Get-Content -LiteralPath $assetsPath -Encoding UTF8) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed)) {
            continue
        }
        if ($trimmed.StartsWith('#')) {
            continue
        }
        $names.Add($trimmed)
    }

    if ($names.Count -eq 0) {
        throw "No release assets listed in $(Get-ReleaseAssetsRelativePath)"
    }

    return $names.ToArray()
}
