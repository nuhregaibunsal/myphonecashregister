(function () {
  const $ = id => document.getElementById(id);
  const tl = n => (Number(n) || 0).toLocaleString("tr-TR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " ₺";
  const kgFmt = n => (Number(n) || 0).toLocaleString("tr-TR", { maximumFractionDigits: 3 });
  const lower = s => String(s || "").toLocaleLowerCase("tr-TR");

  const store = {
    get(key, def) {
      try { const v = localStorage.getItem(key); return v == null ? def : JSON.parse(v); } catch (e) { return def; }
    },
    set(key, val) {
      try { localStorage.setItem(key, JSON.stringify(val)); return true; } catch (e) { return false; }
    }
  };

  const DB_NAME = "fiyatgor";
  function idb() {
    return new Promise((res, rej) => {
      const r = indexedDB.open(DB_NAME, 1);
      r.onupgradeneeded = () => r.result.createObjectStore("kv");
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
  }
  async function idbGet(key) {
    const db = await idb();
    return new Promise((res, rej) => {
      const r = db.transaction("kv").objectStore("kv").get(key);
      r.onsuccess = () => res(r.result);
      r.onerror = () => rej(r.error);
    });
  }
  async function idbSet(key, val) {
    const db = await idb();
    return new Promise((res, rej) => {
      const tx = db.transaction("kv", "readwrite");
      tx.objectStore("kv").put(val, key);
      tx.oncomplete = () => res();
      tx.onerror = () => rej(tx.error);
    });
  }

  let products = [];
  let byBarcode = new Map();
  let byStokKodu = new Map();
  let meta = { updated: null, source: "" };
  let settings = Object.assign({}, Scale.DEFAULTS, store.get("scaleSettings", {}));
  if (settings.unknownScale === "price") settings.unknownScale = "ocr";
  const round2 = n => Math.round((Number(n) || 0) * 100) / 100;
  let busy = false;
  let basket = store.get("basket", []);

  function index() {
    byBarcode = new Map();
    byStokKodu = new Map();
    products.forEach(p => {
      String(p.barkod || "").split(/[;,|\s]+/).map(Scale.normCode).filter(Boolean).forEach(b => byBarcode.set(b, p));
      const k = String(p.kod || "").trim();
      if (/^\d{6,14}$/.test(k) && !byStokKodu.has(k)) byStokKodu.set(k, p);
    });
  }

  async function loadProducts() {
    try {
      const data = await idbGet("products");
      if (data) { products = data.products || []; meta = data.meta || meta; }
    } catch (e) { }
    index();
    renderInfo();
  }

  async function saveProducts() {
    await idbSet("products", { products, meta });
    try { if (navigator.storage && navigator.storage.persist) await navigator.storage.persist(); } catch (e) { }
    index();
    renderInfo();
  }

  let live = false, liveTimer = null;

  let baglantiHata = null, liveHazir = false, tekrarTimer = null;
  const canliOrtam = () => /^https?:$/.test(location.protocol) && !/github\.io$/i.test(location.hostname);

  function hataSinifla(h) {
    const kod = h && h.kod ? " · kod " + h.kod : "";
    if (h.tip === "oturum") return { baslik: "Oturumun süresi dolmuş", aciklama: "Sayfayı yenileyip e-posta koduyla yeniden giriş yap.", dugme: "Yeniden giriş", alt: "" };
    if (h.tip === "zaman") return { baslik: "Kasa bilgisayarı yanıt vermiyor", aciklama: "Bilgisayar meşgul ya da çok yavaş. Birazdan kendiliğinden tekrar denenecek.", alt: "zaman aşımı" };
    if (h.tip === "ag") return navigator.onLine === false
      ? { baslik: "İnternet bağlantısı yok", aciklama: "Telefonun Wi-Fi ya da mobil verisini kontrol et.", alt: "çevrimdışı" }
      : { baslik: "Kasa bilgisayarına ulaşılamıyor", aciklama: "Bilgisayar kapalı, internetten kopmuş ya da sunucu çalışmıyor olabilir.", alt: "ağ hatası" };
    if (h.tip === "sql") return { baslik: "Kasa veritabanına bağlanılamadı", aciklama: "Vega'nın veritabanı (SQL Server) kapalı olabilir." + (h.mesaj ? " Ayrıntı: " + h.mesaj : ""), alt: "kod " + h.kod };
    const k = Number(h.kod) || 0;
    if (k === 401 || k === 403) return { baslik: "Oturumun süresi dolmuş", aciklama: "Sayfayı yenileyip e-posta koduyla yeniden giriş yap.", dugme: "Yeniden giriş", alt: "kod " + k };
    if (k === 504 || k === 524) return { baslik: "Kasa bilgisayarı geç yanıt veriyor", aciklama: "Sunucu çalışıyor ama yanıt vermesi uzun sürdü. Birazdan tekrar denenecek.", alt: "kod " + k };
    if (k >= 500) return { baslik: "Kasa bilgisayarına ulaşılamıyor", aciklama: "Sunucu kapalı ya da yeniden başlıyor olabilir. Bilgisayarın açık olduğundan emin ol.", alt: "kod " + k };
    return { baslik: "Bağlantı hatası", aciklama: "Kasa bilgisayarından ürün listesi alınamadı.", alt: k ? "kod " + k : "" };
  }

  function baglantiGoster() {
    const el = $("baglanti");
    if (!baglantiHata || !canliOrtam()) { el.hidden = true; return; }
    const m = hataSinifla(baglantiHata);
    $("bgBaslik").textContent = m.baslik;
    $("bgAciklama").textContent = m.aciklama;
    const son = meta.updated && products.length ? "Fiyatlar telefondaki son listeden gösteriliyor (" + new Date(meta.updated).toLocaleString("tr-TR", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) + ")" : "Telefonda kayıtlı ürün listesi yok";
    $("bgAlt").textContent = son + (m.alt ? " · " + m.alt : "");
    $("bgDugme").textContent = m.dugme || "Tekrar dene";
    $("bgDugme").onclick = m.dugme ? () => location.reload() : () => { $("bgDugme").disabled = true; startLive().finally(() => { $("bgDugme").disabled = false; }); };
    el.hidden = false;
  }

  async function syncLive() {
    if (!/^https?:$/.test(location.protocol)) return false;
    const ctrl = new AbortController();
    const t = setTimeout(() => ctrl.abort(), 10000);
    try {
      let res;
      try { res = await apiFetch("api/urunler", { cache: "no-store", signal: ctrl.signal }); }
      catch (err) { throw { tip: err && err.name === "AbortError" ? "zaman" : "ag" }; }
      const json = /json/.test(res.headers.get("content-type") || "");
      if (!res.ok) {
        const j = json ? await res.json().catch(() => null) : null;
        if (res.status === 401 && j && j.giris) throw { tip: "giris" };
        throw j && j.error ? { tip: "sql", kod: res.status, mesaj: j.error } : { tip: "http", kod: res.status };
      }
      if (!json) throw { tip: "oturum", kod: res.status };
      const data = await res.json();
      if (!Array.isArray(data.products)) throw { tip: "http", kod: res.status };
      products = data.products.map(p => ({
        barkod: Scale.normCode(p.barkod),
        ad: String(p.ad || "").trim(),
        fiyat: round2(p.fiyat),
        birim: String(p.birim || "").trim().toUpperCase(),
        plu: Scale.normCode(p.plu),
        birimind: Number(p.birimind) || 0,
        kod: String(p.kod || "").trim(),
        ana: p.ana == null ? null : Number(p.ana),
        tarih: String(p.tarih || ""),
        stok: Number(p.stok) || 0
      })).filter(p => p.ad);
      meta = { updated: data.updated || Date.now(), source: "Kasa bilgisayarı, canlı" };
      live = true;
      baglantiHata = null;
      baglantiGoster();
      await saveProducts();
      renderInfo();
      if ($("tab-terazi").classList.contains("active")) renderTerazi(true);
      return true;
    } catch (e) {
      if (e && e.tip === "giris") {
        live = false;
        baglantiHata = null;
        baglantiGoster();
        if ($("giris").hidden) girisGoster();
        return false;
      }
      baglantiHata = e && e.tip ? e : { tip: "ag" };
      live = false;
      renderInfo();
      baglantiGoster();
      return false;
    } finally {
      clearTimeout(t);
    }
  }

  let me = null, girisKurulum = false;
  const can = k => !!(me && me.giris && (me.rol === "yonetici" || (me.yetkiler || []).includes(k)));
  const fiyatSekmesi = () => can("fiyat") || can("etiket") || can("ekle");

  async function apiFetch(url, opt) {
    const res = await fetch(url, Object.assign({ credentials: "same-origin" }, opt || {}));
    if (res.status === 401 && !/^api\/(giris|kurulum|ben|cikis)/.test(String(url))) {
      res.clone().json().then(j => { if (j && j.giris) girisGoster(); }).catch(() => { });
    }
    return res;
  }

  async function loadRights() {
    try {
      const res = await fetch("api/ben", { cache: "no-store", credentials: "same-origin" });
      if (!/json/.test(res.headers.get("content-type") || "")) return "hata";
      const j = await res.json();
      if (!j || !j.ok) return "hata";
      girisKurulum = !!j.kurulum;
      me = j.giris ? j : null;
      return j.giris ? "ok" : "giris";
    } catch (e) { return "hata"; }
  }

  function gMsg(text, kind) {
    $("gMsg").textContent = text || "";
    $("gMsg").className = "msg " + (kind || "");
  }

  function girisGoster() {
    me = null;
    live = false;
    baglantiHata = null;
    $("baglanti").hidden = true;
    const k = girisKurulum;
    $("girisAlt").textContent = k ? "İlk yönetici hesabını oluştur" : "Devam etmek için hesabınla giriş yap.";
    $("gAdL").hidden = !k;
    $("gSifre2L").hidden = !k;
    $("gPinL").hidden = !k;
    $("gBtn").textContent = k ? "Hesabı oluştur" : "Giriş yap";
    $("gSifre").autocomplete = k ? "new-password" : "current-password";
    gMsg("");
    $("giris").hidden = false;
    setTimeout(() => { try { (k ? $("gAd") : $("gEposta")).focus(); } catch (e) { } }, 50);
  }

  async function girisGonder(e) {
    e.preventDefault();
    const eposta = $("gEposta").value.trim();
    const sifre = $("gSifre").value;
    if (!eposta || !sifre) { gMsg("E-posta ve şifreyi yaz.", "err"); return; }
    let url = "api/giris", body = { eposta, sifre };
    if (girisKurulum) {
      const ad = $("gAd").value.trim();
      const pin = $("gPin").value.trim();
      if (!ad) { gMsg("Adını yaz.", "err"); return; }
      if (sifre.length < 8) { gMsg("Şifre en az 8 karakter olmalı.", "err"); return; }
      if (sifre !== $("gSifre2").value) { gMsg("İki şifre aynı değil.", "err"); return; }
      if (!pin) { gMsg("Mevcut PIN'i yaz.", "err"); return; }
      url = "api/kurulum";
      body = { eposta, ad, sifre, pin };
    }
    $("gBtn").disabled = true;
    gMsg("Bekleyin…");
    try {
      const res = await apiFetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok && j.giris) {
        ["gSifre", "gSifre2", "gPin"].forEach(id => { $(id).value = ""; });
        me = j;
        girisKurulum = false;
        $("giris").hidden = true;
        gMsg("");
        if (!liveHazir) startLive(); else { updatePriceTab(); syncLive(); }
      } else {
        gMsg(j.error || ("Giriş yapılamadı (" + res.status + ")"), "err");
      }
    } catch (err) {
      gMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("gBtn").disabled = false;
  }

  async function cikisYap() {
    try { await apiFetch("api/cikis", { method: "POST" }); } catch (e) { }
    location.reload();
  }

  function sfMsg(text, kind) {
    $("sfMsg").textContent = text || "";
    $("sfMsg").className = "msg " + (kind || "");
  }

  async function sifreDegistir(e) {
    e.preventDefault();
    const eski = $("sfEski").value, yeni = $("sfYeni").value;
    if (!eski) { sfMsg("Mevcut şifreni yaz.", "err"); return; }
    if (yeni.length < 8) { sfMsg("Yeni şifre en az 8 karakter olmalı.", "err"); return; }
    if (yeni !== $("sfYeni2").value) { sfMsg("İki yeni şifre aynı değil.", "err"); return; }
    sfMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/sifrem", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ eski, yeni }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        $("sifreForm").reset();
        $("sifreForm").hidden = true;
        sfMsg("Şifre değişti.", "ok");
      } else sfMsg(j.error || ("Değiştirilemedi (" + res.status + ")"), "err");
    } catch (err) {
      sfMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
  }

  const IZINLER = [["fiyat", "Fiyat değiştirme"], ["ekle", "Ürün ekleme ve düzenleme"], ["stok", "Stok girişi"], ["etiket", "Etiket basma"], ["icerik", "İçerik"], ["devir", "Dönem devri"], ["fatura", "Fatura kesme"]];
  const ROL_AD = { yonetici: "Yönetici", kullanici: "Kullanıcı" };
  let kulListe = [], kdEposta = "";

  function yetkiKutulari(box, secili, rol) {
    box.innerHTML = "";
    IZINLER.forEach(([k, ad]) => {
      const l = document.createElement("label");
      l.className = "check";
      l.innerHTML = '<input type="checkbox"> <span></span>';
      l.querySelector("span").textContent = ad;
      const c = l.querySelector("input");
      c.value = k;
      c.checked = rol === "yonetici" || (secili || []).includes(k);
      c.disabled = rol === "yonetici";
      box.appendChild(l);
    });
  }

  function yetkiKilidi(box, rol) {
    box.querySelectorAll("input").forEach(c => { c.disabled = rol === "yonetici"; if (rol === "yonetici") c.checked = true; });
  }

  const yetkiOku = box => [...box.querySelectorAll("input:checked")].map(c => c.value);

  function kulMsg(text, kind) {
    $("kulMsg").textContent = text || "";
    $("kulMsg").className = "msg " + (kind || "");
  }

  async function kullanicilariYukle() {
    try {
      const res = await apiFetch("api/kullanicilar", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { kulMsg(j.error || ("Kullanıcılar okunamadı (" + res.status + ")"), "err"); return; }
      kulListe = j.kullanicilar || [];
      kullaniciCiz();
    } catch (e) { kulMsg("Kullanıcılar okunamadı.", "err"); }
  }

  function kullaniciCiz() {
    const ul = $("kulListe");
    ul.innerHTML = "";
    kulListe.forEach(u => {
      const li = document.createElement("li");
      li.innerHTML = '<div class="info"><b></b><span class="muted small kul-ep"></span><div class="kul-etiketler"></div></div><div class="kul-islem"></div>';
      li.querySelector("b").textContent = u.ad;
      li.querySelector(".kul-ep").textContent = u.eposta;
      const tags = li.querySelector(".kul-etiketler");
      const tag = (t, c) => { const sp = document.createElement("span"); sp.className = "kul-etiket " + (c || ""); sp.textContent = t; tags.appendChild(sp); };
      tag(ROL_AD[u.rol] || u.rol, "rol");
      if (!u.aktif) tag("Pasif", "pasif");
      if (u.rol === "yonetici") tag("Tüm yetkiler");
      else IZINLER.filter(([k]) => (u.yetkiler || []).includes(k)).forEach(([, ad]) => tag(ad));
      const isl = li.querySelector(".kul-islem");
      const dugme = (ad, fn, cls) => { const b = document.createElement("button"); b.type = "button"; b.className = "btn" + (cls ? " " + cls : ""); b.textContent = ad; b.onclick = fn; isl.appendChild(b); };
      dugme("Düzenle", () => kulDuzenleAc(u));
      dugme("Şifre sıfırla", () => kulSifreSifirla(u));
      if (me && u.eposta !== me.eposta) dugme("Sil", () => kulSil(u), "danger");
      ul.appendChild(li);
    });
  }

  async function kulIstek(body) {
    const res = await apiFetch("api/kullanicilar", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
    const j = await res.json().catch(() => ({}));
    return { ok: res.ok && j.ok, hata: j.error || ("İşlem yapılamadı (" + res.status + ")") };
  }

  async function kulEkle(e) {
    e.preventDefault();
    const ad = $("kfAd").value.trim(), eposta = $("kfEposta").value.trim(), sifre = $("kfSifre").value;
    const msg = (t, k) => { $("kfMsg").textContent = t || ""; $("kfMsg").className = "msg " + (k || ""); };
    if (!ad) { msg("Adı yaz.", "err"); return; }
    if (!eposta.includes("@")) { msg("E-postayı doğru yaz.", "err"); return; }
    if (sifre.length < 8) { msg("Şifre en az 8 karakter olmalı.", "err"); return; }
    msg("Ekleniyor…");
    try {
      const r = await kulIstek({ islem: "ekle", eposta, ad, sifre, rol: $("kfRol").value, yetkiler: yetkiOku($("kfYetkiler")) });
      if (!r.ok) { msg(r.hata, "err"); return; }
      $("kulForm").reset();
      yetkiKutulari($("kfYetkiler"), [], "kullanici");
      msg(ad + " eklendi.", "ok");
      kullanicilariYukle();
    } catch (err) { msg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  function kulDuzenleAc(u) {
    kdEposta = u.eposta;
    $("kdBaslik").textContent = u.eposta;
    $("kdAd").value = u.ad;
    $("kdRol").value = u.rol;
    $("kdAktif").checked = !!u.aktif;
    yetkiKutulari($("kdYetkiler"), u.yetkiler, u.rol);
    $("kdMsg").textContent = "";
    $("kulDuzenle").showModal();
  }

  async function kulDuzenleKaydet(e) {
    e.preventDefault();
    $("kdMsg").textContent = "Kaydediliyor…";
    $("kdMsg").className = "msg";
    try {
      const r = await kulIstek({ islem: "guncelle", eposta: kdEposta, ad: $("kdAd").value.trim(), rol: $("kdRol").value, yetkiler: yetkiOku($("kdYetkiler")), aktif: $("kdAktif").checked });
      if (!r.ok) { $("kdMsg").textContent = r.hata; $("kdMsg").className = "msg err"; return; }
      $("kulDuzenle").close();
      kulMsg("Kullanıcı güncellendi.", "ok");
      kullanicilariYukle();
    } catch (err) { $("kdMsg").textContent = "Kasa bilgisayarına ulaşılamadı."; $("kdMsg").className = "msg err"; }
  }

  async function kulSifreSifirla(u) {
    const sifre = prompt(u.ad + " için yeni şifre (en az 8 karakter):");
    if (sifre === null) return;
    if (sifre.length < 8) { kulMsg("Şifre en az 8 karakter olmalı.", "err"); return; }
    try {
      const r = await kulIstek({ islem: "sifre", eposta: u.eposta, sifre });
      kulMsg(r.ok ? u.ad + " için şifre sıfırlandı, açık oturumları kapandı." : r.hata, r.ok ? "ok" : "err");
    } catch (err) { kulMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  async function kulSil(u) {
    if (!confirm(u.ad + " (" + u.eposta + ") hesabı silinsin mi?")) return;
    try {
      const r = await kulIstek({ islem: "sil", eposta: u.eposta });
      kulMsg(r.ok ? u.ad + " silindi." : r.hata, r.ok ? "ok" : "err");
      if (r.ok) kullanicilariYukle();
    } catch (err) { kulMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  const mbYaz = b => {
    const m = Number(b) / 1048576;
    return m >= 1024 ? (m / 1024).toLocaleString("tr-TR", { maximumFractionDigits: 1 }) + " GB" : m.toLocaleString("tr-TR", { maximumFractionDigits: m >= 10 ? 0 : 1 }) + " MB";
  };
  const yedekTarihYaz = t => { const m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}:\d{2})/.exec(String(t || "")); return m ? m[3] + "." + m[2] + "." + m[1] + " " + m[4] : ""; };

  function yedekSatirCiz(el, ad, x) {
    el.textContent = "";
    x = x || {};
    el.appendChild(document.createTextNode(ad + ": " + (x.tarih ? yedekTarihYaz(x.tarih) + " · " + mbYaz(x.boyut) : "henüz alınmadı")));
    if (x.hata) {
      el.appendChild(document.createElement("br"));
      el.appendChild(ysEl("span", "yedek-hata", "Son deneme başarısız: " + x.hata));
    }
  }

  function yedekCiz(j) {
    yedekSatirCiz($("yedekSql"), "Vega veritabanı", j.unsaldb);
    yedekSatirCiz($("yedekCl"), "CL Works", j.cl);
  }

  function yedekMsg(t, k) { $("yedekMsg").textContent = t || ""; $("yedekMsg").className = "msg " + (k || ""); }

  async function yedekDurumYukle() {
    const yon = !!(me && me.giris && me.rol === "yonetici");
    $("yedekCard").hidden = !yon;
    if (!yon) return;
    try {
      const res = await apiFetch("api/yedek/durum", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { yedekMsg("Yedek durumu okunamadı.", "err"); return; }
      yedekCiz(j);
      if (j.calisiyor) yedekMsg("Yedek alınıyor…");
    } catch (e) { yedekMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  async function yedekAl() {
    $("yedekBtn").disabled = true;
    yedekMsg("Yedek alınıyor, birkaç dakika sürebilir…");
    try {
      const res = await apiFetch("api/yedek/al", { method: "POST" });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        yedekCiz(j);
        const hata = (j.unsaldb && j.unsaldb.hata) || (j.cl && j.cl.hata);
        if (hata) yedekMsg("Yedek alınamadı, ayrıntı yukarıda.", "err"); else yedekMsg("Yedekler alındı.", "ok");
      } else yedekMsg(j.error || ("Yedek alınamadı (" + res.status + ")"), "err");
    } catch (e) { yedekMsg("Bağlantı koptu. Yedek kasa bilgisayarında sürüyor olabilir; birkaç dakika sonra sayfayı yenile.", "err"); }
    $("yedekBtn").disabled = false;
  }

  function hesapCiz() {
    const g = !!(me && me.giris);
    $("hesapCard").hidden = !g;
    $("kullaniciCard").hidden = !(g && me.rol === "yonetici");
    if (!g) return;
    $("hesapAd").textContent = me.ad;
    $("hesapEposta").textContent = me.eposta;
    if (me.rol === "yonetici") kullanicilariYukle();
    ysDurumYukle();
    yedekDurumYukle();
    bekleyenKur();
    bildirimDurumYukle();
    if (acBekleyenIstek) bekleyenAcIstek();
    else if (acUyumIstek) uyumAcIstek();
  }

  let bildirimAbone = null;
  const bildirimDestegi = () => "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
  function bildirimMsg(t, k) { $("bildirimMsg").textContent = t || ""; $("bildirimMsg").className = "msg " + (k || ""); }
  const b64urlBayt = s => { const p = s.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - s.length % 4) % 4); const r = atob(p); const a = new Uint8Array(r.length); for (let i = 0; i < r.length; i++) a[i] = r.charCodeAt(i); return a; };

  async function bildirimDurumYukle() {
    const yon = !!(me && me.giris && me.rol === "yonetici");
    $("bildirimCard").hidden = !yon;
    if (!yon) return;
    bildirimMsg("");
    if (!bildirimDestegi()) {
      $("bildirimDurum").textContent = "Bu tarayıcı bildirim desteklemiyor. iPhone'da uygulamayı Paylaş → Ana Ekrana Ekle ile yükleyip oradan açın (iOS 16.4+).";
      $("bildirimBtn").hidden = true;
      $("bildirimDeneBtn").hidden = true;
      return;
    }
    $("bildirimBtn").hidden = false;
    bildirimAbone = null;
    try {
      const reg = await navigator.serviceWorker.ready;
      bildirimAbone = await reg.pushManager.getSubscription();
    } catch (e) { bildirimAbone = null; }
    const acik = !!bildirimAbone && Notification.permission === "granted";
    $("bildirimBtn").textContent = acik ? "Bu telefonda bildirimleri kapat" : "Bu telefonda bildirimleri aç";
    $("bildirimDeneBtn").hidden = !acik;
    $("bildirimDurum").textContent = acik ? "Bu telefonda bildirimler açık." : (Notification.permission === "denied" ? "Bildirim izni kapalı. Telefon ayarlarından bu uygulama için bildirimlere izin verin." : "Bu telefonda bildirimler kapalı.");
  }

  async function bildirimDegistir() {
    if (!bildirimDestegi()) return;
    $("bildirimBtn").disabled = true;
    bildirimMsg("");
    try {
      const reg = await navigator.serviceWorker.ready;
      const mevcut = await reg.pushManager.getSubscription();
      if (mevcut) {
        const ep = mevcut.endpoint;
        await mevcut.unsubscribe();
        await apiFetch("api/bildirim/iptal", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ endpoint: ep }) });
        bildirimMsg("Bildirimler kapatıldı.", "ok");
      } else {
        const izin = await Notification.requestPermission();
        if (izin !== "granted") {
          bildirimMsg("İzin verilmedi. Telefon ayarlarından bu uygulama için bildirimlere izin verin.", "err");
        } else {
          const r = await apiFetch("api/bildirim/anahtar", { cache: "no-store" });
          const j = await r.json().catch(() => ({}));
          if (!r.ok || !j.ok) throw new Error(j.error || "Anahtar alınamadı");
          const abone = await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: b64urlBayt(j.acik) });
          const r2 = await apiFetch("api/bildirim/abone", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(abone.toJSON()) });
          const j2 = await r2.json().catch(() => ({}));
          if (!r2.ok || !j2.ok) {
            await abone.unsubscribe().catch(() => { });
            throw new Error(j2.error || "Kaydedilemedi");
          }
          bildirimMsg("Bildirimler açıldı.", "ok");
        }
      }
    } catch (e) { bildirimMsg("Bildirim ayarı yapılamadı: " + (e && e.message ? e.message : "hata"), "err"); }
    $("bildirimBtn").disabled = false;
    const m = $("bildirimMsg").textContent, k = $("bildirimMsg").className;
    await bildirimDurumYukle();
    bildirimMsg(m, k.replace("msg ", ""));
  }

  async function bildirimDene() {
    $("bildirimDeneBtn").disabled = true;
    bildirimMsg("Gönderiliyor…");
    try {
      const res = await apiFetch("api/bildirim/dene", { method: "POST" });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) bildirimMsg(j.gonderilen > 0 ? "Deneme bildirimi gönderildi." : "Bildirim gönderilemedi (" + j.hata + " hata).", j.gonderilen > 0 ? "ok" : "err");
      else bildirimMsg(j.error || ("Gönderilemedi (" + res.status + ")"), "err");
    } catch (e) { bildirimMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    $("bildirimDeneBtn").disabled = false;
  }

  let acBekleyenIstek = /[?&]ac=bekleyen\b/.test(location.search);
  function bekleyenAcIstek() {
    if (!(me && me.giris && me.rol === "yonetici")) return;
    acBekleyenIstek = false;
    switchTab("ayarlar");
    bekleyenAc();
  }
  let acUyumIstek = /[?&]ac=uyum\b/.test(location.search);
  async function uyumAcIstek() {
    if (!(me && me.giris && me.rol === "yonetici")) return;
    acUyumIstek = false;
    switchTab("ayarlar");
    await uyumYukle(true);
    if (!$("uyumCard").hidden) $("uyumCard").scrollIntoView({ behavior: "smooth", block: "start" });
  }
  if ("serviceWorker" in navigator) navigator.serviceWorker.addEventListener("message", e => {
    if (e.data && e.data.ac === "bekleyen") { acBekleyenIstek = true; bekleyenAcIstek(); }
    else if (e.data && e.data.ac === "uyum") { acUyumIstek = true; uyumAcIstek(); }
  });

  const platYeni = o => Object.assign({ ayarli: false, storeVar: true, zam: 20, yuvarla: [[200, 10], [50, 5], [0, 1]], eslesen: 0, urunler: [], eslesme: {}, yok: [], filtre: "es", kapsam: "aktif", ara: "", say: 50, oneri: {}, sec: {}, acik: "", adaylar: null, fark: [] }, o);
  const ys = platYeni({ kod: "ys", ad: "Yemeksepeti", de: "Yemeksepeti'nde", alan: "sku", etiket: "kod", api: "api/ys", fiyatAlan: "ysFiyat", gonderAlan: "skular", dosya: "yemeksepeti.txt", gecikme: " Yemeksepeti'nde görünmesi 15 dakika kadar sürebilir." });
  const tgo = platYeni({ kod: "tgo", ad: "Trendyol Go", de: "Trendyol Go'da", alan: "barkod", etiket: "barkod", api: "api/tgo", fiyatAlan: "tgoFiyat", gonderAlan: "barkodlar", dosya: "trendyol.txt", gecikme: "" });
  let P = ys;
  const ysAnahtar = u => u[P.alan];

  function ysMsg(t, k) { $("ysMsg").textContent = t || ""; $("ysMsg").className = "msg " + (k || ""); }
  function ysEkranMsg(t, k) { $("ysEkranMsg").textContent = t || ""; $("ysEkranMsg").className = "msg " + (k || ""); }
  function ysFarkMsg(t, k) { $("ysFarkMsg").textContent = t || ""; $("ysFarkMsg").className = "msg " + (k || ""); }
  const ysEl = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
  function ysGidecek(fiyat, carpan) {
    const ham = Number(fiyat) * Number(carpan) * (1 + P.zam / 100);
    const k = P.yuvarla;
    let adim = k[k.length - 1][1];
    for (const [e, a] of k) { if (ham >= e - 1e-9) { adim = a; break; } }
    const r = Math.floor(ham / adim + 0.5 + 1e-9) * adim;
    return r > 0 ? round2(r) : adim;
  }
  function ysYuvarlaAl(j, p = P) {
    if (j.zam != null && Number(j.zam) >= 0) p.zam = Number(j.zam);
    if (Array.isArray(j.yuvarla) && j.yuvarla.length && j.yuvarla.every(x => Array.isArray(x) && x[1] > 0)) p.yuvarla = j.yuvarla.map(x => [Number(x[0]), Number(x[1])]);
  }
  let fiyatSinir = [0.7, 1.5];
  const platKisa = { ys: "Yemeksepeti", tgo: "Trendyol" };
  function sinirAl(j) {
    if (j && Array.isArray(j.sinir) && j.sinir.length === 2 && j.sinir.every(x => Number(x) > 0)) fiyatSinir = j.sinir.map(Number);
  }
  function supheliMi(x, eski, yeni) {
    if (x && x.supheli != null) return !!x.supheli;
    const e = Number(eski);
    return e > 0 && (Number(yeni) < e * fiyatSinir[0] || Number(yeni) > e * fiyatSinir[1]);
  }
  function supheliUyari(kod, eski, yeni) {
    const kat = (Number(yeni) / Number(eski)).toLocaleString("tr-TR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    return "⚠ Büyük fark (×" + kat + ") — çarpanı ve " + platKisa[kod] + "'deki birimi kontrol et";
  }
  function bozukMetin(kod, simdi, hedef) {
    const a = Number(simdi), h = Number(hedef);
    if (kod !== "tgo" || !(a > 0) || !(h > 0) || !(a < h * 0.7)) return "";
    const kat = (a / h).toLocaleString("tr-TR", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    return "⚠ Fiyatı olması gerekenden çok düşük (×" + kat + ") — Trendyol'da bozuk ürün olabilir (1 kg / 250 g karışıklığı), panelden kontrol et.";
  }
  function bozukEkle(parent, kod, simdi, hedef) {
    const t = bozukMetin(kod, simdi, hedef);
    if (t) parent.appendChild(ysEl("span", "ys-uyari ys-bozuk", t));
  }
  const ysCarpanYaz = c => "× " + Number(c).toLocaleString("tr-TR", { maximumFractionDigits: 4 });

  async function platDurumYukle(p) {
    const g = !!(me && me.giris && me.rol === "yonetici");
    $(p.kod + "Card").hidden = !g;
    if (!g) return;
    const durum = $(p.kod + "Durum"), zamEl = $(p.kod + "Zam");
    try {
      const res = await apiFetch(p.api + "/durum", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { durum.textContent = p.ad + " durumu okunamadı."; return; }
      p.ayarli = !!j.ayarli;
      p.durumBilindi = true;
      p.storeVar = j.storeVar !== false;
      ysYuvarlaAl(j, p);
      sinirAl(j);
      p.eslesen = j.eslesen || 0;
      const kullanilir = p.ayarli && p.storeVar;
      $(p.kod + "EslestirBtn").disabled = !kullanilir;
      $(p.kod + "FarkBtn").disabled = !kullanilir;
      $(p.kod + "CarpanBtn").disabled = !p.ayarli;
      zamEl.textContent = "";
      if (!p.ayarli) {
        durum.textContent = "Kasa bilgisayarında " + p.dosya + " ayarlanmamış.";
        return;
      }
      if (!p.storeVar) {
        durum.textContent = "Şube numarası bulunamadı. trendyol.txt dosyasına store_id yazın.";
        return;
      }
      durum.textContent = "Bağlı" + (j.ortam === "sandbox" || j.ortam === "stage" ? " (deneme ortamı)" : "") + ". Eşleşen ürün: " + p.eslesen + ".";
      zamEl.textContent = p.ad + " fiyatı = dükkan fiyatı + %" + kgFmt(p.zam);
    } catch (e) { durum.textContent = "Kasa bilgisayarına ulaşılamadı."; }
  }

  async function ysDurumYukle() {
    await Promise.all([platDurumYukle(ys), platDurumYukle(tgo)]);
  }

  const YS_DIAK = { "ç": "c", "ğ": "g", "ı": "i", "ö": "o", "ş": "s", "ü": "u" };

  function ysNorm(s) {
    let t = lower(s).replace(/̇/g, "").replace(/[çğıöşü]/g, c => YS_DIAK[c]);
    t = t.replace(/\bno\s*[:.]?\s*\d+/g, " ");
    t = t.replace(/(\d+(?:[.,]\d+)?)\s*(kilogram|kilo|kg|gram|gr|g|mililitre|ml|litre|lt|l)(?![a-z])/g, (m, n, u) => {
      const v = parseFloat(n.replace(",", "."));
      if (!isFinite(v)) return " ";
      if (u === "ml" || u === "mililitre") return " @" + Math.round(v) + "ml ";
      if (u === "lt" || u === "l" || u === "litre") return " @" + Math.round(v * 1000) + "ml ";
      if (u === "kg" || u === "kilo" || u === "kilogram") return " @" + Math.round(v * 1000) + "g ";
      return " @" + Math.round(v) + "g ";
    });
    const toks = t.replace(/[^a-z0-9@\s]/g, " ").split(/\s+/).filter(Boolean);
    return { t: toks.filter(x => x[0] !== "@"), w: toks.filter(x => x[0] === "@") };
  }

  function ysTokEs(a, b) {
    if (a === b) return true;
    const mn = Math.min(a.length, b.length), mx = Math.max(a.length, b.length);
    if (mn >= 2 && mx - mn <= 2 && (a.startsWith(b) || b.startsWith(a))) return true;
    return mn >= 5 && a.slice(0, 5) === b.slice(0, 5);
  }

  function ysIdf(t, ctx) {
    if (!ctx) return 1;
    if (/^\d+$/.test(t)) return 0.5;
    let df = ctx.cache.get(t);
    if (df === undefined) {
      df = ctx.df.get(t);
      if (df === undefined) {
        df = 0;
        ctx.df.forEach((v, k) => { if (v > df && ysTokEs(t, k)) df = v; });
      }
      ctx.cache.set(t, df);
    }
    return 1 + 0.5 * Math.log((ctx.n + 1) / (df + 1));
  }

  function ysSkor(a, c, ctx) {
    if (!a.t.length || !c.t.length) return 0;
    if (ctx === undefined) ctx = P.adaylar;
    const qi = a.t.map(t => ysIdf(t, ctx));
    const ci = c.t.map(t => ysIdf(t, ctx));
    const used = new Array(c.t.length).fill(false);
    const sira = qi.map((w, i) => i).sort((x, y) => qi[y] - qi[x]);
    let m = 0;
    sira.forEach(qx => {
      let en = -1;
      c.t.forEach((y, k) => {
        if (!used[k] && ysTokEs(a.t[qx], y) && (en < 0 || ci[k] > ci[en])) en = k;
      });
      if (en >= 0) { used[en] = true; m += Math.min(qi[qx], ci[en]); }
    });
    const top = qi.reduce((x, y) => x + y, 0) + ci.reduce((x, y) => x + y, 0);
    let s = 2 * m / top;
    if (a.w.length && c.w.length) s += a.w.some(x => c.w.includes(x)) ? 0.15 : -0.4;
    return Math.max(0, Math.min(1, s));
  }

  const ysAdayUygun = p => !!p.birimind && !(p.ana != null && Number(p.ana) !== 1);

  function ysAdaylar() {
    if (P.adaylar) return P.adaylar;
    const gor = new Set();
    const liste = [];
    products.forEach(p => {
      if (!ysAdayUygun(p) || gor.has(p.birimind)) return;
      gor.add(p.birimind);
      liste.push({ p, n: ysNorm(p.ad) });
    });
    const idx = new Map();
    liste.forEach((c, i) => c.n.t.forEach(t => {
      if (/^\d+$/.test(t)) return;
      const k = t.slice(0, 2);
      if (!idx.has(k)) idx.set(k, new Set());
      idx.get(k).add(i);
    }));
    const df = new Map();
    liste.forEach(c => new Set(c.n.t).forEach(t => df.set(t, (df.get(t) || 0) + 1)));
    P.adaylar = { liste, idx, df, n: liste.length, cache: new Map() };
    return P.adaylar;
  }

  function ysBirimKg(p) {
    const b = lower(p.birim).replace(/̇/g, "").replace(/[çğıöşü]/g, c => YS_DIAK[c]).trim();
    return b === "kg" || b === "kilo" || b === "kilogram";
  }

  function ysOtoCarpan(yn, p) {
    const g = yn.w.find(x => /g$/.test(x));
    if (!g) return 1;
    const gr = parseInt(g.slice(1), 10);
    if (!gr || !ysBirimKg(p)) return 1;
    if (ysNorm(p.ad).w.length) return 1;
    return Number((gr / 1000).toFixed(4));
  }

  function ysOneriBul(u) {
    if (P.oneri[ysAnahtar(u)]) return P.oneri[ysAnahtar(u)];
    const yn = ysNorm(u.ad);
    const A = ysAdaylar();
    const ids = new Set();
    yn.t.forEach(t => {
      if (/^\d+$/.test(t)) return;
      const s = A.idx.get(t.slice(0, 2));
      if (s) s.forEach(i => ids.add(i));
    });
    const sk = [];
    ids.forEach(i => {
      const c = A.liste[i];
      const s = ysSkor(yn, c.n, A);
      if (s >= 0.3) sk.push({ p: c.p, n: c.n, skor: s });
    });
    sk.sort((a, b) => b.skor - a.skor);
    const out = sk.slice(0, 8).map(x => {
      const carpan = ysOtoCarpan(yn, x.p);
      const esit = yn.w.length === 0 && x.n.w.length === 0 || (yn.w.length > 0 && yn.w.some(w => x.n.w.includes(w)) && yn.w.every(w => x.n.w.includes(w)) && yn.w.length === x.n.w.length);
      const fiyatTutar = Number(u.fiyat) > 0 && Math.abs(ysGidecek(x.p.fiyat, carpan) - Number(u.fiyat)) < 0.005;
      return { p: x.p, skor: x.skor, carpan, esit, fiyatTutar };
    });
    out.sort((a, b) => (b.skor + (b.fiyatTutar ? 0.3 : 0)) - (a.skor + (a.fiyatTutar ? 0.3 : 0)));
    P.oneri[ysAnahtar(u)] = out.slice(0, 3);
    return P.oneri[ysAnahtar(u)];
  }

  const YS_ESIK = 0.9;
  const ysYuksek = o => !!o && ((o.skor >= YS_ESIK && o.esit) || (o.fiyatTutar && o.skor >= 0.6));

  function ysSecim(u) {
    if (!P.sec[ysAnahtar(u)]) {
      const o = ysOneriBul(u)[0];
      if (o && o.skor >= 0.4) P.sec[ysAnahtar(u)] = { p: o.p, carpan: o.carpan, skor: o.skor };
      else P.sec[ysAnahtar(u)] = { p: null, carpan: 1, skor: 0 };
    }
    return P.sec[ysAnahtar(u)];
  }

  async function ysKatalogYukle(yenile) {
    ysEkranMsg(P.ad + " ürünleri okunuyor…");
    try {
      const res = await apiFetch(P.api + "/katalog" + (yenile ? "?yenile=1" : ""), { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { ysEkranMsg(j.error || ("Ürünler okunamadı (" + res.status + ")"), "err"); return false; }
      P.urunler = j.urunler || [];
      P.eslesme = j.eslesme || {};
      P.yok = j.yok || [];
      ysYuvarlaAl(j);
      P.sec = {};
      P.oneri = {};
      ysEkranMsg("");
      return true;
    } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); return false; }
  }

  async function ysEslesmeGonder(body) {
    const res = await apiFetch(P.api + "/eslesme", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
    const j = await res.json().catch(() => ({}));
    return { ok: res.ok && j.ok, hata: j.error || ("İşlem yapılamadı (" + res.status + ")"), j };
  }

  async function platAktifIstek(p, anahtar, aktif) {
    const res = await apiFetch(p.api + "/aktif", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ [p.alan]: anahtar, aktif }) });
    const j = await res.json().catch(() => ({}));
    return { ok: res.ok && !!j.ok, hata: j.error || ("İşlem yapılamadı (" + res.status + ")") };
  }

  async function ysAktifDegistir(u, aktif) {
    if (!aktif && !confirm(u.ad + " " + P.de + " satıştan kaldırılsın mı?")) return;
    ysEkranMsg("Gönderiliyor…");
    try {
      const r = await platAktifIstek(P, ysAnahtar(u), aktif);
      if (!r.ok) { ysEkranMsg(r.hata, "err"); return; }
      u.aktif = aktif;
      ysEkranMsg(u.ad + (aktif ? " satışa açıldı." : " satıştan kaldırıldı."), "ok");
      ysListeCiz();
    } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  function ysAktifDugme(u) {
    const acik = u.aktif !== false;
    const b = ysEl("button", "btn", acik ? "Satıştan kaldır" : "Satışa aç");
    b.type = "button";
    b.onclick = () => ysAktifDegistir(u, !acik);
    return b;
  }

  function ysKayit(sku, birimind, carpan, ad) {
    P.eslesme[sku] = { birimind, carpan, ad, kim: me ? me.eposta : "" };
    const i = P.yok.indexOf(sku);
    if (i >= 0) P.yok.splice(i, 1);
  }

  async function ysOnayla(u) {
    const s = ysSecim(u);
    if (!s.p) return;
    ysEkranMsg("Kaydediliyor…");
    try {
      const r = await ysEslesmeGonder({ [P.alan]: ysAnahtar(u), birimind: s.p.birimind, carpan: s.carpan, ad: u.ad, fiyat: u.fiyat });
      if (!r.ok) { ysEkranMsg(r.hata, "err"); return; }
      ysKayit(ysAnahtar(u), s.p.birimind, s.carpan, u.ad);
      ysEkranMsg(u.ad + " eşleşti.", "ok");
      ysListeCiz();
    } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  async function ysYokIsaretle(u) {
    ysEkranMsg("Kaydediliyor…");
    try {
      const r = await ysEslesmeGonder({ [P.alan]: ysAnahtar(u), yok: true });
      if (!r.ok) { ysEkranMsg(r.hata, "err"); return; }
      delete P.eslesme[ysAnahtar(u)];
      if (!P.yok.includes(ysAnahtar(u))) P.yok.push(ysAnahtar(u));
      ysEkranMsg("");
      ysListeCiz();
    } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  async function ysKaldir(u) {
    ysEkranMsg("Kaydediliyor…");
    try {
      const r = await ysEslesmeGonder({ [P.alan]: ysAnahtar(u), sil: true });
      if (!r.ok) { ysEkranMsg(r.hata, "err"); return; }
      delete P.eslesme[ysAnahtar(u)];
      const i = P.yok.indexOf(ysAnahtar(u));
      if (i >= 0) P.yok.splice(i, 1);
      delete P.sec[ysAnahtar(u)];
      ysEkranMsg("");
      ysListeCiz();
    } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  function ysCarpanSecimi(mevcut, oto, degisti) {
    const sel = ysEl("select");
    const degerler = [1, 0.5, 0.25, 0.2, 0.1, 0.05];
    if (!degerler.includes(oto)) degerler.push(oto);
    if (!degerler.includes(mevcut)) degerler.push(mevcut);
    degerler.forEach(d => {
      const o = ysEl("option", "", ysCarpanYaz(d) + (d === oto && oto !== 1 ? " (öneri)" : ""));
      o.value = String(d);
      if (d === mevcut) o.selected = true;
      sel.appendChild(o);
    });
    sel.onchange = () => degisti(Number(sel.value));
    return sel;
  }

  function ysVegaSatir(p) { return p.ad + " · " + (p.birim || "-") + " · " + tl(p.fiyat); }

  function ysSatirCiz(u, tur) {
    const li = ysEl("li");
    const ust = ysEl("div");
    ust.appendChild(ysEl("b", "ys-b", u.ad));
    ust.appendChild(ysEl("span", "muted small", P.ad + ": " + tl(u.fiyat) + " · " + P.etiket + " " + ysAnahtar(u) ));
    if (u.aktif === false) ust.appendChild(ysEl("span", "ys-pasif", "pasif"));
    li.appendChild(ust);

    if (tur === "yok") {
      const isl = ysEl("div", "ys-islem");
      const b = ysEl("button", "btn", "Geri al"); b.type = "button"; b.onclick = () => ysKaldir(u);
      isl.appendChild(b);
      li.appendChild(isl);
      return li;
    }

    if (tur === "esl") {
      const m = P.eslesme[ysAnahtar(u)];
      const p = products.find(x => x.birimind === m.birimind);
      const kutu = ysEl("div", "ys-oneri");
      if (p) {
        kutu.appendChild(ysEl("span", "ys-vega", ysVegaSatir(p)));
        kutu.appendChild(ysEl("span", "ys-gidecek", ysCarpanYaz(m.carpan) + " · Gidecek fiyat: " + tl(ysGidecek(p.fiyat, m.carpan))));
        bozukEkle(kutu, P.kod, u.fiyat, ysGidecek(p.fiyat, m.carpan));
      } else kutu.appendChild(ysEl("span", "ys-vega", "Bu birim Vega listesinde bulunamadı (birim " + m.birimind + ")."));
      li.appendChild(kutu);
      const isl = ysEl("div", "ys-islem");
      const b = ysEl("button", "btn danger", "Kaldır"); b.type = "button"; b.onclick = () => ysKaldir(u);
      isl.appendChild(b);
      if (can("fiyat")) isl.appendChild(ysAktifDugme(u));
      li.appendChild(isl);
      return li;
    }

    const s = ysSecim(u);
    const kutu = ysEl("div", "ys-oneri" + (s.p ? "" : " yok"));
    const yn = ysNorm(u.ad);
    const gidecek = ysEl("span", "ys-gidecek");
    const bozuk = ysEl("span", "ys-uyari ys-bozuk");
    const yaz = () => {
      if (!s.p) { gidecek.textContent = ""; bozuk.textContent = ""; return; }
      const g = ysGidecek(s.p.fiyat, s.carpan);
      bozuk.textContent = bozukMetin(P.kod, u.fiyat, g);
      bozuk.hidden = !bozuk.textContent;
      gidecek.textContent = "Gidecek fiyat: " + tl(g) + (Number(u.fiyat) > 0 && Math.abs(g - Number(u.fiyat)) < 0.005 ? " ✓ şu anki fiyatla aynı" : "");
    };
    if (s.p) {
      kutu.appendChild(ysEl("span", "ys-vega", ysVegaSatir(s.p)));
      if (s.skor) kutu.appendChild(ysEl("span", "muted small", "Benzerlik: %" + Math.round(s.skor * 100)));
      const satir = ysEl("div", "ys-carpan");
      const lb = ysEl("span", "", "Çarpan");
      satir.appendChild(lb);
      satir.appendChild(ysCarpanSecimi(s.carpan, ysOtoCarpan(yn, s.p), c => { s.carpan = c; yaz(); }));
      satir.appendChild(gidecek);
      kutu.appendChild(satir);
      kutu.appendChild(bozuk);
      yaz();
    } else kutu.appendChild(ysEl("span", "muted", "Öneri yok. \"Başka seç\" ile ara."));
    li.appendChild(kutu);

    const isl = ysEl("div", "ys-islem");
    const on = ysEl("button", "btn primary", "Onayla"); on.type = "button"; on.disabled = !s.p; on.onclick = () => ysOnayla(u);
    const bs = ysEl("button", "btn", "Başka seç"); bs.type = "button";
    bs.onclick = () => { P.acik = P.acik === ysAnahtar(u) ? "" : ysAnahtar(u); ysListeCiz(); };
    const yk = ysEl("button", "btn", "Yok"); yk.type = "button"; yk.onclick = () => ysYokIsaretle(u);
    isl.appendChild(on); isl.appendChild(bs); isl.appendChild(yk);
    if (can("fiyat")) isl.appendChild(ysAktifDugme(u));
    li.appendChild(isl);

    if (P.acik === ysAnahtar(u)) {
      const kutu2 = ysEl("div", "ys-ara");
      const inp = ysEl("input"); inp.type = "search"; inp.placeholder = "Vega ürününde ara"; inp.autocomplete = "off";
      const ul = ysEl("ul", "list");
      const sec = p => {
        s.p = p; s.skor = ysSkor(yn, ysNorm(p.ad), ysAdaylar()); s.carpan = ysOtoCarpan(yn, p); P.acik = ""; ysListeCiz();
      };
      const doldur = () => {
        ul.innerHTML = "";
        const q = inp.value.trim();
        let bulunan;
        if (!q) bulunan = ysOneriBul(u).map(o => o.p);
        else { const tum = search(q, 80).filter(p => p.birimind); bulunan = tum.filter(ysAdayUygun).slice(0, 8).concat(tum.filter(p => !ysAdayUygun(p)).slice(0, 4)); }
        if (!bulunan.length) ul.appendChild(ysEl("li", "muted", q ? "Bulunamadı." : "Öneri yok, ürün adı yaz."));
        bulunan.forEach(p => {
          const l = ysEl("li", "", ysVegaSatir(p));
          l.onclick = () => sec(p);
          ul.appendChild(l);
        });
      };
      inp.oninput = doldur;
      kutu2.appendChild(inp);
      kutu2.appendChild(ul);
      li.appendChild(kutu2);
      doldur();
      setTimeout(() => { try { inp.focus(); } catch (e) { } }, 30);
    }
    return li;
  }

  const ysAktifMi = u => u.aktif !== false;
  const ysKapsamda = (u, k) => k === "hepsi" || (k === "pasif" ? !ysAktifMi(u) : ysAktifMi(u));
  function ysFiltreli() {
    const yokSet = new Set(P.yok);
    const q = ysNorm(P.ara).t.join(" ");
    const ham = P.ara.trim();
    return P.urunler.filter(u => {
      const e = !!P.eslesme[ysAnahtar(u)], y = yokSet.has(ysAnahtar(u));
      const tur = e ? "esl" : y ? "yok" : "es";
      if (tur !== P.filtre) return false;
      if (!ysKapsamda(u, P.kapsam)) return false;
      if (!ham) return true;
      const hay = ysNorm(u.ad).t.join(" ") + " " + lower(ysAnahtar(u));
      return q.split(" ").every(w => hay.includes(w)) || lower(ysAnahtar(u)) === lower(ham);
    });
  }

  function ysListeCiz() {
    const yokSet = new Set(P.yok);
    const say = { es: 0, esl: 0, yok: 0 };
    const ksay = { aktif: 0, pasif: 0, hepsi: 0 };
    P.urunler.forEach(u => {
      const tur = P.eslesme[ysAnahtar(u)] ? "esl" : yokSet.has(ysAnahtar(u)) ? "yok" : "es";
      if (ysKapsamda(u, P.kapsam)) say[tur]++;
      if (tur === P.filtre) { ksay.hepsi++; ksay[ysAktifMi(u) ? "aktif" : "pasif"]++; }
    });
    const chips = $("ysChips");
    chips.innerHTML = "";
    [["es", "Eşleşmemiş"], ["esl", "Eşleşmiş"], ["yok", "Yok denenler"]].forEach(([k, ad]) => {
      const b = ysEl("button", "ys-chip" + (P.filtre === k ? " on" : ""), ad + " (" + say[k] + ")");
      b.type = "button";
      b.onclick = () => { P.filtre = k; P.say = 50; P.acik = ""; ysListeCiz(); };
      chips.appendChild(b);
    });
    const kc = $("ysKapsam");
    kc.innerHTML = "";
    [["aktif", "Aktif"], ["pasif", "Pasif"], ["hepsi", "Hepsi"]].forEach(([k, ad]) => {
      const b = ysEl("button", "ys-chip" + (P.kapsam === k ? " on" : ""), ad + " (" + ksay[k] + ")");
      b.type = "button";
      b.onclick = () => { P.kapsam = k; P.say = 50; P.acik = ""; ysListeCiz(); };
      kc.appendChild(b);
    });
    const tum = ysFiltreli();
    const ul = $("ysListe");
    ul.innerHTML = "";
    tum.slice(0, P.say).forEach(u => ul.appendChild(ysSatirCiz(u, P.filtre)));
    if (!tum.length) ul.appendChild(ysEl("li", "muted", P.filtre === "es" ? "Eşleşmemiş ürün yok." : "Bu listede ürün yok."));
    $("ysDahaBtn").hidden = tum.length <= P.say;
    $("ysDahaBtn").textContent = "Daha fazla göster (" + (tum.length - P.say) + ")";
    $("ysTopluBtn").hidden = P.filtre !== "es";
    $("ysPasifOneriBtn").hidden = P.filtre !== "es" || P.kapsam === "aktif";
    $("ysTopluAcBtn").hidden = !(P.filtre === "esl" && P.kapsam === "pasif" && can("fiyat"));
  }

  async function ysEkraniAc(p) {
    P = p;
    $("ysEkranBaslik").textContent = P.ad + " eşleştirme";
    $("ysEkran").hidden = false;
    P.filtre = "es"; P.ara = ""; P.say = 50; P.acik = "";
    $("ysAra").value = "";
    P.adaylar = null;
    $("ysListe").innerHTML = "";
    if (await ysKatalogYukle(false)) ysListeCiz();
  }

  function ysTopluListele() {
    const yokSet = new Set(P.yok);
    const out = [];
    P.urunler.forEach(u => {
      if (P.eslesme[ysAnahtar(u)] || yokSet.has(ysAnahtar(u))) return;
      if (!ysKapsamda(u, P.kapsam)) return;
      const o = ysOneriBul(u)[0];
      if (ysYuksek(o)) out.push({ u, o });
    });
    return out;
  }

  function ysTopluAc() {
    const liste = ysTopluListele().map(({ u, o }) => ({ u, p: o.p, carpan: o.carpan }));
    const kad = { aktif: "aktif ", pasif: "pasif ", hepsi: "" }[P.kapsam];
    if (!liste.length) { ysEkranMsg("Yüksek benzerlikte eşleşmemiş " + kad + "ürün yok.", "err"); return; }
    ysTopluGoster(liste, "Yüksek benzerlikleri onayla", liste.length + " " + kad + "ürün yüksek benzerlikte. Kendin ayarlamak istediklerinin işaretini kaldır, kalanları onayla.");
  }

  function ysAgirlik(w) {
    if (w.length !== 1) return null;
    const m = /^@(\d+)(g|ml)$/.exec(w[0]);
    return m ? { tok: w[0], miktar: Number(m[1]), tur: m[2] } : null;
  }

  function ysPasifOneriListele() {
    const yokSet = new Set(P.yok);
    const kaynaklar = [];
    P.urunler.forEach(u => {
      const m = P.eslesme[ysAnahtar(u)];
      if (!m) return;
      const n = ysNorm(u.ad);
      kaynaklar.push({ u, m, ad: n.t.slice().sort().join(" "), w: n.w });
    });
    const out = [];
    P.urunler.forEach(u => {
      const k = ysAnahtar(u);
      if (P.eslesme[k] || yokSet.has(k)) return;
      if (!(P.kapsam === "hepsi" || (P.kapsam === "pasif" && !ysAktifMi(u)))) return;
      const n = ysNorm(u.ad);
      const ad = n.t.slice().sort().join(" ");
      if (!ad) return;
      const aw = ysAgirlik(n.w);
      const adaylar = [];
      kaynaklar.forEach(s => {
        if (s.ad !== ad) return;
        let carpan;
        if (!s.w.length && !n.w.length) carpan = Number(s.m.carpan);
        else {
          const sw = ysAgirlik(s.w);
          if (!sw || !aw || sw.tur !== aw.tur || !(sw.miktar > 0)) return;
          carpan = Number((Number(s.m.carpan) * aw.miktar / sw.miktar).toFixed(4));
        }
        if (!(carpan > 0)) return;
        adaylar.push({ s, carpan, ayniW: !!aw && s.w[0] === aw.tok });
      });
      if (!adaylar.length) return;
      const sec = adaylar.find(x => x.ayniW) || adaylar[0];
      if (adaylar.some(x => x.s.m.birimind !== sec.s.m.birimind)) return;
      const p = products.find(x => x.birimind === sec.s.m.birimind);
      if (!p) return;
      out.push({ u, p, carpan: sec.carpan, extra: "Kaynak: " + sec.s.u.ad + " (" + ysCarpanYaz(sec.s.m.carpan) + ")" });
    });
    return out;
  }

  function ysPasifOneriAc() {
    const liste = ysPasifOneriListele();
    if (!liste.length) { ysEkranMsg("Aktif eşleşmelerle aynı adı taşıyan eşleşmemiş ürün bulunamadı.", "err"); return; }
    ysTopluGoster(liste, "Aktif eşleşmelerden öner", liste.length + " pasif ürün aktif eşleşmelerinle aynı ada sahip. Kontrol et, onayla.");
  }

  async function ysTopluAcIstek(yol, govde) {
    const res = await apiFetch(P.api + yol, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(govde) });
    const j = await res.json().catch(() => ({}));
    return { ok: res.ok && !!j.ok, hata: j.error || ("İşlem yapılamadı (" + res.status + ")") };
  }

  function ysTopluSatisaAc() {
    const liste = [];
    ysFiltreli().forEach(u => {
      const m = P.eslesme[ysAnahtar(u)];
      const p = m && products.find(x => x.birimind === m.birimind);
      if (p) liste.push({ u, p, carpan: m.carpan });
    });
    if (!liste.length) { ysEkranMsg("Satışa açılacak pasif ürün yok.", "err"); return; }
    $("ysTopluBaslik").textContent = "Toplu satışa aç";
    $("ysTopluBilgi").textContent = liste.length + " pasif ürün listeleniyor. Açmak istemediklerinin işaretini kaldır.";
    $("ysTopluFiyatSatir").hidden = false;
    $("ysTopluFiyat").checked = true;
    const ul = $("ysTopluListe");
    ul.innerHTML = "";
    const secili = new Set();
    const sayac = () => {
      $("ysTopluOnay").textContent = "Seçilenleri satışa aç (" + secili.size + ")";
      $("ysTopluOnay").disabled = secili.size === 0;
    };
    const gid = liste.map(({ u, p, carpan }) => {
      const g = ysGidecek(p.fiyat, carpan);
      const simdi = Number(u.fiyat);
      const ayni = simdi > 0 && Math.abs(g - simdi) < 0.005;
      return { g, simdi, ayni };
    });
    liste.forEach(({ u, p, carpan }, i) => {
      const { g, simdi, ayni } = gid[i];
      const li = ysEl("li", "ys-toplu-satir");
      const kutu = document.createElement("input");
      kutu.type = "checkbox";
      kutu.setAttribute("aria-label", u.ad);
      kutu.onchange = () => { if (kutu.checked) secili.add(i); else secili.delete(i); li.classList.toggle("cikar", !kutu.checked); sayac(); };
      li.appendChild(kutu);
      li.appendChild(ysEl("b", "ys-b", u.ad));
      li.appendChild(ysEl("span", "muted small", "→ " + ysVegaSatir(p)));
      li.appendChild(ysEl("span", "ys-gidecek", (simdi > 0 ? "Şimdi: " + tl(simdi) + " · " : "") + "Gidecek: " + tl(g) + (ayni ? " ✓" : "")));
      const sup = simdi > 0 && !ayni && supheliMi(null, simdi, g);
      if (sup) li.appendChild(ysEl("span", "ys-uyari", supheliUyari(P.kod, simdi, g)));
      bozukEkle(li, P.kod, simdi, g);
      kutu.checked = !sup;
      if (kutu.checked) secili.add(i); else li.classList.add("cikar");
      ul.appendChild(li);
    });
    sayac();
    $("ysTopluOnay").onclick = async () => {
      if (!secili.size) return;
      $("ysTopluOnay").disabled = true;
      const sec = liste.map((x, i) => ({ x, i })).filter(o => secili.has(o.i));
      const fiyatla = $("ysTopluFiyat").checked;
      const farkli = fiyatla ? sec.filter(o => !gid[o.i].ayni) : [];
      let fiyatGitti = 0;
      try {
        if (farkli.length) {
          const r = await ysTopluAcIstek("/gonder", { [P.gonderAlan]: farkli.map(o => ysAnahtar(o.x.u)) });
          const farkYok = !r.ok && /fiyat farki yok/i.test(r.hata);
          if (!r.ok && !farkYok) { ysEkranMsg("Fiyat güncellenemedi, hiçbir ürün açılmadı: " + r.hata, "err"); $("ysTopluDialog").close(); $("ysTopluOnay").disabled = false; return; }
          if (!farkYok) {
            fiyatGitti = farkli.length;
            farkli.forEach(o => { o.x.u.fiyat = gid[o.i].g; });
          }
        }
        let acilan = 0;
        for (let k = 0; k < sec.length; k += 200) {
          const parca = sec.slice(k, k + 200);
          const r = await ysTopluAcIstek("/aktif", { toplu: parca.map(o => ({ [P.alan]: ysAnahtar(o.x.u), aktif: true })) });
          if (!r.ok) {
            ysEkranMsg("Satışa açma yarıda kaldı: " + acilan + " ürün açıldı, " + fiyatGitti + " ürünün fiyatı güncellendi. Hata: " + r.hata, "err");
            ysListeCiz();
            $("ysTopluDialog").close();
            $("ysTopluOnay").disabled = false;
            return;
          }
          parca.forEach(o => { o.x.u.aktif = true; });
          acilan += parca.length;
        }
        ysEkranMsg(acilan + " ürün satışa açıldı" + (fiyatGitti ? ", " + fiyatGitti + " ürünün fiyatı güncellendi" : "") + "." + (P.kod === "ys" ? " Platformda görünmesi 15 dakikayı bulabilir." : " Birkaç dakika içinde görünür."), "ok");
        ysListeCiz();
        $("ysTopluDialog").close();
      } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); ysListeCiz(); $("ysTopluDialog").close(); }
      $("ysTopluOnay").disabled = false;
    };
    $("ysTopluDialog").showModal();
  }

  function ysTopluGoster(liste, baslik, bilgi) {
    $("ysTopluFiyatSatir").hidden = true;
    $("ysTopluBaslik").textContent = baslik;
    $("ysTopluBilgi").textContent = bilgi;
    const ul = $("ysTopluListe");
    ul.innerHTML = "";
    const secili = new Set();
    const sayac = () => {
      $("ysTopluOnay").textContent = "Seçilenleri onayla (" + secili.size + ")";
      $("ysTopluOnay").disabled = secili.size === 0;
    };
    liste.forEach(({ u, p, carpan, extra }, i) => {
      const li = ysEl("li", "ys-toplu-satir");
      const kutu = document.createElement("input");
      kutu.type = "checkbox";
      kutu.setAttribute("aria-label", u.ad);
      kutu.onchange = () => { if (kutu.checked) secili.add(i); else secili.delete(i); li.classList.toggle("cikar", !kutu.checked); sayac(); };
      li.appendChild(kutu);
      li.appendChild(ysEl("b", "ys-b", u.ad + (extra && !ysAktifMi(u) ? " · pasif" : "")));
      li.appendChild(ysEl("span", "muted small", "→ " + ysVegaSatir(p)));
      if (extra) li.appendChild(ysEl("span", "muted small", extra));
      const g = ysGidecek(p.fiyat, carpan);
      const simdi = Number(u.fiyat);
      const ayni = simdi > 0 && Math.abs(g - simdi) < 0.005;
      li.appendChild(ysEl("span", "ys-gidecek", (simdi > 0 ? "Şimdi: " + tl(simdi) + " · " : "") + ysCarpanYaz(carpan) + " · Gidecek: " + tl(g) + (ayni ? " ✓" : "")));
      const sup = simdi > 0 && !ayni && supheliMi(null, simdi, g);
      if (sup) li.appendChild(ysEl("span", "ys-uyari", supheliUyari(P.kod, simdi, g)));
      bozukEkle(li, P.kod, simdi, g);
      kutu.checked = !(extra && sup);
      if (kutu.checked) secili.add(i); else li.classList.add("cikar");
      ul.appendChild(li);
    });
    sayac();
    $("ysTopluOnay").onclick = async () => {
      if (!secili.size) return;
      $("ysTopluOnay").disabled = true;
      try {
        const toplu = liste.filter((x, i) => secili.has(i)).map(({ u, p, carpan }) => ({ [P.alan]: ysAnahtar(u), birimind: p.birimind, carpan, ad: u.ad, fiyat: u.fiyat }));
        const r = await ysEslesmeGonder({ toplu });
        if (!r.ok) { ysEkranMsg(r.hata, "err"); }
        else {
          toplu.forEach(t => ysKayit(t[P.alan], t.birimind, t.carpan, t.ad));
          ysEkranMsg(toplu.length + " ürün eşleşti.", "ok");
          ysListeCiz();
        }
        $("ysTopluDialog").close();
      } catch (e) { ysEkranMsg("Kasa bilgisayarına ulaşılamadı.", "err"); $("ysTopluDialog").close(); }
      $("ysTopluOnay").disabled = false;
    };
    $("ysTopluDialog").showModal();
  }

  function ysFarkSayac() {
    const n = [...$("ysFarkListe").querySelectorAll("input:checked")].length;
    $("ysGonderBtn").textContent = "Gönder (" + n + ")";
    $("ysGonderBtn").disabled = n === 0;
  }

  async function ysFarkAc(p) {
    P = p;
    $("ysFarkBaslik").textContent = P.ad + " fiyat farkları";
    $("ysFarkEkran").hidden = false;
    $("ysFarkListe").innerHTML = "";
    $("ysGonderBtn").hidden = false;
    ysFarkMsg("Fiyatlar karşılaştırılıyor…");
    $("ysFarkBilgi").textContent = "";
    try {
      const res = await apiFetch(P.api + "/fark?yenile=1", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { ysFarkMsg(j.error || ("Okunamadı (" + res.status + ")"), "err"); $("ysGonderBtn").hidden = true; return; }
      P.fark = j.farklar || [];
      ysYuvarlaAl(j);
      sinirAl(j);
      ysFarkMsg("");
      $("ysFarkBilgi").textContent = P.ad + " fiyatı = dükkan fiyatı + %" + kgFmt(P.zam) + ". İşaretli ürünlerin fiyatı " + P.de + " değişir.";
      const ul = $("ysFarkListe");
      ul.className = "list ys-liste ys-fark";
      if (!P.fark.length) { ul.appendChild(ysEl("li", "muted", "Fiyat farkı yok, hepsi güncel.")); $("ysGonderBtn").hidden = true; $("ysFarkHepsi").checked = false; return; }
      $("ysFarkHepsi").checked = !P.fark.some(f => supheliMi(f, f[P.fiyatAlan], f.hedef));
      P.fark.forEach(f => {
        const sup = supheliMi(f, f[P.fiyatAlan], f.hedef);
        const li = ysEl("li", sup ? "supheli" : "");
        const c = ysEl("input"); c.type = "checkbox"; c.checked = !sup; c.value = f[P.alan];
        c.onchange = ysFarkSayac;
        const g = ysEl("div", "ys-gov");
        g.appendChild(ysEl("b", "ys-b", f.ad));
        g.appendChild(ysEl("span", "ys-gidecek", tl(f[P.fiyatAlan]) + " → " + tl(f.hedef)));
        g.appendChild(ysEl("span", "muted small", " Vega: " + f.vegaAd + " " + ysCarpanYaz(f.carpan) + " · " + P.etiket + " " + f[P.alan]));
        if (sup) g.appendChild(ysEl("span", "ys-uyari", supheliUyari(P.kod, f[P.fiyatAlan], f.hedef)));
        bozukEkle(g, P.kod, f[P.fiyatAlan], f.hedef);
        li.appendChild(c); li.appendChild(g);
        ul.appendChild(li);
      });
      ysFarkSayac();
    } catch (e) { ysFarkMsg("Kasa bilgisayarına ulaşılamadı.", "err"); $("ysGonderBtn").hidden = true; }
  }

  async function ysFarkGonder() {
    const skular = [...$("ysFarkListe").querySelectorAll("input:checked")].map(c => c.value);
    if (!skular.length) return;
    $("ysGonderBtn").disabled = true;
    ysFarkMsg("Gönderiliyor…");
    try {
      const res = await apiFetch(P.api + "/gonder", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ [P.gonderAlan]: skular }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        ysFarkMsg(j.gonderilen + " ürünün fiyatı gönderildi." + P.gecikme, "ok");
        $("ysGonderBtn").hidden = true;
        $("ysFarkListe").innerHTML = "";
        return;
      }
      ysFarkMsg(j.error || ("Gönderilemedi (" + res.status + ")"), "err");
    } catch (e) { ysFarkMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    $("ysGonderBtn").disabled = false;
  }

  let bekleyen = { satirlar: [], bilinmeyen: { ys: 0, tgo: 0 } };
  let bekleyenTimer = null;

  function bekleyenMsg(t, k) { $("bekleyenMsg").textContent = t || ""; $("bekleyenMsg").className = "msg " + (k || ""); }

  function bekleyenKur() {
    if (!(me && me.giris && me.rol === "yonetici")) return;
    bekleyenYukle();
    uyumYukle();
    if (bekleyenTimer) return;
    bekleyenTimer = setInterval(() => { if (document.visibilityState === "visible") { bekleyenYukle(); uyumYukle(); } }, 120000);
  }

  function bekleyenOzet() {
    const n = bekleyen.satirlar.length;
    const b = (Number(bekleyen.bilinmeyen.ys) || 0) + (Number(bekleyen.bilinmeyen.tgo) || 0);
    const sp = bekleyen.satirlar.filter(x => supheliMi(x, x.eski, x.yeni)).length;
    $("bekleyenDurum").textContent = n ? n + " ürünün fiyatı kasada değişmiş, platformlara gitmedi" + (sp ? " (" + sp + " tanesinde büyük fark)" : "") + "." : "Bekleyen güncelleme yok.";
    $("bekleyenBilgi").textContent = b ? b + " eşleşmenin platform fiyatı bilinmiyor; Ürünleri eşleştir ekranını bir kez açınca öğrenilir." : "";
    $("bekleyenBilgi").hidden = !b;
    rozetGuncelle();
  }

  let uyumSatirlar = [];
  let uyumClHata = "";
  let uyumIsliyor = false;
  let uyumSonYukleme = 0;

  function rozetGuncelle() {
    const yon = !!(me && me.giris && me.rol === "yonetici");
    const n = yon ? bekleyen.satirlar.length + uyumSatirlar.length : 0;
    $("ayarRozet").textContent = n > 99 ? "99+" : String(n);
    $("ayarRozet").hidden = !n;
  }

  function uyumMsg(t, k) { $("uyumMsg").textContent = t || ""; $("uyumMsg").className = "msg " + (k || ""); }

  function uyumAyrinti(x) {
    if (x.tur === "terazi") {
      const cl = Array.isArray(x.cl) ? x.cl : [];
      const ayni = cl.length > 0 && cl.every(c => Math.abs(c.fiyat - cl[0].fiyat) < 0.005);
      const terazi = ayni
        ? tl(cl[0].fiyat) + " (PLU " + cl.map(c => c.plu).join(", ") + ")"
        : cl.map(c => "PLU " + c.plu + ": " + tl(c.fiyat)).join(", ");
      return "Kasa: " + tl(x.vegaFiyat) + "/kg · Terazi: " + terazi;
    }
    const olcu = x.agirlik > 0 ? " (" + kgFmt(x.agirlik) + " kg)" : (x.carpan > 0 && x.carpan !== 1 ? " (×" + kgFmt(x.carpan) + ")" : "");
    return x.birim + olcu + " şu an " + tl(x.simdi) + " · olması gereken " + tl(x.beklenen) + " (ana " + x.anaBirim + " " + tl(x.anaFiyat) + ")";
  }

  function uyumCiz() {
    const ul = $("uyumListe");
    ul.innerHTML = "";
    uyumSatirlar.forEach(x => {
      const li = ysEl("li", "");
      li.appendChild(ysEl("b", "ys-b", x.ad || x.anahtar));
      li.appendChild(ysEl("p", "muted small uyum-satir", uyumAyrinti(x)));
      const isl = ysEl("div", "ys-islem");
      const bil = ysEl("button", "btn ghost", "Bilerek");
      bil.type = "button";
      bil.onclick = () => uyumBilerek([x.anahtar], false);
      const duz = ysEl("button", "btn primary", "Unutulmuş, düzelt");
      duz.type = "button";
      duz.onclick = () => uyumDuzelt(x);
      isl.appendChild(bil); isl.appendChild(duz);
      li.appendChild(isl);
      ul.appendChild(li);
    });
    $("uyumHepsiBtn").hidden = uyumSatirlar.length < 2;
    let d = uyumSatirlar.length ? uyumSatirlar.length + " üründe fiyat uyumsuz." : "Uyumsuz fiyat yok.";
    if (uyumClHata) d += " Terazi fiyatları okunamadı: " + uyumClHata;
    $("uyumDurum").textContent = d;
  }

  async function uyumYukle(zorla) {
    const yon = !!(me && me.giris && me.rol === "yonetici");
    if (!yon) { $("uyumCard").hidden = true; uyumSatirlar = []; rozetGuncelle(); return; }
    if (!zorla && Date.now() - uyumSonYukleme < 240000) return;
    uyumSonYukleme = Date.now();
    try {
      const res = await apiFetch("api/uyumsuz", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { $("uyumCard").hidden = true; uyumSatirlar = []; rozetGuncelle(); return; }
      uyumSatirlar = Array.isArray(j.satirlar) ? j.satirlar : [];
      uyumClHata = j.clHata || "";
      $("uyumCard").hidden = false;
      uyumCiz();
      rozetGuncelle();
    } catch (e) { }
  }

  async function uyumBilerek(anahtarlar, hepsi) {
    if (uyumIsliyor) return;
    if (hepsi && !confirm(anahtarlar.length + " uyumsuzluk bilerek yapılmış sayılsın mı? Bu fiyatlar için bir daha sorulmaz; kasada fiyat yine değişirse tekrar listelenir.")) return;
    uyumIsliyor = true;
    uyumMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/uyumsuz/bilerek", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ anahtarlar }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        uyumSatirlar = uyumSatirlar.filter(x => !anahtarlar.includes(x.anahtar));
        uyumCiz();
        rozetGuncelle();
        uyumMsg(j.adet + " uyumsuzluk bilerek olarak işaretlendi.", "ok");
      } else uyumMsg(j.error || ("İşlem yapılamadı (" + res.status + ")"), "err");
    } catch (e) { uyumMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    uyumIsliyor = false;
  }

  async function uyumDuzelt(x) {
    if (uyumIsliyor) return;
    const soru = x.tur === "terazi"
      ? x.ad + ": Terazilere kasadaki fiyat (" + tl(x.vegaFiyat) + ") gönderilsin mi?"
      : x.ad + ": " + x.birim + " fiyatı " + tl(x.beklenen) + " yapılsın mı?";
    if (!confirm(soru)) return;
    uyumIsliyor = true;
    uyumMsg("Düzeltiliyor…");
    try {
      const res = await apiFetch("api/uyumsuz/duzelt", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ anahtar: x.anahtar }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) uyumMsg(j.mesaj || "Düzeltildi.", "ok");
      else uyumMsg(j.error || ("Düzeltilemedi (" + res.status + ")"), "err");
    } catch (e) { uyumMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    uyumIsliyor = false;
    await uyumYukle(true);
    bekleyenYukle();
  }

  async function bekleyenYukle() {
    const yon = !!(me && me.giris && me.rol === "yonetici");
    if (!yon) { $("bekleyenCard").hidden = true; bekleyen = { satirlar: [], bilinmeyen: { ys: 0, tgo: 0 } }; rozetGuncelle(); return; }
    try {
      const res = await apiFetch("api/bekleyen", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { $("bekleyenCard").hidden = true; bekleyen = { satirlar: [], bilinmeyen: { ys: 0, tgo: 0 } }; rozetGuncelle(); return; }
      sinirAl(j);
      bekleyen = { satirlar: Array.isArray(j.satirlar) ? j.satirlar : [], bilinmeyen: j.bilinmeyen || { ys: 0, tgo: 0 } };
      $("bekleyenCard").hidden = false;
      bekleyenOzet();
      if (!$("bekleyenEkran").hidden) bekleyenCiz();
    } catch (e) { }
  }

  function bekleyenSayac() {
    const n = $("bekleyenListe").querySelectorAll("input:checked").length;
    $("bekleyenGonderBtn").disabled = n === 0;
    $("bekleyenYoksayBtn").disabled = n === 0;
  }

  function bekleyenCiz() {
    const ul = $("bekleyenListe");
    ul.innerHTML = "";
    const s = bekleyen.satirlar;
    $("bekleyenBos").hidden = s.length > 0;
    $("bekleyenIslem").hidden = !s.length;
    [["ys", "Yemeksepeti"], ["tgo", "Trendyol Go"]].forEach(([kod, ad]) => {
      const r = s.filter(x => x.platform === kod);
      if (!r.length) return;
      ul.appendChild(ysEl("li", "bk-baslik", ad));
      r.forEach(x => {
        const sup = supheliMi(x, x.eski, x.yeni);
        const li = ysEl("li", sup ? "supheli" : "");
        const c = ysEl("input"); c.type = "checkbox"; c.checked = !sup; c.value = x.anahtar; c.dataset.plat = kod;
        c.onchange = bekleyenSayac;
        const g = ysEl("div", "ys-gov");
        g.appendChild(ysEl("b", "ys-b", x.ad || x.anahtar));
        g.appendChild(ysEl("span", "ys-gidecek", tl(x.eski) + " → " + tl(x.yeni)));
        g.appendChild(ysEl("span", "muted small", " Vega: " + x.vegaAd + (x.vegaBirim ? " · " + x.vegaBirim : "")));
        if (sup) g.appendChild(ysEl("span", "ys-uyari", supheliUyari(kod, x.eski, x.yeni)));
        bozukEkle(g, kod, x.eski, x.yeni);
        li.appendChild(c); li.appendChild(g);
        ul.appendChild(li);
      });
    });
    bekleyenSayac();
  }

  async function bekleyenAc() {
    $("bekleyenEkran").hidden = false;
    bekleyenMsg("");
    await bekleyenYukle();
    bekleyenCiz();
  }

  function bekleyenSecim() {
    const o = { ys: [], tgo: [] };
    $("bekleyenListe").querySelectorAll("input:checked").forEach(c => { if (o[c.dataset.plat]) o[c.dataset.plat].push(c.value); });
    return o;
  }

  async function bekleyenGonder() {
    const sec = bekleyenSecim();
    if (!sec.ys.length && !sec.tgo.length) return;
    $("bekleyenGonderBtn").disabled = true;
    $("bekleyenYoksayBtn").disabled = true;
    bekleyenMsg("Gönderiliyor…");
    try {
      const res = await apiFetch("api/bekleyen/gonder", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(sec) });
      const j = await res.json().catch(() => ({}));
      if (j.ys || j.tgo) {
        const parca = [];
        [["ys", "Yemeksepeti"], ["tgo", "Trendyol Go"]].forEach(([k, ad]) => {
          const r = j[k];
          if (!r) return;
          if (r.hata) parca.push(ad + " gönderilemedi: " + r.hata);
          else if (r.gonderilen) parca.push(ad + ": " + r.gonderilen + " ürünün fiyatı gönderildi.");
        });
        bekleyenMsg(parca.join(" "), j.ok ? "ok" : "err");
      } else bekleyenMsg(j.error || ("Gönderilemedi (" + res.status + ")"), "err");
    } catch (e) { bekleyenMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    await bekleyenYukle();
    bekleyenCiz();
  }

  async function bekleyenYoksay() {
    const sec = bekleyenSecim();
    const n = sec.ys.length + sec.tgo.length;
    if (!n) return;
    if (!confirm(n + " ürünün fiyat farkı yok sayılsın mı? Platformlara gönderilmez; kasada fiyat yine değişirse tekrar listelenir.")) return;
    $("bekleyenGonderBtn").disabled = true;
    $("bekleyenYoksayBtn").disabled = true;
    bekleyenMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/bekleyen/yoksay", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(sec) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) bekleyenMsg(j.sayi + " ürün yok sayıldı.", "ok");
      else bekleyenMsg(j.error || ("İşlem yapılamadı (" + res.status + ")"), "err");
    } catch (e) { bekleyenMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
    await bekleyenYukle();
    bekleyenCiz();
  }

  const carpanTarih = () => { const d = new Date(); const z = n => String(n).padStart(2, "0"); return d.getFullYear() + "-" + z(d.getMonth() + 1) + "-" + z(d.getDate()); };
  const carpanSayi = n => (n == null ? "" : Number(n).toLocaleString("tr-TR", { minimumFractionDigits: 2, maximumFractionDigits: 2 }));

  async function carpanAc(p) {
    P = p;
    $("carpanBaslik").textContent = P.ad + " — çarpanlı ürünler";
    $("carpanEkran").hidden = false;
    $("carpanListe").innerHTML = "";
    $("carpanIndirBtn").hidden = true;
    $("carpanBilgi").textContent = "";
    carpanMsg("Okunuyor…");
    try {
      const res = await apiFetch(P.api + "/carpanli", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { carpanMsg(j.error || ("Okunamadı (" + res.status + ")"), "err"); return; }
      sinirAl(j);
      P.carpanli = Array.isArray(j.satirlar) ? j.satirlar : [];
      carpanMsg("");
      const ul = $("carpanListe");
      ul.className = "list ys-liste";
      if (!P.carpanli.length) { ul.appendChild(ysEl("li", "muted", "Çarpanı 1'den farklı eşleşme yok.")); return; }
      $("carpanBilgi").textContent = "Toplam " + P.carpanli.length + " ürün. Platform birimi (kg / 250 g) değişirse buradan kontrol et.";
      $("carpanIndirBtn").hidden = false;
      let son = null;
      const sayim = {};
      P.carpanli.forEach(x => { sayim[x.carpan] = (sayim[x.carpan] || 0) + 1; });
      P.carpanli.forEach(x => {
        if (x.carpan !== son) {
          son = x.carpan;
          const b = ysEl("li", "bk-baslik", ysCarpanYaz(x.carpan) + " (" + sayim[x.carpan] + " ürün)");
          ul.appendChild(b);
        }
        const sup = supheliMi(x, x.sonFiyat, x.hedef);
        const li = ysEl("li", sup ? "supheli" : "");
        li.appendChild(ysEl("b", "ys-b", x.ad || x.anahtar));
        li.appendChild(ysEl("span", "muted small", P.etiket + " " + x.anahtar));
        li.appendChild(ysEl("span", "muted small", "Vega: " + x.vegaAd + (x.vegaBirim ? " · " + x.vegaBirim : "") + (x.vegaFiyat != null ? " · " + tl(x.vegaFiyat) : "")));
        li.appendChild(ysEl("span", "ys-gidecek", "Gidecek: " + (x.hedef != null ? tl(x.hedef) : "bilinmiyor")));
        li.appendChild(ysEl("span", "muted small", "Platformda son: " + (x.sonFiyat != null ? tl(x.sonFiyat) : "bilinmiyor")));
        if (sup) li.appendChild(ysEl("span", "ys-uyari", supheliUyari(P.kod, x.sonFiyat, x.hedef)));
        bozukEkle(li, P.kod, x.sonFiyat, x.hedef);
        ul.appendChild(li);
      });
    } catch (e) { carpanMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  function carpanMsg(t, k) { $("carpanMsg").textContent = t || ""; $("carpanMsg").className = "msg " + (k || ""); }

  function carpanCsv() {
    const m = s => { s = String(s == null ? "" : s); if (/^[=+@\t\r]/.test(s)) s = "'" + s; return /[;"\r\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
    const satir = [["Platform", "Kod", "Ürün", "Çarpan", "Vega ürünü", "Birim", "Vega fiyatı", "Gidecek", "Platformda son", "Eşleştirme tarihi", "Eşleştiren"]];
    P.carpanli.forEach(x => satir.push([P.ad, x.anahtar, x.ad, Number(x.carpan).toLocaleString("tr-TR", { maximumFractionDigits: 4 }), x.vegaAd, x.vegaBirim, carpanSayi(x.vegaFiyat), carpanSayi(x.hedef), carpanSayi(x.sonFiyat), x.tarih ? String(x.tarih).replace("T", " ") : "", x.kim]));
    const icerik = "\ufeff" + satir.map(r => r.map(m).join(";")).join("\r\n") + "\r\n";
    const url = URL.createObjectURL(new Blob([icerik], { type: "text/csv;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = (P.kod === "tgo" ? "trendyol" : "yemeksepeti") + "-carpanli-" + carpanTarih() + ".csv";
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 2000);
  }

  function ysBagla() {
    $("ysCarpanBtn").onclick = () => carpanAc(ys);
    $("tgoCarpanBtn").onclick = () => carpanAc(tgo);
    $("carpanGeri").onclick = () => { $("carpanEkran").hidden = true; };
    $("carpanIndirBtn").onclick = carpanCsv;
    $("ysEslestirBtn").onclick = () => ysEkraniAc(ys);
    $("ysFarkBtn").onclick = () => ysFarkAc(ys);
    $("tgoEslestirBtn").onclick = () => ysEkraniAc(tgo);
    $("tgoFarkBtn").onclick = () => ysFarkAc(tgo);
    $("ysGeri").onclick = () => { $("ysEkran").hidden = true; platDurumYukle(P); bekleyenYukle(); };
    $("ysFarkGeri").onclick = () => { $("ysFarkEkran").hidden = true; platDurumYukle(P); bekleyenYukle(); };
    $("bekleyenAcBtn").onclick = bekleyenAc;
    $("uyumHepsiBtn").onclick = () => uyumBilerek(uyumSatirlar.map(x => x.anahtar), true);
    $("bildirimBtn").onclick = bildirimDegistir;
    $("yedekBtn").onclick = yedekAl;
    $("bildirimDeneBtn").onclick = bildirimDene;
    $("bekleyenGeri").onclick = () => { $("bekleyenEkran").hidden = true; bekleyenYukle(); };
    $("bekleyenGonderBtn").onclick = bekleyenGonder;
    $("bekleyenYoksayBtn").onclick = bekleyenYoksay;
    $("ysAra").oninput = () => { P.ara = $("ysAra").value; P.say = 50; ysListeCiz(); };
    $("ysDahaBtn").onclick = () => { P.say += 50; ysListeCiz(); };
    $("ysTopluBtn").onclick = ysTopluAc;
    $("ysPasifOneriBtn").onclick = ysPasifOneriAc;
    $("ysTopluAcBtn").onclick = ysTopluSatisaAc;
    $("ysTopluVazgec").onclick = () => $("ysTopluDialog").close();
    $("ysFarkHepsi").onchange = () => { $("ysFarkListe").querySelectorAll("input").forEach(c => { c.checked = $("ysFarkHepsi").checked; }); ysFarkSayac(); };
    $("ysGonderBtn").onclick = ysFarkGonder;
  }

  let priceSel = null;
  const priceLog = [];

  const MENU = [["hesap", "🧮 Hesap", false], ["sorgu", "🔎 Sorgu", false], ["urunler", "📋 Ürünler", false], ["terazi", "⚖️ Terazi", false], ["fiyat", "₺ Fiyat", ["fiyat", "etiket", "ekle"]], ["ekle", "＋ Ekle", ["ekle"]], ["stok", "📦 Stok", ["stok"]], ["icerik", "🥜 İçerik", ["icerik"]], ["fatura", "🧾 Fatura", ["fatura"]]];

  const sekmeIzinli = yetki => !yetki || yetki.some(can);

  function menuUygula() {
    const gizli = store.get("gizliSekmeler", []);
    MENU.forEach(([k, , yetki]) => {
      const b = document.querySelector('.tabs button[data-tab="' + k + '"]');
      if (b) b.hidden = !sekmeIzinli(yetki) || gizli.includes(k);
    });
    const aktif = document.querySelector(".tabs button.active");
    if (aktif && aktif.hidden) switchTab("ayarlar");
  }

  function menuAyarKur() {
    const box = $("menuAyar");
    box.innerHTML = "";
    const gizli = store.get("gizliSekmeler", []);
    MENU.forEach(([k, ad, yetki]) => {
      if (!sekmeIzinli(yetki)) return;
      const l = document.createElement("label");
      l.className = "check";
      l.innerHTML = '<input type="checkbox"> <span></span>';
      l.querySelector("span").textContent = ad;
      const c = l.querySelector("input");
      c.checked = !gizli.includes(k);
      c.onchange = () => {
        const g = store.get("gizliSekmeler", []).filter(x => x !== k);
        if (!c.checked) g.push(k);
        store.set("gizliSekmeler", g);
        menuUygula();
      };
      box.appendChild(l);
    });
  }

  let ogrAktif = null;
  let ogrBasladi = false;

  function ogrAdimlar() {
    const nav = k => '.tabs button[data-tab="' + k + '"]';
    const ad = me && me.ad ? me.ad : "";
    let fiyatMetin = "";
    if (can("fiyat")) fiyatMetin += "Ürün fiyatını değiştirebilirsin. Değişen fiyat kasaya ve terazilere gider. ";
    else fiyatMetin += "Ürünlerin fiyatına buradan bakarsın. ";
    if (can("etiket")) fiyatMetin += "Raf etiketi de basabilirsin.";
    const tum = [
      { baslik: ad ? "Hoş geldin " + ad : "Hoş geldin", metin: "Bu uygulamayla barkod okutup ürünün fiyatını görürsün. Aldığın ürünleri sepete ekleyip toplamı hesaplarsın. Şimdi kısaca gezelim." },
      { hedef: "#startScan", baslik: "Barkod Okut", metin: "Buna basınca kamera açılır. Okuttuğun ürün sepete eklenir." },
      { hedef: "#manualInput", baslik: "Elle yaz", metin: "Barkodu elle yazabilirsin. Ürünün adını yazıp da arayabilirsin. Terazi ürünleri listenin en üstünde çıkar." },
      { hedef: ".totalbar", baslik: "Toplam tutar", metin: "Sepetin toplamı burada yazar. Temizle düğmesi sepeti boşaltır." },
      { hedef: nav("sorgu"), baslik: "Fiyat Sorgu", metin: "Kamera açık kalır. Okuttuğun ürünün fiyatı büyük yazılır. Müşteriye göstermek için çok iyidir." },
      { hedef: nav("urunler"), baslik: "Ürünler", metin: "Bütün ürünlerin listesi burada. Arayıp ürüne dokunursan sepete eklenir." },
      { hedef: nav("terazi"), baslik: "Terazi", metin: "Terazi ürünleri burada. Solda terazideki PLU numarası, yanında adı ve fiyatı yazar." + (fiyatSekmesi() ? " Ürüne dokunursan fiyatını değiştirebilirsin." : "") },
      { hedef: nav("fiyat"), baslik: "Fiyat", metin: fiyatMetin },
      { hedef: nav("ekle"), baslik: "Ekle", metin: "Listede olmayan yeni bir ürünü buradan eklersin." },
      { hedef: nav("stok"), baslik: "Stok", metin: "Dükkana gelen malın adedini buradan yazarsın. Stok kendiliğinden artar." },
      { hedef: nav("icerik"), baslik: "İçerik", metin: "Terazi etiketlerinde çıkan içindekiler ve alerjen yazılarını buradan düzenlersin." },
      { hedef: nav("ayarlar"), baslik: "Ayarlar", metin: "Şifreni buradan değiştirirsin. Çıkış da burada. Alt menüde hangi sekmelerin görüneceğini seçebilirsin. Bu öğreticiyi de buradan tekrar açarsın." },
      { baslik: "Hazırsın", metin: "Bir şey yanlış giderse yöneticiye sor. İyi çalışmalar!" }
    ];
    return tum.filter(s => {
      if (!s.hedef) return true;
      const el = document.querySelector(s.hedef);
      if (!el || el.hidden) return false;
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  }

  function ogrBitir() {
    const o = ogrAktif;
    if (!o) return;
    ogrAktif = null;
    window.removeEventListener("resize", o.yerles);
    window.removeEventListener("orientationchange", o.yerles);
    window.removeEventListener("scroll", o.yerles, true);
    document.removeEventListener("keydown", o.tus, true);
    o.kat.remove();
    window.scrollTo(0, o.scrollY);
    if (me && me.eposta) store.set("ogretici:" + me.eposta, true);
    if (o.onceki && o.onceki.focus) { try { o.onceki.focus(); } catch (e) { } }
  }

  function ogrBaslat() {
    if (ogrAktif || !me || !me.giris) return;
    const giris = $("giris");
    if (giris && !giris.hidden) return;
    switchTab("hesap");
    const adimlar = ogrAdimlar();
    if (!adimlar.length) return;

    const kat = document.createElement("div");
    kat.className = "ogr";
    kat.innerHTML = '<div class="ogr-dim"></div><div class="ogr-spot"></div>' +
      '<div class="ogr-kart" role="dialog" aria-modal="true" aria-labelledby="ogrBaslik">' +
      '<div class="ogr-ust"><b id="ogrBaslik"></b><span class="muted small ogr-say"></span></div>' +
      '<p class="ogr-metin" aria-live="polite"></p>' +
      '<div class="ogr-alt"><button class="btn sm ogr-atla" type="button">Atla</button><span class="ogr-bos"></span>' +
      '<button class="btn sm ogr-geri" type="button">Geri</button><button class="btn sm primary ogr-ileri" type="button">İleri</button></div></div>';
    document.body.appendChild(kat);

    const dim = kat.querySelector(".ogr-dim");
    const spot = kat.querySelector(".ogr-spot");
    const kart = kat.querySelector(".ogr-kart");
    const bas = kat.querySelector("#ogrBaslik");
    const say = kat.querySelector(".ogr-say");
    const metin = kat.querySelector(".ogr-metin");
    const atla = kat.querySelector(".ogr-atla");
    const geri = kat.querySelector(".ogr-geri");
    const ileri = kat.querySelector(".ogr-ileri");
    let i = 0;

    function yerles() {
      const s = adimlar[i];
      const vw = document.documentElement.clientWidth;
      const vh = window.innerHeight;
      const m = 12;
      const gen = Math.min(340, vw - 2 * m);
      kart.style.width = gen + "px";
      const kh = kart.offsetHeight;
      const el = s.hedef ? document.querySelector(s.hedef) : null;
      const r = el ? el.getBoundingClientRect() : null;
      if (!r || !r.width || !r.height) {
        dim.hidden = false;
        spot.hidden = true;
        kart.style.left = Math.max(m, (vw - gen) / 2) + "px";
        kart.style.top = Math.max(m, (vh - kh) / 2) + "px";
        return;
      }
      dim.hidden = true;
      spot.hidden = false;
      const p = 6;
      const x = Math.max(0, r.left - p), y = Math.max(0, r.top - p);
      const w = Math.min(vw, r.right + p) - x, h = Math.min(vh, r.bottom + p) - y;
      spot.style.left = x + "px";
      spot.style.top = y + "px";
      spot.style.width = w + "px";
      spot.style.height = h + "px";
      const alt = vh - (y + h) - m, ust = y - m;
      let top;
      if (alt >= kh + 8) top = y + h + 8;
      else if (ust >= kh + 8) top = y - kh - 8;
      else top = alt >= ust ? vh - kh - m : m;
      top = Math.min(Math.max(m, top), Math.max(m, vh - kh - m));
      let left = r.left + r.width / 2 - gen / 2;
      left = Math.min(Math.max(m, left), vw - gen - m);
      kart.style.left = left + "px";
      kart.style.top = top + "px";
    }

    function goster() {
      const s = adimlar[i];
      bas.textContent = s.baslik;
      metin.textContent = s.metin;
      say.textContent = (i + 1) + " / " + adimlar.length;
      geri.hidden = i === 0;
      ileri.textContent = i === adimlar.length - 1 ? "Bitir" : "İleri";
      const el = s.hedef ? document.querySelector(s.hedef) : null;
      if (el) el.scrollIntoView({ block: "center" });
      yerles();
      requestAnimationFrame(yerles);
      setTimeout(yerles, 250);
      ileri.focus();
    }

    function tus(e) {
      if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); ogrBitir(); return; }
      if (e.key === "Tab") {
        const d = [atla, geri, ileri].filter(b => !b.hidden);
        const k = d.indexOf(document.activeElement);
        e.preventDefault();
        d[(k + (e.shiftKey ? d.length - 1 : 1)) % d.length].focus();
      }
    }

    atla.onclick = () => ogrBitir();
    geri.onclick = () => { if (i > 0) { i--; goster(); } };
    ileri.onclick = () => { if (i >= adimlar.length - 1) ogrBitir(); else { i++; goster(); } };

    ogrAktif = { kat, yerles, tus, scrollY: window.scrollY, onceki: document.activeElement };
    window.addEventListener("resize", yerles);
    window.addEventListener("orientationchange", yerles);
    window.addEventListener("scroll", yerles, true);
    document.addEventListener("keydown", tus, true);
    goster();
  }

  function ogrOtomatik() {
    if (ogrBasladi || !me || !me.giris || me.rol !== "kullanici") return;
    if (store.get("ogretici:" + me.eposta, false)) return;
    ogrBasladi = true;
    setTimeout(() => {
      if (ogrAktif || !me || !me.giris) return;
      const giris = $("giris");
      if (giris && !giris.hidden) { ogrBasladi = false; return; }
      ogrBaslat();
    }, 600);
  }

  function updatePriceTab() {
    menuUygula();
    menuAyarKur();
    window.addEventListener("online", () => { if (!live) startLive(); });
    $("guncelleCard").hidden = !live || !(me && me.rol === "yonetici");
    $("devirBox").hidden = !can("devir");
    hesapCiz();
    if (can("ekle")) loadLists();
    ogrOtomatik();
  }

  async function appGuncelle() {
    $("guncelleBtn").disabled = true;
    $("guncelleMsg").textContent = "Güncelleniyor, bekleyin…";
    $("guncelleMsg").className = "msg";
    try {
      const res = await apiFetch("api/guncelle", { method: "POST" });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        $("guncelleMsg").textContent = "Güncellendi, uygulama yenileniyor…";
        $("guncelleMsg").className = "msg ok";
        try { if (window.caches) { const ks = await caches.keys(); await Promise.all(ks.map(k => caches.delete(k))); } } catch (e) { }
        setTimeout(() => location.reload(), 800);
        return;
      }
      $("guncelleMsg").textContent = j.error || j.mesaj || "Güncellenemedi.";
      $("guncelleMsg").className = "msg err";
    } catch (e) {
      $("guncelleMsg").textContent = "Kasa bilgisayarına ulaşılamadı.";
      $("guncelleMsg").className = "msg err";
    }
    $("guncelleBtn").disabled = false;
  }

  async function sunucuYenidenBaslat() {
    if (!confirm("Sunucu yeniden başlatılsın mı? 30-60 saniye kimse uygulamayı kullanamaz.")) return;
    const msg = (t, k) => { $("guncelleMsg").textContent = t; $("guncelleMsg").className = "msg " + (k || ""); };
    $("yenidenBtn").disabled = true;
    $("guncelleBtn").disabled = true;
    try {
      const res = await apiFetch("api/yeniden-baslat", { method: "POST" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) { msg(j.error || ("Yeniden başlatılamadı (" + res.status + ")"), "err"); $("yenidenBtn").disabled = false; $("guncelleBtn").disabled = false; return; }
    } catch (e) {
      msg("Kasa bilgisayarına ulaşılamadı.", "err"); $("yenidenBtn").disabled = false; $("guncelleBtn").disabled = false; return;
    }
    msg("Yeniden başlatılıyor, bekleyin…");
    const bas = Date.now();
    await new Promise(r => setTimeout(r, 8000));
    while (Date.now() - bas < 180000) {
      try {
        const r = await fetch("api/ben", { cache: "no-store", credentials: "same-origin" });
        const j = await r.json().catch(() => null);
        if (r.ok && j && j.ok) {
          msg("Sunucu açıldı, uygulama yenileniyor…", "ok");
          try { if (window.caches) { const ks = await caches.keys(); await Promise.all(ks.map(k => caches.delete(k))); } } catch (e) { }
          setTimeout(() => location.reload(), 800);
          return;
        }
      } catch (e) { }
      msg("Yeniden başlatılıyor, bekleyin… (" + Math.round((Date.now() - bas) / 1000) + " sn)");
      await new Promise(r => setTimeout(r, 4000));
    }
    msg("Sunucu 3 dakikadır açılmadı. Kasa bilgisayarında sunucu.log dosyasına bakın ya da PowerShell'den yeniden başlatın.", "err");
    $("yenidenBtn").disabled = false;
    $("guncelleBtn").disabled = false;
  }

  function fMsg(text, kind) {
    $("fMsg").textContent = text || "";
    $("fMsg").className = "msg " + (kind || "");
  }

  let unitData = null;

  const unitFactor = u => (u.agirlik > 0 ? u.agirlik : (u.carpan > 0 ? u.carpan : 1));
  const unitLabel = u => [u.birim, u.agirlik > 0 ? kgFmt(u.agirlik) + " kg" : "", u.barkod].filter(Boolean).join(" · ");

  function recalcUnits() {
    if (!unitData || unitData.birimler.length < 2) return;
    const main = unitData.birimler[0];
    const m = parseFloat(String($("fNew").value).replace(/\./g, "").replace(",", "."));
    unitData.birimler.slice(1).forEach(u => {
      const inp = $("fu-" + u.ind);
      if (!inp || inp.dataset.touched) return;
      inp.value = m > 0 ? String(round2(m / unitFactor(main) * unitFactor(u))).replace(".", ",") : "";
    });
  }

  let platSatirlar = [];

  function platMsg(t, k) { $("fPlatMsg").textContent = t || ""; $("fPlatMsg").className = "msg " + (k || ""); }

  function platTemizle() {
    platSatirlar = [];
    $("fPlatBox").hidden = true;
    $("fPlatListe").innerHTML = "";
    platMsg("");
  }

  function platSatirlariCiz() {
    const ul = $("fPlatListe");
    ul.innerHTML = "";
    platSatirlar.forEach(s => {
      const p = s.platform === "tgo" ? tgo : ys;
      const li = ysEl("li");
      const ust = ysEl("div");
      ust.appendChild(ysEl("b", "ys-b", s.ad || s.anahtar));
      ust.appendChild(ysEl("span", "muted small", p.ad + " · " + ysCarpanYaz(s.carpan)));
      const durum = s.aktif === true ? "Satışta" : s.aktif === false ? "Satışta değil" : "Durum bilinmiyor";
      ust.appendChild(ysEl("span", "plat-durum" + (s.aktif === false ? " kapali" : ""), durum));
      li.appendChild(ust);
      const isl = ysEl("div", "ys-islem");
      if (s.aktif !== false) {
        const b = ysEl("button", "btn", "Satıştan kaldır"); b.type = "button";
        b.onclick = () => platSatirDegistir(s, false);
        isl.appendChild(b);
      }
      if (s.aktif !== true) {
        const b = ysEl("button", "btn", "Satışa aç"); b.type = "button";
        b.onclick = () => platSatirDegistir(s, true);
        isl.appendChild(b);
      }
      li.appendChild(isl);
      ul.appendChild(li);
    });
    $("fPlatBox").hidden = !platSatirlar.length;
  }

  async function platSatirDegistir(s, aktif) {
    const p = s.platform === "tgo" ? tgo : ys;
    if (!aktif && !confirm((s.ad || s.anahtar) + " " + p.de + " satıştan kaldırılsın mı?")) return;
    platMsg("Gönderiliyor…");
    try {
      const r = await platAktifIstek(p, s.anahtar, aktif);
      if (!r.ok) { platMsg(r.hata, "err"); return; }
      s.aktif = aktif;
      const u = p.urunler.find(x => x[p.alan] === s.anahtar);
      if (u) u.aktif = aktif;
      platSatirlariCiz();
      platMsg((s.ad || s.anahtar) + (aktif ? " satışa açıldı." : " satıştan kaldırıldı."), "ok");
    } catch (e) { platMsg("Kasa bilgisayarına ulaşılamadı.", "err"); }
  }

  async function platUrunYukle(urun, stok) {
    if (!can("fiyat") || !stok) return;
    if (ys.durumBilindi && tgo.durumBilindi && !ys.ayarli && !tgo.ayarli) return;
    try {
      const res = await apiFetch("api/platform/urun?stok=" + encodeURIComponent(stok), { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (priceSel !== urun) return;
      if (!res.ok || !j || !j.ok || !Array.isArray(j.satirlar)) return;
      platSatirlar = j.satirlar;
      platSatirlariCiz();
    } catch (e) { }
  }

  async function selectForPrice(p) {
    priceSel = p;
    unitData = null;
    $("fCard").hidden = false;
    $("fName").textContent = p.ad;
    $("fInfo").textContent = "Yükleniyor…";
    $("fOld").textContent = "";
    $("fNew").value = "";
    $("fSave").disabled = true;
    $("fSave").hidden = !can("fiyat");
    $("fYeniGrid").hidden = !can("fiyat");
    $("fSuggest").innerHTML = "";
    $("fSearch").value = "";
    $("fUnitsBox").hidden = true;
    $("fUnits").innerHTML = "";
    $("fTerazi").hidden = true;
    $("fEtiketBox").hidden = true;
    $("fOzelBox").hidden = true;
    $("fBirimBox").hidden = true;
    $("fAdBox").hidden = true;
    $("fAdBox").open = false;
    $("fAdMsg").textContent = "";
    $("fEtiketSon").hidden = true;
    platTemizle();
    fMsg("");
    try {
      const res = await apiFetch("api/birimler?ind=" + encodeURIComponent(p.birimind), { cache: "no-store" });
      const j = await res.json();
      if (!res.ok || !j.ok || !j.birimler || !j.birimler.length) throw new Error(j.error || "bulunamadı");
      if (priceSel !== p) return;
      unitData = j;
      const main = j.birimler[0];
      $("fName").textContent = j.ad;
      $("fInfo").textContent = [j.kod, main.barkod].filter(Boolean).join(" · ");
      $("fOld").textContent = tl(main.fiyat) + " / " + lower(main.birim || "birim");
      $("fNewLabel").textContent = "Yeni " + (main.birim || "") + " fiyatı";
      if (j.birimler.length > 1) {
        const ul = $("fUnits");
        j.birimler.forEach((u, i) => {
          const li = document.createElement("li");
          li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><input inputmode="decimal" autocomplete="off">';
          li.querySelector("b").textContent = i === 0 ? unitLabel(u) + " (ana birim)" : unitLabel(u);
          li.querySelector("span").textContent = "şu an " + tl(u.fiyat);
          const inp = li.querySelector("input");
          if (i === 0) { inp.disabled = true; inp.placeholder = "üstteki"; }
          else {
            inp.id = "fu-" + u.ind;
            inp.oninput = () => { inp.dataset.touched = "1"; };
          }
          ul.appendChild(li);
        });
        $("fUnitsBox").hidden = !can("fiyat");
      }
      $("fSave").disabled = false;
      fillEtiketUnits();
      birimFormKur();
      if (can("ekle")) loadOzel(j.stok, p);
      if (can("ekle") && j.stok) { $("fAdYeni").value = j.ad || ""; $("fAdBox").hidden = false; }
      platUrunYukle(p, j.stok);
      const tk = trzKod(j.kod);
      if (tk) showTerazi(p, tk);
      setTimeout(() => $("fNew").focus(), 50);
    } catch (e) {
      $("fInfo").textContent = "";
      fMsg(/JSON|DOCTYPE|Failed to fetch|NetworkError/i.test(e.message) ? "Kasa bilgisayarına ulaşılamadı. Sunucu kapalı ya da yeniden başlıyor olabilir; biraz sonra tekrar dene." : "Ürünün birimleri okunamadı: " + e.message, "err");
    }
  }

  function bMsg(text, kind) { $("bMsg").textContent = text || ""; $("bMsg").className = "msg " + (kind || ""); }

  function birimFormKur() {
    const sel = $("bBirim");
    sel.innerHTML = "";
    ((lists && lists.birim) || ["ADET", "KG", "PAKET"]).forEach(b => {
      const o = document.createElement("option");
      o.value = b; o.textContent = b;
      sel.appendChild(o);
    });
    if ([...sel.options].some(o => o.value === "PAKET")) sel.value = "PAKET";
    $("bAgirlik").value = ""; $("bBarkod").value = ""; $("bFiyat").value = "";
    delete $("bFiyat").dataset.touched;
    bMsg("");
    $("fBirimBox").hidden = !unitData || !can("ekle");
  }

  function birimFiyatHesapla() {
    if (!unitData || $("bFiyat").dataset.touched) return;
    const main = unitData.birimler[0];
    const ag = parseFloat(String($("bAgirlik").value).replace(",", "."));
    $("bFiyat").value = ag > 0 ? String(round2(main.fiyat / unitFactor(main) * ag)).replace(".", ",") : "";
  }

  async function birimEkle() {
    if (!unitData || !priceSel) return;
    const num = v => parseFloat(String(v).replace(/\./g, "").replace(",", "."));
    const birim = $("bBirim").value;
    const agirlik = parseFloat(String($("bAgirlik").value).replace(",", ".")) || 0;
    const barkod = Scale.normCode($("bBarkod").value);
    const fiyat = num($("bFiyat").value);
    if (!birim) { bMsg("Birim adını seç.", "err"); return; }
    if (!barkod) { bMsg("Barkodu yaz.", "err"); return; }
    if (byBarcode.get(barkod)) { bMsg("Bu barkod zaten kayıtlı: " + byBarcode.get(barkod).ad, "err"); return; }
    if (!(fiyat > 0)) { bMsg("Satış fiyatını yaz.", "err"); return; }
    $("bEkle").disabled = true;
    bMsg("Ekleniyor…");
    try {
      const res = await apiFetch("api/birim", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stok: unitData.stok, birim, agirlik, barkod, fiyat: round2(fiyat) }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        const p = priceSel;
        await syncLive();
        await selectForPrice(p);
        fMsg(birim + (agirlik > 0 ? " " + kgFmt(agirlik) + " kg" : "") + " birimi eklendi (" + barkod + ", " + tl(round2(fiyat)) + ").", "ok");
      } else {
        bMsg(j.error || ("Eklenemedi (" + res.status + ")"), "err");
      }
    } catch (e) {
      bMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("bEkle").disabled = false;
  }

  let eCanvas = null, eVeri = null;

  function eMsg(text, kind) {
    $("eMsg").textContent = text || "";
    $("eMsg").className = "msg " + (kind || "");
  }

  function fillEtiketUnits() {
    const sel = $("eBirim");
    sel.innerHTML = "";
    (unitData ? unitData.birimler : []).forEach(u => {
      const o = document.createElement("option");
      o.value = u.ind;
      o.textContent = unitLabel(u);
      sel.appendChild(o);
    });
    eCanvas = null;
    $("eResim").hidden = true;
    eMsg("");
    $("fEtiketBox").hidden = !sel.options.length || !can("etiket");
  }

  async function etiketHazirla() {
    if (!window.Etiket) throw new Error("etiket çizici yüklenmedi");
    const res = await apiFetch("api/etiket?ind=" + encodeURIComponent($("eBirim").value), { cache: "no-store" });
    const j = await res.json().catch(() => ({}));
    if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
    eVeri = j;
    eCanvas = await Etiket.ciz(j);
    $("eResim").src = (await Etiket.ciz(j, null, { okuma: true })).toDataURL("image/png");
    $("eResim").hidden = false;
  }

  async function etiketOnizle() {
    eMsg("Hazırlanıyor…");
    try { await etiketHazirla(); eMsg(""); } catch (e) { eMsg("Etiket hazırlanamadı: " + e.message, "err"); }
  }

  async function etiketYazdir() {
    const k = parseInt($("eKopya").value, 10);
    if (!(k >= 1 && k <= 50)) { eMsg("Kopya sayısı 1-50 arası olmalı.", "err"); return; }
    $("eYazdir").disabled = true;
    eMsg("Yazdırılıyor…");
    try {
      await etiketHazirla();
      const blob = await new Promise(r => eCanvas.toBlob(r, "image/png"));
      const res = await apiFetch("api/etiket?kopya=" + k + "&ad=" + encodeURIComponent(eVeri.ad || ""), { method: "POST", headers: { "Content-Type": "image/png" }, body: blob });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) eMsg(k + " etiket yazıcıya gönderildi (" + j.yazici + ").", "ok");
      else eMsg(j.error || ("Yazdırılamadı (" + res.status + ")"), "err");
    } catch (e) {
      eMsg("Yazdırılamadı: " + e.message, "err");
    }
    $("eYazdir").disabled = false;
  }

  function clearPriceSel() {
    priceSel = null;
    unitData = null;
    $("fCard").hidden = true;
  }

  function renderPriceLog() {
    $("fLogCard").hidden = !priceLog.length;
    const ul = $("fLog");
    ul.innerHTML = "";
    priceLog.forEach(x => {
      const li = document.createElement("li");
      li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong>';
      li.querySelector("b").textContent = x.ad;
      li.querySelector("span").textContent = x.at.toLocaleTimeString("tr-TR", { hour: "2-digit", minute: "2-digit" }) + " · eski " + tl(x.eski) + (x.birimSayisi > 1 ? " · " + x.birimSayisi + " birim" : "");
      li.querySelector("strong").textContent = tl(x.yeni);
      ul.appendChild(li);
    });
  }

  async function savePrice() {
    if (!priceSel || !unitData) return;
    const num = v => parseFloat(String(v).replace(/\./g, "").replace(",", "."));
    const main = unitData.birimler[0];
    const bos = v => !String(v || "").trim();
    const yeni = bos($("fNew").value) ? main.fiyat : num($("fNew").value);
    if (!(yeni > 0)) { fMsg("Yeni fiyatı doğru yaz.", "err"); return; }
    const changes = [{ ind: main.ind, eski: main.fiyat, yeni: round2(yeni) }];
    for (const u of unitData.birimler.slice(1)) {
      const inp = $("fu-" + u.ind);
      const v = !inp || bos(inp.value) ? u.fiyat : num(inp.value);
      if (!(v > 0)) { fMsg(unitLabel(u) + " için fiyatı doğru yaz.", "err"); return; }
      changes.push({ ind: u.ind, eski: u.fiyat, yeni: round2(v) });
    }
    const real = changes.filter(c => Math.abs(c.yeni - c.eski) >= 0.005);
    const birimVar = !$("fBirimBox").hidden && !bos($("bBarkod").value);
    if (!real.length) {
      if (birimVar) { await birimEkle(); return; }
      fMsg("Fiyat değişmedi, kaydedilecek bir şey yok.", "err");
      return;
    }
    if (birimVar) { fMsg("Önce fiyatı kaydet, sonra birimi ekle (ya da fiyat kutusunu boş bırak).", "err"); return; }
    $("fSave").disabled = true;
    fMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/fiyat", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ stok: unitData.stok, ad: unitData.ad, degisiklikler: real })
      });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        clData = null;
        real.forEach(c => { const pr = products.find(x => x.birimind === c.ind); if (pr) pr.fiyat = c.yeni; });
        priceLog.unshift({ ad: unitData.ad, eski: main.fiyat, yeni: round2(yeni), birimSayisi: real.length, at: new Date() });
        renderPriceLog();
        const ad = unitData.ad;
        const saved = priceSel;
        clearPriceSel();
        $("fEtiketSon").hidden = false;
        $("fEtiketSon").onclick = async () => {
          $("fEtiketSon").hidden = true;
          await selectForPrice(saved);
          if (!$("fEtiketBox").hidden) { $("fEtiketBox").scrollIntoView({ behavior: "smooth" }); etiketOnizle(); }
        };
        let msg = ad + ": " + tl(main.fiyat) + " → " + tl(round2(yeni)) + (real.length > 1 ? " (" + real.length + " birim)" : "") + " kasaya kaydedildi";
        if (j.teraziMesaj) msg += ". " + j.teraziMesaj;
        if (j.ysMesaj) msg += ". " + j.ysMesaj;
        if (j.tgoMesaj) msg += ". " + j.tgoMesaj;
        fMsg(msg, "ok");
        await saveProducts();
        syncLive();
        bekleyenYukle();
        return;
      }
      if (res.status === 409) syncLive();
      fMsg(j.error || ("Kaydedilemedi (" + res.status + ")"), "err");
    } catch (e) {
      fMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("fSave").disabled = false;
  }

  let clData = null, clAt = 0;

  async function loadCL(force) {
    if (!force && clData && Date.now() - clAt < 60000) return clData;
    const res = await apiFetch("api/terazi", { cache: "no-store" });
    const j = await res.json().catch(() => ({}));
    if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
    clData = j.urunler || [];
    clAt = Date.now();
    return clData;
  }

  const trzKod = k => { const m = String(k || "").match(/TRZ[^0-9]*0*([0-9]+)/i); return m ? parseInt(m[1], 10) : 0; };
  const clLine = x => "PLU " + x.plu + " · " + x.ad + " · " + tl(x.fiyat);

  async function showTerazi(p, kod) {
    const el = $("fTerazi");
    el.hidden = false;
    el.className = "msg";
    el.textContent = "Terazi ürünleri okunuyor…";
    try {
      const list = (await loadCL()).filter(x => x.kod === kod);
      if (priceSel !== p) return;
      if (!list.length) {
        el.className = "msg err";
        el.textContent = "Terazide ürün kodu " + kod + " olan ürün yok, terazi fiyatı değişmez.";
      } else {
        el.className = list.length > 1 ? "msg err" : "msg";
        el.textContent = "Terazide birlikte değişecek (ürün kodu " + kod + "): " + list.map(clLine).join(" | ");
      }
    } catch (e) {
      if (priceSel !== p) return;
      el.className = "msg err";
      el.textContent = "Terazi ürünleri okunamadı: " + e.message;
    }
  }

  let tKodOpen = false;

  function hideSameCodes() {
    tKodOpen = false;
    $("tKodList").innerHTML = "";
    $("tKodMsg").textContent = "";
    $("tKodBtn").textContent = "Aynı kodlu terazi ürünlerini göster";
  }

  async function toggleSameCodes() {
    if (tKodOpen) { hideSameCodes(); return; }
    await showSameCodes(true);
  }

  async function showSameCodes(force) {
    const ul = $("tKodList");
    const msg = $("tKodMsg");
    ul.innerHTML = "";
    msg.className = "msg";
    msg.textContent = "Okunuyor…";
    $("tKodBtn").disabled = true;
    try {
      const gizle = $("tKodGizle").checked;
      const data = (await loadCL(force)).filter(x => !gizle || x.plu < 1000);
      const g = new Map();
      data.forEach(x => { if (!g.has(x.kod)) g.set(x.kod, []); g.get(x.kod).push(x); });
      const kasa = new Set(products.map(p => trzKod(p.kod)).filter(Boolean));
      const groups = [...g.entries()]
        .filter(([k, v]) => v.length > 1 || k <= 0)
        .map(([k, v]) => ({ k, v, farkli: new Set(v.map(x => Number(x.fiyat).toFixed(2))).size > 1 }))
        .sort((a, b) => (b.farkli - a.farkli) || (a.k - b.k));
      groups.forEach(gr => {
        const li = document.createElement("li");
        li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div>';
        const notlar = [gr.v.length + " ürün"];
        if (gr.k <= 0) notlar.push("ürün kodu boş");
        if (gr.farkli) notlar.push("fiyatlar farklı");
        if (gr.k > 0 && products.length && !kasa.has(gr.k)) notlar.push("kasada TRZ-" + gr.k + " yok");
        li.querySelector("b").textContent = (gr.k > 0 ? "Ürün kodu " + gr.k : "Kodsuz") + " — " + notlar.join(", ");
        const sp = li.querySelector("span");
        gr.v.sort((a, b) => a.plu - b.plu).forEach(x => { const d = document.createElement("div"); d.textContent = clLine(x); sp.appendChild(d); });
        if (gr.farkli || gr.k <= 0) li.querySelector("b").className = "msg err";
        ul.appendChild(li);
      });
      const nf = groups.filter(x => x.farkli).length;
      msg.textContent = groups.length ? (groups.length + " kod birden fazla üründe kullanılıyor" + (nf ? ", " + nf + " tanesinde fiyatlar farklı." : ".")) : "Her ürün kodu tek bir terazi ürününde, aynı kodlu ürün yok.";
      msg.className = nf ? "msg err" : "msg ok";
      tKodOpen = true;
      $("tKodBtn").textContent = "Listeyi gizle";
    } catch (e) {
      msg.className = "msg err";
      msg.textContent = "Terazi ürünleri okunamadı: " + e.message;
    }
    $("tKodBtn").disabled = false;
  }

  let icerikler = null, icerikKod = 0, icerikYeni = false;

  function iMsg(text, kind) { $("iMsg").textContent = text || ""; $("iMsg").className = "msg " + (kind || ""); }
  function iKayitMsg(text, kind) { $("iKayitMsg").textContent = text || ""; $("iKayitMsg").className = "msg " + (kind || ""); }

  async function loadIcerikler() {
    iMsg("İçerikler okunuyor…");
    try {
      const res = await apiFetch("api/icerik", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
      icerikler = j.icerikler || [];
      iMsg(icerikler.length + " içerik var. Kod ya da kelimeyle ara, ya da yeni içerik oluştur.");
    } catch (e) {
      icerikler = null;
      iMsg("İçerikler okunamadı: " + e.message, "err");
    }
  }

  const icerikOzet = m => String(m || "").split(/\r?\n/)[0].replace(/~2/g, "").slice(0, 90);

  function icerikAra(q) {
    const ul = $("iSuggest");
    ul.innerHTML = "";
    if (!icerikler) return;
    q = String(q || "").trim();
    if (!q) return;
    const n = q.toLocaleLowerCase("tr-TR");
    const hits = /^\d+$/.test(q) ? icerikler.filter(x => String(x.kod) === q) : icerikler.filter(x => x.metin.toLocaleLowerCase("tr-TR").replace(/~2/g, "").includes(n)).slice(0, 15);
    if (!hits.length) {
      if (/^\d+$/.test(q) && Number(q) > 0 && Number(q) <= 9999) {
        iMsg(q + " numaralı içerik yok.");
        const li = document.createElement("li");
        li.textContent = "＋ " + q + " koduyla yeni içerik oluştur";
        li.onclick = () => { ul.innerHTML = ""; iMsg(""); icerikAc({ kod: Number(q), metin: "" }, true); };
        ul.appendChild(li);
        return;
      }
      iMsg("Bulunamadı.", "err");
      return;
    }
    iMsg("");
    if (hits.length === 1 && /^\d+$/.test(q)) { icerikAc(hits[0], false); return; }
    hits.forEach(x => {
      const li = document.createElement("li");
      li.textContent = x.kod + " · " + icerikOzet(x.metin);
      li.onclick = () => { ul.innerHTML = ""; icerikAc(x, false); };
      ul.appendChild(li);
    });
  }

  function icerikFormKur() {
    const al = $("iAlerjen");
    if (!al.childElementCount) {
      Icerik.ALERJEN.forEach(([k, ad]) => {
        const l = document.createElement("label");
        l.innerHTML = '<span></span><select><option value="">—</option><option value="icerir">İçerir</option><option value="eser">Eser miktarda</option></select>';
        l.querySelector("span").textContent = ad;
        const sel = l.querySelector("select");
        sel.id = "iA-" + k;
        sel.onchange = icerikOnizle;
        al.appendChild(l);
      });
      const bs = $("iBesin");
      [["kj", "Enerji (kJ)"], ["kcal", "Enerji (kcal)"]].concat(Icerik.BESIN).forEach(([k, ad]) => {
        const l = document.createElement("label");
        l.innerHTML = '<span></span><input inputmode="decimal" autocomplete="off">';
        l.querySelector("span").textContent = ad;
        const inp = l.querySelector("input");
        inp.id = "iB-" + k;
        inp.oninput = icerikOnizle;
        bs.appendChild(l);
      });
    }
  }

  function icerikDegerleri() {
    const v = { icindekiler: $("iIcindekiler").value, kayit: $("iKayit").value, alerjenEk: $("iAlerjenEk").value, alerjen: {}, besin: {} };
    Icerik.ALERJEN.forEach(([k]) => { const x = $("iA-" + k).value; if (x) v.alerjen[k] = x; });
    ["kj", "kcal"].concat(Icerik.BESIN.map(b => b[0])).forEach(k => { v.besin[k] = $("iB-" + k).value.trim(); });
    return v;
  }

  function icerikOnizle() {
    $("iOnizle").innerHTML = Icerik.html(Icerik.olustur(icerikDegerleri()));
  }

  function icerikAc(x, yeni) {
    icerikFormKur();
    icerikKod = x.kod;
    icerikYeni = yeni;
    const v = Icerik.coz(x.metin || "");
    $("iBaslik").textContent = (yeni ? "Yeni içerik · kod " : "İçerik kodu ") + x.kod;
    $("iIcindekiler").value = v.icindekiler;
    $("iKayit").value = v.kayit || Icerik.KAYIT;
    $("iAlerjenEk").value = v.alerjenEk;
    Icerik.ALERJEN.forEach(([k]) => { $("iA-" + k).value = v.alerjen[k] || ""; });
    ["kj", "kcal"].concat(Icerik.BESIN.map(b => b[0])).forEach(k => { $("iB-" + k).value = v.besin[k] || ""; });
    $("iUyari").hidden = !v.taninmayan.length;
    $("iUyari").textContent = v.taninmayan.length ? "Şu satırlar tanınmadı, kaydedersen silinir: " + v.taninmayan.map(t => t.replace(/~2/g, "")).join(" / ") : "";
    iKayitMsg("");
    $("iCard").hidden = false;
    icerikOnizle();
    setTimeout(() => $("iCard").scrollIntoView({ behavior: "smooth" }), 50);
  }

  function icerikYeniAc() {
    if (!icerikler) { iMsg("İçerikler henüz okunmadı.", "err"); return; }
    const kod = icerikler.reduce((m, x) => Math.max(m, x.kod), 0) + 1;
    icerikAc({ kod, metin: "" }, true);
  }

  async function icerikKaydet() {
    const v = icerikDegerleri();
    if (!v.icindekiler.trim()) { iKayitMsg("İçindekileri yaz.", "err"); return; }
    const metin = Icerik.olustur(v);
    $("iKaydet").disabled = true;
    iKayitMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/icerik", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ kod: icerikKod, metin, gonder: $("iGonder").checked }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        const eski = icerikler && icerikler.find(x => x.kod === icerikKod);
        if (eski) eski.metin = metin; else if (icerikler) icerikler.push({ kod: icerikKod, metin });
        icerikYeni = false;
        $("iBaslik").textContent = "İçerik kodu " + icerikKod;
        $("iUyari").hidden = true;
        const tm = j.teraziMesaj || "";
        iKayitMsg("CL'ye kaydedildi (kod " + icerikKod + "). " + (tm || "Terazilere gönderilmedi; göndermek için CL Works'te Gönder'e bas."), /ulasilamadi|Ulasilamadi/.test(tm) ? "err" : "ok");
      } else {
        iKayitMsg(j.error || ("Kaydedilemedi (" + res.status + ")"), "err");
      }
    } catch (e) {
      iKayitMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("iKaydet").disabled = false;
  }

  async function icerikListesiDoldur() {
    if (!icerikler) await loadIcerikler();
    const dl = $("dlIcerik");
    if (!icerikler || dl.childElementCount === icerikler.length + 1) return;
    dl.innerHTML = "";
    const z = document.createElement("option");
    z.value = "0"; z.label = "İçerik yok";
    dl.appendChild(z);
    icerikler.slice().sort((a, b) => b.kod - a.kod).forEach(x => {
      const o = document.createElement("option");
      o.value = String(x.kod);
      o.label = icerikOzet(x.metin);
      o.textContent = icerikOzet(x.metin);
      dl.appendChild(o);
    });
    icerikSecimGoster();
  }

  function icerikSecimGoster() {
    const v = $("aClIcerik").value.trim();
    const x = icerikler && /^\d+$/.test(v) && Number(v) > 0 ? icerikler.find(i => String(i.kod) === v) : null;
    $("aClIcerikInfo").textContent = Number(v) > 0 ? (x ? "İçerik " + v + ": " + icerikOzet(x.metin) : (icerikler ? "Bu kodda içerik yok." : "")) : "";
  }

  let stokSecili = null;
  const stokLog = [];
  const sayiOku = v => { const t = String(v || "").trim().replace(/\s/g, ""); if (!t) return NaN; return parseFloat(/,/.test(t) ? t.replace(/\./g, "").replace(",", ".") : t); };
  const miktarYaz = n => (Math.round(n * 1000) / 1000).toLocaleString("tr-TR", { maximumFractionDigits: 3 });

  function sMsg(text, kind) { $("sMsg").textContent = text || ""; $("sMsg").className = "msg " + (kind || ""); }
  function sdMsg(text, kind) { $("sdMsg").textContent = text || ""; $("sdMsg").className = "msg " + (kind || ""); }

  function stokHesap() {
    const a = sayiOku($("sdAdet").value), c = sayiOku($("sdCarpan").value) || 1;
    const el = $("sdToplam");
    if (!(a > 0) || !(c > 0) || !stokSecili) { el.textContent = "Adet yaz; çarpan kutudaki adet içindir (24'lü koli için 24)."; return 0; }
    const t = Math.round(a * c * 1000) / 1000;
    el.innerHTML = "";
    el.append(miktarYaz(a) + " × " + miktarYaz(c) + " = ");
    const b = document.createElement("b"); b.textContent = miktarYaz(t) + " " + (stokSecili.birim || "");
    el.append(b, " eklenecek · yeni kalan " + miktarYaz((Number(stokSecili.kalan) || 0) + t));
    return t;
  }

  async function stokAc(p) {
    if (!p || !p.birimind) { sMsg("Bu ürün kasada kayıtlı değil.", "err"); return; }
    sMsg("Ürün bilgisi alınıyor…");
    try {
      const res = await apiFetch("api/stok?birim=" + encodeURIComponent(p.birimind), { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
      stokSecili = j;
      sMsg("");
      $("sdAd").textContent = j.ad;
      $("sdBilgi").textContent = [j.kod, "Şu an: " + miktarYaz(Number(j.kalan) || 0) + " " + (j.birim || "")].filter(Boolean).join(" · ");
      $("sdAdet").value = "";
      $("sdCarpan").value = "1";
      sdMsg("");
      $("sdEkle").disabled = false;
      stokHesap();
      $("stokDialog").showModal();
      setTimeout(() => $("sdAdet").focus(), 50);
    } catch (e) {
      sMsg("Ürün bilgisi alınamadı: " + e.message, "err");
    }
  }

  async function stokEkle() {
    if (!stokSecili) return;
    const t = stokHesap();
    if (!(t > 0)) { sdMsg("Adet ve çarpanı yaz.", "err"); return; }
    if (t > 100000) { sdMsg("Miktar çok büyük, adet ve çarpanı kontrol et.", "err"); return; }
    $("sdEkle").disabled = true;
    sdMsg("Ekleniyor…");
    try {
      const res = await apiFetch("api/stok", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stok: stokSecili.stok, miktar: t }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        $("stokDialog").close();
        stokLog.unshift({ ad: stokSecili.ad, miktar: t, birim: stokSecili.birim, kalan: j.kalan, belge: j.belge, at: new Date() });
        stokLogCiz();
        sMsg(stokSecili.ad + ": +" + miktarYaz(t) + " " + (stokSecili.birim || "") + " eklendi (fiş " + j.belge + "). Kalan " + miktarYaz(j.kalan) + ".", "ok");
        beep(true);
        return;
      }
      sdMsg(j.error || ("Eklenemedi (" + res.status + ")"), "err");
    } catch (e) {
      sdMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("sdEkle").disabled = false;
  }

  function stokLogCiz() {
    $("sLogCard").hidden = !stokLog.length;
    const ul = $("sLog");
    ul.innerHTML = "";
    stokLog.forEach(x => {
      const li = document.createElement("li");
      li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong>';
      li.querySelector("b").textContent = x.ad;
      li.querySelector("span").textContent = x.at.toLocaleTimeString("tr-TR", { hour: "2-digit", minute: "2-digit" }) + " · fiş " + x.belge + " · kalan " + miktarYaz(x.kalan);
      li.querySelector("strong").textContent = "+" + miktarYaz(x.miktar);
      ul.appendChild(li);
    });
  }

  function stokScan(code) {
    const r = lookup(code);
    if (r && r.product && !r.scale) { beep(true); stokAc(r.product); return; }
    if (r && r.product && r.scale) { beep(true); stokAc(r.product); return; }
    beep(false);
    sMsg("Bulunamadı: " + code + ". Terazi ürünüyse aşağıdaki listeden seç.", "err");
  }

  function stokAra(q) {
    const ul = $("sSuggest");
    ul.innerHTML = "";
    q = String(q || "").trim();
    if (!q) return;
    const r = /^\d{6,14}$/.test(q) ? lookup(q) : null;
    if (r && r.product) { stokAc(r.product); return; }
    const k = findByKod(q);
    if (k) { stokAc(k); return; }
    const hits = search(q, 8).filter(p => p.birimind);
    if (!hits.length) { sMsg("Bulunamadı.", "err"); return; }
    sMsg("");
    hits.forEach(p => {
      const li = document.createElement("li");
      li.textContent = p.ad + (p.kod ? " · " + p.kod : "");
      li.onclick = () => { ul.innerHTML = ""; $("sAra").value = ""; stokAc(p); };
      ul.appendChild(li);
    });
  }

  function stokTeraziListe() {
    const q = lower($("sTrzAra").value).trim();
    const seen = new Set();
    const list = products.filter(p => /^TRZ-/i.test(p.kod || "") && p.birimind && !seen.has(p.kod) && seen.add(p.kod))
      .filter(p => !q || lower(p.ad + " " + p.kod).includes(q))
      .sort((a, b) => (trzKod(a.kod) - trzKod(b.kod)));
    const ul = $("sTrzList");
    ul.innerHTML = "";
    list.slice(0, 300).forEach(p => {
      const li = document.createElement("li");
      li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div>';
      li.querySelector("b").textContent = p.ad;
      li.querySelector("span").textContent = p.kod;
      li.onclick = () => stokAc(p);
      ul.appendChild(li);
    });
  }

  let devirVeri = null, donemListesi = null;
  function dvMsg(text, kind) { $("dvMsg").textContent = text || ""; $("dvMsg").className = "msg " + (kind || ""); }
  const donemEtiket = d => d.ad.slice(5) + (d.ilk ? " · " + d.ilk + " – " + d.son : " · boş") + " · " + d.satir + " kayıt";

  async function devirDonemler() {
    if (donemListesi) return;
    dvMsg("Dönemler okunuyor…");
    try {
      const res = await apiFetch("api/devir", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
      donemListesi = j.donemler || [];
      ["dvKaynak", "dvHedef"].forEach(id => {
        const sel = $(id);
        sel.innerHTML = "";
        donemListesi.forEach(d => { const o = document.createElement("option"); o.value = d.ad; o.textContent = donemEtiket(d); sel.appendChild(o); });
      });
      const gi = donemListesi.findIndex(d => d.ad === j.guncel);
      $("dvHedef").value = j.guncel;
      if (gi > 0) $("dvKaynak").value = donemListesi[gi - 1].ad;
      dvMsg("");
    } catch (e) {
      donemListesi = null;
      dvMsg("Dönemler okunamadı: " + e.message, "err");
    }
  }

  async function devirOnizle() {
    const k = $("dvKaynak").value, h = $("dvHedef").value;
    $("dvSonuc").hidden = true;
    devirVeri = null;
    if (!k || !h || k === h) { dvMsg("Kaynak ve hedef farklı dönemler olmalı.", "err"); return; }
    if (k > h) { dvMsg("Kaynak dönem hedef dönemden önce olmalı.", "err"); return; }
    dvMsg("Hesaplanıyor…");
    try {
      const res = await apiFetch("api/devir?kaynak=" + encodeURIComponent(k) + "&hedef=" + encodeURIComponent(h), { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j.ok) throw new Error(j.error || ("HTTP " + res.status));
      devirVeri = j;
      dvMsg("");
      $("dvOzet").textContent = j.urun + " ürünün kalanı (" + miktarYaz(j.toplam) + " birim) " + h.slice(5) + " dönemine tek fişle aktarılacak.";
      const ul = $("dvListe");
      ul.innerHTML = "";
      j.satirlar.forEach(x => {
        const li = document.createElement("li");
        li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong>';
        li.querySelector("b").textContent = x.ad;
        li.querySelector("span").textContent = x.kod || "";
        li.querySelector("strong").textContent = miktarYaz(x.kalan) + " " + (x.birim || "");
        ul.appendChild(li);
      });
      if (j.urun > j.satirlar.length) { const li = document.createElement("li"); li.textContent = "… ve " + (j.urun - j.satirlar.length) + " ürün daha"; ul.appendChild(li); }
      $("dvDevret").disabled = j.onceki > 0 || j.urun === 0;
      if (j.onceki > 0) dvMsg("Bu dönemden devir daha önce yapılmış. İkinci kez yapılmaz.", "err");
      else if (j.urun === 0) dvMsg("Kaynak dönemde kalanı olan ürün yok.", "err");
      $("dvSonuc").hidden = false;
    } catch (e) {
      dvMsg("Önizleme yapılamadı: " + e.message, "err");
    }
  }

  async function devirYap() {
    if (!devirVeri) return;
    if (!confirm(devirVeri.urun + " ürünün kalanı " + devirVeri.kaynak.slice(5) + " döneminden " + devirVeri.hedef.slice(5) + " dönemine aktarılacak. Bu işlem bir kez yapılır. Devam edilsin mi?")) return;
    $("dvDevret").disabled = true;
    dvMsg("Devrediliyor, bu biraz sürebilir…");
    try {
      const res = await apiFetch("api/devir", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ kaynak: devirVeri.kaynak, hedef: devirVeri.hedef }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        dvMsg("Devir tamam: fiş " + j.belge + ", " + j.adet + " ürün, toplam " + miktarYaz(j.toplam) + " birim.", "ok");
        $("dvSonuc").hidden = true;
        donemListesi = null;
        return;
      }
      dvMsg(j.error || ("Devir yapılamadı (" + res.status + ")"), "err");
    } catch (e) {
      dvMsg("Kasa bilgisayarına ulaşılamadı. Devrin yapılıp yapılmadığını Önizle ile kontrol et.", "err");
    }
    $("dvDevret").disabled = false;
  }

  const kodNorm = v => String(v || "").toLocaleUpperCase("tr-TR").replace(/[^0-9A-ZÇĞİÖŞÜ]/g, "").replace(/^([A-ZÇĞİÖŞÜ]*)0+(?=\d)/, "$1");

  function findByKod(q) {
    const k = kodNorm(q);
    if (!k) return null;
    const hits = products.filter(p => p.birimind && kodNorm(p.kod) === k);
    return hits.length ? hits[0] : null;
  }

  function priceFind(q) {
    q = String(q || "").trim();
    if (!q) return;
    fMsg("");
    const byKod = findByKod(q);
    if (byKod) { selectForPrice(byKod); return; }
    if (/^\d+$/.test(q)) {
      const r = lookup(q);
      if (r && r.product) { selectForPrice(r.product); return; }
      const n = parseInt(q, 10);
      const trz = q.length <= 6 ? (findByKod("TRZ" + n) || byBarcode.get(String(n).padStart(5, "0"))) : null;
      if (trz) { selectForPrice(trz); return; }
      fMsg(r && r.scale ? "Bu terazi numarası (" + r.scale.plu + ") listede yok." : "Bulunamadı: " + q, "err");
      return;
    }
    const res = search(q, 2).filter(p => p.birimind);
    if (res.length === 1) selectForPrice(res[0]);
    else if (!res.length) fMsg("Bulunamadı: " + q, "err");
    else fMsg("Birden fazla ürün var, aşağıdaki listeden seç.", "err");
  }

  function renderPriceSuggest() {
    const q = $("fSearch").value.trim();
    const ul = $("fSuggest");
    ul.innerHTML = "";
    if (q.length < 2 || /^\d{6,}$/.test(q)) return;
    search(q, 30).filter(p => p.birimind).slice(0, 8).forEach(p => ul.appendChild(productLi(p, selectForPrice)));
  }

  let lists = null, kodTouched = false;
  const addLog = [];

  async function loadLists() {
    try {
      const res = await apiFetch("api/listeler", { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (!res.ok || !j || !j.ok) { aMsg("Seçim listeleri okunamadı: " + (j.error || ("HTTP " + res.status)), "err"); return; }
      lists = j;
      const fill = (sel, items, val, label) => {
        sel.innerHTML = "";
        (items || []).forEach(it => {
          const o = document.createElement("option");
          o.value = val(it);
          o.textContent = label(it);
          sel.appendChild(o);
        });
      };
      fill($("aBirim"), j.birim, x => x, x => x);
      fill($("aFiyatAdi"), j.fiyatAdi, x => x, x => x);
      fill($("aKdv"), j.kdv, x => x.ind, x => x.ad + " %" + Number(x.oran).toLocaleString("tr-TR"));
      OZEL.forEach(n => fill($("dlOk" + n), (j.ozel || {})[n] || [], x => x, x => x));
      if (!$("aBarkod").value.trim() && !$("aAd").value.trim()) resetAddForm();
      else {
        if ([...$("aBirim").options].some(o => o.value === "ADET") && !$("aTerazi").checked) $("aBirim").value = "ADET";
        if ([...$("aFiyatAdi").options].some(o => o.value === "FIYAT")) $("aFiyatAdi").value = "FIYAT";
      }
      if (j.hatalar && j.hatalar.length) aMsg("Bazı listeler okunamadı: " + j.hatalar.join(" | "), "err");
    } catch (e) {
      aMsg("Seçim listeleri okunamadı: " + e.message, "err");
    }
  }

  const OZEL = [1, 2, 3, 4, 5, 6, 7, 9, 10];
  const BIZIM_KAYIT = "TR-41-K-033887";
  const trMi = v => String(v || "").trim().toLocaleUpperCase("tr-TR").replace(/[İÜŞÇĞÖ]/g, c => ({ "İ": "I", "Ü": "U", "Ş": "S", "Ç": "C", "Ğ": "G", "Ö": "O" })[c]) === "TURKIYE";
  const kayitOto = {};

  function uretimYeriDegisti(p) {
    const tr = trMi($(p + "Ok10").value);
    if (tr && !$(p + "Ok6").value.trim()) { $(p + "Ok6").value = BIZIM_KAYIT; kayitOto[p] = true; }
    else if (!tr && kayitOto[p] && $(p + "Ok6").value === BIZIM_KAYIT) { $(p + "Ok6").value = ""; kayitOto[p] = false; }
  }

  function kayitBagla(p) {
    $(p + "Ok10").addEventListener("input", () => uretimYeriDegisti(p));
    $(p + "Ok10").addEventListener("change", () => uretimYeriDegisti(p));
    $(p + "Ok6").addEventListener("input", () => { kayitOto[p] = false; });
  }

  let ozelEski = null, ozelStok = 0;

  function okMsg(text, kind) {
    $("fOkMsg").textContent = text || "";
    $("fOkMsg").className = "msg " + (kind || "");
  }

  async function loadOzel(stok, p) {
    ozelEski = null; ozelStok = 0;
    okMsg("");
    try {
      const res = await apiFetch("api/ozel?stok=" + encodeURIComponent(stok), { cache: "no-store" });
      const j = await res.json().catch(() => ({}));
      if (priceSel !== p) return;
      if (!res.ok || !j.ok) { $("fOzelBox").hidden = false; okMsg("Özel kodlar okunamadı: " + (j.error || ("HTTP " + res.status)), "err"); return; }
      ozelEski = j.ozel || {};
      ozelStok = stok;
      OZEL.forEach(n => { $("fOk" + n).value = ozelEski[n] || ""; });
      kayitOto.f = false;
      $("fOzelBox").hidden = false;
    } catch (e) {
      if (priceSel === p) { $("fOzelBox").hidden = false; okMsg("Özel kodlar okunamadı.", "err"); }
    }
  }

  async function saveOzel() {
    if (!ozelEski || !ozelStok) return;
    const degisen = {};
    OZEL.forEach(n => { const v = $("fOk" + n).value.trim(); if (v !== (ozelEski[n] || "")) degisen[n] = v; });
    if (!Object.keys(degisen).length) { okMsg("Değişiklik yok.", "err"); return; }
    $("fOkKaydet").disabled = true;
    okMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/ozel", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stok: ozelStok, ozel: degisen }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        Object.assign(ozelEski, degisen);
        okMsg("Özel kodlar kaydedildi (" + Object.keys(degisen).length + " alan).", "ok");
        Object.entries(degisen).forEach(([n, v]) => {
          const dl = $("dlOk" + n);
          if (!v || !dl || [...dl.options].some(o => o.value.toLocaleUpperCase("tr-TR") === v.toLocaleUpperCase("tr-TR"))) return;
          const o = document.createElement("option");
          o.value = v; o.textContent = v;
          dl.insertBefore(o, dl.firstChild);
        });
      } else {
        okMsg(j.error || ("Kaydedilemedi (" + res.status + ")"), "err");
      }
    } catch (e) {
      okMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("fOkKaydet").disabled = false;
  }

  async function adKaydet() {
    if (!unitData || !unitData.stok) return;
    const m = (t, k) => { $("fAdMsg").textContent = t; $("fAdMsg").className = "msg " + (k || ""); };
    const yeni = $("fAdYeni").value.replace(/\s+/g, " ").trim().toLocaleUpperCase("tr-TR");
    if (yeni.length < 2) { m("Ad çok kısa.", "err"); return; }
    if (yeni === String(unitData.ad || "").trim()) { m("Değişiklik yok.", "err"); return; }
    if (!confirm("Ürün adı Vega'da değişsin mi?\n\nEski: " + unitData.ad + "\nYeni: " + yeni)) return;
    $("fAdKaydet").disabled = true;
    m("Kaydediliyor…");
    try {
      const stok = unitData.stok;
      const res = await apiFetch("api/urun-ad", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ stok, ad: yeni }) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        const eski = unitData.ad;
        unitData.ad = j.ad;
        $("fName").textContent = j.ad;
        $("fAdYeni").value = j.ad;
        products.forEach(p => { if ((p.stok && p.stok === stok) || (!p.stok && p.ad === eski && unitData.birimler.some(b => b.ind === p.birimind))) p.ad = j.ad; });
        if (priceSel) priceSel.ad = j.ad;
        try { await saveProducts(); } catch (e) { }
        m("Ad kaydedildi.", "ok");
      } else m(j.error || ("Kaydedilemedi (" + res.status + ")"), "err");
    } catch (e) { m("Kasa bilgisayarına ulaşılamadı.", "err"); }
    $("fAdKaydet").disabled = false;
  }

  function aMsg(text, kind) {
    $("aMsg").textContent = text || "";
    $("aMsg").className = "msg " + (kind || "");
  }

  function numIn(id) {
    const v = String($(id).value).trim();
    if (!v) return 0;
    return parseFloat(v.replace(/\./g, "").replace(",", ".")) || 0;
  }

  function stdText() {
    const b = $("aBarkod").value.trim();
    if ($("aTerazi").checked) return "Barkod standardı: terazi (Vega'daki terazi ürünleri gibi)";
    if (/^\d{13}$/.test(b)) return "Barkod standardı: Ean 13";
    return b ? "Barkod standardı: [Hiçbiri]" : "";
  }

  function checkBarcode() {
    const b = Scale.normCode($("aBarkod").value);
    $("aStd").textContent = stdText();
    if (!kodTouched) $("aKod").value = $("aTerazi").checked && /^\d+$/.test(b) ? "TRZ-" + parseInt(b, 10) : b;
    updateClInfo();
    const hit = b && byBarcode.get(b);
    if (hit) aMsg("Bu barkod zaten kayıtlı: " + hit.ad + " (" + tl(hit.fiyat) + ")", "err");
    else if ($("aMsg").className.includes("err")) aMsg("");
  }

  let clAdTouched = false;

  async function checkClPlu(force) {
    const msg = $("aClPluMsg"), btn = $("aClOneri");
    const raw = $("aClPlu").value.trim();
    const v = parseInt(raw, 10);
    try {
      const list = await loadCL(force);
      updateClInfo();
      const used = new Map(list.filter(x => x.bolum === 1).map(x => [x.plu, x.ad]));
      let o = 1;
      while (o < 1000 && used.has(o)) o++;
      btn.hidden = o >= 1000;
      btn.textContent = "İlk boş PLU: " + o + " (kullan)";
      btn.dataset.plu = o;
      if (!raw) { msg.textContent = ""; msg.className = "msg"; return; }
      if (!/^\d+$/.test(raw) || !(v >= 1 && v < 1000)) { msg.textContent = "PLU 1 ile 999 arasında olmalı."; msg.className = "msg err"; return; }
      if (used.has(v)) { msg.textContent = "PLU " + v + " dolu: " + used.get(v); msg.className = "msg err"; }
      else { msg.textContent = "PLU " + v + " boş ✓"; msg.className = "msg ok"; }
    } catch (e) {
      msg.textContent = "Terazi listesi okunamadı: " + e.message;
      msg.className = "msg err";
      btn.hidden = true;
    }
  }

  const clAdi = v => String(v || "").replace(/\s*TRZ\s*NO\s*:?\s*\d*\s*$/i, "").trim().toLocaleUpperCase("tr-TR");

  function sabitBarkod(n) {
    if (!(n > 0 && n <= 99999)) return "";
    const s = "28" + String(n).padStart(5, "0") + "00001";
    const cs = (10 - (s.split("").reduce((a, v, i) => a + Number(v) * (i % 2 ? 3 : 1), 0) % 10)) % 10;
    return s + cs;
  }

  function updateClInfo() {
    const k = trzKod($("aKod").value);
    let t = k
      ? "Terazi ürün kodu: " + k + " (stok kodundan). Terazi fiyatı: 1. satış fiyatı."
      : "Stok kodu TRZ-sayı olmalı (örnek TRZ-650), terazi ürün kodu ondan alınır.";
    const ayni = k && clData ? clData.filter(x => x.kod === k && x.plu < 1000) : [];
    if (ayni.length) t += " Dikkat: CL'de bu ürün kodu zaten var: " + ayni.map(x => "PLU " + x.plu + " " + x.ad).join(", ") + ". Fiyat değişince birlikte değişirler.";
    $("aClInfo").textContent = t;
    if ($("aSabit").checked) {
      const b = sabitBarkod(k);
      $("aSabitInfo").hidden = false;
      $("aSabitInfo").textContent = b
        ? "Kasa barkodu teraziden çıkacak sabit etiketle aynı: " + b + " (28 + ürün kodu " + String(k).padStart(5, "0") + " + 1 adet). Terazi tipi Adet, kasada birim ADET."
        : "Sabit fiyatlı ürün için stok kodu TRZ-1 ile TRZ-99999 arası olmalı.";
    } else $("aSabitInfo").hidden = true;
  }

  function applySabit() {
    const on = $("aSabit").checked;
    let n = trzKod($("aKod").value) || parseInt(lists && lists.sonrakiPlu, 10) || 0;
    if (on) {
      if (n) { $("aKod").value = "TRZ-" + n; kodTouched = true; }
      $("aBarkod").value = sabitBarkod(n);
      if ([...$("aBirim").options].some(o => o.value === "ADET")) $("aBirim").value = "ADET";
      $("aClTip").value = "2";
    } else {
      if (n) $("aBarkod").value = String(n).padStart(5, "0");
      kodTouched = false;
      if ([...$("aBirim").options].some(o => o.value === "KG")) $("aBirim").value = "KG";
      $("aClTip").value = "1";
    }
    checkBarcode();
  }

  function resetClFields() {
    $("aClAd").value = "";
    $("aClPlu").value = "";
    $("aClTip").value = "1";
    $("aClIcerik").value = "0";
    $("aClIcerikInfo").textContent = "";
    $("aClSkt").value = "366";
    $("aClPluMsg").textContent = "";
    $("aClOneri").hidden = true;
    $("aSabit").checked = false;
    $("aSabitInfo").hidden = true;
    clAdTouched = false;
  }

  function applyTerazi() {
    const t = $("aTerazi").checked;
    $("aClBox").hidden = !t;
    if (!t && $("aSabit").checked) { $("aSabit").checked = false; $("aSabitInfo").hidden = true; }
    if (t && !$("aOk1").value.trim()) $("aOk1").value = "Terazilikler";
    if (!t && $("aOk1").value.trim() === "Terazilikler") $("aOk1").value = "";
    if (t) {
      if (!clAdTouched) $("aClAd").value = clAdi($("aAd").value);
      if (!$("aClIcerik").value.trim()) $("aClIcerik").value = "0";
      if (!$("aClSkt").value.trim()) $("aClSkt").value = "366";
      checkClPlu(true);
      if ([...$("aBirim").options].some(o => o.value === "KG")) $("aBirim").value = "KG";
      if (lists && lists.sonrakiPlu) $("aBarkod").value = lists.sonrakiPlu;
      kodTouched = false;
    } else {
      if ([...$("aBirim").options].some(o => o.value === "ADET")) $("aBirim").value = "ADET";
      if (lists && $("aBarkod").value === lists.sonrakiPlu) $("aBarkod").value = "";
    }
    checkBarcode();
  }

  function resetAddForm() {
    ["aBarkod", "aKod", "aAd", "aF1", "aF2", "aF3", "aAlis", "aAlisKdv", "aUretici"].forEach(id => { $(id).value = ""; });
    $("aTerazi").checked = false;
    OZEL.forEach(n => { $("aOk" + n).value = ""; });
    kayitOto.a = false;
    $("aClBox").hidden = true;
    resetClFields();
    $("aKdvDahil").checked = false;
    if ([...$("aBirim").options].some(o => o.value === "ADET")) $("aBirim").value = "ADET";
    if ([...$("aFiyatAdi").options].some(o => o.value === "FIYAT")) $("aFiyatAdi").value = "FIYAT";
    if ($("aKdv").options.length) $("aKdv").selectedIndex = 0;
    kodTouched = false;
    $("aStd").textContent = "";
    $("aSave").disabled = false;
  }

  function renderAddLog() {
    $("aLogCard").hidden = !addLog.length;
    const ul = $("aLog");
    ul.innerHTML = "";
    addLog.forEach(x => {
      const li = document.createElement("li");
      li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong>';
      li.querySelector("b").textContent = x.ad;
      li.querySelector("span").textContent = x.at.toLocaleTimeString("tr-TR", { hour: "2-digit", minute: "2-digit" }) + " · " + [x.barkod, x.birim].filter(Boolean).join(" · ");
      li.querySelector("strong").textContent = tl(x.fiyat);
      ul.appendChild(li);
    });
  }

  async function saveProduct(e) {
    if (e) e.preventDefault();
    const data = {
      terazi: $("aTerazi").checked,
      barkod: Scale.normCode($("aBarkod").value),
      stokKodu: $("aKod").value.trim(),
      ad: $("aAd").value.trim().toLocaleUpperCase("tr-TR"),
      fiyat1: numIn("aF1"),
      fiyat2: numIn("aF2"),
      fiyat3: numIn("aF3"),
      birim: $("aBirim").value,
      fiyatAdi: $("aFiyatAdi").value,
      kdvGrubu: Number($("aKdv").value),
      kdvDahil: $("aKdvDahil").checked,
      alisFiyati: numIn("aAlis"),
      alisKdv: Math.round(numIn("aAlisKdv")),
      uretici: $("aUretici").value.trim(),
      ozel: Object.fromEntries(OZEL.map(n => [String(n), $("aOk" + n).value.trim()]).filter(x => x[1]))
    };
    if (!data.ad) { aMsg("Stok adını yaz.", "err"); return; }
    if (!data.stokKodu) { aMsg("Stok kodunu yaz.", "err"); return; }
    if (!(data.fiyat1 > 0)) { aMsg("1. satış fiyatını yaz.", "err"); return; }
    if (data.barkod && byBarcode.get(data.barkod)) { aMsg("Bu barkod zaten kayıtlı: " + byBarcode.get(data.barkod).ad, "err"); return; }
    if (data.terazi) {
      const int = id => { const v = $(id).value.trim(); return /^\d+$/.test(v) ? parseInt(v, 10) : -1; };
      data.cl = {
        ad: $("aClAd").value.trim().toLocaleUpperCase("tr-TR"),
        plu: int("aClPlu"),
        tip: Number($("aClTip").value),
        icerik: int("aClIcerik"),
        skt: int("aClSkt")
      };
      if (!trzKod(data.stokKodu)) { aMsg("Terazi ürünü için stok kodu TRZ-sayı olmalı (örnek TRZ-650).", "err"); return; }
      if ($("aSabit").checked) {
        const sb = sabitBarkod(trzKod(data.stokKodu));
        if (!sb) { aMsg("Sabit fiyatlı ürün için stok kodu TRZ-1 ile TRZ-99999 arası olmalı.", "err"); return; }
        if (data.barkod !== sb) { aMsg("Sabit fiyatlı üründe barkod " + sb + " olmalı (stok kodundan hesaplanır).", "err"); return; }
        if (data.cl.tip !== 2) { aMsg("Sabit fiyatlı üründe terazi tipi 2. Adet olmalı.", "err"); return; }
      }
      if (!data.cl.ad) { aMsg("Terazideki adı yaz.", "err"); return; }
      if (!(data.cl.plu >= 1 && data.cl.plu < 1000)) { aMsg("Terazi PLU no yaz (1-999).", "err"); return; }
      if (data.cl.icerik < 0) { aMsg("İçerik no sayı olmalı (yoksa 0).", "err"); return; }
      if (data.cl.skt < 0) { aMsg("Son kullanma gün sayısı olmalı.", "err"); return; }
      if ($("aClPluMsg").className.includes("err")) { aMsg($("aClPluMsg").textContent, "err"); return; }
    }
    $("aSave").disabled = true;
    aMsg("Kaydediliyor…");
    try {
      const res = await apiFetch("api/urun", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(data) });
      const j = await res.json().catch(() => ({}));
      if (res.ok && j.ok) {
        addLog.unshift({ ad: data.ad, barkod: data.barkod, birim: data.birim, fiyat: data.fiyat1, at: new Date() });
        renderAddLog();
        resetAddForm();
        clData = null;
        const ok = !j.clMesaj || /^CL'ye/.test(j.clMesaj);
        aMsg(data.ad + " kasaya eklendi. " + (j.clMesaj || (data.terazi ? "CL Works'e de eklemeyi unutmayın." : "")), ok ? "ok" : "err");
        await syncLive();
        loadLists();
        return;
      }
      if (j.oneri) { clData = null; checkClPlu(true); }
      aMsg(j.error || ("Eklenemedi (" + res.status + ")"), "err");
    } catch (err) {
      aMsg("Kasa bilgisayarına ulaşılamadı.", "err");
    }
    $("aSave").disabled = false;
  }

  function handleAddScan(code) {
    beep(true);
    stopScan();
    $("aBarkod").value = code;
    kodTouched = false;
    checkBarcode();
    $("aAd").focus();
  }

  let sorguTimer = null, sorguUrun = null, sorguKod = "";

  function sorguKapat() {
    clearTimeout(sorguTimer);
    $("sorguKart").hidden = true;
    sorguUrun = null;
  }

  function sorguGoster(code) {
    clearTimeout(sorguTimer);
    const r = lookup(code);
    const k = $("sorguKart");
    k.hidden = false;
    k.classList.toggle("yok", !(r && r.product));
    if (!r || !r.product) {
      beep(false);
      sorguUrun = null;
      $("sorguAd").textContent = r && r.scale ? "Terazi etiketi, ürün bulunamadı" : "Ürün bulunamadı";
      $("sorguFiyat").textContent = "—";
      $("sorguAlt").textContent = code;
      $("sorguDuzenle").hidden = true;
      sorguKod = code;
      $("sorguEkle").hidden = !can("ekle") || !!(r && r.scale);
    } else {
      beep(true);
      const p = r.product;
      sorguUrun = p;
      $("sorguEkle").hidden = true;
      $("sorguAd").textContent = p.ad;
      $("sorguFiyat").textContent = tl(p.fiyat);
      let alt = p.birim ? lower(p.birim) + " fiyatı" : "";
      if (r.scale) {
        let kg, amount;
        if (r.scale.valType === "price") { amount = r.scale.amount; kg = p.fiyat ? amount / p.fiyat : 0; }
        else { kg = r.scale.kg; amount = kg * p.fiyat; }
        alt = "Bu etiket: " + kgFmt(kg) + " kg = " + tl(amount);
      }
      $("sorguAlt").textContent = alt;
      $("sorguDuzenle").hidden = !(fiyatSekmesi() && p.birimind);
    }
    const bar = $("sorguSure");
    bar.style.animation = "none";
    void bar.offsetWidth;
    bar.style.animation = "";
    sorguTimer = setTimeout(sorguKapat, 5000);
  }

  function sorguEkle() {
    const code = Scale.normCode(sorguKod);
    if (!code) return;
    sorguKapat();
    stopScan();
    switchTab("ekle");
    resetAddForm();
    $("aBarkod").value = code;
    kodTouched = false;
    checkBarcode();
    aMsg("");
    setTimeout(() => $("aAd").focus(), 100);
  }

  function sorguDuzenle() {
    const p = sorguUrun;
    if (!p) return;
    sorguKapat();
    stopScan();
    switchTab("fiyat");
    selectForPrice(p);
  }

  function handlePriceScan(code) {
    const r = lookup(code);
    if (r && r.product) {
      beep(true);
      stopScan();
      selectForPrice(r.product);
      return;
    }
    beep(false);
    fMsg(r && r.scale ? "Bu bir terazi etiketi. Ürünü isimle arayın." : "Bulunamadı: " + code, "err");
  }

  async function alanAdiKontrol() {
    try {
      const res = await apiFetch("api/alanadi", { cache: "no-store" });
      const j = await res.json();
      if (!j || !j.ok || !j.alan || !(j.kalanGun >= 0) || j.kalanGun > 30) return;
      const bugun = new Date().toISOString().slice(0, 10);
      if (store.get("alanUyariGun", "") === bugun) return;
      $("alanUyariYazi").textContent = j.alan + " alan adının süresi " + j.bitis + " tarihinde bitiyor (" + j.kalanGun + " gün kaldı). Kullanmaya devam edecekseniz Cloudflare'den yenileyin.";
      $("alanUyari").hidden = false;
      $("alanUyariKapat").onclick = () => { $("alanUyari").hidden = true; store.set("alanUyariGun", bugun); };
    } catch (e) { }
  }

  async function startLive() {
    clearTimeout(tekrarTimer);
    if (canliOrtam() && !(me && me.giris)) {
      const r = await loadRights();
      if (r === "giris") { girisGoster(); return false; }
    }
    if (await syncLive()) {
      if (!liveHazir) {
        if (canliOrtam() && !(me && me.giris)) {
          await loadRights();
          if (!(me && me.giris)) { tekrarTimer = setTimeout(startLive, 20000); return false; }
        }
        liveHazir = true;
        updatePriceTab();
        alanAdiKontrol();
        renderInfo();
        liveTimer = setInterval(syncLive, 60000);
        document.addEventListener("visibilitychange", () => { if (!document.hidden) syncLive(); });
      }
      return true;
    }
    if (!liveHazir && canliOrtam()) tekrarTimer = setTimeout(startLive, 20000);
    return false;
  }

  function renderInfo() {
    $("dbInfo").textContent = (live ? "● Canlı · " : (baglantiHata && canliOrtam() ? "● Bağlantı yok · " : "")) + (products.length ? products.length + " ürün" : "Liste yok");
    $("dbInfo").classList.toggle("kopuk", !live && !!baglantiHata && canliOrtam());
    const d = meta.updated ? new Date(meta.updated).toLocaleString("tr-TR") : "-";
    $("dataStats").textContent = products.length + " ürün kayıtlı. Son güncelleme: " + d + (meta.source ? " (" + meta.source + ")" : "");
  }

  const isKg = p => /^(kg|kilo|kilogram|gr|gram)$/i.test(String(p.birim || "").trim());

  function lookup(code) {
    code = Scale.normCode(code);
    if (!code) return null;
    const direct = byBarcode.get(code) || (code.length === 12 ? byBarcode.get("0" + code) : null) || (code.length === 13 && code[0] === "0" ? byBarcode.get(code.slice(1)) : null)
      || byStokKodu.get(code) || (code.length === 12 ? byStokKodu.get("0" + code) : null) || (code.length === 13 && code[0] === "0" ? byStokKodu.get(code.slice(1)) : null);
    if (direct) return { product: direct };
    const parsed = Scale.parseScale(code, settings);
    if (parsed) {
      const p = Scale.findByPlu(products, parsed, settings);
      if (p) return { product: p, scale: parsed };
      return { notFound: true, scale: parsed };
    }
    return { notFound: true };
  }

  function addFromCode(code, snap) {
    if (!products.length) { flash("Önce Ayarlar'dan ürün listesini yükle.", "warn"); return; }
    const r = lookup(code);
    if (r && r.notFound && r.scale && settings.unknownScale !== "none") {
      handleWeighed(r.scale, code, snap);
      return;
    }
    if (!r || r.notFound) {
      const extra = r && r.scale ? " (Terazi PLU " + r.scale.plu + ")" : "";
      flash("Bulunamadı: " + code + extra, "err");
      beep(false);
      return;
    }
    const p = r.product;
    beep(true);
    if (r.scale) {
      let kg, amount;
      if (r.scale.valType === "price") { amount = r.scale.amount; kg = p.fiyat ? amount / p.fiyat : 0; }
      else { kg = r.scale.kg; amount = kg * p.fiyat; }
      pushItem({ ad: p.ad, fiyat: p.fiyat, birim: "KG", miktar: kg, tutar: amount, kod: code, sabit: r.scale.valType === "price" });
      return;
    }
    addUnit(p, code);
  }

  function addUnit(p, code) {
    const existing = basket.find(i => i.kod === code && i.birim !== "KG" && !i.sabit && i.fiyat === p.fiyat);
    if (existing) { existing.miktar += 1; existing.tutar = existing.miktar * existing.fiyat; saveBasket(); flashItem(existing); return; }
    const birim = isKg(p) ? "ADET" : (p.birim || "ADET");
    pushItem({ ad: p.ad, fiyat: p.fiyat, birim, miktar: 1, tutar: p.fiyat, kod: code, birimind: p.birimind || 0 });
  }

  function addProduct(p) {
    const code = Scale.normCode(String(p.barkod || "").split(/[;,|\s]+/)[0]) || (p.plu ? "PLU" + p.plu : "AD" + p.ad);
    addUnit(p, code);
  }

  function pushItem(item) {
    item.id = Date.now() + Math.random();
    basket.unshift(item);
    saveBasket();
    flashItem(item);
  }

  function weighedName() { return settings.unknownName || "Ağırlıklı işlem"; }

  function handleWeighed(scale, code, snap) {
    if (scale.valType === "price") {
      beep(true);
      pushItem({ ad: weighedName(), fiyat: scale.amount, birim: "ADET", miktar: 1, tutar: scale.amount, kod: code, sabit: true });
      return;
    }
    const kg = scale.kg;
    if (settings.unknownScale === "ocr" && snap && window.LabelOCR) {
      busy = true;
      beep(true);
      flash("Etiket okunuyor… " + kgFmt(kg) + " kg", "warn");
      LabelOCR.readLabel(snap.canvas, kg, 9000, snap.corners).then(res => {
        if (res.match) pushWeighed(kg, res.match.unit, res.match.total, code, true);
        else { beep(false); askUnitPrice(kg, code, res.nums, null); }
      }).catch(() => askUnitPrice(kg, code, [], null)).finally(() => { busy = false; });
      return;
    }
    beep(true);
    askUnitPrice(kg, code, [], null);
  }

  function rememberUnit(u) {
    const list = store.get("recentUnits", []).filter(x => x !== u);
    list.unshift(u);
    store.set("recentUnits", list.slice(0, 4));
  }

  function pushWeighed(kg, unit, total, code, fromOcr) {
    rememberUnit(unit);
    pushItem({ ad: weighedName(), fiyat: unit, birim: "KG", miktar: kg, tutar: total != null ? total : round2(unit * kg), kod: code, agirlikli: true, okundu: !!fromOcr });
  }

  function askUnitPrice(kg, code, nums, item) {
    busy = true;
    const dlg = $("priceDialog");
    $("pTitle").textContent = weighedName() + " · " + kgFmt(kg) + " kg";
    const unitIn = $("pUnit"), totalIn = $("pTotal");
    unitIn.value = item ? String(item.fiyat).replace(".", ",") : "";
    totalIn.value = item ? String(item.tutar).replace(".", ",") : "";
    const num = v => parseFloat(String(v).replace(/\./g, "").replace(",", ".")) || 0;
    unitIn.oninput = () => { const u = num(unitIn.value); totalIn.value = u > 0 ? String(round2(u * kg)).replace(".", ",") : ""; };
    totalIn.oninput = () => { const t = num(totalIn.value); unitIn.value = t > 0 ? String(round2(t / kg)).replace(".", ",") : ""; };
    const quick = $("pQuick");
    quick.innerHTML = "";
    const addBtn = (label, fn) => { const b = document.createElement("button"); b.type = "button"; b.className = "btn sm"; b.textContent = label; b.onclick = fn; quick.appendChild(b); };
    store.get("recentUnits", []).forEach(u => addBtn(tl(u) + "/kg", () => { unitIn.value = String(u).replace(".", ","); unitIn.oninput(); }));
    const seen = new Set();
    (nums || []).filter(n => n.decimals === 2 && n.value > 0 && !seen.has(n.value) && seen.add(n.value)).slice(0, 3)
      .forEach(n => addBtn("Tutar " + tl(n.value), () => { totalIn.value = String(n.value).replace(".", ","); totalIn.oninput(); }));
    dlg.onclose = () => {
      busy = false;
      if (dlg.returnValue !== "ok") { if (!item) $("lastScan").hidden = true; return; }
      let u = num(unitIn.value), t = num(totalIn.value);
      if (!(u > 0) && t > 0) u = round2(t / kg);
      if (!(t > 0) && u > 0) t = round2(u * kg);
      if (!(u > 0)) return;
      if (item) { item.fiyat = u; item.tutar = t; item.okundu = false; rememberUnit(u); saveBasket(); flashItem(item); }
      else pushWeighed(kg, u, t, code, false);
    };
    dlg.returnValue = "";
    dlg.showModal();
    setTimeout(() => unitIn.focus(), 50);
  }

  function flashItem(item) {
    const qty = item.birim === "KG" ? kgFmt(item.miktar) + " kg" : item.miktar + " " + lower(item.birim || "adet");
    $("lastScan").hidden = false;
    $("lastScan").className = "last ok";
    $("lastScan").innerHTML = "<b></b><span></span><strong></strong>";
    $("lastScan").children[0].textContent = item.ad;
    $("lastScan").children[1].textContent = qty + " × " + tl(item.fiyat) + (item.birim === "KG" ? "/kg" : "") + (item.okundu ? " · etiketten okundu, kontrol et" : "");
    $("lastScan").children[2].textContent = tl(item.tutar);
  }

  function flash(text, kind) {
    if ($("tab-fiyat").classList.contains("active")) { fMsg(text, kind === "ok" ? "ok" : "err"); return; }
    if ($("tab-ekle").classList.contains("active")) { aMsg(text, kind === "ok" ? "ok" : "err"); return; }
    $("lastScan").hidden = false;
    $("lastScan").className = "last " + (kind || "");
    $("lastScan").textContent = text;
  }

  function saveBasket() { store.set("basket", basket); renderBasket(); }

  function renderBasket() {
    const ul = $("basket");
    ul.innerHTML = "";
    let total = 0;
    basket.forEach(item => {
      total += Number(item.tutar) || 0;
      const li = document.createElement("li");
      const qty = item.birim === "KG" ? kgFmt(item.miktar) + " kg" : item.miktar + " " + lower(item.birim || "adet");
      li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong><div class="acts"></div>';
      li.querySelector("b").textContent = item.ad;
      li.querySelector("span").textContent = qty + " × " + tl(item.fiyat) + (item.okundu ? " · etiketten" : "");
      li.querySelector("strong").textContent = tl(item.tutar);
      const acts = li.querySelector(".acts");
      if (!item.sabit) {
        const edit = document.createElement("button");
        edit.className = "btn sm"; edit.type = "button"; edit.textContent = "✎";
        edit.onclick = () => item.agirlikli ? askUnitPrice(item.miktar, item.kod, [], item) : askQty(item, q => { item.miktar = q; item.tutar = q * item.fiyat; saveBasket(); });
        acts.appendChild(edit);
      }
      const del = document.createElement("button");
      del.className = "btn sm danger"; del.type = "button"; del.textContent = "✕";
      del.onclick = () => { basket = basket.filter(i => i !== item); saveBasket(); };
      acts.appendChild(del);
      ul.appendChild(li);
    });
    $("total").textContent = tl(total);
    $("itemCount").textContent = basket.length + " kalem";
  }

  function askQty(p, cb) {
    const kg = isKg(p) || p.birim === "KG";
    $("qtyTitle").textContent = p.ad;
    $("qtyHint").textContent = kg ? "Gram yaz (fiyat " + tl(p.fiyat) + "/kg)" : "Adet yaz";
    $("qtyInput").value = p.miktar ? (kg ? Math.round(p.miktar * 1000) : p.miktar) : "";
    const quick = $("qtyQuick");
    quick.innerHTML = "";
    (kg ? [100, 250, 500, 1000] : [1, 2, 3, 5]).forEach(v => {
      const b = document.createElement("button");
      b.type = "button"; b.className = "btn sm"; b.textContent = kg ? (v >= 1000 ? v / 1000 + " kg" : v + " gr") : v;
      b.onclick = () => { $("qtyInput").value = v; };
      quick.appendChild(b);
    });
    const dlg = $("qtyDialog");
    dlg.onclose = () => {
      if (dlg.returnValue !== "ok") return;
      const n = parseFloat(String($("qtyInput").value).replace(",", "."));
      if (!(n > 0)) return;
      cb(kg ? n / 1000 : n);
    };
    dlg.returnValue = "";
    dlg.showModal();
    setTimeout(() => $("qtyInput").focus(), 50);
  }

  let audioCtx;
  function beep(ok) {
    try { if (navigator.vibrate) navigator.vibrate(ok ? 60 : [80, 60, 80]); } catch (e) { }
    try {
      audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
      const o = audioCtx.createOscillator(), g = audioCtx.createGain();
      o.frequency.value = ok ? 1500 : 300;
      g.gain.value = 0.08;
      o.connect(g); g.connect(audioCtx.destination);
      o.start(); o.stop(audioCtx.currentTime + (ok ? 0.08 : 0.25));
    } catch (e) { }
  }

  let stream = null, scanning = false, zxingReader = null, lastCode = "", lastTime = 0;
  let camTrack = null, torchOn = false, zoomOn = false, backCams = [], camIndex = -1, detectTimer = null, focusTimer = null;

  function snapshot(corners) {
    const v = $("video");
    if (!v.videoWidth) return null;
    const c = document.createElement("canvas");
    c.width = v.videoWidth;
    c.height = v.videoHeight;
    c.getContext("2d").drawImage(v, 0, 0, c.width, c.height);
    return { canvas: c, corners };
  }

  function cornersFromLine(pts) {
    if (!pts || pts.length < 2) return null;
    const a = pts[0], b = pts[pts.length - 1];
    const dx = b.x - a.x, dy = b.y - a.y, len = Math.hypot(dx, dy);
    if (len < 10) return null;
    const nx = -dy / len, ny = dx / len, h = len * 0.16;
    return [
      { x: a.x - nx * h, y: a.y - ny * h }, { x: b.x - nx * h, y: b.y - ny * h },
      { x: b.x + nx * h, y: b.y + ny * h }, { x: a.x + nx * h, y: a.y + ny * h }
    ];
  }

  let lastSeen = 0, scanMode = "hesap";

  function onDetected(code, corners) {
    const now = Date.now();
    if (code === lastCode && now - lastSeen < 1500) { lastSeen = now; return; }
    if (busy || $("priceDialog").open || $("qtyDialog").open || $("stokDialog").open) { if (code === lastCode) lastSeen = now; return; }
    if (now - lastTime < 600) return;
    lastCode = code; lastTime = now; lastSeen = now;
    if (scanMode === "sorgu") { sorguGoster(code); return; }
    if (scanMode === "stok") { stokScan(code); return; }
    if (scanMode === "fiyat") { handlePriceScan(code); return; }
    if (scanMode === "ekle") { handleAddScan(code); return; }
    const snap = Scale.parseScale(code, settings) ? snapshot(corners) : null;
    addFromCode(code, snap);
  }

  function videoConstraints(deviceId) {
    const v = { width: { ideal: 1920 }, height: { ideal: 1080 }, frameRate: { ideal: 30 } };
    if (deviceId) v.deviceId = { exact: deviceId };
    else v.facingMode = { ideal: "environment" };
    return { video: v, audio: false };
  }

  async function listBackCams() {
    try {
      const all = (await navigator.mediaDevices.enumerateDevices()).filter(d => d.kind === "videoinput");
      const back = all.filter(d => /back|rear|arka|environment/i.test(d.label));
      return back.length ? back : all;
    } catch (e) { return []; }
  }

  function pickMainCam(list) {
    const saved = store.get("camId", "");
    let i = list.findIndex(d => d.deviceId === saved);
    if (i >= 0) return i;
    i = list.findIndex(d => /camera2? 0\b|camera 0\b/i.test(d.label));
    if (i >= 0) return i;
    i = list.findIndex(d => !/wide|ultra|tele|geniş|depth|macro/i.test(d.label));
    return i >= 0 ? i : 0;
  }

  async function startScan() {
    if (scanning) return;
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
      flash("Kamera bu tarayıcıda açılamıyor. Uygulamayı https adresinden aç.", "err");
      return;
    }
    $("scanner").hidden = false;
    $("scanner").classList.toggle("kisa", scanMode === "sorgu");
    scanning = true;
    lastCode = "";
    try {
      let s = await navigator.mediaDevices.getUserMedia(videoConstraints(null));
      backCams = await listBackCams();
      const current = s.getVideoTracks()[0].getSettings().deviceId;
      const want = backCams.length ? pickMainCam(backCams) : -1;
      if (want >= 0 && backCams[want].deviceId && backCams[want].deviceId !== current) {
        s.getTracks().forEach(t => t.stop());
        try { s = await navigator.mediaDevices.getUserMedia(videoConstraints(backCams[want].deviceId)); camIndex = want; }
        catch (e) { s = await navigator.mediaDevices.getUserMedia(videoConstraints(null)); camIndex = backCams.findIndex(d => d.deviceId === current); }
      } else camIndex = backCams.findIndex(d => d.deviceId === current);
      if (!scanning) { s.getTracks().forEach(t => t.stop()); return; }
      await runDecoder(s);
    } catch (e) {
      stopScan();
      flash("Kamera açılamadı: " + (e && e.message ? e.message : e), "err");
    }
  }

  async function runDecoder(s) {
    stream = s;
    const video = $("video");
    video.srcObject = s;
    await video.play().catch(() => { });
    tuneCamera(s);
    if (settings.unknownScale === "ocr" && window.LabelOCR) setTimeout(() => LabelOCR.warm().catch(() => { }), 1500);
    if ("BarcodeDetector" in window) {
      try {
        const formats = await BarcodeDetector.getSupportedFormats();
        const want = ["ean_13", "ean_8", "upc_a", "upc_e", "code_128", "code_39", "itf"].filter(f => formats.includes(f));
        if (want.length) {
          const detector = new BarcodeDetector({ formats: want });
          const loop = async () => {
            if (!scanning || stream !== s) return;
            try {
              const codes = await detector.detect(video);
              if (codes.length) onDetected(codes[0].rawValue, codes[0].cornerPoints && codes[0].cornerPoints.length === 4 ? codes[0].cornerPoints.map(p => ({ x: p.x, y: p.y })) : null);
            } catch (e) { }
            detectTimer = setTimeout(loop, 100);
          };
          loop();
          return;
        }
      } catch (e) { }
    }
    const hints = new Map();
    hints.set(ZXing.DecodeHintType.POSSIBLE_FORMATS, [ZXing.BarcodeFormat.EAN_13, ZXing.BarcodeFormat.EAN_8, ZXing.BarcodeFormat.UPC_A, ZXing.BarcodeFormat.UPC_E, ZXing.BarcodeFormat.CODE_128, ZXing.BarcodeFormat.CODE_39, ZXing.BarcodeFormat.ITF]);
    hints.set(ZXing.DecodeHintType.TRY_HARDER, true);
    const reader = new ZXing.MultiFormatReader();
    reader.setHints(hints);
    const c = document.createElement("canvas");
    const g = c.getContext("2d", { willReadFrequently: true });
    const loop = () => {
      if (!scanning || stream !== s) return;
      if (video.videoWidth) {
        const k = Math.min(1, 1280 / Math.max(video.videoWidth, video.videoHeight));
        c.width = Math.round(video.videoWidth * k);
        c.height = Math.round(video.videoHeight * k);
        g.drawImage(video, 0, 0, c.width, c.height);
        try {
          const res = reader.decodeWithState(new ZXing.BinaryBitmap(new ZXing.HybridBinarizer(new ZXing.HTMLCanvasElementLuminanceSource(c))));
          const pts = (res.getResultPoints() || []).map(p => ({ x: p.getX() / k, y: p.getY() / k }));
          onDetected(res.getText(), cornersFromLine(pts));
        } catch (e) { }
      }
      detectTimer = setTimeout(loop, 140);
    };
    loop();
  }

  function tuneCamera(s) {
    camTrack = s && s.getVideoTracks ? s.getVideoTracks()[0] : null;
    const caps = camTrack && camTrack.getCapabilities ? camTrack.getCapabilities() : {};
    if (caps.focusMode && caps.focusMode.includes("continuous")) camTrack.applyConstraints({ advanced: [{ focusMode: "continuous" }] }).catch(() => { });
    $("torch").hidden = !caps.torch;
    $("zoom").hidden = !(caps.zoom && caps.zoom.max >= 1.8);
    $("switchCam").hidden = backCams.length < 2;
    zoomOn = false; torchOn = false;
    const st = camTrack && camTrack.getSettings ? camTrack.getSettings() : {};
    const name = camIndex >= 0 && backCams[camIndex] ? "Kamera " + (camIndex + 1) + "/" + backCams.length : "";
    $("camInfo").textContent = [st.width && st.height ? st.width + "×" + st.height : "", name].filter(Boolean).join(" · ");
  }

  function toggleTorch() {
    if (!camTrack) return;
    torchOn = !torchOn;
    camTrack.applyConstraints({ advanced: [{ torch: torchOn }] }).catch(() => { torchOn = false; });
  }

  function toggleZoom() {
    if (!camTrack) return;
    const caps = camTrack.getCapabilities ? camTrack.getCapabilities() : {};
    if (!caps.zoom) return;
    zoomOn = !zoomOn;
    camTrack.applyConstraints({ advanced: [{ zoom: zoomOn ? Math.min(2, caps.zoom.max) : Math.max(1, caps.zoom.min) }] }).catch(() => { });
    $("zoom").textContent = zoomOn ? "🔍 Normal" : "🔍 Yakın";
  }

  function tapFocus(e) {
    if (!camTrack || !camTrack.getCapabilities) return;
    const caps = camTrack.getCapabilities();
    if (!caps.focusMode) return;
    const r = $("video").getBoundingClientRect();
    const adv = {};
    if (caps.focusMode.includes("single-shot")) adv.focusMode = "single-shot";
    else if (caps.focusMode.includes("manual") === false && caps.focusMode.includes("continuous")) adv.focusMode = "continuous";
    if ("pointsOfInterest" in caps || (camTrack.getSettings && "pointsOfInterest" in camTrack.getSettings())) {
      adv.pointsOfInterest = [{ x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height }];
    }
    camTrack.applyConstraints({ advanced: [adv] }).catch(() => { });
    clearTimeout(focusTimer);
    focusTimer = setTimeout(() => {
      if (camTrack && caps.focusMode.includes("continuous")) camTrack.applyConstraints({ advanced: [{ focusMode: "continuous" }] }).catch(() => { });
    }, 1500);
    const dot = $("focusDot");
    dot.style.left = (e.clientX - r.left) + "px";
    dot.style.top = (e.clientY - r.top) + "px";
    dot.hidden = false;
    setTimeout(() => { dot.hidden = true; }, 700);
  }

  async function switchCamera() {
    if (backCams.length < 2) return;
    const next = (camIndex + 1) % backCams.length;
    stopDecoder();
    try {
      const s = await navigator.mediaDevices.getUserMedia(videoConstraints(backCams[next].deviceId));
      camIndex = next;
      store.set("camId", backCams[next].deviceId);
      await runDecoder(s);
    } catch (e) {
      flash("Bu kamera açılamadı, sıradakini dene.", "warn");
      camIndex = next;
    }
  }

  function stopDecoder() {
    clearTimeout(detectTimer);
    if (zxingReader) { try { zxingReader.reset(); } catch (e) { } zxingReader = null; }
    if (stream) { stream.getTracks().forEach(t => t.stop()); stream = null; }
    camTrack = null;
  }

  function stopScan() {
    if (scanMode === "sorgu") sorguKapat();
    scanning = false;
    stopDecoder();
    torchOn = false; zoomOn = false;
    $("scanner").hidden = true;
    $("video").srcObject = null;
  }

  function search(q, limit) {
    q = lower(q).trim();
    if (!q) return products.slice(0, limit);
    const words = q.split(/\s+/);
    const first = words[0];
    const rank = p => {
      const kod = lower(p.kod || "");
      if (q === String(p.barkod) || (p.plu && q === String(p.plu)) || q === kod) return 0;
      const ad = lower(p.ad);
      const trz = kod.startsWith("trz-");
      const starts = ad.startsWith(q);
      if (trz && starts) return 1;
      const wordStart = ad.split(/[\s.,;:()\-\/]+/).some(w => w.startsWith(first));
      if (trz && wordStart) return 2;
      if (trz) return 3;
      if (starts) return 4;
      if (wordStart) return 5;
      return 6;
    };
    const found = [];
    products.forEach((p, i) => {
      const hay = lower(p.ad) + " " + p.barkod + " " + p.plu + " " + lower(p.kod || "");
      if (words.every(w => hay.includes(w))) found.push({ p, i, r: rank(p) });
    });
    found.sort((a, b) => a.r - b.r || a.i - b.i);
    return found.slice(0, limit).map(x => x.p);
  }

  const noop = () => { };

  function productLi(p, onClick) {
    const li = document.createElement("li");
    li.innerHTML = '<div class="info"><b></b><span class="muted small"></span></div><strong></strong>';
    li.querySelector("b").textContent = p.ad;
    li.querySelector("span").textContent = [p.kod && p.kod !== p.barkod ? p.kod : "", p.barkod, p.plu ? "PLU " + p.plu : ""].filter(Boolean).join(" · ");
    li.querySelector("strong").textContent = tl(p.fiyat);
    li.onclick = () => onClick(p);
    return li;
  }

  function renderSuggest() {
    const q = $("manualInput").value.trim();
    const ul = $("suggest");
    ul.innerHTML = "";
    if (q.length < 2 || /^\d{6,}$/.test(q)) return;
    search(q, 8).forEach(p => ul.appendChild(productLi(p, x => { addProduct(x); $("manualInput").value = ""; ul.innerHTML = ""; })));
  }

  function urTarihMetni(t) {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(t || "");
    return m ? m[3] + "." + m[2] + "." + m[1] : "";
  }

  function renderList() {
    const ul = $("productList");
    ul.innerHTML = "";
    if (!products.length) { ul.innerHTML = '<li class="muted">Henüz ürün yok. Ayarlar\'dan liste yükle.</li>'; return; }
    const sira = $("urSira").value;
    const q = $("searchInput").value;
    let res;
    if (sira === "ad") res = search(q, 200);
    else {
      const yon = sira === "yeni" ? -1 : 1;
      const k = p => (p.tarih || "0000-00-00 00:00") + "|" + String(p.stok || 0).padStart(10, "0") + "|" + String(p.birimind || 0).padStart(10, "0");
      res = (q.trim() ? search(q, 100000) : products.slice()).sort((a, b) => (k(a) < k(b) ? -1 : k(a) > k(b) ? 1 : 0) * yon).slice(0, 200);
    }
    res.forEach(p => {
      const li = productLi(p, x => { addProduct(x); switchTab("hesap"); });
      if (sira !== "ad" && p.tarih) { const sp = li.querySelector("span"); sp.textContent = urTarihMetni(p.tarih) + (sp.textContent ? " · " + sp.textContent : ""); }
      ul.appendChild(li);
    });
  }

  let tzHata = "", tzYukleniyor = false;

  function tzSatirlar() {
    const gor = new Set();
    const urunler = [];
    products.forEach(p => {
      if (!/^TRZ-/i.test(p.kod || "") || !p.birimind || gor.has(p.kod)) return;
      gor.add(p.kod);
      urunler.push(p);
    });
    const cl = clData || [];
    return urunler.map(p => {
      const n = trzKod(p.kod);
      const plular = cl.filter(x => x.kod === n && x.plu < 1000).map(x => x.plu).sort((a, b) => a - b);
      return { p, plular };
    }).sort((a, b) => {
      const x = a.plular.length ? a.plular[0] : Infinity;
      const y = b.plular.length ? b.plular[0] : Infinity;
      if (x !== y) return x < y ? -1 : 1;
      return a.p.ad.localeCompare(b.p.ad, "tr-TR");
    });
  }

  function tzCiz() {
    const ul = $("tzList");
    ul.innerHTML = "";
    const q = lower($("tzAra").value.trim());
    const tum = tzSatirlar();
    const sonuc = tum.filter(s => !q || lower(s.p.ad).includes(q) || (/^\d+$/.test(q) && s.plular.some(n => String(n).startsWith(q))));
    $("tzSayi").textContent = tzYukleniyor ? "Okunuyor…" : sonuc.length + " ürün";
    const tikla = fiyatSekmesi();
    sonuc.slice(0, 400).forEach(s => {
      const li = document.createElement("li");
      li.className = "tz-satir";
      li.innerHTML = '<div class="tz-plu"></div><div class="info"><b></b></div><strong></strong>';
      const plu = li.querySelector(".tz-plu");
      if (s.plular.length) s.plular.forEach(n => { const d = document.createElement("div"); d.textContent = n; plu.appendChild(d); });
      else plu.textContent = "—";
      li.querySelector("b").textContent = s.p.ad;
      li.querySelector("strong").textContent = tl(s.p.fiyat);
      if (tikla) li.onclick = () => { switchTab("fiyat"); selectForPrice(s.p); };
      else li.style.cursor = "default";
      ul.appendChild(li);
    });
    if (!tum.length) ul.innerHTML = '<li class="muted">Terazi ürünü bulunamadı.</li>';
  }

  async function renderTerazi(onbellek) {
    tzCiz();
    if (tzYukleniyor) return;
    tzYukleniyor = true;
    $("tzSayi").textContent = "Okunuyor…";
    try {
      await loadCL(!onbellek);
      tzHata = "";
    } catch (e) {
      tzHata = (e && e.message) || "bilinmeyen hata";
    }
    tzYukleniyor = false;
    const m = $("tzMsg");
    m.textContent = tzHata ? "Terazi PLU'ları okunamadı: " + tzHata : "";
    m.className = tzHata ? "msg err" : "msg";
    tzCiz();
  }

  const FT_BIRIMLER = [["KGM", "kg"], ["C62", "adet"], ["PA", "paket*"], ["GRM", "gram"]];
  const FT_KDVLER = [0, 1, 8, 10, 18, 20];
  const FT_ALICI = [["vergi_dairesi", "ftVergiDairesi"], ["unvan", "ftUnvan"], ["adi", "ftAdi"], ["soyadi", "ftSoyadi"], ["tel", "ftTel"], ["fax", "ftFax"], ["sehir", "ftSehir"], ["ilce", "ftIlce"], ["cadde_sokak", "ftCadde"], ["bina_adi", "ftBinaAdi"], ["posta_kodu", "ftPosta"], ["bina_no", "ftBinaNo"], ["kapi_no", "ftKapiNo"], ["eposta", "ftEposta"]];
  let ftMus = [], ftSecili = null, ftTur = "", ftSatirlar = [], ftYuklendi = false, ftMesgul = false;

  function ftMsg(id, text, kind) { const e = $(id); e.textContent = text || ""; e.className = "msg " + (kind || ""); }

  function ftCents(s) {
    const t = String(s == null ? "" : s).trim().replace(",", ".");
    if (!/^\d+(\.\d{0,2})?$/.test(t)) return null;
    const p = t.split(".");
    return parseInt(p[0], 10) * 100 + parseInt(((p[1] || "") + "00").slice(0, 2), 10);
  }

  function ftNum(s) {
    const t = String(s == null ? "" : s).trim().replace(",", ".");
    if (!/^\d+(\.\d{1,3})?$/.test(t)) return null;
    const n = parseFloat(t);
    return n > 0 ? n : null;
  }

  function ftFmt(c) {
    const neg = c < 0;
    c = Math.abs(c);
    return (neg ? "-" : "") + Math.floor(c / 100) + "," + String(c % 100).padStart(2, "0");
  }

  function ftSatirHesap(sat, kdvDahil) {
    const v = ftCents(sat.tutar);
    if (v === null || v <= 0) return null;
    const k = Number(sat.kdv);
    let T = v;
    if (!kdvDahil) T = Math.floor((v * (100 + k) * 2 + 100) / 200);
    const bol = 100 + k;
    const tutar = Math.floor((T * 100 * 2 + bol) / (2 * bol));
    return { T, tutar, kdv: T - tutar };
  }

  function ftToplam() {
    const dahil = $("ftKdvDahil").checked;
    let m = 0, k = 0, o = 0, tam = true;
    ftSatirlar.forEach(s => {
      const h = ftSatirHesap(s, dahil);
      if (!h) { tam = false; return; }
      m += h.tutar; k += h.kdv; o += h.T;
    });
    return { matrah: m, kdv: k, odenecek: o, tam };
  }

  function ftOzetCiz() {
    const t = ftToplam();
    $("ftOzet").textContent = "Matrah: " + ftFmt(t.matrah) + " · KDV: " + ftFmt(t.kdv) + " · Ödenecek: " + ftFmt(t.odenecek) + " TL";
  }

  function ftSatirYeni(o) {
    return Object.assign({ ad: "", birim: "KGM", kdv: 1, miktar: "1", tutar: "" }, o || {});
  }

  function ftSatirCiz() {
    const kap = $("ftSatirlar");
    kap.innerHTML = "";
    ftSatirlar.forEach((s, i) => {
      const d = document.createElement("div");
      d.className = "ft-satir";
      d.innerHTML = '<label class="ft-ad">Ürün<input data-k="ad" autocomplete="off"></label><label>Birim<select data-k="birim"></select></label><label>KDV %<select data-k="kdv"></select></label><label>Miktar<input data-k="miktar" inputmode="decimal" autocomplete="off"></label><label>Toplam tutar<input data-k="tutar" inputmode="decimal" autocomplete="off" placeholder="0,00"></label><button class="btn sm danger ft-sil" type="button">Satırı sil</button>';
      const bs = d.querySelector('[data-k="birim"]');
      FT_BIRIMLER.forEach(([v, a]) => { const o = document.createElement("option"); o.value = v; o.textContent = a; bs.appendChild(o); });
      const ks = d.querySelector('[data-k="kdv"]');
      FT_KDVLER.concat(FT_KDVLER.includes(Number(s.kdv)) ? [] : [Number(s.kdv)]).forEach(v => { const o = document.createElement("option"); o.value = String(v); o.textContent = String(v); ks.appendChild(o); });
      d.querySelectorAll("[data-k]").forEach(el => {
        const k = el.dataset.k;
        el.value = String(s[k]);
        if (s.okundu && String(s[k]) !== "") el.classList.add("ft-dolu");
        el.oninput = el.onchange = () => { s[k] = k === "kdv" ? Number(el.value) : el.value; el.classList.remove("ft-dolu"); ftOzetCiz(); };
      });
      d.querySelector(".ft-sil").onclick = () => { ftSatirlar.splice(i, 1); ftSatirCiz(); };
      kap.appendChild(d);
    });
    ftOzetCiz();
  }

  function ftTurCiz() {
    const e = $("ftTur");
    if (ftTur === "efatura") { e.textContent = "e-Fatura mükellefi"; e.className = "msg ok"; }
    else if (ftTur === "earsiv") { e.textContent = "e-Arşiv (e-Fatura mükellefi değil)"; e.className = "msg"; }
    else { e.textContent = ""; e.className = "msg"; }
  }

  function ftFormDoldur(m) {
    const a = (m && m.alici) || {};
    FT_ALICI.forEach(([k, id]) => { $(id).value = a[k] || ""; });
    $("ftVkn").value = (m && m.vkn) || "";
    $("ftEpostaGonder").checked = !!(m && m.eposta_gonder);
    ftTur = (m && m.tur) || "";
    ftTurCiz();
  }

  function ftAliciOku() {
    const a = {};
    FT_ALICI.forEach(([k, id]) => { a[k] = $(id).value.trim(); });
    a.vkn_tckn = $("ftVkn").value.trim();
    return a;
  }

  function ftMusAc(m, yeni) {
    ftSecili = yeni ? null : m.vkn;
    ftFormDoldur(m);
    $("ftMusForm").hidden = false;
    $("ftSatirCard").hidden = false;
    $("ftMusSil").hidden = !!yeni;
    $("ftVkn").readOnly = !yeni;
    ftMsg("ftMusMsg", "");
    ftMsg("ftMsg", "");
    $("ftSonuc").hidden = true;
    $("ftNot").value = (m && m.not) || "";
    ftSatirlar = ((m && m.urunler) || []).map(u => ftSatirYeni({ ad: u.ad, birim: u.birim, kdv: u.kdv }));
    if (!ftSatirlar.length) ftSatirlar.push(ftSatirYeni());
    ftSatirCiz();
    $("ftMusKutu").open = false;
    $("ftAra").value = "";
    ftAra();
  }

  function ftMusAd(m) {
    const a = m.alici || {};
    return a.unvan || ((a.adi || "") + " " + (a.soyadi || "")).trim();
  }

  function ftAra() {
    const ul = $("ftSuggest");
    ul.innerHTML = "";
    const q = $("ftAra").value.trim().toLocaleLowerCase("tr-TR");
    $("ftMusBaslik").textContent = "Kayıtlı müşteriler (" + ftMus.length + ")";
    $("ftAra").hidden = ftMus.length < 8;
    ftMus.filter(m => {
      const a = m.alici || {};
      const ad = ((a.unvan || "") + " " + (a.adi || "") + " " + (a.soyadi || "")).toLocaleLowerCase("tr-TR");
      return ad.includes(q) || String(m.vkn).includes(q);
    }).sort((x, y) => ftMusAd(x).localeCompare(ftMusAd(y), "tr-TR")).forEach(m => {
      const a = m.alici || {};
      const li = document.createElement("li");
      const ad = a.unvan || ((a.adi || "") + " " + (a.soyadi || "")).trim();
      li.innerHTML = "<span></span><strong></strong>";
      li.querySelector("span").textContent = ad;
      li.querySelector("strong").textContent = m.vkn;
      li.onclick = () => ftMusAc(m, false);
      ul.appendChild(li);
    });
    if (!ul.children.length) { const li = document.createElement("li"); li.textContent = "Kayıtlı müşteri bulunamadı."; ul.appendChild(li); }
  }

  async function ftJson(url, opt) {
    const res = await apiFetch(url, Object.assign({ cache: "no-store" }, opt || {}));
    const j = await res.json().catch(() => ({}));
    return { res, j };
  }

  async function ftYukle() {
    try {
      const d = await ftJson("api/fatura/durum");
      if (d.res.ok && d.j.ok) {
        let t = d.j.ayarli ? "Portal bilgileri kasada kayıtlı." : "Kasada fatura-portal.txt yok ya da eksik (vkn ve sifre satırları gerekli).";
        t += d.j.oturumVar ? " Oturum var" + (d.j.oturumZaman ? " (" + String(d.j.oturumZaman).slice(0, 16).replace("T", " ") + ")." : ".") : " Oturum yok; gönderirken kendiliğinden açılır.";
        ftMsg("ftDurum", t, d.j.ayarli ? "" : "err");
      } else ftMsg("ftDurum", "Durum okunamadı: " + ((d.j && d.j.error) || ("HTTP " + d.res.status)), "err");
    } catch (e) { ftMsg("ftDurum", "Durum okunamadı: " + e.message, "err"); }
    try {
      const m = await ftJson("api/fatura/musteriler");
      if (m.res.ok && m.j.ok) { ftMus = m.j.musteriler || []; ftYuklendi = true; ftAra(); }
    } catch (e) { }
    ftGecmisYukle();
  }

  async function ftGecmisYukle() {
    const ul = $("ftGecmis");
    try {
      const g = await ftJson("api/fatura/gecmis");
      if (!g.res.ok || !g.j.ok) throw new Error((g.j && g.j.error) || ("HTTP " + g.res.status));
      ul.innerHTML = "";
      const n = new Date();
      const bugun = n.getFullYear() + "-" + String(n.getMonth() + 1).padStart(2, "0") + "-" + String(n.getDate()).padStart(2, "0");
      const liste = (g.j.gecmis || []).filter(x => String(x.zaman || "").slice(0, 10) === bugun);
      if (!liste.length) { const li = document.createElement("li"); li.textContent = "Bugün kesilen fatura yok."; ul.appendChild(li); return; }
      liste.forEach(x => {
        const li = document.createElement("li");
        li.innerHTML = "<span></span><strong></strong>";
        const durum = x.sonuc === "tamam" ? (x.stype === "send" ? "gönderildi" : "taslak") : (x.sonuc || "");
        li.querySelector("span").textContent = String(x.zaman || "").slice(11, 16) + " · " + (x.ad || x.vkn || "") + " · " + (x.tur === "efatura" ? "e-Fatura" : "e-Arşiv") + " · " + durum;
        li.querySelector("strong").textContent = x.toplam || "";
        ul.appendChild(li);
      });
    } catch (e) {
      ul.innerHTML = "";
      const li = document.createElement("li");
      li.textContent = "Liste okunamadı: " + e.message;
      ul.appendChild(li);
    }
  }

  async function ftGirisYap() {
    if (ftMesgul) return;
    ftMesgul = true;
    $("ftGiris").disabled = true;
    ftMsg("ftGirisMsg", "Bağlanılıyor… (30-60 sn, bu sırada uygulama çalışmaya devam eder)");
    try {
      const r = await ftJson("api/fatura/giris", { method: "POST" });
      if (!(r.res.ok && r.j.ok)) ftMsg("ftGirisMsg", (r.j && (r.j.mesaj || r.j.error)) || ("HTTP " + r.res.status), "err");
      else {
        const bas = Date.now();
        let bitti = false;
        while (Date.now() - bas < 170000) {
          await new Promise(x => setTimeout(x, 3000));
          let d = null;
          try { d = await ftJson("api/fatura/durum"); } catch (e) { continue; }
          if (!d.res.ok || !d.j.ok) continue;
          if (d.j.girisDevam) { ftMsg("ftGirisMsg", "Bağlanılıyor… (" + Math.round((Date.now() - bas) / 1000) + " sn)"); continue; }
          const s = String(d.j.girisSonuc || "");
          if (s === "OK") ftMsg("ftGirisMsg", "Portala bağlanıldı.", "ok");
          else ftMsg("ftGirisMsg", s ? s.replace(/^HATA:\s*/, "Bağlanılamadı: ") : "Bağlantı sonucu okunamadı.", s ? "err" : "");
          bitti = true;
          break;
        }
        if (!bitti) ftMsg("ftGirisMsg", "Bağlantı uzun sürdü. Biraz sonra sayfayı yenileyip durum satırına bak.", "err");
      }
    } catch (e) { ftMsg("ftGirisMsg", "Bağlanılamadı: " + e.message, "err"); }
    ftMesgul = false;
    $("ftGiris").disabled = false;
    ftYukle();
  }

  async function ftGetir() {
    const vkn = $("ftVkn").value.trim();
    if (!/^\d{10,11}$/.test(vkn)) { ftMsg("ftMusMsg", "VKN 10, TCKN 11 haneli olmalı.", "err"); return; }
    ftMsg("ftMusMsg", "Portaldan getiriliyor… (ilk seferde 30-60 sn sürebilir)");
    $("ftGetir").disabled = true;
    try {
      const r = await ftJson("api/fatura/alici?vkn=" + encodeURIComponent(vkn));
      if (!r.res.ok || !r.j.ok) throw new Error((r.j && r.j.error) || ("HTTP " + r.res.status));
      const a = r.j.alici || {};
      FT_ALICI.forEach(([k, id]) => { $(id).value = a[k] || ""; });
      ftTur = r.j.efatura ? "efatura" : "earsiv";
      ftTurCiz();
      ftMsg("ftMusMsg", "Portaldan geldi. Müşterinin verdiği bilgiyle farklıysa düzeltip kaydet.", "ok");
    } catch (e) { ftMsg("ftMusMsg", "Getirilemedi: " + e.message, "err"); }
    $("ftGetir").disabled = false;
  }

  function ftMusGovde() {
    return {
      vkn: $("ftVkn").value.trim(),
      tur: ftTur,
      alici: ftAliciOku(),
      eposta_gonder: $("ftEpostaGonder").checked,
      urunler: ftSatirlar.filter(s => s.ad.trim()).map(s => ({ ad: s.ad.trim(), birim: s.birim, kdv: Number(s.kdv) })),
      not: $("ftNot").value.trim()
    };
  }

  async function ftMusKaydet(sadeceUrun) {
    const b = ftMusGovde();
    if (!/^\d{10,11}$/.test(b.vkn)) { ftMsg("ftMusMsg", "VKN 10, TCKN 11 haneli olmalı.", "err"); return false; }
    if (!b.alici.unvan && !(b.alici.adi && b.alici.soyadi)) { ftMsg("ftMusMsg", "Ünvan ya da ad ve soyad yaz.", "err"); return false; }
    try {
      const r = await ftJson("api/fatura/musteri", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(b) });
      if (!r.res.ok || !r.j.ok) throw new Error((r.j && r.j.error) || ("HTTP " + r.res.status));
      const i = ftMus.findIndex(m => m.vkn === b.vkn);
      if (i >= 0) ftMus[i] = r.j.musteri; else ftMus.push(r.j.musteri);
      ftAra();
      ftSecili = b.vkn;
      $("ftVkn").readOnly = true;
      $("ftMusSil").hidden = false;
      ftMsg("ftMusMsg", sadeceUrun ? "Ürünler müşteriye kaydedildi." : "Müşteri kaydedildi.", "ok");
      return true;
    } catch (e) { ftMsg("ftMusMsg", "Kaydedilemedi: " + e.message, "err"); return false; }
  }

  async function ftMusSil() {
    if (!ftSecili || !confirm("Bu müşteri kayıtlı listeden silinsin mi? (Portaldaki faturalar etkilenmez.)")) return;
    try {
      const r = await ftJson("api/fatura/musteri-sil", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ vkn: ftSecili }) });
      if (!r.res.ok || !r.j.ok) throw new Error((r.j && r.j.error) || ("HTTP " + r.res.status));
      ftMus = ftMus.filter(m => m.vkn !== ftSecili);
      ftAra();
      ftSecili = null;
      $("ftMusForm").hidden = true;
      $("ftSatirCard").hidden = true;
    } catch (e) { ftMsg("ftMusMsg", "Silinemedi: " + e.message, "err"); }
  }

  function ftKesGovde(gonder) {
    const b = ftMusGovde();
    if (!/^\d{10,11}$/.test(b.vkn)) return { hata: "VKN 10, TCKN 11 haneli olmalı." };
    if (!b.alici.unvan && !(b.alici.adi && b.alici.soyadi)) return { hata: "Ünvan ya da ad ve soyad yaz." };
    if (!ftSatirlar.length) return { hata: "En az bir satır ekle." };
    const sat = [];
    for (let i = 0; i < ftSatirlar.length; i++) {
      const s = ftSatirlar[i];
      if (!s.ad.trim()) return { hata: (i + 1) + ". satırın ürün adı boş." };
      if (!ftNum(s.miktar)) return { hata: (i + 1) + ". satırın miktarı geçersiz." };
      const c = ftCents(s.tutar);
      if (c === null || c <= 0) return { hata: (i + 1) + ". satırın tutarı geçersiz." };
      sat.push({ ad: s.ad.trim(), birim: s.birim, miktar: String(s.miktar).trim(), tutar: String(s.tutar).trim(), kdv: Number(s.kdv) });
    }
    return { govde: { vkn: b.vkn, alici: b.alici, eposta_gonder: b.eposta_gonder, satirlar: sat, kdvDahil: $("ftKdvDahil").checked, not: b.not, gonder } };
  }

  async function ftKes(gonder) {
    if (ftMesgul) return;
    const k = ftKesGovde(gonder);
    if (k.hata) { ftMsg("ftMsg", k.hata, "err"); return; }
    const t = ftToplam();
    if (gonder) {
      const ad = k.govde.alici.unvan || (k.govde.alici.adi + " " + k.govde.alici.soyadi);
      if (!confirm(ftFmt(t.odenecek) + " TL tutarında fatura " + ad + " adına gönderilsin mi? Geri alınamaz.")) return;
    }
    ftMesgul = true;
    $("ftTaslak").disabled = true;
    $("ftGonder").disabled = true;
    $("ftSonuc").hidden = true;
    ftMsg("ftMsg", gonder ? "Fatura gönderiliyor… (oturum yoksa 30-60 sn sürer)" : "Taslak kaydediliyor…");
    try {
      const r = await ftJson("api/fatura/kes", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(k.govde) });
      const j = r.j || {};
      const kutu = $("ftSonuc");
      kutu.innerHTML = "<div></div><div></div><div></div>";
      kutu.children[0].textContent = "Tür: " + (j.tur === "efatura" ? "e-Fatura" : j.tur === "earsiv" ? "e-Arşiv" : "-");
      kutu.children[1].textContent = "ETTN: " + (j.ettn || "-");
      kutu.children[2].textContent = (j.mesaj || j.error || ("HTTP " + r.res.status));
      kutu.hidden = false;
      if (r.res.ok && j.ok) ftMsg("ftMsg", j.mesaj || "Tamam.", "ok");
      else ftMsg("ftMsg", j.mesaj || j.error || ("HTTP " + r.res.status), "err");
    } catch (e) { ftMsg("ftMsg", "İstek tamamlanamadı: " + e.message + ". Portalda kontrol edin.", "err"); }
    ftMesgul = false;
    $("ftTaslak").disabled = false;
    $("ftGonder").disabled = false;
    ftGecmisYukle();
  }

  const FT_OKU_ETIKET = [["vkn", "VKN/TCKN"], ["isim", "ad/ünvan"], ["vergi_dairesi", "vergi dairesi"], ["sehir", "şehir"], ["ilce", "mahalle/ilçe"], ["cadde_sokak", "cadde/sokak"], ["bina_no", "bina no"], ["posta_kodu", "posta kodu"], ["tel", "telefon"], ["eposta", "e-posta"]];

  async function ftFaturadanDoldur(dosya) {
    if (!dosya || ftMesgul) return;
    if (!window.FaturaOku) { ftMsg("ftOkuMsg", "Okuyucu yüklenmedi, sayfayı yenile.", "err"); return; }
    ftMesgul = true;
    ftMsg("ftOkuMsg", "Fatura okunuyor… (PDF ve fotoğrafta birkaç saniye sürebilir)");
    $("ftOkuOzet").hidden = true;
    let r;
    try { r = await FaturaOku.dosyaOku(dosya); }
    catch (e) { ftMesgul = false; ftMsg("ftOkuMsg", "Fatura okunamadı: " + e.message, "err"); return; }
    ftMesgul = false;
    const a = r.alici || {};
    const isimVar = !!(a.unvan || (a.adi && a.soyadi));
    if (!r.vkn && !isimVar && !(r.satirlar || []).length) { ftMsg("ftOkuMsg", "Faturadan bilgi okunamadı. Daha net bir dosya ya da fotoğraf dene.", "err"); return; }
    if (ftSecili && !$("ftMusForm").hidden && !confirm("Seçili kayıtlı müşterinin yerine faturadaki bilgiler forma yazılsın mı? (Kaydetmedikçe kayıtlı müşteri değişmez.)")) { ftMsg("ftOkuMsg", ""); return; }
    document.querySelectorAll(".ft-dolu").forEach(e => e.classList.remove("ft-dolu"));
    const kayitli = r.vkn ? ftMus.find(m => m.vkn === r.vkn) : null;
    const satirlar = (r.satirlar || []).map(x => ftSatirYeni({ ad: x.ad, birim: x.birim, kdv: x.kdv, miktar: x.miktar, tutar: x.tutar, okundu: true }));
    if (kayitli && (ftSecili === kayitli.vkn || confirm("Bu VKN ile kayıtlı müşteri var, onu mu kullanalım?"))) {
      ftMusAc(kayitli, false);
    } else {
      ftMusAc({ vkn: r.vkn || "", alici: a, tur: r.tur || "", urunler: [] }, true);
      FT_ALICI.forEach(([k, id]) => { if (a[k]) $(id).classList.add("ft-dolu"); });
      if (r.vkn) $("ftVkn").classList.add("ft-dolu");
    }
    if (satirlar.length) {
      ftSatirlar = satirlar;
      $("ftKdvDahil").checked = true;
      ftSatirCiz();
    }
    if (r.tur && !kayitli) { ftTur = r.tur; ftTurCiz(); }
    ftMsg("ftMusMsg", "Faturadan okunan bilgiler forma yazıldı. Kontrol et, sonra müşteriyi kaydet.", "ok");
    if (r.belirsiz) ftMsg("ftMsg", "Tutar faturadan okundu, kontrol et", "err");
    const bulunan = { vkn: !!r.vkn, isim: isimVar };
    FT_OKU_ETIKET.forEach(([k]) => { if (k !== "vkn" && k !== "isim") bulunan[k] = !!a[k]; });
    const yok = FT_OKU_ETIKET.filter(([k]) => !bulunan[k]).map(x => x[1]);
    const kaynak = r.kaynak === "xml" ? "XML" : r.kaynak === "ocr" ? "fotoğraf/OCR (hata yapabilir)" : "PDF metni";
    const oz = $("ftOkuOzet");
    oz.textContent = "Okunanlar (" + kaynak + "): " + (FT_OKU_ETIKET.length - yok.length) + " alan, " + satirlar.length + " satır." + (yok.length ? " Bulunamayan: " + yok.join(", ") + "." : "") + (satirlar.length ? "" : " Ürün satırı bulunamadı.");
    oz.hidden = false;
    ftMsg("ftOkuMsg", "");
  }

  function faturaBagla() {
    $("ftGiris").onclick = ftGirisYap;
    $("ftDosyaDugme").onclick = () => $("ftDosya").click();
    $("ftKameraDugme").onclick = () => $("ftKamera").click();
    [$("ftDosya"), $("ftKamera")].forEach(i => { i.onchange = () => { const f = i.files && i.files[0]; i.value = ""; ftFaturadanDoldur(f); }; });
    $("ftAra").oninput = ftAra;
    $("ftYeni").onclick = () => { ftMusAc({ vkn: "", alici: {}, urunler: [] }, true); $("ftVkn").focus(); };
    $("ftGetir").onclick = ftGetir;
    $("ftMusKaydet").onclick = () => ftMusKaydet(false);
    $("ftMusSil").onclick = ftMusSil;
    $("ftSatirEkle").onclick = () => { ftSatirlar.push(ftSatirYeni()); ftSatirCiz(); };
    $("ftUrunKaydet").onclick = () => ftMusKaydet(true);
    $("ftKdvDahil").onchange = ftOzetCiz;
    $("ftTaslak").onclick = () => ftKes(false);
    $("ftGonder").onclick = () => ftKes(true);
  }

  function switchTab(name) {
    document.querySelectorAll(".tab").forEach(t => t.classList.toggle("active", t.id === "tab-" + name));
    document.querySelectorAll(".tabs button").forEach(b => b.classList.toggle("active", b.dataset.tab === name));
    stopScan();
    if (name === "urunler") renderList();
    if (name === "terazi") renderTerazi(true);
    if (name === "stok") stokTeraziListe();
    if (name === "sorgu") { scanMode = "sorgu"; startScan(); window.scrollTo(0, 0); }
    if (name === "icerik" && can("icerik") && !icerikler) loadIcerikler();
    if (name === "fatura" && can("fatura")) ftYukle();
    if (name === "ekle" && can("ekle") && (!$("aBirim").options.length || !$("aKdv").options.length)) loadLists();
  }

  const FIELDS = [
    { key: "barkod", label: "Barkod", hints: ["barkod", "barcode", "ean", "barkodno", "barkodu"] },
    { key: "ad", label: "Ürün adı", hints: ["malincinsi", "urunadi", "stokadi", "ad", "adi", "isim", "name", "aciklama", "tanim", "urun", "stokismi", "pluadi"] },
    { key: "fiyat", label: "Satış fiyatı", hints: ["satisfiyati1", "satisfiyati", "satisfiyat", "fiyat", "fiyati", "price", "birimfiyat", "unitprice", "perakende", "satis"] },
    { key: "birim", label: "Birim", hints: ["birim", "birimi", "unit", "olcubirimi", "birimadi"] },
    { key: "plu", label: "Terazi PLU no", hints: ["plu", "pluno", "plukodu", "terazino", "terazikodu", "itemcode"] },
    { key: "kod", label: "Stok kodu", hints: ["kod", "stokkodu", "stokkod", "urunkodu"] }
  ];
  const slug = s => lower(s).replace(/[ıi̇]/g, "i").replace(/ş/g, "s").replace(/ğ/g, "g").replace(/ü/g, "u").replace(/ö/g, "o").replace(/ç/g, "c").replace(/[^a-z0-9]/g, "");

  let importRows = [], importHeaders = [], importName = "";

  function decodeText(buf) {
    const utf = new TextDecoder("utf-8", { fatal: false }).decode(buf);
    if (!utf.includes("�")) return utf.replace(/^﻿/, "");
    try { return new TextDecoder("windows-1254").decode(buf); } catch (e) { return utf; }
  }

  function parseCsv(text) {
    const first = text.split(/\r?\n/)[0] || "";
    const delim = [";", "\t", ",", "|"].map(d => [d, first.split(d).length]).sort((a, b) => b[1] - a[1])[0][0];
    const rows = [];
    let row = [], cell = "", q = false;
    for (let i = 0; i < text.length; i++) {
      const c = text[i];
      if (q) {
        if (c === '"' && text[i + 1] === '"') { cell += '"'; i++; }
        else if (c === '"') q = false;
        else cell += c;
      } else if (c === '"') q = true;
      else if (c === delim) { row.push(cell); cell = ""; }
      else if (c === "\n" || c === "\r") {
        if (c === "\r" && text[i + 1] === "\n") i++;
        row.push(cell); cell = "";
        if (row.some(x => x.trim() !== "")) rows.push(row);
        row = [];
      } else cell += c;
    }
    row.push(cell);
    if (row.some(x => x.trim() !== "")) rows.push(row);
    return rows;
  }

  async function handleFile(file) {
    $("importMsg").textContent = "Okunuyor...";
    importName = file.name;
    const buf = await file.arrayBuffer();
    let table = [];
    const ext = file.name.split(".").pop().toLowerCase();
    try {
      if (ext === "json") {
        const data = JSON.parse(decodeText(buf));
        const arr = Array.isArray(data) ? data : (data.products || []);
        const headers = Array.from(new Set(arr.flatMap(o => Object.keys(o))));
        table = [headers].concat(arr.map(o => headers.map(h => o[h])));
      } else if (ext === "xlsx" || ext === "xls") {
        const wb = XLSX.read(buf, { type: "array" });
        const ws = wb.Sheets[wb.SheetNames[0]];
        table = XLSX.utils.sheet_to_json(ws, { header: 1, raw: true, defval: "" });
      } else {
        table = parseCsv(decodeText(buf));
      }
    } catch (e) {
      $("importMsg").textContent = "Dosya okunamadı: " + e.message;
      return;
    }
    table = table.filter(r => r && r.some(c => String(c).trim() !== ""));
    if (table.length < 2) { $("importMsg").textContent = "Dosyada veri bulunamadı."; return; }
    importHeaders = table[0].map((h, i) => String(h || "Sütun " + (i + 1)).trim());
    importRows = table.slice(1);
    buildMapping();
    $("importMsg").textContent = importRows.length + " satır okundu. Sütunları kontrol et ve Kaydet'e bas.";
  }

  function guess(field) {
    const slugs = importHeaders.map(slug);
    for (const h of field.hints) { const i = slugs.indexOf(h); if (i >= 0) return i; }
    for (const h of field.hints) { const i = slugs.findIndex(s => s.includes(h)); if (i >= 0) return i; }
    return -1;
  }

  function buildMapping() {
    const box = $("mapFields");
    box.innerHTML = "";
    const used = new Set();
    FIELDS.forEach(f => {
      const label = document.createElement("label");
      label.textContent = f.label;
      const sel = document.createElement("select");
      sel.id = "map-" + f.key;
      sel.innerHTML = '<option value="-1">— yok —</option>' + importHeaders.map((h, i) => '<option value="' + i + '"></option>').join("");
      importHeaders.forEach((h, i) => { sel.options[i + 1].textContent = h; });
      let g = guess(f);
      if (used.has(g)) g = -1;
      if (g >= 0) used.add(g);
      sel.value = String(g);
      sel.onchange = renderPreview;
      label.appendChild(sel);
      box.appendChild(label);
    });
    $("mapping").hidden = false;
    renderPreview();
  }

  function toNumber(v) {
    if (typeof v === "number") return v;
    let s = String(v || "").replace(/[^\d,.\-]/g, "");
    if (s.includes(",") && s.includes(".")) s = s.lastIndexOf(",") > s.lastIndexOf(".") ? s.replace(/\./g, "").replace(",", ".") : s.replace(/,/g, "");
    else if (s.includes(",")) s = s.replace(",", ".");
    return parseFloat(s) || 0;
  }

  function mapped() {
    const idx = {};
    FIELDS.forEach(f => { idx[f.key] = parseInt($("map-" + f.key).value, 10); });
    const cell = (r, k) => idx[k] >= 0 ? r[idx[k]] : "";
    return importRows.map(r => ({
      barkod: Scale.normCode(cell(r, "barkod")),
      ad: String(cell(r, "ad") || "").trim(),
      fiyat: Math.round(toNumber(cell(r, "fiyat")) * 100) / 100,
      birim: String(cell(r, "birim") || "").trim().toUpperCase(),
      plu: Scale.normCode(cell(r, "plu")),
      kod: String(cell(r, "kod") || "").trim()
    })).filter(p => p.ad);
  }

  function renderPreview() {
    const list = mapped().slice(0, 5);
    $("preview").innerHTML = "";
    const ul = document.createElement("ul");
    ul.className = "list";
    list.forEach(p => ul.appendChild(productLi(p, noop)));
    $("preview").appendChild(ul);
  }

  async function saveImport() {
    const list = mapped();
    if (!list.length) { $("importMsg").textContent = "Eşleşen ürün yok. Ürün adı sütununu seç."; return; }
    if ($("mergeMode").checked) {
      const key = p => p.barkod || (p.plu ? "PLU" + p.plu : "AD" + lower(p.ad));
      const m = new Map(products.map(p => [key(p), p]));
      list.forEach(p => m.set(key(p), Object.assign({}, m.get(key(p)) || {}, p)));
      products = Array.from(m.values());
    } else products = list;
    products.sort((a, b) => a.ad.localeCompare(b.ad, "tr"));
    meta = { updated: Date.now(), source: importName };
    try {
      await saveProducts();
      $("importMsg").textContent = list.length + " ürün kaydedildi. Toplam " + products.length + " ürün.";
      $("mapping").hidden = true;
      $("fileInput").value = "";
    } catch (e) {
      $("importMsg").textContent = "Kaydedilemedi: " + e.message;
    }
  }

  const SFIELDS = { sPrefixes: "prefixes", sLength: "length", sPluStart: "pluStart", sPluLen: "pluLen", sValStart: "valStart", sValLen: "valLen", sValType: "valType", sPluMatch: "pluMatch", sUnknown: "unknownScale", sUnknownName: "unknownName" };

  function fillSettings() { Object.entries(SFIELDS).forEach(([id, k]) => { $(id).value = settings[k]; }); }

  function readSettings() {
    const s = {};
    Object.entries(SFIELDS).forEach(([id, k]) => { s[k] = $(id).value; });
    ["length", "pluStart", "pluLen", "valStart", "valLen"].forEach(k => { s[k] = parseInt(s[k], 10) || 0; });
    return s;
  }

  function testScale() {
    const code = $("sTest").value.trim();
    if (!code) { $("sTestOut").textContent = ""; return; }
    const s = readSettings();
    const parsed = Scale.parseScale(code, s);
    if (!parsed) { $("sTestOut").textContent = "Bu ayarlarla terazi barkodu olarak çözülemedi."; return; }
    const p = Scale.findByPlu(products, parsed, s);
    let t = "PLU: " + parsed.plu + " · " + (parsed.valType === "price" ? "Tutar: " + tl(parsed.amount) : "Ağırlık: " + kgFmt(parsed.kg) + " kg");
    if (!Scale.eanValid(code)) t += " · Kontrol hanesi hatalı";
    if (p) t += " → " + p.ad + " (" + tl(parsed.valType === "price" ? parsed.amount : parsed.kg * p.fiyat) + ")";
    else if (s.unknownScale === "ocr") t += " → listede yok: '" + (s.unknownName || "Ağırlıklı işlem") + "', kg fiyatı etiketten okunur, okunamazsa sorulur";
    else if (s.unknownScale === "ask") t += " → listede yok: '" + (s.unknownName || "Ağırlıklı işlem") + "', kg fiyatı sorulur";
    else t += " → ürün listede bulunamadı";
    $("sTestOut").textContent = t;
  }

  function bind() {
    document.querySelectorAll(".tabs button").forEach(b => b.onclick = () => switchTab(b.dataset.tab));
    menuUygula();
    menuAyarKur();
    faturaBagla();
    $("startScan").onclick = () => { scanMode = "hesap"; startScan(); };
    $("startSorgu").onclick = () => { scanMode = "sorgu"; startScan(); window.scrollTo(0, 0); };
    $("sorguKapat").onclick = sorguKapat;
    $("sorguDuzenle").onclick = sorguDuzenle;
    $("sorguEkle").onclick = sorguEkle;
    $("fScan").onclick = () => { scanMode = "fiyat"; fMsg(""); startScan(); };
    $("fForm").onsubmit = e => { e.preventDefault(); priceFind($("fSearch").value); };
    $("fSearch").oninput = renderPriceSuggest;
    $("fSave").onclick = savePrice;
    $("tKodBtn").onclick = toggleSameCodes;
    $("sScan").onclick = () => { scanMode = "stok"; sMsg(""); startScan(); window.scrollTo(0, 0); };
    $("sForm").onsubmit = e => { e.preventDefault(); stokAra($("sAra").value); };
    $("sTrzAra").oninput = stokTeraziListe;
    $("devirBox").addEventListener("toggle", () => { if ($("devirBox").open) devirDonemler(); });
    $("dvOnizle").onclick = devirOnizle;
    $("dvDevret").onclick = devirYap;
    ["dvKaynak", "dvHedef"].forEach(id => { $(id).onchange = () => { $("dvSonuc").hidden = true; devirVeri = null; dvMsg(""); }; });
    $("sdAdet").oninput = stokHesap;
    $("sdCarpan").oninput = stokHesap;
    $("sdEkle").onclick = stokEkle;
    $("girisForm").onsubmit = girisGonder;
    $("cikisBtn").onclick = cikisYap;
    $("ogreticiBtn").onclick = ogrBaslat;
    $("sifreAc").onclick = () => { $("sifreForm").hidden = !$("sifreForm").hidden; sfMsg(""); };
    $("sfVazgec").onclick = () => { $("sifreForm").reset(); $("sifreForm").hidden = true; sfMsg(""); };
    $("sifreForm").onsubmit = sifreDegistir;
    ysBagla();
    $("kulForm").onsubmit = kulEkle;
    $("kdForm").onsubmit = kulDuzenleKaydet;
    $("kdVazgec").onclick = () => $("kulDuzenle").close();
    $("kfRol").onchange = () => yetkiKilidi($("kfYetkiler"), $("kfRol").value);
    $("kdRol").onchange = () => yetkiKilidi($("kdYetkiler"), $("kdRol").value);
    yetkiKutulari($("kfYetkiler"), [], "kullanici");
    $("sdVazgec").onclick = () => $("stokDialog").close();
    ["sdAdet", "sdCarpan"].forEach(id => $(id).addEventListener("keydown", e => { if (e.key === "Enter") { e.preventDefault(); stokEkle(); } }));
    $("iForm").onsubmit = e => { e.preventDefault(); icerikAra($("iAra").value); };
    $("iAra").oninput = () => { if (!/^\d+$/.test($("iAra").value.trim())) icerikAra($("iAra").value); };
    $("iYeni").onclick = icerikYeniAc;
    $("iVazgec").onclick = () => { $("iCard").hidden = true; };
    $("iKaydet").onclick = icerikKaydet;
    ["iIcindekiler", "iKayit", "iAlerjenEk"].forEach(id => { $(id).oninput = icerikOnizle; });
    $("eOnizle").onclick = etiketOnizle;
    $("eYazdir").onclick = etiketYazdir;
    $("eBirim").onchange = () => { eCanvas = null; $("eResim").hidden = true; eMsg(""); };
    $("tKodGizle").onchange = () => { if (tKodOpen) showSameCodes(false); };
    $("fNew").oninput = recalcUnits;
    $("fCancel").onclick = () => { clearPriceSel(); fMsg(""); };
    $("aScan").onclick = () => { scanMode = "ekle"; aMsg(""); startScan(); window.scrollTo(0, 0); };
    $("aForm").onsubmit = saveProduct;
    $("aClear").onclick = () => { resetAddForm(); aMsg(""); };
    $("aTerazi").onchange = applyTerazi;
    $("aBarkod").oninput = checkBarcode;
    $("aKod").oninput = () => {
      kodTouched = true;
      if ($("aSabit").checked) $("aBarkod").value = sabitBarkod(trzKod($("aKod").value));
      updateClInfo();
    };
    $("aSabit").onchange = applySabit;
    kayitBagla("a");
    kayitBagla("f");
    $("fOkKaydet").onclick = saveOzel;
    $("fAdKaydet").onclick = adKaydet;
    $("bAgirlik").oninput = birimFiyatHesapla;
    $("bFiyat").oninput = () => { $("bFiyat").dataset.touched = "1"; };
    $("bEkle").onclick = birimEkle;
    $("aClIcerik").addEventListener("focus", icerikListesiDoldur);
    $("aClIcerik").addEventListener("input", icerikSecimGoster);
    $("aAd").addEventListener("input", () => { if (!clAdTouched) $("aClAd").value = clAdi($("aAd").value); });
    $("aClAd").oninput = () => { clAdTouched = true; };
    $("aClPlu").oninput = () => checkClPlu(false);
    $("aClOneri").onclick = () => { $("aClPlu").value = $("aClOneri").dataset.plu; checkClPlu(false); };
    $("guncelleBtn").onclick = appGuncelle;
    $("yenidenBtn").onclick = sunucuYenidenBaslat;
    $("stopScan").onclick = stopScan;
    $("torch").onclick = toggleTorch;
    $("zoom").onclick = toggleZoom;
    $("switchCam").onclick = switchCamera;
    $("video").addEventListener("click", tapFocus);
    $("manualForm").onsubmit = e => {
      e.preventDefault();
      const v = $("manualInput").value.trim();
      if (!v) return;
      if (/^\d+$/.test(v)) { addFromCode(v); $("manualInput").value = ""; $("suggest").innerHTML = ""; return; }
      const r = search(v, 2);
      if (r.length === 1) { addProduct(r[0]); $("manualInput").value = ""; $("suggest").innerHTML = ""; }
    };
    $("manualInput").oninput = renderSuggest;
    $("clearBasket").onclick = () => { if (!basket.length || confirm("Hesap temizlensin mi?")) { basket = []; saveBasket(); $("lastScan").hidden = true; } };
    $("searchInput").oninput = renderList;
    try { const v = localStorage.getItem("urSira"); if (v && $("urSira").querySelector('option[value="' + v + '"]')) $("urSira").value = v; } catch (e) { }
    $("urSira").onchange = () => { try { localStorage.setItem("urSira", $("urSira").value); } catch (e) { } renderList(); };
    $("tzAra").oninput = tzCiz;
    $("tzYenile").onclick = () => renderTerazi(false);
    $("fileInput").onchange = e => { if (e.target.files[0]) handleFile(e.target.files[0]); };
    $("saveImport").onclick = saveImport;
    Object.keys(SFIELDS).forEach(id => $(id).addEventListener("input", testScale));
    $("sTest").oninput = testScale;
    $("saveSettings").onclick = () => { settings = readSettings(); store.set("scaleSettings", settings); $("sTestOut").textContent = "Kaydedildi."; };
    $("exportJson").onclick = () => {
      const blob = new Blob([JSON.stringify(products, null, 1)], { type: "application/json" });
      const a = document.createElement("a");
      a.href = URL.createObjectURL(blob); a.download = "urunler.json"; a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 2000);
    };
    $("wipe").onclick = async () => { if (confirm("Tüm ürün listesi silinsin mi?")) { products = []; meta = { updated: null, source: "" }; await saveProducts(); } };
    document.addEventListener("visibilitychange", () => { if (document.hidden) stopScan(); });
  }

  bind();
  fillSettings();
  renderBasket();
  loadProducts().then(startLive);
  if ("serviceWorker" in navigator) navigator.serviceWorker.register("sw.js").catch(() => { });
})();
