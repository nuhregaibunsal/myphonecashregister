$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ayarFile = Join-Path $root "fatura-portal.txt"
$oturumFile = Join-Path $root "vega-oturum.dat"
$sonucFile = Join-Path $root "vega-giris-sonuc.txt"
$profil = Join-Path $root "edge-vega"
$port = 9339
$portal = "https://portal.vegayazilim.com.tr"
Add-Type -AssemblyName System.Security
$script:ws = $null
$script:id = 0
$script:edge = $null

function Sonuc-Yaz([string]$m) {
    try { [System.IO.File]::WriteAllText($sonucFile, $m, (New-Object System.Text.UTF8Encoding($false))) } catch { }
}

function Temizle-Metin([string]$m, [int]$max) {
    $t = [regex]::Replace($m, "[\x00-\x1F]+", " ")
    $t = [regex]::Replace($t, "\s+", " ").Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max) }
    return $t
}

function Ayar-Oku {
    if (-not (Test-Path -LiteralPath $ayarFile)) { return $null }
    $h = @{}
    foreach ($satir in [System.IO.File]::ReadAllLines($ayarFile, [System.Text.Encoding]::UTF8)) {
        $t = $satir.Trim()
        if (-not $t -or $t.StartsWith("#")) { continue }
        $i = $t.IndexOf("=")
        if ($i -lt 1) { continue }
        $h[$t.Substring(0, $i).Trim().ToLowerInvariant()] = $t.Substring($i + 1).Trim()
    }
    if (-not $h.ContainsKey("vkn") -or -not $h["vkn"] -or -not $h.ContainsKey("sifre") -or -not $h["sifre"]) { return $null }
    return $h
}

function Edge-Bul($ayar) {
    $adaylar = New-Object System.Collections.ArrayList
    if ($ayar.ContainsKey("edge") -and $ayar["edge"]) { [void]$adaylar.Add($ayar["edge"]) }
    $pf86 = ${env:ProgramFiles(x86)}
    if ($pf86) { [void]$adaylar.Add((Join-Path $pf86 "Microsoft\Edge\Application\msedge.exe")) }
    [void]$adaylar.Add((Join-Path $env:ProgramFiles "Microsoft\Edge\Application\msedge.exe"))
    foreach ($a in $adaylar) { if ($a -and (Test-Path -LiteralPath $a)) { return $a } }
    return $null
}

function Edge-Oldur {
    try {
        $liste = Get-CimInstance Win32_Process -Filter "Name = 'msedge.exe'" -ErrorAction SilentlyContinue
        foreach ($p in @($liste)) {
            if ($p.CommandLine -and $p.CommandLine.Contains("edge-vega")) {
                try { & taskkill.exe /PID $p.ProcessId /T /F 2>&1 | Out-Null } catch { }
            }
        }
    } catch { }
}

function Baglanti-Kapat {
    if ($script:ws) {
        try { $script:ws.Dispose() } catch { }
        $script:ws = $null
    }
}

function Edge-Kapat {
    try {
        if ($script:ws -and $script:ws.State -eq [System.Net.WebSockets.WebSocketState]::Open) {
            try { [void](Cdp "Browser.close" @{} 5) } catch { }
        }
    } catch { }
    Baglanti-Kapat
    Start-Sleep -Milliseconds 800
    if ($script:edge) {
        try {
            if (-not $script:edge.HasExited) { & taskkill.exe /PID $script:edge.Id /T /F 2>&1 | Out-Null }
        } catch { }
        $script:edge = $null
    }
    Edge-Oldur
}

function Http-Al([string]$url, [string]$yontem) {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = $yontem
    $req.Proxy = $null
    $req.Timeout = 5000
    $res = $req.GetResponse()
    $sr = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
    $t = $sr.ReadToEnd()
    $sr.Close()
    $res.Close()
    return $t
}

function Cdp-Al([int]$id, [int]$sn) {
    $son = [DateTime]::UtcNow.AddSeconds($sn)
    while ($true) {
        $kalan = ($son - [DateTime]::UtcNow).TotalMilliseconds
        if ($kalan -le 0) { throw "CDP zaman asimi" }
        $cts = New-Object System.Threading.CancellationTokenSource([int]$kalan)
        $ms = New-Object System.IO.MemoryStream
        do {
            $buf = New-Object byte[] 65536
            $seg = [System.ArraySegment[byte]]::new($buf)
            $r = $script:ws.ReceiveAsync($seg, $cts.Token).Result
            if ($r.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) { throw "CDP baglantisi kapandi" }
            $ms.Write($buf, 0, $r.Count)
        } while (-not $r.EndOfMessage)
        $metin = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
        $ms.Close()
        $cts.Dispose()
        $o = $metin | ConvertFrom-Json
        if ($null -ne $o.id -and [int]$o.id -eq $id) {
            if ($o.error) { throw ("CDP hatasi: " + [string]$o.error.message) }
            return $o.result
        }
    }
}

function Cdp([string]$yontem, $parametre, [int]$sn = 30) {
    $script:id++
    $kimlik = $script:id
    $mesaj = $ser.Serialize(@{ id = $kimlik; method = $yontem; params = $parametre })
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($mesaj)
    $seg = [System.ArraySegment[byte]]::new($bytes)
    $script:ws.SendAsync($seg, [System.Net.WebSockets.WebSocketMessageType]::Text, $true, [System.Threading.CancellationToken]::None).Wait()
    return (Cdp-Al $kimlik $sn)
}

function Js([string]$ifade) {
    try {
        $r = Cdp "Runtime.evaluate" @{ expression = $ifade; returnByValue = $true } 15
        if ($r.exceptionDetails) { return $null }
        return $r.result.value
    } catch { return $null }
}

function Js-Metin([string]$v) {
    return (ConvertTo-Json -InputObject $v -Compress)
}

function Edge-Baslat([string]$exe, [bool]$headless, [bool]$gorunur) {
    Edge-Oldur
    $args1 = "--remote-debugging-port=" + $port + " --user-data-dir=`"" + $profil + "`" --no-first-run --no-default-browser-check --disable-extensions"
    if ($headless) { $args1 += " --headless=new --window-size=1280,900" }
    elseif (-not $gorunur) { $args1 += " --window-position=-32000,-32000 --window-size=1280,900 --disable-backgrounding-occluded-windows --disable-renderer-backgrounding --disable-background-timer-throttling" }
    $args1 += " about:blank"
    $script:edge = Start-Process -FilePath $exe -ArgumentList $args1 -PassThru
    $hazir = $false
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Milliseconds 500
        try { [void](Http-Al ("http://127.0.0.1:" + $port + "/json/version") "GET"); $hazir = $true; break } catch { }
    }
    if (-not $hazir) { throw "Edge acilamadi" }
    $hedef = $null
    $liste = Http-Al ("http://127.0.0.1:" + $port + "/json") "GET" | ConvertFrom-Json
    foreach ($t in @($liste)) { if ($t.type -eq "page" -and $t.webSocketDebuggerUrl) { $hedef = $t; break } }
    if (-not $hedef) { $hedef = (Http-Al ("http://127.0.0.1:" + $port + "/json/new?about:blank") "PUT") | ConvertFrom-Json }
    if (-not $hedef -or -not $hedef.webSocketDebuggerUrl) { throw "Edge sayfasi bulunamadi" }
    $script:ws = New-Object System.Net.WebSockets.ClientWebSocket
    $script:ws.ConnectAsync([Uri]$hedef.webSocketDebuggerUrl, [System.Threading.CancellationToken]::None).Wait()
    if (-not $headless -and -not $gorunur) {
        try {
            $w = Cdp "Browser.getWindowForTarget" @{}
            $wid = $null
            if ($w) { $wid = $w.windowId }
            if ($wid) { [void](Cdp "Browser.setWindowBounds" @{ windowId = $wid; bounds = @{ left = -32000; top = -32000; width = 1280; height = 900; windowState = "normal" } }) }
        } catch { }
    }
    [void](Cdp "Page.enable" @{})
    [void](Cdp "Runtime.enable" @{})
    [void](Cdp "Network.enable" @{})
}

function Sayfa-Bekle([int]$sn) {
    for ($i = 0; $i -lt ($sn * 2); $i++) {
        $d = Js "document.readyState + '|' + location.href"
        if ($d -and ([string]$d).StartsWith("complete|") -and ([string]$d).Contains("vegayazilim")) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

function Giris-Dene($ayar, [string]$exe, [bool]$headless, [bool]$gorunur) {
    Edge-Baslat $exe $headless $gorunur
    [void](Cdp "Page.navigate" @{ url = ($portal + "/Login") })
    if (-not (Sayfa-Bekle 40)) { return "HATA: zaman asimi" }
    $yol = [string](Js "location.pathname")
    if (-not $yol.ToLowerInvariant().StartsWith("/login")) { return "OK" }

    $formVar = $false
    for ($i = 0; $i -lt 80; $i++) {
        $v = Js "(document.querySelector('input[type=password]') ? 'var' : 'yok')"
        if ($v -eq "var") { $formVar = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $formVar) { return "HATA: Cloudflare dogrulamasi gecilemedi" }

    $doldur = @'
(function (u, p) {
  function ata(el, v) {
    var s = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    s.call(el, v);
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  var pw = document.querySelector('input[type=password]');
  if (!pw) return 'yok';
  var hepsi = [].slice.call(document.querySelectorAll('input'));
  var ins = hepsi.filter(function (e) {
    var t = (e.type || 'text').toLowerCase();
    return (t === 'text' || t === 'tel' || t === 'number' || t === '') && e.offsetParent !== null;
  });
  if (!ins.length) return 'yok';
  ata(ins[0], u);
  ata(pw, p);
  return 'ok';
})(
'@
    $ifade = $doldur + (Js-Metin ([string]$ayar["vkn"])) + "," + (Js-Metin ([string]$ayar["sifre"])) + ")"
    $d = Js $ifade
    if ($d -ne "ok") { return "HATA: giris basarisiz (form alanlari bulunamadi)" }

    $turnstileJs = @'
(function () {
  var e = document.querySelector('[name="cf-turnstile-response"]');
  if (!e) return 'yok';
  return (e.value && e.value.length > 0) ? 'tamam' : 'bos';
})()
'@
    $tamam = $false
    $yokSayac = 0
    for ($i = 0; $i -lt 80; $i++) {
        $v = Js $turnstileJs
        if ($v -eq "tamam") { $tamam = $true; break }
        if ($v -eq "yok") { $yokSayac++ } else { $yokSayac = 0 }
        if ($yokSayac -ge 16) { $tamam = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $tamam) { return "HATA: Cloudflare dogrulamasi gecilemedi" }

    $tikla = @'
(function () {
  var pw = document.querySelector('input[type=password]');
  var f = pw ? pw.form : null;
  var kok = f || document;
  var adaylar = [].slice.call(kok.querySelectorAll('button,input[type=submit],input[type=button]'));
  var re = /g[i\u0131\u0130]r[i\u0131\u0130][s\u015f\u015e]/i;
  var b = null;
  for (var i = 0; i < adaylar.length; i++) {
    var m = (adaylar[i].innerText || adaylar[i].value || '');
    if (re.test(m)) { b = adaylar[i]; break; }
  }
  if (!b && f) b = f.querySelector('[type=submit]');
  if (b) { b.click(); return 'tiklandi'; }
  if (f) { f.submit(); return 'gonderildi'; }
  return 'yok';
})()
'@
    $t = Js $tikla
    if ($t -ne "tiklandi" -and $t -ne "gonderildi") { return "HATA: giris basarisiz (giris dugmesi bulunamadi)" }

    $girdi = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
        $yol = Js "location.pathname"
        if ($yol -and -not ([string]$yol).ToLowerInvariant().StartsWith("/login")) { $girdi = $true; break }
    }
    if (-not $girdi) {
        $hata = Js "(function(){var e=document.querySelector('.validation-summary-errors,.alert,.text-danger,.field-validation-error,.error'); return e ? e.innerText : '';})()"
        $hm = Temizle-Metin ([string]$hata) 120
        if ($hm) { return ("HATA: giris basarisiz (" + $hm + ")") }
        return "HATA: zaman asimi"
    }
    Start-Sleep -Milliseconds 1500
    return "OK"
}

function Oturum-Kaydet {
    $c = Cdp "Network.getAllCookies" @{}
    $liste = New-Object System.Collections.ArrayList
    foreach ($k in @($c.cookies)) {
        $dom = [string]$k.domain
        if ($dom.ToLowerInvariant().EndsWith("vegayazilim.com.tr")) {
            [void]$liste.Add(@{ name = [string]$k.name; value = [string]$k.value; domain = $dom; path = [string]$k.path })
        }
    }
    if ($liste.Count -eq 0) { return $false }
    $ua = [string](Js "navigator.userAgent")
    $o = @{ ua = $ua; cookies = $liste.ToArray(); zaman = (Get-Date).ToString("o") }
    $json = $ser.Serialize($o)
    $ham = [System.Text.Encoding]::UTF8.GetBytes($json)
    $kor = [System.Security.Cryptography.ProtectedData]::Protect($ham, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    $tmp = $oturumFile + ".tmp"
    [System.IO.File]::WriteAllBytes($tmp, $kor)
    Move-Item -LiteralPath $tmp -Destination $oturumFile -Force
    return $true
}

Add-Type -AssemblyName System.Web.Extensions
$ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$ser.MaxJsonLength = [int]::MaxValue

$final = "HATA: zaman asimi"
try {
    $ayar = Ayar-Oku
    if (-not $ayar) {
        $final = "HATA: sifre dosyasi yok"
    } else {
        $exe = Edge-Bul $ayar
        if (-not $exe) {
            $final = "HATA: Edge bulunamadi"
        } else {
            $gorunur = ($ayar.ContainsKey("gorunur") -and $ayar["gorunur"] -eq "1")
            $sonuc = ""
            $bayrak = Join-Path $root "vega-headless-olmaz.txt"
            $pencere = (Test-Path -LiteralPath $bayrak) -or ($ayar.ContainsKey("mod") -and $ayar["mod"] -eq "pencere")
            if ($gorunur) {
                $sonuc = Giris-Dene $ayar $exe $false $true
            } elseif ($pencere) {
                $sonuc = Giris-Dene $ayar $exe $false $false
            } else {
                $sonuc = Giris-Dene $ayar $exe $true $false
                if ($sonuc -eq "HATA: Cloudflare dogrulamasi gecilemedi") {
                    try { [System.IO.File]::WriteAllText($bayrak, (Get-Date).ToString("s")) } catch { }
                    Edge-Kapat
                    $sonuc = Giris-Dene $ayar $exe $false $false
                }
            }
            if ($sonuc -eq "OK") {
                if (Oturum-Kaydet) { $final = "OK" } else { $final = "HATA: giris basarisiz (oturum cerezi alinamadi)" }
            } else { $final = $sonuc }
        }
    }
} catch {
    $final = "HATA: " + (Temizle-Metin ([string]$_.Exception.Message) 120)
} finally {
    try { Edge-Kapat } catch { }
}
Sonuc-Yaz $final
Write-Output $final
