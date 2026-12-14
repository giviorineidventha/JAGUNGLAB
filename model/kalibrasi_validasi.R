# ==========================================================================
# KALIBRASI DAN VALIDASI MODEL JAGUNG (Handoko 1994) - VERSI SATU RUE
# Satu nilai RUE dikalibrasi dari tahun_kalibrasi, lalu dipakai untuk SEMUA tahun
# dan semua bagian (statistik, validasi silang, sensitivitas tanggal tanam, grafik).
# LOOCV tidak dipakai karena menghasilkan RUE yang berbeda untuk tiap tahun uji.
# Cara pakai: taruh file ini, script model, data iklim, dan data_pendukung_acuan.csv
# dalam satu folder, jadikan folder itu working directory, lalu source().
# ==========================================================================

# ------------------------- 0. PENGATURAN -----------------------------------
file_model    <- "model/model_jagung.R"         # script model kelompok
file_iklim    <- "data/Data_Meteorologi_Kab_Malang_2015_2019.csv"                      # data iklim harian ERA5 (menimpa file_cuaca di script model)
file_acuan    <- "data/data_pendukung_acuan.csv"
folder_out    <- "data/hasil_satu_RUE"
tanggal_tanam <- "02-01"                 # 1 Februari tiap tahun (sama dengan script model terbaru;
                                         # Herlina & Prasetyorini 2020, hlm. 125, Karangploso: awal tanam Feb dasarian I)

tahun_kalibrasi <- 2015:2017             # untuk validasi split-sample
tahun_validasi  <- 2018:2019

kadar_air_bps       <- 0.15              # [ASUMSI] BPS pipilan kering ~15% air; 0 = tanpa konversi
skenario_kadar_air  <- c(0, 0.15)        # uji sensitivitas kadar air
batas_rue           <- c(0.5, 4.0)       # selang pencarian RUE (g/MJ)
bobot_lai           <- 0                 # 0 = kalibrasi hanya hasil, LAI dipakai validasi silang;
                                         # >0 = LAI maks ikut dalam fungsi tujuan (multi-kriteria)
jalankan_sens_tanam <- TRUE              # diagnostik tanggal tanam tiap bulan (tanggal 15)

# ------------------------- 1. MUAT MODEL DAN DATA --------------------------
cari_file <- function(nama, pola) {
  if (file.exists(nama)) return(nama)
  kand <- list.files(pattern = pola, ignore.case = TRUE)
  kand <- kand[!grepl("Kalibrasi", kand, ignore.case = TRUE)]
  if (length(kand)) kand[1] else nama
}
file_model <- cari_file(file_model, "PBL.*MSP.*\\.R$")
if (!file.exists(file_model)) stop("File script model tidak ditemukan: ", file_model)
if (!file.exists(file_iklim)) stop("File iklim tidak ditemukan: ", file_iklim)
if (!file.exists(file_acuan)) stop("File acuan tidak ditemukan: ", file_acuan)

# Muat bagian model saja (sampai sebelum bagian "8. SIMULASI LIMA TAHUN")
baris  <- readLines(file_model, warn = FALSE, encoding = "UTF-8")
i_stop <- grep("^# 8\\. SIMULASI LIMA TAHUN", baris)[1]
if (is.na(i_stop)) stop("Penanda '# 8. SIMULASI LIMA TAHUN' tidak ditemukan di file model.")
eval(parse(text = baris[seq_len(i_stop - 1)], encoding = "UTF-8"), envir = globalenv())
file_cuaca <- file_iklim                 # pakai file iklim yang baru
rue_awal   <- rue                        # RUE bawaan model
if (format(tgl_tanam, "%m-%d") != tanggal_tanam)   # tgl_tanam = nilai di script model terbaru (2019-02-01)
  warning("tanggal_tanam kalibrasi (", tanggal_tanam, ") berbeda dari tgl_tanam model (",
          format(tgl_tanam, "%m-%d"), ").")

dir.create(folder_out, showWarnings = FALSE, recursive = TRUE)

# Data acuan
acuan <- read.csv(file_acuan, stringsAsFactors = FALSE, fileEncoding = "UTF-8")
acuan$Nilai <- suppressWarnings(as.numeric(acuan$Nilai))
acuan$Tahun <- suppressWarnings(as.numeric(acuan$Tahun))
ambil1 <- function(v) { x <- acuan$Nilai[acuan$Variabel == v & is.finite(acuan$Nilai)]
                        if (length(x)) x[1] else NA_real_ }

b <- acuan[acuan$Variabel == "Produktivitas_BPS_KabMalang" & is.finite(acuan$Nilai), ]
if (nrow(b) < 3) stop("Data 'Produktivitas_BPS_KabMalang' di file acuan kurang dari 3 tahun.")
bps <- data.frame(Tahun = b$Tahun, BPS_Kw_ha = b$Nilai)
bps <- bps[order(bps$Tahun), ]
bps <- bps[bps$Tahun %in% c(tahun_kalibrasi, tahun_validasi), ]   # hanya 2015-2019 (tahun kalibrasi + validasi)
yrs <- bps$Tahun
if (!all(c(tahun_kalibrasi, tahun_validasi) %in% yrs)) stop("tahun_kalibrasi/tahun_validasi tidak ada di data BPS.")

obs_dari_ka <- function(ka) bps$BPS_Kw_ha / 10 * (1 - ka)     # ton BK/ha
obs_bk <- obs_dari_ka(kadar_air_bps)
bps$Obs_ton_BK_ha <- obs_bk

lai_acuan  <- ambil1("LAI_maks")
prop_acuan <- c(daun   = ambil1("Proporsi_daun_atas_tanah"),
                batang = ambil1("Proporsi_batang_atas_tanah"),
                biji   = ambil1("Proporsi_biji_atas_tanah"))

# ------------------------- 2. FUNGSI BANTU --------------------------------
KOL <- c("biji", "lai", "fd", "fb", "fj", "wdf_min", "hari_stres", "hst", "rad", "ch", "eta")
NA_RINGKAS <- setNames(rep(NA_real_, length(KOL)), KOL)

# Jalankan model untuk satu tanggal tanam dengan RUE tertentu (NULL bila gagal)
jalankan_h <- function(tgl, rue_val, bising = TRUE) {
  assign("rue", rue_val, envir = globalenv())
  assign("tgl_tanam", as.Date(tgl), envir = globalenv())
  h <- tryCatch({
    x <- NULL
    invisible(capture.output(x <- suppressWarnings(simulasi_jagung())))
    x
  }, error = function(e) {
    if (bising) message("  Simulasi ", tgl, " gagal: ", conditionMessage(e))
    NULL
  })
  assign("rue", rue_awal, envir = globalenv())
  h
}

# Ringkasan satu musim
ringkas <- function(h) {
  if (is.null(h)) return(NA_RINGKAS)
  a <- tail(h, 1); atas <- a$Daun + a$Batang + a$Biji
  c(biji = a$ProdBiji_tonBK_ha, lai = max(h$LAI),
    fd = a$Daun / atas, fb = a$Batang / atas, fj = a$Biji / atas,
    wdf_min = min(h$WDF[-1]), hari_stres = sum(h$WDF[-1] < 0.99), hst = a$HST,
    rad = sum(h$Radiasi), ch = sum(h$CH), eta = sum(h$ETa))
}

# Simulasi beberapa tahun -> matriks (baris = tahun, kolom = KOL)
sim_tahun <- function(tahun, rue_val, bising = TRUE) {
  m <- do.call(rbind, lapply(tahun, function(th)
    ringkas(jalankan_h(paste0(th, "-", tanggal_tanam), rue_val, bising))))
  rownames(m) <- tahun
  m
}

# Statistik kesesuaian
statistik <- function(obs, sim) {
  ok <- is.finite(obs) & is.finite(sim); obs <- obs[ok]; sim <- sim[ok]; n <- length(obs)
  nama <- c("n", "Bias", "MAE", "RMSE", "RMSEc", "RRMSE_persen", "MAPE_persen",
            "r", "R2", "Spearman", "NSE", "d_Willmott")
  if (n == 0) return(setNames(as.data.frame(matrix(NA_real_, 1, length(nama))), nama))
  e <- sim - obs; mse <- mean(e^2); bias <- mean(e)
  var_ok <- n >= 3 && sd(obs) > 0 && sd(sim) > 0
  r   <- if (var_ok) cor(obs, sim) else NA_real_
  rho <- if (var_ok) suppressWarnings(cor(obs, sim, method = "spearman")) else NA_real_
  ss  <- sum((obs - mean(obs))^2)
  den <- sum((abs(sim - mean(obs)) + abs(obs - mean(obs)))^2)
  data.frame(n = n, Bias = bias, MAE = mean(abs(e)), RMSE = sqrt(mse),
             RMSEc = sqrt(max(0, mse - bias^2)),                  # galat pola (tanpa bias)
             RRMSE_persen = 100 * sqrt(mse) / mean(obs),
             MAPE_persen = 100 * mean(abs(e) / obs),
             r = r, R2 = if (is.na(r)) NA_real_ else r^2, Spearman = rho,
             NSE = if (n >= 2 && ss > 0) 1 - sum(e^2) / ss else NA_real_,
             d_Willmott = if (n >= 2 && den > 0) 1 - sum(e^2) / den else NA_real_)
}

# Kalibrasi RUE. obs_all sejajar dengan bps$Tahun. Galat RELATIF supaya skala tidak dominan.
kalibrasi_rue <- function(tahun_kal, obs_all, w_lai = bobot_lai) {
  obs <- obs_all[match(tahun_kal, bps$Tahun)]
  J <- function(r) {
    m <- sim_tahun(tahun_kal, r, bising = FALSE)
    if (anyNA(m[, "biji"])) return(1e6)
    j <- mean(((m[, "biji"] - obs) / obs)^2)
    if (w_lai > 0 && is.finite(lai_acuan))
      j <- j + w_lai * ((mean(m[, "lai"]) - lai_acuan) / lai_acuan)^2
    j
  }
  o <- optimize(J, interval = batas_rue, tol = 5e-4)
  if (min(abs(o$minimum - batas_rue)) < 1e-2)
    warning("RUE hasil kalibrasi menempel pada batas selang (", round(o$minimum, 3), ").")
  o$minimum
}

# ------------------------- 3. A. BASELINE DAN DIAGNOSIS --------------------
cat("\n=== A. BASELINE (RUE =", rue_awal, ") DAN DIAGNOSIS ===\n")
m0 <- sim_tahun(yrs, rue_awal)
diagnosis <- data.frame(Tahun = yrs, as.data.frame(m0)[, c("hst", "rad", "ch", "eta", "wdf_min",
                        "hari_stres", "lai", "biji")], row.names = NULL)
names(diagnosis) <- c("Tahun", "HST_panen", "Radiasi_MJ_m2", "CH_mm", "ETa_mm", "WDF_min",
                      "Hari_stres_air", "LAI_maks", "Biji_ton_BK_ha")
print(round(diagnosis, 3), row.names = FALSE)
ada_stres <- any(m0[, "hari_stres"] > 0, na.rm = TRUE)
if (!ada_stres) {
  cat("\n>> Tidak ada cekaman air pada semua tahun (WDF = 1). Hasil model hanya dikendalikan radiasi",
      "\n   dan RUE; parameter air (KL, TLP, Kc, Solum) TIDAK dapat dikalibrasi dengan data BPS ini.\n")
}

# ------------------------- 4. B. KALIBRASI ---------------------------------
cat("\n=== B. KALIBRASI RUE (kadar air BPS =", kadar_air_bps, "; bobot_lai =", bobot_lai, ") ===\n")
rue_kal <- kalibrasi_rue(tahun_kalibrasi, obs_bk)        # SATU nilai untuk semua tahun
cat("RUE awal      :", rue_awal, "\n")
cat("RUE kalibrasi (", paste(range(tahun_kalibrasi), collapse = "-"), "):", round(rue_kal, 4), "\n")
m_kal <- sim_tahun(yrs, rue_kal)

# Sensitivitas terhadap kadar air BPS
idx_kal <- yrs %in% tahun_kalibrasi; idx_val <- yrs %in% tahun_validasi
sens_ka <- do.call(rbind, lapply(skenario_kadar_air, function(ka) {
  ob <- obs_dari_ka(ka); r <- kalibrasi_rue(tahun_kalibrasi, ob)
  m <- sim_tahun(yrs, r, bising = FALSE)
  data.frame(Kadar_air_BPS = ka, RUE_kalibrasi = r, LAI_maks_rerata = mean(m[, "lai"]),
             statistik(ob[idx_val], m[idx_val, "biji"])[, c("Bias", "MAE", "RMSE", "RRMSE_persen", "MAPE_persen")])
}))
cat("\nSensitivitas RUE terhadap asumsi kadar air BPS:\n"); print(round(sens_ka, 3), row.names = FALSE)

# ------------------------- 5. C. VALIDASI ----------------------------------
# C1. Pembanding naif: rerata observasi tahun kalibrasi dipakai menebak tahun validasi
cat("\n=== C. VALIDASI ===\n")
naif <- rep(mean(obs_bk[idx_kal]), sum(idx_val))
skill <- 1 - mean((m_kal[idx_val, "biji"] - obs_bk[idx_val])^2) / mean((naif - obs_bk[idx_val])^2)
cat(sprintf("Skill score validasi terhadap pembanding naif = %.2f  (>0: model lebih baik dari rerata; <=0: tidak)\n", skill))

# C2. Tabel statistik
tabel_stat <- rbind(
  cbind(Skenario = "Sebelum kalibrasi - tahun kalibrasi", statistik(obs_bk[idx_kal], m0[idx_kal, "biji"])),
  cbind(Skenario = "Sebelum kalibrasi - tahun validasi",  statistik(obs_bk[idx_val], m0[idx_val, "biji"])),
  cbind(Skenario = "Kalibrasi",                           statistik(obs_bk[idx_kal], m_kal[idx_kal, "biji"])),
  cbind(Skenario = "Validasi",                            statistik(obs_bk[idx_val], m_kal[idx_val, "biji"])),
  cbind(Skenario = "Gabungan semua tahun",                statistik(obs_bk, m_kal[, "biji"])),
  cbind(Skenario = "Pembanding naif - tahun validasi",    statistik(obs_bk[idx_val], naif))
)
rownames(tabel_stat) <- NULL
cat("\nStatistik (ton BK/ha):\n"); print(tabel_stat, digits = 3, row.names = FALSE)

# C3. Pemeriksaan LAI dan proporsi organ (BUKAN validasi independen: pengali partisi
# di script model sudah dicocokkan ke angka ini)
morf <- data.frame(
  Variabel = c("LAI maks (rerata tahun)", "Proporsi daun", "Proporsi batang", "Proporsi biji"),
  Acuan = c(lai_acuan, unname(prop_acuan)),
  Model_RUE_awal  = unname(c(mean(m0[, "lai"]),    colMeans(m0[, c("fd", "fb", "fj")]))),
  Model_kalibrasi = unname(c(mean(m_kal[, "lai"]), colMeans(m_kal[, c("fd", "fb", "fj")]))))
morf$Selisih_persen <- 100 * (morf$Model_kalibrasi - morf$Acuan) / morf$Acuan
rownames(morf) <- NULL
cat("\nPemeriksaan LAI dan proporsi organ (atas tanah, saat panen):\n"); print(round(morf[, -1], 3))
cat("(baris:", paste(morf$Variabel, collapse = "; "), ")\n")

# C4. Uji kewajaran level hasil terhadap acuan lain
ref <- acuan[grepl("^Produktivitas_", acuan$Variabel) & acuan$Variabel != "Produktivitas_BPS_KabMalang" &
             acuan$Peran == "kewajaran" & is.finite(acuan$Nilai), ]
ref$ton_ha <- ifelse(ref$Satuan == "Kw/ha", ref$Nilai / 10, ref$Nilai)
model_basis_bps <- m_kal[, "biji"] / (1 - kadar_air_bps)      # model dalam basis BPS
kewajaran <- data.frame(
  Rerata_model_basis_BPS_ton_ha = mean(model_basis_bps),
  Rerata_BPS_KabMalang_ton_ha   = mean(bps$BPS_Kw_ha) / 10,
  Min_acuan_lain_ton_ha = if (nrow(ref)) min(ref$ton_ha) else NA_real_,
  Maks_acuan_lain_ton_ha = if (nrow(ref)) max(ref$ton_ha) else NA_real_,
  n_acuan_lain = nrow(ref))
kewajaran$Dalam_rentang <- with(kewajaran, is.finite(Min_acuan_lain_ton_ha) &
  Rerata_model_basis_BPS_ton_ha >= Min_acuan_lain_ton_ha - 0.5 &
  Rerata_model_basis_BPS_ton_ha <= Maks_acuan_lain_ton_ha + 0.5)
cat("\nUji kewajaran level (toleransi +-0,5 ton/ha dari rentang acuan lain):\n"); print(round(kewajaran[, 1:5], 3), row.names = FALSE)
cat("Dalam rentang:", kewajaran$Dalam_rentang, "\n")

# Tabel hasil per tahun. RMSE satu tahun = selisih mutlak model - observasi.
hasil_tahun <- data.frame(
  Tahun = yrs,
  Peran = ifelse(idx_kal, "Kalibrasi", ifelse(idx_val, "Validasi", "-")),
  RUE = rue_kal, Obs_ton_BK_ha = obs_bk, Model_awal = m0[, "biji"],
  Model_kalibrasi = m_kal[, "biji"], RMSE = abs(m_kal[, "biji"] - obs_bk),
  Galat_persen = 100 * abs(m_kal[, "biji"] - obs_bk) / obs_bk, row.names = NULL)
bulat <- function(x) { a <- sapply(x, is.double); x[a] <- round(x[a], 3); x }
cat("\nHasil per tahun (ton BK/ha):\n"); print(bulat(hasil_tahun), row.names = FALSE)
terbaik <- yrs[which.min(hasil_tahun$RMSE)]

# ------------------------- 6. D. SENSITIVITAS TANGGAL TANAM ----------------
sens <- NULL
if (jalankan_sens_tanam) {
  cat("\n=== D. DIAGNOSTIK TANGGAL TANAM (tanggal 15 tiap bulan, RUE kalibrasi) ===\n")
  sens <- do.call(rbind, lapply(yrs, function(th) do.call(rbind, lapply(1:12, function(bl) {
    m <- ringkas(jalankan_h(sprintf("%d-%02d-15", th, bl), rue_kal, bising = FALSE))
    data.frame(Tahun = th, Bulan_tanam = bl, t(m))
  }))))
  rownames(sens) <- NULL
  cat("Hasil tanggal tanam selain 1 Februari BELUM divalidasi (tanpa irigasi, model air belum teruji).\n")
  cat("Bulan dengan cekaman air (hari WDF<0,99 > 0) per tahun:\n")
  print(tapply(sens$hari_stres > 0, sens$Tahun, sum, na.rm = TRUE))
}

# ------------------------- 7. SIMPAN TABEL ---------------------------------
# write.csv2: pemisah ";" dan koma desimal, aman dibuka di Excel pengaturan Indonesia
simpan <- function(x, nama) write.csv2(x, file.path(folder_out, nama), row.names = FALSE)
simpan(diagnosis,   "diagnosis_baseline.csv")
simpan(hasil_tahun, "hasil_per_tahun.csv")
simpan(tabel_stat,  "statistik_kalibrasi_validasi.csv")
simpan(sens_ka,     "sensitivitas_kadar_air.csv")
simpan(morf,        "pemeriksaan_LAI_proporsi.csv")
simpan(kewajaran,   "uji_kewajaran_level.csv")
if (!is.null(sens)) simpan(sens, "diagnostik_tanggal_tanam.csv")
simpan(data.frame(RUE_awal = rue_awal, RUE_kalibrasi = rue_kal, Kadar_air_BPS = kadar_air_bps,
                  Skill_validasi_vs_naif = skill,
                  Tahun_kalibrasi = paste(tahun_kalibrasi, collapse = ","),
                  Tahun_validasi = paste(tahun_validasi, collapse = ",")),
       "parameter_terkalibrasi.csv")

# ------------------------- 8. GRAFIK ---------------------------------------
# (a) 1:1
png(file.path(folder_out, "grafik_1to1_obs_vs_model.png"), width = 1200, height = 1000, res = 140)
lim <- range(c(obs_bk, m0[, "biji"], m_kal[, "biji"]), na.rm = TRUE) + c(-0.4, 0.4)
plot(obs_bk, m0[, "biji"], pch = 1, col = "grey40", cex = 1.4, xlim = lim, ylim = lim,
     xlab = "Observasi BPS, basis BK (ton/ha)", ylab = "Model (ton BK/ha)", main = "Observasi vs model")
abline(0, 1, lty = 2)
points(obs_bk, m_kal[, "biji"], pch = 16, col = "steelblue3", cex = 1.4)
points(obs_bk[idx_val], m_kal[idx_val, "biji"], pch = 17, col = "red3", cex = 1.4)
text(obs_bk, m_kal[, "biji"], labels = yrs, pos = 3, cex = 0.7)
legend("topleft", bty = "n", cex = 0.8,
       legend = c("Sebelum kalibrasi", "Kalibrasi", "Validasi"),
       pch = c(1, 16, 17), col = c("grey40", "steelblue3", "red3"))
grid(); dev.off()

# (b) Per tahun
png(file.path(folder_out, "grafik_per_tahun_obs_vs_model.png"), width = 1400, height = 850, res = 130)
mat <- rbind(Obs = obs_bk, Awal = m0[, "biji"], Kalibrasi = m_kal[, "biji"])
barplot(mat, beside = TRUE, names.arg = yrs, ylim = c(0, 1.35 * max(mat, na.rm = TRUE)),
        col = c("black", "grey70", "steelblue3"), xlab = "Tahun",
        ylab = "Produktivitas biji (ton BK/ha)", main = "BPS vs model per tahun",
        legend.text = rownames(mat), args.legend = list(x = "topleft", bty = "n", cex = 0.8, horiz = TRUE))
dev.off()

# (c) Kurva respons RUE
rue_seq <- seq(batas_rue[1], min(batas_rue[2], 3), length.out = 12)
resp <- sapply(rue_seq, function(r) sim_tahun(yrs, r, bising = FALSE)[, "biji"])
png(file.path(folder_out, "grafik_respons_RUE.png"), width = 1200, height = 850, res = 130)
matplot(rue_seq, t(resp), type = "l", lty = 1, lwd = 2, col = seq_along(yrs),
        xlab = "RUE (g/MJ)", ylab = "Produktivitas model (ton BK/ha)",
        main = "Respons hasil terhadap RUE (garis putus = observasi tiap tahun)")
abline(h = obs_bk, col = seq_along(yrs), lty = 3)
abline(v = rue_kal, lty = 2)
legend("topleft", legend = yrs, col = seq_along(yrs), lty = 1, lwd = 2, bty = "n", cex = 0.8)
grid(); dev.off()

# (d) Diagnostik tanggal tanam
if (!is.null(sens)) {
  Y  <- sapply(yrs, function(th) sens$biji[sens$Tahun == th])
  Sx <- sapply(yrs, function(th) sens$hari_stres[sens$Tahun == th])
  png(file.path(folder_out, "grafik_diagnostik_tanggal_tanam.png"), width = 1500, height = 700, res = 130)
  op <- par(mfrow = c(1, 2), mar = c(4.2, 4.2, 2.6, 1))
  matplot(1:12, Y, type = "b", pch = 16, lty = 1, col = seq_along(yrs), xaxt = "n",
          xlab = "Bulan tanam (tanggal 15)", ylab = "Biji (ton BK/ha)", main = "Hasil model menurut bulan tanam")
  axis(1, at = 1:12); rect(1.5, par("usr")[3], 7.5, par("usr")[4], col = rgb(0, 0, 0, 0.06), border = NA)
  legend("topright", legend = yrs, col = seq_along(yrs), pch = 16, lty = 1, bty = "n", cex = 0.8)
  matplot(1:12, Sx, type = "b", pch = 16, lty = 1, col = seq_along(yrs), xaxt = "n",
          xlab = "Bulan tanam (tanggal 15)", ylab = "Hari cekaman air (WDF < 0,99)", main = "Cekaman air")
  axis(1, at = 1:12); par(op); dev.off()
}

# (e) RMSE per tahun
png(file.path(folder_out, "grafik_RMSE_per_tahun.png"), width = 1200, height = 850, res = 130)
x <- barplot(hasil_tahun$RMSE, names.arg = yrs, col = ifelse(yrs == terbaik, "forestgreen", "grey70"),
             ylim = c(0, 1.2 * max(hasil_tahun$RMSE)), xlab = "Tahun", ylab = "RMSE (ton BK/ha)",
             main = "RMSE per tahun")
text(x, hasil_tahun$RMSE, sprintf("%.2f", hasil_tahun$RMSE), pos = 3)
dev.off()

# (f) Grafik model harian tiap tahun (memakai bagian grafik di script model)
env_grafik <- new.env(parent = globalenv())
env_grafik$jalankan_model <- TRUE
env_grafik$folder_hasil   <- folder_out
env_grafik$tahun_simulasi <- yrs
env_grafik$daftar_harian  <- lapply(yrs, function(th) jalankan_h(paste0(th, "-", tanggal_tanam), rue_kal))
blok <- Filter(function(e) is.call(e) && identical(e[[1]], as.name("if")) &&
                 "jalankan_model" %in% all.vars(e[[2]]),
               as.list(parse(file_model, encoding = "UTF-8")))
eval(blok[[length(blok)]], env_grafik)

# ------------------------- 9. RINGKASAN ------------------------------------
cat("\n==================== RINGKASAN ====================\n")
cat(sprintf("RUE: awal %.3f -> kalibrasi %.3f g/MJ, sama untuk semua tahun (kadar air BPS = %.2f)\n", rue_awal, rue_kal, kadar_air_bps))
cat(sprintf("Tahun dengan RMSE terkecil: %d\n", terbaik))
cat(sprintf("Skill validasi terhadap pembanding naif: %.2f\n", skill))
cat("Keluaran tersimpan di folder:", folder_out, "\n")
cat("CATATAN:\n",
    "- Validasi hanya 2 tahun: gunakan Bias, RMSE, MAE, MAPE; R2/NSE tidak bisa diandalkan.\n",
    "- BPS 2015 = 2016 (54,64), sesuai sumber. BPS adalah rerata statistik wilayah.\n",
    "- RUE terkalibrasi menyerap semua galat model (partisi, tanah, KL asumsi): parameter efektif.\n",
    "- Skill <= 0 berarti model belum lebih baik daripada menebak rerata BPS tahun kalibrasi.\n", sep = "")
