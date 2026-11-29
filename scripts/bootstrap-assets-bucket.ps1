# bootstrap-assets-bucket.ps1 - Applique au bucket applicatif existant les protections du
# module storage, hors Terraform.
#
# Pourquoi : une SCP du Learner Lab interdit s3:GetBucketObjectLockConfiguration, que le
# provider AWS appelle a chaque lecture d'un aws_s3_bucket. Des que le bucket existe, tout
# terraform plan echoue : le module storage est donc livre et teste, mais non instancie sur
# ce compte (enable_assets_bucket = false). Meme demarche que scripts/bootstrap-backend.ps1
# pour le bucket d'etat, lui aussi gere hors Terraform.
#
# Le script reproduit, dans le meme ordre que le module (modules/storage/main.tf) :
#   1. versioning Enabled
#   2. chiffrement par defaut AES256
#   3. blocage de l'acces public (4 protections)
#   4. ownership BucketOwnerEnforced (ACL desactivees)
#   5. policy DenyInsecureTransport (TLS obligatoire), apres le blocage d'acces public
# puis relit chaque configuration pour la verifier.
#
# Il ne cree ni ne supprime aucun bucket. Il est idempotent : le relancer reapplique les
# memes valeurs. Une operation refusee (par exemple par une SCP) n'est pas contournee : elle
# est signalee et le script se termine en echec.
#
# Usage : .\scripts\bootstrap-assets-bucket.ps1 [-Bucket <nom>] [-Region us-east-1]
# Sortie : 0 si les cinq mesures sont appliquees et verifiees, 1 sinon, 2 si le bucket est
#          introuvable.

param(
  [string]$Bucket = "cloud5-dev-assets-958052550307",
  [string]$Region = "us-east-1"
)

# Continue (et non Stop) : sous PowerShell 5.1, la sortie d'erreur d'aws.exe deviendrait
# sinon une exception ; le code de retour ($LASTEXITCODE) fait foi.
$ErrorActionPreference = "Continue"

$results = [ordered]@{}

function Invoke-Aws {
  param([string]$Label, [string[]]$Arguments)
  $output = & aws @Arguments --region $Region 2>&1 | Out-String
  if ($LASTEXITCODE -eq 0) {
    Write-Host "[OK]    $Label"
    $results[$Label] = "OK"
    return $output
  }
  $reason = "ECHEC (code $LASTEXITCODE)"
  if ($output -match "service control policy") { $reason = "REFUSE PAR UNE SCP" }
  elseif ($output -match "AccessDenied") { $reason = "ACCES REFUSE" }
  Write-Host "[ECHEC] $Label : $reason"
  Write-Host ($output.Trim())
  $results[$Label] = $reason
  return $null
}

# Fichier JSON temporaire en ASCII sans BOM, lu par aws via file://.
function New-JsonFile {
  param([string]$Name, [string]$Json)
  $path = Join-Path $env:TEMP $Name
  [System.IO.File]::WriteAllText($path, $Json, (New-Object System.Text.ASCIIEncoding))
  return "file://" + ($path -replace '\\', '/')
}

Write-Host "Bucket : $Bucket ($Region)"
& aws s3api head-bucket --bucket $Bucket --region $Region 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host "ERREUR : bucket introuvable ou inaccessible : $Bucket"
  exit 2
}

# 1. Versioning
Invoke-Aws "1. versioning" @("s3api", "put-bucket-versioning", "--bucket", $Bucket,
  "--versioning-configuration", "Status=Enabled") | Out-Null

# 2. Chiffrement au repos AES256
$enc = New-JsonFile "assets-enc.json" '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
Invoke-Aws "2. chiffrement AES256" @("s3api", "put-bucket-encryption", "--bucket", $Bucket,
  "--server-side-encryption-configuration", $enc) | Out-Null

# 3. Blocage de l'acces public
Invoke-Aws "3. blocage acces public" @("s3api", "put-public-access-block", "--bucket", $Bucket,
  "--public-access-block-configuration",
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true") | Out-Null

# 4. ACL desactivees
Invoke-Aws "4. ownership BucketOwnerEnforced" @("s3api", "put-bucket-ownership-controls", "--bucket", $Bucket,
  "--ownership-controls", "Rules=[{ObjectOwnership=BucketOwnerEnforced}]") | Out-Null

# 5. TLS obligatoire. Ce Deny ne rend pas le bucket public : compatible avec BlockPublicPolicy.
$arn = "arn:aws:s3:::$Bucket"
$policyJson = @"
{"Version":"2012-10-17","Statement":[{"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["$arn","$arn/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
"@
$policy = New-JsonFile "assets-policy.json" $policyJson.Trim()
Invoke-Aws "5. policy DenyInsecureTransport" @("s3api", "put-bucket-policy", "--bucket", $Bucket,
  "--policy", $policy) | Out-Null

# Verification par relecture
Write-Host ""
Write-Host "Verification :"
$checks = @(
  @("versioning", @("s3api", "get-bucket-versioning", "--bucket", $Bucket, "--query", "Status", "--output", "text"), "^Enabled$"),
  @("chiffrement", @("s3api", "get-bucket-encryption", "--bucket", $Bucket, "--query", "ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm", "--output", "text"), "^AES256$"),
  @("acces public", @("s3api", "get-public-access-block", "--bucket", $Bucket, "--query", "PublicAccessBlockConfiguration.[BlockPublicAcls,IgnorePublicAcls,BlockPublicPolicy,RestrictPublicBuckets]", "--output", "text"), "^True\s+True\s+True\s+True$"),
  @("ownership", @("s3api", "get-bucket-ownership-controls", "--bucket", $Bucket, "--query", "OwnershipControls.Rules[0].ObjectOwnership", "--output", "text"), "^BucketOwnerEnforced$"),
  @("policy TLS", @("s3api", "get-bucket-policy", "--bucket", $Bucket, "--query", "Policy", "--output", "text"), "DenyInsecureTransport")
)
foreach ($c in $checks) {
  $value = (Invoke-Aws "lecture $($c[0])" $c[1])
  if ($null -ne $value -and $value.Trim() -match $c[2]) {
    $results["verif $($c[0])"] = "OK"
    Write-Host "        $($c[0]) = $($value.Trim() -replace '\s+', ' ' | ForEach-Object { if ($_.Length -gt 60) { $_.Substring(0, 60) + '...' } else { $_ } })"
  }
  else {
    $results["verif $($c[0])"] = "NON CONFORME"
    Write-Host "[ECHEC] verification $($c[0]) : valeur inattendue"
  }
}

Write-Host ""
Write-Host "Bilan :"
$results.GetEnumerator() | ForEach-Object { Write-Host ("  {0,-36} {1}" -f $_.Key, $_.Value) }

if (@($results.Values | Where-Object { $_ -ne "OK" }).Count -gt 0) { exit 1 }
exit 0
