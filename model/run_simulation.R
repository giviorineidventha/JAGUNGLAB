# JAGUNGLAB: menjalankan satu simulasi dari dashboard Streamlit.
# Argumen:
# model_file climate_file output_file tanggal_tanam RUE KL1 KL2 TLP1 TLP2 KAT01 KAT02
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 11) {
  stop("Argumen tidak lengkap. Diperlukan 11 argumen.")
}
model_file   <- args[1]
climate_file <- args[2]
output_file  <- args[3]
plant_date   <- as.Date(args[4])
rue_value    <- as.numeric(args[5])
kl1          <- as.numeric(args[6])
kl2          <- as.numeric(args[7])
tlp1         <- as.numeric(args[8])
tlp2         <- as.numeric(args[9])
kat01        <- as.numeric(args[10])
kat02        <- as.numeric(args[11])

if (any(!is.finite(c(rue_value, kl1, kl2, tlp1, tlp2, kat01, kat02)))) {
  stop("Semua parameter numerik harus valid.")
}
if (any(c(kl1, kl2, tlp1, tlp2, kat01, kat02) < 0) ||
    any(c(kl1, kl2, kat01, kat02) >= 1) ||
    tlp1 > kat01 || tlp2 > kat02 ||
    kat01 > kl1 || kat02 > kl2) {
  stop("Syarat parameter air tidak terpenuhi: TLP <= KAT awal <= KL dan semua fraksi harus < 1.")
}
if (!file.exists(model_file)) stop("Script model tidak ditemukan: ", model_file)
if (!file.exists(climate_file)) stop("File meteorologi tidak ditemukan: ", climate_file)

# Muat definisi model, tetapi jangan jalankan otomatisasi 5 tahun/grafik.
lines <- readLines(model_file, warn = FALSE, encoding = "UTF-8")
lines <- sub('^file_cuaca\\s*<-.*$', paste0('file_cuaca <- "', normalizePath(climate_file, winslash = "/", mustWork = TRUE), '"'), lines)
lines <- sub('^jalankan_model\\s*<-\\s*TRUE.*$', 'jalankan_model <- FALSE', lines)
eval(parse(text = lines, encoding = "UTF-8"), envir = .GlobalEnv)

# Terapkan parameter dari dashboard untuk satu simulasi.
tgl_tanam <- plant_date
rue <- rue_value
KL <- c(kl1, kl2)
TLP <- c(tlp1, tlp2)
KATawal <- c(kat01, kat02)

hasil <- simulasi_jagung()
hasil$Tahun_simulasi <- as.integer(format(plant_date, "%Y"))
dir.create(dirname(output_file), showWarnings = FALSE, recursive = TRUE)
write.csv(hasil, output_file, row.names = FALSE)
cat("SIMULASI_OK\n")
cat("Tanggal tanam:", as.character(plant_date), "\n")
cat("Tanggal panen:", as.character(tail(hasil$Tanggal, 1)), "\n")
cat("HST panen:", tail(hasil$HST, 1), "\n")
cat("Produktivitas biji BK (ton/ha):", tail(hasil$ProdBiji_tonBK_ha, 1), "\n")
cat("LAI maksimum:", max(hasil$LAI, na.rm = TRUE), "\n")
cat("Hari cekaman air (WDF < 0.99):", sum(hasil$WDF < 0.99, na.rm = TRUE), "\n")
