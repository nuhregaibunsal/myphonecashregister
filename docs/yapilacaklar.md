# Yapılacaklar

## Bekleyen
### Dükkanda denenecek (yazıldı)
- [ ] Dönem devri (Stok → Dönem devri): kaynak dönemde SUM(DEPOENVANTER.ENVANTER) > 0 olan ürünler hedef döneme tek devir giriş fişiyle (ALTBELGENO = DEVIR-<kaynak>, ikinci kez engellenir). Şimdilik sadece Önizle denenecek; Devret yılbaşında, Vega yeni dönemi açtıktan ve izin.sql yeniden çalıştırıldıktan sonra.

### Yapılacak
- [x] Kullanıcı girişi ve roller (ilk yönetici kuruldu, giriş çalışıyor): kayıt ol yok, hesapları yönetici açar. PIN kaldırıldı. Roller: Yönetici (her şey) ve Kullanıcı (işaretlenen izinler: fiyat değiştirme, ürün ekleme/düzenleme, stok girişi, etiket, içerik, dönem devri). Yetkiler sunucuda denetlenir. Hesap açma, düzenleme, pasif yapma, şifre sıfırlama, silme; herkes kendi şifresini değiştirebilir.
- [ ] Yapay zekâ ile içerik taslağı: İçerik ekranında "Taslak oluştur". Besin değerleri önce gerçek veri setlerinden: genel ürünler (fındık, leblebi, çekirdek…) için TürKomp (Ulusal Gıda Kompozisyon Veri Tabanı) ve USDA FoodData Central (ücretsiz API, kamu malı); barkodlu markalı ürünler için Open Food Facts. Gemini sadece ürün adını doğru veri seti kaydıyla eşleştirir (ör. "çifte kavrulmuş fındık" → kavrulmuş fındık), içindekiler/alerjen taslağı yazar ve karışımlarda oranlı hesap önerir. Her şey taslak: kullanıcı kontrol edip Kaydet'e basmadan CL'ye/teraziye gitmez; kaynak ekranda yazar. API anahtarları kasada C:\FiyatGor içinde, istekler sunucu üzerinden.
- [ ] Yemeksepeti ve Trendyol entegrasyonu: siparişleri/ürün-fiyat-stok eşitlemesini kasa sunucusu üzerinden yapmak (Trendyol'un açık satıcı API'si var; Yemeksepeti iş ortağı onayı gerektirir). Ekranlar aynı uygulamaya eklenecek, ayrı masaüstü programı gerekmez.
  - [x] Yemeksepeti fiyat eşitleme yazıldı (dükkanda denenecek): Ayarlar → Yemeksepeti → Ürünleri eşleştir / Fiyat farklarını gönder; fiyat değişince eşleşen ürünler kendiliğinden güncellenir; fiyat = dükkan × çarpan × 1,20, 200+ TL 10'a, 50-200 TL 5'e, altı 1'e yuvarlanır.
  - Yemeksepeti durumu: panel partner-app.yemeksepeti.com; Entegrasyon sayfasında Canlı Ortam (Production) + Sandbox Oluştur var (anahtarlar oradan, kasada saklanacak). 758 ürün. Barkod Yemeksepeti'de sabit/değiştirilemez ve Vega ile uyuşmuyor; SKU alanı düzenlenebilir (ör. 1U1JHY). Plan: önce fiyat eşitleme. Eşleştirme ekranı: Yemeksepeti ürünleri isimle Vega birimlerine otomatik önerilir, kullanıcı onaylar; eşleşme kasada dosyada (SKU → Vega birim IND, gerekirse gram çarpanı: 250 g paket ↔ KG fiyat). Fiyat değişince eşleşen Yemeksepeti ürünü SKU ile güncellenir; önce Sandbox'ta denenecek.
  - [x] Trendyol Go fiyat eşitleme yazıldı (anahtarlar gelince denenecek): Ayarlar → Trendyol Go kartı; C:\FiyatGor\trendyol.txt (supplier_id, api_key, api_secret, store_id, zam). Stok gönderilmez.
  - [x] Bekleyen fiyat güncellemeleri: kasadan (Vega programından) değişen fiyatlar Ayarlar'da rozetle listelenir, onaylanınca Yemeksepeti/Trendyol Go'ya gider, istenmeyen yoksayılır (dükkanda denenecek).
  - [x] Büyük fark kilidi (%30 düşüş / %50 artış onaysız gitmez) ve Çarpanlı ürünler listesi + CSV (dükkanda denenecek).
  - [x] Telefona bildirim: kasadan fiyat değişince (eşleşmiş ürünler) 5 dk içinde bildirim; Ayarlar → Bildirimler (dükkanda denenecek).
  - [x] Satışa açma/kapama (Fiyat ekranı ve eşleştirme ekranı), gece yedeği (Ayarlar → Yedekler), bildirim kontrolü 1 dk (dükkanda denenecek; izin.sql tekrar çalıştırılacak).
  - Uber Eats Trendyol Go Market (panel https://partner.tgomarket.com, günlük işler Uber Eats Manager): belgeler developers.tgoapps.com (JS ile açılır, Playwright gerekir). Kimlik: Basic auth (supplierId / API KEY / API SECRET, panelde Hesap Bilgilerim → Entegrasyon Bilgileri), her istekte User-Agent "<satıcıId> - SelfIntegration" (yoksa 403). Fiyat: POST https://api.tgoapis.com/integrator/product/grocery/suppliers/{sellerId}/products/price-and-inventory {items:[{barcode, sellingPrice, quantity?, storeId?}]}, en fazla 1000, aynı gövde 15 dk tekrar edilemez, cevap batchRequestId. Liste: GET .../suppliers/{supplierId}/stores/{storeId}/products?listType=ALL_PRODUCT&page&size=100 (barcode, title, sellingPrice, onSale). Ürünler BARKODLA tanınıyor (Yemeksepeti'deki SKU gibi), eşleştirme yine isimle. STAGE: stageapi.tgoapis.com. Uber geçişi şimdilik Bilecik ve Mersin mağazalarında. Gerekenler: Entegrasyon Bilgileri sayfası ve storeId.
- [x] Fatura (Vega portal, Fatura sekmesi): kasada denendi; taslak, müşteri kaydı ve e-Arşiv gönderme çalıştı. e-Fatura tespiti `alici_pklist_durum` ile (alici_durum sadece "kayıtlı alıcı"). Kayıtlı müşteriler açılır liste. Diyanet faturası XML'den "Faturadan doldur" ile okunup gönderildi. Kalan: e-Fatura gönderme (mükellef müşteri isteyince), "Faturadan doldur" PDF ve fotoğrafla.
- [x] (eski not) Fatura sistemi entegrasyonu (e-Fatura / e-Arşiv): faturalar şu an Vega'nın web portalından kesiliyor. Araştırma: Vega Yazılım GİB izinli özel entegratör (e-Fatura, e-Arşiv, e-İrsaliye); dış programlar için SOAP web servisi var (üçüncü taraf programlar "API bilgisiyle" bağlanıyor, resmi belge açık değil). Bayi yardımcı olamıyor; merkez de bayiye yönlendirebiliyor. Vega programında Satış Faturası ekranı var (belge no A0000001, hiç kullanılmamış) ama e-Arşiv/e-Fatura gönderme menüsü yok (Belgeleme: sadece Muhasebeleştir; Eklentiler boş; bir menü 'sınıf kaydedilmemiş' hatası veriyor) → e-dönüşüm modülü programda kurulu değil, (1) şimdilik geçersiz. Asıl yol (2). Yol sırası: (1) Vega programında fatura menüsü varsa faturayı Vega veritabanına satış faturası olarak yazıp Vega'dan göndermek (stok girişi gibi keşif: önce kaydet-gönderme-sil ya da 1 TL'lik gerçek satışa 11111111111 nihai tüketici faturası); (2) olmazsa uygulamanın Vega fatura sitesini kullanıcı adına açması (site 6-7 yıldır aynı; önce tarayıcı geliştirici araçlarıyla bir fatura kesme kaydı (HAR) alınıp istekler çıkarılacak; site şifresi kasada dosyada; fatura önce önizleme, onaysız gitmez); (3) Vega merkezinden web servis bilgileri. Anahtarlar kasada, istekler sunucu üzerinden.
- [x] Vega ile terazi (CL) fiyat uyumsuzluğu bildirimi (yazıldı, dükkanda denenecek): kasadan (Vega programından) bir terazi ürününün (TRZ-) fiyatı değişip CL Works'teki fiyatı değişmediyse yöneticiye bildirim; bildirimde/ekranda "Bilerek" (bu fark için bir daha sorma) ya da "Unutulmuş" (CL'ye ve terazilere Vega fiyatını gönder) seçeneği.
- [x] Birimler arası fiyat uyumsuzluğu bildirimi (yazıldı, dükkanda denenecek): Vega'da bir ürünün ana birim fiyatı değişip diğer birimleri (paket, koli vb.) eski oranla kaldıysa yöneticiye "bilerek mi?" diye sorulsun; "Bilerek" (sorma) ya da "Unutulmuş" (diğer birimleri ana fiyat / ana çarpan × ağırlık ya da çarpan kuralıyla güncelle).

### Dükkan sahibi elle yapacak
- [ ] CL'de aynı ürün kodlu ve fiyatı farklı ürünlerin temizliği (126 kod, 108'inde fiyat farklı; PLU 1000 ve 9994-9999 gibi kopyalar).

## Tamamlandı
- [x] Fiyat ekranında "Adı düzelt" (izin: ekle): Vega STOKLAR.MALINCINSI, büyük harfe çevrilir, onay sorar, degisiklikler.log URUNAD; CL/terazi adı değişmez. Kasada çalıştı (izin.sql MALINCINSI izniyle yeniden çalıştırıldı)
- [x] Ürünler sekmesinde sıralama: ada göre / en yeni eklenen / en eski eklenen (Vega KARTINACILMATARIHI, eşitte stok IND); tarihli sıralamada tarih satırda görünür (kasada denenecek)
- [x] Kasada denendi, çalışıyor: telefon bildirimi, telefondan sunucuyu yeniden başlatma, bekleyen fiyat güncellemeleri, fiyat sorguda bulunamayan ürüne ＋ Ekle
- [x] Normal kullanıcı hesabı iPhone Safari'de denendi, Ana Ekrana Ekle ile çalışıyor
- [x] ⚖️ Terazi sekmesi: sadece terazi ürünleri; solda CL PLU (1000 altı, aynı koddakiler alt alta), sağda ad ve fiyat; dokununca Fiyat ekranı (dükkanda denenecek)
- [x] Öğretici: normal kullanıcıya ilk girişte (telefon başına bir kez) adım adım tanıtım; sadece yetkili olduğu sekmeler anlatılır; Ayarlar → Hesabım → Öğreticiyi başlat ile herkes tekrar açabilir
- [x] Aramalarda terazi ürünleri (TRZ-) en üstte: tam barkod/PLU/kod eşleşmesi önce, sonra adı aranan kelimeyle başlayan TRZ'ler, diğer TRZ'ler, sonra diğer ürünler
- [x] Cloudflare Access kaldırıldı; giriş uygulamanın kendi e-posta + şifresiyle
- [x] Etiketin kalın/büyük yazılı hali ve Türkiye yazımında Yerli Üretim logosu, dükkanda basıldı
- [x] Stok girişi (📦 Stok sekmesi): adet × çarpan, devir giriş fişi; dükkanda denendi, Vega'da miktar doğru (30 + 24 = 54)
- [x] Mobil uygulama: Cloudflare Tunnel ile https://app.tezgahpanel.com, telefona uygulama olarak yüklendi (docs/cloudflare-kurulum.md). Kalan: C:\FiyatGor\alanadi.txt (bitiş uyarısı), kasa bilgisayarında da uygulama olarak yükleme.
- [x] İçerik gönderimi telefondan paket terazilerine (W30), içerik 1, 3 ve 282 ile birebir doğrulandı
- [x] Okutulan barkod stok kodunda da aranır (Vega gibi)
- [x] Alt menü sekmeleri Ayarlar'dan açılıp kapatılabilir (telefon başına)
- [x] İçerik sekmesinde olmayan kodu yazınca o kodla yeni içerik oluşturma
- [x] Fiyat sorgu ayrı sekme (🔎 Sorgu), sekmeye girince kamera kendiliğinden açılır
- [x] Etiket yazdırma (Sbarco), dükkanda basıldı
- [x] Sabit fiyatlı terazi ürünü ekleme, özel kodlar, fiyat sorgu, birim ekleme, eklerken içerik seçimi: denendi
- [x] İçerik gönderim protokolü (W30) çözüldü
- [x] Telefondan fiyat sorgulama, barkod/terazi etiketi okuma, sepet
- [x] Kasa veritabanından (Vega/UNSALDB) canlı bağlantı
- [x] Telefondan fiyat değiştirme (yetkili kullanıcı, çok birimli ürünlerde tüm birimler)
- [x] Telefondan ürün ekleme (Vega'ya)
- [x] Tailscale ile dükkan dışından erişim
- [x] CL Works terazi protokolü çözüldü (6 yakalama ile doğrulandı)
- [x] Fiyat değişince doğrudan terazilere gönderme (CL "Gönder" gerekmez), test edildi
- [x] Fiyat değişiminde ve gönderimde PLU 1000 ve üstü atlanır
- [x] Aynı ürün kodlu terazi ürünlerini listeleme, fiyat ekranında birlikte değişecekleri gösterme
- [x] Sunucu güncellenince kendini yeniden başlatır
- [x] Ekle ekranı seçim listeleri (izin.sql)
- [x] Terazi ürünü ekleme: Vega + CL + doğrudan teraziye gönderim, denendi
- [x] Mevcut ürünün özel kodlarını Fiyat sekmesinden değiştirme, denendi
- [x] İçerik sekmesi: CL içeriklerini arama, açma, düzenleme, yeni içerik, alerjen listesi, besin değerleri, denendi
