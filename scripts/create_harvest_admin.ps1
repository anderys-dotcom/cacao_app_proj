param([string]$Email = 'harvest.admin@local.invalid')
$ErrorActionPreference = 'Stop'
$password = 'Harvest-' + [guid]::NewGuid().ToString('N').Substring(0, 16)
$signup = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-api-key' -ContentType 'application/json' -Body (@{
  email = $Email; password = $password; returnSecureToken = $true
} | ConvertTo-Json)
$uid = $signup.localId
$fields = @{
  name = @{ stringValue = 'Harvest Admin' }
  username = @{ stringValue = 'harvest_admin' }
  email = @{ stringValue = $Email }
  role = @{ stringValue = 'admin' }
  isActive = @{ booleanValue = $true }
  createdAt = @{ timestampValue = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ') }
}
$body = @{ fields = $fields } | ConvertTo-Json -Depth 8
$uri = "http://127.0.0.1:8080/v1/projects/demo-cacao-harvest/databases/(default)/documents/users/$uid"
Invoke-RestMethod -Method Patch -Uri $uri -Headers @{ Authorization = 'Bearer owner' } -ContentType 'application/json' -Body $body | Out-Null
Write-Output "Local emulator account: $Email"
Write-Output "Password: $password"
