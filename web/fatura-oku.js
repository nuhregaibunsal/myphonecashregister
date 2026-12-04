(function (root) {
  const OZEL_VKN = "9170162370";
  const IL = ["Adana", "Adıyaman", "Afyonkarahisar", "Ağrı", "Aksaray", "Amasya", "Ankara", "Antalya", "Ardahan", "Artvin", "Aydın", "Balıkesir", "Bartın", "Batman", "Bayburt", "Bilecik", "Bingöl", "Bitlis", "Bolu", "Burdur", "Bursa", "Çanakkale", "Çankırı", "Çorum", "Denizli", "Diyarbakır", "Düzce", "Edirne", "Elazığ", "Erzincan", "Erzurum", "Eskişehir", "Gaziantep", "Giresun", "Gümüşhane", "Hakkari", "Hatay", "Iğdır", "Isparta", "İstanbul", "İzmir", "Kahramanmaraş", "Karabük", "Karaman", "Kars", "Kastamonu", "Kayseri", "Kilis", "Kırıkkale", "Kırklareli", "Kırşehir", "Kocaeli", "Konya", "Kütahya", "Malatya", "Manisa", "Mardin", "Mersin", "Muğla", "Muş", "Nevşehir", "Niğde", "Ordu", "Osmaniye", "Rize", "Sakarya", "Samsun", "Şanlıurfa", "Siirt", "Sinop", "Sivas", "Şırnak", "Tekirdağ", "Tokat", "Trabzon", "Tunceli", "Uşak", "Van", "Yalova", "Yozgat", "Zonguldak"];
  const L = s => String(s == null ? "" : s).toLocaleLowerCase("tr");
  const IL_MAP = new Map(IL.map(x => [L(x), x]));
  const KURUM = /\b(ltd|şti|sti|a\.?ş|san|tic|vakf|dernek|başkanl|müdürlüğ|belediye|diyanet|okul|hastane|üniversite|cemaat|kooperatif|holding|market|gıda|inşaat|turizm|otel|restoran|kafe|lokanta|şirket|oda|birlik|vakıf|müftülü|camii|cami|dairesi)/i;
  const scriptlar = {};
  const SOZ_ADRES = /\b(tel|telefon|gsm|cep|fax|faks|vkn|tckn|vergi|e-?posta|mail|web|www)\b/i;

  function betikYukle(src) {
    if (!scriptlar[src]) {
      scriptlar[src] = new Promise((res, rej) => {
        const s = document.createElement("script");
        s.src = src;
        s.onload = res;
        s.onerror = () => { delete scriptlar[src]; rej(new Error("Kütüphane yüklenemedi (internet gerekli)")); };
        document.head.appendChild(s);
      });
    }
    return scriptlar[src];
  }

  function cocuklar(el, ad) { return Array.from(el.children).filter(c => c.localName === ad); }
  function yol(el, p) {
    let cur = [el];
    for (const ad of p) {
      cur = cur.flatMap(e => cocuklar(e, ad));
      if (!cur.length) return null;
    }
    return cur[0];
  }
  function yaz(el, p) { const e = el ? yol(el, p) : null; return e ? e.textContent.trim() : ""; }
  function sayi(s) { const n = parseFloat(String(s || "").replace(",", ".")); return isFinite(n) ? n : 0; }
  function tutarMetin(n) { return (Math.round(n * 100) / 100).toFixed(2).replace(".", ","); }
  function miktarMetin(n) { return String(Math.round(n * 1000) / 1000).replace(".", ","); }

  function birimKodu(kod) {
    const k = String(kod || "").toUpperCase();
    if (k === "KGM" || k === "GRM" || k === "PA" || k === "C62") return k;
    if (k === "KG") return "KGM";
    if (k === "GR" || k === "G") return "GRM";
    return k ? "C62" : "KGM";
  }

  function xmlOku(metin) {
    const doc = new DOMParser().parseFromString(metin, "application/xml");
    if (doc.getElementsByTagName("parsererror").length) throw new Error("XML okunamadı");
    const kok = doc.documentElement;
    const profil = L(yaz(kok, ["ProfileID"])).replace(/ı/g, "i");
    let tur = "";
    if (profil.includes("earsiv") || profil.includes("e-arsiv")) tur = "earsiv";
    else if (profil) tur = "efatura";
    const taraf = yol(kok, ["AccountingCustomerParty", "Party"]);
    if (!taraf) throw new Error("Alıcı bilgisi bulunamadı");
    const a = {};
    let vkn = "";
    cocuklar(taraf, "PartyIdentification").forEach(p => {
      const id = cocuklar(p, "ID")[0];
      if (!id) return;
      const sema = String(id.getAttribute("schemeID") || "").toUpperCase();
      const d = id.textContent.trim();
      if ((sema === "VKN" || sema === "TCKN") && /^\d{10,11}$/.test(d)) vkn = d;
    });
    a.unvan = yaz(taraf, ["PartyName", "Name"]);
    a.adi = yaz(taraf, ["Person", "FirstName"]);
    a.soyadi = yaz(taraf, ["Person", "FamilyName"]);
    if (a.adi && a.soyadi && L(a.unvan) === L(a.adi + " " + a.soyadi)) a.unvan = "";
    const adr = yol(taraf, ["PostalAddress"]);
    if (adr) {
      a.cadde_sokak = yaz(adr, ["StreetName"]);
      a.bina_adi = yaz(adr, ["BuildingName"]);
      a.bina_no = yaz(adr, ["BuildingNumber"]);
      a.kapi_no = yaz(adr, ["Room"]) || yaz(adr, ["BlockName"]);
      a.ilce = [yaz(adr, ["District"]), yaz(adr, ["CitySubdivisionName"])].filter(Boolean).join(" ");
      a.sehir = yaz(adr, ["CityName"]);
      a.posta_kodu = yaz(adr, ["PostalZone"]);
    }
    a.vergi_dairesi = yaz(taraf, ["PartyTaxScheme", "TaxScheme", "Name"]);
    a.tel = yaz(taraf, ["Contact", "Telephone"]);
    a.fax = yaz(taraf, ["Contact", "Telefax"]);
    a.eposta = yaz(taraf, ["Contact", "ElectronicMail"]);
    const satirlar = cocuklar(kok, "InvoiceLine").map(s => {
      const mik = cocuklar(s, "InvoicedQuantity")[0];
      const net = sayi(yaz(s, ["LineExtensionAmount"]));
      const vergi = sayi(yaz(s, ["TaxTotal", "TaxAmount"]));
      let kdv = yaz(s, ["TaxTotal", "TaxSubtotal", "Percent"]);
      return {
        ad: yaz(s, ["Item", "Name"]),
        birim: birimKodu(mik ? mik.getAttribute("unitCode") : ""),
        kdv: kdv === "" ? 1 : Math.round(sayi(kdv)),
        miktar: miktarMetin(sayi(mik ? mik.textContent : "1") || 1),
        tutar: tutarMetin(net + vergi)
      };
    });
    Object.keys(a).forEach(k => { if (!a[k]) delete a[k]; });
    return { kaynak: "xml", tur, vkn, alici: a, satirlar, belirsiz: false };
  }

  const PARA = /\d{1,3}(?:\.\d{3})+,\d{2}|\d+,\d{2}|\d+\.\d{2}(?!\d)/g;
  function paraSayi(s) {
    const t = String(s);
    if (t.includes(",")) return parseFloat(t.replace(/\./g, "").replace(",", "."));
    return parseFloat(t);
  }
  function paralar(satir) { return (String(satir).match(PARA) || []).map(paraSayi); }

  function adresCoz(parca) {
    const o = {};
    let t = " " + parca.replace(/\s+/g, " ") + " ";
    const posta = t.match(/(?:^|[^\d])(\d{5})(?!\d)/);
    if (posta) { o.posta_kodu = posta[1]; t = t.replace(posta[1], " "); }
    const kapi = t.match(/(?:\bd\s*[:.]\s*|\bdaire\s*[:.]?\s*|\bkap[ıiIİ]\s*(?:no)?\s*[:.]?\s*)(\d+\w?)/i);
    if (kapi) { o.kapi_no = kapi[1]; t = t.replace(kapi[0], " "); }
    const bina = t.match(/\b(?:bina\s*)?no\s*[:.]?\s*(\d+\w?(?:[\/-]\d+\w?)?)/i);
    if (bina) {
      let b = bina[1];
      if (b.includes("/") && !o.kapi_no) { const p = b.split("/"); b = p[0]; o.kapi_no = p[1]; }
      o.bina_no = b;
      t = t.replace(bina[0], " ");
    }
    const jetonlar = t.split(/\s+/).filter(Boolean);
    let sehirIdx = -1;
    for (let i = jetonlar.length - 1; i >= 0; i--) {
      const j = L(jetonlar[i].replace(/[^\p{L}]/gu, ""));
      if (IL_MAP.has(j)) {
        const sonraki = L((jetonlar[i + 1] || "").replace(/[^\p{L}]/gu, ""));
        if (/^(mah|mahallesi|cad|caddesi|cd|sok|sokak|sk|bulvar|bulvarı|blv)$/.test(sonraki)) continue;
        o.sehir = IL_MAP.get(j);
        sehirIdx = i;
        break;
      }
    }
    const sinir = j => /\d/.test(j) || /[:,]$/.test(j) || j === "/" || j === "-";
    const isaret = (j, re) => re.test(L(j.replace(/[^\p{L}.]/gu, "")));
    const kullan = new Array(jetonlar.length).fill(false);
    if (sehirIdx >= 0) kullan[sehirIdx] = true;
    function oncekiler(i, en) {
      const r = [];
      for (let k = i - 1; k >= 0 && r.length < en; k--) {
        if (kullan[k] || sinir(jetonlar[k]) || isaret(jetonlar[k], /^(mah\.?|mahallesi|cad\.?|caddesi|cd\.?|sok\.?|sokak|sk\.?|bulvarı|blv\.?)$/)) break;
        r.unshift(k);
      }
      return r;
    }
    let mahalle = "";
    const mi = jetonlar.findIndex(j => isaret(j, /^(mah\.?|mahallesi)$/));
    if (mi >= 0) {
      const on = oncekiler(mi, 3);
      mahalle = on.concat([mi]).map(k => jetonlar[k]).join(" ");
      on.concat([mi]).forEach(k => { kullan[k] = true; });
    }
    const cadde = [];
    jetonlar.forEach((j, i) => {
      if (isaret(j, /^(cad\.?|caddesi|cd\.?|sok\.?|sokak|sk\.?|bulvarı|blv\.?)$/) && !kullan[i]) {
        const on = oncekiler(i, 3);
        const idx = on.concat([i]);
        cadde.push(idx.map(k => jetonlar[k]).join(" "));
        idx.forEach(k => { kullan[k] = true; });
      }
    });
    if (cadde.length) o.cadde_sokak = cadde.join(" ");
    const binaAdi = t.match(/((?:[\p{L}]+\s+){1,3}(?:apt\.?|apartmanı|sitesi|plaza|iş merkezi|han[ıi]?)(?![\p{L}]))/iu);
    if (binaAdi) o.bina_adi = binaAdi[1].trim();
    let ilce = "";
    if (sehirIdx >= 0) {
      for (let k = sehirIdx - 1; k >= 0; k--) {
        const j = jetonlar[k];
        if (j === "/" || j === "-" || j === ",") continue;
        const temiz = j.replace(/[\/,\-]+$/, "");
        if (!kullan[k] && !sinir(temiz) && temiz && /^[\p{L}]+$/u.test(temiz)) ilce = temiz;
        break;
      }
    }
    const ilceKutu = [mahalle, ilce].filter(Boolean).join(" ");
    if (ilceKutu) o.ilce = ilceKutu;
    return o;
  }

  function metinOku(satirlar) {
    const hepsi = satirlar.map(s => String(s).replace(/\s+/g, " ").trim()).filter(Boolean);
    const dusuk = hepsi.map(L);
    let tur = "";
    const butun = dusuk.join("\n");
    if (/e-?\s?arşiv|earşiv|e-arsiv/.test(butun)) tur = "earsiv";
    else if (/e-?\s?fatura/.test(butun)) tur = "efatura";
    let baslik = dusuk.findIndex(s => {
      const n = ["mal hizmet", "miktar", "birim fiyat", "kdv", "tutar"].filter(w => s.includes(w)).length;
      return n >= 3;
    });
    const tabloOnce = baslik >= 0 ? hepsi.slice(0, baslik) : hepsi.slice();
    const satici = i => /ünsallar|unsallar/i.test(tabloOnce[i]) || tabloOnce[i].includes(OZEL_VKN);
    let sayin = dusuk.findIndex((s, i) => i < tabloOnce.length && /^sayın\b|\bsayın\b/.test(s));
    let blok = [];
    if (sayin >= 0) {
      const ilk = tabloOnce[sayin].replace(/^.*?say[ıiIİ]n\s*[:\-]?\s*/i, "").trim();
      if (ilk) blok.push(ilk);
      for (let i = sayin + 1; i < tabloOnce.length; i++) {
        if (/^(senaryo|fatura tipi|fatura no|fatura tarihi|ettn|sipariş|irsaliye)/i.test(L(tabloOnce[i]))) break;
        blok.push(tabloOnce[i]);
      }
    } else {
      blok = tabloOnce.filter((s, i) => !satici(i));
    }
    blok = blok.filter(s => !/ünsallar|unsallar/i.test(s) && !s.includes(OZEL_VKN));
    const alici = {};
    const blokMetin = blok.join("\n");
    let vkn = "";
    const vm = L(blokMetin).replace(/ı/g, "i").match(/(?:vkn|tckn|t\.?\s?c\.?\s*kimlik(?:\s*no)?|vergi\s*(?:kimlik\s*)?(?:no|numarası))[^\d\n]{0,15}(\d{10,11})(?!\d)/i);
    if (vm && vm[1] !== OZEL_VKN) vkn = vm[1];
    if (!vkn) {
      const g = blok.filter(s => !/tel|fax|faks|gsm|cep/i.test(s)).join("\n").match(/(?<!\d)(\d{11}|\d{10})(?!\d)/g) || [];
      vkn = g.find(x => x !== OZEL_VKN) || "";
    }
    let vd = null;
    for (const s of blok) {
      const f = L(s).replace(/ı/g, "i");
      const m = f.match(/^(.*?)\s*\b(?:vergi\s*dairesi|v\.\s?d\.?)\s*[:\-]?\s*(.*)$/);
      if (m) { vd = [s, s.slice(0, m[1].length), s.slice(f.length - m[2].length)]; break; }
    }
    if (vd) {
      const kes = s => s.replace(/\b(?:vkn|tckn|vergi\s*(?:kimlik\s*)?no|t\.?\s?c\.?\s*kimlik).*$/i, "").replace(/[:\-]\s*$/, "").trim();
      const sonra = kes(vd[2]);
      const once = kes(vd[1]);
      let v = sonra && !/^\d+$/.test(sonra) ? sonra : once;
      if (v && !/^\d+$/.test(v)) alici.vergi_dairesi = v;
    }
    const em = blokMetin.match(/[\w.+\-]+@[\w\-]+(?:\.[\w\-]+)+/g) || [];
    const eposta = em.find(x => !/vegayazilim|unsallar/i.test(x));
    if (eposta) alici.eposta = eposta;
    const tm = blokMetin.match(/(?:tel(?:efon)?|gsm|cep)\.?\s*(?:no)?\s*[:\-]?\s*(\+?\d[\d\s()\-\/]{8,}\d)/i);
    if (tm) alici.tel = tm[1].trim();
    const fm = blokMetin.match(/fa[xk]s?\.?\s*(?:no)?\s*[:\-]?\s*(\+?\d[\d\s()\-\/]{8,}\d)/i);
    if (fm) alici.fax = fm[1].trim();
    const temiz = blok.map(s => s.trim()).filter(Boolean);
    let ad = "";
    let adIdx = -1;
    for (let i = 0; i < temiz.length; i++) {
      if (SOZ_ADRES.test(temiz[i]) && L(temiz[i]).search(SOZ_ADRES) < 3) continue;
      ad = temiz[i];
      adIdx = i;
      break;
    }
    ad = ad.replace(/\s*[-–]?\s*(?:vkn|tckn).*$/i, "").trim();
    if (ad) {
      const kelimeler = ad.split(/\s+/);
      if (KURUM.test(L(ad)) || kelimeler.length < 2) alici.unvan = ad;
      else { alici.adi = kelimeler.slice(0, -1).join(" "); alici.soyadi = kelimeler[kelimeler.length - 1]; }
    }
    const adresParcalari = [];
    for (let i = adIdx + 1; i < temiz.length; i++) {
      const m = L(temiz[i]).search(SOZ_ADRES);
      if (m === 0) continue;
      const parca = m > 0 ? temiz[i].slice(0, m) : temiz[i];
      if (/@/.test(parca) || /\bv\.\s?d\b|vergi dairesi/i.test(parca)) continue;
      adresParcalari.push(parca);
    }
    const adres = adresCoz(adresParcalari.join(" "));
    Object.assign(alici, adres);

    const satirList = [];
    let belirsiz = false;
    if (baslik >= 0) {
      let basEnd = baslik;
      let basMetin = dusuk[baslik];
      const QTY = /(\d+(?:[.,]\d+)?)\s*(kg|kgm|adet|ad|paket|pkt|gr|grm|g|c62|pa|lt|litre)\b/i;
      for (let i = baslik + 1; i < hepsi.length && i < baslik + 3; i++) {
        if (QTY.test(hepsi[i]) || /^\d+\s/.test(hepsi[i])) break;
        if (/mal hizmet toplam|vergiler dahil/.test(dusuk[i])) break;
        basMetin += " " + dusuk[i];
        basEnd = i;
      }
      const konum = a => basMetin.lastIndexOf(a);
      const net = konum("mal hizmet tutar"), dahil = Math.max(konum("kdv dahil"), konum("vergiler dahil"), konum("toplam tutar"), konum("genel toplam"));
      let netMi = null;
      if (net >= 0 || dahil >= 0) netMi = net > dahil;
      let toplam = null;
      const bitis = /mal hizmet toplam|vergiler dahil|^toplam|^genel toplam|ödenecek tutar|yalnız|yalniz/;
      const adaylar = [];
      for (let i = basEnd + 1; i < hepsi.length; i++) {
        if (bitis.test(dusuk[i])) break;
        const m = hepsi[i].match(QTY);
        const p = paralar(hepsi[i]);
        if (!m && !p.length) continue;
        if (!p.length) continue;
        const nameEnd = m ? m.index : hepsi[i].search(/\d+[.,]\d+/);
        let ad = hepsi[i].slice(0, nameEnd >= 0 ? nameEnd : undefined).replace(/^\s*\d{1,3}\s+(?=\D)/, "").trim();
        if (!ad) continue;
        let kdv = null;
        const km = hepsi[i].match(/%\s*(\d{1,2})(?![\d])/) || hepsi[i].match(/(?<![\d.,])(\d{1,2})\s*%/);
        if (km) kdv = parseInt(km[1], 10);
        let birim = "KGM";
        let miktar = "1";
        if (m) {
          const b = L(m[2]);
          birim = /^(kg|kgm)$/.test(b) ? "KGM" : /^(gr|grm|g)$/.test(b) ? "GRM" : /^(paket|pkt|pa)$/.test(b) ? "PA" : "C62";
          const mn = m[1].replace(",", ".");
          miktar = miktarMetin(parseFloat(mn) || 1);
        }
        adaylar.push({ ad, birim, miktar, kdv, tutar: p[p.length - 1] });
      }
      for (let i = basEnd + 1; i < hepsi.length; i++) {
        if (/vergiler dahil/.test(dusuk[i])) { const p = paralar(hepsi[i]); if (p.length) toplam = p[p.length - 1]; }
      }
      const hesapla = net => adaylar.map(a => {
        const k = a.kdv == null ? 1 : a.kdv;
        return net ? Math.round(a.tutar * (100 + k)) / 100 : a.tutar;
      });
      let netSec = netMi;
      let sure = netMi !== null;
      if (toplam != null && adaylar.length) {
        const topla = x => x.reduce((s, v) => s + v, 0);
        const uyanNet = Math.abs(topla(hesapla(true)) - toplam) < 0.1 * adaylar.length + 0.05;
        const uyanDahil = Math.abs(topla(hesapla(false)) - toplam) < 0.1 * adaylar.length + 0.05;
        if (netSec === null) {
          if (uyanDahil) { netSec = false; sure = true; }
          else if (uyanNet) { netSec = true; sure = true; }
        } else if ((netSec && uyanNet) || (!netSec && uyanDahil)) sure = true;
        else if (netSec && uyanDahil) { netSec = false; sure = true; }
        else if (!netSec && uyanNet) { netSec = true; sure = true; }
        else sure = false;
      }
      if (netSec === null) netSec = false;
      const sonuc = hesapla(netSec);
      adaylar.forEach((a, i) => {
        if (a.kdv == null) sure = false;
        satirList.push({ ad: a.ad, birim: a.birim, kdv: a.kdv == null ? 1 : a.kdv, miktar: a.miktar, tutar: tutarMetin(sonuc[i]) });
      });
      belirsiz = satirList.length > 0 && !sure;
    }
    return { kaynak: "metin", tur, vkn, alici, satirlar: satirList, belirsiz, tabloVar: baslik >= 0 };
  }

  function satirlaraDok(items) {
    const s = items.filter(i => String(i.str).trim()).map(i => ({ x: i.transform[4], y: i.transform[5], t: i.str }));
    s.sort((a, b) => b.y - a.y || a.x - b.x);
    const gruplar = [];
    s.forEach(i => {
      const g = gruplar.find(x => Math.abs(x.y - i.y) <= 3);
      if (g) g.i.push(i); else gruplar.push({ y: i.y, i: [i] });
    });
    gruplar.sort((a, b) => b.y - a.y);
    return gruplar.map(g => g.i.sort((a, b) => a.x - b.x).map(i => i.t.trim()).join(" "));
  }

  async function pdfOku(dosya) {
    await betikYukle("https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.min.js");
    const lib = root.pdfjsLib;
    lib.GlobalWorkerOptions.workerSrc = "https://cdnjs.cloudflare.com/ajax/libs/pdf.js/3.11.174/pdf.worker.min.js";
    const veri = new Uint8Array(await dosya.arrayBuffer());
    const pdf = await lib.getDocument({ data: veri }).promise;
    let ekler = null;
    try { ekler = await pdf.getAttachments(); } catch (e) { }
    if (ekler) {
      for (const k of Object.keys(ekler)) {
        const e = ekler[k];
        if (/\.xml$/i.test(e.filename || k) && e.content) {
          try { return xmlOku(new TextDecoder("utf-8").decode(e.content)); } catch (x) { }
        }
      }
    }
    let satirlar = [];
    for (let p = 1; p <= Math.min(pdf.numPages, 3); p++) {
      const sayfa = await pdf.getPage(p);
      const tc = await sayfa.getTextContent();
      satirlar = satirlar.concat(satirlaraDok(tc.items));
    }
    if (satirlar.join("").replace(/\s/g, "").length < 20) {
      const sayfa = await pdf.getPage(1);
      const vp = sayfa.getViewport({ scale: 2 });
      const c = document.createElement("canvas");
      c.width = Math.round(vp.width);
      c.height = Math.round(vp.height);
      await sayfa.render({ canvasContext: c.getContext("2d"), viewport: vp }).promise;
      const r = metinOku(await ocrSatirlar(c));
      r.kaynak = "ocr";
      return r;
    }
    return metinOku(satirlar);
  }

  let isci = null;
  function ocrIsci() {
    if (!isci) {
      isci = (async () => {
        const secenek = { workerPath: "vendor/ocr/worker.min.js", corePath: "vendor/ocr/core", langPath: "vendor/ocr/lang", workerBlobURL: false };
        let w;
        try { w = await Tesseract.createWorker("tur", 1, secenek); }
        catch (e) { w = await Tesseract.createWorker("eng", 1, secenek); }
        await w.setParameters({ tessedit_pageseg_mode: "6", preserve_interword_spaces: "1" });
        return w;
      })().catch(e => { isci = null; throw e; });
    }
    return isci;
  }

  function hazirla(kaynak) {
    const enb = Math.max(kaynak.width, kaynak.height);
    const k = enb > 2600 ? 2600 / enb : enb < 1600 ? Math.min(2, 1600 / enb) : 1;
    const c = document.createElement("canvas");
    c.width = Math.round(kaynak.width * k);
    c.height = Math.round(kaynak.height * k);
    const g = c.getContext("2d");
    g.fillStyle = "#fff";
    g.fillRect(0, 0, c.width, c.height);
    g.drawImage(kaynak, 0, 0, c.width, c.height);
    return c;
  }

  async function ocrSatirlar(canvas) {
    if (!root.Tesseract) throw new Error("OCR kütüphanesi yüklenmedi");
    const w = await ocrIsci();
    const { data } = await w.recognize(hazirla(canvas));
    return String(data.text || "").split("\n");
  }

  async function resimCanvas(dosya) {
    let bmp;
    try { bmp = await createImageBitmap(dosya, { imageOrientation: "from-image" }); }
    catch (e) {
      bmp = await new Promise((res, rej) => {
        const u = URL.createObjectURL(dosya);
        const im = new Image();
        im.onload = () => res(im);
        im.onerror = () => rej(new Error("Resim açılamadı"));
        im.src = u;
      });
    }
    const c = document.createElement("canvas");
    c.width = bmp.width;
    c.height = bmp.height;
    c.getContext("2d").drawImage(bmp, 0, 0);
    return c;
  }

  async function resimOku(dosya) {
    const r = metinOku(await ocrSatirlar(await resimCanvas(dosya)));
    r.kaynak = "ocr";
    return r;
  }

  async function dosyaOku(dosya) {
    const ad = L(dosya.name || "");
    const tip = L(dosya.type || "");
    if (/\.xml$/.test(ad) || tip.includes("xml")) return xmlOku(await dosya.text());
    if (/\.pdf$/.test(ad) || tip === "application/pdf") return pdfOku(dosya);
    return resimOku(dosya);
  }

  root.FaturaOku = { dosyaOku, xmlOku, metinOku, adresCoz, satirlaraDok };
})(typeof self !== "undefined" ? self : this);
