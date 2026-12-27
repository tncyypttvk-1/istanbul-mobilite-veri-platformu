bulgu(async () => {
  const gunler = (await yukle("sehir")).gunler;
  const hat = (await yukle("hat_detay")).M3.g;
  const istasyonlar = Object.values((await yukle("istasyon_gunluk")).M3);
  const acilis = "2024-03-10";
  const haftaIci = (bas, son) => gunler.map((g, i) => i).filter(i => gunler[i].gun >= bas && gunler[i].gun <= son && !["Cumartesi", "Pazar"].includes(gunler[i].ad));
  const once = haftaIci("2024-02-12", "2024-03-08");
  const sonra = haftaIci("2024-03-11", "2024-03-29");
  const orta = (dizi, gunListesi) => ortanca(gunListesi.map(i => dizi[i]));
  const eski = dizi => toplam(istasyonlar.map(s => orta(s, dizi)));
  const sehir = gunler.map(g => g.yolculuk);
  const sehirFark = Math.round((orta(sehir, sonra) / orta(sehir, once) - 1) * 100);
  const hatFark = Math.round((orta(hat, sonra) / orta(hat, once) - 1) * 100);

  return {
    baslik: "M3 uzayınca yolcusu sıçradı",
    metin: [
      `M3'te bir hafta içi gününde ${okunur(orta(hat, once))} yolculuk yapılıyordu. ${tarih(acilis)} sonrasında bu sayı ${okunur(orta(hat, sonra))} oldu: artış yüzde ${hatFark}. Aynı günlerde şehrin toplamı yüzde ${Math.abs(sehirFark)} ${sehirFark < 0 ? "azaldı" : "arttı"}.`,
      `Hat ${tarih(acilis)} günü Bakırköy Sahil'e kadar uzadı. Eski istasyonlardaki geçiş neredeyse aynı kaldı: önce ${okunur(eski(once))}, sonra ${okunur(eski(sonra))}. Fark yeni açılan bölümden geliyor.`,
    ],
    cubuk: {
      etiketler: gunler.map(g => tarih(g.gun)),
      veri: hat,
      birim: "yolculuk",
      renk: gunler.map(g => (g.gun > acilis ? RENK.karayolu : "#c3cbe0")),
      aciklama: [["Uzatma açıldıktan sonra", RENK.karayolu], ["Öncesi", "#c3cbe0"]],
    },
    not: "Uzatmanın açılış tarihi: Vikipedi, Bakırköy Sahil istasyonu. Açılıştan sonraki hafta içi günleri Ramazan'a denk geliyor.",
  };
});
