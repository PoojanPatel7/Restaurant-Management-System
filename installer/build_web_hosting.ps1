<#
.SYNOPSIS
  Packages the static Dawatos hosted guest web menu (web_guest/) into a
  ready-to-upload folder and ZIP archive for Netlify Drop, Cloudflare Pages,
  Vercel, or cPanel/Apache hosting.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\installer\build_web_hosting.ps1
  powershell -ExecutionPolicy Bypass -File .\installer\build_web_hosting.ps1 -ApiBaseUrl "https://your-api.onrender.com"
#>
param(
  [string]$ApiBaseUrl = "",
  [string]$RestaurantSlug = "",
  [string]$BrandName = "",
  [string]$OutputDir = ""
)

$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$srcDir = Join-Path $repoRoot "web_guest"
if (-not (Test-Path $srcDir)) {
  throw "Source directory not found: $srcDir"
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
  $OutputDir = Join-Path $repoRoot "build\web_hosting"
}

$bundleName = "dawatos-web-menu"
$stageDir = Join-Path $OutputDir $bundleName
$zipPath = Join-Path $OutputDir "$bundleName.zip"
$guidePath = Join-Path $OutputDir "UPLOAD_INSTRUCTIONS.txt"

Write-Host "==> Validating web_guest JS syntax & strict CSP..."
if (Get-Command node -ErrorAction SilentlyContinue) {
  foreach ($jsFile in @("theme-init.js", "qr.js", "app.js")) {
    node --check (Join-Path $srcDir $jsFile)
    if ($LASTEXITCODE -ne 0) {
      throw "JavaScript syntax check failed for $jsFile"
    }
  }
}

$indexHtml = Get-Content (Join-Path $srcDir "index.html") -Raw -Encoding UTF8
if ($indexHtml -match "\son\w+\s*=" -or $indexHtml -match "\sstyle\s*=") {
  throw "CSP check failed: inline event handler or inline style found in web_guest/index.html"
}

Write-Host "==> Preparing upload bundle at $stageDir..."
if (Test-Path $stageDir) {
  Remove-Item -Recurse -Force $stageDir
}
if (Test-Path $zipPath) {
  Remove-Item -Force $zipPath
}
New-Item -ItemType Directory -Force -Path $stageDir | Out-Null

$coreFiles = @(
  "index.html",
  "styles.css",
  "app.js",
  "qr.js",
  "theme-init.js",
  "config.json",
  "_headers",
  "_redirects"
)

foreach ($file in $coreFiles) {
  $srcPath = Join-Path $srcDir $file
  if (-not (Test-Path $srcPath)) {
    throw "Missing required web_guest asset: $file"
  }
  Copy-Item -Path $srcPath -Destination (Join-Path $stageDir $file) -Force
}

# Apply optional config.json overrides for direct static upload
$cfgPath = Join-Path $stageDir "config.json"
$cfg = Get-Content $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not [string]::IsNullOrWhiteSpace($ApiBaseUrl)) {
  $cfg.apiBaseUrl = $ApiBaseUrl.Trim().TrimEnd("/")
}
if (-not [string]::IsNullOrWhiteSpace($RestaurantSlug)) {
  $cfg.restaurantSlug = $RestaurantSlug.Trim().ToLowerInvariant()
}
if (-not [string]::IsNullOrWhiteSpace($BrandName)) {
  $cfg.brandName = $BrandName.Trim()
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($cfgPath, (($cfg | ConvertTo-Json -Depth 5) + "`n"), $utf8NoBom)

# Add Vercel SPA/rewrite config for Vercel deployments (ignored by Netlify/Cloudflare/Apache)
$vercelJson = @"
{
  "rewrites": [
    { "source": "/guest-assets/:asset", "destination": "/:asset" },
    { "source": "/r/:slug/t/:code", "destination": "/index.html" }
  ]
}
"@
[System.IO.File]::WriteAllText((Join-Path $stageDir "vercel.json"), $vercelJson, $utf8NoBom)

# Add Apache/cPanel .htaccess for shared hosting (ignored by Netlify/Cloudflare/Vercel)
$htaccess = @"
Options -Indexes
<IfModule mod_rewrite.c>
  RewriteEngine On
  RewriteRule ^guest-assets/(.+)$ /$1 [L]
  RewriteRule ^r/[^/]+/t/[^/]+/?$ /index.html [L]
</IfModule>
<IfModule mod_headers.c>
  Header set X-Frame-Options "DENY"
  Header set X-Content-Type-Options "nosniff"
  Header set Referrer-Policy "no-referrer"
  Header set Content-Security-Policy "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data: https:; connect-src 'self' https: wss:; base-uri 'none'; form-action 'self'; frame-ancestors 'none'; object-src 'none'"
</IfModule>
"@
[System.IO.File]::WriteAllText((Join-Path $stageDir ".htaccess"), $htaccess, $utf8NoBom)

Write-Host "==> Creating ZIP archive: $zipPath"
Compress-Archive -Path (Join-Path $stageDir "*") -DestinationPath $zipPath -Force

# Ensure dotfiles (.htaccess) are also present inside the ZIP archive
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Update)
try {
  $hasHtaccess = $false
  foreach ($entry in $zip.Entries) {
    if ($entry.FullName -eq ".htaccess") {
      $hasHtaccess = $true
      break
    }
  }
  if (-not $hasHtaccess) {
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
      $zip,
      (Join-Path $stageDir ".htaccess"),
      ".htaccess"
    ) | Out-Null
  }
} finally {
  $zip.Dispose()
}

$guideText = @"
Dawatos Hosted Web Menu — Upload Guide
======================================

Upload Folder: $stageDir
Upload ZIP   : $zipPath

1. Set Your Live Backend API URL (IMPORTANT for static hosting!)
   Open config.json inside the folder (or re-run this script with -ApiBaseUrl):
     powershell -ExecutionPolicy Bypass -File .\installer\build_web_hosting.ps1 -ApiBaseUrl "https://YOUR-BACKEND-URL"
   Set "apiBaseUrl" to your FastAPI backend URL (e.g. https://your-service.onrender.com or https://api.yourdomain.in).
   Leave "apiBaseUrl" as "" ONLY if this folder is served on the same domain as your FastAPI backend.

2. Upload to Any Hosting Provider:
   - Netlify Drop (https://app.netlify.com/drop):
     Drag and drop the folder '$bundleName' directly onto Netlify Drop.
   - Cloudflare Pages (Direct Upload):
     Upload either the folder '$bundleName' or '$bundleName.zip'.
   - cPanel / Hostinger / Shared Hosting:
     Upload and extract '$bundleName.zip' into public_html/ (includes .htaccess).
   - Vercel:
     Deploy '$bundleName' (includes vercel.json).

3. Link Your New Hosted URL in Dawatos PC App:
   Open Dawatos -> Resto Profile -> Custom Hosted Menu URL -> paste your live https:// URL -> Save.
   Your Table QR codes in QR Studio & PDFs will automatically point to your new hosted web menu.
"@
[System.IO.File]::WriteAllText($guidePath, $guideText, $utf8NoBom)

$zipSizeKb = [math]::Round(((Get-Item $zipPath).Length / 1KB), 1)
Write-Host "==> DONE!"
Write-Host "    Folder : $stageDir"
Write-Host "    ZIP    : $zipPath ($zipSizeKb KB)"
Write-Host "    Guide  : $guidePath"
