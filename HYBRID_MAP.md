# My Malaysia Navigator — sumber peta hibrid

Nama aplikasi kekal **My Malaysia Navigator**. Label kecil **V9** hanya
dipaparkan dalam paparan peta alternatif/tetapan.

## Yang boleh diuji sekarang

- **Mapbox Standard**: navigasi penuh (arahan, Mapbox route, trafik Mapbox,
  caj tol setakat liputan pangkalan data). Tidak berubah.
- **MapLibre Native + OpenFreeMap**: peta berasingan yang benar-benar
  dirender pada Android, tema gelap/cerah, GPS, paparan laluan **OSRM/OSM**
  apabila pengguna menekan butang.
- **Photon / OpenStreetMap**: sumber carian lokasi tambahan sedia ada.
- **Valhalla**: permintaan perbandingan jarak/ETA secara manual.
  Pelayan percubaan awam mungkin mengalami had penggunaan.
- **TomTom**: semakan insiden setempat secara manual apabila ada
  `--dart-define=TOMTOM_API_KEY=...` dan kuota/lesen yang sah.
  Jika tiada key, tiada panggilan dan tiada data TomTom dipaparkan.
- **Overture**: sokongan pengimportan data titik POI GeoJSON rasmi untuk
  kawasan tertentu, tetapi dataset sebenar mesti dieksport sebelum ia
  boleh dipaparkan. Tidak mengaku dataset Overture sudah dipasang.

### Cara menguji

1. Pasang APK beta; buka **Tetapan** atau ikon dunia pada peta biasa.
2. Tekan **Buka peta MapLibre + OpenFreeMap**.
3. Tukar tema siang/malam dan lihat peta interaktif.
4. Jika GPS dan destinasi tersedia, tekan **Paparkan laluan OSM**; hanya
   data OSRM yang ditunjukkan di peta terbuka.
5. Cuba **Bandingkan ETA Valhalla**. TomTom hanya muncul dengan kunci sah.
6. Kembali ke Mapbox untuk memulakan **navigasi aktif**.

Tidak gabungkan data geometri Mapbox Directions ke peta MapLibre:
semak lesen pembekal dan gunakan route OSRM/Valhalla untuk peta bukan Mapbox.
Laluan OSRM/Valhalla belum diuji untuk turn-by-turn Malaysia, belum
mempunyai trafik langsung/lorong/tol yang disahkan. Jangan gunakan
paparan eksplorasi sebagai arahan memandu.

### Mengimport data Overture Malaysia

```bash
python -m pip install duckdb
python scripts/export_overture_places.py --bbox 101.35,2.75,102.10,3.65
```

Skrip membaca GeoParquet keluaran **2026-11-18.0** dari cloud Overture,
mengehadkan 2,000 POI (zon Selangor/KL contoh) dan menghasilkan
`navigator_app/assets/overture_places.geojson`. Semak lesen/atribusi
masing-masing sebelum mengedarkan data. Jangan jalankan import semasa
aplikasi bergerak atau membuat panggilan Overture secara langsung pada
setiap kemas kini GPS. Overture bukan API carian tempat langsung.

### Penghadan semasa

MapLibre/OpenFreeMap ialah enjin visual **alternatif** dan bukannya
penggantian serta-merta seluruh navigasi Mapbox. Integrasi peta hibrid
yang lengkap untuk turn-by-turn, trafik berbayar, peta offline besar,
kadar tol tepat seluruh Malaysia serta liputan 3D semua bangunan belum
disahkan. Ujian skrin Android sebenar amat diperlukan.
