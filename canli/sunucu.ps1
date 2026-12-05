param([int]$Port = 8443)

$ErrorActionPreference = "Stop"
$selfPath = $MyInvocation.MyCommand.Path
$selfHash = (Get-FileHash -LiteralPath $selfPath).Hash
$root = Split-Path -Parent $selfPath
$web = Join-Path $root "web"
$webFull = [System.IO.Path]::GetFullPath($web).TrimEnd('\') + '\'
$logFile = Join-Path $root "sunucu.log"
$zipUrl = "https://github.com/nuhregaibunsal/myphonecashregister/archive/HEAD.zip"
$connStr = "Server=.;Database=UNSALDB;Integrated Security=SSPI;Connect Timeout=5;Application Name=FiyatGor"

function Log($m) {
    try {
        if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) { Remove-Item $logFile -Force }
        Add-Content -Path $logFile -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $m) -Encoding UTF8
    } catch { }
}

function Update-App {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $zip = Join-Path $env:TEMP "fiyatgor.zip"
        $tmp = Join-Path $env:TEMP "fiyatgor_guncelleme"
        $ProgressPreference = "SilentlyContinue"
        (New-Object System.Net.WebClient).DownloadFile($zipUrl, $zip)
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $src = Get-ChildItem $tmp -Directory | Select-Object -First 1
        if (-not (Test-Path (Join-Path $src.FullName "web\index.html"))) { throw "zip icinde web klasoru yok" }
        if (-not (Test-Path $web)) { New-Item -ItemType Directory -Path $web | Out-Null }
        Copy-Item -Path (Join-Path $src.FullName "web\*") -Destination $web -Recurse -Force
        Copy-Item -Path (Join-Path $src.FullName "araclar\urunler.sql") -Destination $root -Force
        Copy-Item -Path (Join-Path $src.FullName "canli\*.ps1") -Destination $root -Force
        Copy-Item -Path (Join-Path $src.FullName "canli\fatura-sablon-*.txt") -Destination $root -Force
        Copy-Item -Path (Join-Path $src.FullName "canli\izin.sql") -Destination (Join-Path $root "izin.txt") -Force
        Remove-Item $tmp -Recurse -Force
        Remove-Item $zip -Force
        Log "Uygulama guncellendi"
    } catch {
        Log "Guncelleme yapilamadi, eldeki surum kullaniliyor: $($_.Exception.Message)"
    }
}

function Update-Web {
    try {
        $ProgressPreference = "SilentlyContinue"
        $zip = Join-Path $env:TEMP "fiyatgor_web.zip"
        $tmp = Join-Path $env:TEMP "fiyatgor_web"
        (New-Object System.Net.WebClient).DownloadFile($zipUrl, $zip)
        if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $src = Get-ChildItem $tmp -Directory | Select-Object -First 1
        $ok = $false
        if ($src -and (Test-Path (Join-Path $src.FullName "web\index.html"))) {
            Copy-Item -Path (Join-Path $src.FullName "web\*") -Destination $web -Recurse -Force
            Copy-Item -Path (Join-Path $src.FullName "araclar\urunler.sql") -Destination $root -Force
            Copy-Item -Path (Join-Path $src.FullName "canli\*.ps1") -Destination $root -Force
            Copy-Item -Path (Join-Path $src.FullName "canli\fatura-sablon-*.txt") -Destination $root -Force
            Copy-Item -Path (Join-Path $src.FullName "canli\izin.sql") -Destination (Join-Path $root "izin.txt") -Force
            $ok = $true
        }
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item $zip -Force -ErrorAction SilentlyContinue
        if ($ok) { Log "Web dosyalari guncellendi (istek uzerine)" }
        return $ok
    } catch { Log "Web guncelleme hatasi: $($_.Exception.Message)"; return $false }
}

Add-Type -AssemblyName System.Web
Add-Type -AssemblyName System.Web.Extensions
$ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$ser.MaxJsonLength = [int]::MaxValue

$script:cache = $null
$script:cacheAt = [datetime]::MinValue
$script:lastError = ""

function Get-ProductsJson {
    if ($script:cache -and ((Get-Date) - $script:cacheAt).TotalSeconds -lt 30) { return ,$script:cache }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $query = [System.IO.File]::ReadAllText((Join-Path $root "urunler.sql"))
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sb = New-Object System.Text.StringBuilder
    $ms = [long]([datetime]::UtcNow - [datetime]"1970-01-01").TotalMilliseconds
    [void]$sb.Append('{"updated":').Append($ms.ToString($inv)).Append(',"products":[')
    $count = 0
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $query
        $cmd.CommandTimeout = 60
        $r = $cmd.ExecuteReader()
        $has = @{}
        for ($ci = 0; $ci -lt $r.FieldCount; $ci++) { $has[$r.GetName($ci)] = $true }
        $col = { param($name) if ($has.ContainsKey($name) -and -not ($r[$name] -is [DBNull])) { [string]$r[$name] } else { "" } }
        while ($r.Read()) {
            $fiyat = [double]0
            if ($has.ContainsKey("fiyat") -and -not ($r["fiyat"] -is [DBNull])) { $fiyat = [double]$r["fiyat"] }
            $bi = 0
            if ($has.ContainsKey("birimind") -and -not ($r["birimind"] -is [DBNull])) { $bi = [int]$r["birimind"] }
            if ($count -gt 0) { [void]$sb.Append(',') }
            [void]$sb.Append('{"barkod":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "barkod"), $true))
            [void]$sb.Append(',"ad":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "ad"), $true))
            [void]$sb.Append(',"fiyat":').Append($fiyat.ToString($inv))
            [void]$sb.Append(',"birim":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "birim"), $true))
            [void]$sb.Append(',"plu":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "plu"), $true))
            [void]$sb.Append(',"birimind":').Append($bi.ToString($inv))
            [void]$sb.Append(',"kod":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "kod"), $true))
            if ($has.ContainsKey("ana")) { [void]$sb.Append(',"ana":').Append((& $col "ana")) }
            if ($has.ContainsKey("tarih")) { [void]$sb.Append(',"tarih":').Append([System.Web.HttpUtility]::JavaScriptStringEncode((& $col "tarih"), $true)) }
            if ($has.ContainsKey("stokind") -and -not ($r["stokind"] -is [DBNull])) { [void]$sb.Append(',"stok":').Append(([int]$r["stokind"]).ToString($inv)) }
            [void]$sb.Append('}')
            $count++
        }
        $r.Close()
    } finally {
        $conn.Close()
    }
    [void]$sb.Append('],"count":').Append($count.ToString($inv)).Append('}')
    $script:cache = [System.Text.Encoding]::UTF8.GetBytes($sb.ToString())
    $script:cacheAt = Get-Date
    $script:lastError = ""
    return ,$script:cache
}

$pinFile = Join-Path $root "pin.txt"
$changeLog = Join-Path $root "fiyat-degisiklikleri.csv"
$usersFile = Join-Path $root "kullanicilar.json"
$vapidFile = Join-Path $root "vapid.json"
$aboneFile = Join-Path $root "bildirim-abonelik.json"
$bildirimDurumFile = Join-Path $root "bildirim-durum.json"
$script:vapid = $null
$script:aboneler = $null
$script:bildirilen = $null
$script:sonKontrol = [DateTime]::MinValue
$script:yenidenBaslat = $false
$sessFile = Join-Path $root "oturumlar.json"
$allPerms = @("fiyat", "ekle", "stok", "etiket", "icerik", "devir", "fatura")
$script:users = New-Object System.Collections.ArrayList
$script:sessions = @{}
$script:fails = @{}
$script:locks = @{}

function Hash-Pin([string]$salt, [string]$pin) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($salt + ":" + $pin))
    return ([System.BitConverter]::ToString($bytes)).Replace("-", "")
}

function Test-EskiPin([string]$pin) {
    if (-not (Test-Path $pinFile)) { return $false }
    $parts = ([System.IO.File]::ReadAllText($pinFile)).Trim().Split(":")
    if ($parts.Length -ne 2) { return $false }
    return (Esit-Mi (Hash-Pin $parts[0] $pin) $parts[1])
}

function Esit-Mi([string]$x, [string]$y) {
    $a = [System.Text.Encoding]::UTF8.GetBytes($x)
    $c = [System.Text.Encoding]::UTF8.GetBytes($y)
    $d = $a.Length -bxor $c.Length
    $n = [math]::Min($a.Length, $c.Length)
    for ($i = 0; $i -lt $n; $i++) { $d = $d -bor ($a[$i] -bxor $c[$i]) }
    return ($d -eq 0)
}

function Get-F($b, [string]$k) {
    if ($b -and $b.ContainsKey($k)) { return $b[$k] }
    return $null
}

function Write-AtomicText([string]$path, [string]$text) {
    $tmp = $path + ".tmp"
    [System.IO.File]::WriteAllText($tmp, $text, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $path -Force
}

function Clean-Perms($arr) {
    $out = New-Object System.Collections.ArrayList
    foreach ($y in @($arr)) {
        $s = ([string]$y).Trim().ToLowerInvariant()
        if ($s -and ($allPerms -contains $s) -and -not ($out -contains $s)) { [void]$out.Add($s) }
    }
    return ,([string[]]$out.ToArray())
}

function Load-Users {
    $script:users = New-Object System.Collections.ArrayList
    if (-not (Test-Path $usersFile)) { return }
    $raw = [System.IO.File]::ReadAllText($usersFile, [System.Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return }
    foreach ($o in @($ser.DeserializeObject($raw))) {
        $yet = Clean-Perms (Get-F $o "yetkiler")
        [void]$script:users.Add(@{
            eposta = ([string](Get-F $o "eposta")).Trim().ToLowerInvariant()
            ad = [string](Get-F $o "ad")
            tuz = [string](Get-F $o "tuz")
            ozet = [string](Get-F $o "ozet")
            tur = [int](Get-F $o "tur")
            rol = $(if ([string](Get-F $o "rol") -eq "yonetici") { "yonetici" } else { "kullanici" })
            yetkiler = $yet
            aktif = [bool](Get-F $o "aktif")
            olusturma = [string](Get-F $o "olusturma")
        })
    }
}

function Save-Users {
    Write-AtomicText $usersFile ($ser.Serialize(@($script:users.ToArray())))
}

function Find-User([string]$eposta) {
    $e = $eposta.Trim().ToLowerInvariant()
    foreach ($u in $script:users) { if ($u.eposta -eq $e) { return $u } }
    return $null
}

function Count-ActiveAdmins([string]$haric) {
    $n = 0
    foreach ($u in $script:users) { if ($u.rol -eq "yonetici" -and $u.aktif -and $u.eposta -ne $haric) { $n++ } }
    return $n
}

function Hash-Sifre([string]$sifre, [byte[]]$tuz, [int]$tur) {
    $k = [System.Security.Cryptography.Rfc2898DeriveBytes]::new($sifre, $tuz, $tur, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    try { return [System.Convert]::ToBase64String($k.GetBytes(32)) } finally { $k.Dispose() }
}

function Set-Sifre($u, [string]$sifre) {
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $tuz = New-Object byte[] 16
    $rng.GetBytes($tuz)
    $rng.Dispose()
    $u.tuz = [System.Convert]::ToBase64String($tuz)
    $u.tur = 120000
    $u.ozet = Hash-Sifre $sifre $tuz 120000
}

function Test-Sifre($u, [string]$sifre) {
    if (-not $u) {
        $d = Hash-Sifre $sifre ([byte[]](1..16)) 120000
        return $false
    }
    $h = Hash-Sifre $sifre ([System.Convert]::FromBase64String($u.tuz)) $u.tur
    return (Esit-Mi $h $u.ozet)
}

function Token-Ozet([string]$t) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($t))
    return ([System.BitConverter]::ToString($bytes)).Replace("-", "").ToLowerInvariant()
}

function Load-Sessions {
    $script:sessions = @{}
    if (-not (Test-Path $sessFile)) { return }
    $raw = [System.IO.File]::ReadAllText($sessFile, [System.Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return }
    $o = $ser.DeserializeObject($raw)
    $now = (Get-Date).ToUniversalTime()
    foreach ($k in @($o.Keys)) {
        $bitis = [datetime]::Parse([string]$o[$k]["bitis"], [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
        if ($bitis -gt $now) { $script:sessions[[string]$k] = @{ eposta = [string]$o[$k]["eposta"]; bitis = $bitis } }
    }
}

function Save-Sessions {
    $now = (Get-Date).ToUniversalTime()
    $out = @{}
    foreach ($k in @($script:sessions.Keys)) {
        $s = $script:sessions[$k]
        if ($s.bitis -le $now) { $script:sessions.Remove($k) }
        else { $out[$k] = @{ eposta = $s.eposta; bitis = $s.bitis.ToString("o") } }
    }
    Write-AtomicText $sessFile ($ser.Serialize($out))
}

function Remove-Sessions([string]$eposta, [string]$kalan) {
    foreach ($k in @($script:sessions.Keys)) {
        if ($script:sessions[$k].eposta -eq $eposta -and $k -ne $kalan) { $script:sessions.Remove($k) }
    }
    Save-Sessions
}

function Get-Cookie($ctx) {
    $c = $ctx.Request.Cookies["fg_oturum"]
    if ($c) { return [string]$c.Value }
    $h = [string]$ctx.Request.Headers["Cookie"]
    foreach ($p in $h.Split(";")) {
        $kv = $p.Trim()
        if ($kv.StartsWith("fg_oturum=")) { return $kv.Substring(10) }
    }
    return ""
}

function New-Session($ctx, [string]$eposta) {
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
    $bytes = New-Object byte[] 32
    $rng.GetBytes($bytes)
    $rng.Dispose()
    $t = [System.Convert]::ToBase64String($bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
    $oz = Token-Ozet $t
    $script:sessions[$oz] = @{ eposta = $eposta; bitis = (Get-Date).ToUniversalTime().AddDays(30) }
    Save-Sessions
    $ctx.Response.AppendHeader("Set-Cookie", "fg_oturum=$t; Path=/; Max-Age=2592000; HttpOnly; Secure; SameSite=Lax")
    return $oz
}

function Get-Oturum($ctx) {
    $t = Get-Cookie $ctx
    if (-not $t) { return $null }
    $oz = Token-Ozet $t
    $s = $script:sessions[$oz]
    if (-not $s) { return $null }
    if ($s.bitis -le (Get-Date).ToUniversalTime()) {
        $script:sessions.Remove($oz)
        Save-Sessions
        return $null
    }
    $u = Find-User $s.eposta
    if (-not $u -or -not $u.aktif) { return $null }
    return @{ eposta = $u.eposta; ad = $u.ad; rol = $u.rol; yetkiler = (Etkin-Yetkiler $u); oturum = $oz }
}

function Yetki-Gerek($ctx, [string]$yetki) {
    $u = Get-Oturum $ctx
    if (-not $u) {
        SendJson $ctx 401 @{ ok = $false; giris = $true; error = "Giris yapin." }
        return $null
    }
    $var = $true
    if ($yetki -eq "yonetici") { $var = ($u.rol -eq "yonetici") }
    elseif ($yetki) { $var = ($u.rol -eq "yonetici" -or ($u.yetkiler -contains $yetki)) }
    if (-not $var) {
        SendJson $ctx 403 @{ ok = $false; error = "Bu islem icin yetkiniz yok." }
        return $null
    }
    return $u
}

function Etkin-Yetkiler($u) {
    if ($u.rol -eq "yonetici") { return ,([string[]]$allPerms) }
    return ,([string[]]@($u.yetkiler | Where-Object { $_ }))
}

function Ben-Nesne($ctx) {
    $u = Get-Oturum $ctx
    $kur = ((Count-ActiveAdmins "") -eq 0)
    if (-not $u) { return @{ ok = $true; giris = $false; kurulum = $kur } }
    return (Ben-Nesne2 $u $kur)
}

function Get-IstemciIp($ctx) {
    $ep = $ctx.Request.RemoteEndPoint.Address
    if ([System.Net.IPAddress]::IsLoopback($ep)) {
        $cf = [string]$ctx.Request.Headers["CF-Connecting-IP"]
        $a = $null
        if ($cf -and [System.Net.IPAddress]::TryParse($cf.Trim(), [ref]$a)) { return $a.ToString() }
    }
    return [string]$ep
}

function Giris-Kilitli([string]$eposta, [string]$ip) {
    $now = Get-Date
    foreach ($k in @("e:" + $eposta, "i:" + $ip)) {
        if ($script:locks.ContainsKey($k)) {
            if ($script:locks[$k] -gt $now) { return $true }
            $script:locks.Remove($k)
        }
    }
    return $false
}

function Giris-Hata([string]$eposta, [string]$ip) {
    $now = Get-Date
    if ($script:fails.Count -gt 2000) { $script:fails = @{}; $script:locks = @{} }
    foreach ($k in @("e:" + $eposta, "i:" + $ip)) {
        $liste = New-Object System.Collections.ArrayList
        if ($script:fails.ContainsKey($k)) { foreach ($t in $script:fails[$k]) { if ($t -gt $now.AddMinutes(-10)) { [void]$liste.Add($t) } } }
        [void]$liste.Add($now)
        $sinir = if ($k.StartsWith("i:")) { 20 } else { 5 }
        if ($liste.Count -ge $sinir) {
            $script:locks[$k] = $now.AddMinutes(5)
            $script:fails.Remove($k)
            Log "Giris 5 kez yanlis, 5 dakika kilitlendi: $k"
        } else { $script:fails[$k] = $liste }
    }
}

function Test-Eposta([string]$e) {
    return ($e.Length -le 100 -and $e -match '^[^@\s;,"]+@[^@\s;,"]+$')
}

function Test-Giris-Kilit($ctx, [string]$eposta, [string]$ip) {
    if (Giris-Kilitli $eposta $ip) {
        SendJson $ctx 429 @{ ok = $false; error = "Cok fazla hatali giris. 5 dakika bekleyin." }
        return $true
    }
    return $false
}

function Invoke-Giris($ctx) {
    $b = Read-JsonBody $ctx
    $eposta = ([string](Get-F $b "eposta")).Trim().ToLowerInvariant()
    $sifre = [string](Get-F $b "sifre")
    $ip = (Get-IstemciIp $ctx)
    if (Test-Giris-Kilit $ctx $eposta $ip) { return }
    $u = Find-User $eposta
    $ok = Test-Sifre $u $sifre
    if (-not $ok -or -not $u.aktif) {
        Giris-Hata $eposta $ip
        SendJson $ctx 401 @{ ok = $false; error = "E-posta ya da sifre yanlis." }
        return
    }
    [void]$script:fails.Remove("e:" + $eposta)
    [void](New-Session $ctx $u.eposta)
    Log "Giris: $($u.eposta) ($ip)"
    SendJson $ctx 200 (Ben-Nesne2 $u $false)
}

function Ben-Nesne2($u, [bool]$kur) {
    $yet = Etkin-Yetkiler $u
    return @{ ok = $true; giris = $true; kurulum = $kur; eposta = $u.eposta; ad = $u.ad; rol = $u.rol; yetkiler = $yet; fiyat = [bool]($yet -contains "fiyat") }
}

function Invoke-Cikis($ctx) {
    $t = Get-Cookie $ctx
    if ($t) {
        $oz = Token-Ozet $t
        if ($script:sessions.ContainsKey($oz)) { $script:sessions.Remove($oz); Save-Sessions }
    }
    $ctx.Response.AppendHeader("Set-Cookie", "fg_oturum=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Lax")
    SendJson $ctx 200 @{ ok = $true }
}

function Invoke-Kurulum($ctx) {
    $b = Read-JsonBody $ctx
    $ip = (Get-IstemciIp $ctx)
    if ((Count-ActiveAdmins "") -gt 0) { SendJson $ctx 403 @{ ok = $false; error = "Kurulum zaten yapilmis." }; return }
    if (-not (Test-Path $pinFile)) { SendJson $ctx 403 @{ ok = $false; error = "Kurulum icin PIN dosyasi yok." }; return }
    if (Test-Giris-Kilit $ctx "" $ip) { return }
    $eposta = ([string](Get-F $b "eposta")).Trim().ToLowerInvariant()
    $ad = ([string](Get-F $b "ad")).Trim()
    $sifre = [string](Get-F $b "sifre")
    if (-not (Test-EskiPin ([string](Get-F $b "pin")))) {
        Giris-Hata "" $ip
        SendJson $ctx 401 @{ ok = $false; error = "PIN yanlis." }
        return
    }
    if (-not (Test-Eposta $eposta)) { SendJson $ctx 400 @{ ok = $false; error = "E-posta gecersiz." }; return }
    if (-not $ad -or $ad.Length -gt 60) { SendJson $ctx 400 @{ ok = $false; error = "Ad gecersiz." }; return }
    if ($sifre.Length -lt 8 -or $sifre.Length -gt 200) { SendJson $ctx 400 @{ ok = $false; error = "Sifre en az 8 karakter olmali." }; return }
    $u = Find-User $eposta
    if (-not $u) {
        $u = @{ eposta = $eposta; ad = $ad; tuz = ""; ozet = ""; tur = 120000; rol = "yonetici"; yetkiler = [string[]]$allPerms; aktif = $true; olusturma = (Get-Date).ToString("o") }
        [void]$script:users.Add($u)
    } else {
        $u.ad = $ad; $u.rol = "yonetici"; $u.yetkiler = [string[]]$allPerms; $u.aktif = $true
    }
    Set-Sifre $u $sifre
    Save-Users
    [void](New-Session $ctx $eposta)
    Log "Ilk yonetici olusturuldu: $eposta ($ip)"
    SendJson $ctx 200 (Ben-Nesne2 $u $false)
}

function Kullanici-Ozet($u) {
    return @{ eposta = $u.eposta; ad = $u.ad; rol = $u.rol; yetkiler = [string[]]@($u.yetkiler); aktif = [bool]$u.aktif; olusturma = $u.olusturma }
}

function Invoke-Kullanicilar($ctx) {
    $me = Yetki-Gerek $ctx "yonetici"
    if (-not $me) { return }
    if ($ctx.Request.HttpMethod -ne "POST") {
        $liste = @()
        foreach ($u in $script:users) { $liste += , (Kullanici-Ozet $u) }
        SendJson $ctx 200 @{ ok = $true; kullanicilar = $liste; izinler = [string[]]$allPerms }
        return
    }
    $b = Read-JsonBody $ctx
    $islem = [string](Get-F $b "islem")
    $eposta = ([string](Get-F $b "eposta")).Trim().ToLowerInvariant()
    $ip = (Get-IstemciIp $ctx)
    if ($islem -eq "ekle") {
        $ad = ([string](Get-F $b "ad")).Trim()
        $sifre = [string](Get-F $b "sifre")
        $rol = $(if ([string](Get-F $b "rol") -eq "yonetici") { "yonetici" } else { "kullanici" })
        if (-not (Test-Eposta $eposta)) { SendJson $ctx 400 @{ ok = $false; error = "E-posta gecersiz." }; return }
        if (-not $ad -or $ad.Length -gt 60) { SendJson $ctx 400 @{ ok = $false; error = "Ad gecersiz." }; return }
        if ($sifre.Length -lt 8 -or $sifre.Length -gt 200) { SendJson $ctx 400 @{ ok = $false; error = "Sifre en az 8 karakter olmali." }; return }
        if (Find-User $eposta) { SendJson $ctx 409 @{ ok = $false; error = "Bu e-posta zaten kayitli." }; return }
        $u = @{ eposta = $eposta; ad = $ad; tuz = ""; ozet = ""; tur = 120000; rol = $rol; yetkiler = (Clean-Perms (Get-F $b "yetkiler")); aktif = $true; olusturma = (Get-Date).ToString("o") }
        Set-Sifre $u $sifre
        [void]$script:users.Add($u)
        Save-Users
        Log "Kullanici eklendi: $eposta, $rol ($($me.eposta) $ip)"
        SendJson $ctx 200 @{ ok = $true }
        return
    }
    $u = Find-User $eposta
    if (-not $u) { SendJson $ctx 404 @{ ok = $false; error = "Kullanici bulunamadi." }; return }
    if ($islem -eq "guncelle") {
        $ad = ([string](Get-F $b "ad")).Trim()
        if (-not $ad -or $ad.Length -gt 60) { $ad = $u.ad }
        $rol = $(if ([string](Get-F $b "rol") -eq "yonetici") { "yonetici" } else { "kullanici" })
        $aktif = $(if ($null -ne (Get-F $b "aktif")) { [bool](Get-F $b "aktif") } else { $u.aktif })
        if ($u.eposta -eq $me.eposta -and -not $aktif) { SendJson $ctx 400 @{ ok = $false; error = "Kendi hesabinizi pasif yapamazsiniz." }; return }
        if ($u.rol -eq "yonetici" -and $u.aktif -and ($rol -ne "yonetici" -or -not $aktif) -and (Count-ActiveAdmins $u.eposta) -eq 0) {
            SendJson $ctx 400 @{ ok = $false; error = "Son yonetici degistirilemez." }
            return
        }
        $u.ad = $ad; $u.rol = $rol; $u.aktif = $aktif
        $u.yetkiler = Clean-Perms (Get-F $b "yetkiler")
        Save-Users
        if (-not $aktif) { Remove-Sessions $u.eposta "" }
        Log "Kullanici guncellendi: $eposta ($($me.eposta) $ip)"
        SendJson $ctx 200 @{ ok = $true }
        return
    }
    if ($islem -eq "sifre") {
        $sifre = [string](Get-F $b "sifre")
        if ($sifre.Length -lt 8 -or $sifre.Length -gt 200) { SendJson $ctx 400 @{ ok = $false; error = "Sifre en az 8 karakter olmali." }; return }
        Set-Sifre $u $sifre
        Save-Users
        Remove-Sessions $u.eposta $(if ($u.eposta -eq $me.eposta) { [string]$me.oturum } else { "" })
        Log "Kullanici sifresi sifirlandi: $eposta ($($me.eposta) $ip)"
        SendJson $ctx 200 @{ ok = $true }
        return
    }
    if ($islem -eq "sil") {
        if ($u.eposta -eq $me.eposta) { SendJson $ctx 400 @{ ok = $false; error = "Kendi hesabinizi silemezsiniz." }; return }
        if ($u.rol -eq "yonetici" -and $u.aktif -and (Count-ActiveAdmins $u.eposta) -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Son yonetici silinemez." }; return }
        [void]$script:users.Remove($u)
        Save-Users
        Remove-Sessions $u.eposta ""
        Log "Kullanici silindi: $eposta ($($me.eposta) $ip)"
        SendJson $ctx 200 @{ ok = $true }
        return
    }
    SendJson $ctx 400 @{ ok = $false; error = "Islem gecersiz." }
}

function Invoke-Sifrem($ctx) {
    $me = Yetki-Gerek $ctx ""
    if (-not $me) { return }
    $b = Read-JsonBody $ctx
    $ip = (Get-IstemciIp $ctx)
    $yeni = [string](Get-F $b "yeni")
    if (Test-Giris-Kilit $ctx $me.eposta $ip) { return }
    $u = Find-User $me.eposta
    if (-not (Test-Sifre $u ([string](Get-F $b "eski")))) {
        Giris-Hata $me.eposta $ip
        SendJson $ctx 401 @{ ok = $false; error = "Mevcut sifre yanlis." }
        return
    }
    if ($yeni.Length -lt 8 -or $yeni.Length -gt 200) { SendJson $ctx 400 @{ ok = $false; error = "Sifre en az 8 karakter olmali." }; return }
    Set-Sifre $u $yeni
    Save-Users
    Remove-Sessions $u.eposta ([string]$me.oturum)
    Log "Sifre degisti: $($u.eposta) ($ip)"
    SendJson $ctx 200 @{ ok = $true }
}

try { Load-Users } catch { Log "Kullanicilar okunamadi: $($_.Exception.Message)" }
try { Load-Sessions } catch { Log "Oturumlar okunamadi: $($_.Exception.Message)" }

function Read-JsonBody($ctx, [int]$limit = 20000) {
    if ($ctx.Request.ContentLength64 -gt $limit) { throw "istek cok buyuk" }
    $reader = New-Object System.IO.StreamReader($ctx.Request.InputStream, [System.Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd()
    $reader.Close()
    return $ser.DeserializeObject($text)
}

function Get-Units([int]$birimInd) {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sb = New-Object System.Text.StringBuilder
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT s.IND AS STOK, s.MALINCINSI, s.STOKKODU, s.ANABIRIM, b.IND, b.BIRIMADI, b.ACIKLAMA, b.CARPAN, b.AGIRLIK, b.BARCODE, CASE WHEN ISNULL(b.SATISFIYATI1, 0) > 0 THEN b.SATISFIYATI1 ELSE ISNULL(b.SATISFIYATI, 0) END AS FIYAT FROM dbo.F0101TBLBIRIMLEREX b JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE b.STOKNO = (SELECT STOKNO FROM dbo.F0101TBLBIRIMLEREX WHERE IND = @ind) ORDER BY CASE WHEN b.IND = s.ANABIRIM THEN 0 ELSE 1 END, b.IND"
        [void]$cmd.Parameters.AddWithValue("@ind", $birimInd)
        $r = $cmd.ExecuteReader()
        $i = 0
        while ($r.Read()) {
            if ($i -eq 0) {
                $ana = 0
                if (-not ($r["ANABIRIM"] -is [DBNull])) { $ana = [int]$r["ANABIRIM"] }
                [void]$sb.Append('{"ok":true,"stok":').Append([int]$r["STOK"]).Append(',"ad":').Append((J ([string]$r["MALINCINSI"]))).Append(',"kod":').Append((J ([string]$r["STOKKODU"]))).Append(',"anaBirim":').Append($ana).Append(',"birimler":[')
            } else { [void]$sb.Append(',') }
            $carpan = 0; if (-not ($r["CARPAN"] -is [DBNull])) { $carpan = [double]$r["CARPAN"] }
            $agirlik = 0; if (-not ($r["AGIRLIK"] -is [DBNull])) { $agirlik = [double]$r["AGIRLIK"] }
            [void]$sb.Append('{"ind":').Append([int]$r["IND"]).Append(',"birim":').Append((J ([string]$r["BIRIMADI"]))).Append(',"aciklama":').Append((J ([string]$r["ACIKLAMA"]))).Append(',"carpan":').Append((N $carpan)).Append(',"agirlik":').Append((N $agirlik)).Append(',"barkod":').Append((J ([string]$r["BARCODE"]).Trim())).Append(',"fiyat":').Append((N $r["FIYAT"])).Append('}')
            $i++
        }
        $r.Close()
        if ($i -eq 0) { return $null }
        [void]$sb.Append(']}')
    } finally {
        $conn.Close()
    }
    return ,([System.Text.Encoding]::UTF8.GetBytes($sb.ToString()))
}

$clFile = Join-Path $root "cl.txt"

function Get-CLMdb {
    try { if (Test-Path $clFile) { $p = ([System.IO.File]::ReadAllText($clFile)).Trim(); if ($p -and (Test-Path -LiteralPath $p)) { return $p } } } catch { }
    return ""
}

$clPwFile = Join-Path $root "clpw.txt"
function Get-CLPw { try { if (Test-Path $clPwFile) { return ([System.IO.File]::ReadAllText($clPwFile)).TrimEnd("`r", "`n") } } catch { }; return "" }

function Invoke-CL([int]$plu, [decimal]$price) {
    $mdb = Get-CLMdb
    if (-not $mdb) { return $null }
    $helper = Join-Path $root "cl-yaz.ps1"
    if (-not (Test-Path $helper)) { return "ERR yardimci-yok" }
    $ps32 = Join-Path $env:SystemRoot "SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $ps32)) { $ps32 = "powershell.exe" }
    try {
        $env:FG_CLPW = Get-CLPw
        $out = & $ps32 -NoProfile -ExecutionPolicy Bypass -File $helper -Mdb $mdb -Item $plu -Price ($price.ToString([System.Globalization.CultureInfo]::InvariantCulture)) 2>&1
        $env:FG_CLPW = ""
        return ([string](@($out) | Where-Object { $_ } | Select-Object -Last 1)).Trim()
    } catch {
        $env:FG_CLPW = ""
        return "ERR $($_.Exception.Message)"
    }
}

function Invoke-CLSend([int]$item, [int]$plu = 0) {
    $mdb = Get-CLMdb
    if (-not $mdb) { return @() }
    $helper = Join-Path $root "cl-terazi-gonder.ps1"
    if (-not (Test-Path $helper)) { return @("ERR yardimci-yok") }
    $ps32 = Join-Path $env:SystemRoot "SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $ps32)) { $ps32 = "powershell.exe" }
    try {
        $env:FG_CLPW = Get-CLPw
        $out = & $ps32 -NoProfile -ExecutionPolicy Bypass -File $helper -Mdb $mdb -Item $item -Plu $plu 2>&1
        $env:FG_CLPW = ""
        return @(@($out) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
    } catch {
        $env:FG_CLPW = ""
        return @("ERR $($_.Exception.Message)")
    }
}

$script:clList = $null
$script:clListAt = [datetime]::MinValue

function Get-CLList {
    if ($script:clList -and ((Get-Date) - $script:clListAt).TotalSeconds -lt 60) { return $script:clList }
    $mdb = Get-CLMdb
    if (-not $mdb) { throw "CL veritabani ayarli degil." }
    $helper = Join-Path $root "cl-yaz.ps1"
    if (-not (Test-Path $helper)) { throw "cl-yaz.ps1 yok." }
    $ps32 = Join-Path $env:SystemRoot "SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $ps32)) { $ps32 = "powershell.exe" }
    try {
        $env:FG_CLPW = Get-CLPw
        $out = @(& $ps32 -NoProfile -ExecutionPolicy Bypass -File $helper -Mdb $mdb -Liste 2>&1 | ForEach-Object { [string]$_ })
    } finally { $env:FG_CLPW = "" }
    if (-not ($out | Where-Object { $_ -eq "OK liste" })) { throw ("CL okunamadi: " + (($out | Select-Object -Last 1) -join "")) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('{"ok":true,"urunler":[')
    $first = $true
    foreach ($l in $out) {
        $p = $l -split "`t"
        if ($p.Count -lt 6 -or $p[0] -ne "PLU") { continue }
        $ad = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p[5]))
        if (-not $first) { [void]$sb.Append(",") }
        $first = $false
        [void]$sb.Append(('{{"plu":{0},"kod":{1},"bolum":{2},"fiyat":{3},"ad":{4}}}' -f [int64]$p[1], [int64]$p[2], [int]$p[3], $p[4], (J $ad)))
    }
    [void]$sb.Append("]}")
    $script:clList = [System.Text.Encoding]::UTF8.GetBytes($sb.ToString())
    $script:clListAt = Get-Date
    return $script:clList
}

function Format-Send($lines, [string]$etiket) {
    $okIp = @{}; $badIp = @{}
    foreach ($l in $lines) {
        $pp = $l -split " "
        if ($pp.Count -lt 2) { continue }
        if ($pp[0] -eq "OK") { $okIp[$pp[1]] = 1 } elseif ($pp[0] -eq "FAIL") { $badIp[$pp[1]] = 1 }
    }
    foreach ($k in @($badIp.Keys)) { if ($okIp.ContainsKey($k)) { $okIp.Remove($k) } }
    $allN = $okIp.Count + $badIp.Count
    $okN = $okIp.Count
    if ($allN -eq 0) { return "CL veritabani guncellendi, terazilere gonderilemedi. CL Works'te Gonder'e basin." }
    if ($okN -eq $allN) { return "Terazilere gonderildi ($okN/$allN terazi, $etiket)." }
    if ($okN -gt 0) { return "$okN/$allN teraziye gonderildi. Ulasilamayanlar: " + ((@($badIp.Keys) | Sort-Object) -join ", ") + ". Onlar acilinca CL Works'te Gonder'e basin." }
    return "CL veritabani guncellendi ama hicbir teraziye ulasilamadi. CL Works'te Gonder'e basin."
}

function Invoke-CLAdd([int]$plu, [int]$item, [decimal]$price, [string]$ad, [int]$tip, [int]$icerik, [int]$skt) {
    $mdb = Get-CLMdb
    if (-not $mdb) { return "ERR cl-yok" }
    $helper = Join-Path $root "cl-yaz.ps1"
    if (-not (Test-Path $helper)) { return "ERR yardimci-yok" }
    $ps32 = Join-Path $env:SystemRoot "SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $ps32)) { $ps32 = "powershell.exe" }
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($ad))
    $fiyat = $price.ToString([System.Globalization.CultureInfo]::InvariantCulture)
    try {
        $env:FG_CLPW = Get-CLPw
        $out = & $ps32 -NoProfile -ExecutionPolicy Bypass -File $helper -Mdb $mdb -Ekle -Plu $plu -Item $item -Price $fiyat -NameB64 $b64 -PluType $tip -Ingredient $icerik -SellBy $skt 2>&1
        return ([string](@($out) | Where-Object { $_ } | Select-Object -Last 1)).Trim()
    } catch {
        return "ERR $($_.Exception.Message)"
    } finally { $env:FG_CLPW = "" }
}

function Get-CLUsed {
    $script:clList = $null
    $j = $ser.DeserializeObject([System.Text.Encoding]::UTF8.GetString((Get-CLList)))
    $used = @{}
    foreach ($u in $j["urunler"]) { if ([int]$u["bolum"] -eq 1) { $used[[int]$u["plu"]] = [string]$u["ad"] } }
    return $used
}

$ozelNo = @(1, 2, 3, 4, 5, 6, 7, 9, 10)

function Get-Ozel([int]$stok) {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT STOKKODU, MALINCINSI, " + (($ozelNo | ForEach-Object { "KOD$_" }) -join ", ") + " FROM dbo.F0101TBLSTOKLAR WHERE IND = @s"
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        $r = $cmd.ExecuteReader()
        try {
            if (-not $r.Read()) { return $null }
            $parts = foreach ($n in $ozelNo) { $v = if ($r["KOD$n"] -is [DBNull]) { "" } else { ([string]$r["KOD$n"]).Trim() }; '"' + $n + '":' + (J $v) }
            $json = '{"ok":true,"stok":' + $stok + ',"ad":' + (J ([string]$r["MALINCINSI"])) + ',"ozel":{' + ($parts -join ",") + '}}'
            return ,([System.Text.Encoding]::UTF8.GetBytes($json))
        } finally { $r.Close() }
    } finally { $conn.Close() }
}

function Set-Ozel($ctx) {
    $u = Yetki-Gerek $ctx "ekle"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $stok = [int]$b["stok"]
    $oz = $b["ozel"]
    if ($stok -le 0 -or -not $oz) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
    $vals = @{}
    foreach ($n in $ozelNo) {
        if (-not $oz.ContainsKey("$n")) { continue }
        $v = ([string]$oz["$n"]).Trim()
        if ($v.Length -gt 100) { SendJson $ctx 400 @{ ok = $false; error = "Ozel kod cok uzun (en fazla 100 karakter)." }; return }
        $vals["$n"] = $v
    }
    if ($vals.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Degisiklik yok." }; return }
    $keys = @($vals.Keys | Sort-Object { [int]$_ })
    $sql = "SET XACT_ABORT ON; BEGIN TRAN; UPDATE dbo.F0101TBLSTOKLAR SET " + (($keys | ForEach-Object { "KOD$_ = NULLIF(@k$_, N'')" }) -join ", ") + " WHERE IND = @s; DECLARE @n int = @@ROWCOUNT; "
    foreach ($k in $keys) { $sql += "IF @n = 1 AND @k$k <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = $k AND KOD = @k$k) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k$k, $k); " }
    $sql += "COMMIT; SELECT @n;"
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        foreach ($k in $keys) { [void]$cmd.Parameters.AddWithValue("@k$k", [string]$vals[$k]) }
        $n = [int]$cmd.ExecuteScalar()
    } finally { $conn.Close() }
    if ($n -ne 1) { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." }; return }
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    $ozet = ($keys | ForEach-Object { "KOD$_=" + $vals[$_] }) -join " "
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};OZELKOD;{1};{2};{3}" -f (Get-Date), $stok, $ozet.Replace(";", " "), $ip) -Encoding UTF8
    Log "Ozel kod degisti: stok $stok, $ozet ($ip)"
    SendJson $ctx 200 @{ ok = $true }
}

function Set-UrunAd($ctx) {
    $u = Yetki-Gerek $ctx "ekle"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $stok = [int]$b["stok"]
    $ad = ([regex]::Replace([string]$b["ad"], "\s+", " ")).Trim()
    if ($stok -le 3) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz urun." }; return }
    if ($ad.Length -lt 2 -or $ad.Length -gt 100) { SendJson $ctx 400 @{ ok = $false; error = "Ad 2-100 karakter olmali." }; return }
    $sql = "SET XACT_ABORT ON; BEGIN TRAN; DECLARE @eski nvarchar(400) = (SELECT MALINCINSI FROM dbo.F0101TBLSTOKLAR WITH (UPDLOCK) WHERE IND = @s); UPDATE dbo.F0101TBLSTOKLAR SET MALINCINSI = @ad WHERE IND = @s; DECLARE @n int = @@ROWCOUNT; COMMIT; SELECT @n AS n, @eski AS eski;"
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $n = 0
    $eski = ""
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        [void]$cmd.Parameters.AddWithValue("@ad", $ad)
        $r = $cmd.ExecuteReader()
        try {
            if ($r.Read()) {
                $n = [int]$r["n"]
                if (-not ($r["eski"] -is [DBNull])) { $eski = [string]$r["eski"] }
            }
        } finally { $r.Close() }
    } catch {
        if ($_.Exception.Message -match "truncated|kesil") { SendJson $ctx 400 @{ ok = $false; error = "Ad Vega icin cok uzun, kisaltin." }; return }
        throw
    } finally { $conn.Close() }
    if ($n -ne 1) { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." }; return }
    $script:cache = $null
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};URUNAD;{1};{2};{3};{4}" -f (Get-Date), $stok, $eski.Replace(";", " "), $ad.Replace(";", " "), $ip) -Encoding UTF8
    Log "Urun adi degisti: stok $stok, $eski -> $ad ($ip)"
    SendJson $ctx 200 @{ ok = $true; ad = $ad }
}

$script:icerikCache = $null
$script:icerikAt = [datetime]::MinValue

function Invoke-CLHelper([string[]]$argList) {
    $mdb = Get-CLMdb
    if (-not $mdb) { throw "CL veritabani ayarli degil." }
    $helper = Join-Path $root "cl-yaz.ps1"
    if (-not (Test-Path $helper)) { throw "cl-yaz.ps1 yok." }
    $ps32 = Join-Path $env:SystemRoot "SysWOW64\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path $ps32)) { $ps32 = "powershell.exe" }
    try {
        $env:FG_CLPW = Get-CLPw
        return @(& $ps32 -NoProfile -ExecutionPolicy Bypass -File $helper -Mdb $mdb @argList 2>&1 | ForEach-Object { [string]$_ })
    } finally { $env:FG_CLPW = "" }
}

function Get-Icerikler {
    if ($script:icerikCache -and ((Get-Date) - $script:icerikAt).TotalSeconds -lt 60) { return $script:icerikCache }
    $out = Invoke-CLHelper @("-IcerikListe")
    if (-not ($out | Where-Object { $_ -eq "OK icerik-liste" })) { throw ("CL okunamadi: " + (($out | Select-Object -Last 1) -join "")) }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($l in $out) {
        $p = $l -split "`t"
        if ($p.Count -lt 3 -or $p[0] -ne "ING") { continue }
        $t = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p[2]))
        [void]$parts.Add(('{"kod":' + [int]$p[1] + ',"metin":' + (J $t) + '}'))
    }
    $script:icerikCache = [System.Text.Encoding]::UTF8.GetBytes('{"ok":true,"icerikler":[' + ($parts -join ",") + ']}')
    $script:icerikAt = Get-Date
    return $script:icerikCache
}

$paketFile = Join-Path $root "paket-terazi.txt"
function Get-PaketTerazileri {
    $txt = "192.168.1.153,192.168.1.204"
    try { if (Test-Path $paketFile) { $t = ([System.IO.File]::ReadAllText($paketFile)).Trim(); if ($t) { $txt = $t } } } catch { }
    return @($txt -split '[,;\s]+' | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' })
}

function Build-IcerikPaket([int]$kod, [string]$metin) {
    $enc = [System.Text.Encoding]::GetEncoding(1254)
    $t = $enc.GetBytes(($metin -replace "`r`n", "`n"))
    $bas = [System.Text.Encoding]::ASCII.GetBytes(("X=00.D={0:X3}." -f $t.Length))
    $body = New-Object byte[] ($bas.Length + $t.Length)
    [Array]::Copy($bas, 0, $body, 0, $bas.Length)
    [Array]::Copy($t, 0, $body, $bas.Length, $t.Length)
    $cs = 0
    foreach ($b in $body) { $cs = $cs -bxor $b }
    $hdr = [System.Text.Encoding]::ASCII.GetBytes(("W30F01,{0:X4}L{1:X3}:" -f $kod, $body.Length))
    $pk = New-Object byte[] ($hdr.Length + $body.Length + 1)
    [Array]::Copy($hdr, 0, $pk, 0, $hdr.Length)
    [Array]::Copy($body, 0, $pk, $hdr.Length, $body.Length)
    $pk[$pk.Length - 1] = [byte]$cs
    return , $pk
}

function Send-Paket([string]$ip, [byte[]]$pk, [string]$beklenen) {
    $cl = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $cl.BeginConnect($ip, 20304, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(3000)) { return "baglanti zaman asimi" }
        $cl.EndConnect($iar)
        $cl.ReceiveTimeout = 4000; $cl.SendTimeout = 4000
        $ns = $cl.GetStream()
        $ns.Write($pk, 0, $pk.Length); $ns.Flush()
        $buf = New-Object byte[] 256
        $txt = ""
        $t0 = Get-Date
        while (((Get-Date) - $t0).TotalMilliseconds -lt 4000) {
            if ($ns.DataAvailable) {
                $n = $ns.Read($buf, 0, 256)
                for ($i = 0; $i -lt $n; $i++) { if ($buf[$i] -ge 32 -and $buf[$i] -lt 127) { $txt += [char]$buf[$i] } }
                if ($txt -match 'W\d\d:O\d+') { break }
            } else { Start-Sleep -Milliseconds 80 }
        }
        if ($txt -match [regex]::Escape($beklenen)) { return "OK" }
        if ($txt) { return "cevap=$txt" }
        return "cevap yok"
    } catch { return $_.Exception.Message } finally { $cl.Close() }
}

function Send-Icerik([int]$kod, [string]$metin) {
    $pk = Build-IcerikPaket $kod $metin
    $sonuc = New-Object System.Collections.Generic.List[string]
    foreach ($ip in (Get-PaketTerazileri)) {
        $r = Send-Paket $ip $pk "W30:O0001"
        Log "Icerik $kod -> $ip : $r"
        [void]$sonuc.Add($(if ($r -eq "OK") { "OK $ip" } else { "FAIL $ip $r" }))
    }
    return , $sonuc
}

function Set-Icerik($ctx) {
    $u = Yetki-Gerek $ctx "icerik"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $kod = [int]$b["kod"]
    $metin = [string]$b["metin"]
    if ($kod -le 0 -or $kod -gt 9999) { SendJson $ctx 400 @{ ok = $false; error = "Icerik kodu 1-9999 olmali." }; return }
    if (-not $metin.Trim() -or $metin.Length -gt 3000) { SendJson $ctx 400 @{ ok = $false; error = "Icerik metni bos ya da cok uzun." }; return }
    $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($metin))
    $res = (Invoke-CLHelper @("-IcerikYaz", "-Item", "$kod", "-TextB64", $b64) | Where-Object { $_ } | Select-Object -Last 1)
    $script:icerikCache = $null
    if (-not ($res -like "OK icerik-*")) { Log "Icerik yazilamadi: $kod -> $res"; SendJson $ctx 500 @{ ok = $false; error = "CL'ye yazilamadi: $res" }; return }
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};ICERIK;{1};{2};{3}" -f (Get-Date), $kod, ($res -split " ")[1], $ip) -Encoding UTF8
    Log "Icerik kaydedildi: $kod ($res, $ip)"
    $teraziMesaj = ""
    if ([bool]$b["gonder"]) {
        $lines = Send-Icerik $kod $metin
        $ok = @($lines | Where-Object { $_ -like "OK *" } | ForEach-Object { ($_ -split " ")[1] })
        $bad = @($lines | Where-Object { $_ -like "FAIL *" } | ForEach-Object { ($_ -split " ")[1] })
        if ($bad.Count -eq 0 -and $ok.Count -gt 0) { $teraziMesaj = "Paket terazilerine gonderildi (" + ($ok -join ", ") + ")." }
        elseif ($ok.Count -gt 0) { $teraziMesaj = "Gonderildi: " + ($ok -join ", ") + ". Ulasilamadi: " + ($bad -join ", ") + ", onlar icin CL Works'te Gonder'e basin." }
        else { $teraziMesaj = "Paket terazilerine ulasilamadi (" + ($bad -join ", ") + "). CL Works'te Gonder'e basin." }
    }
    SendJson $ctx 200 @{ ok = $true; kod = $kod; yeni = [bool]($res -like "OK icerik-eklendi*"); teraziMesaj = [string]$teraziMesaj }
}

function Add-Unit($ctx) {
    $u = Yetki-Gerek $ctx "ekle"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $stok = [int]$b["stok"]
    $birim = ([string]$b["birim"]).Trim().ToUpperInvariant()
    $barkod = ([string]$b["barkod"]).Trim()
    $agirlik = [decimal]$b["agirlik"]
    $fiyat = [decimal]$b["fiyat"]
    if ($stok -le 0 -or -not $birim -or $birim.Length -gt 30) { SendJson $ctx 400 @{ ok = $false; error = "Birim adi gecersiz." }; return }
    if (-not $barkod -or $barkod.Length -gt 50) { SendJson $ctx 400 @{ ok = $false; error = "Barkod bos ya da cok uzun." }; return }
    if ($agirlik -lt 0 -or $agirlik -gt 1000) { SendJson $ctx 400 @{ ok = $false; error = "Agirlik gecersiz." }; return }
    if ($fiyat -le 0 -or $fiyat -ge 1000000) { SendJson $ctx 400 @{ ok = $false; error = "Fiyat gecersiz." }; return }
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sonuc = 0; $neden = ""; $adOut = ""
    try {
        $conn.Open()
        $cc = $conn.CreateCommand()
        $cc.CommandText = "SELECT c.name FROM sys.columns c JOIN sys.types t ON t.user_type_id = c.user_type_id WHERE c.object_id = OBJECT_ID('dbo.F0101TBLBIRIMLEREX') AND c.is_identity = 0 AND c.is_computed = 0 AND t.name NOT IN ('timestamp', 'rowversion') ORDER BY c.column_id"
        $cr = $cc.ExecuteReader()
        $cols = New-Object System.Collections.Generic.List[string]
        while ($cr.Read()) { [void]$cols.Add([string]$cr[0]) }
        $cr.Close()
        $over = @{
            BIRIMADI = "@birim"; AGIRLIK = "@agirlik"; BARCODE = "@barkod"
            BARCODESTD = "CASE WHEN LEN(@barkod) = 13 AND @barkod NOT LIKE '%[^0-9]%' THEN 1 WHEN t.IND = @ana AND t.BARCODESTD = 5 THEN 0 ELSE t.BARCODESTD END"
            VARSAYILAN = "0"; ANABIRIM = "0"; SATISFIYATI1 = "@fiyat"; SATISFIYATI2 = "0"; SATISFIYATI3 = "0"
            ESKIFIYAT1 = "0"; ESKIFIYAT2 = "0"; ESKIFIYAT3 = "0"; FIYATDEGISMETARIHI1 = "GETDATE()"
        }
        $sel = ($cols | ForEach-Object { if ($over.ContainsKey($_)) { $over[$_] } else { "t.[" + $_ + "]" } }) -join ", "
        $ins = ($cols | ForEach-Object { "[" + $_ + "]" }) -join ", "
        $sql = @"
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @ana int = (SELECT ANABIRIM FROM dbo.F0101TBLSTOKLAR WHERE IND = @s);
IF @ana IS NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'stok' AS neden, N'' AS ad; RETURN; END;
DECLARE @var nvarchar(200) = (SELECT TOP 1 s.MALINCINSI FROM dbo.F0101TBLBIRIMLEREX b WITH (UPDLOCK, HOLDLOCK) JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE b.BARCODE = @barkod);
IF @var IS NOT NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'barkod' AS neden, @var AS ad; RETURN; END;
DECLARE @tpl int = (SELECT TOP 1 IND FROM dbo.F0101TBLBIRIMLEREX WHERE STOKNO = @s AND IND <> @ana ORDER BY IND DESC);
IF @tpl IS NULL SET @tpl = @ana;
INSERT INTO dbo.F0101TBLBIRIMLEREX ($ins) SELECT $sel FROM dbo.F0101TBLBIRIMLEREX t WHERE t.IND = @tpl AND t.STOKNO = @s;
IF @@ROWCOUNT <> 1 BEGIN ROLLBACK; SELECT -1 AS sonuc, N'sablon' AS neden, N'' AS ad; RETURN; END;
DECLARE @yeni int = SCOPE_IDENTITY();
COMMIT;
SELECT @yeni AS sonuc, N'' AS neden, N'' AS ad;
"@
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        [void]$cmd.Parameters.AddWithValue("@birim", $birim)
        [void]$cmd.Parameters.AddWithValue("@barkod", $barkod)
        [void]$cmd.Parameters.AddWithValue("@agirlik", $agirlik)
        [void]$cmd.Parameters.AddWithValue("@fiyat", $fiyat)
        $r = $cmd.ExecuteReader()
        if ($r.Read()) { $sonuc = [int]$r["sonuc"]; $neden = [string]$r["neden"]; $adOut = [string]$r["ad"] }
        $r.Close()
    } finally { $conn.Close() }
    if ($sonuc -le 0) {
        $msg = "Birim eklenemedi."
        if ($neden -eq "barkod") { $msg = "Bu barkod zaten kayitli: $adOut" }
        elseif ($neden -eq "stok") { $msg = "Urun bulunamadi." }
        SendJson $ctx 409 @{ ok = $false; error = [string]$msg }
        return
    }
    $script:cache = $null
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};BIRIM;{1};{2};{3};{4};{5};{6}" -f (Get-Date), $stok, $birim, $agirlik, $barkod, $fiyat, $ip) -Encoding UTF8
    Log "Birim eklendi: stok $stok, $birim $agirlik kg, $barkod, $fiyat ($ip)"
    SendJson $ctx 200 @{ ok = $true; ind = [int]$sonuc }
}

$alanFile = Join-Path $root "alanadi.txt"
$script:alanBilgi = $null
$script:alanAt = [datetime]::MinValue

function Get-AlanAdi {
    if (-not (Test-Path $alanFile)) { return $null }
    $alan = ([System.IO.File]::ReadAllText($alanFile)).Trim().ToLowerInvariant()
    if (-not $alan -or $alan -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { return $null }
    if ($script:alanBilgi -and $script:alanBilgi.alan -eq $alan -and ((Get-Date) - $script:alanAt).TotalHours -lt 12) { return $script:alanBilgi }
    $bitis = $null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $r = Invoke-RestMethod -Uri ("https://rdap.org/domain/" + $alan) -TimeoutSec 15 -UseBasicParsing
        foreach ($e in @($r.events)) { if ($e.eventAction -eq "expiration") { $bitis = [datetime]$e.eventDate } }
    } catch { Log "Alan adi bitis tarihi okunamadi: $($_.Exception.Message)" }
    $script:alanBilgi = @{ alan = $alan; bitis = $bitis }
    $script:alanAt = Get-Date
    return $script:alanBilgi
}

$donemFile = Join-Path $root "donem.txt"
function Get-Donem {
    try {
        if (Test-Path $donemFile) { $d = ([System.IO.File]::ReadAllText($donemFile)).Trim(); if ($d -match '^F0101D\d{4}$') { return $d } }
    } catch { }
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT MAX(LEFT(name, 10)) FROM sys.tables WHERE name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLDEVGIRBASLIK'"
        $d = [string]$cmd.ExecuteScalar()
    } finally { $conn.Close() }
    if ($d -notmatch '^F0101D\d{4}$') { throw "Stok donemi bulunamadi." }
    return $d
}

function Get-StokBilgi([int]$stok) {
    $P = Get-Donem
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT s.MALINCINSI, s.STOKKODU, b.BIRIMADI, (SELECT ISNULL(SUM(e.ENVANTER), 0) FROM dbo.${P}TBLDEPOENVANTER e WHERE e.STOKNO = s.IND) AS KALAN FROM dbo.F0101TBLSTOKLAR s LEFT JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM WHERE s.IND = @s"
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        $r = $cmd.ExecuteReader()
        try {
            if (-not $r.Read()) { return $null }
            $json = '{"ok":true,"stok":' + $stok + ',"ad":' + (J ([string]$r["MALINCINSI"])) + ',"kod":' + (J ([string]$r["STOKKODU"])) + ',"birim":' + (J ([string]$r["BIRIMADI"])) + ',"kalan":' + (N $r["KALAN"]) + ',"donem":' + (J $P) + '}'
            return ,([System.Text.Encoding]::UTF8.GetBytes($json))
        } finally { $r.Close() }
    } finally { $conn.Close() }
}

function Add-StokGiris($ctx) {
    $u = Yetki-Gerek $ctx "stok"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $stok = [int]$b["stok"]
    $miktar = [decimal]$b["miktar"]
    if ($stok -le 0) { SendJson $ctx 400 @{ ok = $false; error = "Urun secilmedi." }; return }
    if ($miktar -le 0 -or $miktar -gt 100000) { SendJson $ctx 400 @{ ok = $false; error = "Miktar 0 ile 100000 arasinda olmali." }; return }
    $P = Get-Donem
    $sql = @"
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @now datetime = GETDATE();
DECLARE @gun datetime = DATEADD(day, DATEDIFF(day, 0, @now), 0);
DECLARE @sn datetime = DATEADD(ms, -DATEPART(ms, @now), @now);
DECLARE @ad nvarchar(400), @kod nvarchar(100), @tip int, @alis decimal(28, 8), @akdv int, @bi int, @badi nvarchar(100), @satis decimal(28, 8), @bkdv decimal(28, 8), @dahil bit;
SELECT @ad = s.MALINCINSI, @kod = s.STOKKODU, @tip = ISNULL(s.STOKTIPI, 0), @alis = ISNULL(s.ALISFIYATI, 0), @akdv = ISNULL(s.ALISKDVORANI, 0),
       @bi = b.IND, @badi = b.BIRIMADI, @satis = ISNULL(b.SATISFIYATI1, 0), @bkdv = ISNULL(b.KDV, 0), @dahil = ISNULL(b.KDVDAHIL, 0)
FROM dbo.F0101TBLSTOKLAR s JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM WHERE s.IND = @s;
IF @ad IS NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'stok' AS belge, CAST(0 AS decimal(28, 8)) AS kalan; RETURN; END;
DECLARE @no int = (SELECT ISNULL(MAX(CASE WHEN BELGENO LIKE 'A%' AND LEN(BELGENO) BETWEEN 2 AND 12 AND SUBSTRING(BELGENO, 2, 20) NOT LIKE '%[^0-9]%' THEN CAST(SUBSTRING(BELGENO, 2, 20) AS int) END), 0) + 1 FROM dbo.${P}TBLDEVGIRBASLIK WITH (UPDLOCK, HOLDLOCK));
DECLARE @belge nvarchar(20) = N'A' + RIGHT(N'0000000' + CAST(@no AS nvarchar(10)), 7);
DECLARE @firma int = 2, @oz1 nvarchar(100) = N'MERKEZ', @oz2 nvarchar(100) = N'MERKEZ', @user int = 100, @hdepo int = 1;
SELECT TOP 1 @firma = ISNULL(FIRMANO, 2), @oz1 = ISNULL(OZELKOD1, N'MERKEZ'), @oz2 = ISNULL(OZELKOD2, N'MERKEZ'), @user = ISNULL(USERNO, 100), @hdepo = ISNULL(HAREKETDEPOSU, 1)
FROM dbo.${P}TBLDEVGIRBASLIK WHERE BELGETIPI = 90 AND TUTAR IS NOT NULL ORDER BY IND DESC;
DECLARE @top decimal(28, 8) = @miktar * @alis;
DECLARE @tutar decimal(28, 8) = @top * (1 + @akdv / 100.0);
DECLARE @fiyati decimal(28, 8) = CASE WHEN @dahil = 1 AND @bkdv > -100 THEN ROUND(CAST(@satis AS decimal(20, 8)) / CAST(1 + @bkdv / 100.0 AS decimal(10, 6)), 8, 1) ELSE @satis END;
INSERT INTO dbo.${P}TBLDEVGIRBASLIK (FIRMAADI, TUTAR, BELGENO, TARIH, KDV, AK, ENVANTERUPDATE, ODEMETARIHI, ODMODIFIED, ALTBELGENO, ALTBELGETARIHI, ALT1, ALT2, ALT3, ALT4, DEPO, SUCCESS, OZELKOD, OZELKOD1, OZELKOD2,
  KALEM1, KALEM2, KALEM3, KALEM4, IADE, IPTAL, CONVERTED, CREDATE, LADATE, FIRMANO, PARABIRIMI, KUR, YUVARLAMA, ALLOWYUVARLAMA, ODENEN, GIRIS, BELGETIPI, EKBELGETIPI, SELECTED,
  MASRAF1, MASRAF2, MASRAF3, MASRAF4, MASRAFKDV1, MASRAFKDV2, MASRAFKDV3, MASRAFKDV4, ENTEGRE, USERNO, KDVISK, SATISSEKLI, ARATOPLAM, KONSOLIDE, ODEMEOPSIYONU, TEVKIFATORAN, STATUS,
  YURTDISI, MUHASEBELESMEYECEK, OZELKOD3, OZELKOD4, HAREKETDEPOSU, KAYNAK, OZELKOD5, OZELKOD6, OZELKOD7, OZELKOD8, OZELKOD9, STOKHAREKETEYAZ, CARIHAREKETEYAZ, UID)
VALUES (NULL, @tutar, @belge, @gun, 0, 0, NULL, @gun, 0, NULL, NULL, 0, 0, 0, 0, NULL, NULL, NULL, @oz1, @oz2,
  NULL, NULL, NULL, NULL, 0, 0, 0, @sn, @sn, @firma, N'TL', 1, 0, 0, 0, 1, 90, 0, NULL,
  0, 0, 0, 0, 0, 0, 0, 0, 0, @user, NULL, 0, @top, NULL, NULL, NULL, NULL,
  0, 0, NULL, NULL, @hdepo, 0, NULL, NULL, NULL, NULL, NULL, 1, 1, N'{' + CAST(NEWID() AS nvarchar(40)) + N'}');
DECLARE @bas int = SCOPE_IDENTITY();
INSERT INTO dbo.${P}TBLDEVGIRHAREKET (TARIH, DETAY, SELECTED, EVRAKNO, FIRMANO, STOKNO, MALINCINSI, STOKKODU, STOKTIPI, MIKTAR, BIRIMMIKTAR, BIRIM, BIRIMEX, KDV, KDVTUTARI,
  ISK1, ISK2, ISK3, ISK4, AFIYATI, FIYATI, GERCEKTOPLAM, DEPO, PERSONEL, PIRIM, OPSIYON, PROMOSYON, SATISKOSULU, SERIMIKTAR, ENVANTER, KARSISTOKKODU, KARSIBARKOD, TERMIN, TAKSIT,
  PARABIRIMI, KUR, BARKOD, PESINAT, MASRAF, MASRAFKDV, ACIKLAMA, OIV, INDIRIM, OTV, HURDAINDIRIMI, GUMRUKVERGISI, DIGERVERGILER, MIKTARSTR, GK, GRUPMIKTAR, ISK5, ISK6, UID, SATIRNO)
VALUES (@gun, 0, NULL, @bas, @firma, @s, @ad, @kod, @tip, @miktar, 1, @badi, @bi, @akdv, NULL,
  0, 0, 0, 0, @alis, @fiyati, @top, @hdepo, 0, 0, 0, 0, 1, 1, @miktar, N'', NULL, NULL, NULL,
  N'TL', 1, N'', NULL, 0, NULL, NULL, 0, 0, 0, NULL, NULL, NULL, NULL, CHECKSUM(NEWID()), 1, 0, 0, NULL, NULL);
DECLARE @har int = SCOPE_IDENTITY();
INSERT INTO dbo.${P}TBLSTOKHAREKETLERI (EVRAKNO, IZAHAT, TARIH, GIREN, CIKAN, KALAN, TUTAR, FIRMANO, STOKNO, BELGENO, LN, DEPO, KDV, SERINO, PERSONEL, IADE, OPSIYON,
  BIRIMFIYAT, BIRIMMALIYET, SIRALAMATARIHI, KUR, PARABIRIMI, BIRIMEX, ACIKLAMA, STOKTIPI, SIRALAMATARIHIEX, SATISBIRIMMALIYETI)
VALUES (@belge, N'90', @gun, @miktar, 0, NULL, @top, @firma, @s, @bas, @har, @hdepo, @akdv, NULL, 0, 0, 0,
  @alis, @alis, @now, 1, N'TL', @bi, N'', @tip, CAST(CAST(@now AS float) + 2 AS decimal(28, 8)), NULL);
INSERT INTO dbo.${P}TBLDEPOENVANTER (TARIH, STOKNO, DEPO, ENVANTER, BELGETIPI, BELGEIND, SIRALAMATARIHI, SIRALAMATARIHIEX, HAREKETIND)
VALUES (@gun, @s, @hdepo, @miktar, 90, @bas, @sn, CAST(CAST(@sn AS float) + 2 AS decimal(28, 8)), @har);
DECLARE @kalan decimal(28, 8) = (SELECT ISNULL(SUM(ENVANTER), 0) FROM dbo.${P}TBLDEPOENVANTER WHERE STOKNO = @s);
COMMIT;
SELECT @bas AS sonuc, @belge AS belge, @kalan AS kalan;
"@
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sonuc = 0; $belge = ""; $kalan = 0
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        $pm = $cmd.Parameters.Add("@miktar", [System.Data.SqlDbType]::Decimal)
        $pm.Precision = 28; $pm.Scale = 8; $pm.Value = $miktar
        $r = $cmd.ExecuteReader()
        if ($r.Read()) { $sonuc = [int]$r["sonuc"]; $belge = [string]$r["belge"]; $kalan = [decimal]$r["kalan"] }
        $r.Close()
    } finally { $conn.Close() }
    if ($sonuc -le 0) { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." }; return }
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};STOKGIRIS;{1};{2};{3};{4}" -f (Get-Date), $stok, $miktar, $belge, $ip) -Encoding UTF8
    Log "Stok girisi: stok $stok, +$miktar, $belge ($P, $ip)"
    SendJson $ctx 200 @{ ok = $true; belge = $belge; kalan = [double]$kalan; miktar = [double]$miktar }
}

function Get-Donemler {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $liste = New-Object System.Collections.Generic.List[string]
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT LEFT(name, 10) FROM sys.tables WHERE name LIKE 'F0101D[0-9][0-9][0-9][0-9]TBLDEPOENVANTER' ORDER BY name"
        $r = $cmd.ExecuteReader()
        $adlar = @(); while ($r.Read()) { $adlar += [string]$r[0] }
        $r.Close()
        foreach ($d in $adlar) {
            if ($d -notmatch '^F0101D\d{4}$') { continue }
            $c = $conn.CreateCommand()
            $c.CommandText = "SELECT MIN(TARIH), MAX(TARIH), COUNT(*) FROM dbo.${d}TBLDEPOENVANTER"
            $q = $c.ExecuteReader()
            $ilk = ""; $son = ""; $n = 0
            if ($q.Read()) {
                if (-not $q.IsDBNull(0)) { $ilk = ([datetime]$q[0]).ToString("dd.MM.yyyy") }
                if (-not $q.IsDBNull(1)) { $son = ([datetime]$q[1]).ToString("dd.MM.yyyy") }
                $n = [int]$q[2]
            }
            $q.Close()
            [void]$liste.Add(('{"ad":' + (J $d) + ',"ilk":' + (J $ilk) + ',"son":' + (J $son) + ',"satir":' + $n + '}'))
        }
    } finally { $conn.Close() }
    return ,([System.Text.Encoding]::UTF8.GetBytes('{"ok":true,"donemler":[' + ($liste -join ",") + '],"guncel":' + (J (Get-Donem)) + '}'))
}

function Test-DonemAdi([string]$d) {
    if ($d -notmatch '^F0101D\d{4}$') { return $false }
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT COUNT(*) FROM sys.tables WHERE name IN (@a + 'TBLDEPOENVANTER', @a + 'TBLDEVGIRBASLIK', @a + 'TBLDEVGIRHAREKET', @a + 'TBLSTOKHAREKETLERI')"
        [void]$cmd.Parameters.AddWithValue("@a", $d)
        return ([int]$cmd.ExecuteScalar() -eq 4)
    } finally { $conn.Close() }
}

function Get-DevirOnizle([string]$K, [string]$H) {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = @"
DECLARE @o int = (SELECT COUNT(*) FROM dbo.${H}TBLDEVGIRBASLIK WHERE ALTBELGENO = @isaret AND ISNULL(IPTAL, 0) = 0);
SELECT COUNT(*) AS urun, ISNULL(SUM(x.kalan), 0) AS toplam, @o AS onceki
FROM (SELECT e.STOKNO, SUM(e.ENVANTER) AS kalan FROM dbo.${K}TBLDEPOENVANTER e GROUP BY e.STOKNO HAVING SUM(e.ENVANTER) > 0) x
JOIN dbo.F0101TBLSTOKLAR s ON s.IND = x.STOKNO JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM WHERE ISNULL(s.DELETED, 0) = 0;
SELECT TOP 300 s.MALINCINSI, s.STOKKODU, b.BIRIMADI, x.kalan
FROM (SELECT e.STOKNO, SUM(e.ENVANTER) AS kalan FROM dbo.${K}TBLDEPOENVANTER e GROUP BY e.STOKNO HAVING SUM(e.ENVANTER) > 0) x
JOIN dbo.F0101TBLSTOKLAR s ON s.IND = x.STOKNO JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM
WHERE ISNULL(s.DELETED, 0) = 0 ORDER BY s.MALINCINSI;
"@
        [void]$cmd.Parameters.AddWithValue("@isaret", "DEVIR-" + $K)
        $r = $cmd.ExecuteReader()
        $urun = 0; $toplam = 0; $onceki = 0
        if ($r.Read()) { $urun = [int]$r["urun"]; $toplam = [double]$r["toplam"]; $onceki = [int]$r["onceki"] }
        [void]$r.NextResult()
        $satirlar = New-Object System.Collections.Generic.List[string]
        while ($r.Read()) { [void]$satirlar.Add(('{"ad":' + (J ([string]$r["MALINCINSI"])) + ',"kod":' + (J ([string]$r["STOKKODU"])) + ',"birim":' + (J ([string]$r["BIRIMADI"])) + ',"kalan":' + (N $r["kalan"]) + '}')) }
        $r.Close()
        $json = '{"ok":true,"kaynak":' + (J $K) + ',"hedef":' + (J $H) + ',"urun":' + $urun + ',"toplam":' + (N $toplam) + ',"onceki":' + $onceki + ',"satirlar":[' + ($satirlar -join ",") + ']}'
        return ,([System.Text.Encoding]::UTF8.GetBytes($json))
    } finally { $conn.Close() }
}

function Invoke-Devir($ctx) {
    $u = Yetki-Gerek $ctx "devir"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $K = [string]$b["kaynak"]; $H = [string]$b["hedef"]
    if ($K -eq $H -or -not (Test-DonemAdi $K) -or -not (Test-DonemAdi $H)) { SendJson $ctx 400 @{ ok = $false; error = "Donem secimi gecersiz." }; return }
    if ([int]($K.Substring(6)) -ge [int]($H.Substring(6))) { SendJson $ctx 400 @{ ok = $false; error = "Kaynak donem hedef donemden once olmali." }; return }
    $sql = @"
SET XACT_ABORT ON;
BEGIN TRAN;
IF EXISTS (SELECT 1 FROM dbo.${H}TBLDEVGIRBASLIK WITH (UPDLOCK, HOLDLOCK) WHERE ALTBELGENO = @isaret AND ISNULL(IPTAL, 0) = 0) BEGIN ROLLBACK; SELECT -2 AS sonuc, N'' AS belge, 0 AS adet, CAST(0 AS decimal(28, 8)) AS toplam; RETURN; END;
DECLARE @now datetime = GETDATE();
DECLARE @gun datetime = DATEADD(day, DATEDIFF(day, 0, @now), 0);
DECLARE @sn datetime = DATEADD(ms, -DATEPART(ms, @now), @now);
DECLARE @k TABLE (STOKNO int PRIMARY KEY, KALAN decimal(28, 8), AD nvarchar(400), KOD nvarchar(100), TIP int, ALIS decimal(28, 8), AKDV int, BI int, BADI nvarchar(100), FIYATI decimal(28, 8), SIRA int);
INSERT INTO @k (STOKNO, KALAN, AD, KOD, TIP, ALIS, AKDV, BI, BADI, FIYATI, SIRA)
SELECT x.STOKNO, x.kalan, s.MALINCINSI, s.STOKKODU, ISNULL(s.STOKTIPI, 0), ISNULL(s.ALISFIYATI, 0), ISNULL(s.ALISKDVORANI, 0), b.IND, b.BIRIMADI,
  CASE WHEN ISNULL(b.KDVDAHIL, 0) = 1 AND ISNULL(b.KDV, 0) > -100 THEN ROUND(CAST(ISNULL(b.SATISFIYATI1, 0) AS decimal(20, 8)) / CAST(1 + ISNULL(b.KDV, 0) / 100.0 AS decimal(10, 6)), 8, 1) ELSE ISNULL(b.SATISFIYATI1, 0) END,
  ROW_NUMBER() OVER (ORDER BY s.MALINCINSI)
FROM (SELECT e.STOKNO, SUM(e.ENVANTER) AS kalan FROM dbo.${K}TBLDEPOENVANTER e GROUP BY e.STOKNO HAVING SUM(e.ENVANTER) > 0) x
JOIN dbo.F0101TBLSTOKLAR s ON s.IND = x.STOKNO JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM
WHERE ISNULL(s.DELETED, 0) = 0;
DECLARE @adet int = (SELECT COUNT(*) FROM @k);
IF @adet = 0 BEGIN ROLLBACK; SELECT -3 AS sonuc, N'' AS belge, 0 AS adet, CAST(0 AS decimal(28, 8)) AS toplam; RETURN; END;
DECLARE @no int = (SELECT ISNULL(MAX(CASE WHEN BELGENO LIKE 'A%' AND LEN(BELGENO) BETWEEN 2 AND 12 AND SUBSTRING(BELGENO, 2, 20) NOT LIKE '%[^0-9]%' THEN CAST(SUBSTRING(BELGENO, 2, 20) AS int) END), 0) + 1 FROM dbo.${H}TBLDEVGIRBASLIK WITH (UPDLOCK, HOLDLOCK));
DECLARE @belge nvarchar(20) = N'A' + RIGHT(N'0000000' + CAST(@no AS nvarchar(10)), 7);
DECLARE @firma int = 2, @oz1 nvarchar(100) = N'MERKEZ', @oz2 nvarchar(100) = N'MERKEZ', @user int = 100, @hdepo int = 1;
SELECT TOP 1 @firma = ISNULL(FIRMANO, 2), @oz1 = ISNULL(OZELKOD1, N'MERKEZ'), @oz2 = ISNULL(OZELKOD2, N'MERKEZ'), @user = ISNULL(USERNO, 100), @hdepo = ISNULL(HAREKETDEPOSU, 1)
FROM dbo.${K}TBLDEVGIRBASLIK WHERE BELGETIPI = 90 AND TUTAR IS NOT NULL ORDER BY IND DESC;
DECLARE @top decimal(28, 8) = (SELECT ISNULL(SUM(KALAN * ALIS), 0) FROM @k);
DECLARE @tutar decimal(28, 8) = (SELECT ISNULL(SUM(KALAN * ALIS * (1 + AKDV / 100.0)), 0) FROM @k);
INSERT INTO dbo.${H}TBLDEVGIRBASLIK (FIRMAADI, TUTAR, BELGENO, TARIH, KDV, AK, ENVANTERUPDATE, ODEMETARIHI, ODMODIFIED, ALTBELGENO, ALTBELGETARIHI, ALT1, ALT2, ALT3, ALT4, DEPO, SUCCESS, OZELKOD, OZELKOD1, OZELKOD2,
  KALEM1, KALEM2, KALEM3, KALEM4, IADE, IPTAL, CONVERTED, CREDATE, LADATE, FIRMANO, PARABIRIMI, KUR, YUVARLAMA, ALLOWYUVARLAMA, ODENEN, GIRIS, BELGETIPI, EKBELGETIPI, SELECTED,
  MASRAF1, MASRAF2, MASRAF3, MASRAF4, MASRAFKDV1, MASRAFKDV2, MASRAFKDV3, MASRAFKDV4, ENTEGRE, USERNO, KDVISK, SATISSEKLI, ARATOPLAM, KONSOLIDE, ODEMEOPSIYONU, TEVKIFATORAN, STATUS,
  YURTDISI, MUHASEBELESMEYECEK, OZELKOD3, OZELKOD4, HAREKETDEPOSU, KAYNAK, OZELKOD5, OZELKOD6, OZELKOD7, OZELKOD8, OZELKOD9, STOKHAREKETEYAZ, CARIHAREKETEYAZ, UID)
VALUES (NULL, @tutar, @belge, @gun, 0, 0, NULL, @gun, 0, @isaret, NULL, 0, 0, 0, 0, NULL, NULL, NULL, @oz1, @oz2,
  NULL, NULL, NULL, NULL, 0, 0, 0, @sn, @sn, @firma, N'TL', 1, 0, 0, 0, 1, 90, 0, NULL,
  0, 0, 0, 0, 0, 0, 0, 0, 0, @user, NULL, 0, @top, NULL, NULL, NULL, NULL,
  0, 0, NULL, NULL, @hdepo, 0, NULL, NULL, NULL, NULL, NULL, 1, 1, N'{' + CAST(NEWID() AS nvarchar(40)) + N'}');
DECLARE @bas int = SCOPE_IDENTITY();
DECLARE @h TABLE (IND int, STOKNO int);
INSERT INTO dbo.${H}TBLDEVGIRHAREKET (TARIH, DETAY, SELECTED, EVRAKNO, FIRMANO, STOKNO, MALINCINSI, STOKKODU, STOKTIPI, MIKTAR, BIRIMMIKTAR, BIRIM, BIRIMEX, KDV, KDVTUTARI,
  ISK1, ISK2, ISK3, ISK4, AFIYATI, FIYATI, GERCEKTOPLAM, DEPO, PERSONEL, PIRIM, OPSIYON, PROMOSYON, SATISKOSULU, SERIMIKTAR, ENVANTER, KARSISTOKKODU, KARSIBARKOD, TERMIN, TAKSIT,
  PARABIRIMI, KUR, BARKOD, PESINAT, MASRAF, MASRAFKDV, ACIKLAMA, OIV, INDIRIM, OTV, HURDAINDIRIMI, GUMRUKVERGISI, DIGERVERGILER, MIKTARSTR, GK, GRUPMIKTAR, ISK5, ISK6, UID, SATIRNO)
OUTPUT inserted.IND, inserted.STOKNO INTO @h (IND, STOKNO)
SELECT @gun, 0, NULL, @bas, @firma, STOKNO, AD, KOD, TIP, KALAN, 1, BADI, BI, AKDV, NULL,
  0, 0, 0, 0, ALIS, FIYATI, KALAN * ALIS, @hdepo, 0, 0, 0, 0, 1, 1, KALAN, N'', NULL, NULL, NULL,
  N'TL', 1, N'', NULL, 0, NULL, NULL, 0, 0, 0, NULL, NULL, NULL, NULL, CHECKSUM(NEWID()), 1, 0, 0, NULL, NULL
FROM @k ORDER BY SIRA;
INSERT INTO dbo.${H}TBLSTOKHAREKETLERI (EVRAKNO, IZAHAT, TARIH, GIREN, CIKAN, KALAN, TUTAR, FIRMANO, STOKNO, BELGENO, LN, DEPO, KDV, SERINO, PERSONEL, IADE, OPSIYON,
  BIRIMFIYAT, BIRIMMALIYET, SIRALAMATARIHI, KUR, PARABIRIMI, BIRIMEX, ACIKLAMA, STOKTIPI, SIRALAMATARIHIEX, SATISBIRIMMALIYETI)
SELECT @belge, N'90', @gun, k.KALAN, 0, NULL, k.KALAN * k.ALIS, @firma, k.STOKNO, @bas, h.IND, @hdepo, k.AKDV, NULL, 0, 0, 0,
  k.ALIS, k.ALIS, @now, 1, N'TL', k.BI, N'', k.TIP, CAST(CAST(@now AS float) + 2 AS decimal(28, 8)), NULL
FROM @k k JOIN @h h ON h.STOKNO = k.STOKNO;
INSERT INTO dbo.${H}TBLDEPOENVANTER (TARIH, STOKNO, DEPO, ENVANTER, BELGETIPI, BELGEIND, SIRALAMATARIHI, SIRALAMATARIHIEX, HAREKETIND)
SELECT @gun, k.STOKNO, @hdepo, k.KALAN, 90, @bas, @sn, CAST(CAST(@sn AS float) + 2 AS decimal(28, 8)), h.IND
FROM @k k JOIN @h h ON h.STOKNO = k.STOKNO;
DECLARE @toplam decimal(28, 8) = (SELECT SUM(KALAN) FROM @k);
COMMIT;
SELECT @bas AS sonuc, @belge AS belge, @adet AS adet, @toplam AS toplam;
"@
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sonuc = 0; $belge = ""; $adet = 0; $toplam = 0
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandTimeout = 300
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@isaret", "DEVIR-" + $K)
        $r = $cmd.ExecuteReader()
        if ($r.Read()) { $sonuc = [int]$r["sonuc"]; $belge = [string]$r["belge"]; $adet = [int]$r["adet"]; $toplam = [double]$r["toplam"] }
        $r.Close()
    } finally { $conn.Close() }
    if ($sonuc -eq -2) { SendJson $ctx 409 @{ ok = $false; error = "Bu donemden devir daha once yapilmis. Ikinci kez yapilmaz." }; return }
    if ($sonuc -eq -3) { SendJson $ctx 400 @{ ok = $false; error = "Kaynak donemde kalani olan urun yok." }; return }
    if ($sonuc -le 0) { SendJson $ctx 500 @{ ok = $false; error = "Devir yapilamadi." }; return }
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};DEVIR;{1};{2};{3};{4};{5}" -f (Get-Date), $K, $H, $belge, $adet, $ip) -Encoding UTF8
    Log "Devir: $K -> $H, $adet urun, $belge ($ip)"
    SendJson $ctx 200 @{ ok = $true; belge = $belge; adet = $adet; toplam = $toplam }
}

function Get-LabelData([int]$ind) {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT s.*, b.BARCODE AS E_BARKOD, CASE WHEN ISNULL(b.SATISFIYATI1,0)>0 THEN b.SATISFIYATI1 ELSE ISNULL(b.SATISFIYATI,0) END AS E_FIYAT, b.FIYATDEGISMETARIHI1 AS E_TARIH, b.AGIRLIK AS E_AGIRLIK, b.BIRIMADI AS E_BIRIM FROM dbo.F0101TBLBIRIMLEREX b JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE b.IND = @i"
        [void]$cmd.Parameters.AddWithValue("@i", $ind)
        $r = $cmd.ExecuteReader()
        try {
            if (-not $r.Read()) { return $null }
            $cols = @{}
            for ($i = 0; $i -lt $r.FieldCount; $i++) { if (-not $cols.ContainsKey($r.GetName($i))) { $cols[$r.GetName($i)] = $i } }
            $v = { param($n) if ($cols.ContainsKey($n) -and -not $r.IsDBNull($cols[$n])) { $r.GetValue($cols[$n]) } else { $null } }
            $tarih = & $v "E_TARIH"
            $tarihTxt = if ($tarih) { ([datetime]$tarih).ToString("yyyy-MM-ddTHH:mm:ss") } else { "" }
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.Append('{"ok":true,"ad":').Append((J ([string](& $v "MALINCINSI"))))
            [void]$sb.Append(',"barkod":').Append((J ([string](& $v "E_BARKOD")).Trim()))
            [void]$sb.Append(',"fiyat":').Append((N ([double](& $v "E_FIYAT"))))
            [void]$sb.Append(',"agirlik":').Append((N ([double](& $v "E_AGIRLIK"))))
            [void]$sb.Append(',"birim":').Append((J ([string](& $v "E_BIRIM"))))
            [void]$sb.Append(',"tarih":').Append((J $tarihTxt))
            foreach ($k in @("KOD6", "KOD7", "KOD10")) { [void]$sb.Append(',"' + $k.ToLowerInvariant() + '":').Append((J ([string](& $v $k)).Trim())) }
            [void]$sb.Append('}')
            return ,([System.Text.Encoding]::UTF8.GetBytes($sb.ToString()))
        } finally { $r.Close() }
    } finally { $conn.Close() }
}

$printerFile = Join-Path $root "yazici.txt"
function Get-LabelPrinter {
    Add-Type -AssemblyName System.Drawing
    $all = @([System.Drawing.Printing.PrinterSettings]::InstalledPrinters)
    if (Test-Path $printerFile) {
        $n = ([System.IO.File]::ReadAllText($printerFile)).Trim()
        if ($n -and ($all -contains $n)) { return $n }
    }
    $hit = @($all | Where-Object { $_ -match '(?i)barkod|sbarco|etiket' }) | Select-Object -First 1
    return [string]$hit
}

function Print-Label([byte[]]$png, [int]$kopya) {
    Add-Type -AssemblyName System.Drawing
    $name = Get-LabelPrinter
    if (-not $name) { throw "Etiket yazicisi bulunamadi. C:\FiyatGor\yazici.txt dosyasina yazicinin adini yazin." }
    $ms = New-Object System.IO.MemoryStream(, $png)
    $img = [System.Drawing.Image]::FromStream($ms)
    $doc = New-Object System.Drawing.Printing.PrintDocument
    try {
        $doc.PrinterSettings.PrinterName = $name
        if (-not $doc.PrinterSettings.IsValid) { throw "Yazici kullanilamiyor: $name" }
        $doc.DocumentName = "FiyatGor etiket"
        $doc.PrintController = New-Object System.Drawing.Printing.StandardPrintController
        $doc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(0, 0, 0, 0)
        $ps = $null
        foreach ($p in $doc.PrinterSettings.PaperSizes) { if ([math]::Abs($p.Width - 150) -le 3 -and [math]::Abs($p.Height - 389) -le 3) { $ps = $p; break } }
        if (-not $ps) { $ps = New-Object System.Drawing.Printing.PaperSize("Etiket 38x98.8", 150, 389) }
        $doc.DefaultPageSettings.PaperSize = $ps
        $doc.DefaultPageSettings.Landscape = $false
        $state = @{ kalan = $kopya; img = $img }
        $doc.add_PrintPage({
                param($sender, $e)
                $e.Graphics.PageUnit = [System.Drawing.GraphicsUnit]::Millimeter
                $e.Graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
                $e.Graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
                $e.Graphics.DrawImage($state.img, (New-Object System.Drawing.RectangleF(0, 0, 38, 98.8)))
                $state.kalan--
                $e.HasMorePages = $state.kalan -gt 0
            }.GetNewClosure())
        $doc.Print()
    } finally {
        $doc.Dispose(); $img.Dispose(); $ms.Dispose()
    }
    return $name
}

$ysFile = Join-Path $root "yemeksepeti.txt"
$ysMapFile = Join-Path $root "yemeksepeti-eslesme.json"
$script:ysMap = @{}
$script:ysYok = New-Object System.Collections.ArrayList
$script:ysToken = $null
$script:ysTokenBitis = [datetime]::MinValue
$script:ysKatalog = $null
$script:ysKatalogAt = [datetime]::MinValue

function Get-YsYuvarlaKurali([string]$metin) {
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $kural = New-Object System.Collections.ArrayList
    foreach ($parca in $metin.Split(",")) {
        $iki = $parca.Trim().Split(":")
        if ($iki.Length -ne 2) { return $null }
        $e = [double]0
        $a = [double]0
        if (-not [double]::TryParse($iki[0].Trim(), [System.Globalization.NumberStyles]::Float, $inv, [ref]$e)) { return $null }
        if (-not [double]::TryParse($iki[1].Trim(), [System.Globalization.NumberStyles]::Float, $inv, [ref]$a)) { return $null }
        if ($e -lt 0 -or $a -le 0) { return $null }
        [void]$kural.Add([double[]]@($e, $a))
    }
    if ($kural.Count -eq 0) { return $null }
    $n = $kural.Count
    $sirali = New-Object 'object[]' $n
    for ($i = 0; $i -lt $n; $i++) { $sirali[$i] = $kural[$i] }
    for ($i = 1; $i -lt $n; $i++) {
        $x = $sirali[$i]
        $j = $i - 1
        while ($j -ge 0 -and [double]$sirali[$j][0] -lt [double]$x[0]) { $sirali[$j + 1] = $sirali[$j]; $j-- }
        $sirali[$j + 1] = $x
    }
    return ,$sirali
}

function Read-AyarDosya([string]$yol) {
    if (-not (Test-Path $yol)) { return $null }
    $ham = @{}
    foreach ($satir in [System.IO.File]::ReadAllLines($yol, [System.Text.Encoding]::UTF8)) {
        $t = $satir.Trim()
        if (-not $t -or $t.StartsWith("#")) { continue }
        $i = $t.IndexOf("=")
        if ($i -lt 1) { continue }
        $ham[$t.Substring(0, $i).Trim().ToLowerInvariant()] = $t.Substring($i + 1).Trim()
    }
    return $ham
}

function Get-AyarZam($ham) {
    $zam = [double]20
    if ($ham.ContainsKey("zam")) {
        $z = [double]0
        $zs = ([string]$ham["zam"]).Replace(",", ".")
        if ([double]::TryParse($zs, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$z) -and $z -ge 0 -and $z -le 100) { $zam = $z }
    }
    return $zam
}

function Get-AyarYuvarla($ham) {
    $yuvarla = Get-YsYuvarlaKurali "200:10,50:5,0:1"
    if ($ham.ContainsKey("yuvarla") -and $ham["yuvarla"]) {
        $yk = Get-YsYuvarlaKurali ([string]$ham["yuvarla"])
        if ($yk) { $yuvarla = $yk }
    }
    return ,$yuvarla
}

function Get-YsAyar {
    $ham = Read-AyarDosya $ysFile
    if ($null -eq $ham) { return $null }
    foreach ($k in @("client_id", "client_secret", "chain_id", "vendor_id")) {
        if (-not $ham.ContainsKey($k) -or -not $ham[$k]) { return $null }
    }
    $zam = Get-AyarZam $ham
    $yuvarla = Get-AyarYuvarla $ham
    $ortam = "canli"
    if ($ham.ContainsKey("ortam") -and ([string]$ham["ortam"]).ToLowerInvariant() -eq "sandbox") { $ortam = "sandbox" }
    return @{ clientId = [string]$ham["client_id"]; clientSecret = [string]$ham["client_secret"]; chainId = [string]$ham["chain_id"]; vendorId = [string]$ham["vendor_id"]; ortam = $ortam; zam = $zam; yuvarla = $yuvarla }
}

function Get-YsBase($ayar) {
    if ($ayar.ortam -eq "sandbox") { return "https://sandbox.partner.deliveryhero.io" }
    return "https://yemeksepeti.partner.deliveryhero.io"
}

function Ys-Alan($o, [string]$k) {
    if ($o -is [System.Collections.IDictionary] -and $o.ContainsKey($k)) { return $o[$k] }
    return $null
}

function Ys-Metin($t) {
    if ($null -eq $t) { return "" }
    if ($t -is [string]) { return $t }
    if ($t -is [System.Collections.IDictionary]) {
        if ($t.ContainsKey("tr_TR") -and $t["tr_TR"]) { return [string]$t["tr_TR"] }
        foreach ($k in @($t.Keys)) { if ($t[$k]) { return [string]$t[$k] } }
        return ""
    }
    return [string]$t
}

function Ys-Sayi($x) {
    if ($null -eq $x) { return [double]0 }
    $d = [double]0
    $s = ([string]$x).Replace(",", ".")
    if ([double]::TryParse($s, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return [double]0
}

function Ys-Hedef([decimal]$fiyat, [double]$carpan, $ayar) {
    $ham = $fiyat * [decimal]$carpan * (1 + [decimal]$ayar.zam / 100)
    $kurallar = @($ayar.yuvarla)
    $adim = [decimal]$kurallar[$kurallar.Count - 1][1]
    foreach ($k in $kurallar) {
        if ($ham -ge [decimal]$k[0]) { $adim = [decimal]$k[1]; break }
    }
    $r = [math]::Floor($ham / $adim + [decimal]0.5) * $adim
    if ($r -le 0) { $r = $adim }
    return $r
}

$script:fiyatSinir = @([double]0.7, [double]1.5)

function Test-Supheli($eski, $yeni) {
    if ($null -eq $eski) { return $false }
    $e = [double]$eski
    if ($e -le 0) { return $false }
    $y = [double]$yeni
    return ($y -lt ($e * $script:fiyatSinir[0]) -or $y -gt ($e * $script:fiyatSinir[1]))
}

function Push-Mesaj([string]$ad, [int]$gonderilen, [int]$supheli, [string]$sonek) {
    $onay = "Ayarlar > Bekleyen fiyat guncellemelerinden onaylayin."
    if ($supheli -le 0) { return ($ad + ": " + $gonderilen + " urun guncellendi" + $sonek + ".") }
    if ($gonderilen -le 0) { return ($ad + ": " + $supheli + " urunde buyuk fark var, gonderilmedi. " + $onay) }
    return ($ad + ": " + $gonderilen + " urun guncellendi" + $sonek + ". " + $supheli + " urunde buyuk fark var, " + $onay)
}

function Ys-Hata($r) {
    $s = "HTTP " + [string]$r.status
    $v = $r.veri
    if ($v -is [System.Collections.IDictionary]) {
        foreach ($k in @("message", "error", "detail", "title", "errors", "exception")) {
            if ($v.ContainsKey($k) -and $v[$k]) {
                $x = $v[$k]
                if ($x -is [System.Collections.IList] -and $x.Count -gt 0) { $x = $x[0] }
                if ($x -is [System.Collections.IDictionary]) {
                    $y = $null
                    foreach ($ik in @("message", "error", "detail", "text")) { if ($x.ContainsKey($ik) -and $x[$ik]) { $y = $x[$ik]; break } }
                    $x = $y
                }
                if (-not $x) { continue }
                $t = [string]$x
                if ($t.Length -gt 120) { $t = $t.Substring(0, 120) }
                $s = $s + " - " + $t
                break
            }
        }
    }
    return $s
}

function Invoke-YsHttp([string]$method, [string]$url, [string]$body, [string]$ctype, [string]$token, [string]$basic = "", [string]$ua = "FiyatGor", [string]$ad = "Yemeksepeti") {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = $method
    $req.Timeout = 20000
    $req.ReadWriteTimeout = 60000
    $req.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    $req.UserAgent = $ua
    $req.Accept = "application/json"
    if ($token) { $req.Headers["Authorization"] = "Bearer " + $token }
    if ($basic) { $req.Headers["Authorization"] = "Basic " + $basic }
    if ($body) {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentType = $ctype
        $req.ContentLength = $bytes.Length
        $st = $req.GetRequestStream()
        $st.Write($bytes, 0, $bytes.Length)
        $st.Close()
    }
    $res = $null
    try { $res = $req.GetResponse() }
    catch {
        $ex = $_.Exception
        while ($ex -and -not ($ex -is [System.Net.WebException])) { $ex = $ex.InnerException }
        if ($ex -and $ex.Response) { $res = $ex.Response }
        else { throw ($ad + " sunucusuna ulasilamadi.") }
    }
    $text = ""
    $kod = 0
    try {
        $sr = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $text = $sr.ReadToEnd()
        $sr.Close()
        $kod = [int]$res.StatusCode
    } finally { $res.Close() }
    return @{ status = $kod; text = $text }
}

function Get-YsToken($ayar, [bool]$yenile) {
    if (-not $yenile -and $script:ysToken -and (Get-Date) -lt $script:ysTokenBitis) { return $script:ysToken }
    $script:ysToken = $null
    $form = "grant_type=client_credentials&client_id=" + [System.Uri]::EscapeDataString($ayar.clientId) + "&client_secret=" + [System.Uri]::EscapeDataString($ayar.clientSecret)
    $r = Invoke-YsHttp "POST" ((Get-YsBase $ayar) + "/v2/oauth/token") $form "application/x-www-form-urlencoded" ""
    if ($r.status -ne 200) { throw ("Yemeksepeti girisi basarisiz (HTTP " + $r.status + "). Kasadaki yemeksepeti.txt bilgilerini kontrol edin.") }
    $o = $ser.DeserializeObject($r.text)
    $tok = [string](Ys-Alan $o "access_token")
    if (-not $tok) { throw "Yemeksepeti giris cevabi anlasilamadi." }
    $sn = [int](Ys-Sayi (Ys-Alan $o "expires_in"))
    if ($sn -le 0) { $sn = 600 }
    $pay = $sn - 120
    if ($pay -lt 30) { $pay = [int]($sn / 2) }
    $script:ysToken = $tok
    $script:ysTokenBitis = (Get-Date).AddSeconds($pay)
    return $tok
}

function Invoke-YsApi($ayar, [string]$method, [string]$path, $govde) {
    $json = ""
    if ($null -ne $govde) { $json = $ser.Serialize($govde) }
    $r = $null
    for ($deneme = 0; $deneme -lt 2; $deneme++) {
        $tok = Get-YsToken $ayar ($deneme -gt 0)
        $r = Invoke-YsHttp $method ((Get-YsBase $ayar) + $path) $json "application/json" $tok
        if ($r.status -eq 401 -and $deneme -eq 0) { $script:ysToken = $null; continue }
        break
    }
    $veri = $null
    if ($r.text) { try { $veri = $ser.DeserializeObject($r.text) } catch { $veri = $null } }
    return @{ status = [int]$r.status; veri = $veri }
}

function Get-YsKatalogYol($ayar) {
    return "/v2/chains/" + [System.Uri]::EscapeDataString($ayar.chainId) + "/vendors/" + [System.Uri]::EscapeDataString($ayar.vendorId) + "/catalog"
}

function Map-Kayit-Oku($m, [int]$bi, [double]$c) {
    $kayit = @{ birimind = $bi; carpan = $c; ad = [string](Ys-Alan $m "ad"); tarih = [string](Ys-Alan $m "tarih"); kim = [string](Ys-Alan $m "kim") }
    $sf = Ys-Alan $m "sonFiyat"
    if ($null -ne $sf) { $kayit["sonFiyat"] = [double](Ys-Sayi $sf) }
    $yk = Ys-Alan $m "yoksay"
    if ($null -ne $yk) { $kayit["yoksay"] = [double](Ys-Sayi $yk) }
    return $kayit
}

function Yenile-SonFiyat($harita, $katalog, [string]$alan) {
    $degisti = $false
    foreach ($ur in $katalog) {
        $k = [string]$ur[$alan]
        if (-not $harita.ContainsKey($k)) { continue }
        $f = [double]$ur.fiyat
        if ($f -le 0) { continue }
        $m = $harita[$k]
        if (-not $m.ContainsKey("sonFiyat") -or [math]::Abs([double]$m["sonFiyat"] - $f) -ge 0.005) {
            $m["sonFiyat"] = $f
            $degisti = $true
        }
    }
    return $degisti
}

function Isle-GonderilenFiyat($harita, $liste, [string]$alan, [int]$adet) {
    $degisti = $false
    for ($i = 0; $i -lt $adet -and $i -lt $liste.Count; $i++) {
        $k = [string]$liste[$i][$alan]
        if (-not $harita.ContainsKey($k)) { continue }
        $m = $harita[$k]
        $m["sonFiyat"] = [double]$liste[$i].fiyat
        if ($m.ContainsKey("yoksay")) { $m.Remove("yoksay") }
        $degisti = $true
    }
    return $degisti
}

function Katalog-Fiyat-Indeks($katalog, [string]$alan) {
    $ix = @{}
    if ($katalog) { foreach ($ur in $katalog) { $ix[[string]$ur[$alan]] = [double]$ur.fiyat } }
    return $ix
}

function Eslesme-SonFiyat($o, $kfy, [string]$anahtar) {
    $sf = $null
    if ($kfy.ContainsKey($anahtar) -and [double]$kfy[$anahtar] -gt 0) { $sf = [double]$kfy[$anahtar] }
    if ($null -eq $sf) {
        $fx = Get-F $o "fiyat"
        if ($null -ne $fx -and [string]$fx -ne "") {
            $d = Ys-Sayi $fx
            if ($d -gt 0 -and $d -lt 1000000) { $sf = $d }
        }
    }
    return $sf
}

function Get-YsKatalog($ayar, [bool]$yenile) {
    if (-not $yenile -and $script:ysKatalog -and ((Get-Date) - $script:ysKatalogAt).TotalSeconds -lt 120) { return ,$script:ysKatalog }
    $liste = New-Object System.Collections.ArrayList
    $sayfa = 1
    $toplam = 1
    while ($sayfa -le $toplam -and $sayfa -le 100) {
        $r = Invoke-YsApi $ayar "GET" ((Get-YsKatalogYol $ayar) + "?page=" + $sayfa + "&page_size=100") $null
        if ($r.status -ne 200 -or -not ($r.veri -is [System.Collections.IDictionary])) { throw ("Yemeksepeti urunleri okunamadi: " + (Ys-Hata $r)) }
        $tp = [int](Ys-Sayi (Ys-Alan $r.veri "total_pages"))
        if ($tp -gt 0) { $toplam = $tp }
        $ps = Ys-Alan $r.veri "products"
        if ($ps) {
            foreach ($p in $ps) {
                $sku = ([string](Ys-Alan $p "sku")).Trim()
                if (-not $sku) { continue }
                $ad = ""
                $tr = Ys-Alan $p "translations"
                if ($tr -is [System.Collections.IDictionary] -and $tr.ContainsKey("tr_TR") -and $tr["tr_TR"]) {
                    $trd = $tr["tr_TR"]
                    if ($trd -is [System.Collections.IDictionary]) {
                        foreach ($tk in @("title", "name")) { if (-not $ad -and $trd.ContainsKey($tk) -and $trd[$tk]) { $ad = [string]$trd[$tk] } }
                    } else { $ad = [string]$trd }
                }
                if (-not $ad) { $ad = Ys-Metin (Ys-Alan $p "title") }
                if (-not $ad) { $ad = Ys-Metin (Ys-Alan $p "name") }
                $fy = Ys-Alan $p "price"
                if ($fy -is [System.Collections.IDictionary]) { $fy = Ys-Alan $fy "value" }
                $ak = Ys-Alan $p "active"
                if ($null -eq $ak) { $ak = Ys-Alan $p "is_active" }
                $aktif = $true
                if ($null -ne $ak) { $aktif = (([string]$ak).ToLowerInvariant() -ne "false") }
                $bk = New-Object System.Collections.ArrayList
                $bs = Ys-Alan $p "barcodes"
                if ($bs) { foreach ($b in $bs) { if ($b) { [void]$bk.Add([string]$b) } } }
                [void]$liste.Add(@{ sku = $sku; ad = [string]$ad; fiyat = (Ys-Sayi $fy); aktif = [bool]$aktif; barkodlar = @($bk.ToArray()) })
            }
        }
        $sayfa++
    }
    $script:ysKatalog = $liste
    $script:ysKatalogAt = Get-Date
    try { if (Yenile-SonFiyat $script:ysMap $liste "sku") { Save-YsMap } } catch { Log "Yemeksepeti son fiyat kaydedilemedi: $($_.Exception.Message)" }
    return ,$liste
}

function Load-YsMap {
    $script:ysMap = @{}
    $script:ysYok = New-Object System.Collections.ArrayList
    if (-not (Test-Path $ysMapFile)) { return }
    $raw = [System.IO.File]::ReadAllText($ysMapFile, [System.Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return }
    $o = $ser.DeserializeObject($raw)
    foreach ($k in @($o.Keys)) {
        if ($k -eq "_yok") {
            foreach ($s in @($o[$k])) { if ($s) { [void]$script:ysYok.Add([string]$s) } }
            continue
        }
        $m = $o[$k]
        $bi = [int](Ys-Sayi (Ys-Alan $m "birimind"))
        if ($bi -le 0) { continue }
        $c = Ys-Sayi (Ys-Alan $m "carpan")
        if ($c -le 0) { $c = [double]1 }
        $script:ysMap[[string]$k] = Map-Kayit-Oku $m $bi $c
    }
}

function Save-YsMap {
    $o = @{}
    foreach ($k in @($script:ysMap.Keys)) { $o[[string]$k] = $script:ysMap[$k] }
    $o["_yok"] = @($script:ysYok.ToArray())
    Write-AtomicText $ysMapFile ($ser.Serialize($o))
}

try { Load-YsMap } catch { Log "Yemeksepeti eslesmeleri okunamadi: $($_.Exception.Message)" }

function Get-YsFiyatlar($indler) {
    $out = @{}
    $liste = @($indler | Select-Object -Unique)
    if ($liste.Count -eq 0) { return $out }
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        for ($i = 0; $i -lt $liste.Count; $i += 500) {
            $son = [math]::Min($i + 500, $liste.Count) - 1
            $cmd = $conn.CreateCommand()
            $ph = New-Object System.Collections.Generic.List[string]
            for ($j = $i; $j -le $son; $j++) {
                $pn = "@p" + $j
                [void]$ph.Add($pn)
                [void]$cmd.Parameters.AddWithValue($pn, [int]$liste[$j])
            }
            $cmd.CommandText = "SELECT b.IND, CASE WHEN ISNULL(b.SATISFIYATI1, 0) > 0 THEN b.SATISFIYATI1 ELSE ISNULL(b.SATISFIYATI, 0) END AS FIYAT, LTRIM(RTRIM(ISNULL(s.MALINCINSI, ''))) AS AD, LTRIM(RTRIM(ISNULL(b.BIRIMADI, ''))) AS BIRIM FROM dbo.F0101TBLBIRIMLEREX b JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE b.IND IN (" + ($ph -join ",") + ")"
            $rd = $cmd.ExecuteReader()
            while ($rd.Read()) {
                $out[[int]$rd["IND"]] = @{ fiyat = [decimal]$rd["FIYAT"]; ad = [string]$rd["AD"]; birim = [string]$rd["BIRIM"] }
            }
            $rd.Close()
        }
    } finally { $conn.Close() }
    return $out
}

function Get-Carpanli($harita, $ayar) {
    $secili = New-Object System.Collections.ArrayList
    foreach ($k in @($harita.Keys)) {
        $m = $harita[$k]
        if ([math]::Abs([double]$m["carpan"] - 1) -ge 0.0001) { [void]$secili.Add([string]$k) }
    }
    $indler = New-Object System.Collections.ArrayList
    foreach ($k in $secili) { [void]$indler.Add([int]$harita[$k]["birimind"]) }
    $fy = Get-YsFiyatlar $indler
    $anahtarlar = New-Object System.Collections.ArrayList
    $sirali = New-Object System.Collections.ArrayList
    foreach ($k in $secili) {
        $m = $harita[$k]
        $ad = [string]$m["ad"]
        $ck = ([double]$m["carpan"]).ToString("0000000000.0000", [System.Globalization.CultureInfo]::InvariantCulture)
        [void]$anahtarlar.Add($ck + "|" + $ad.ToLowerInvariant() + "|" + $k)
        [void]$sirali.Add([string]$k)
    }
    $ka = [string[]]$anahtarlar.ToArray()
    $ia = [string[]]$sirali.ToArray()
    [Array]::Sort($ka, $ia, [StringComparer]::Ordinal)
    $satirlar = New-Object System.Collections.ArrayList
    foreach ($k in $ia) {
        $m = $harita[$k]
        $bi = [int]$m["birimind"]
        $vAd = ""
        $vBirim = ""
        $vFiyat = $null
        $hedef = $null
        if ($fy.ContainsKey($bi)) {
            $v = $fy[$bi]
            $vAd = $v.ad
            $vBirim = $v.birim
            $vFiyat = [double]$v.fiyat
            if ($v.fiyat -gt 0) { $hedef = [double](Ys-Hedef $v.fiyat ([double]$m["carpan"]) $ayar) }
        }
        $sf = $null
        if ($m.ContainsKey("sonFiyat")) { $sf = [double]$m["sonFiyat"] }
        $sup = $false
        if ($null -ne $hedef) { $sup = [bool](Test-Supheli $sf $hedef) }
        [void]$satirlar.Add(@{ anahtar = $k; ad = [string]$m["ad"]; carpan = [double]$m["carpan"]; vegaAd = $vAd; vegaBirim = $vBirim; vegaFiyat = $vFiyat; hedef = $hedef; sonFiyat = $sf; tarih = [string]$m["tarih"]; kim = [string]$m["kim"]; supheli = $sup })
    }
    return ,$satirlar
}

function Get-YsFark($ayar, [bool]$yenile) {
    $kat = Get-YsKatalog $ayar $yenile
    $indler = New-Object System.Collections.ArrayList
    foreach ($k in @($script:ysMap.Keys)) { [void]$indler.Add([int]$script:ysMap[$k]["birimind"]) }
    $fy = Get-YsFiyatlar $indler
    $farklar = New-Object System.Collections.ArrayList
    foreach ($ur in $kat) {
        if (-not $script:ysMap.ContainsKey($ur.sku)) { continue }
        $m = $script:ysMap[$ur.sku]
        $bi = [int]$m["birimind"]
        if (-not $fy.ContainsKey($bi)) { continue }
        $v = $fy[$bi]
        if ($v.fiyat -le 0) { continue }
        $h = Ys-Hedef $v.fiyat ([double]$m["carpan"]) $ayar
        if ([math]::Abs([decimal]$ur.fiyat - $h) -ge [decimal]0.005) {
            [void]$farklar.Add(@{ sku = $ur.sku; ad = $ur.ad; ysFiyat = [double]$ur.fiyat; hedef = [double]$h; birimind = $bi; vegaAd = $v.ad; vegaBirim = $v.birim; carpan = [double]$m["carpan"]; supheli = [bool](Test-Supheli $ur.fiyat $h) })
        }
    }
    return ,$farklar
}

function Kaydet-GonderilenYs($liste, [int]$adet) {
    try { if (Isle-GonderilenFiyat $script:ysMap $liste "sku" $adet) { Save-YsMap } } catch { Log "Yemeksepeti son fiyat kaydedilemedi: $($_.Exception.Message)" }
}

function Send-YsFiyat($ayar, $liste) {
    $jobler = New-Object System.Collections.ArrayList
    $sayi = 0
    for ($i = 0; $i -lt $liste.Count; $i += 200) {
        $son = [math]::Min($i + 200, $liste.Count) - 1
        $parca = New-Object System.Collections.ArrayList
        for ($j = $i; $j -le $son; $j++) { [void]$parca.Add(@{ sku = [string]$liste[$j].sku; price = [double]$liste[$j].fiyat }) }
        $r = Invoke-YsApi $ayar "PUT" (Get-YsKatalogYol $ayar) @{ products = @($parca.ToArray()) }
        if ($r.status -lt 200 -or $r.status -ge 300) {
            Kaydet-GonderilenYs $liste $sayi
            return @{ ok = $false; gonderilen = $sayi; jobler = @($jobler.ToArray()); hata = (Ys-Hata $r) }
        }
        $jid = Ys-Alan $r.veri "job_id"
        if ($jid) { [void]$jobler.Add([string]$jid) }
        $sayi += $parca.Count
    }
    if ($script:ysKatalog) {
        $yeni = @{}
        foreach ($x in $liste) { $yeni[[string]$x.sku] = [double]$x.fiyat }
        foreach ($ur in $script:ysKatalog) { if ($yeni.ContainsKey($ur.sku)) { $ur.fiyat = $yeni[$ur.sku] } }
    }
    Kaydet-GonderilenYs $liste $sayi
    return @{ ok = $true; gonderilen = $sayi; jobler = @($jobler.ToArray()); hata = "" }
}

function Push-YsFiyat($u, $degisiklikler) {
    try {
        $ayar = Get-YsAyar
        if (-not $ayar -or $script:ysMap.Count -eq 0) { return "" }
        $yeni = @{}
        foreach ($d in $degisiklikler) { $yeni[[int]$d["ind"]] = [decimal]$d["yeni"] }
        $liste = New-Object System.Collections.ArrayList
        $supheli = 0
        foreach ($sku in @($script:ysMap.Keys)) {
            $m = $script:ysMap[$sku]
            $bi = [int]$m["birimind"]
            if ($yeni.ContainsKey($bi)) {
                $h = Ys-Hedef $yeni[$bi] ([double]$m["carpan"]) $ayar
                $eski = $null
                if ($m.ContainsKey("sonFiyat")) { $eski = [double]$m["sonFiyat"] }
                if (Test-Supheli $eski $h) { $supheli++; continue }
                [void]$liste.Add(@{ sku = [string]$sku; fiyat = [double]$h })
            }
        }
        if ($liste.Count -eq 0 -and $supheli -eq 0) { return "" }
        if ($liste.Count -eq 0) {
            Log "Yemeksepeti: $supheli urunde buyuk fark var, gonderilmedi ($($u.eposta))"
            return (Push-Mesaj "Yemeksepeti" 0 $supheli "")
        }
        $r = Send-YsFiyat $ayar $liste
        $kim = $u.eposta
        if ($r.ok) {
            $satir = ($liste | ForEach-Object { "{0}:{1}" -f $_.sku, $_.fiyat.ToString([System.Globalization.CultureInfo]::InvariantCulture) }) -join " "
            Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};YEMEKSEPETI;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
            Log "Yemeksepeti fiyat gonderildi: $satir ($kim)"
            return (Push-Mesaj "Yemeksepeti" ([int]$r.gonderilen) $supheli " (15 dk icinde gorunur)")
        }
        Log "Yemeksepeti fiyat gonderilemedi: $($r.hata)"
        return ("Yemeksepeti guncellenemedi: " + $r.hata)
    } catch {
        Log "Yemeksepeti fiyat hatasi: $($_.Exception.Message)"
        return ("Yemeksepeti guncellenemedi: " + $_.Exception.Message)
    }
}

function Test-YsSku([string]$sku) {
    return ($sku.Length -ge 1 -and $sku.Length -le 100 -and $sku -ne "_yok" -and $sku -notmatch '[\x00-\x1f"\\]')
}

function Ys-Eslesme-Hazirla($o, $mevcut, [string]$kim, $kfy) {
    $sku = ([string](Get-F $o "sku")).Trim()
    if (-not (Test-YsSku $sku)) { return @{ hata = "Gecersiz urun kodu." } }
    $bi = [int](Ys-Sayi (Get-F $o "birimind"))
    if ($bi -le 0) { return @{ hata = "Gecersiz birim." } }
    $cr = Get-F $o "carpan"
    $c = [double]1
    if ($null -ne $cr -and [string]$cr -ne "") { $c = Ys-Sayi $cr }
    if ($c -le 0 -or $c -gt 100) { return @{ hata = "Carpan 0 ile 100 arasinda olmali." } }
    if (-not $mevcut.ContainsKey($bi)) { return @{ hata = "Vega'da bu birim bulunamadi." } }
    $ad = ([string](Get-F $o "ad")).Trim()
    if ($ad.Length -gt 200) { $ad = $ad.Substring(0, 200) }
    $kayit = @{ birimind = $bi; carpan = $c; ad = $ad; tarih = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss"); kim = $kim }
    $sf = Eslesme-SonFiyat $o $kfy $sku
    if ($null -ne $sf) { $kayit["sonFiyat"] = $sf }
    return @{ sku = $sku; kayit = $kayit }
}

function Invoke-Ys($ctx, [string]$path) {
    $method = $ctx.Request.HttpMethod
    if ($path -eq "/api/ys/durum") {
        $ayar = Get-YsAyar
        $zam = [double]20
        $ortam = "canli"
        $yuv = Get-YsYuvarlaKurali "200:10,50:5,0:1"
        if ($ayar) { $zam = $ayar.zam; $ortam = $ayar.ortam; $yuv = $ayar.yuvarla }
        SendJson $ctx 200 @{ ok = $true; ayarli = [bool]$ayar; ortam = [string]$ortam; zam = $zam; yuvarla = @($yuv); eslesen = [int]$script:ysMap.Count; sinir = @($script:fiyatSinir) }
        return
    }
    if ($path -eq "/api/ys/aktif") { Invoke-YsAktif $ctx; return }
    $u = Yetki-Gerek $ctx "yonetici"
    if (-not $u) { return }
    $ayar = Get-YsAyar
    if (-not $ayar) { SendJson $ctx 503 @{ ok = $false; error = "Yemeksepeti ayarlanmamis." }; return }
    $yenile = ([string]$ctx.Request.QueryString["yenile"] -eq "1")

    if ($path -eq "/api/ys/katalog") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $kat = Get-YsKatalog $ayar $yenile
        SendJson $ctx 200 @{ ok = $true; zam = $ayar.zam; yuvarla = @($ayar.yuvarla); urunler = @($kat.ToArray()); eslesme = $script:ysMap; yok = @($script:ysYok.ToArray()) }
        return
    }

    if ($path -eq "/api/ys/eslesme") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 400000
        $toplu = Get-F $b "toplu"
        if ($toplu) {
            $liste = @($toplu)
            if ($liste.Count -lt 1 -or $liste.Count -gt 1000) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
            $indler = New-Object System.Collections.ArrayList
            foreach ($o in $liste) { [void]$indler.Add([int](Ys-Sayi (Get-F $o "birimind"))) }
            $mevcut = Get-YsFiyatlar $indler
            $hazir = New-Object System.Collections.ArrayList
            $kfy = Katalog-Fiyat-Indeks $script:ysKatalog "sku"
            foreach ($o in $liste) {
                $h = Ys-Eslesme-Hazirla $o $mevcut $u.eposta $kfy
                if ($h.hata) { SendJson $ctx 400 @{ ok = $false; error = [string]$h.hata }; return }
                [void]$hazir.Add($h)
            }
            foreach ($h in $hazir) {
                $script:ysMap[[string]$h.sku] = $h.kayit
                [void]$script:ysYok.Remove([string]$h.sku)
            }
            Save-YsMap
            Log "Yemeksepeti eslesme (toplu): $($hazir.Count) urun ($($u.eposta))"
            SendJson $ctx 200 @{ ok = $true; eslesen = [int]$script:ysMap.Count; eklenen = [int]$hazir.Count }
            return
        }
        $sku = ([string](Get-F $b "sku")).Trim()
        if (-not (Test-YsSku $sku)) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz urun kodu." }; return }
        if (Get-F $b "sil") {
            $script:ysMap.Remove($sku)
            [void]$script:ysYok.Remove($sku)
            Save-YsMap
            Log "Yemeksepeti eslesme silindi: $sku ($($u.eposta))"
        } elseif (Get-F $b "yok") {
            $script:ysMap.Remove($sku)
            if (-not ($script:ysYok -contains $sku)) { [void]$script:ysYok.Add($sku) }
            Save-YsMap
            Log "Yemeksepeti yok isaretlendi: $sku ($($u.eposta))"
        } else {
            $mevcut = Get-YsFiyatlar @([int](Ys-Sayi (Get-F $b "birimind")))
            $h = Ys-Eslesme-Hazirla $b $mevcut $u.eposta (Katalog-Fiyat-Indeks $script:ysKatalog "sku")
            if ($h.hata) { SendJson $ctx 400 @{ ok = $false; error = [string]$h.hata }; return }
            $script:ysMap[[string]$h.sku] = $h.kayit
            [void]$script:ysYok.Remove([string]$h.sku)
            Save-YsMap
            Log "Yemeksepeti eslesme: $sku -> birim $($h.kayit.birimind) x $($h.kayit.carpan) ($($u.eposta))"
        }
        SendJson $ctx 200 @{ ok = $true; eslesen = [int]$script:ysMap.Count }
        return
    }

    if ($path -eq "/api/ys/carpanli") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $c = Get-Carpanli $script:ysMap $ayar
        SendJson $ctx 200 @{ ok = $true; satirlar = @($c.ToArray()); sinir = @($script:fiyatSinir) }
        return
    }

    if ($path -eq "/api/ys/fark") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $f = Get-YsFark $ayar $yenile
        SendJson $ctx 200 @{ ok = $true; zam = $ayar.zam; yuvarla = @($ayar.yuvarla); farklar = @($f.ToArray()) }
        return
    }

    if ($path -eq "/api/ys/gonder") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 400000
        $f = Get-YsFark $ayar $false
        $secili = $null
        if (-not (Get-F $b "hepsi")) {
            $secili = @{}
            foreach ($s in @(Get-F $b "skular")) { if ($s) { $secili[[string]$s] = $true } }
        }
        $liste = New-Object System.Collections.ArrayList
        foreach ($x in $f) {
            if ($null -eq $secili -or $secili.ContainsKey($x.sku)) { [void]$liste.Add(@{ sku = $x.sku; fiyat = $x.hedef; eski = $x.ysFiyat }) }
        }
        if ($liste.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Gonderilecek fiyat farki yok." }; return }
        $r = Send-YsFiyat $ayar $liste
        $kim = $u.eposta + " " + (Get-IstemciIp $ctx)
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $satir = ($liste | Select-Object -First $r.gonderilen | ForEach-Object { "{0}:{1}->{2}" -f $_.sku, $_.eski.ToString($inv), $_.fiyat.ToString($inv) }) -join " "
        if ($r.gonderilen -gt 0) {
            Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};YEMEKSEPETI;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
            Log "Yemeksepeti toplu fiyat: $($r.gonderilen) urun ($kim)"
        }
        if (-not $r.ok) {
            Log "Yemeksepeti toplu fiyat hatasi: $($r.hata)"
            SendJson $ctx 502 @{ ok = $false; error = ("Yemeksepeti guncellenemedi: " + $r.hata); gonderilen = [int]$r.gonderilen }
            return
        }
        $jid = ""
        if ($r.jobler.Count -gt 0) { $jid = [string]$r.jobler[0] }
        SendJson $ctx 200 @{ ok = $true; jobId = $jid; jobIds = $r.jobler; gonderilen = [int]$r.gonderilen }
        return
    }

    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }
}

$tgoFile = Join-Path $root "trendyol.txt"
$tgoMapFile = Join-Path $root "trendyol-eslesme.json"
$script:tgoStoreOto = ""
$script:tgoStoreDenendi = $null
$script:tgoMap = @{}
$script:tgoYok = New-Object System.Collections.ArrayList
$script:tgoKatalog = $null
$script:tgoKatalogAt = [datetime]::MinValue

function Get-TgoAyar {
    $ham = Read-AyarDosya $tgoFile
    if ($null -eq $ham) { return $null }
    foreach ($k in @("supplier_id", "api_key", "api_secret")) {
        if (-not $ham.ContainsKey($k) -or -not $ham[$k]) { return $null }
    }
    $sup = [string]$ham["supplier_id"]
    if ($sup -notmatch '^[0-9]{1,15}$') { return $null }
    $store = ""
    if ($ham.ContainsKey("store_id") -and ([string]$ham["store_id"]) -match '^[0-9]{1,15}$') { $store = [string]$ham["store_id"] }
    $ortam = "canli"
    if ($ham.ContainsKey("ortam") -and ([string]$ham["ortam"]).ToLowerInvariant() -eq "stage") { $ortam = "stage" }
    $basic = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes([string]$ham["api_key"] + ":" + [string]$ham["api_secret"]))
    return @{ supplierId = $sup; storeId = $store; basic = $basic; ortam = $ortam; zam = (Get-AyarZam $ham); yuvarla = (Get-AyarYuvarla $ham) }
}

function Get-TgoBase($ayar) {
    if ($ayar.ortam -eq "stage") { return "https://stageapi.tgoapis.com" }
    return "https://api.tgoapis.com"
}

function Invoke-TgoApi($ayar, [string]$method, [string]$path, $govde) {
    $json = ""
    if ($null -ne $govde) { $json = $ser.Serialize($govde) }
    $r = $null
    for ($deneme = 0; $deneme -lt 2; $deneme++) {
        $r = Invoke-YsHttp $method ((Get-TgoBase $ayar) + $path) $json "application/json" "" $ayar.basic ($ayar.supplierId + " - SelfIntegration") "Trendyol Go"
        if ($r.status -eq 429 -and $deneme -eq 0) { Start-Sleep -Seconds 3; continue }
        break
    }
    $veri = $null
    if ($r.text) { try { $veri = $ser.DeserializeObject($r.text) } catch { $veri = $null } }
    return @{ status = [int]$r.status; veri = $veri }
}

function Get-TgoKatalog($ayar, [bool]$yenile) {
    if (-not $yenile -and $script:tgoKatalog -and ((Get-Date) - $script:tgoKatalogAt).TotalSeconds -lt 120) { return ,$script:tgoKatalog }
    $liste = New-Object System.Collections.ArrayList
    $gorulen = @{}
    $sayfa = 0
    $toplam = 1
    while ($sayfa -lt $toplam -and $sayfa -lt 200) {
        $yol = "/integrator/product/grocery/suppliers/" + $ayar.supplierId + "/stores/" + $ayar.storeId + "/products?listType=ALL_PRODUCT&page=" + $sayfa + "&size=100"
        $r = Invoke-TgoApi $ayar "GET" $yol $null
        if ($r.status -ne 200 -or -not ($r.veri -is [System.Collections.IDictionary])) { throw ("Trendyol Go urunleri okunamadi: " + (Ys-Hata $r)) }
        $tp = [int](Ys-Sayi (Ys-Alan $r.veri "totalPages"))
        if ($tp -gt 0) { $toplam = $tp }
        $ps = Ys-Alan $r.veri "content"
        if ($ps) {
            foreach ($p in $ps) {
                $bk = ([string](Ys-Alan $p "barcode")).Trim()
                if (-not $bk -or $gorulen.ContainsKey($bk)) { continue }
                $gorulen[$bk] = $true
                $ak = Ys-Alan $p "onSale"
                $aktif = $true
                if ($null -ne $ak) { $aktif = (([string]$ak).ToLowerInvariant() -ne "false") }
                [void]$liste.Add(@{ barkod = $bk; ad = [string](Ys-Alan $p "title"); fiyat = (Ys-Sayi (Ys-Alan $p "sellingPrice")); aktif = [bool]$aktif; stokKodu = [string](Ys-Alan $p "stockCode") })
            }
        }
        $sayfa++
    }
    $script:tgoKatalog = $liste
    $script:tgoKatalogAt = Get-Date
    try { if (Yenile-SonFiyat $script:tgoMap $liste "barkod") { Save-TgoMap } } catch { Log "Trendyol Go son fiyat kaydedilemedi: $($_.Exception.Message)" }
    return ,$liste
}

function Load-TgoMap {
    $script:tgoMap = @{}
    $script:tgoYok = New-Object System.Collections.ArrayList
    if (-not (Test-Path $tgoMapFile)) { return }
    $raw = [System.IO.File]::ReadAllText($tgoMapFile, [System.Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return }
    $o = $ser.DeserializeObject($raw)
    foreach ($k in @($o.Keys)) {
        if ($k -eq "_yok") {
            foreach ($s in @($o[$k])) { if ($s) { [void]$script:tgoYok.Add([string]$s) } }
            continue
        }
        $m = $o[$k]
        $bi = [int](Ys-Sayi (Ys-Alan $m "birimind"))
        if ($bi -le 0) { continue }
        $c = Ys-Sayi (Ys-Alan $m "carpan")
        if ($c -le 0) { $c = [double]1 }
        $script:tgoMap[[string]$k] = Map-Kayit-Oku $m $bi $c
    }
}

function Save-TgoMap {
    $o = @{}
    foreach ($k in @($script:tgoMap.Keys)) { $o[[string]$k] = $script:tgoMap[$k] }
    $o["_yok"] = @($script:tgoYok.ToArray())
    Write-AtomicText $tgoMapFile ($ser.Serialize($o))
}

try { Load-TgoMap } catch { Log "Trendyol Go eslesmeleri okunamadi: $($_.Exception.Message)" }

function Get-TgoFark($ayar, [bool]$yenile) {
    $kat = Get-TgoKatalog $ayar $yenile
    $indler = New-Object System.Collections.ArrayList
    foreach ($k in @($script:tgoMap.Keys)) { [void]$indler.Add([int]$script:tgoMap[$k]["birimind"]) }
    $fy = Get-YsFiyatlar $indler
    $farklar = New-Object System.Collections.ArrayList
    foreach ($ur in $kat) {
        if (-not $script:tgoMap.ContainsKey($ur.barkod)) { continue }
        $m = $script:tgoMap[$ur.barkod]
        $bi = [int]$m["birimind"]
        if (-not $fy.ContainsKey($bi)) { continue }
        $v = $fy[$bi]
        if ($v.fiyat -le 0) { continue }
        $h = Ys-Hedef $v.fiyat ([double]$m["carpan"]) $ayar
        if ([math]::Abs([decimal]$ur.fiyat - $h) -ge [decimal]0.005) {
            [void]$farklar.Add(@{ barkod = $ur.barkod; ad = $ur.ad; tgoFiyat = [double]$ur.fiyat; hedef = [double]$h; birimind = $bi; vegaAd = $v.ad; vegaBirim = $v.birim; carpan = [double]$m["carpan"]; supheli = [bool](Test-Supheli $ur.fiyat $h) })
        }
    }
    return ,$farklar
}

function Kaydet-GonderilenTgo($liste, [int]$adet) {
    try { if (Isle-GonderilenFiyat $script:tgoMap $liste "barkod" $adet) { Save-TgoMap } } catch { Log "Trendyol Go son fiyat kaydedilemedi: $($_.Exception.Message)" }
}

function Send-TgoFiyat($ayar, $liste) {
    $jobler = New-Object System.Collections.ArrayList
    $sayi = 0
    $yol = "/integrator/product/grocery/suppliers/" + $ayar.supplierId + "/products/price-and-inventory"
    for ($i = 0; $i -lt $liste.Count; $i += 500) {
        $son = [math]::Min($i + 500, $liste.Count) - 1
        $parca = New-Object System.Collections.ArrayList
        for ($j = $i; $j -le $son; $j++) { [void]$parca.Add(@{ barcode = [string]$liste[$j].barkod; sellingPrice = [double]$liste[$j].fiyat }) }
        $r = Invoke-TgoApi $ayar "POST" $yol @{ items = @($parca.ToArray()) }
        if ($r.status -lt 200 -or $r.status -ge 300) {
            Kaydet-GonderilenTgo $liste $sayi
            return @{ ok = $false; gonderilen = $sayi; jobler = @($jobler.ToArray()); hata = (Ys-Hata $r) }
        }
        $jid = Ys-Alan $r.veri "batchRequestId"
        if ($jid) { [void]$jobler.Add([string]$jid) }
        $sayi += $parca.Count
    }
    if ($script:tgoKatalog) {
        $yeni = @{}
        foreach ($x in $liste) { $yeni[[string]$x.barkod] = [double]$x.fiyat }
        foreach ($ur in $script:tgoKatalog) { if ($yeni.ContainsKey($ur.barkod)) { $ur.fiyat = $yeni[$ur.barkod] } }
    }
    Kaydet-GonderilenTgo $liste $sayi
    return @{ ok = $true; gonderilen = $sayi; jobler = @($jobler.ToArray()); hata = "" }
}

function Push-TgoFiyat($u, $degisiklikler) {
    try {
        $ayar = Get-TgoAyar
        if (-not $ayar -or $script:tgoMap.Count -eq 0) { return "" }
        $yeni = @{}
        foreach ($d in $degisiklikler) { $yeni[[int]$d["ind"]] = [decimal]$d["yeni"] }
        $liste = New-Object System.Collections.ArrayList
        $supheli = 0
        foreach ($bk in @($script:tgoMap.Keys)) {
            $m = $script:tgoMap[$bk]
            $bi = [int]$m["birimind"]
            if ($yeni.ContainsKey($bi)) {
                $h = Ys-Hedef $yeni[$bi] ([double]$m["carpan"]) $ayar
                $eski = $null
                if ($m.ContainsKey("sonFiyat")) { $eski = [double]$m["sonFiyat"] }
                if (Test-Supheli $eski $h) { $supheli++; continue }
                [void]$liste.Add(@{ barkod = [string]$bk; fiyat = [double]$h })
            }
        }
        if ($liste.Count -eq 0 -and $supheli -eq 0) { return "" }
        if ($liste.Count -eq 0) {
            Log "Trendyol Go: $supheli urunde buyuk fark var, gonderilmedi ($($u.eposta))"
            return (Push-Mesaj "Trendyol Go" 0 $supheli "")
        }
        $r = Send-TgoFiyat $ayar $liste
        $kim = $u.eposta
        if ($r.ok) {
            $satir = ($liste | ForEach-Object { "{0}:{1}" -f $_.barkod, $_.fiyat.ToString([System.Globalization.CultureInfo]::InvariantCulture) }) -join " "
            Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};TRENDYOL;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
            Log "Trendyol Go fiyat gonderildi: $satir ($kim)"
            return (Push-Mesaj "Trendyol Go" ([int]$r.gonderilen) $supheli "")
        }
        Log "Trendyol Go fiyat gonderilemedi: $($r.hata)"
        return ("Trendyol Go guncellenemedi: " + $r.hata)
    } catch {
        Log "Trendyol Go fiyat hatasi: $($_.Exception.Message)"
        return ("Trendyol Go guncellenemedi: " + $_.Exception.Message)
    }
}

function Test-TgoBarkod([string]$bk) {
    return ($bk.Length -ge 1 -and $bk.Length -le 64 -and $bk -ne "_yok" -and $bk -notmatch '[\x00-\x1f\x7f"''\\]')
}

function Tgo-Eslesme-Hazirla($o, $mevcut, [string]$kim, $kfy) {
    $bk = ([string](Get-F $o "barkod")).Trim()
    if (-not (Test-TgoBarkod $bk)) { return @{ hata = "Gecersiz barkod." } }
    $bi = [int](Ys-Sayi (Get-F $o "birimind"))
    if ($bi -le 0) { return @{ hata = "Gecersiz birim." } }
    $cr = Get-F $o "carpan"
    $c = [double]1
    if ($null -ne $cr -and [string]$cr -ne "") { $c = Ys-Sayi $cr }
    if ($c -le 0 -or $c -gt 100) { return @{ hata = "Carpan 0 ile 100 arasinda olmali." } }
    if (-not $mevcut.ContainsKey($bi)) { return @{ hata = "Vega'da bu birim bulunamadi." } }
    $ad = ([string](Get-F $o "ad")).Trim()
    if ($ad.Length -gt 200) { $ad = $ad.Substring(0, 200) }
    $kayit = @{ birimind = $bi; carpan = $c; ad = $ad; tarih = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss"); kim = $kim }
    $sf = Eslesme-SonFiyat $o $kfy $bk
    if ($null -ne $sf) { $kayit["sonFiyat"] = $sf }
    return @{ barkod = $bk; kayit = $kayit }
}

function Get-TgoStoreOto($ayar) {
    if ($ayar.storeId) { return [string]$ayar.storeId }
    if ($script:tgoStoreOto) { return $script:tgoStoreOto }
    if ($script:tgoStoreDenendi -and ((Get-Date) - $script:tgoStoreDenendi).TotalMinutes -lt 10) { return "" }
    $script:tgoStoreDenendi = Get-Date
    try {
        $r = Invoke-TgoApi $ayar "GET" ("/integrator/store/grocery/suppliers/" + $ayar.supplierId + "/store-listing?page=0&size=50") $null
        if ($r.status -ne 200) { Log ("Trendyol Go sube listesi okunamadi: " + (Ys-Hata $r)); return "" }
        $gs = Ys-Alan $r.veri "groceries"
        $ilk = ""
        $adlar = New-Object System.Collections.ArrayList
        if ($gs) {
            foreach ($g in $gs) {
                $gid = [string](Ys-Alan $g "id")
                if ($gid -notmatch '^[0-9]{1,15}$') { continue }
                [void]$adlar.Add($gid + " " + [string](Ys-Alan $g "name"))
                if (-not $ilk) { $ilk = $gid }
            }
        }
        if ($ilk) {
            Log ("Trendyol Go subeleri: " + ($adlar -join ", ") + " -> kullanilan " + $ilk)
            $script:tgoStoreOto = $ilk
        }
        return $ilk
    } catch {
        Log "Trendyol Go sube listesi hatasi: $($_.Exception.Message)"
        return ""
    }
}

function Invoke-Tgo($ctx, [string]$path) {
    $method = $ctx.Request.HttpMethod
    if ($path -eq "/api/tgo/durum") {
        $ayar = Get-TgoAyar
        $zam = [double]20
        $ortam = "canli"
        $yuv = Get-YsYuvarlaKurali "200:10,50:5,0:1"
        $storeVar = $false
        if ($ayar) { $zam = $ayar.zam; $ortam = $ayar.ortam; $yuv = $ayar.yuvarla; $storeVar = [bool](Get-TgoStoreOto $ayar) }
        SendJson $ctx 200 @{ ok = $true; ayarli = [bool]$ayar; ortam = [string]$ortam; zam = $zam; yuvarla = @($yuv); eslesen = [int]$script:tgoMap.Count; storeVar = $storeVar; sinir = @($script:fiyatSinir) }
        return
    }
    if ($path -eq "/api/tgo/aktif") { Invoke-TgoAktif $ctx; return }
    $u = Yetki-Gerek $ctx "yonetici"
    if (-not $u) { return }
    $ayar = Get-TgoAyar
    if (-not $ayar) { SendJson $ctx 503 @{ ok = $false; error = "Trendyol Go ayarlanmamis." }; return }
    $ayar.storeId = Get-TgoStoreOto $ayar
    $yenile = ([string]$ctx.Request.QueryString["yenile"] -eq "1")

    if ($path -eq "/api/tgo/katalog") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        if (-not $ayar.storeId) { SendJson $ctx 503 @{ ok = $false; error = "Trendyol Go sube numarasi bulunamadi. trendyol.txt dosyasina store_id yazin." }; return }
        $kat = Get-TgoKatalog $ayar $yenile
        SendJson $ctx 200 @{ ok = $true; zam = $ayar.zam; yuvarla = @($ayar.yuvarla); urunler = @($kat.ToArray()); eslesme = $script:tgoMap; yok = @($script:tgoYok.ToArray()) }
        return
    }

    if ($path -eq "/api/tgo/eslesme") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 400000
        $toplu = Get-F $b "toplu"
        if ($toplu) {
            $liste = @($toplu)
            if ($liste.Count -lt 1 -or $liste.Count -gt 1000) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
            $indler = New-Object System.Collections.ArrayList
            foreach ($o in $liste) { [void]$indler.Add([int](Ys-Sayi (Get-F $o "birimind"))) }
            $mevcut = Get-YsFiyatlar $indler
            $hazir = New-Object System.Collections.ArrayList
            $kfy = Katalog-Fiyat-Indeks $script:tgoKatalog "barkod"
            foreach ($o in $liste) {
                $h = Tgo-Eslesme-Hazirla $o $mevcut $u.eposta $kfy
                if ($h.hata) { SendJson $ctx 400 @{ ok = $false; error = [string]$h.hata }; return }
                [void]$hazir.Add($h)
            }
            foreach ($h in $hazir) {
                $script:tgoMap[[string]$h.barkod] = $h.kayit
                [void]$script:tgoYok.Remove([string]$h.barkod)
            }
            Save-TgoMap
            Log "Trendyol Go eslesme (toplu): $($hazir.Count) urun ($($u.eposta))"
            SendJson $ctx 200 @{ ok = $true; eslesen = [int]$script:tgoMap.Count; eklenen = [int]$hazir.Count }
            return
        }
        $bk = ([string](Get-F $b "barkod")).Trim()
        if (-not (Test-TgoBarkod $bk)) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz barkod." }; return }
        if (Get-F $b "sil") {
            $script:tgoMap.Remove($bk)
            [void]$script:tgoYok.Remove($bk)
            Save-TgoMap
            Log "Trendyol Go eslesme silindi: $bk ($($u.eposta))"
        } elseif (Get-F $b "yok") {
            $script:tgoMap.Remove($bk)
            if (-not ($script:tgoYok -contains $bk)) { [void]$script:tgoYok.Add($bk) }
            Save-TgoMap
            Log "Trendyol Go yok isaretlendi: $bk ($($u.eposta))"
        } else {
            $mevcut = Get-YsFiyatlar @([int](Ys-Sayi (Get-F $b "birimind")))
            $h = Tgo-Eslesme-Hazirla $b $mevcut $u.eposta (Katalog-Fiyat-Indeks $script:tgoKatalog "barkod")
            if ($h.hata) { SendJson $ctx 400 @{ ok = $false; error = [string]$h.hata }; return }
            $script:tgoMap[[string]$h.barkod] = $h.kayit
            [void]$script:tgoYok.Remove([string]$h.barkod)
            Save-TgoMap
            Log "Trendyol Go eslesme: $bk -> birim $($h.kayit.birimind) x $($h.kayit.carpan) ($($u.eposta))"
        }
        SendJson $ctx 200 @{ ok = $true; eslesen = [int]$script:tgoMap.Count }
        return
    }

    if ($path -eq "/api/tgo/carpanli") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $c = Get-Carpanli $script:tgoMap $ayar
        SendJson $ctx 200 @{ ok = $true; satirlar = @($c.ToArray()); sinir = @($script:fiyatSinir) }
        return
    }

    if ($path -eq "/api/tgo/fark") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        if (-not $ayar.storeId) { SendJson $ctx 503 @{ ok = $false; error = "Trendyol Go sube numarasi bulunamadi. trendyol.txt dosyasina store_id yazin." }; return }
        $f = Get-TgoFark $ayar $yenile
        SendJson $ctx 200 @{ ok = $true; zam = $ayar.zam; yuvarla = @($ayar.yuvarla); farklar = @($f.ToArray()) }
        return
    }

    if ($path -eq "/api/tgo/gonder") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        if (-not $ayar.storeId) { SendJson $ctx 503 @{ ok = $false; error = "Trendyol Go sube numarasi bulunamadi. trendyol.txt dosyasina store_id yazin." }; return }
        $b = Read-JsonBody $ctx 400000
        $f = Get-TgoFark $ayar $false
        $secili = $null
        if (-not (Get-F $b "hepsi")) {
            $secili = @{}
            foreach ($s in @(Get-F $b "barkodlar")) { if ($s) { $secili[[string]$s] = $true } }
        }
        $liste = New-Object System.Collections.ArrayList
        foreach ($x in $f) {
            if ($null -eq $secili -or $secili.ContainsKey($x.barkod)) { [void]$liste.Add(@{ barkod = $x.barkod; fiyat = $x.hedef; eski = $x.tgoFiyat }) }
        }
        if ($liste.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Gonderilecek fiyat farki yok." }; return }
        $r = Send-TgoFiyat $ayar $liste
        $kim = $u.eposta + " " + (Get-IstemciIp $ctx)
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $satir = ($liste | Select-Object -First $r.gonderilen | ForEach-Object { "{0}:{1}->{2}" -f $_.barkod, $_.eski.ToString($inv), $_.fiyat.ToString($inv) }) -join " "
        if ($r.gonderilen -gt 0) {
            Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};TRENDYOL;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
            Log "Trendyol Go toplu fiyat: $($r.gonderilen) urun ($kim)"
        }
        if (-not $r.ok) {
            Log "Trendyol Go toplu fiyat hatasi: $($r.hata)"
            SendJson $ctx 502 @{ ok = $false; error = ("Trendyol Go guncellenemedi: " + $r.hata); gonderilen = [int]$r.gonderilen }
            return
        }
        $jid = ""
        if ($r.jobler.Count -gt 0) { $jid = [string]$r.jobler[0] }
        SendJson $ctx 200 @{ ok = $true; jobId = $jid; jobIds = $r.jobler; gonderilen = [int]$r.gonderilen }
        return
    }

    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }
}

function Bekleyen-Platform([string]$plat, $harita, $ayar, $fy, $satirlar) {
    $bilinmeyen = 0
    foreach ($k in @($harita.Keys)) {
        $m = $harita[$k]
        $bi = [int]$m["birimind"]
        if (-not $fy.ContainsKey($bi)) { continue }
        $v = $fy[$bi]
        if ($v.fiyat -le 0) { continue }
        if (-not $m.ContainsKey("sonFiyat")) { $bilinmeyen++; continue }
        $h = Ys-Hedef $v.fiyat ([double]$m["carpan"]) $ayar
        $eski = [decimal][double]$m["sonFiyat"]
        if ([math]::Abs($h - $eski) -lt [decimal]0.005) { continue }
        if ($m.ContainsKey("yoksay") -and [math]::Abs($h - [decimal][double]$m["yoksay"]) -lt [decimal]0.005) { continue }
        [void]$satirlar.Add(@{ platform = $plat; anahtar = [string]$k; ad = [string]$m["ad"]; vegaAd = $v.ad; vegaBirim = $v.birim; carpan = [double]$m["carpan"]; eski = [double]$m["sonFiyat"]; yeni = [double]$h; supheli = [bool](Test-Supheli $m["sonFiyat"] $h) })
    }
    return $bilinmeyen
}

function Get-Bekleyen {
    $ysAyar = Get-YsAyar
    $tgoAyar = Get-TgoAyar
    $indler = New-Object System.Collections.ArrayList
    if ($ysAyar) { foreach ($k in @($script:ysMap.Keys)) { [void]$indler.Add([int]$script:ysMap[$k]["birimind"]) } }
    if ($tgoAyar) { foreach ($k in @($script:tgoMap.Keys)) { [void]$indler.Add([int]$script:tgoMap[$k]["birimind"]) } }
    $fy = Get-YsFiyatlar $indler
    $satirlar = New-Object System.Collections.ArrayList
    $bYs = 0
    $bTgo = 0
    if ($ysAyar) { $bYs = Bekleyen-Platform "ys" $script:ysMap $ysAyar $fy $satirlar }
    if ($tgoAyar) { $bTgo = Bekleyen-Platform "tgo" $script:tgoMap $tgoAyar $fy $satirlar }
    return @{ satirlar = $satirlar; bilinmeyen = @{ ys = [int]$bYs; tgo = [int]$bTgo }; ysAyar = $ysAyar; tgoAyar = $tgoAyar }
}

function Bekleyen-Secim($b, [string]$alan) {
    $s = @{}
    foreach ($x in @(Get-F $b $alan)) { if ($x) { $s[[string]$x] = $true } }
    return $s
}

function Invoke-Bekleyen($ctx, [string]$path) {
    $method = $ctx.Request.HttpMethod
    $u = Yetki-Gerek $ctx "yonetici"
    if (-not $u) { return }

    if ($path -eq "/api/bekleyen") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $r = Get-Bekleyen
        SendJson $ctx 200 @{ ok = $true; satirlar = @($r.satirlar.ToArray()); bilinmeyen = $r.bilinmeyen; sinir = @($script:fiyatSinir) }
        return
    }

    if ($path -eq "/api/bekleyen/gonder") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 400000
        $ysSec = Bekleyen-Secim $b "ys"
        $tgoSec = Bekleyen-Secim $b "tgo"
        $r = Get-Bekleyen
        $ysListe = New-Object System.Collections.ArrayList
        $tgoListe = New-Object System.Collections.ArrayList
        foreach ($x in $r.satirlar) {
            if ($x.platform -eq "ys" -and $ysSec.ContainsKey($x.anahtar)) { [void]$ysListe.Add(@{ sku = $x.anahtar; fiyat = $x.yeni; eski = $x.eski }) }
            if ($x.platform -eq "tgo" -and $tgoSec.ContainsKey($x.anahtar)) { [void]$tgoListe.Add(@{ barkod = $x.anahtar; fiyat = $x.yeni; eski = $x.eski }) }
        }
        if ($ysListe.Count -eq 0 -and $tgoListe.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Gonderilecek guncelleme yok." }; return }
        $kim = $u.eposta + " " + (Get-IstemciIp $ctx)
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $ysSonuc = @{ gonderilen = 0; hata = "" }
        $tgoSonuc = @{ gonderilen = 0; hata = "" }

        if ($ysListe.Count -gt 0) {
            try {
                if (-not $r.ysAyar) { throw "Yemeksepeti ayarlanmamis." }
                $s = Send-YsFiyat $r.ysAyar $ysListe
                $ysSonuc.gonderilen = [int]$s.gonderilen
                if (-not $s.ok) { $ysSonuc.hata = [string]$s.hata }
                if ($s.gonderilen -gt 0) {
                    $parcalar = New-Object System.Collections.ArrayList
                    for ($i = 0; $i -lt $s.gonderilen -and $i -lt $ysListe.Count; $i++) { [void]$parcalar.Add(("{0}:{1}->{2}" -f $ysListe[$i].sku, $ysListe[$i].eski.ToString($inv), $ysListe[$i].fiyat.ToString($inv))) }
                    $satir = $parcalar -join " "
                    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};YEMEKSEPETI;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
                    Log "Yemeksepeti bekleyen fiyat: $($s.gonderilen) urun ($kim)"
                }
                if (-not $s.ok) { Log "Yemeksepeti bekleyen fiyat hatasi: $($s.hata)" }
            } catch {
                $ysSonuc.hata = [string]$_.Exception.Message
                Log "Yemeksepeti bekleyen fiyat hatasi: $($_.Exception.Message)"
            }
        }

        if ($tgoListe.Count -gt 0) {
            try {
                if (-not $r.tgoAyar) { throw "Trendyol Go ayarlanmamis." }
                $s = Send-TgoFiyat $r.tgoAyar $tgoListe
                $tgoSonuc.gonderilen = [int]$s.gonderilen
                if (-not $s.ok) { $tgoSonuc.hata = [string]$s.hata }
                if ($s.gonderilen -gt 0) {
                    $parcalar = New-Object System.Collections.ArrayList
                    for ($i = 0; $i -lt $s.gonderilen -and $i -lt $tgoListe.Count; $i++) { [void]$parcalar.Add(("{0}:{1}->{2}" -f $tgoListe[$i].barkod, $tgoListe[$i].eski.ToString($inv), $tgoListe[$i].fiyat.ToString($inv))) }
                    $satir = $parcalar -join " "
                    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};TRENDYOL;{1};{2}" -f (Get-Date), $satir, $kim) -Encoding UTF8
                    Log "Trendyol Go bekleyen fiyat: $($s.gonderilen) urun ($kim)"
                }
                if (-not $s.ok) { Log "Trendyol Go bekleyen fiyat hatasi: $($s.hata)" }
            } catch {
                $tgoSonuc.hata = [string]$_.Exception.Message
                Log "Trendyol Go bekleyen fiyat hatasi: $($_.Exception.Message)"
            }
        }

        $tamam = (-not $ysSonuc.hata) -and (-not $tgoSonuc.hata)
        SendJson $ctx 200 @{ ok = [bool]$tamam; ys = $ysSonuc; tgo = $tgoSonuc }
        return
    }

    if ($path -eq "/api/bekleyen/yoksay") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 400000
        $ysSec = Bekleyen-Secim $b "ys"
        $tgoSec = Bekleyen-Secim $b "tgo"
        $r = Get-Bekleyen
        $sayi = 0
        $ysDeg = $false
        $tgoDeg = $false
        foreach ($x in $r.satirlar) {
            if ($x.platform -eq "ys" -and $ysSec.ContainsKey($x.anahtar)) {
                $script:ysMap[$x.anahtar]["yoksay"] = [double]$x.yeni
                $ysDeg = $true
                $sayi++
            }
            if ($x.platform -eq "tgo" -and $tgoSec.ContainsKey($x.anahtar)) {
                $script:tgoMap[$x.anahtar]["yoksay"] = [double]$x.yeni
                $tgoDeg = $true
                $sayi++
            }
        }
        if ($ysDeg) { Save-YsMap }
        if ($tgoDeg) { Save-TgoMap }
        if ($sayi -gt 0) { Log "Bekleyen fiyat yoksayildi: $sayi urun ($($u.eposta))" }
        SendJson $ctx 200 @{ ok = $true; sayi = [int]$sayi }
        return
    }

    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }
}

function TeraziPlu([string]$stokKodu) {
    if ($stokKodu -match '(?i)TRZ[^0-9]*0*([0-9]+)') { return [int]$Matches[1] }
    return 0
}

function Sync-TeraziFiyat([int]$stok) {
    $teraziMesaj = ""
    if (Get-CLMdb) {
        try {
            $q = New-Object System.Data.SqlClient.SqlConnection($connStr)
            $q.Open()
            $qc = $q.CreateCommand()
            $qc.CommandText = "SELECT s.STOKKODU, CASE WHEN ISNULL(b.SATISFIYATI1,0)>0 THEN b.SATISFIYATI1 ELSE ISNULL(b.SATISFIYATI,0) END AS KGFIYAT FROM dbo.F0101TBLSTOKLAR s JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM WHERE s.IND = @s"
            [void]$qc.Parameters.AddWithValue("@s", $stok)
            $rr = $qc.ExecuteReader()
            $sk = ""; $kg = [decimal]0
            if ($rr.Read()) { $sk = [string]$rr["STOKKODU"]; $kg = [decimal]$rr["KGFIYAT"] }
            $rr.Close(); $q.Close()
            $plu = TeraziPlu $sk
            if ($plu -gt 0 -and $kg -gt 0) {
                $cl = Invoke-CL $plu $kg
                $script:clList = $null
                Log "CL yazma: PLU $plu, fiyat $kg -> $cl"
                if ($cl -like "OK *") {
                    $n = ($cl -split " ")[1]
                    if ([int]$n -ge 1) {
                        $lines = Invoke-CLSend $plu
                        foreach ($l in $lines) { Log "Terazi gonderim: $l" }
                        $teraziMesaj = Format-Send $lines "urun kodu $plu"
                    }
                    else { $teraziMesaj = "Terazide urun kodu $plu bulunamadi, terazi fiyati degismedi. CL Works'te bu urunun kodunu $plu yapin." }
                } elseif ($cl) { $teraziMesaj = "Terazi guncellenemedi." }
            }
        } catch { Log "CL yazma hatasi: $($_.Exception.Message)"; $teraziMesaj = "Terazi guncellenemedi." }
    }
    return [string]$teraziMesaj
}

function Set-Price($ctx) {
    $u = Yetki-Gerek $ctx "fiyat"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $stok = [int]$b["stok"]
    $list = @($b["degisiklikler"])
    if ($stok -le 0 -or $list.Count -lt 1 -or $list.Count -gt 30) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
    foreach ($d in $list) {
        $y = [decimal]$d["yeni"]
        if ([int]$d["ind"] -le 0 -or $y -le 0 -or $y -ge 1000000) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz fiyat." }; return }
    }
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $done = New-Object System.Collections.Generic.List[string]
    try {
        $conn.Open()
        $tx = $conn.BeginTransaction()
        foreach ($d in $list) {
            $cmd = $conn.CreateCommand()
            $cmd.Transaction = $tx
            $cmd.CommandText = "UPDATE dbo.F0101TBLBIRIMLEREX SET ESKIFIYAT1 = SATISFIYATI1, SATISFIYATI1 = @yeni, FIYATDEGISMETARIHI1 = GETDATE() WHERE IND = @ind AND STOKNO = @stok AND (ABS(ISNULL(SATISFIYATI1, 0) - @eski) < 0.005 OR (ISNULL(SATISFIYATI1, 0) = 0 AND ABS(ISNULL(SATISFIYATI, 0) - @eski) < 0.005))"
            [void]$cmd.Parameters.AddWithValue("@yeni", [decimal]$d["yeni"])
            [void]$cmd.Parameters.AddWithValue("@eski", [decimal]$d["eski"])
            [void]$cmd.Parameters.AddWithValue("@ind", [int]$d["ind"])
            [void]$cmd.Parameters.AddWithValue("@stok", $stok)
            if ($cmd.ExecuteNonQuery() -ne 1) {
                $tx.Rollback()
                $script:cache = $null
                SendJson $ctx 409 @{ ok = $false; error = "Bu urunun fiyati bu arada degismis. Hicbir birim degistirilmedi, liste yenilendi, tekrar deneyin." }
                return
            }
            [void]$done.Add(("{0}:{1}->{2}" -f [int]$d["ind"], [decimal]$d["eski"], [decimal]$d["yeni"]))
        }
        $tx.Commit()
    } finally {
        $conn.Close()
    }
    $script:cache = $null
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    $line = "{0:yyyy-MM-dd HH:mm:ss};FIYAT;{1};{2};{3};{4}" -f (Get-Date), $stok, ([string]$b["ad"]).Replace(";", " "), ($done -join " "), $ip
    Add-Content -Path $changeLog -Value $line -Encoding UTF8
    Log "Fiyat degisti: stok $stok, $($done -join ' ') ($ip)"

    $teraziMesaj = Sync-TeraziFiyat $stok
    $ysMesaj = Push-YsFiyat $u $list
    $tgoMesaj = Push-TgoFiyat $u $list
    SendJson $ctx 200 @{ ok = $true; adet = [int]$done.Count; teraziMesaj = [string]$teraziMesaj; ysMesaj = [string]$ysMesaj; tgoMesaj = [string]$tgoMesaj }
}

function J([string]$v) { return [System.Web.HttpUtility]::JavaScriptStringEncode($v, $true) }
function N($v) { return ([double]$v).ToString([System.Globalization.CultureInfo]::InvariantCulture) }

function Get-Lists {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sb = New-Object System.Text.StringBuilder
    $hatalar = New-Object System.Collections.Generic.List[string]
    $kdv = New-Object System.Collections.Generic.List[string]
    $birim = New-Object System.Collections.Generic.List[string]
    $fiyatAdi = New-Object System.Collections.Generic.List[string]
    $ozel = @{}
    $next = 1
    $kullanilan = @{}
    $son = @{ ind = 0; no = 0 }
    try {
        $conn.Open()
        $q = {
            param([string]$sql, [string]$ad, [scriptblock]$satir)
            try {
                $cmd = $conn.CreateCommand()
                $cmd.CommandText = $sql
                $r = $cmd.ExecuteReader()
                try { while ($r.Read()) { & $satir $r } } finally { $r.Close() }
            } catch {
                [void]$hatalar.Add("$ad`: $($_.Exception.Message)")
                Log "Liste okunamadi ($ad): $($_.Exception.Message)"
            }
        }
        & $q "SELECT IND, ACIKLAMA, KDV FROM dbo.F0101TBLKDVGRUPLARI ORDER BY IND" "kdv" { param($r) [void]$kdv.Add(('{"ind":' + [int]$r["IND"] + ',"ad":' + (J ([string]$r["ACIKLAMA"])) + ',"oran":' + (N $r["KDV"]) + '}')) }
        & $q "SELECT DEGER FROM dbo.TBLBIRIMTAN ORDER BY IND" "birim" { param($r) $v = ([string]$r["DEGER"]).Trim(); if ($v) { [void]$birim.Add((J $v)) } }
        & $q "SELECT DEGER FROM dbo.TBLFIYATTAN ORDER BY IND" "fiyatAdi" { param($r) $v = ([string]$r["DEGER"]).Trim(); if ($v) { [void]$fiyatAdi.Add((J $v)) } }
        & $q "SELECT b.BARCODE FROM dbo.F0101TBLBIRIMLEREX b JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE s.STOKKODU LIKE 'TRZ-%' AND LEN(b.BARCODE) BETWEEN 1 AND 6 AND b.BARCODE NOT LIKE '%[^0-9]%'" "sonrakiPlu" { param($r) $kullanilan[[int][string]$r["BARCODE"]] = $true }
        & $q "SELECT KOD, CATEGORY FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY IN (1, 2, 3, 4, 5, 6, 7, 9, 10) AND KOD IS NOT NULL ORDER BY IND DESC" "ozelKodlar" {
            param($r)
            $v = ([string]$r["KOD"]).Trim(); $k = [string][int]$r["CATEGORY"]
            if (-not $v) { return }
            if (-not $ozel.ContainsKey($k)) { $ozel[$k] = New-Object System.Collections.Generic.List[string] }
            if (-not ($ozel[$k] -contains $v)) { [void]$ozel[$k].Add($v) }
        }
        & $q "SELECT s.IND, SUBSTRING(s.STOKKODU, 5, 20) AS NO FROM dbo.F0101TBLSTOKLAR s WHERE s.STOKKODU LIKE 'TRZ-%' AND LEN(SUBSTRING(s.STOKKODU, 5, 20)) BETWEEN 1 AND 6 AND SUBSTRING(s.STOKKODU, 5, 20) NOT LIKE '%[^0-9]%'" "sonrakiKod" {
            param($r)
            $no = [int][string]$r["NO"]
            $kullanilan[$no] = $true
            if ([int]$r["IND"] -gt $son["ind"]) { $son["ind"] = [int]$r["IND"]; $son["no"] = $no }
        }
    } finally {
        $conn.Close()
    }
    $next = [int]$son["no"] + 1
    while ($kullanilan.ContainsKey($next) -and $next -lt 999999) { $next++ }
    if ($birim.Count -eq 0) { foreach ($v in @("ADET", "KG")) { [void]$birim.Add((J $v)) } }
    if ($fiyatAdi.Count -eq 0) { [void]$fiyatAdi.Add((J "FIYAT")) }
    [void]$sb.Append('{"ok":true,"kdv":[').Append(($kdv -join ",")).Append('],"birim":[').Append(($birim -join ",")).Append('],"fiyatAdi":[').Append(($fiyatAdi -join ","))
    [void]$sb.Append('],"ozel":{').Append((($ozel.Keys | Sort-Object | ForEach-Object { '"' + $_ + '":[' + (($ozel[$_] | ForEach-Object { J $_ }) -join ",") + ']' }) -join ",")).Append('}')
    [void]$sb.Append(',"sonrakiPlu":').Append((J ($next.ToString().PadLeft(5, "0")))).Append(',"hatalar":[').Append((($hatalar | ForEach-Object { J $_ }) -join ",")).Append(']}')
    return ,([System.Text.Encoding]::UTF8.GetBytes($sb.ToString()))
}

function Add-Product($ctx) {
    $u = Yetki-Gerek $ctx "ekle"
    if (-not $u) { return }
    $b = Read-JsonBody $ctx
    $ad = ([string]$b["ad"]).Trim()
    $kod = ([string]$b["stokKodu"]).Trim()
    $barkod = ([string]$b["barkod"]).Trim()
    $birim = ([string]$b["birim"]).Trim().ToUpperInvariant()
    $fiyatAdi = ([string]$b["fiyatAdi"]).Trim()
    $uretici = ([string]$b["uretici"]).Trim()
    $f1 = [decimal]$b["fiyat1"]; $f2 = [decimal]$b["fiyat2"]; $f3 = [decimal]$b["fiyat3"]
    $alis = [decimal]$b["alisFiyati"]
    $alisKdv = [int]$b["alisKdv"]
    $kdvGrubu = [int]$b["kdvGrubu"]
    $kdvDahil = [bool]$b["kdvDahil"]
    $terazi = [bool]$b["terazi"]
    if (-not $ad -or $ad.Length -gt 100) { SendJson $ctx 400 @{ ok = $false; error = "Stok adi bos ya da cok uzun." }; return }
    if (-not $kod -or $kod.Length -gt 50) { SendJson $ctx 400 @{ ok = $false; error = "Stok kodu bos ya da cok uzun." }; return }
    if ($barkod.Length -gt 50) { SendJson $ctx 400 @{ ok = $false; error = "Barkod cok uzun." }; return }
    if ($f1 -le 0 -or $f1 -ge 1000000 -or $f2 -lt 0 -or $f3 -lt 0 -or $alis -lt 0) { SendJson $ctx 400 @{ ok = $false; error = "Fiyatlari kontrol edin." }; return }
    if (-not $birim) { $birim = "ADET" }
    if (-not $fiyatAdi) { $fiyatAdi = "FIYAT" }
    $ozelKod = @{}
    $oz = $b["ozel"]
    foreach ($n in @(1, 2, 3, 4, 5, 6, 7, 9, 10)) {
        $v = ""
        if ($oz -and $oz.ContainsKey("$n")) { $v = ([string]$oz["$n"]).Trim() }
        if ($v.Length -gt 100) { SendJson $ctx 400 @{ ok = $false; error = "Ozel kod cok uzun (en fazla 100 karakter)." }; return }
        $ozelKod["$n"] = $v
    }
    $clIstek = $null
    if ($terazi -and $b["cl"] -and (Get-CLMdb)) {
        $c = $b["cl"]
        $clIstek = @{ plu = [int]$c["plu"]; tip = [int]$c["tip"]; icerik = [int]$c["icerik"]; skt = [int]$c["skt"]; ad = ([string]$c["ad"]).Trim(); item = (TeraziPlu $kod) }
        if ($clIstek.plu -le 0 -or $clIstek.plu -ge 1000) { SendJson $ctx 400 @{ ok = $false; error = "Terazi PLU no 1 ile 999 arasinda olmali." }; return }
        if ($clIstek.tip -ne 1 -and $clIstek.tip -ne 2) { SendJson $ctx 400 @{ ok = $false; error = "Terazi tipi 1 (Agirlik) ya da 2 (Adet) olmali." }; return }
        if ($clIstek.icerik -lt 0 -or $clIstek.icerik -gt 65535) { SendJson $ctx 400 @{ ok = $false; error = "Icerik no gecersiz." }; return }
        if ($clIstek.skt -lt 0 -or $clIstek.skt -gt 9999) { SendJson $ctx 400 @{ ok = $false; error = "Son kullanma gecersiz." }; return }
        if (-not $clIstek.ad -or $clIstek.ad.Length -gt 60) { SendJson $ctx 400 @{ ok = $false; error = "Terazideki ad bos ya da cok uzun." }; return }
        if ($clIstek.item -le 0) { SendJson $ctx 400 @{ ok = $false; error = "Terazi urunu icin stok kodu TRZ-sayi seklinde olmali (ornek TRZ-650)." }; return }
        $used = Get-CLUsed
        if ($used.ContainsKey($clIstek.plu)) {
            $oneri = 1; while ($oneri -lt 1000 -and $used.ContainsKey($oneri)) { $oneri++ }
            SendJson $ctx 409 @{ ok = $false; error = ("Terazide PLU {0} dolu ({1}). Ilk bos PLU: {2}. Hicbir sey eklenmedi." -f $clIstek.plu, $used[$clIstek.plu], $oneri); oneri = [int]$oneri }
            return
        }
    }
    $std = 0
    if ($terazi) { $std = 5 }
    elseif ($barkod -match '^\d{13}$') { $std = 1 }
    $maliyet = if ($alis -gt 0) { $alis } else { $f1 }
    $sql = @"
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @kdv decimal(18, 8) = (SELECT KDV FROM dbo.F0101TBLKDVGRUPLARI WHERE IND = @kdvGrubu);
IF @kdv IS NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'kdv' AS neden, N'' AS ad; RETURN; END;
DECLARE @var nvarchar(200) = (SELECT TOP 1 MALINCINSI FROM dbo.F0101TBLSTOKLAR WITH (UPDLOCK, HOLDLOCK) WHERE STOKKODU = @kod);
IF @var IS NOT NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'kod' AS neden, @var AS ad; RETURN; END;
IF @barkod <> N''
BEGIN
  SET @var = (SELECT TOP 1 s.MALINCINSI FROM dbo.F0101TBLBIRIMLEREX b WITH (UPDLOCK, HOLDLOCK) JOIN dbo.F0101TBLSTOKLAR s ON s.IND = b.STOKNO WHERE b.BARCODE = @barkod);
  IF @var IS NOT NULL BEGIN ROLLBACK; SELECT -1 AS sonuc, N'barkod' AS neden, @var AS ad; RETURN; END;
END;
INSERT INTO dbo.F0101TBLSTOKLAR (MALINCINSI, STOKKODU, DEPOSEVIYESI, URETICI, AYLIKVADE, DEPO, GARANTI, PRIM, IPTAL, STOKTIPI, STOKTAKIP, TEMINYERI, RAFOMRU, KALAN, REZERV,
  KOD1, KOD2, KOD3, KOD4, KOD5, KOD6, KOD7, KOD8, KOD9, KOD10, TAKSITSAYISI, ALISFIYATI, ESKIALISFIYATI, KARTINACILMATARIHI, MALIYET, KDVGRUBU, AKTIF,
  ISCILIKIND, ISCILIKBIRIMIND, ISCILIKACIKLAMA, STATUS, OIV, KARORANI, OTV, ALISKDVORANI)
VALUES (@ad, @kod, 1, NULLIF(@uretici, N''), 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0,
  @k1, @k2, @k3, @k4, @k5, @k6, @k7, N'', NULLIF(@k9, N''), NULLIF(@k10, N''), 0, @alis, 0, GETDATE(), @maliyet, @kdvGrubu, 0,
  0, 0, N'', 1, 0, 0, 0, @alisKdv);
DECLARE @s int = SCOPE_IDENTITY();
INSERT INTO dbo.F0101TBLBIRIMLEREX (BIRIMADI, CARPAN, BARCODE, BARCODESTD, STOKNO, ACIKLAMA, KDV, KDVDAHIL, EN, BOY, YUKSEKLIK, AGIRLIK, HACIM,
  SATISFIYATI1, SATISFIYATI2, SATISFIYATI3, PB1, PB2, PB3, ESKIFIYAT1, ESKIFIYAT2, ESKIFIYAT3, FIYATDEGISMETARIHI1, VARSAYILAN, ANABIRIM)
VALUES (@birim, 1, @barkod, @std, @s, @fiyatAdi, @kdv, @kdvDahil, 0, 0, 0, 0, 0,
  @f1, @f2, @f3, N'TL', N'TL', N'TL', 0, 0, 0, GETDATE(), 1, 1);
DECLARE @bi int = SCOPE_IDENTITY();
UPDATE dbo.F0101TBLSTOKLAR SET ANABIRIM = @bi, BIRIMEX = @bi WHERE IND = @s;
IF @k1 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 1 AND KOD = @k1) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k1, 1);
IF @k2 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 2 AND KOD = @k2) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k2, 2);
IF @k3 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 3 AND KOD = @k3) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k3, 3);
IF @k4 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 4 AND KOD = @k4) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k4, 4);
IF @k5 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 5 AND KOD = @k5) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k5, 5);
IF @k6 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 6 AND KOD = @k6) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k6, 6);
IF @k7 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 7 AND KOD = @k7) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k7, 7);
IF @k9 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 9 AND KOD = @k9) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k9, 9);
IF @k10 <> N'' AND NOT EXISTS (SELECT 1 FROM dbo.F0101TBLSTOKKODTAN WHERE CATEGORY = 10 AND KOD = @k10) INSERT INTO dbo.F0101TBLSTOKKODTAN (KOD, CATEGORY) VALUES (@k10, 10);
COMMIT;
SELECT @s AS sonuc, N'' AS neden, CAST(@bi AS nvarchar(20)) AS ad;
"@
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    $sonuc = 0; $neden = ""; $adOut = ""
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = $sql
        [void]$cmd.Parameters.AddWithValue("@ad", $ad)
        [void]$cmd.Parameters.AddWithValue("@kod", $kod)
        [void]$cmd.Parameters.AddWithValue("@barkod", $barkod)
        [void]$cmd.Parameters.AddWithValue("@birim", $birim)
        [void]$cmd.Parameters.AddWithValue("@fiyatAdi", $fiyatAdi)
        [void]$cmd.Parameters.AddWithValue("@uretici", $uretici)
        [void]$cmd.Parameters.AddWithValue("@f1", $f1)
        [void]$cmd.Parameters.AddWithValue("@f2", $f2)
        [void]$cmd.Parameters.AddWithValue("@f3", $f3)
        [void]$cmd.Parameters.AddWithValue("@alis", $alis)
        [void]$cmd.Parameters.AddWithValue("@maliyet", [decimal]$maliyet)
        [void]$cmd.Parameters.AddWithValue("@alisKdv", $alisKdv)
        [void]$cmd.Parameters.AddWithValue("@kdvGrubu", $kdvGrubu)
        [void]$cmd.Parameters.AddWithValue("@kdvDahil", $kdvDahil)
        [void]$cmd.Parameters.AddWithValue("@std", $std)
        foreach ($n in @(1, 2, 3, 4, 5, 6, 7, 9, 10)) { [void]$cmd.Parameters.AddWithValue("@k$n", [string]$ozelKod["$n"]) }
        $r = $cmd.ExecuteReader()
        if ($r.Read()) { $sonuc = [int]$r["sonuc"]; $neden = [string]$r["neden"]; $adOut = [string]$r["ad"] }
        $r.Close()
    } finally {
        $conn.Close()
    }
    if ($sonuc -le 0) {
        $msg = "Urun eklenemedi."
        if ($neden -eq "kod") { $msg = "Bu stok kodu zaten kayitli: $adOut" }
        elseif ($neden -eq "barkod") { $msg = "Bu barkod zaten kayitli: $adOut" }
        elseif ($neden -eq "kdv") { $msg = "KDV grubu bulunamadi." }
        SendJson $ctx 409 @{ ok = $false; error = [string]$msg }
        return
    }
    $script:cache = $null
    $ip = $u.eposta + " " + (Get-IstemciIp $ctx)
    $line = "{0:yyyy-MM-dd HH:mm:ss};EKLE;{1};{2};{3};{4};{5}" -f (Get-Date), $sonuc, $kod, $ad.Replace(";", " "), $f1, $ip
    Add-Content -Path $changeLog -Value $line -Encoding UTF8
    Log "Urun eklendi: $kod $ad ($ip)"
    $clMesaj = ""
    if ($clIstek) {
        $res = Invoke-CLAdd $clIstek.plu $clIstek.item $f1 $clIstek.ad $clIstek.tip $clIstek.icerik $clIstek.skt
        Log "CL ekleme: PLU $($clIstek.plu), urun kodu $($clIstek.item) -> $res"
        $script:clList = $null
        if ($res -like "OK eklendi*") {
            $lines = Invoke-CLSend 0 $clIstek.plu
            foreach ($l in $lines) { Log "Terazi gonderim: $l" }
            $clMesaj = "CL'ye PLU $($clIstek.plu) olarak eklendi. " + (Format-Send $lines "PLU $($clIstek.plu)")
        } elseif ($res -like "ERR plu-dolu*") {
            $clMesaj = "Kasaya eklendi ama terazide PLU $($clIstek.plu) bu arada dolmus. CL'ye elle ekleyin. Ilk bos PLU: " + ($res -split " ")[2]
        } else {
            $clMesaj = "Kasaya eklendi ama CL'ye eklenemedi ($res). CL Works'te elle ekleyin."
        }
    }
    SendJson $ctx 200 @{ ok = $true; stok = [int]$sonuc; birimind = [int]$adOut; clMesaj = [string]$clMesaj }
}

$types = @{
    ".html" = "text/html; charset=utf-8"; ".js" = "application/javascript; charset=utf-8"
    ".css" = "text/css; charset=utf-8"; ".json" = "application/json; charset=utf-8"
    ".webmanifest" = "application/manifest+json"; ".png" = "image/png"; ".svg" = "image/svg+xml"
    ".ico" = "image/x-icon"; ".gz" = "application/gzip"; ".wasm" = "application/wasm"; ".txt" = "text/plain; charset=utf-8"
}

function Send($ctx, [int]$status, [string]$type, [byte[]]$body, [bool]$noCache) {
    $res = $ctx.Response
    $res.StatusCode = $status
    $res.ContentType = $type
    if ($noCache) { $res.Headers["Cache-Control"] = "no-store" }
    $res.ContentLength64 = $body.Length
    $res.OutputStream.Write($body, 0, $body.Length)
    $res.OutputStream.Close()
}

function SendJson($ctx, [int]$status, $obj) {
    Send $ctx $status "application/json; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes($ser.Serialize($obj))) $true
}

function ConvertTo-B64Url([byte[]]$b) {
    return [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Get-Vapid {
    if ($script:vapid) { return $script:vapid }
    $ozel = ""
    $acik = ""
    if (Test-Path $vapidFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($vapidFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                $o = $ser.DeserializeObject($raw)
                $ozel = [string](Get-F $o "ozel")
                $acik = [string](Get-F $o "acik")
            }
        } catch { Log "vapid.json okunamadi: $($_.Exception.Message)" }
    }
    if (-not $ozel -or -not $acik) {
        $prm = New-Object System.Security.Cryptography.CngKeyCreationParameters
        $prm.ExportPolicy = [System.Security.Cryptography.CngExportPolicies]::AllowPlaintextExport
        $yeni = [System.Security.Cryptography.CngKey]::Create([System.Security.Cryptography.CngAlgorithm]::ECDsaP256, $null, $prm)
        $privBlob = $yeni.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPrivateBlob)
        $pubBlob = $yeni.Export([System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
        $yeni.Dispose()
        $nokta = New-Object byte[] 65
        $nokta[0] = 4
        [Array]::Copy($pubBlob, 8, $nokta, 1, 64)
        $ozel = [Convert]::ToBase64String($privBlob)
        $acik = ConvertTo-B64Url $nokta
        Write-AtomicText $vapidFile ($ser.Serialize(@{ ozel = $ozel; acik = $acik }))
        Log "VAPID anahtari olusturuldu"
    }
    $key = [System.Security.Cryptography.CngKey]::Import([Convert]::FromBase64String($ozel), [System.Security.Cryptography.CngKeyBlobFormat]::EccPrivateBlob)
    $ec = New-Object System.Security.Cryptography.ECDsaCng($key)
    $script:vapid = @{ acik = $acik; ec = $ec }
    return $script:vapid
}

function New-VapidJwt([string]$aud) {
    $v = Get-Vapid
    $exp = [int64][DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 43200
    $enc = New-Object System.Text.UTF8Encoding($false)
    $h = ConvertTo-B64Url ($enc.GetBytes('{"typ":"JWT","alg":"ES256"}'))
    $c = ConvertTo-B64Url ($enc.GetBytes('{"aud":"' + $aud + '","exp":' + $exp + ',"sub":"https://app.tezgahpanel.com"}'))
    $imza = $v.ec.SignData($enc.GetBytes($h + "." + $c), [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    return ($h + "." + $c + "." + (ConvertTo-B64Url $imza))
}

function Send-Push([string]$endpoint) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $uri = New-Object System.Uri($endpoint)
    $aud = $uri.Scheme + "://" + $uri.Authority
    $v = Get-Vapid
    $jwt = New-VapidJwt $aud
    $req = [System.Net.HttpWebRequest]::Create($endpoint)
    $req.Method = "POST"
    $req.Timeout = 20000
    $req.ReadWriteTimeout = 20000
    $req.UserAgent = "FiyatGor"
    $req.ContentLength = 0
    $req.Headers["Authorization"] = "vapid t=" + $jwt + ", k=" + $v.acik
    $req.Headers["TTL"] = "86400"
    $req.Headers["Urgency"] = "normal"
    $res = $null
    try { $res = $req.GetResponse() }
    catch {
        $ex = $_.Exception
        while ($ex -and -not ($ex -is [System.Net.WebException])) { $ex = $ex.InnerException }
        if ($ex -and $ex.Response) { $res = $ex.Response }
        else { return @{ status = 0; ok = $false } }
    }
    $kod = 0
    try { $kod = [int]$res.StatusCode } finally { $res.Close() }
    return @{ status = $kod; ok = ($kod -ge 200 -and $kod -lt 300) }
}

function Get-Aboneler {
    if ($null -ne $script:aboneler) { return ,$script:aboneler }
    $liste = New-Object System.Collections.ArrayList
    if (Test-Path $aboneFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($aboneFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                foreach ($o in @($ser.DeserializeObject($raw))) {
                    $ep = [string](Get-F $o "endpoint")
                    if (-not $ep) { continue }
                    [void]$liste.Add(@{
                        endpoint = $ep
                        eposta = ([string](Get-F $o "eposta")).Trim().ToLowerInvariant()
                        tarih = [string](Get-F $o "tarih")
                        cihaz = [string](Get-F $o "cihaz")
                        p256dh = [string](Get-F $o "p256dh")
                        auth = [string](Get-F $o "auth")
                    })
                }
            }
        } catch { Log "Bildirim abonelikleri okunamadi: $($_.Exception.Message)" }
    }
    $script:aboneler = $liste
    return ,$liste
}

function Save-Aboneler {
    $ab = Get-Aboneler
    Write-AtomicText $aboneFile ($ser.Serialize(@($ab.ToArray())))
}

function Remove-Abone([string]$endpoint) {
    $ab = Get-Aboneler
    for ($i = $ab.Count - 1; $i -ge 0; $i--) {
        if ($ab[$i].endpoint -eq $endpoint) { $ab.RemoveAt($i) }
    }
    Save-Aboneler
}

function Send-PushListe($hedefler) {
    $ok = 0
    $hata = 0
    $gidenler = New-Object System.Collections.ArrayList
    foreach ($a in @($hedefler)) {
        $s = $null
        try { $s = Send-Push $a.endpoint } catch { $s = @{ status = 0; ok = $false }; Log "Bildirim istegi hatasi: $($_.Exception.Message)" }
        if ($s.ok) { $ok++ }
        else {
            $hata++
            if ($s.status -eq 404 -or $s.status -eq 410) { [void]$gidenler.Add($a.endpoint) }
            else { Log "Bildirim gonderilemedi (HTTP $($s.status))" }
        }
    }
    foreach ($ep in $gidenler) { Remove-Abone $ep }
    return @{ gonderilen = $ok; hata = $hata }
}

function Invoke-Bildirim($ctx, [string]$path) {
    $method = $ctx.Request.HttpMethod

    if ($path -eq "/api/bildirim/anahtar") {
        $u = Yetki-Gerek $ctx ""
        if (-not $u) { return }
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $v = Get-Vapid
        SendJson $ctx 200 @{ ok = $true; acik = [string]$v.acik }
        return
    }

    if ($path -eq "/api/bildirim/durum") {
        $u = Yetki-Gerek $ctx ""
        if (-not $u) { return }
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $n = 0
        foreach ($a in (Get-Aboneler)) { if ($a.eposta -eq $u.eposta) { $n++ } }
        SendJson $ctx 200 @{ ok = $true; abone = [int]$n }
        return
    }

    if ($path -eq "/api/bildirim/abone") {
        $u = Yetki-Gerek $ctx "yonetici"
        if (-not $u) { return }
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 20000
        $ep = ([string](Get-F $b "endpoint")).Trim()
        if (-not $ep -or $ep.Length -gt 1000 -or -not $ep.StartsWith("https://")) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz abonelik adresi." }; return }
        $uri = $null
        try { $uri = New-Object System.Uri($ep) } catch { }
        if (-not $uri -or $uri.Scheme -ne "https" -or $uri.HostNameType -ne [System.UriHostNameType]::Dns -or -not $uri.Host.Contains(".")) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz abonelik adresi." }; return }
        $p256 = ""
        $auth = ""
        $keys = Get-F $b "keys"
        if ($keys -and $keys.ContainsKey("p256dh")) { $p256 = [string]$keys["p256dh"] }
        if ($keys -and $keys.ContainsKey("auth")) { $auth = [string]$keys["auth"] }
        if ($p256.Length -gt 200) { $p256 = "" }
        if ($auth.Length -gt 100) { $auth = "" }
        $cihaz = [string]$ctx.Request.UserAgent
        if ($cihaz.Length -gt 80) { $cihaz = $cihaz.Substring(0, 80) }
        $ab = Get-Aboneler
        for ($i = $ab.Count - 1; $i -ge 0; $i--) {
            if ($ab[$i].endpoint -eq $ep) { $ab.RemoveAt($i) }
        }
        [void]$ab.Add(@{ endpoint = $ep; eposta = $u.eposta; tarih = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"); cihaz = $cihaz; p256dh = $p256; auth = $auth })
        Save-Aboneler
        Log "Bildirim aboneligi: $($u.eposta)"
        SendJson $ctx 200 @{ ok = $true }
        return
    }

    if ($path -eq "/api/bildirim/iptal") {
        $u = Yetki-Gerek $ctx ""
        if (-not $u) { return }
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 20000
        $ep = ([string](Get-F $b "endpoint")).Trim()
        $ab = Get-Aboneler
        $degisti = $false
        for ($i = $ab.Count - 1; $i -ge 0; $i--) {
            if ($ab[$i].endpoint -eq $ep -and $ab[$i].eposta -eq $u.eposta) { $ab.RemoveAt($i); $degisti = $true }
        }
        if ($degisti) { Save-Aboneler }
        SendJson $ctx 200 @{ ok = $true }
        return
    }

    if ($path -eq "/api/bildirim/dene") {
        $u = Yetki-Gerek $ctx "yonetici"
        if (-not $u) { return }
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $hedef = New-Object System.Collections.ArrayList
        foreach ($a in (Get-Aboneler)) { if ($a.eposta -eq $u.eposta) { [void]$hedef.Add($a) } }
        if ($hedef.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Bu hesap icin acik bildirim yok." }; return }
        $s = Send-PushListe $hedef
        SendJson $ctx 200 @{ ok = $true; gonderilen = [int]$s.gonderilen; hata = [int]$s.hata }
        return
    }

    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi" }
}

function Get-BildirilenAnahtarlar {
    if ($null -ne $script:bildirilen) { return $script:bildirilen }
    $h = @{}
    if (Test-Path $bildirimDurumFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($bildirimDurumFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                $o = $ser.DeserializeObject($raw)
                foreach ($k in @(Get-F $o "anahtarlar")) { if ($k) { $h[[string]$k] = $true } }
            }
        } catch { Log "bildirim-durum.json okunamadi: $($_.Exception.Message)" }
    }
    $script:bildirilen = $h
    return $h
}

function Save-BildirilenAnahtarlar($set) {
    $liste = New-Object System.Collections.ArrayList
    foreach ($k in $set.Keys) { [void]$liste.Add([string]$k) }
    Write-AtomicText $bildirimDurumFile ($ser.Serialize(@{ anahtarlar = @($liste.ToArray()) }))
    $script:bildirilen = $set
}

function Aktif-Ayristir($b, [string]$alan) {
    $ham = New-Object System.Collections.ArrayList
    $toplu = Get-F $b "toplu"
    if ($toplu) { foreach ($o in @($toplu)) { [void]$ham.Add($o) } } else { [void]$ham.Add($b) }
    if ($ham.Count -lt 1 -or $ham.Count -gt 200) { return $null }
    $out = New-Object System.Collections.ArrayList
    $gor = @{}
    foreach ($o in $ham) {
        if (-not ($o -is [System.Collections.IDictionary])) { return $null }
        $k = ([string](Get-F $o $alan)).Trim()
        $a = Get-F $o "aktif"
        if ($a -isnot [bool]) { return $null }
        if ($gor.ContainsKey($k)) { continue }
        $gor[$k] = $true
        [void]$out.Add(@{ k = $k; aktif = [bool]$a })
    }
    return ,$out
}

function Katalog-Aktif-Isle($katalog, [string]$alan, $tamam) {
    if (-not $katalog -or $tamam.Count -eq 0) { return }
    $yeni = @{}
    foreach ($x in $tamam) { $yeni[[string]$x.k] = [bool]$x.aktif }
    foreach ($ur in $katalog) {
        $k = [string]$ur[$alan]
        if ($yeni.ContainsKey($k)) { $ur["aktif"] = $yeni[$k] }
    }
}

function Katalog-Aktif-Indeks($katalog, [string]$alan) {
    $ix = @{}
    if ($katalog) { foreach ($ur in $katalog) { $ix[[string]$ur[$alan]] = [bool]$ur["aktif"] } }
    return $ix
}

function Aktif-Satir($liste) {
    $parca = New-Object System.Collections.ArrayList
    foreach ($x in $liste) { [void]$parca.Add(([string]$x.k + ":" + $(if ($x.aktif) { "acik" } else { "kapali" }))) }
    return ($parca.ToArray() -join " ")
}

function Send-YsAktif($ayar, $liste) {
    $tamam = New-Object System.Collections.ArrayList
    $jobler = New-Object System.Collections.ArrayList
    $hata = ""
    for ($i = 0; $i -lt $liste.Count; $i += 100) {
        $son = [math]::Min($i + 100, $liste.Count) - 1
        $parca = New-Object System.Collections.ArrayList
        for ($j = $i; $j -le $son; $j++) { [void]$parca.Add(@{ sku = [string]$liste[$j].k; active = [bool]$liste[$j].aktif }) }
        $r = Invoke-YsApi $ayar "PUT" (Get-YsKatalogYol $ayar) @{ products = @($parca.ToArray()) }
        if ($r.status -lt 200 -or $r.status -ge 300) { $hata = Ys-Hata $r; break }
        $jid = Ys-Alan $r.veri "job_id"
        if ($jid) { [void]$jobler.Add([string]$jid) }
        for ($j = $i; $j -le $son; $j++) { [void]$tamam.Add($liste[$j]) }
    }
    Katalog-Aktif-Isle $script:ysKatalog "sku" $tamam
    return @{ ok = ($hata -eq ""); gonderilen = [int]$tamam.Count; tamam = $tamam; jobler = @($jobler.ToArray()); hata = $hata }
}

function Send-TgoAktif($ayar, $liste) {
    $tamam = New-Object System.Collections.ArrayList
    $jobler = New-Object System.Collections.ArrayList
    $hata = ""
    foreach ($acik in @($false, $true)) {
        if ($hata) { break }
        $sec = New-Object System.Collections.ArrayList
        foreach ($x in $liste) { if ([bool]$x.aktif -eq $acik) { [void]$sec.Add($x) } }
        $yol = "/integrator/product/grocery/suppliers/" + $ayar.supplierId + "/products/" + $(if ($acik) { "sale-on" } else { "sale-off" })
        for ($i = 0; $i -lt $sec.Count; $i += 100) {
            $son = [math]::Min($i + 100, $sec.Count) - 1
            $parca = New-Object System.Collections.ArrayList
            for ($j = $i; $j -le $son; $j++) {
                if ($acik) { [void]$parca.Add(@{ barcode = [string]$sec[$j].k }) }
                else { [void]$parca.Add(@{ barcode = [string]$sec[$j].k; saleOffReason = "SELLER_CLOSED" }) }
            }
            $r = Invoke-TgoApi $ayar "PUT" $yol @{ items = @($parca.ToArray()) }
            if ($r.status -lt 200 -or $r.status -ge 300) { $hata = Ys-Hata $r; break }
            $jid = Ys-Alan $r.veri "batchRequestId"
            if ($jid) { [void]$jobler.Add([string]$jid) }
            for ($j = $i; $j -le $son; $j++) { [void]$tamam.Add($sec[$j]) }
        }
    }
    Katalog-Aktif-Isle $script:tgoKatalog "barkod" $tamam
    return @{ ok = ($hata -eq ""); gonderilen = [int]$tamam.Count; tamam = $tamam; jobler = @($jobler.ToArray()); hata = $hata }
}

function Invoke-YsAktif($ctx) {
    if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
    $u = Yetki-Gerek $ctx "fiyat"
    if (-not $u) { return }
    $ayar = Get-YsAyar
    if (-not $ayar) { SendJson $ctx 503 @{ ok = $false; error = "Yemeksepeti ayarlanmamis." }; return }
    $b = Read-JsonBody $ctx 100000
    $liste = Aktif-Ayristir $b "sku"
    if ($null -eq $liste -or $liste.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
    foreach ($x in $liste) { if (-not (Test-YsSku $x.k)) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz urun kodu." }; return } }
    $r = Send-YsAktif $ayar $liste
    $kim = $u.eposta + " " + (Get-IstemciIp $ctx)
    if ($r.tamam.Count -gt 0) {
        Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};YEMEKSEPETI-AKTIF;{1};{2}" -f (Get-Date), (Aktif-Satir $r.tamam), $kim) -Encoding UTF8
        Log "Yemeksepeti satis durumu: $(Aktif-Satir $r.tamam) ($kim)"
    }
    if (-not $r.ok) {
        Log "Yemeksepeti satis durumu hatasi: $($r.hata)"
        SendJson $ctx 502 @{ ok = $false; error = ("Yemeksepeti guncellenemedi: " + $r.hata); gonderilen = [int]$r.gonderilen }
        return
    }
    $jid = ""
    if ($r.jobler.Count -gt 0) { $jid = [string]$r.jobler[0] }
    SendJson $ctx 200 @{ ok = $true; gonderilen = [int]$r.gonderilen; jobId = $jid }
}

function Invoke-TgoAktif($ctx) {
    if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
    $u = Yetki-Gerek $ctx "fiyat"
    if (-not $u) { return }
    $ayar = Get-TgoAyar
    if (-not $ayar) { SendJson $ctx 503 @{ ok = $false; error = "Trendyol Go ayarlanmamis." }; return }
    $b = Read-JsonBody $ctx 100000
    $liste = Aktif-Ayristir $b "barkod"
    if ($null -eq $liste -or $liste.Count -eq 0) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
    foreach ($x in $liste) { if (-not (Test-TgoBarkod $x.k)) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz barkod." }; return } }
    $r = Send-TgoAktif $ayar $liste
    $kim = $u.eposta + " " + (Get-IstemciIp $ctx)
    if ($r.tamam.Count -gt 0) {
        Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};TRENDYOL-AKTIF;{1};{2}" -f (Get-Date), (Aktif-Satir $r.tamam), $kim) -Encoding UTF8
        Log "Trendyol Go satis durumu: $(Aktif-Satir $r.tamam) ($kim)"
    }
    if (-not $r.ok) {
        Log "Trendyol Go satis durumu hatasi: $($r.hata)"
        SendJson $ctx 502 @{ ok = $false; error = ("Trendyol Go guncellenemedi: " + $r.hata); gonderilen = [int]$r.gonderilen }
        return
    }
    $jid = ""
    if ($r.jobler.Count -gt 0) { $jid = [string]$r.jobler[0] }
    SendJson $ctx 200 @{ ok = $true; gonderilen = [int]$r.gonderilen; jobId = $jid }
}

function Get-StokBirimleri([int]$stok) {
    $set = @{}
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT IND FROM dbo.F0101TBLBIRIMLEREX WHERE STOKNO = @s"
        [void]$cmd.Parameters.AddWithValue("@s", $stok)
        $r = $cmd.ExecuteReader()
        while ($r.Read()) { $set[[int]$r["IND"]] = $true }
        $r.Close()
    } finally { $conn.Close() }
    return $set
}

function Platform-Satirlari($harita, [string]$platform, $set, $ix) {
    $out = New-Object System.Collections.ArrayList
    foreach ($k in @($harita.Keys)) {
        $m = $harita[$k]
        $bi = [int]$m["birimind"]
        if (-not $set.ContainsKey($bi)) { continue }
        $ak = $null
        if ($ix.ContainsKey([string]$k)) { $ak = [bool]$ix[[string]$k] }
        [void]$out.Add(@{ platform = $platform; anahtar = [string]$k; ad = [string]$m["ad"]; carpan = [double]$m["carpan"]; birimind = $bi; aktif = $ak })
    }
    return ,$out
}

function Invoke-Platform($ctx, [string]$path) {
    if ($path -ne "/api/platform/urun") { SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }; return }
    if ($ctx.Request.HttpMethod -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
    $u = Yetki-Gerek $ctx ""
    if (-not $u) { return }
    $stok = 0
    if (-not [int]::TryParse([string]$ctx.Request.QueryString["stok"], [ref]$stok) -or $stok -le 0) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz urun." }; return }
    $satirlar = New-Object System.Collections.ArrayList
    $ysA = Get-YsAyar
    $tgoA = Get-TgoAyar
    if (($ysA -and $script:ysMap.Count -gt 0) -or ($tgoA -and $script:tgoMap.Count -gt 0)) {
        $set = Get-StokBirimleri $stok
        if ($ysA -and $script:ysMap.Count -gt 0) {
            foreach ($s in (Platform-Satirlari $script:ysMap "ys" $set (Katalog-Aktif-Indeks $script:ysKatalog "sku"))) { [void]$satirlar.Add($s) }
        }
        if ($tgoA -and $script:tgoMap.Count -gt 0) {
            foreach ($s in (Platform-Satirlari $script:tgoMap "tgo" $set (Katalog-Aktif-Indeks $script:tgoKatalog "barkod"))) { [void]$satirlar.Add($s) }
        }
    }
    SendJson $ctx 200 @{ ok = $true; satirlar = @($satirlar.ToArray()) }
}

$yedekDir = Join-Path $root "yedek"
$yedekDurumFile = Join-Path $yedekDir "durum.json"
$script:yedekCalisiyor = $false
$script:yedekDurum = $null
$script:yedekSonKontrol = [DateTime]::MinValue

function Get-YedekDurum {
    if ($script:yedekDurum) { return $script:yedekDurum }
    $d = @{}
    foreach ($ad in @("unsaldb", "cl")) { $d[$ad] = @{ tarih = ""; boyut = [double]0; hata = ""; deneme = "" } }
    try {
        if (Test-Path -LiteralPath $yedekDurumFile) {
            $raw = [System.IO.File]::ReadAllText($yedekDurumFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                $o = $ser.DeserializeObject($raw)
                foreach ($ad in @("unsaldb", "cl")) {
                    $x = Get-F $o $ad
                    if ($x -is [System.Collections.IDictionary]) {
                        $d[$ad] = @{ tarih = [string](Get-F $x "tarih"); boyut = [double](Ys-Sayi (Get-F $x "boyut")); hata = [string](Get-F $x "hata"); deneme = [string](Get-F $x "deneme") }
                    }
                }
            }
        }
    } catch { Log "Yedek durumu okunamadi: $($_.Exception.Message)" }
    $script:yedekDurum = $d
    return $d
}

function Save-YedekDurum {
    $d = Get-YedekDurum
    $o = @{}
    foreach ($ad in @("unsaldb", "cl")) {
        $x = $d[$ad]
        $o[$ad] = @{ tarih = [string]$x["tarih"]; boyut = [double]$x["boyut"]; hata = [string]$x["hata"]; deneme = [string]$x["deneme"] }
    }
    Write-AtomicText $yedekDurumFile ($ser.Serialize($o))
}

function Yedek-Nesne {
    $d = Get-YedekDurum
    $o = @{ ok = $true; calisiyor = [bool]$script:yedekCalisiyor }
    foreach ($ad in @("unsaldb", "cl")) {
        $x = $d[$ad]
        $o[$ad] = @{ tarih = [string]$x["tarih"]; boyut = [double]$x["boyut"]; hata = [string]$x["hata"] }
    }
    return $o
}

function Yedek-Sil([string]$yol) {
    try { if (Test-Path -LiteralPath $yol) { Remove-Item -LiteralPath $yol -Force } } catch { }
}

function Yedek-Sql-Calistir([string]$yol) {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandTimeout = 600
        $cmd.CommandText = "BACKUP DATABASE [UNSALDB] TO DISK = @yol WITH COPY_ONLY, INIT, FORMAT, CHECKSUM"
        [void]$cmd.Parameters.AddWithValue("@yol", $yol)
        [void]$cmd.ExecuteNonQuery()
    } finally { $conn.Close() }
}

function Yedek-Sql-Varsayilan-Klasor {
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS nvarchar(4000))"
        $v = $cmd.ExecuteScalar()
        if ($null -eq $v -or $v -is [System.DBNull]) { return "" }
        return [string]$v
    } finally { $conn.Close() }
}

function Yedek-Sql-Bak {
    $yerel = Join-Path $yedekDir "UNSALDB.bak"
    Yedek-Sil $yerel
    $ilk = ""
    try {
        Yedek-Sql-Calistir $yerel
        return $yerel
    } catch { $ilk = $_.Exception.Message }
    $dizin = ""
    try { $dizin = Yedek-Sql-Varsayilan-Klasor } catch { }
    if (-not $dizin) { throw ("SQL yedegi alinamadi: " + $ilk) }
    $alt = Join-Path $dizin "FiyatGor-UNSALDB.bak"
    try {
        Yedek-Sql-Calistir $alt
        [System.IO.File]::Copy($alt, $yerel, $true)
    } catch {
        throw ("SQL yedegi alinamadi: " + $ilk + " / " + $_.Exception.Message)
    } finally {
        Yedek-Sil $alt
    }
    return $yerel
}

function Yedek-CL-Kopya {
    $mdb = Get-CLMdb
    if (-not $mdb) { throw "CL dosyasi bulunamadi (cl.txt)" }
    $gecici = Join-Path $yedekDir "CL.gecici"
    Yedek-Sil $gecici
    try {
        [System.IO.File]::Copy($mdb, $gecici, $true)
    } catch {
        Start-Sleep -Seconds 5
        [System.IO.File]::Copy($mdb, $gecici, $true)
    }
    return $gecici
}

function Yedek-Zip([string]$kaynak, [string]$zip, [string]$girisAdi) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Yedek-Sil $zip
    $z = [System.IO.Compression.ZipFile]::Open($zip, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $kaynak, $girisAdi, [System.IO.Compression.CompressionLevel]::Optimal)
    } finally { $z.Dispose() }
}

function Yedek-Dogrula([string]$zip) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try {
        if ($z.Entries.Count -ne 1) { throw "yedek dosyasinda tek kayit olmali" }
        if ($z.Entries[0].Length -le 0) { throw "yedek dosyasi bos" }
    } finally { $z.Dispose() }
    return [double](Get-Item -LiteralPath $zip).Length
}

function Yedek-Degistir([string]$yeni, [string]$hedef) {
    if (Test-Path -LiteralPath $hedef) {
        $eski = $hedef + ".eski"
        if (Test-Path -LiteralPath $eski) { Remove-Item -LiteralPath $eski -Force }
        [System.IO.File]::Replace($yeni, $hedef, $eski)
        Remove-Item -LiteralPath $eski -Force -ErrorAction SilentlyContinue
    }
    else { [System.IO.File]::Move($yeni, $hedef) }
}

function Yedek-Bir([string]$ad) {
    $ham = Join-Path $yedekDir "UNSALDB.bak"
    $gecici = Join-Path $yedekDir "CL.gecici"
    $hedefAd = "CL.zip"
    if ($ad -eq "unsaldb") { $hedefAd = "UNSALDB.zip" }
    $hedef = Join-Path $yedekDir $hedefAd
    $yeni = Join-Path $yedekDir ($hedefAd.Replace(".zip", ".yeni.zip"))
    try {
        Yedek-Sil $yeni
        if ($ad -eq "unsaldb") {
            $kaynak = Yedek-Sql-Bak
            $giris = "UNSALDB.bak"
        } else {
            $kaynak = Yedek-CL-Kopya
            $giris = [System.IO.Path]::GetFileName((Get-CLMdb))
        }
        Yedek-Zip $kaynak $yeni $giris
        $boyut = Yedek-Dogrula $yeni
        Yedek-Degistir $yeni $hedef
        return $boyut
    } finally {
        Yedek-Sil $yeni
        if ($ad -eq "unsaldb") { Yedek-Sil $ham } else { Yedek-Sil $gecici }
    }
}

function Yedek-Calistir([string]$hangisi) {
    if ($script:yedekCalisiyor) { return $false }
    $script:yedekCalisiyor = $true
    try {
        if (-not (Test-Path -LiteralPath $yedekDir)) { [void](New-Item -ItemType Directory -Path $yedekDir) }
        $d = Get-YedekDurum
        foreach ($ad in @("unsaldb", "cl")) {
            if ($hangisi -ne "hepsi" -and $hangisi -ne $ad) { continue }
            $x = $d[$ad]
            $x["deneme"] = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            try {
                $boyut = Yedek-Bir $ad
                $x["tarih"] = (Get-Date).ToString("yyyy-MM-dd HH:mm")
                $x["boyut"] = [double]$boyut
                $x["hata"] = ""
                Log ("Yedek alindi: " + $ad + " " + [math]::Round($boyut / 1MB, 1) + " MB")
            } catch {
                $m = [string]$_.Exception.Message
                if ($m.Length -gt 300) { $m = $m.Substring(0, 300) }
                $x["hata"] = $m
                Log ("Yedek alinamadi: " + $ad + " " + $m)
            }
            try { Save-YedekDurum } catch { Log "Yedek durumu yazilamadi: $($_.Exception.Message)" }
        }
    } finally { $script:yedekCalisiyor = $false }
    return $true
}

function Invoke-YedekZamani {
    if ($script:yedekCalisiyor) { return }
    $simdi = Get-Date
    if (($simdi - $script:yedekSonKontrol).TotalSeconds -lt 60) { return }
    $script:yedekSonKontrol = $simdi
    $pencere = (($simdi.Hour -ge 3 -and $simdi.Hour -lt 9) -or $simdi.Hour -ge 20)
    $d = Get-YedekDurum
    $bugun = $simdi.ToString("yyyy-MM-dd")
    $gerek = New-Object System.Collections.ArrayList
    foreach ($ad in @("unsaldb", "cl")) {
        $x = $d[$ad]
        if (([string]$x["tarih"]).StartsWith($bugun)) { continue }
        $son = [DateTime]::MinValue
        $eski = $true
        if ([DateTime]::TryParseExact(([string]$x["tarih"]).Trim(), [string[]]@("yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"), [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$son)) {
            $eski = (($simdi - $son).TotalHours -ge 36)
        }
        if (-not $pencere -and -not $eski) { continue }
        if ($simdi.Hour -lt 3 -and -not $eski) { continue }
        $t = [DateTime]::MinValue
        if ([DateTime]::TryParseExact([string]$x["deneme"], "yyyy-MM-dd HH:mm:ss", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$t)) {
            if (($simdi - $t).TotalMinutes -lt 60) { continue }
        }
        [void]$gerek.Add($ad)
    }
    foreach ($ad in $gerek) { [void](Yedek-Calistir $ad) }
}

function Invoke-Yedek($ctx, [string]$path) {
    $u = Yetki-Gerek $ctx "yonetici"
    if (-not $u) { return }
    if ($path -eq "/api/yedek/durum") {
        if ($ctx.Request.HttpMethod -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        SendJson $ctx 200 (Yedek-Nesne)
        return
    }
    if ($path -eq "/api/yedek/al") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        if ($script:yedekCalisiyor) { SendJson $ctx 409 @{ ok = $false; error = "Yedek zaten aliniyor." }; return }
        Log "Elle yedek basladi ($($u.eposta))"
        [void](Yedek-Calistir "hepsi")
        SendJson $ctx 200 (Yedek-Nesne)
        return
    }
    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }
}

$uyumBilerekFile = Join-Path $root "uyumsuz-bilerek.json"
$uyumBildirilenFile = Join-Path $root "uyumsuz-bildirilen.json"
$script:uyumSon = [DateTime]::MinValue
$script:uyumBildirilen = $null

function Get-UyumBilerek {
    $h = @{}
    if (Test-Path $uyumBilerekFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($uyumBilerekFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                $o = $ser.DeserializeObject($raw)
                if ($o -is [System.Collections.IDictionary]) {
                    foreach ($k in @($o.Keys)) { $h[[string]$k] = [string]$o[$k] }
                }
            }
        } catch { Log "uyumsuz-bilerek.json okunamadi: $($_.Exception.Message)" }
    }
    return $h
}

function Save-UyumBilerek($h) {
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $sinir = (Get-Date).AddDays(-60)
    $out = @{}
    foreach ($k in @($h.Keys)) {
        $dt = [DateTime]::MinValue
        if ([DateTime]::TryParse([string]$h[$k], $inv, [System.Globalization.DateTimeStyles]::None, [ref]$dt)) {
            if ($dt -lt $sinir) { continue }
        }
        $out[[string]$k] = [string]$h[$k]
    }
    Write-AtomicText $uyumBilerekFile ($ser.Serialize($out))
}

function Get-UyumBildirilen {
    if ($null -ne $script:uyumBildirilen) { return $script:uyumBildirilen }
    $h = @{}
    if (Test-Path $uyumBildirilenFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($uyumBildirilenFile, [System.Text.Encoding]::UTF8)
            if ($raw.Trim()) {
                $o = $ser.DeserializeObject($raw)
                foreach ($k in @(Get-F $o "anahtarlar")) { if ($k) { $h[[string]$k] = $true } }
            }
        } catch { Log "uyumsuz-bildirilen.json okunamadi: $($_.Exception.Message)" }
    }
    $script:uyumBildirilen = $h
    return $h
}

function Save-UyumBildirilen($set) {
    $liste = New-Object System.Collections.ArrayList
    foreach ($k in $set.Keys) { [void]$liste.Add([string]$k) }
    Write-AtomicText $uyumBildirilenFile ($ser.Serialize(@{ anahtarlar = @($liste.ToArray()) }))
    $script:uyumBildirilen = $set
}

function Uyum-Dec($v) {
    if ($null -eq $v -or $v -is [DBNull]) { return [decimal]0 }
    return [decimal]$v
}

function Uyum-Carpan([decimal]$agirlik, [decimal]$carpan) {
    if ($agirlik -gt 0) { return $agirlik }
    if ($carpan -gt 0) { return $carpan }
    return [decimal]1
}

function Get-Uyumsuz {
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $bilerek = Get-UyumBilerek
    $satirlar = New-Object System.Collections.ArrayList
    $clHata = ""
    $clVar = $false
    $clKod = @{}
    if (Get-CLMdb) {
        try {
            $j = $ser.DeserializeObject([System.Text.Encoding]::UTF8.GetString((Get-CLList)))
            foreach ($x in @($j["urunler"])) {
                $pluNo = [int]$x["plu"]
                if ($pluNo -ge 1000) { continue }
                $itemKod = [int]$x["kod"]
                if (-not $clKod.ContainsKey($itemKod)) { $clKod[$itemKod] = New-Object System.Collections.ArrayList }
                [void]$clKod[$itemKod].Add(@{ plu = $pluNo; fiyat = [decimal]$x["fiyat"] })
            }
            $clVar = $true
        } catch { $clHata = [string]$_.Exception.Message }
    }

    $fiyatSql = "CASE WHEN ISNULL({0}.SATISFIYATI1,0)>0 THEN {0}.SATISFIYATI1 ELSE ISNULL({0}.SATISFIYATI,0) END"
    $ham = New-Object System.Collections.ArrayList
    $ham2 = New-Object System.Collections.ArrayList
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        if ($clVar) {
            $cmd = $conn.CreateCommand()
            $fa = $fiyatSql -f "b"
            $cmd.CommandText = "SELECT s.IND, s.MALINCINSI, s.STOKKODU, b.BIRIMADI, $fa AS FIYAT FROM dbo.F0101TBLSTOKLAR s JOIN dbo.F0101TBLBIRIMLEREX b ON b.IND = s.ANABIRIM WHERE s.STOKKODU LIKE 'TRZ-%' AND ISNULL(s.DELETED, 0) = 0 AND ISNULL(s.IPTAL, 0) = 0 AND b.FIYATDEGISMETARIHI1 >= DATEADD(day, -14, GETDATE()) AND $fa > 0 ORDER BY s.MALINCINSI"
            $r = $cmd.ExecuteReader()
            try {
                while ($r.Read()) {
                    [void]$ham.Add(@{ stok = [int]$r["IND"]; ad = [string]$r["MALINCINSI"]; kodu = [string]$r["STOKKODU"]; birim = [string]$r["BIRIMADI"]; fiyat = (Uyum-Dec $r["FIYAT"]) })
                }
            } finally { $r.Close() }
        }
        $cmd2 = $conn.CreateCommand()
        $fa2 = $fiyatSql -f "a"
        $fu2 = $fiyatSql -f "u"
        $cmd2.CommandText = "SELECT s.IND AS STOK, s.MALINCINSI, u.IND AS UIND, u.BIRIMADI, u.AGIRLIK, u.CARPAN, a.BIRIMADI AS ABIRIM, a.AGIRLIK AS AAGIRLIK, a.CARPAN AS ACARPAN, $fa2 AS AFIYAT, $fu2 AS UFIYAT FROM dbo.F0101TBLSTOKLAR s JOIN dbo.F0101TBLBIRIMLEREX a ON a.IND = s.ANABIRIM JOIN dbo.F0101TBLBIRIMLEREX u ON u.STOKNO = s.IND AND u.IND <> s.ANABIRIM WHERE ISNULL(s.DELETED, 0) = 0 AND ISNULL(s.IPTAL, 0) = 0 AND a.FIYATDEGISMETARIHI1 >= DATEADD(day, -14, GETDATE()) AND $fa2 > 0 AND (u.FIYATDEGISMETARIHI1 IS NULL OR u.FIYATDEGISMETARIHI1 < DATEADD(minute, -2, a.FIYATDEGISMETARIHI1)) ORDER BY s.MALINCINSI, u.IND"
        $r2 = $cmd2.ExecuteReader()
        try {
            while ($r2.Read()) {
                [void]$ham2.Add(@{
                    stok = [int]$r2["STOK"]; ad = [string]$r2["MALINCINSI"]; uind = [int]$r2["UIND"]; birim = [string]$r2["BIRIMADI"]
                    agirlik = (Uyum-Dec $r2["AGIRLIK"]); carpan = (Uyum-Dec $r2["CARPAN"]); anaBirim = [string]$r2["ABIRIM"]
                    anaAgirlik = (Uyum-Dec $r2["AAGIRLIK"]); anaCarpan = (Uyum-Dec $r2["ACARPAN"]); anaFiyat = (Uyum-Dec $r2["AFIYAT"]); simdi = (Uyum-Dec $r2["UFIYAT"])
                })
            }
        } finally { $r2.Close() }
    } finally { $conn.Close() }

    foreach ($h in $ham) {
        $itemNo = TeraziPlu $h.kodu
        if ($itemNo -le 0 -or -not $clKod.ContainsKey($itemNo)) { continue }
        $vega = [Math]::Round([decimal]$h.fiyat, 2, [MidpointRounding]::AwayFromZero)
        $fark = $false
        foreach ($c in $clKod[$itemNo]) { if ([Math]::Abs([decimal]$c.fiyat - [decimal]$h.fiyat) -ge [decimal]0.005) { $fark = $true } }
        if (-not $fark) { continue }
        $anahtar = "trz:{0}:{1}" -f $h.stok, $vega.ToString("0.00", $inv)
        if ($bilerek.ContainsKey($anahtar)) { continue }
        $clListe = New-Object System.Collections.ArrayList
        foreach ($c in $clKod[$itemNo]) { [void]$clListe.Add(@{ plu = [int]$c.plu; fiyat = [decimal]$c.fiyat }) }
        [void]$satirlar.Add(@{ tur = "terazi"; anahtar = $anahtar; stok = [int]$h.stok; ad = [string]$h.ad; vegaFiyat = $vega; birim = [string]$h.birim; kod = [int]$itemNo; cl = @($clListe.ToArray()) })
    }

    foreach ($h in $ham2) {
        $anaF = [Math]::Round([decimal]$h.anaFiyat, 2, [MidpointRounding]::AwayFromZero)
        $fa3 = Uyum-Carpan $h.anaAgirlik $h.anaCarpan
        $fu3 = Uyum-Carpan $h.agirlik $h.carpan
        $beklenen = [Math]::Round($anaF / $fa3 * $fu3, 2, [MidpointRounding]::AwayFromZero)
        if ([Math]::Abs([decimal]$h.simdi - $beklenen) -lt [decimal]0.01) { continue }
        $anahtar = "birim:{0}:{1}" -f $h.uind, $anaF.ToString("0.00", $inv)
        if ($bilerek.ContainsKey($anahtar)) { continue }
        [void]$satirlar.Add(@{ tur = "birim"; anahtar = $anahtar; stok = [int]$h.stok; ad = [string]$h.ad; birimInd = [int]$h.uind; birim = [string]$h.birim; agirlik = [decimal]$h.agirlik; carpan = [decimal]$h.carpan; anaBirim = [string]$h.anaBirim; anaFiyat = $anaF; simdi = [Math]::Round([decimal]$h.simdi, 2, [MidpointRounding]::AwayFromZero); beklenen = $beklenen })
    }
    return @{ satirlar = $satirlar; clHata = $clHata }
}

function Uyum-BirimDuzelt($u, $satir) {
    $yeni = [decimal]$satir.beklenen
    $eski = [decimal]$satir.simdi
    $ind = [int]$satir.birimInd
    $stok = [int]$satir.stok
    $conn = New-Object System.Data.SqlClient.SqlConnection($connStr)
    try {
        $conn.Open()
        $tx = $conn.BeginTransaction()
        $cmd = $conn.CreateCommand()
        $cmd.Transaction = $tx
        $cmd.CommandText = "UPDATE dbo.F0101TBLBIRIMLEREX SET ESKIFIYAT1 = SATISFIYATI1, SATISFIYATI1 = @yeni, FIYATDEGISMETARIHI1 = GETDATE() WHERE IND = @ind AND STOKNO = @stok AND (ABS(ISNULL(SATISFIYATI1, 0) - @eski) < 0.005 OR (ISNULL(SATISFIYATI1, 0) = 0 AND ABS(ISNULL(SATISFIYATI, 0) - @eski) < 0.005))"
        [void]$cmd.Parameters.AddWithValue("@yeni", $yeni)
        [void]$cmd.Parameters.AddWithValue("@eski", $eski)
        [void]$cmd.Parameters.AddWithValue("@ind", $ind)
        [void]$cmd.Parameters.AddWithValue("@stok", $stok)
        if ($cmd.ExecuteNonQuery() -ne 1) {
            $tx.Rollback()
            $script:cache = $null
            return $null
        }
        $tx.Commit()
    } finally { $conn.Close() }
    $script:cache = $null
    $ip = $u.eposta
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $done = "{0}:{1}->{2}" -f $ind, $eski.ToString($inv), $yeni.ToString($inv)
    Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};FIYAT;{1};{2};{3};{4}" -f (Get-Date), $stok, ([string]$satir.ad).Replace(";", " "), $done, $ip) -Encoding UTF8
    Log "Uyumsuz birim fiyati duzeltildi: stok $stok, $done ($ip)"
    $list = @(@{ ind = $ind; eski = $eski; yeni = $yeni })
    $ysMesaj = Push-YsFiyat $u $list
    $tgoMesaj = Push-TgoFiyat $u $list
    $parcalar = New-Object System.Collections.ArrayList
    [void]$parcalar.Add("Birim fiyati guncellendi.")
    if ($ysMesaj) { [void]$parcalar.Add([string]$ysMesaj) }
    if ($tgoMesaj) { [void]$parcalar.Add([string]$tgoMesaj) }
    return ($parcalar.ToArray() -join " ")
}

function Invoke-Uyumsuz($ctx, [string]$path) {
    $method = $ctx.Request.HttpMethod
    $u = Yetki-Gerek $ctx "yonetici"
    if (-not $u) { return }

    if ($path -eq "/api/uyumsuz") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $r = Get-Uyumsuz
        SendJson $ctx 200 @{ ok = $true; satirlar = @($r.satirlar.ToArray()); clHata = [string]$r.clHata }
        return
    }

    if ($path -eq "/api/uyumsuz/bilerek") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 100000
        $liste = @(Get-F $b "anahtarlar")
        if ($liste.Count -lt 1 -or $liste.Count -gt 500) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
        $h = Get-UyumBilerek
        $simdi = (Get-Date).ToString("s", [System.Globalization.CultureInfo]::InvariantCulture)
        $adet = 0
        foreach ($k in $liste) {
            $ks = ([string]$k).Trim()
            if (-not $ks -or $ks.Length -gt 100) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz anahtar." }; return }
            if (-not $h.ContainsKey($ks)) { $adet++ }
            $h[$ks] = $simdi
        }
        Save-UyumBilerek $h
        Log "Uyumsuzluk bilerek isaretlendi: $adet ($($u.eposta))"
        SendJson $ctx 200 @{ ok = $true; adet = [int]$adet }
        return
    }

    if ($path -eq "/api/uyumsuz/duzelt") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 20000
        $anahtar = ([string](Get-F $b "anahtar")).Trim()
        if (-not $anahtar) { SendJson $ctx 400 @{ ok = $false; error = "Gecersiz istek." }; return }
        $r = Get-Uyumsuz
        $bulunan = $null
        foreach ($x in $r.satirlar) { if ([string]$x.anahtar -eq $anahtar) { $bulunan = $x } }
        if (-not $bulunan) { SendJson $ctx 409 @{ ok = $false; error = "Bu uyumsuzluk artik yok, liste yenilendi." }; return }
        if ($bulunan.tur -eq "terazi") {
            $mesaj = Sync-TeraziFiyat ([int]$bulunan.stok)
            if (-not $mesaj) { $mesaj = "Terazi guncellenemedi." }
            Log "Uyumsuz terazi fiyati duzeltildi: stok $($bulunan.stok) ($($u.eposta))"
            SendJson $ctx 200 @{ ok = $true; mesaj = [string]$mesaj }
            return
        }
        $mesaj = Uyum-BirimDuzelt $u $bulunan
        if ($null -eq $mesaj) { SendJson $ctx 409 @{ ok = $false; error = "Bu birimin fiyati bu arada degismis. Liste yenilendi." }; return }
        SendJson $ctx 200 @{ ok = $true; mesaj = [string]$mesaj }
        return
    }

    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi." }
}

function Invoke-UyumsuzKontrol {
    try {
        if (((Get-Date) - $script:uyumSon).TotalMinutes -lt 5) { return }
        $script:uyumSon = Get-Date
        $ab = Get-Aboneler
        if ($ab.Count -eq 0) { return }
        $r = Get-Uyumsuz
        $simdi = @{}
        foreach ($x in $r.satirlar) { $simdi[[string]$x.anahtar] = $true }
        $eski = Get-UyumBildirilen
        if ($r.clHata) {
            foreach ($k in @($eski.Keys)) { if ($k.StartsWith("trz:")) { $simdi[$k] = $true } }
        }
        $yeniSayi = 0
        foreach ($k in $simdi.Keys) { if (-not $eski.ContainsKey($k)) { $yeniSayi++ } }
        if ($yeniSayi -eq 0 -and $simdi.Count -eq $eski.Count) { return }
        if ($yeniSayi -eq 0) { Save-UyumBildirilen $simdi; return }
        $hedef = New-Object System.Collections.ArrayList
        foreach ($a in $ab.ToArray()) {
            $kul = Find-User $a.eposta
            if ($kul -and $kul.aktif -and $kul.rol -eq "yonetici") { [void]$hedef.Add($a) }
        }
        if ($hedef.Count -eq 0) { return }
        $s = Send-PushListe $hedef
        Log "Uyumsuzluk bildirimi gonderildi: $yeniSayi yeni, $($s.gonderilen) cihaz"
        if ($s.gonderilen -gt 0) { Save-UyumBildirilen $simdi }
    } catch {
        Log "Uyumsuzluk kontrol hatasi: $($_.Exception.Message)"
    }
}

function Invoke-BekleyenKontrol {
    try {
        if (((Get-Date) - $script:sonKontrol).TotalMinutes -lt 1) { return }
        $script:sonKontrol = Get-Date
        $ab = Get-Aboneler
        if ($ab.Count -eq 0) { return }
        if (-not (Get-YsAyar) -and -not (Get-TgoAyar)) { return }
        $r = Get-Bekleyen
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $simdi = @{}
        foreach ($x in $r.satirlar) { $simdi[[string]$x.platform + ":" + [string]$x.anahtar + ":" + ([double]$x.yeni).ToString($inv)] = $true }
        $eski = Get-BildirilenAnahtarlar
        $yeniSayi = 0
        foreach ($k in $simdi.Keys) { if (-not $eski.ContainsKey($k)) { $yeniSayi++ } }
        $ayni = ($yeniSayi -eq 0 -and $simdi.Count -eq $eski.Count)
        if ($ayni) { return }
        if ($yeniSayi -eq 0) { Save-BildirilenAnahtarlar $simdi; return }
        $hedef = New-Object System.Collections.ArrayList
        foreach ($a in $ab.ToArray()) {
            $kul = Find-User $a.eposta
            if ($kul -and $kul.aktif -and $kul.rol -eq "yonetici") { [void]$hedef.Add($a) }
        }
        if ($hedef.Count -eq 0) { return }
        $s = Send-PushListe $hedef
        Log "Bildirim gonderildi: $yeniSayi yeni bekleyen, $($s.gonderilen) cihaz"
        if ($s.gonderilen -gt 0) { Save-BildirilenAnahtarlar $simdi }
    } catch {
        Log "Periyodik is hatasi: $($_.Exception.Message)"
    }
}

function Invoke-Periyodik {
    Invoke-BekleyenKontrol
    Invoke-UyumsuzKontrol
    try { Fat-GirisDurum } catch { }
    try { Invoke-YedekZamani } catch { Log "Yedek zamanlama hatasi: $($_.Exception.Message)" }
}

Add-Type -AssemblyName System.Security

$fatPortalFile = Join-Path $root "fatura-portal.txt"
$fatOturumFile = Join-Path $root "vega-oturum.dat"
$fatMusFile = Join-Path $root "fatura-musteriler.json"
$fatGecmisFile = Join-Path $root "fatura-gecmis.json"
$fatGirisBetik = Join-Path $root "vega-giris.ps1"
$script:fatGirisProc = $null
$script:fatGirisBasla = [DateTime]::MinValue
$script:fatGirisSonuc = ""
$fatBase = "https://portal.vegayazilim.com.tr"
$script:fatKap = $null
$script:fatUa = ""
$script:fatBirimler = @("KGM", "C62", "PA", "GRM")
$script:fatKdvler = @(0, 1, 8, 10, 18, 20)
$script:fatAliciAlanlar = @("vergi_dairesi", "vkn_tckn", "unvan", "adi", "soyadi", "tel", "fax", "sehir", "ilce", "cadde_sokak", "bina_adi", "posta_kodu", "bina_no", "kapi_no", "eposta", "web_site")

function Fat-Ayar {
    $ham = Read-AyarDosya $fatPortalFile
    if ($null -eq $ham) { return $null }
    if (-not $ham.ContainsKey("vkn") -or -not $ham["vkn"]) { return $null }
    if (-not $ham.ContainsKey("sifre") -or -not $ham["sifre"]) { return $null }
    return $ham
}

function Fat-Dec($v) {
    if ($null -eq $v) { return [decimal]0 }
    if ($v -is [decimal]) { return $v }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $s = ""
    if ($v -is [System.IFormattable]) { $s = $v.ToString($null, $inv) } else { $s = [string]$v }
    $s = $s.Trim().Replace(",", ".")
    $d = [decimal]0
    if ([decimal]::TryParse($s, [System.Globalization.NumberStyles]::AllowDecimalPoint, $inv, [ref]$d)) { return $d }
    return [decimal](-1)
}

function Fat-Para([decimal]$d) {
    $r = [math]::Round($d, 2, [System.MidpointRounding]::AwayFromZero)
    return $r.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture).Replace(".", ",")
}

function Fat-Sayi([decimal]$d) {
    return $d.ToString("0.############", [System.Globalization.CultureInfo]::InvariantCulture).Replace(".", ",")
}

function Fat-BirimFiyat([decimal]$v) {
    $d = 8
    if ($v -ge 1) {
        $basamak = ([decimal]::Truncate($v)).ToString("0", [System.Globalization.CultureInfo]::InvariantCulture).Length
        $d = 8 - $basamak
        if ($d -lt 0) { $d = 0 }
        if ($d -gt 8) { $d = 8 }
    }
    $r = [math]::Round($v, $d, [System.MidpointRounding]::AwayFromZero)
    return $r.ToString("0.00000000", [System.Globalization.CultureInfo]::InvariantCulture).Replace(".", ",")
}

function Fat-SatirHesapla([string]$ad, [string]$birim, [decimal]$miktar, [decimal]$T, [int]$kdv) {
    $k = [decimal]$kdv
    $mat = $T / ([decimal]1 + $k / [decimal]100)
    $tutar = [math]::Round($mat, 2, [System.MidpointRounding]::AwayFromZero)
    $kdvT = $T - $tutar
    $bf = $mat / $miktar
    return @{ ad = $ad; birim = $birim; miktar = (Fat-Sayi $miktar); birim_fiyat = (Fat-BirimFiyat $bf); tutar = (Fat-Para $tutar); kdv_matrah = (Fat-Para $tutar); kdv_oran = [string]$kdv; kdv_tutar = (Fat-Para $kdvT); toplam_tutar = (Fat-Sayi $T); _tutar = $tutar; _kdv = $kdvT; _T = $T; _k = $kdv }
}

function Fat-Toplamlar($satirlar) {
    $topMat = [decimal]0
    $topKdv = [decimal]0
    $topT = [decimal]0
    foreach ($s in $satirlar) { $topMat += $s["_tutar"]; $topKdv += $s["_kdv"]; $topT += $s["_T"] }
    $t = @{ "total.tutar" = (Fat-Para $topMat); "total.kdv_matrahi" = (Fat-Para $topMat); "total.hesaplanan_kdv" = (Fat-Para $topKdv); "total.vergiler_dahil_net_tutar" = (Fat-Para $topT); "total.odenecek_tutar" = (Fat-Para $topT) }
    foreach ($oran in @(1, 8, 10, 18, 20)) {
        $var = $false
        $top = [decimal]0
        foreach ($s in $satirlar) { if ([int]$s["_k"] -eq $oran) { $var = $true; $top += $s["_kdv"] } }
        if ($var) { $t["total.kdv_tutar_" + $oran] = (Fat-Para $top) } else { $t["total.kdv_tutar_" + $oran] = "0" }
    }
    return $t
}

function Fat-SablonOku([string]$ad) {
    $yol = Join-Path $root $ad
    if (-not (Test-Path -LiteralPath $yol)) { throw "Fatura sablonu bulunamadi, sunucuyu yeniden baslatin." }
    $out = New-Object System.Collections.ArrayList
    $metin = [System.IO.File]::ReadAllText($yol, [System.Text.Encoding]::UTF8)
    foreach ($ln0 in $metin.Split([char]10)) {
        $ln = $ln0.TrimEnd([char]13)
        if ($ln -eq "") { continue }
        $p = $ln.Split([char[]]@([char]9), 3)
        $v = ""
        if ($p.Length -gt 2) { $v = $p[2] }
        [void]$out.Add(@{ t = $p[0]; ad = $p[1]; v = $v })
    }
    if ($out.Count -lt 50) { throw "Fatura sablonu bulunamadi, sunucuyu yeniden baslatin." }
    return ,$out
}

function Fat-Yer([string]$v) {
    if ($v.Length -gt 2 -and $v.StartsWith("{") -and $v.EndsWith("}")) { return $v.Substring(1, $v.Length - 2) }
    return $null
}

function Fat-Doldur($sablon, $deg, $satirlar, [bool]$epostaGonder) {
    $out = New-Object System.Collections.ArrayList
    $blok = New-Object System.Collections.ArrayList
    foreach ($x in $sablon) { if ($x["t"] -eq "D") { [void]$blok.Add($x) } }
    $detayYazildi = $false
    foreach ($x in $sablon) {
        if ($x["t"] -eq "B") {
            if ($x["ad"] -eq "alici.fax" -and $x["v"] -eq "{alici.eposta_gonder}") {
                if ($epostaGonder) { [void]$out.Add(@{ ad = "alici.fax"; v = "true" }) }
                continue
            }
            $n = Fat-Yer $x["v"]
            if ($null -ne $n) {
                $v = ""
                if ($deg.ContainsKey($n)) { $v = [string]$deg[$n] }
                [void]$out.Add(@{ ad = $x["ad"]; v = $v })
            } else { [void]$out.Add(@{ ad = $x["ad"]; v = $x["v"] }) }
        } else {
            if ($detayYazildi) { continue }
            $detayYazildi = $true
            for ($i = 0; $i -lt $satirlar.Count; $i++) {
                $s = $satirlar[$i]
                foreach ($d in $blok) {
                    $n = Fat-Yer $d["v"]
                    $v = $d["v"]
                    if ($null -ne $n) {
                        if ($n -eq "mal_hizmet_kodu") { $v = [string]($i + 1) }
                        elseif ($n -eq "mal_hizmet") { $v = [string]$s["ad"] }
                        elseif ($n -eq "not") { $v = "1" }
                        else { $v = [string]$s[$n] }
                    }
                    [void]$out.Add(@{ ad = ("detay[" + $i + "]." + $d["ad"]); v = $v })
                }
            }
        }
    }
    return ,$out
}

function Fat-Multipart($alanlar, [string]$sinir) {
    $ms = New-Object System.IO.MemoryStream
    $utf = New-Object System.Text.UTF8Encoding($false)
    foreach ($a in $alanlar) {
        $parca = "--" + $sinir + "`r`nContent-Disposition: form-data; name=`"" + $a["ad"] + "`"`r`n`r`n" + $a["v"] + "`r`n"
        $b = $utf.GetBytes($parca)
        $ms.Write($b, 0, $b.Length)
    }
    $son = $utf.GetBytes("--" + $sinir + "--`r`n")
    $ms.Write($son, 0, $son.Length)
    $bytes = $ms.ToArray()
    $ms.Close()
    return ,$bytes
}

function Fat-OturumYukle {
    if ($script:fatKap) { return $true }
    if (-not (Test-Path -LiteralPath $fatOturumFile)) { return $false }
    $o = $null
    try {
        $ham = [System.IO.File]::ReadAllBytes($fatOturumFile)
        $acik = [System.Security.Cryptography.ProtectedData]::Unprotect($ham, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        $o = $ser.DeserializeObject([System.Text.Encoding]::UTF8.GetString($acik))
    } catch { return $false }
    $kap = New-Object System.Net.CookieContainer
    $sayi = 0
    foreach ($c in @($o["cookies"])) {
        try {
            $dom = [string]$c["domain"]
            $yol = [string]$c["path"]
            if (-not $yol) { $yol = "/" }
            $ck = New-Object System.Net.Cookie([string]$c["name"], [string]$c["value"], $yol, $dom)
            $kap.Add($ck)
            $sayi++
        } catch { }
    }
    if ($sayi -eq 0) { return $false }
    $script:fatKap = $kap
    $script:fatUa = [string]$o["ua"]
    if (-not $script:fatUa) { $script:fatUa = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Edg/120.0.0.0" }
    return $true
}

function Fat-GirisBaslat {
    if ($script:fatGirisProc) {
        $calisiyor = $true
        try { $calisiyor = -not $script:fatGirisProc.HasExited } catch { $calisiyor = $false }
        if ($calisiyor) { return }
    }
    if (-not (Fat-Ayar)) { throw "Fatura portal bilgileri yok (fatura-portal.txt)." }
    if (-not (Test-Path -LiteralPath $fatGirisBetik)) { throw "vega-giris.ps1 bulunamadi, sunucuyu yeniden baslatin." }
    $sf = Join-Path $root "vega-giris-sonuc.txt"
    if (Test-Path -LiteralPath $sf) { Remove-Item -LiteralPath $sf -Force -ErrorAction SilentlyContinue }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"" + $fatGirisBetik + "`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $script:fatGirisProc = [System.Diagnostics.Process]::Start($psi)
    $script:fatGirisBasla = Get-Date
    $script:fatGirisSonuc = ""
    Log "Vega portal girisi arka planda basladi"
}

function Fat-GirisDurum {
    $p = $script:fatGirisProc
    if (-not $p) { return }
    $bitti = $false
    try { $bitti = $p.HasExited } catch { $bitti = $true }
    if (-not $bitti) {
        if (((Get-Date) - $script:fatGirisBasla).TotalSeconds -gt 150) {
            try { & taskkill.exe /PID $p.Id /T /F | Out-Null } catch { }
            $script:fatGirisProc = $null
            $script:fatGirisSonuc = "HATA: Portal girisi zaman asimina ugradi."
            Log "Vega portal girisi zaman asimi"
        }
        return
    }
    $script:fatGirisProc = $null
    $sf = Join-Path $root "vega-giris-sonuc.txt"
    $son = ""
    if (Test-Path -LiteralPath $sf) {
        foreach ($l in ([System.IO.File]::ReadAllText($sf, [System.Text.Encoding]::UTF8)).Split([char]10)) {
            $t = $l.Trim()
            if ($t) { $son = $t }
        }
    }
    if ($son -eq "OK") {
        $script:fatKap = $null
        if (Fat-OturumYukle) { $script:fatGirisSonuc = "OK"; Log "Vega portal girisi yapildi" }
        else { $script:fatGirisSonuc = "HATA: Portal oturumu okunamadi." }
    } elseif ($son.StartsWith("HATA:")) {
        $script:fatGirisSonuc = $son
        Log "Vega portal girisi: $son"
    } else {
        $script:fatGirisSonuc = "HATA: Portal girisi basarisiz (cevap anlasilamadi)."
    }
}

function Fat-GirisGerek {
    Fat-GirisBaslat
    throw "Portala baglaniliyor, 1 dakika sonra tekrar deneyin."
}

function Fat-GirisYap {
    if (-not (Fat-Ayar)) { throw "Fatura portal bilgileri yok (fatura-portal.txt)." }
    if (-not (Test-Path -LiteralPath $fatGirisBetik)) { throw "vega-giris.ps1 bulunamadi, sunucuyu yeniden baslatin." }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"" + $fatGirisBetik + "`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $fatSonucFile = Join-Path $root "vega-giris-sonuc.txt"
    if (Test-Path -LiteralPath $fatSonucFile) { Remove-Item -LiteralPath $fatSonucFile -Force -ErrorAction SilentlyContinue }
    $p = [System.Diagnostics.Process]::Start($psi)
    $oku = $p.StandardOutput.ReadToEndAsync()
    $hata = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) {
        try { & taskkill.exe /PID $p.Id /T /F | Out-Null } catch { }
        $script:fatKap = $null
        throw "Portal girisi zaman asimina ugradi."
    }
    $p.WaitForExit()
    $cikti = ""
    if ($oku.Wait(5000)) { $cikti = [string]$oku.Result }
    if (-not $cikti.Trim() -and (Test-Path -LiteralPath $fatSonucFile)) { $cikti = [System.IO.File]::ReadAllText($fatSonucFile, [System.Text.Encoding]::UTF8) }
    $script:fatKap = $null
    $son = ""
    foreach ($l in $cikti.Split([char]10)) {
        $t = $l.Trim()
        if ($t) { $son = $t }
    }
    if ($son -ne "OK") {
        if ($son.StartsWith("HATA:")) { throw ("Portal girisi basarisiz: " + $son.Substring(5).Trim()) }
        throw "Portal girisi basarisiz (cevap anlasilamadi)."
    }
    if (-not (Fat-OturumYukle)) { throw "Portal oturumu okunamadi." }
    Log "Vega portal girisi yapildi"
}

function Fat-Mutlak([string]$loc) {
    if ($loc.StartsWith("http")) { return $loc }
    if ($loc.StartsWith("/")) { return $fatBase + $loc }
    return $fatBase + "/" + $loc
}

function Fat-Istek([string]$method, [string]$url, [string]$ctype, [byte[]]$govde, [string]$referer, [string]$accept, [bool]$ajax) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = $method
    $req.Timeout = 30000
    $req.ReadWriteTimeout = 30000
    $req.AllowAutoRedirect = $false
    $req.KeepAlive = $true
    $req.ServicePoint.Expect100Continue = $false
    $req.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    $req.CookieContainer = $script:fatKap
    $req.UserAgent = $script:fatUa
    $req.Accept = $accept
    $req.Headers["Accept-Language"] = "tr-TR,tr;q=0.9,en-US;q=0.8,en;q=0.7"
    if ($method -eq "POST") { $req.Headers["Origin"] = $fatBase }
    if ($referer) { $req.Referer = $referer }
    if ($ajax) { $req.Headers["X-Requested-With"] = "XMLHttpRequest" }
    if ($null -ne $govde) {
        $req.ContentType = $ctype
        $req.ContentLength = $govde.Length
        $st = $req.GetRequestStream()
        $st.Write($govde, 0, $govde.Length)
        $st.Close()
    }
    $res = $null
    try { $res = $req.GetResponse() }
    catch {
        $ex = $_.Exception
        while ($ex -and -not ($ex -is [System.Net.WebException])) { $ex = $ex.InnerException }
        if ($ex -and $ex.Response) { $res = $ex.Response }
        else { throw "Vega portalina ulasilamadi." }
    }
    $text = ""
    $kod = 0
    $loc = ""
    $ct = ""
    try {
        $kod = [int]$res.StatusCode
        $loc = [string]$res.Headers["Location"]
        $ct = [string]$res.ContentType
        $sr = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
        $text = $sr.ReadToEnd()
        $sr.Close()
    } finally { $res.Close() }
    return @{ status = $kod; location = $loc; ctype = $ct; text = $text }
}

function Fat-OturumDustu($r) {
    if ($r.status -eq 401) { return $true }
    if ($r.status -ge 300 -and $r.status -lt 400 -and $r.location.ToLowerInvariant().Contains("/login")) { return $true }
    if ($r.status -eq 200 -and $r.ctype.ToLowerInvariant().Contains("html") -and $r.text.Length -gt 0) {
        $l = $r.text.ToLowerInvariant()
        if ($l.Contains("cf-turnstile")) { return $true }
    }
    return $false
}

function Fat-JsonPost([string]$yol, $nesne) {
    $govde = [System.Text.Encoding]::UTF8.GetBytes($ser.Serialize($nesne))
    $r = Fat-Istek "POST" ($fatBase + $yol) "application/json; charset=UTF-8" $govde ($fatBase + "/HizliBelge/BelgeOlustur") "application/json, text/javascript, */*; q=0.01" $true
    if (Fat-OturumDustu $r) { throw "FATURA_OTURUM" }
    $t = $r.text.Trim()
    if ($r.status -ne 200 -or -not $t.StartsWith("{")) {
        if ($t.StartsWith("<")) { throw "FATURA_OTURUM" }
        throw ("Portal cevabi anlasilamadi (HTTP " + $r.status + ").")
    }
    return $ser.DeserializeObject($t)
}

function Fat-AliciBilgi($o) {
    $a = @{}
    foreach ($k in $script:fatAliciAlanlar) { $a[$k] = "" }
    $bil = Get-F $o "alici_bilgileri"
    if ($bil -is [System.Collections.IDictionary]) {
        foreach ($k in $script:fatAliciAlanlar) {
            if ($bil.ContainsKey($k) -and $null -ne $bil[$k]) { $a[$k] = [string]$bil[$k] }
        }
    }
    return $a
}

function Fat-PkAl([string]$vkn) {
    $o = Fat-JsonPost "/Servisler/PkListesi" @{ vkn = $vkn }
    $liste = @(Get-F $o "alici_pklist")
    foreach ($it in $liste) {
        if ($null -eq $it) { continue }
        $s = ""
        if ($it -is [string]) { $s = $it } else { $s = $ser.Serialize($it) }
        $m = [regex]::Match($s, "urn:mail:[^`"\\\s,]+")
        if ($m.Success) { return $m.Value }
    }
    throw "Alicinin e-Fatura posta kutusu bulunamadi."
}

function Fat-InputDeger([string]$html, [string]$ad) {
    $m = [regex]::Match($html, "<input\b[^>]*\bname\s*=\s*[`"']" + [regex]::Escape($ad) + "[`"'][^>]*>")
    if (-not $m.Success) { return $null }
    $v = [regex]::Match($m.Value, "\bvalue\s*=\s*[`"']([^`"']*)[`"']")
    if (-not $v.Success) { return "" }
    return [System.Net.WebUtility]::HtmlDecode($v.Groups[1].Value)
}

function Fat-Hazirla([string]$vkn) {
    $sq = Fat-JsonPost "/Servisler/AliciSorgula" @{ vkn = $vkn }
    $efatura = ((Get-F $sq "alici_pklist_durum") -eq $true)
    $pk = ""
    if ($efatura) { $pk = Fat-PkAl $vkn }
    $tip = "EARSIVSATIS"
    $beklenen = "/EArsiv/FaturaOlustur"
    if ($efatura) { $tip = "EFATURATEMEL"; $beklenen = "/EFatura/FaturaOlustur" }
    $form = "Type=" + $tip + "&input-0=&secilenVKN=" + [System.Uri]::EscapeDataString($vkn)
    $r = Fat-Istek "POST" ($fatBase + "/HizliBelge/BelgeOlustur") "application/x-www-form-urlencoded" ([System.Text.Encoding]::UTF8.GetBytes($form)) ($fatBase + "/HizliBelge/BelgeOlustur") "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" $false
    if (Fat-OturumDustu $r) { throw "FATURA_OTURUM" }
    if ($r.status -lt 300 -or $r.status -ge 400 -or -not $r.location.ToLowerInvariant().Contains($beklenen.ToLowerInvariant())) {
        throw ("Portal fatura formunu acmadi (HTTP " + $r.status + ").")
    }
    $formUrl = Fat-Mutlak $r.location
    $g = Fat-Istek "GET" $formUrl "" $null ($fatBase + "/HizliBelge/BelgeOlustur") "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" $false
    if (Fat-OturumDustu $g) { throw "FATURA_OTURUM" }
    if ($g.status -ne 200) { throw ("Fatura formu acilamadi (HTTP " + $g.status + ").") }
    $ettn = Fat-InputDeger $g.text "baslik.ettn"
    $fid = Fat-InputDeger $g.text "baslik.fatura_id"
    if (-not $ettn) { throw "Fatura formunda ETTN bulunamadi." }
    if (-not $fid) { $fid = "2" }
    return @{ efatura = $efatura; pk = $pk; ettn = $ettn; faturaId = $fid; formUrl = $formUrl; alici = (Fat-AliciBilgi $sq) }
}

function Fat-Hazirla2([string]$vkn) {
    $varmis = Fat-OturumYukle
    $giris = $false
    if (-not $varmis) { Fat-GirisGerek }
    $sonuc = $null
    $oturumHata = $false
    try { $sonuc = Fat-Hazirla $vkn }
    catch {
        if ($_.Exception.Message -eq "FATURA_OTURUM") { $oturumHata = $true } else { throw }
    }
    if ($oturumHata) {
        Fat-GirisGerek
        try { $sonuc = Fat-Hazirla $vkn }
        catch {
            if ($_.Exception.Message -eq "FATURA_OTURUM") { throw "Portal oturumu acilamadi, tekrar giris yapin." }
            throw
        }
    }
    return $sonuc
}

function Fat-HtmlHata([string]$html) {
    $m = [regex]::Match($html, "(?s)class=`"[^`"]*(?:alert|validation-summary|field-validation-error|text-danger)[^`"]*`"[^>]*>(.*?)</")
    if (-not $m.Success) { return "" }
    $t = [regex]::Replace($m.Groups[1].Value, "<[^>]+>", " ")
    $t = [System.Net.WebUtility]::HtmlDecode($t)
    $t = [regex]::Replace($t, "\s+", " ").Trim()
    if ($t.Length -gt 200) { $t = $t.Substring(0, 200) }
    return $t
}

function Fat-Temiz($v, [int]$max) {
    if ($null -eq $v) { return "" }
    $s = ([string]$v).Replace("`r", " ").Replace("`n", " ").Replace("`t", " ").Trim()
    if ($s.Length -gt $max) { $s = $s.Substring(0, $max) }
    return $s
}

function Fat-MusOku {
    $h = @{}
    if (-not (Test-Path -LiteralPath $fatMusFile)) { return $h }
    $raw = [System.IO.File]::ReadAllText($fatMusFile, [System.Text.Encoding]::UTF8)
    if (-not $raw.Trim()) { return $h }
    $o = $ser.DeserializeObject($raw)
    foreach ($k in @($o.Keys)) { $h[[string]$k] = $o[$k] }
    return $h
}

function Fat-MusYaz($h) {
    $o = @{}
    foreach ($k in @($h.Keys)) { $o[[string]$k] = $h[$k] }
    Write-AtomicText $fatMusFile ($ser.Serialize($o))
}

function Fat-VknGecerli([string]$v) {
    return ($v -match "^[0-9]{10}$" -or $v -match "^[0-9]{11}$")
}

function Fat-AliciTemizle($a, [string]$vkn) {
    $out = @{}
    foreach ($k in $script:fatAliciAlanlar) {
        $max = 100
        if ($k -eq "cadde_sokak" -or $k -eq "unvan" -or $k -eq "eposta") { $max = 200 }
        $out[$k] = Fat-Temiz (Get-F $a $k) $max
    }
    $out["vkn_tckn"] = $vkn
    return $out
}

function Fat-UrunTemizle($liste) {
    $out = New-Object System.Collections.ArrayList
    foreach ($u in @($liste)) {
        if ($out.Count -ge 50) { break }
        if ($u -isnot [System.Collections.IDictionary]) { continue }
        $ad = Fat-Temiz (Get-F $u "ad") 100
        if (-not $ad) { continue }
        $birim = [string](Get-F $u "birim")
        if ($script:fatBirimler -notcontains $birim) { $birim = "KGM" }
        $kdv = [int](Fat-Dec (Get-F $u "kdv"))
        if ($script:fatKdvler -notcontains $kdv) { $kdv = 1 }
        [void]$out.Add(@{ ad = $ad; birim = $birim; kdv = $kdv })
    }
    return ,$out
}

function Fat-GecmisOku {
    $l = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $fatGecmisFile)) { return ,$l }
    try {
        $raw = [System.IO.File]::ReadAllText($fatGecmisFile, [System.Text.Encoding]::UTF8)
        if ($raw.Trim()) { foreach ($x in @($ser.DeserializeObject($raw))) { [void]$l.Add($x) } }
    } catch { }
    return ,$l
}

function Fat-GecmisEkle($kayit) {
    $l = Fat-GecmisOku
    [void]$l.Add($kayit)
    while ($l.Count -gt 500) { $l.RemoveAt(0) }
    Write-AtomicText $fatGecmisFile ($ser.Serialize($l.ToArray()))
}

function Fat-Kes($ctx, $u) {
    $b = Read-JsonBody $ctx 100000
    $vkn = Fat-Temiz (Get-F $b "vkn") 20
    if (-not (Fat-VknGecerli $vkn)) { SendJson $ctx 400 @{ ok = $false; error = "VKN/TCKN 10 veya 11 haneli olmali." }; return }
    $alici = Fat-AliciTemizle (Get-F $b "alici") $vkn
    if (-not $alici["unvan"] -and -not ($alici["adi"] -and $alici["soyadi"])) { SendJson $ctx 400 @{ ok = $false; error = "Unvan ya da ad ve soyad gerekli." }; return }
    $epostaGonder = ((Get-F $b "eposta_gonder") -eq $true)
    $kdvDahil = ((Get-F $b "kdvDahil") -ne $false)
    $gonder = ((Get-F $b "gonder") -eq $true)
    $notMetin = ""
    $notHam = Get-F $b "not"
    if ($null -ne $notHam) { $notMetin = ([string]$notHam).Replace("`r", "").Trim(); if ($notMetin.Length -gt 500) { $notMetin = $notMetin.Substring(0, 500) } }
    $ham = @(Get-F $b "satirlar")
    if ($ham.Count -lt 1 -or $ham.Count -gt 30) { SendJson $ctx 400 @{ ok = $false; error = "1 ile 30 arasi satir gerekli." }; return }
    $satirlar = New-Object System.Collections.ArrayList
    foreach ($h in $ham) {
        if ($h -isnot [System.Collections.IDictionary]) { SendJson $ctx 400 @{ ok = $false; error = "Satir bicimi hatali." }; return }
        $ad = Fat-Temiz (Get-F $h "ad") 100
        if (-not $ad) { SendJson $ctx 400 @{ ok = $false; error = "Her satirin adi olmali." }; return }
        $birim = [string](Get-F $h "birim")
        if ($script:fatBirimler -notcontains $birim) { SendJson $ctx 400 @{ ok = $false; error = "Birim gecersiz." }; return }
        $miktar = Fat-Dec (Get-F $h "miktar")
        if ($miktar -gt 0) { $miktar = [math]::Round($miktar, 3, [System.MidpointRounding]::AwayFromZero) }
        if ($miktar -le 0 -or $miktar -gt 1000000) { SendJson $ctx 400 @{ ok = $false; error = "Miktar gecersiz." }; return }
        $tut = Fat-Dec (Get-F $h "tutar")
        if ($tut -le 0 -or $tut -gt 100000000) { SendJson $ctx 400 @{ ok = $false; error = "Tutar gecersiz." }; return }
        $kdvD = Fat-Dec (Get-F $h "kdv")
        $kdv = [int]$kdvD
        if ($kdvD -ne [decimal]$kdv -or $script:fatKdvler -notcontains $kdv) { SendJson $ctx 400 @{ ok = $false; error = "KDV orani gecersiz." }; return }
        $T = $tut
        if (-not $kdvDahil) { $T = $tut * ([decimal]1 + [decimal]$kdv / [decimal]100) }
        $T = [math]::Round($T, 2, [System.MidpointRounding]::AwayFromZero)
        [void]$satirlar.Add((Fat-SatirHesapla $ad $birim $miktar $T $kdv))
    }
    $tot = Fat-Toplamlar $satirlar
    $stype = "submit"
    if ($gonder) { $stype = "send" }

    $sablonEarsiv = Fat-SablonOku "fatura-sablon-earsiv.txt"
    $sablonEfatura = Fat-SablonOku "fatura-sablon-efatura.txt"
    if (-not (Fat-Ayar)) { SendJson $ctx 503 @{ ok = $false; error = "Fatura portal bilgileri yok (fatura-portal.txt)." }; return }

    $hz = Fat-Hazirla2 $vkn
    $tur = "earsiv"
    $sablon = $sablonEarsiv
    $alanUrl = "/EArsiv/FaturaOlustur"
    if ($hz.efatura) { $tur = "efatura"; $sablon = $sablonEfatura; $alanUrl = "/EFatura/FaturaOlustur" }

    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $simdi = Get-Date
    $deg = @{}
    $deg["baslik.ettn"] = $hz.ettn
    $deg["baslik.fatura_id"] = $hz.faturaId
    $deg["baslik.fatura_tarihi"] = $simdi.ToString(" dd.MM.yyyy", $inv)
    $deg["baslik.fatura_saati"] = $simdi.ToString(" HH:mm", $inv)
    $deg["input-0"] = ""
    $deg["baslik.not"] = $notMetin
    $deg["stype"] = $stype
    $deg["alici.pk"] = $hz.pk
    foreach ($k in $script:fatAliciAlanlar) { $deg["alici." + $k] = $alici[$k] }
    foreach ($k in @($tot.Keys)) { $deg[[string]$k] = $tot[$k] }
    $alanlar = Fat-Doldur $sablon $deg $satirlar ($epostaGonder -and $tur -eq "earsiv")

    $sinir = "----WebKitFormBoundary" + (-join ((1..16) | ForEach-Object { "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"[(Get-Random -Maximum 62)] }))
    $govde = Fat-Multipart $alanlar $sinir
    $ad = $alici["unvan"]
    if (-not $ad) { $ad = ($alici["adi"] + " " + $alici["soyadi"]).Trim() }
    $toplamMetin = $tot["total.odenecek_tutar"]

    $r = $null
    $belirsiz = $false
    try {
        $r = Fat-Istek "POST" ($fatBase + $alanUrl) ("multipart/form-data; boundary=" + $sinir) $govde $hz.formUrl "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" $false
    } catch { $belirsiz = $true }

    $sonuc = ""
    $basari = $false
    $mesaj = ""
    if ($belirsiz) {
        $sonuc = "belirsiz"
        $mesaj = "Durum belirsiz, portalda kontrol edin."
    } elseif (Fat-OturumDustu $r) {
        $sonuc = "oturum"
        $script:fatKap = $null
        $mesaj = "Portal oturumu dustu, fatura kesilmedi. Tekrar deneyin."
    } else {
        $loc = ""
        if ($r.status -ge 300 -and $r.status -lt 400) { $loc = $r.location }
        $ll = $loc.ToLowerInvariant()
        if ($loc -and ($ll.Contains("faturalistesi") -or $ll.Contains("gidenfaturalar") -or $ll.Contains("faturataslak") -or $ll.Contains("taslak"))) {
            $basari = $true
            $sonuc = "tamam"
            if ($gonder) { $mesaj = "Fatura gonderildi." } else { $mesaj = "Taslak olarak kaydedildi." }
        } else {
            $sonuc = "hata"
            $mesaj = "Portal faturayi kabul etmedi (HTTP " + $r.status
            if ($loc) { $mesaj += ", " + $loc }
            $mesaj += ")"
            $ht = ""
            if ($r.text -and $r.ctype.ToLowerInvariant().Contains("html")) { $ht = Fat-HtmlHata $r.text }
            if ($ht) { $mesaj += " " + $ht }
            if ($mesaj.Length -gt 300) { $mesaj = $mesaj.Substring(0, 300) }
        }
    }

    $kayit = @{ zaman = $simdi.ToString("o"); kim = [string]$u.eposta; vkn = $vkn; ad = $ad; tur = $tur; stype = $stype; toplam = $toplamMetin; ettn = [string]$hz.ettn; sonuc = $sonuc }
    try { Fat-GecmisEkle $kayit } catch { Log "Fatura gecmisi yazilamadi: $($_.Exception.Message)" }
    Log ("Fatura " + $sonuc + ": " + $tur + " " + $stype + " " + $toplamMetin + " " + $hz.ettn + " " + $u.eposta)
    try { Add-Content -Path $changeLog -Value ("{0:yyyy-MM-dd HH:mm:ss};FATURA;{1};{2};{3};{4};{5};{6}" -f $simdi, $tur, $stype, $toplamMetin, $hz.ettn, $sonuc, $u.eposta) -Encoding UTF8 } catch { }

    $tt = @{ matrah = $tot["total.kdv_matrahi"]; kdv = $tot["total.hesaplanan_kdv"]; odenecek = $tot["total.odenecek_tutar"] }
    SendJson $ctx 200 @{ ok = $basari; tur = $tur; ettn = [string]$hz.ettn; mesaj = $mesaj; sonuc = $sonuc; totals = $tt; error = $(if ($basari) { "" } else { $mesaj }) }
}

function Invoke-Fatura($ctx, [string]$path) {
    $u = Yetki-Gerek $ctx "fatura"
    if (-not $u) { return }
    $method = $ctx.Request.HttpMethod

    if ($path -eq "/api/fatura/durum") {
        Fat-GirisDurum
        $var = Test-Path -LiteralPath $fatOturumFile
        $zaman = ""
        if ($var) { $zaman = (Get-Item -LiteralPath $fatOturumFile).LastWriteTime.ToString("o") }
        SendJson $ctx 200 @{ ok = $true; ayarli = [bool](Fat-Ayar); oturumVar = [bool]$var; oturumZaman = $zaman; girisDevam = [bool]$script:fatGirisProc; girisSonuc = [string]$script:fatGirisSonuc }
        return
    }
    if ($path -eq "/api/fatura/giris") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try {
            Fat-GirisBaslat
            SendJson $ctx 200 @{ ok = $true; basladi = $true; mesaj = "Portala baglaniliyor." }
        } catch {
            Log "Fatura girisi: $($_.Exception.Message)"
            SendJson $ctx 200 @{ ok = $false; mesaj = [string]$_.Exception.Message; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/fatura/musteriler") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $h = Fat-MusOku
        $l = New-Object System.Collections.ArrayList
        foreach ($k in @($h.Keys)) { [void]$l.Add($h[$k]) }
        SendJson $ctx 200 @{ ok = $true; musteriler = $l.ToArray() }
        return
    }
    if ($path -eq "/api/fatura/musteri") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 100000
        $vkn = Fat-Temiz (Get-F $b "vkn") 20
        if (-not (Fat-VknGecerli $vkn)) { SendJson $ctx 400 @{ ok = $false; error = "VKN/TCKN 10 veya 11 haneli olmali." }; return }
        $alici = Fat-AliciTemizle (Get-F $b "alici") $vkn
        if (-not $alici["unvan"] -and -not ($alici["adi"] -and $alici["soyadi"])) { SendJson $ctx 400 @{ ok = $false; error = "Unvan ya da ad ve soyad gerekli." }; return }
        $tur = [string](Get-F $b "tur")
        if ($tur -ne "earsiv" -and $tur -ne "efatura") { $tur = "" }
        $kayit = @{ vkn = $vkn; tur = $tur; alici = $alici; eposta_gonder = ((Get-F $b "eposta_gonder") -eq $true); urunler = (Fat-UrunTemizle (Get-F $b "urunler")).ToArray(); not = (Fat-Temiz (Get-F $b "not") 500); tarih = (Get-Date).ToString("o") }
        $h = Fat-MusOku
        if (-not $h.ContainsKey($vkn) -and $h.Count -ge 2000) { SendJson $ctx 400 @{ ok = $false; error = "Musteri siniri doldu." }; return }
        $h[$vkn] = $kayit
        Fat-MusYaz $h
        SendJson $ctx 200 @{ ok = $true; musteri = $kayit }
        return
    }
    if ($path -eq "/api/fatura/musteri-sil") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $b = Read-JsonBody $ctx 2000
        $vkn = Fat-Temiz (Get-F $b "vkn") 20
        $h = Fat-MusOku
        if ($h.ContainsKey($vkn)) { $h.Remove($vkn); Fat-MusYaz $h }
        SendJson $ctx 200 @{ ok = $true }
        return
    }
    if ($path -eq "/api/fatura/alici") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $vkn = Fat-Temiz ([string]$ctx.Request.QueryString["vkn"]) 20
        if (-not (Fat-VknGecerli $vkn)) { SendJson $ctx 400 @{ ok = $false; error = "VKN/TCKN 10 veya 11 haneli olmali." }; return }
        if (-not (Fat-Ayar)) { SendJson $ctx 503 @{ ok = $false; error = "Fatura portal bilgileri yok (fatura-portal.txt)." }; return }
        $varmis = Fat-OturumYukle
        $giris = $false
        if (-not $varmis) { Fat-GirisGerek }
        $sq = $null
        $oturumHata = $false
        try { $sq = Fat-JsonPost "/Servisler/AliciSorgula" @{ vkn = $vkn } }
        catch { if ($_.Exception.Message -eq "FATURA_OTURUM") { $oturumHata = $true } else { throw } }
        if ($oturumHata) {
            Fat-GirisGerek
            try { $sq = Fat-JsonPost "/Servisler/AliciSorgula" @{ vkn = $vkn } }
            catch { if ($_.Exception.Message -eq "FATURA_OTURUM") { throw "Portal oturumu acilamadi, tekrar giris yapin." } else { throw } }
        }
        SendJson $ctx 200 @{ ok = $true; efatura = ((Get-F $sq "alici_pklist_durum") -eq $true); alici = (Fat-AliciBilgi $sq) }
        return
    }
    if ($path -eq "/api/fatura/kes") {
        if ($method -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        Fat-Kes $ctx $u
        return
    }
    if ($path -eq "/api/fatura/gecmis") {
        if ($method -ne "GET") { SendJson $ctx 405 @{ ok = $false; error = "GET gerekli" }; return }
        $l = Fat-GecmisOku
        $son = New-Object System.Collections.ArrayList
        for ($i = $l.Count - 1; $i -ge 0 -and $son.Count -lt 50; $i--) { [void]$son.Add($l[$i]) }
        SendJson $ctx 200 @{ ok = $true; gecmis = $son.ToArray() }
        return
    }
    SendJson $ctx 404 @{ ok = $false; error = "Bulunamadi" }
}

function Handle($ctx) {
    $path = [System.Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath)
    if ($path -eq "/api/urunler") {
        if (-not (Get-Oturum $ctx)) { SendJson $ctx 401 @{ ok = $false; giris = $true; error = "Giris yapin." }; return }
        try {
            Send $ctx 200 "application/json; charset=utf-8" (Get-ProductsJson) $true
        } catch {
            $script:lastError = $_.Exception.Message
            Log "SQL hatasi: $($script:lastError)"
            SendJson $ctx 503 @{ ok = $false; error = [string]$script:lastError }
        }
        return
    }
    if ($path -eq "/api/ben" -or $path -eq "/api/yetki") {
        SendJson $ctx 200 (Ben-Nesne $ctx)
        return
    }
    if ($path -eq "/api/giris") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Invoke-Giris $ctx } catch {
            Log "Giris hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = "Giris yapilamadi." }
        }
        return
    }
    if ($path -eq "/api/cikis") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Invoke-Cikis $ctx } catch { SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message } }
        return
    }
    if ($path -eq "/api/kurulum") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Invoke-Kurulum $ctx } catch {
            Log "Kurulum hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = "Kurulum yapilamadi." }
        }
        return
    }
    if ($path.StartsWith("/api/") -and -not (Get-Oturum $ctx)) {
        SendJson $ctx 401 @{ ok = $false; giris = $true; error = "Giris yapin." }
        return
    }
    if ($path.StartsWith("/api/ys/")) {
        try { Invoke-Ys $ctx $path } catch {
            Log "Yemeksepeti hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/fatura/")) {
        try { Invoke-Fatura $ctx $path } catch {
            Log "Fatura hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/platform/")) {
        try { Invoke-Platform $ctx $path } catch {
            Log "Platform hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/yedek/")) {
        try { Invoke-Yedek $ctx $path } catch {
            Log "Yedek hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/uyumsuz")) {
        try { Invoke-Uyumsuz $ctx $path } catch {
            Log "Uyumsuzluk hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/bekleyen")) {
        try { Invoke-Bekleyen $ctx $path } catch {
            Log "Bekleyen fiyat hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/bildirim/")) {
        try { Invoke-Bildirim $ctx $path } catch {
            Log "Bildirim hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path.StartsWith("/api/tgo/")) {
        try { Invoke-Tgo $ctx $path } catch {
            Log "Trendyol Go hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/kullanicilar") {
        try { Invoke-Kullanicilar $ctx } catch {
            Log "Kullanici hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/sifrem") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Invoke-Sifrem $ctx } catch {
            Log "Sifre hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/birimler") {
        try {
            $q = [int]("0" + [string]$ctx.Request.QueryString["ind"])
            $res = Get-Units $q
            if ($res) { Send $ctx 200 "application/json; charset=utf-8" $res $true } else { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." } }
        } catch {
            Log "Birimler okunamadi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/yeniden-baslat") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        $u = Yetki-Gerek $ctx "yonetici"
        if (-not $u) { return }
        Log "Yeniden baslatma istendi: $($u.eposta) $(Get-IstemciIp $ctx)"
        SendJson $ctx 200 @{ ok = $true }
        $script:yenidenBaslat = $true
        return
    }
    if ($path -eq "/api/guncelle") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        if (-not (Yetki-Gerek $ctx "yonetici")) { return }
        try {
            $ok = Update-Web
            $script:cache = $null
            SendJson $ctx 200 @{ ok = [bool]$ok; mesaj = $(if ($ok) { "Guncellendi" } else { "Guncellenemedi" }) }
        } catch { SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message } }
        return
    }
    if ($path -eq "/api/terazi") {
        try { Send $ctx 200 "application/json; charset=utf-8" (Get-CLList) $true } catch {
            Log "CL listesi okunamadi: $($_.Exception.Message)"
            SendJson $ctx 503 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/birim") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Add-Unit $ctx } catch {
            Log "Birim eklenemedi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = "Birim eklenemedi: $($_.Exception.Message)" }
        }
        return
    }
    if ($path -eq "/api/icerik") {
        try {
            if ($ctx.Request.HttpMethod -eq "POST") { Set-Icerik $ctx }
            else { Send $ctx 200 "application/json; charset=utf-8" (Get-Icerikler) $true }
        } catch {
            Log "Icerik hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/urun-ad") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Set-UrunAd $ctx }
        catch {
            Log "Urun adi hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/ozel") {
        try {
            if ($ctx.Request.HttpMethod -eq "POST") { Set-Ozel $ctx }
            else {
                $res = Get-Ozel ([int]("0" + [string]$ctx.Request.QueryString["stok"]))
                if ($res) { Send $ctx 200 "application/json; charset=utf-8" $res $true } else { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." } }
            }
        } catch {
            Log "Ozel kod hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/etiket") {
        try {
            if ($ctx.Request.HttpMethod -eq "POST") {
                $u = Yetki-Gerek $ctx "etiket"
                if (-not $u) { return }
                $kopya = [int]("0" + [string]$ctx.Request.QueryString["kopya"])
                if ($kopya -lt 1 -or $kopya -gt 50) { SendJson $ctx 400 @{ ok = $false; error = "Kopya sayisi 1-50 olmali." }; return }
                if ($ctx.Request.ContentLength64 -le 0 -or $ctx.Request.ContentLength64 -gt 2MB) { SendJson $ctx 400 @{ ok = $false; error = "Etiket resmi gecersiz." }; return }
                $buf = New-Object System.IO.MemoryStream
                $ctx.Request.InputStream.CopyTo($buf)
                $png = $buf.ToArray()
                if ($png.Length -lt 8 -or $png[0] -ne 0x89 -or $png[1] -ne 0x50) { SendJson $ctx 400 @{ ok = $false; error = "Etiket resmi PNG degil." }; return }
                $yazici = Print-Label $png $kopya
                Log ("Etiket yazdirildi: {0} kopya, {1} ({2}, {3})" -f $kopya, ([string]$ctx.Request.QueryString["ad"]), $yazici, $u.eposta)
                SendJson $ctx 200 @{ ok = $true; yazici = [string]$yazici; kopya = $kopya }
            } else {
                $q = [int]("0" + [string]$ctx.Request.QueryString["ind"])
                $res = Get-LabelData $q
                if ($res) { Send $ctx 200 "application/json; charset=utf-8" $res $true } else { SendJson $ctx 404 @{ ok = $false; error = "Birim bulunamadi." } }
            }
        } catch {
            Log "Etiket hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/listeler") {
        try { Send $ctx 200 "application/json; charset=utf-8" (Get-Lists) $true } catch {
            Log "Listeler okunamadi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/urun") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Add-Product $ctx } catch {
            Log "Urun eklenemedi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = "Urun eklenemedi: $($_.Exception.Message)" }
        }
        return
    }
    if ($path -eq "/api/fiyat") {
        if ($ctx.Request.HttpMethod -ne "POST") { SendJson $ctx 405 @{ ok = $false; error = "POST gerekli" }; return }
        try { Set-Price $ctx } catch {
            Log "Fiyat degistirilemedi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = "Fiyat degistirilemedi: $($_.Exception.Message)" }
        }
        return
    }
    if ($path -eq "/api/devir") {
        try {
            if ($ctx.Request.HttpMethod -eq "POST") { Invoke-Devir $ctx }
            else {
                $K = [string]$ctx.Request.QueryString["kaynak"]; $H = [string]$ctx.Request.QueryString["hedef"]
                if (-not $K) { Send $ctx 200 "application/json; charset=utf-8" (Get-Donemler) $true }
                elseif ($K -eq $H -or -not (Test-DonemAdi $K) -or -not (Test-DonemAdi $H)) { SendJson $ctx 400 @{ ok = $false; error = "Donem secimi gecersiz." } }
                else { Send $ctx 200 "application/json; charset=utf-8" (Get-DevirOnizle $K $H) $true }
            }
        } catch {
            Log "Devir hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/stok") {
        try {
            if ($ctx.Request.HttpMethod -eq "POST") { Add-StokGiris $ctx }
            else {
                $q = [int]("0" + [string]$ctx.Request.QueryString["stok"])
                if ($q -le 0) {
                    $bi = [int]("0" + [string]$ctx.Request.QueryString["birim"])
                    if ($bi -gt 0) {
                        $c2 = New-Object System.Data.SqlClient.SqlConnection($connStr)
                        try { $c2.Open(); $cm = $c2.CreateCommand(); $cm.CommandText = "SELECT STOKNO FROM dbo.F0101TBLBIRIMLEREX WHERE IND = @b"; [void]$cm.Parameters.AddWithValue("@b", $bi); $v = $cm.ExecuteScalar(); if ($v -and -not ($v -is [DBNull])) { $q = [int]$v } } finally { $c2.Close() }
                    }
                }
                $res = if ($q -gt 0) { Get-StokBilgi $q } else { $null }
                if ($res) { Send $ctx 200 "application/json; charset=utf-8" $res $true } else { SendJson $ctx 404 @{ ok = $false; error = "Urun bulunamadi." } }
            }
        } catch {
            Log "Stok hatasi: $($_.Exception.Message)"
            SendJson $ctx 500 @{ ok = $false; error = [string]$_.Exception.Message }
        }
        return
    }
    if ($path -eq "/api/alanadi") {
        $a = Get-AlanAdi
        if (-not $a) { SendJson $ctx 200 @{ ok = $true; alan = "" }; return }
        if (-not $a.bitis) { SendJson $ctx 200 @{ ok = $true; alan = [string]$a.alan; bitis = ""; kalanGun = -1 }; return }
        $kalan = [int][math]::Floor(($a.bitis.ToUniversalTime() - (Get-Date).ToUniversalTime()).TotalDays)
        SendJson $ctx 200 @{ ok = $true; alan = [string]$a.alan; bitis = $a.bitis.ToString("dd.MM.yyyy"); kalanGun = $kalan }
        return
    }
    if ($path -eq "/api/durum") {
        $sqlOk = $true
        try { [void](Get-ProductsJson) } catch { $sqlOk = $false; $script:lastError = $_.Exception.Message }
        SendJson $ctx 200 @{ ok = $true; sql = [bool]$sqlOk; error = [string]$script:lastError; computer = [string]$env:COMPUTERNAME }
        return
    }
    if ($path -eq "/" -or $path -eq "") { $path = "/index.html" }
    $full = [System.IO.Path]::GetFullPath((Join-Path $web ($path.TrimStart('/') -replace '/', '\')))
    if (-not $full.StartsWith($webFull, [System.StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $full -PathType Leaf)) {
        Send $ctx 404 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("Bulunamadi")) $true
        return
    }
    $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
    $type = if ($types.ContainsKey($ext)) { $types[$ext] } else { "application/octet-stream" }
    $noCache = $ext -in @(".html", ".js", ".css", ".webmanifest")
    Send $ctx 200 $type ([System.IO.File]::ReadAllBytes($full)) $noCache
}

Log "Baslatiliyor"
Update-App
if (-not $env:FG_YENIDEN -and (Get-FileHash -LiteralPath $selfPath).Hash -ne $selfHash) {
    Log "Sunucu dosyasi guncellendi, yeni surumle yeniden baslatiliyor"
    $env:FG_YENIDEN = "1"
    & $selfPath -Port $Port
    exit
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("https://+:$Port/")
try {
    $listener.Start()
} catch {
    Log "Sunucu baslatilamadi: $($_.Exception.Message)"
    exit 1
}
Log "Dinleniyor: https://+:$Port/"

while ($listener.IsListening) {
    $ctx = $null
    try {
        $ar = $listener.BeginGetContext($null, $null)
        while (-not $ar.AsyncWaitHandle.WaitOne(30000)) { Invoke-Periyodik }
        $ctx = $listener.EndGetContext($ar)
        Handle $ctx
        if ($script:yenidenBaslat) { break }
        Invoke-Periyodik
    } catch {
        Log "Istek hatasi: $($_.Exception.Message)"
        if ($ctx) { try { $ctx.Response.Abort() } catch { } }
    }
}

if ($script:yenidenBaslat) {
    Log "Yonetici istegiyle yeniden baslatiliyor"
    try { $listener.Stop() } catch { }
    try { $listener.Close() } catch { }
    Start-Sleep -Milliseconds 500
    $env:FG_YENIDEN = $null
    & $selfPath -Port $Port
    exit
}
