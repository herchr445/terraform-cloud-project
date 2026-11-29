param(
  [string]$Bucket = "cloud5-shared-tfstate-958052550307",
  [string]$Region = "us-east-1"
)
$ErrorActionPreference = "Stop"

Write-Host "Creation du bucket $Bucket dans $Region..."
aws s3api create-bucket --bucket $Bucket --region $Region

Write-Host "Activation du versioning..."
aws s3api put-bucket-versioning --bucket $Bucket `
  --versioning-configuration Status=Enabled

Write-Host "Activation du chiffrement par defaut (AES256)..."
$encPath = Join-Path $env:TEMP "tf-enc.json"
'{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}' |
  Set-Content -Path $encPath -Encoding ascii
aws s3api put-bucket-encryption --bucket $Bucket `
  --server-side-encryption-configuration "file://$($encPath -replace '\\','/')"

Write-Host "Blocage de tout acces public..."
aws s3api put-public-access-block --bucket $Bucket `
  --public-access-block-configuration "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

Write-Host "Termine."
