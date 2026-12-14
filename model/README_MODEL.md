Script R asli disertakan sebagai referensi model dan kalibrasi-validasi.
`run_simulation.R` adalah runner yang dipanggil oleh halaman Interactive Simulation.
Runner memuat definisi fungsi dari `model_jagung.R` tanpa menjalankan loop otomatis lima tahun,
menerapkan parameter input dashboard, menjalankan `simulasi_jagung()`, lalu menulis CSV hasil.
Pastikan Rscript tersedia di PATH pada komputer pengguna.


## Parameter dua lapisan pada dashboard
Dashboard mengirim KL1, KL2, TLP1, TLP2, KAT01, dan KAT02 sebagai argumen terpisah ke `run_simulation.R`. Pastikan urutan dan makna parameter ini tetap konsisten dengan definisi dua zona tanah di script model.
