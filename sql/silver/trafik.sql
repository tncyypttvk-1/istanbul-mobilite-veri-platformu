.pager off
-- Oturum 4 ödevi | Trafik silver tablosu: Ocak'ın backfill'i ve API'nin iki günü
-- Çalıştırma: DuckDB'de .read sql/silver/trafik.sql
-- Dosya kendi başına çalışır: kullandığı görünümü ve tabloyu kendisi tanımlar.
-- Dosya ikinci kez çalıştığında tablo değişmez: satır sayısı, araç toplamı ve snapshot sayısı aynı kalır.
-- Dosya lake.silver.trafik tablosunu silmez; tablo yoksa kurar.
-- Ödevin adımları ödev belgesinde ve oturumlar/04/OKU-BENI.md dosyasının "Ödev" bölümündedir.

-- Adım 1: API yanıtlarının tipli görünümü. veri/api/trafik_1_subat ve veri/api/trafik_2_subat klasörlerinin
-- bütün dosyalarını okur.
CREATE OR REPLACE VIEW trafik_api AS
SELECT r.DATE_TIME::TIMESTAMP AS DATE_TIME,
       r.GEOHASH,
       r.LATITUDE::DOUBLE AS LATITUDE,
       r.LONGITUDE::DOUBLE AS LONGITUDE,
       r.MINIMUM_SPEED::BIGINT AS MINIMUM_SPEED,
       r.MAXIMUM_SPEED::BIGINT AS MAXIMUM_SPEED,
       r.AVERAGE_SPEED::BIGINT AS AVERAGE_SPEED,
       r.NUMBER_OF_VEHICLES::BIGINT AS NUMBER_OF_VEHICLES,
       parse_filename(filename) AS _kaynak_dosya,
       strptime(left(parse_filename(filename), 16), '%Y-%m-%dT%H-%M') AS _cekim_zamani
FROM (SELECT unnest(result.records) AS r, filename
      FROM read_json('veri/api/trafik_*_subat/*.json', filename = true));

-- Adım 2: silver trafik tablosu. Yoksa kurulur.
CREATE TABLE IF NOT EXISTS lake.silver.trafik (
    DATE_TIME TIMESTAMP,
    GEOHASH VARCHAR,
    LATITUDE DOUBLE,
    LONGITUDE DOUBLE,
    MINIMUM_SPEED BIGINT,
    MAXIMUM_SPEED BIGINT,
    AVERAGE_SPEED BIGINT,
    NUMBER_OF_VEHICLES BIGINT,
    _kaynak_dosya VARCHAR,
    _cekim_zamani TIMESTAMP)
PARTITIONED BY (month(DATE_TIME));

-- Adım 3: Ocak'ın backfill'i. lake.bronze.trafik tablosunun Ocak satırları MERGE ile gelir.
--   Bronze'da çekim zamanı yok; yükleme zamanı onun yerine geçer. _yukleme_zamani EXCLUDE ile çıkarılır.
--   Kaynak ölçüm başına tek satıra indirilir: dosya bronze'a iki kez yüklenirse de sonuç değişmez.
MERGE INTO lake.silver.trafik AS h
USING (SELECT * EXCLUDE (_yukleme_zamani),
              _yukleme_zamani::TIMESTAMP AS _cekim_zamani
       FROM lake.bronze.trafik
       WHERE _kaynak_dosya = 'trafik_2024_01.csv.gz'
       QUALIFY row_number() OVER (PARTITION BY DATE_TIME, GEOHASH
                                  ORDER BY _yukleme_zamani DESC) = 1) AS k
ON h.DATE_TIME = k.DATE_TIME AND h.GEOHASH = k.GEOHASH
WHEN MATCHED AND k._cekim_zamani > h._cekim_zamani THEN UPDATE BY NAME
WHEN NOT MATCHED THEN INSERT BY NAME;

-- Adım 4: API kayıtları MERGE ile gelir.
--   Her ölçüm tek satıra indirilir; en son çekim kazanır. İki sayfada birden duran 40 kayıttan tek satır kalır.
MERGE INTO lake.silver.trafik AS h
USING (SELECT * FROM trafik_api
       QUALIFY row_number() OVER (PARTITION BY DATE_TIME, GEOHASH
                                  ORDER BY _cekim_zamani DESC) = 1) AS k
ON h.DATE_TIME = k.DATE_TIME AND h.GEOHASH = k.GEOHASH
WHEN MATCHED AND k._cekim_zamani > h._cekim_zamani THEN UPDATE BY NAME
WHEN NOT MATCHED THEN INSERT BY NAME;

-- Adım 5: kontrol. Güne göre satır ve araç sayısı.
SELECT CASE WHEN DATE_TIME < TIMESTAMP '2024-02-01' THEN 'Ocak'
            ELSE day(DATE_TIME)::VARCHAR || ' Şubat' END AS donem,
       count(*) AS satir,
       sum(NUMBER_OF_VEHICLES) AS arac
FROM lake.silver.trafik
GROUP BY ALL
ORDER BY min(DATE_TIME);

SELECT count(*) AS snapshot FROM iceberg_snapshots('lake.silver.trafik');

-- İleri görev 1: 2 Şubat'ın ilk çekiminde iki sayfada birden duran ölçümler (40 ölçüm, hepsi 2 Şubat 13:00)
SELECT DATE_TIME, GEOHASH, _cekim_zamani, count(*) AS tekrar
FROM trafik_api
GROUP BY DATE_TIME, GEOHASH, _cekim_zamani
HAVING count(*) > 1
ORDER BY DATE_TIME, GEOHASH;

-- İleri görev 2: bu kayıtlar hangi dosyalarda duruyor? Her biri ilk çekimin iki sayfasında birer kez geçer.
SELECT a._kaynak_dosya, count(*) AS kayit, min(a.DATE_TIME) AS ilk_saat, max(a.DATE_TIME) AS son_saat
FROM trafik_api AS a
JOIN (SELECT DATE_TIME, GEOHASH, _cekim_zamani
      FROM trafik_api
      GROUP BY DATE_TIME, GEOHASH, _cekim_zamani
      HAVING count(*) > 1) AS t
  USING (DATE_TIME, GEOHASH, _cekim_zamani)
GROUP BY a._kaynak_dosya
ORDER BY a._kaynak_dosya;
