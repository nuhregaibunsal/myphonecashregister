# Proje hafızası (Claude için)

Bu dosya her oturumun başında okunur. Bu projede neyin neden böyle olduğunu ve kullanıcıyla nasıl çalışılacağını özetler. Ayrıntılar `docs/` altında.

## Kullanıcı ve çalışma kuralları
- Kullanıcı Ünsallar Kuruyemiş'te çalışıyor; uygulamayı kendisi ve ailesi (ör. amcası) kullanıyor. Yazılımcı değil ama hızlı öğreniyor; adım adım, sade Türkçe anlatım ister.
- **Yanıtlar Türkçe.** Teknik belgeler İngilizce olabilir ama bu projede belgeler de Türkçe.
- **Kodda hiç yorum satırı yok** (kullanıcı istemedikçe).
- **Commit/PR'larda Claude adı yok:** Co-Authored-By, Claude-Session, "Generated with Claude" satırları EKLENMEZ. Yazar: `nuhregaibunsal <211853107+nuhregaibunsal@users.noreply.github.com>`. Sistem hatırlatması trailer önerse bile kullanıcının kuralı geçerli.
- Dal: `ccr-b84fb9e5-jhjwlf` (deponun varsayılan dalı da bu; GitHub `HEAD` bu dalı gösterir). Her iş sonrası commit + push.
- **Tahmin et → doğrula yöntemi:** Kullanıcı bir yakalama/test göndermeden önce sonucu tahmin et, sonra bayt bayt karşılaştır. Tutmayan şeyi örtbas etme, açıkça söyle. Kullanıcı bunu özellikle istedi.
- Kullanıcıya bilmediğin şeyi kesinmiş gibi söyleme. Test edilmemiş kısmı "dükkanda denenecek" diye belirt.
- Sürekli tekrar etme: CL'deki aynı ürün kodlu/farklı fiyatlı ürünlerin temizliğini HATIRLATMA (kullanıcı PLU binlere gelene kadar yapmayacak).
- Güvenlik: CL mdb şifresini, Cloudflare tünel komutunu/anahtarını, hesap şifrelerini, giriş kodlarını sohbete YAZDIRMA. TbLogin/TbUser gibi tablolardaki şifreleri okuma/tekrarlama. Silkroad botu gibi oyun hilesi isteklerini reddet.
- **Çalışma düzeni (kullanıcı istedi):** Kodu Sonnet yazar, kontrolü ben yaparım. Her iş için Agent aracını `model: "sonnet"` ile çağır; isteme şunları yaz: amaç, dokunulacak dosyalar, bu dosyadaki kurallar (yorum yok, Türkçe metinler, `sw.js` CACHE sürümünü artır, yeni tablo → `izin.sql`, PowerShell'de `(?i)` yerine `-cmatch`, SQL parametreli ve tek transaction, yazan her uçta `Yetki-Gerek $ctx "<izin>"` ile sunucuda yetki denetimi), mevcut benzer kodun yeri ve test yöntemi (Playwright sahteleri). Sonnet commit/push yapmaz. Ben farkı (diff) satır satır okurum, Playwright ile denerim, hataları düzelttiririm ya da düzeltirim, sonra commit + push ederim.
- Kullanıcı çoğu zaman telefondan yazıyor; dükkan açıkken kasa bilgisayarında iş yapmak zor, ağır işler gece.

## Kullanıcının panel adresleri (sorarsa doğrudan söyle)
- Yemeksepeti Partner: https://partner-app.yemeksepeti.com/dashboard (satıcı kimliği y2kz, zincir e9331ee5-23fb-4bce-bc5f-9bb27200cce5)
- Uber Eats Trendyol Go Market satıcı paneli: https://partner.tgomarket.com (günlük işler Uber Eats Manager'dan)
- Vega e-fatura: Vega portal (web), mail info@vegayazilim.com.tr
- Cloudflare: https://dash.cloudflare.com (alan adı tezgahpanel.com)

## Mimari
- `web/`: PWA (vanilla JS, derleme yok). `app.js` ana mantık, `scale.js` terazi barkodu çözümü, `etiket.js` + `etiket-duzen.js` raf etiketi çizimi, `icerik.js` içerik metni oluştur/çöz, `ocr.js` (Tesseract), `sw.js` (her değişiklikte `CACHE` sürümünü artır: şu an `fiyatgor-v58`; sunucu 5xx ya da ağ hatasında sayfa önbellekten açılır, /api/ istekleri önbelleğe alınmaz).
- `canli/sunucu.ps1`: Kasa bilgisayarında (Windows, `C:\FiyatGor`) zamanlanmış görev `FiyatGor` olarak çalışan PowerShell HttpListener HTTPS sunucusu, port 8443, kendinden imzalı sertifika. Açılışta GitHub `HEAD.zip`'ten kendini günceller; `sunucu.ps1` değiştiyse kendini yeni sürümle yeniden başlatır. `/api/guncelle` sadece web + ps1 kopyalar.
  - Yeniden başlatma komutu (yönetici PowerShell): `Stop-ScheduledTask FiyatGor; Start-ScheduledTask FiyatGor`
- `canli/cl-yaz.ps1`, `cl-terazi-gonder.ps1`: 32-bit yardımcılar (Jet OLEDB 32-bit). Sunucu `SysWOW64\powershell.exe` ile çağırır; şifre `FG_CLPW` ortam değişkeni ile geçer (dosya: `C:\FiyatGor\clpw.txt`). CL mdb yolu `C:\FiyatGor\cl.txt` (Masaüstü `düzeltme.mdb`).
- `canli/izin.sql`: SQL Server izinleri (Windows hesabı `DESKTOP-230C94K\User`). Yeni özellik yeni tabloya dokunuyorsa buraya ekle ve kullanıcıya SSMS'te tekrar çalıştırmasını söyle.
- Diğer `C:\FiyatGor` dosyaları: `pin` (eski PIN hash; artık sadece ilk yönetici kurulumunda bir kez sorulur), `kullanicilar.json` (kullanıcılar, PBKDF2-SHA256 120000 tur), `oturumlar.json` (oturum belirteçlerinin SHA256 özeti), `alanadi.txt` (tezgahpanel.com, bitiş uyarısı için), `paket-terazi.txt` (opsiyonel), `donem.txt` (opsiyonel stok dönemi), `yazici.txt` (opsiyonel etiket yazıcısı), `yemeksepeti.txt` (Yemeksepeti API: client_id, client_secret, chain_id, vendor_id=y2kz, ortam canli/sandbox, zam=20, yuvarla=200:10,50:5,0:1; kullanıcı kendisi yazar, sohbete yazılmaz), `yemeksepeti-eslesme.json` (YS SKU → Vega birim IND + çarpan, `_yok` listesi), `trendyol.txt` (Trendyol Go: supplier_id, api_key, api_secret, store_id, ortam canli/stage, zam, yuvarla), `trendyol-eslesme.json` (barkod → Vega birim + çarpan), `degisiklikler.log`, `sunucu.log`.
- Erişim: Tailscale `https://100.70.71.9:8443` ve Cloudflare Tunnel `https://app.tezgahpanel.com` (alan adı Cloudflare'de, otomatik yenileme KAPALI; tünel kasa bilgisayarında hizmet; ayrıntı `docs/cloudflare-kurulum.md`). Cloudflare Access kaldırıldı (kullanıcı sildi), koruma uygulamanın kendi girişi: `/api/urunler` dahil tüm /api uçları oturum ister (sadece ben/giris/cikis/kurulum açık). Tünelden gelen istek loopback görünür; gerçek IP `Get-IstemciIp` ile `CF-Connecting-IP`'den (sadece loopback'ten gelirse) alınır. Kilit: e-posta başına 5, IP başına 20 hata / 10 dk. Telefona ve kasaya PWA olarak yüklendi, çalışıyor.
- Bağlantı hatası kartı (`#baglanti`): syncLive hatayı sınıflar (ağ, zaman aşımı, 5xx, 503 JSON = SQL, HTML = Access oturumu) ve 20 sn'de bir yeniden dener.
- Test: Windows/PowerShell burada çalıştırılamaz. Web kısmı Playwright + `python3 -m http.server` + `page.route('**/api/**')` sahteleriyle denenir (serviceWorkers:'block'). Kamera için `--use-file-for-fake-video-capture` ile y4m barkod videosu.

## Vega (FasterPOS/VegaWin, SQL Server `UNSALDB`, SQL 2008+ sözdizimi çalışıyor)
- Ürün: `F0101TBLSTOKLAR` (IND, MALINCINSI, STOKKODU, ANABIRIM, KDVGRUBU, ALISFIYATI, ALISKDVORANI, KOD1..KOD21 nvarchar). Birim: `F0101TBLBIRIMLEREX` (IND, STOKNO, BIRIMADI, BARCODE, BARCODESTD, SATISFIYATI1, ESKIFIYAT1, FIYATDEGISMETARIHI1, AGIRLIK, CARPAN, KDV, KDVDAHIL, VARSAYILAN, ANABIRIM).
- Terazi ürünleri: STOKKODU `TRZ-<n>`, ana birim barkodu 5 haneli n, BARCODESTD 5 (gramaj). n = CL ItemCode. Sabit fiyatlı: birim ADET, barkod `28` + n(5) + `00001` + EAN kontrol (TRZ-430 → 2800430000018), CL tipi 2 (Adet).
- Fiyat değişimi: SATISFIYATI1=yeni, ESKIFIYAT1=eski, FIYATDEGISMETARIHI1=şimdi; çok birimli ürünlerde tüm birimler (fiyat = ana fiyat / ana çarpan × ağırlık; ağırlık varsa ağırlık, yoksa çarpan).
- Bazı ürünlerde barkod STOKKODU'nda; arama barkod sonra stok kodu.
- KDV grupları: 1 Muhtelif %1, 100 Kuruyemiş %1, 101 Baharat %10, 102 Meşrubat %10, 103 Kozmetik %20, 104 Poşet %20.
- Özel kodlar = STOKLAR.KODn, listeler `F0101TBLSTOKKODTAN` (IND, KOD, CATEGORY=n). Eşleme: KOD1 Tür (terazide "Terazilikler"), KOD2 Sınıf, KOD3 Grup, KOD4 4-ÖK, KOD5 5-ÖK, KOD6 Sezon/Yıl = **kayıt no** (bizimki TR-41-K-033887, üretim yeri TURKIYE ise varsayılan), KOD7 Marka (eskiden STT), KOD8 Model (kullanılmıyor), KOD9 Renk, KOD10 Beden/No = **üretim yeri** (TURKIYE → etikette Yerli Üretim logosu).
- Stok girişi (Hızlı Stok Tanımlama Ctrl+N) = devir giriş fişi, dönem tabloları `F0101D0007...` (en büyük D numarası güncel dönem): `TBLDEVGIRBASLIK` (BELGENO `A`+7 hane, BELGETIPI 90, TUTAR = ara toplam × (1+ALISKDVORANI/100), ARATOPLAM, FIRMANO 2, OZELKOD1/2 MERKEZ, USERNO 100, HAREKETDEPOSU 1, UID {GUID}), `TBLDEVGIRHAREKET` (EVRAKNO=başlık IND, MIKTAR, BIRIMEX=ana birim, KDV=ALISKDVORANI, AFIYATI=ALISFIYATI, FIYATI=satış/(1+birim KDV), GK=rastgele int), `TBLSTOKHAREKETLERI` (EVRAKNO=belge no, IZAHAT '90', GIREN, BELGENO=başlık, LN=hareket, SIRALAMATARIHIEX = OADate), `TBLDEPOENVANTER` (ENVANTER, BELGEIND, HAREKETIND). Kalan = SUM(DEPOENVANTER.ENVANTER). STOKLAR.KALAN kullanılmıyor. Tetikleyici yok. Vega boş başlıklar da açıyor; biz açmıyoruz.
- Etiket tasarımı: Vega FastReport `D:\VegaONE\Bin\Design\Etiket\Yerli Üretim Dizayn.frf`.

## CL Works Pro (CAS terazi, Access mdb)
- `TbPLU` (DeptNo, PluNo, PluType 1 Ağırlık/2 Adet/3 Parça, Name1, UnitPrice, ItemCode, IngredientNo, SellByDate, UseFixedPrice, UnitWeight, SendFlag, WorkFlag). Aynı ItemCode'lu birden çok PLU olabilir (tuzlu/tuzsuz) ve birlikte değişir. PLU ≥ 1000 kopyalar: fiyat değişiminde ve gönderimde atlanır, listede gizlenir.
- `TbIngredient` (Code, IngText): içerik metni, `~2` kelimeyi kalın yapar. Bizim biçim: `~2İçindekiler: …` / kayıt no / `~2Alerjen ~2Uyarısı: ~2…` / `~2Enerji ve ~2Besin ~2Öğeleri 100 gr için` / besin satırları (boşlar yazılmaz).
- `TbScale`: 192.168.1.153 Paket Yeni, .201 Kuruyemiş, .202 Orta, .203 Yaş Yemiş, .204 Terazi Paket İçin, .205 Leblebi, .206 Baharat. Port 20304. Paket terazileri .153 ve .204.
- Protokol (`docs/terazi-protokolu.md`): PLU `W02A<plu 5 hex>,<dept 2>L<uzunluk 4 hex>:` + `F=id.tip,len:değer` alanları + XOR; cevap `W02:O01`. İçerik `W30F01,<kod 4 hex>L<3 hex>:X=00.D=<3 hex>.<metin cp1254, \n>` + XOR; cevap `W30:O0001`. Windows-1254. Hepsi yakalamalarla bayt bayt doğrulandı.

## Etiket yazıcısı
- Sbarco T4De+ 203 dpi, Windows'ta "Barkod Yazıcı" (USB001). Etiket 38 × 98,8 mm. Telefonda canvas'a çizilir (Archivo Black / Tinos / Arimo, `web/vendor/etiket`), PNG sunucuya gider, `PrintDocument` ile basılır. Yerleşim `web/etiket-duzen.js` (FR birimi: mm = fr/3.6, y'den 1.75 mm kayma). T.E.T.T = baskı günü + 366. Kullanıcı son hali onayladı.

## PowerShell tuzakları
- `Sort-Object`/`Select-Object` gibi cmdlet çıktıları PSObject sarılı olur; `$ser.Serialize` bunlarda "PSParameterizedProperty" hatası verir. JSON'a girecek veriyi pipeline'dan değil düz döngü / ArrayList.Add ile kur.
- Türkçe Windows'ta `(?i)` regex ile büyük `I` eşleşmez (ı/İ). İsimlerde `-cmatch` veya tam harf kullan.
- raw.githubusercontent.com birkaç dakika önbellekler; acil düzeltmede commit hash'li URL ver.
- Yeni sunucu kodu ilk yeniden başlatmada iner, ikinci açılışta çalışırdı; artık kendini yeniden başlatıyor.

## Durum
- Bitenler ve bekleyenler: `docs/yapilacaklar.md` (her işten sonra güncelle).
- Stok sekmesi (devir giriş fişi) dükkanda denendi: Çörek Otu Yağı'na 2 × 12 = 24 adet girildi (fiş A0000006), 4 tablo Vega'nın kayıtlarıyla birebir; sadece FIYATI 7-8. ondalık yuvarlaması düzeltildi (Vega keser). Vega'da kalan 54 olarak doğrulandı, iş bitti.
- Dönem devri yazıldı (Stok sekmesi → Dönem devri, /api/devir): kaynak dönem kalanları (SUM ENVANTER > 0) hedef döneme tek fişle; işaret BASLIK.ALTBELGENO = 'DEVIR-<kaynak>' ile ikinci kez engellenir. Sadece önizleme denendi; gerçek devir yılbaşında.
- Kullanıcı girişi çalışıyor (yönetici ve normal kullanıcı iPhone'da denendi): kayıt ol yok, hesapları yönetici açar (Ayarlar → Kullanıcılar). PIN kaldırıldı. Giriş e-posta + şifre, çerez `fg_oturum` (HttpOnly, Secure, 30 gün). Roller: `yonetici` (her şey + kullanıcı yönetimi + güncelleme) ve `kullanici` (işaretlenen izinler: fiyat, ekle, stok, etiket, icerik, devir). Okuma uçları için de oturum gerekir. Hiç yönetici yoksa açılışta "İlk yönetici" formu çıkar (`/api/kurulum`, eski PIN ile). 10 dakikada 5 hatalı girişte 5 dakika kilit.
- Terazi sekmesi (`renderTerazi` app.js): Vega TRZ ürünleri + `loadCL` PLU'ları (kod = ItemCode, PLU < 1000), TRZ kodu bu sekmede gösterilmez; dokununca `switchTab("fiyat")` + `selectForPrice`.
- Öğretici (`ogrBaslat` app.js): kullanici rolüne ilk girişte otomatik, anahtar `ogretici:<eposta>`; adımlar görünür sekmelere göre kurulur.
- Yemeksepeti fiyat eşitleme yazıldı (dükkanda denenecek): Partner API Catalog (OAuth client_credentials, `GET/PUT /v2/chains/{chain}/vendors/{vendor}/catalog`, sadece SKU ile, async). Eşleştirme Ayarlar → Yemeksepeti (yönetici), öneri JS'te isim benzerliği; hedef = Vega fiyatı × çarpan × (1+zam/100), eşik/adımla yuvarlanır (`Ys-Hedef` / `ysGidecek`). Fiyat değişince `Set-Price` sonunda `Push-YsFiyat` (hata Vega'yı bozmaz, `ysMesaj`). Sandbox'ta doğrulandı: token 200 {access_token, expires_in 7200, token_type}; GET catalog ürünlerinde `title` metin, `price` metin ("10.000"), `active` bool, `is_sold_by_weight`, her ürün ~21 KB (150 dil çevirisi, locale küçültmüyor) → page_size 100; PUT 202 {job_id, QUEUED}, fiyat birkaç saniyede değişti; bilinmeyen SKU da 202 döner (hata sadece webhook/panelde); jobs/{id} fiyat işleri için 404.
- Trendyol Go fiyat eşitleme yazıldı, anahtarlar bekleniyor (Entegrasyon Bilgileri sadece hesap sahibinde görünüyor): `/api/tgo/*`, Basic auth + User-Agent "<supplierId> - SelfIntegration", barkodla, sadece barcode+sellingPrice (quantity asla). Satıcı ID 6735053. store_id boşsa `Get-TgoStoreOto` `GET /integrator/store/grocery/suppliers/{id}/store-listing` ile ilk marketin id'sini bulur (Uber'e geçmiş mağazalarda 404; o zaman elle). Web'de eşleştirme/fark ekranları platform tanımıyla (`ys`/`tgo`, `P`) ortak. `Set-Price` sonunda `Push-YsFiyat` ve `Push-TgoFiyat` bağımsız.
- Bekleyen fiyat güncellemeleri (kasadan Vega'da değişen fiyatlar): eşleşme kayıtlarında `sonFiyat` (platformdaki son bilinen fiyat; eşleştirmede katalogdan/istemciden, katalog çekilince ve her gönderimde güncellenir) ve `yoksay`. `GET /api/bekleyen` sadece SQL (Vega fiyatı → hedef ≠ sonFiyat), `POST /api/bekleyen/gonder|yoksay` (yönetici). Web: Ayarlar'da kart + alt menü rozeti, 5 dk'da bir yenilenir.
- Büyük fark kilidi: `Test-Supheli` (yeni < eski×0,7 ya da > eski×1,5, eski = sonFiyat / platform fiyatı). Otomatik gönderimde şüpheliler gitmez (bekleyenlere düşer); listelerde kırmızı ve seçilmemiş gelir, elle seçilirse gider. Sebep: Trendyol Go tartılı ürünlerde fiyatı bazen 1 kg bazen 250 g sayıyor, kendi kendine değişebiliyor (tava kabağı 250 g fiyatına satıldı). Çarpanı 1 olmayan eşleşmeler: `GET /api/ys|tgo/carpanli`, kartlarda "Çarpanlı ürünler" + CSV.
- Sıradaki: Yemeksepeti/Trendyol siparişleri, fatura sistemi (e-Fatura/e-Arşiv) entegrasyonu, yapay zekâ içerik taslağı (değerler TürKomp / USDA FoodData Central / Open Food Facts'ten, Gemini sadece eşleştirme ve metin; sadece taslak, anahtarlar kasada).
- Commit geçmişindeki eski Claude satırları temizlendi ve kullanıcı onayıyla force push edildi.
