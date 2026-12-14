# JAGUNGLAB — Belajar Pertumbuhan Jagung

JAGUNGLAB adalah dashboard edukasi untuk membantu pengguna memahami hubungan antara cuaca, air tanah, fase pertumbuhan, biomassa, dan hasil tanaman jagung.

## Apa yang dapat dipelajari?
- **Ringkasan:** gambaran umum simulasi pertumbuhan dan produktivitas jagung.
- **Pantau Pertumbuhan:** perubahan fase tanaman, umur tanaman, luas daun, dan biomassa.
- **Air dan Tanah:** hubungan curah hujan, kadar air tanah, dan kebutuhan air tanaman.
- **Produktivitas:** gambaran pembentukan biomassa dan hasil biji.
- **Plant Lab:** eksperimen visual untuk mengenal kebutuhan tanaman.
- **Kinerja Model:** pengenalan kalibrasi dan validasi serta ringkasan evaluasi model.
- **Simulasi Interaktif dan Proyeksi Iklim:** sarana eksplorasi untuk seluruh pengguna.

## Menjalankan aplikasi

1. Ekstrak ZIP.
2. Buka folder `JAGUNGLAB`.
3. Instal pustaka Python:

   ```bash
   python -m pip install -r requirements.txt
   ```

4. Jalankan aplikasi:

   ```bash
   python -m streamlit run app.py
   ```

5. Buka alamat lokal yang ditampilkan pada terminal (umumnya `http://localhost:8501`).

## Publikasi melalui Streamlit Community Cloud

1. Unggah isi folder `JAGUNGLAB` ke repository GitHub.
2. Pada Streamlit Community Cloud, pilih **Create app**.
3. Pilih repository, branch, dan file utama `app.py`, lalu deploy.
4. Pastikan seluruh folder `data/`, `model/`, dan `.streamlit/` ikut diunggah.

Dashboard historis menggunakan data yang telah disertakan. Fitur yang menjalankan ulang perhitungan model R memerlukan lingkungan yang menyediakan R/Rscript; ketersediaannya perlu diuji terpisah pada layanan hosting yang dipilih.

## Cara membaca hasil

- Hasil yang ditampilkan merupakan hasil simulasi, bukan pengukuran langsung di setiap lahan.
- Kondisi tanah, varietas, pemupukan, pengairan, hama, dan praktik budidaya dapat menyebabkan hasil lapangan berbeda.
- Perbandingan dengan data statistik perlu memperhatikan kesesuaian satuan dan kadar air hasil panen.
- Proyeksi iklim merupakan skenario, bukan ramalan cuaca harian.
- Gunakan informasi sebagai bahan pembelajaran dan pertimbangan awal. Keputusan budidaya tetap perlu mempertimbangkan pengamatan lahan dan rekomendasi penyuluh pertanian setempat.

## Struktur folder

- `app.py`: aplikasi dashboard.
- `data/`: data iklim dan hasil simulasi.
- `model/`: kode model dan perhitungan.
- `requirements.txt`: pustaka Python yang diperlukan.

## Pengembang

JAGUNGLAB — media edukasi simulasi pertumbuhan jagung untuk Kabupaten Malang.
