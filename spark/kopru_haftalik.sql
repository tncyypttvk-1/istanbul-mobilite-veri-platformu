-- Oturum 6 | Ödev: bir hafta önceyle karşılaştırma
-- Bu dosyayı siz dolduruyorsunuz. Çalıştırma, terminalde depo kökünden:
--   bash oturumlar/06/spark.sh -f spark/kopru_haftalik.sql
-- Dosya kendi başına çalışır: ikinci kez çalıştığında aynı tabloyu verir.

-- Adım 1. lake.gold.kopru_haftalik tablosu
-- Kaynak: lake.gold.kopru_saatlik. Her köprü, gün ve saat için bir satır. Kolonlar:
--   kopru, tarih, saat, ort_arac  kaynak tablodaki gibi
--   gecen_hafta                   aynı köprüde, 7 gün önce, aynı saatteki ort_arac
--   fark                          ort_arac - gecen_hafta, bir ondalıkla
-- 7 gün önceki satırı olmayan satırlar tabloya girmez.
CREATE OR REPLACE TABLE lake.gold.kopru_haftalik
USING iceberg
AS
SELECT b.kopru, b.tarih, b.saat, b.ort_arac,
       g.ort_arac AS gecen_hafta,
       round(b.ort_arac - g.ort_arac, 1) AS fark
FROM lake.gold.kopru_saatlik b
JOIN lake.gold.kopru_saatlik g
  ON  g.kopru = b.kopru
  AND g.saat  = b.saat
  AND g.tarih = date_sub(b.tarih, 7);

SELECT count(*) AS satir, min(tarih) AS ilk, max(tarih) AS son FROM lake.gold.kopru_haftalik;

-- Adım 2. Bakım ekibinin sorusu: gece 03.00'te trafiği haftadan haftaya en çok oynayan köprü
-- Her köprü için saat 3 satırlarında fark'ın mutlak değerinin ortalaması (abs), büyükten küçüğe.
SELECT kopru, round(avg(abs(fark)), 1) AS ort_oynama
FROM lake.gold.kopru_haftalik
WHERE saat = 3
GROUP BY kopru
ORDER BY ort_oynama DESC;

-- Performans notu. Her sorunun altındaki Cevap satırını doldurun; satırlar -- ile başlar.
-- 1. Spark Adım 1'deki join için hangi stratejiyi seçti? Planın hangi satırında gördünüz, neden bu stratejiyi seçti?
-- Cevap: BroadcastHashJoin. EXPLAIN çıktısında "BroadcastHashJoin [kopru, saat, tarih]" satırında ve
-- hemen altındaki "BroadcastExchange" satırında gördüm. Join'in iki tarafı da aynı küçük tablo:
-- lake.gold.kopru_saatlik 40.083 satır; .files tablosuna göre 1 dosya, yaklaşık 203 KB.
-- Bu, broadcast eşiği olan 10 MB'ın çok altında. Spark bu yüzden g tarafının bir kopyasını
-- her göreve gönderdi; iki tarafı shuffle edip sıralaması (SortMergeJoin) gerekmedi.
-- 2. lake.gold.kopru_haftalik kaç dosyadan oluşuyor? Bu tabloya partition ekler miydiniz? Neden?
-- Cevap: Tablo 1 dosyadan oluşuyor, dosya yaklaşık 255 KB. Partition eklemezdim.
-- Uygulama 4'te gold tablosunu tarihe göre partition'layınca her gün ayrı bir klasör oldu ve
-- tablo 1 dosya yerine yaklaşık 340 dosyaya, dosya başına 3 KB'a bölündü; Galata sorgusu yavaşladı, çünkü
-- Spark veriyi okumaktan çok dosya açmaya zaman harcadı (küçük dosya sorunu). Bu tablo da
-- yalnızca 37.226 satır, tamamı birkaç yüz KB. Partition ancak her klasörde yüzlerce MB veri
-- olduğunda kazandırır; burada sadece küçük dosya sayısını artırır.
-- 3. Adım 2'nin sonucuna göre bakım ekibi geçen haftanın gece trafiğine hangi köprüde en az güvenebilir?
-- Cevap: Yavuz Sultan Selim Köprüsü. Gece 03.00'te bir haftadan ötekine ortalama 13,1 araç
-- oynuyor; bu, ikinci sıradaki Haliç Köprüsü'nün (7,2) neredeyse iki katı. Bakım ekibi bu
-- köprüde geçen haftanın gece trafiğine en az güvenebilir. En güvenilir köprü Galata Köprüsü (4,5).
