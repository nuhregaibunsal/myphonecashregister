# Fatura (Vega portal) entegrasyonu – tasarım ve kullanıcının anlattığı süreç

Durum: tasarım aşaması. Kod yok. Sıradaki adım: kullanıcıdan HAR kayıtları (aşağıda).

## Hedef (kullanıcının isteği)
- Uygulamada **kayıtlı müşteriler**: müşteri seçilince o müşterinin **kayıtlı ürünleri** gelir.
- Kayıtlı üründen birkaç satır seçilir/yazılır; her satır için **toplam tutar** girilir (kuruyemişte birim fiyat değiştiği için birim fiyat KAYDEDİLMEZ; toplamdan hesaplanır).
- **KDV dahil / hariç** seçimi.
- **Gönder** → fatura Vega portalında kesilir. Kasada pencere açılmaz; sunucu arka planda portalla konuşur. Önce önizleme, onaysız gitmez. Portal şifresi kasada dosyada (sohbete yazılmaz).
- Müşteri bilgisi: GİB'den gelen bilgi ile müşterinin verdiği farklı olabilir (ör. Diyanet ünvanı); **müşterinin verdiği esas alınır** → kayıtlı müşteri bilgisi uygulamada saklanır ve portalda gelenin yerine yazılır.

## Kullanıcının elle yaptığı süreç
1. https://portal.vegayazilim.com.tr/Login → vergi no + şifre → Giriş.
2. https://portal.vegayazilim.com.tr/HizliBelge/BelgeOlustur → arama kutusuna alıcının VKN/TCKN → "Hızlı belge oluştur".
3. Alıcı e-Fatura mükellefi değilse **e-Arşiv**: https://portal.vegayazilim.com.tr/EArsiv/FaturaOlustur
   - Fatura XSLT: `EARSIV - EARSIV`
   - Fatura Seri: `UAF`
4. Alıcı e-Fatura mükellefiyse **e-Fatura**: https://portal.vegayazilim.com.tr/EFatura/FaturaOlustur
   - Fatura XSLT: `EFATURA-EFATURA`
   - Fatura Seri: `UEF`
   - Bilgiler çoğu zaman GİB'den doğru gelir, yine kontrol edilir.
5. Alıcı bilgileri (GİB'den gelmezse/yanlışsa elle): Vergi Dairesi, T.C. No / VKN, Ünvan (şahıs ise alttaki Ad / Soyad), varsa telefon, faks, şehir, bina adı, posta kodu, bina no, kapı no, e-posta (her biri ayrı kutu). **Mahalle ile İlçe aynı kutuya**, **Cadde ile Sokak aynı kutuya** yazılır; yoksa boş.
6. Mal/Hizmet satırları (her satır):
   - Hizmet Kodu: `1`
   - Hizmet Adı: `Kuruyemiş` (ya da ürün adı)
   - Satır No: 1, 2, ...
   - Birim: genelde `kg`; duruma göre `adet` / `paket`
   - Miktar: genelde tam sayı
   - Birim Fiyatı: toplam tutardan otomatik hesaplanır
   - Mal/Hizmet Tutarı: birim fiyatın virgülden sonra 2 basamağı alınmış hali (portal hesaplar)
   - İskonto: 0, İskonto Oranı %: 0
   - KDV Oranı %: neredeyse her zaman `1`
   - KDV Tutarı: toplam tutardan hesaplanır
   - **Toplam Tutar: müşteriden tahsil edilen son fiyat (kullanıcı bunu yazar, diğerleri bundan hesaplanır)**
   - Satır eklemek için "Satır Ekle"; en son sağ alttaki **Gönder**.
7. Muhasebeci faturaları doğrudan Vega portalından görüyor (Vega programındaki Muhasebeleştir kullanılmıyor; programda e-Dönüşüm modülü yok).

## Gereken HAR kayıtları (kullanıcıdan)
Chrome, F12 → Network → "Preserve log" işaretli. Kaydı **girişten sonra** başlat (şifre dosyaya girmesin). Bitince Network panelindeki aşağı ok (Export HAR) ile indir, **siteden çıkış yap** (oturum anahtarı geçersiz olsun), dosyayı gönder. Her ekranın fotoğrafı da çekilsin.
1. **e-Arşiv taslak:** HizliBelge'de TCKN ara → e-Arşiv formu → bilgileri ve 2 satır doldur → **Taslak olarak kaydet** (varsa) → mümkünse taslağı sil.
2. **e-Fatura:** kullanıcı kendine ya da bir kuruma deneme e-Fatura kesemez; ilk gerçek e-Fatura müşterisinde kayıt açıkken normal şekilde **Gönder** (hem form hem gönderme adımı bu kayıttan öğrenilecek). e-Arşiv taslağı kullanıcının kendi TCKN'siyle yapılacak (gönderilmez, taslak silinir). Uygulamada önce e-Arşiv, e-Fatura bu kayıttan sonra.
3. İlk gerçek faturada kayıt açıkken **Gönder** (son adım için).
4. Girişte SMS/captcha var mı not edilsin.

## Gözlemler (ekran görüntülerinden)
- **Giriş sayfasında Cloudflare Turnstile doğrulaması var** ("Başarılı" kutusu). Sunucudan tarayıcısız giriş büyük ihtimalle engellenir. Seçenekler: (a) kullanıcının tarayıcıdan aldığı oturum çerezini kasaya koymak (ömrü HAR'dan görülecek), (b) kasada görünmez (headless) tarayıcı, (c) Vega API/web servis.
- HizliBelge'de VKN/TCKN yazılınca "...nolu vkn/tckn için belge oluştur" çıkar; GİB e-Fatura listesinde yoksa "Belge E-Arşiv Fatura olarak düzenlenecek" onayı (Evet).
- e-Arşiv formu alanları: ETTN (otomatik GUID), Özelleştirme TR1.2, Fatura XSLT, Gönderen Şube, Tarih, Saat, Seri No, Seri (UAF), Senaryo E-Arşiv, Fatura Tipi SATIS, E-arşiv Tipi Normal, Gönderim Şekli Elektronik, Para Birimi TL, Kur 1. Alıcı: Vergi D., VKN/TCKN, Unvan, Ad/Soyad, Tel/Fax, Ülke/Şehir, Mah. İlçe / Cad. Sok., Bina Adı / Posta Kodu, Bina No / Kapı No, E-posta, "E-arşiv faturası e-posta olarak iletilsin". Satır: Hizmet Kodu, Hizmet Adı, Satır Not, Birim, Miktar, Birim Fiyat, Mal/Hizmet Tutarı, İskonto, KDV Oranı, KDV Tutarı, Toplam Tutar (başlıkta kutu = toplamdan hesapla?). Altta Önizleme ve Gönder.
- Kullanıcı kendine gerçek bir e-Arşiv faturası kesti (taslak değil) ve e-Fatura için de kayıt aldı; HAR'lar ~30 MB, yükleme sınırı yüzünden zip'lenip gönderilecek.

## Sunucu tasarım notları (kayıtlar gelince)
- Portal oturumu: login isteği (form/cookie) → çerezli HttpWebRequest; CSRF token varsa sayfadan çekilir.
- Taslak oluşturma isteğinin gövdesi HAR'dan birebir çıkarılacak; tutarlar toplamdan geri hesaplanır (KDV dahil: matrah = toplam / (1+kdv/100), birim = matrah / miktar).
- Uygulama verisi: `C:\FiyatGor\fatura-musteriler.json` (müşteri bilgisi + kayıtlı ürün satırları: ad, birim, kdv; fiyat yok), `fatura-portal.txt` (vergi no + şifre, kullanıcı yazar).

## HAR bulguları (30.11.2026, kullanıcının kendine kestiği gerçek e-Arşiv ve e-Fatura kaydı; kayıt girişten sonra başlatıldı, şifre yok; Chrome HAR'da çerezler yok)
Akış (hepsi aynı oturum çereziyle, CSRF/anti-forgery alanı YOK):
1. `POST /Servisler/AliciSorgula` JSON `{"vkn":"<VKN/TCKN>"}` → `{alici_durum, alici_pklist_durum, alici_bilgileri:{vkn_tckn, unvan, adi, soyadi, ulke, sehir, ilce, cadde_sokak, posta_kodu, tel, fax, eposta, web_site, vergi_dairesi, bina_adi, bina_no, kapi_no, ...}, alici_pklist, alici_type}`. `alici_durum` sadece "portalda kayıtlı alıcı" anlamında (daha önce fatura kesilen TC için de true); e-Fatura göstergesi `alici_pklist_durum` (posta kutusu var mı): false → e-Arşiv.
2. `POST /HizliBelge/BelgeOlustur` urlencoded `Type=EARSIVSATIS&input-0=&secilenVKN=<vkn>` → 302 `/EArsiv/FaturaOlustur` (e-Fatura için Type farklı; HAR'da bak).
3. `GET /EArsiv/FaturaOlustur` (HTML ~440 KB): ETTN (GUID), `fatura_id`, `sablon_id` buradan gelir. Yardımcı: `GET /Servisler/Get_Stoklar`, `POST /Servisler/FaturaTipleri`, `POST /Servisler/MuteselsilKontrol`, `POST /Servisler/KDVOranKontrol`, e-Fatura'da `POST /Servisler/PkListesi` (alıcı posta kutusu).
4. **Kaydet/gönder:** `POST /EArsiv/FaturaOlustur` (e-Fatura: `/EFatura/FaturaOlustur`) `multipart/form-data`, ~230 alan. **`stype=send` → gönderir** (302 `/EArsiv/FaturaListesi`); **`stype=submit` → sadece kaydeder** (e-Fatura'da 302 `/EFatura/FaturaTaslak?message=Fatura kaydedildi ancak gönderimi manuel yapmalısınız!`).

Alanlar (ondalık virgül, Türkçe biçim):
- baslik: `ettn` (GUID), `fatura_id` (2), `sablon_id` (e-Arşiv 10204, e-Fatura 10203), `sube_id` boş, `fatura_tarihi` " dd.MM.yyyy", `fatura_saati` " HH:mm", `fatura_seri_no` boş, `fatura_seri` UAF/UEF, `senaryo` EARSIVFATURA / TEMELFATURA, `fatura_tipi` SATIS, `earsiv_tipi` NORMAL, `gonderim_sekli` ELEKTRONIK (ikisi sadece e-Arşiv), `pb` TRY, `kurtipselect` ALIS, `kur` "1,0000", siparis/fis/okc alanları boş (`fis_saati` 00:00), `not`; e-Fatura'da `pk_alias`.
- ihracat.*: boş, `ihracat.id`=EXPORT.
- alici: `vergi_dairesi, vkn_tckn, unvan, adi, soyadi, tel, fax` (fax iki kez: değer + "true" = e-posta gönderimi kutusu olabilir; doğrula), `ulke` tr, `sehir`, `ilce` (Mah.+İlçe), `cadde_sokak`, `bina_adi`, `posta_kodu`, `bina_no`, `kapi_no`, `eposta`, `web_site`; e-Fatura'da `alici.pk` (PkListesi'nden urn:mail:...).
- detay[i]: `mal_hizmet_kodu` (1,2,...), `mal_hizmet`, `not`, `birim` (UBL kodu: kg=KGM, adet=C62; paket kodu bulunacak), `miktar`, `birim_fiyat` (8 ondalık), `tutar` (2), `iskonto_orani` 0, `iskonto_tutar` 0,00, `kdv_matrah`, `kdv_oran` 1, `kdv_tutar`, `detay_vergiler.*` (damga V1047, damga_5035 V1048, oiv V4080, oiv_5035 V4081, bsmv V9021, rusum V9944, gv_stopaj V0003, otv1 V0071, otv2 V9077, otv3 V0073, otv3a V0075, otv3b V0076, otv3c V0077, otv4 V0074, kv_stopaj V0011, konaklama V0059; hepsi oran 0 tutar 0,00, ötv'lerde matrah 0), `toplam_tutar` (kullanıcının girdiği), `navlun`/`sigorta` 0,00, ihracat alanları boş.
- iban.iban boş, iban.para_birimi TRY; total.*: tutar, iskonto, kdv_matrahi, hesaplanan_kdv, kdv_tutar_1/8/10/18/20, vergiler_* 0,00, vergiler_dahil_net_tutar, toplam_masraf 0,00, odenecek_tutar.
- Hesap (doğrulandı): toplam 100, KDV %1 → matrah = 100/1,01 = 99,0099 → tutar 99,01, kdv 0,99, birim fiyat = matrah/miktar (2 kg → 49,50495000). Satırlar toplanır: total.tutar = Σtutar, hesaplanan_kdv = Σkdv, net = Σtoplam.

## Açık konu: giriş
- `/Login` sayfasında Cloudflare Turnstile var; giriş isteği HAR'da yok (bilinçli). Sunucudan tarayıcısız giriş muhtemelen engellenir.
- Seçenekler: (1) kasada görünmez tarayıcı (Edge WebView2 / headless Chromium) ile giriş ve çerezi alma, (2) kullanıcının tarayıcıdaki oturum çerezini uygulamaya bir kez girmesi (ömrü bilinmiyor), (3) Vega API. Sonraki adım: oturum ömrünü öğrenmek (kullanıcı portalda giriş yapıp ne kadar süre çıkış yapılmadan kalabildiğine bakacak) ve login formunun alanlarını görmek (portal.vegayazilim.com.tr bu ortamın izin listesinde yok).

## İkinci HAR seti (04.12.2026): gerçek e-Fatura gönderimi + e-Arşiv gönderimi + e-Fatura taslak
- **e-Fatura gönderimi doğrulandı:** `POST /HizliBelge/BelgeOlustur` `Type=EFATURATEMEL&input-0=&secilenVKN=<vkn>` → `/EFatura/FaturaOlustur` → `POST /EFatura/FaturaOlustur` multipart, `stype=send`, `senaryo=TEMELFATURA`, `sablon_id=10203`, `fatura_seri=UEF`, `alici.pk=urn:mail:...` (PkListesi'nden), `baslik.pk_alias` boş, `fatura_id=2` → 302 `/EFatura/GidenFaturalar`. Yani taslak (`stype=submit`) ile gönderim (`stype=send`) aynı istek; ayrı bir "taslağı gönder" isteği gerekmiyor.
- `POST /Servisler/Get_Cari` JSON `{"type":"HizliBelge","search":"<metin>"}` → `[{unvan, vkntckn}]`: portalın kendi cari listesinde arama (HizliBelge arama kutusu). Uygulamadaki "kayıtlı müşteri" için portal carisi de kullanılabilir ama müşterinin verdiği bilgi esas (bizim kayıt öncelikli).
- `POST /Servisler/PkListesi` `{"vkn":...}` → `{"alici_pklist":[...]}` (e-Fatura alıcı posta kutusu).
- e-Arşiv gönderimi ilk setteki ile aynı (`stype=send` → `/EArsiv/FaturaListesi`).
- Kalan tek konu: giriş (Turnstile). Plan: kasada görünmez Edge/Chromium ile giriş, çerezi sunucuya al; oturum düşünce yeniden. Telefondan "Fatura kes" → oturum yoksa sunucu kendisi giriş yapar. Turnstile görünmez tarayıcıyı geçirmezse yedek: kullanıcı ara ara tarayıcıdan giriş yapıp oturumu verir.
