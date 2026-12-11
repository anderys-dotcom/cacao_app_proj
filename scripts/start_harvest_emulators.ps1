param([switch]$ExportOnly)
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$outputDir = Join-Path $projectRoot '.dart_tool/harvest_emulator'
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
$source = Get-Content -LiteralPath (Join-Path $projectRoot 'firestore.rules') -Raw
$cleanup = @'
    // Local harvest emulator cleanup only. This file is never deployed.
    match /harvestRecords/{recordId} {
      allow delete: if isAdmin() && recordId.matches('^seed_[0-9]{4}_(0[1-9]|1[0-2])$');
    }
    match /activityLogs/{entryId} {
      allow delete: if isAdmin() && entryId.matches('^harvest_seed_[0-9]{4}_(0[1-9]|1[0-2])$');
    }
    match /forecasts/{monthId} {
      allow delete: if isAdmin() && monthId in ['2027-01', '2027-02', '2027-03'];
    }
'@
$endPattern = '(?s)\r?\n  }\r?\n}\s*$'
if ($source -notmatch $endPattern) { throw 'Could not locate rules file ending.' }
$rules = [regex]::Replace($source, $endPattern, [System.Text.RegularExpressions.MatchEvaluator]{
  param($match)
  "`n$cleanup`n  }`n}"
})
$rulesPath = Join-Path $outputDir 'firestore.rules'
Set-Content -LiteralPath $rulesPath -Value $rules -Encoding utf8
$configuration = @{
  emulators = @{ auth = @{ port = 9099 }; firestore = @{ port = 8080 }; ui = @{ enabled = $false } }
  firestore = @{ rules = $rulesPath; database = '(default)' }
} | ConvertTo-Json -Depth 6
$configPath = Join-Path $outputDir 'firebase.json'
Set-Content -LiteralPath $configPath -Value $configuration -Encoding utf8
if (-not $ExportOnly) {
  firebase emulators:start --only auth,firestore --project demo-cacao-harvest --config $configPath
}
