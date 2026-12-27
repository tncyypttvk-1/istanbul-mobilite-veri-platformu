"""Ödev | Toplu ulaşım gece zinciri.

Aylık hat raporu bugüne kadar ayın verisi tek dosyada gelince elle kuruldu. Açık veri portalı artık önceki günün
yolculuklarını her gece yayımlıyor: her ulaşım türü (rayli, karayolu, deniz) için ayrı bir dosya ve gecenin
dosyalarını sayan bir liste. Ekip bu dosyaların her gece 03.30'da zincire alınmasını ve 6-12 Şubat haftasının
yeniden kurulmasını istiyor.

Adımlar ve kalıplar ödev belgesinde ve oturumlar/09/OKU-BENI.md dosyasının "Ödev" bölümünde. Dosyayı kaydettikten
sonra arayüzden 6-12 Şubat için geriye dönük çalıştırma başlatılır; kontrol komut terminalinde:
make odev-kontrol N=09
"""
import json
import os
from pathlib import Path

import pendulum
from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG, Asset, task

KOK = os.environ["LAB_KOK"]
PORTAL = Path(KOK, "oturumlar/09/toplu")  # portalın kayıtlı dosyaları ve gece listeleri
TOPLU = Asset("lake.silver.toplu_gece")   # silver görevinin güncellediği tablo

# Adım 1: GECE, çalıştırmanın mantıksal tarihi.
GECE = "{{ ds }}"

with DAG(
    dag_id="odev_toplu_gece",
    # Adım 1: zamanlama, ilk ve son gece, kaçırılan geceler, aynı anda çalışan gece sayısı ve ortak ayarlar.
    schedule="30 3 * * *",                                                  # her gece 03.30
    start_date=pendulum.datetime(2024, 2, 6, tz="Europe/Istanbul"),         # ilk gece
    end_date=pendulum.datetime(2024, 2, 12, 23, 59, tz="Europe/Istanbul"),  # son gece
    catchup=False,                                                          # kaçırılan geceler kendiliğinden çalışmaz
    max_active_runs=1,                                                      # geceler birer birer çalışır
    default_args={
        "cwd": KOK,
        "retries": 2,                                  # hata veren görev en çok iki kez yeniden denenir
        "retry_delay": pendulum.duration(seconds=15),  # denemeler arasında 15 saniye beklenir
    },
):

    @task
    def dosyalar(ds=None):
        """Gecenin listesindeki ulaşım türlerini döndürür: ["rayli", "karayolu", "deniz"]."""
        liste = json.loads((PORTAL / f"{ds}_liste.json").read_text(encoding="utf-8"))
        return [d["tur"] for d in liste["dosyalar"]]

    @task.bash
    def dosya_indir(tur):
        """Bir ulaşım türünün dosyasını indirir."""
        return f"bash gece/toplu_indir.sh {GECE} {tur}"

    # Adım 2: bronze, kalite ve silver görevleri. Komutları:
    #   bronze  bash gece/duckdb.sh gece/toplu_bronze.sql <gece>
    #   kalite  bash gece/duckdb.sh gece/toplu_kalite.sql <gece>
    #   silver  dbt-core run --project-dir gece/dbt --select toplu_gece
    bronze = BashOperator(task_id="bronze", bash_command=f"bash gece/duckdb.sh gece/toplu_bronze.sql {GECE}")
    kalite = BashOperator(task_id="kalite", bash_command=f"bash gece/duckdb.sh gece/toplu_kalite.sql {GECE}",
                          retries=0)  # veri hatası yeniden denemeyle düzelmez
    silver = BashOperator(task_id="silver", bash_command="dbt-core run --project-dir gece/dbt --select toplu_gece",
                          outlets=[TOPLU])  # görev başarıyla bitince TOPLU güncellenmiş sayılır

    # Adım 3: her ulaşım türü için bir indirme görevi ve görevlerin sırası.
    indirmeler = dosya_indir.expand(tur=dosyalar())
    indirmeler >> bronze >> kalite >> silver


# Not: soruların cevapları Cevap: satırının altına, her satır # ile başlayarak yazılır.
# 1. 10 Şubat gecesinde dosya_indir görevinin karayolu örneği kaç kez çalıştı? İlk deneme neden başarısız oldu ve
#    Airflow ne yaptı? Görevde yeniden deneme olmasaydı bronze, kalite ve silver hangi durumda kalırdı?
#    Cevap:
#    Karayolu örneği 2 kez çalıştı. İlk denemede portal 504 Gateway Timeout döndürdüğü için görev hata verdi.
#    Airflow görevi "Yeniden Denenecek" durumuna aldı, 15 saniye bekleyip yeniden çalıştırdı ve ikinci deneme
#    başarılı oldu. Yeniden deneme olmasaydı o örnek başarısız olur; bronze, kalite ve silver hiç çalışmadan
#    "Yukarı Akış Başarısız" durumunda kalırdı.
#
# 2. Zincir her gece 03.30'da çalışıyor. schedule "30 1 * * *" olsaydı 6 Şubat gecesinin çalıştırmasında {{ ds }}
#    hangi tarihi verirdi ve dosya_indir hangi dosyayı isterdi? Neden?
#    Cevap:
#    {{ ds }} 2024-02-05 verirdi, dosya_indir de 2024-02-05_<tür>.csv.gz dosyasını isterdi. Airflow tarihleri UTC
#    olarak saklar ve İstanbul UTC+3'tür: 6 Şubat 01.30, UTC'de 5 Şubat 22.30'dur. Portalda 5 Şubat gecesi
#    olmadığı için zincir hata verirdi; bu DAG'da daha önce dosyalar görevi o gecenin listesini bulamazdı.
#
# 3. Aylık hat raporu lake.silver.toplu_gece tablosundan kurulacak ve tablo her güncellendiğinde yeniden kurulmalı.
#    Raporu kuran DAG'ın schedule satırını yazın. Raporu neden bir saate bağlamadığınızı bir cümleyle açıklayın.
#    Cevap:
#    schedule=[Asset("lake.silver.toplu_gece")]
#    Saate bağlasaydım zincir geç bittiğinde ya da geçmiş bir gece yeniden çalıştığında rapor eski veriyle kalırdı;
#    varlığa bağlayınca tablo her güncellendiğinde rapor yeniden kurulur.
#
