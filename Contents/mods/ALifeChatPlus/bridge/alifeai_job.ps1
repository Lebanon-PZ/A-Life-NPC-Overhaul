# A-Life NPC Overhaul 0.8.12: one long job for the game's AI tab, started by the helper (alifeai_watcher.ps1).
#   pull <model>   download a model through Ollama's web API, with progress
#   test <model>   load the model and ask for one line: time taken, load time, words a second, share on the graphics card
#   warm <model>   load the model only
#   get_ollama     install Ollama with winget (Windows asks once: Yes). No winget: open the download page.
#   voice_install  pre-1.0: NPC voices: private Python + Piper + the voice model (LOCALAPPDATA), progress, resume, sha256
# Writes Zomboid\Lua\alifeai_setup_status.txt (no BOM: the game reads it). Only these actions; the model name is
# checked again here and only ever goes into a JSON body for Ollama.
param([string]$Action, [string]$Arg = "", [string]$Id = "0", [string]$LuaDir = "")
$ErrorActionPreference = "Continue"
$lua = if ($LuaDir) { $LuaDir } else { Join-Path $env:USERPROFILE "Zomboid\Lua" }
$here = $PSScriptRoot
$Ollama = if ($env:ALIFEAI_OLLAMA_TEST) { $env:ALIFEAI_OLLAMA_TEST } else { "http://127.0.0.1:11434" }  # test harness only
$utf8 = New-Object System.Text.UTF8Encoding($false)
function NowMs { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
function ValidModel([string]$m) { return ($m -match '^[A-Za-z0-9._:/\-]{1,120}$') -and ($m -notmatch '\.\.') -and ($m -notmatch '^[-/]') }
function Say([string]$state, [int]$pct, [string]$msg, $extra = $null) {
  $t = "id=$Id`naction=$Action`narg=$Arg`nstate=$state`nprogress=$pct`nmsg=" + ($msg -replace "[\r\n]", " ") + "`nt=" + (NowMs) + "`n"
  if ($extra) { foreach ($k in $extra.Keys) { $t += $k + "=" + (([string]$extra[$k]) -replace "[\r\n]", " ") + "`n" } }
  try { $tmp = Join-Path $lua "alifeai_setup_status.job.tmp"; [IO.File]::WriteAllText($tmp, $t, $utf8); Move-Item $tmp (Join-Path $lua "alifeai_setup_status.txt") -Force } catch {}
}
# the AI tab's choices first, then model.txt
function Setting([string]$key, $default) {
  foreach ($f in @((Join-Path $lua "alifeai_setup.txt"), (Join-Path $here "model.txt"))) {
    if (-not (Test-Path -LiteralPath $f)) { continue }
    try { foreach ($l in (Get-Content -LiteralPath $f -Encoding UTF8)) { if ($l -match ('^\s*' + [regex]::Escape($key) + '\s*=\s*(\S+)')) { return $Matches[1] } } } catch {}
  }
  return $default
}
function PostJson([string]$path, $obj, [int]$timeoutMs) {
  $req = [System.Net.HttpWebRequest]::Create($Ollama + $path)
  $req.Method = "POST"; $req.ContentType = "application/json"; $req.Timeout = $timeoutMs; $req.ReadWriteTimeout = $timeoutMs
  $b = $utf8.GetBytes(($obj | ConvertTo-Json -Compress -Depth 5))
  $s = $req.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
  return $req.GetResponse()
}

if (@("pull", "test", "warm", "get_ollama", "voice_install", "voice_sample") -notcontains $Action) { Say "failed" 0 "unknown action"; exit 1 }
if (@("get_ollama", "voice_install", "voice_sample") -notcontains $Action -and -not (ValidModel $Arg)) { Say "failed" 0 "bad model name"; exit 1 }

# ===== pre-1.0: NPC VOICES (docs/PLAN-VOICE.md) ===============================================================
# A private Python (venv) + piper-tts + ONE voice model (libritts_r, 904 speakers, CC BY 4.0) in
# %LOCALAPPDATA%\ALifeNPCOverhaul\voice: not the Workshop folder (Steam updates can wipe it), not your own Python.
# Downloads resume after a break and are checked (sha256 = Hugging Face's own hash). No admin, no window.
$VoiceDir = Join-Path $env:LOCALAPPDATA "ALifeNPCOverhaul\voice"
$VoiceFiles = @(
  @{ name = "en_US-libritts_r-medium.onnx"; size = 78580914; sha = "10bb85e071d616fcf4071f369f1799d0491492ab3c5d552ec19fb548fac13195" },
  @{ name = "en_US-libritts_r-medium.onnx.json"; size = 20123; sha = "b471dc60d2d8335e819c393d196d6fbf792817f40051257b269878505bc9afb3" }
)
$VoiceUrls = @("https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/libritts_r/medium/")
$PiperPin = "piper-tts==1.8.0"
function Sha([string]$f) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLower() }
# a Python the voice packages have wheels for: 3.12 / 3.11 / 3.13 / 3.10 first, then any 3 (3.14: unverified)
function VoicePython {
  foreach ($v in @("-3.12", "-3.11", "-3.13", "-3.10")) {
    try { $o = (& py $v --version 2>&1 | Out-String); if ($LASTEXITCODE -eq 0 -and $o -match 'Python 3') { return ,@("py", $v) } } catch {}
  }
  foreach ($c in @(@("py", "-3"), @("python"))) {
    try { $a = @($c | Select-Object -Skip 1) + @("--version"); $o = (& $c[0] @a 2>&1 | Out-String); if ($LASTEXITCODE -eq 0 -and $o -match 'Python 3') { return ,$c } } catch {}
  }
  return $null
}
function Fetch($file, [int]$p0, [int]$p1) {
  $dst = Join-Path $VoiceDir $file.name
  if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).Length -eq $file.size -and (Sha $dst) -eq $file.sha) { return $true }
  $part = $dst + ".part"
  foreach ($base in $VoiceUrls) {
    for ($try = 0; $try -lt 3; $try++) {
      try {
        $have = 0; if (Test-Path -LiteralPath $part) { $have = (Get-Item -LiteralPath $part).Length }
        if ($have -ge $file.size) { Remove-Item -LiteralPath $part -Force; $have = 0 }
        $req = [System.Net.HttpWebRequest]::Create($base + $file.name)
        $req.Timeout = 30000; $req.ReadWriteTimeout = 60000; $req.UserAgent = "ALifeNPCOverhaul-voice"
        if ($have -gt 0) { $req.AddRange([int64]$have) }
        $resp = $req.GetResponse()
        if ($have -gt 0 -and [int]$resp.StatusCode -ne 206) { $have = 0; Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue }
        $in = $resp.GetResponseStream()
        $out = New-Object System.IO.FileStream($part, ([System.IO.FileMode]::Append), ([System.IO.FileAccess]::Write))
        $buf = New-Object byte[] 262144; $done = $have; $last = 0
        while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
          $out.Write($buf, 0, $n); $done += $n
          if ((NowMs) - $last -gt 700) {
            $last = NowMs
            $pct = $p0 + [int][math]::Floor(($p1 - $p0) * $done / $file.size)
            Say "running" $pct "downloading voices" @{ done_mb = [int]($done / 1MB); total_mb = [int]($file.size / 1MB) }
          }
        }
        $out.Close(); $in.Close(); $resp.Close()
        if ((Get-Item -LiteralPath $part).Length -ne $file.size -or (Sha $part) -ne $file.sha) {
          Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
          throw "the download was damaged (checksum)"
        }
        Move-Item -LiteralPath $part $dst -Force
        return $true
      } catch {
        try { if ($out) { $out.Close() } } catch {}
        $script:fetchErr = $_.Exception.Message
        Start-Sleep 2
      }
    }
  }
  return $false
}
if ($Action -eq "voice_sample") {
  $vpy = Join-Path $VoiceDir "venv\Scripts\python.exe"
  if (-not (Test-Path -LiteralPath $vpy)) { Say "failed" 0 "NPC voices aren't installed yet"; exit 1 }
  $vol = Setting "voice_volume" "80"; if ($vol -notmatch '^\d{1,3}$') { $vol = "80" }
  Say "running" 50 "playing a sample"
  $o = (& $vpy -I (Join-Path $here "alifetalk_voice_sample.py") $VoiceDir $vol 2>&1 | Out-String)
  if ($o -match 'OK') { Say "done" 100 "sample played" } else { Say "failed" 0 ("no sample: " + ($o.Trim() -split "`n" | Select-Object -Last 1)) }
  exit 0
}
if ($Action -eq "voice_install") {
  try {
    New-Item -ItemType Directory -Force -Path $VoiceDir | Out-Null
    $vpy = Join-Path $VoiceDir "venv\Scripts\python.exe"
    if (-not (Test-Path -LiteralPath $vpy)) {
      Say "running" 2 "making a private Python for voices"
      $py = VoicePython
      if ($py -eq $null) { Say "failed" 0 "Python is missing. Run Setup.cmd again (it installs Python), then press Turn on again."; exit 1 }
      $a = @($py | Select-Object -Skip 1) + @("-I", "-m", "venv", (Join-Path $VoiceDir "venv"))
      & $py[0] @a 2>&1 | Out-Null
      if (-not (Test-Path -LiteralPath $vpy)) { Say "failed" 0 "could not make the private Python (venv)"; exit 1 }
    }
    Say "running" 8 "installing the voice engine (Piper)"
    $o = (& $vpy -I -m pip install --disable-pip-version-check --no-input -q $PiperPin 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) { Say "failed" 0 ("could not install Piper: " + ($o.Trim() -split "`n" | Select-Object -Last 1)); exit 1 }
    $o = (& $vpy -I -c "import piper, onnxruntime, numpy; print('ok')" 2>&1 | Out-String)
    if ($o -notmatch 'ok') { Say "failed" 0 ("Piper installed but won't load: " + ($o.Trim() -split "`n" | Select-Object -Last 1)); exit 1 }
    if (-not (Fetch $VoiceFiles[1] 40 41)) { Say "failed" 0 ("could not download the voices: " + $script:fetchErr); exit 1 }
    if (-not (Fetch $VoiceFiles[0] 41 98)) { Say "failed" 0 ("could not download the voices: " + $script:fetchErr); exit 1 }
    [IO.File]::WriteAllText((Join-Path $VoiceDir "ready.txt"), ("piper=" + $PiperPin + "`nmodel=libritts_r`nt=" + (NowMs) + "`n"), $utf8)
    Say "done" 100 "NPC voices installed"
  } catch { Say "failed" 0 ("voice install failed: " + $_.Exception.Message); exit 1 }
  exit 0
}

if ($Action -eq "pull") {
  Say "running" 0 "connecting"
  try {
    $resp = PostJson "/api/pull" @{ model = $Arg; name = $Arg; stream = $true } 3600000
    $rd = New-Object System.IO.StreamReader($resp.GetResponseStream())
    $last = 0; $pct = 0
    while ($null -ne ($line = $rd.ReadLine())) {
      $j = $null; try { $j = $line | ConvertFrom-Json } catch { continue }
      if ($j.error) { Say "failed" $pct ([string]$j.error); $rd.Close(); exit 1 }
      $extra = @{}
      if ($j.total -and $j.completed) {
        $pct = [int][math]::Floor(100.0 * $j.completed / $j.total)
        $extra["done_mb"] = [int]($j.completed / 1MB); $extra["total_mb"] = [int]($j.total / 1MB)
      }
      if ((NowMs) - $last -gt 700) { $last = NowMs; Say "running" $pct ([string]$j.status) $extra }
    }
    $rd.Close()
    Say "done" 100 ("downloaded " + $Arg)
  } catch { Say "failed" 0 ("download failed: " + $_.Exception.Message); exit 1 }
  exit 0
}

if ($Action -eq "test" -or $Action -eq "warm") {
  $ctx = 4096; try { $ctx = [int](Setting "num_ctx" 4096) } catch {}
  $wait = 180; try { $wait = [int](Setting "warmup" 180) } catch {}
  $prompt = if ($Action -eq "test") { "You are a tired survivor in a zombie apocalypse in Kentucky. A stranger walks up. Greet them in one short sentence, in character." } else { "" }
  Say "running" 10 ("loading " + $Arg)
  try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $resp = PostJson "/api/generate" @{ model = $Arg; prompt = $prompt; stream = $false; keep_alive = "60m"; options = @{ num_ctx = $ctx; num_predict = 40 } } (1000 * ($wait + 60))
    $rd = New-Object System.IO.StreamReader($resp.GetResponseStream()); $body = $rd.ReadToEnd(); $rd.Close()
    $ms = $sw.ElapsedMilliseconds
    $r = $body | ConvertFrom-Json
    if ($r.error) { Say "failed" 0 ([string]$r.error); exit 1 }
    $extra = @{ model = $Arg; ms = $ms; load_ms = [int64]([double]$r.load_duration / 1e6) }
    if ([double]$r.eval_duration -gt 0) { $extra["tps"] = [math]::Round([double]$r.eval_count / ([double]$r.eval_duration / 1e9), 1) }
    $reply = ([string]$r.response).Trim()
    if ($reply.Length -gt 180) { $reply = $reply.Substring(0, 180) }
    $extra["reply"] = $reply
    try {
      $ps = Invoke-RestMethod ($Ollama + "/api/ps") -TimeoutSec 5
      $e = $ps.models | Where-Object { $_.name -eq $Arg -or $_.model -eq $Arg -or $_.name -eq ($Arg + ":latest") } | Select-Object -First 1
      if ($e -and [double]$e.size -gt 0) { $extra["gpu"] = [int][math]::Floor(100.0 * [double]$e.size_vram / [double]$e.size) }
    } catch {}
    Say "done" 100 ("answered in " + [math]::Round($ms / 1000, 1) + " s") $extra
  } catch { Say "failed" 0 ("no answer: " + $_.Exception.Message); exit 1 }
  exit 0
}

if ($Action -eq "get_ollama") {
  if (Get-Command ollama -ErrorAction SilentlyContinue) { Say "done" 100 "Ollama is already installed"; exit 0 }
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Start-Process "https://ollama.com/download"
    Say "failed" 0 "no winget on this PC: the download page opened in your browser. Install it, then come back."
    exit 1
  }
  Say "running" 20 "installing with winget (Windows may ask: click Yes)"
  try {
    $p = Start-Process winget -ArgumentList "install --id Ollama.Ollama -e --accept-source-agreements --accept-package-agreements" -WindowStyle Hidden -PassThru -Wait
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
    if (Get-Command ollama -ErrorAction SilentlyContinue) { Say "done" 100 "Ollama installed"; exit 0 }
    $local = Join-Path $env:LOCALAPPDATA "Programs\Ollama\ollama.exe"
    if (Test-Path -LiteralPath $local) { Say "done" 100 "Ollama installed"; exit 0 }
    Say "failed" 0 ("winget finished (code " + $p.ExitCode + ") but Ollama isn't there. Get it from ollama.com/download.")
  } catch { Say "failed" 0 ("could not run winget: " + $_.Exception.Message) }
  exit 1
}
