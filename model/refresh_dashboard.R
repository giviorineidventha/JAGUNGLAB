# JAGUNGLAB: refresh seluruh hasil dashboard memakai model dan kalibrasi versi terbaru.
# Jalankan dari folder utama JAGUNGLAB: Rscript model/refresh_dashboard.R

if (!file.exists("model/kalibrasi_validasi.R")) stop("Jalankan dari folder utama JAGUNGLAB.")

cat("=== 1. Kalibrasi dan validasi satu RUE ===\n")
source("model/kalibrasi_validasi.R", local = .GlobalEnv, encoding = "UTF-8")

if (!exists("rue_kal") || !is.finite(rue_kal)) stop("RUE hasil kalibrasi tidak tersedia.")
cat("=== 2. Regenerasi simulasi harian 2015-2019 ===\n")
rue <- rue_kal
file_cuaca <- "data/Data_Meteorologi_Kab_Malang_2015_2019.csv"
if (!file.exists(file_cuaca)) stop("Data meteorologi tidak ditemukan: ", file_cuaca)

tahun_simulasi <- 2015:2019
daftar_harian <- vector("list", length(tahun_simulasi))
ringkasan <- vector("list", length(tahun_simulasi))

for (j in seq_along(tahun_simulasi)) {
  th <- tahun_simulasi[j]
  tgl_tanam <- as.Date(sprintf("%d-02-01", th))
  cat("Simulasi", th, "mulai", as.character(tgl_tanam), "...\n")
  h <- simulasi_jagung()
  h$Tahun_simulasi <- th
  daftar_harian[[j]] <- h
  write.csv(h, file.path("data", sprintf("hasil_harian_%d.csv", th)), row.names = FALSE, fileEncoding = "UTF-8")
  a <- tail(h, 1)
  ringkasan[[j]] <- data.frame(
    Tahun = th,
    Tanggal_tanam = tgl_tanam,
    Tanggal_panen = a$Tanggal,
    Lama_simulasi_HST = a$HST,
    Prod_model_biji_BK_ton_ha = a$ProdBiji_tonBK_ha,
    LAI_maks = max(h$LAI, na.rm = TRUE),
    Total_CH_mm = sum(h$CH, na.rm = TRUE),
    Total_ETa_mm = sum(h$ETa, na.rm = TRUE)
  )
}

daily_all <- do.call(rbind, daftar_harian)
summary_model <- do.call(rbind, ringkasan)
write.csv(daily_all, "data/hasil_harian_gabungan_2015_2019.csv", row.names = FALSE, fileEncoding = "UTF-8")

# Gunakan observasi BPS dan konversi kadar air yang sama dengan script kalibrasi.
bps_out <- data.frame(
  Tahun = bps$Tahun,
  Produktivitas_BPS_ton_ha = bps$BPS_Kw_ha / 10,
  Produktivitas_BPS_BK_ton_ha = bps$Obs_ton_BK_ha
)
comparison <- merge(summary_model, bps_out, by = "Tahun", all.x = TRUE, sort = TRUE)
comparison$Selisih_model_vs_BPS_ton_ha <- comparison$Prod_model_biji_BK_ton_ha - comparison$Produktivitas_BPS_BK_ton_ha
comparison$Catatan_keterbandingan <- paste0("BPS dikonversi ke bahan kering dengan asumsi kadar air ", 100*kadar_air_bps, "%")
write.csv(comparison, "data/perbandingan_model_BPS_2015_2019.csv", row.names = FALSE, fileEncoding = "UTF-8")

# Tandai bahwa data dashboard sudah diperbarui memakai model tanggal tanam 1 Februari.
writeLines(c(
  "Dashboard diperbarui memakai model kelompok terbaru.",
  "Tanggal tanam: 1 Februari setiap tahun (2015-2019).",
  paste0("RUE hasil kalibrasi: ", format(rue_kal, digits = 8)),
  "Kalibrasi: 2015-2017; validasi: 2018-2019."
), "data/.refresh_complete.txt", useBytes = TRUE)
cat("Selesai. Data dashboard terbaru tersimpan di folder data/.\n")
