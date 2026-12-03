# Build + sign the A-Life NPC Overhaul - Viewpoint sub-mod (ships inside the main Workshop item).
#   .\build.ps1            compile, jar, sign (needs the key in $KeyDir)
#   .\build.ps1 -KeyGen    make the signing key once, print the JavaModZBS line for the Steam profile
#   .\build.ps1 -NoSign    jar only (unsigned, ZombieBuddy will ask players to approve it)
param([switch]$KeyGen, [switch]$NoSign)
$ErrorActionPreference = 'Stop'

$Root     = Split-Path $PSScriptRoot      # Contents\mods\ALifeNPCOverhaulViewpoint
$SteamId  = '76561198218796747'          # Lebanon: must match the Workshop uploader
$KeyDir   = Join-Path $env:USERPROFILE '.signing'   # never inside the Workshop folder
$Mod      = Join-Path $Root '42'
$Src      = Join-Path $Mod 'src'
$JarDir   = Join-Path $Mod 'media\java\client'
$Jar      = Join-Path $JarDir 'ALifeNPCOverhaulViewpoint.jar'
$Signer   = Join-Path $PSScriptRoot 'ZbsSign.java'
$ZbJar    = 'C:\Steam\steamapps\workshop\content\108600\3619862853\mods\ZombieBuddy\libs\ZombieBuddy.jar'
$Out      = Join-Path $env:TEMP 'alife-viewpoint-build'

if ($KeyGen) { & java $Signer keygen $KeyDir; if ($LASTEXITCODE) { exit 1 }; exit 0 }

if (-not (Test-Path $ZbJar)) { throw "ZombieBuddy jar not found: $ZbJar (subscribe to ZombieBuddy)" }
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
New-Item -ItemType Directory -Force $Out | Out-Null
New-Item -ItemType Directory -Force $JarDir | Out-Null

$files = Get-ChildItem -Recurse -Filter *.java $Src | ForEach-Object { $_.FullName }
& javac --release 17 -nowarn -cp $ZbJar -d $Out $files
if ($LASTEXITCODE) { throw 'javac failed' }

if (Test-Path $Jar) { Remove-Item -Force $Jar }
# fixed timestamps: same source = same jar bytes = same hash
& jar --create --file $Jar --date=2026-01-01T00:00:00Z -C $Out .
if ($LASTEXITCODE) { throw 'jar failed' }

$zbs = "$Jar.zbs"
if ($NoSign) {
    if (Test-Path $zbs) { Remove-Item -Force $zbs }
    Write-Host 'built UNSIGNED:' $Jar
    exit 0
}
if (-not (Test-Path (Join-Path $KeyDir 'ed25519-private.der'))) { throw "no signing key in $KeyDir - run .\build.ps1 -KeyGen once" }
& java $Signer sign $KeyDir $SteamId $Jar
if ($LASTEXITCODE) { throw 'signing failed' }
& java $Signer pub $KeyDir
Write-Host 'built + signed:' $Jar
