 # 1. INPUT DATA DAN PARAMETER
file_cuaca <- "data/Data_Meteorologi_Kab_Malang_2015_2019.csv"  # Data iklim harian ERA5
                                   
jalankan_model <- TRUE             
folder_hasil <- "data/hasil_model_2015_2019"     

# Waktu dan lokasi
tgl_tanam <- as.Date("2019-02-01") #Kalender Musim Tanam Tahun 1998-2017 Berdasarkan Stasiun Klimatologi Karangploso (Repository UB)
                                   
Lat <- -7.9008
Alt <- 444
tinggi_angin <- 10                 # anemometer standar 10 m

# Parameter fisiologi (sumber: data dari sheet parameter yang dicari dari jurnal)
k   <- 0.65                                                 
sla <- 22.6*10                                              # 22,6 mm2/mg x 10 = 226 cm2/g 
rue <- 1.4308                                               # g/MJ, HASIL KALIBRASI 2015-2017 (nilai awal literatur: 1,8)
kadar_air_bps <- 0.15                                       # [ASUMSI] kadar air pipilan BPS, untuk konversi ke bahan kering
tb  <- 11.5                                                 # C, Sumarlin dkk. 2018 
kg  <- 0.11                                                 # [ASUMSI]
km  <- c(daun=0.016, batang=0.005, akar=0.016, biji=0.008)  

# Kondisi awal saat tanam: hanya daun yang ada; batang, akar, biji = 0
varietas_partisi <- "Arjuna"       # "Arjuna" atau "Pioneer" 
wdaun_awal   <- if (varietas_partisi=="Arjuna") 0.19861 else 0.25683  # g/m2 (= 1,9861 / 2,5683 kg/ha)
wbatang_awal <- 0
wakar_awal   <- 0

# Tahap perkembangan: Sumarlin dkk. (2018) Tabel 6, Waktu Tanam I (C hari, Tb 11,5)
# fase_model (untuk Kc dan SLA per fase), mengikuti kejadian Handoko:
#  1 = tanam-muncul | 2 = muncul-tanaman muda (V1-V5) | 3 = sampai tasseling (V6-VN) | 4 = tasseling-panen
tahap <- data.frame(
  kode       = c("VE","V1-V2","V3-V5","V6-V10","V11-VN","VT-R1","R1-R2","R2-Panen"),
  tu         = c(71.8, 60.0, 163.7, 263.7, 226.0, 28.1, 145.8, 332.0),
  fase_model = c(1,    2,     2,     3,      3,      4,     4,     4),
  stringsAsFactors = FALSE)

# Partisi: fungsi s.
partisi_s0 <- function(s, varietas) {   # fungsi Lampiran 9 apa adanya (dengan pL = 1-(pS+pR))
  if (varietas=="Arjuna") {
    p1 <- c(S=.31,R=.25,L=.44); cS <- c(1.4023,-0.6549); cR <- c(0.5989,-2.7181); cL <- c(-1.5059,1.6311)
  } else {
    p1 <- c(S=.44,R=.22,L=.34); cS <- c(1.4481,-0.7183); cR <- c(0.8201,-3.1936); cL <- c(-1.5767,1.6808)
  }
  if (s<0.25) { c(daun=p1[["L"]],batang=p1[["S"]],akar=p1[["R"]],biji=0)
  } else if (s<0.5) { c(daun=1,batang=0,akar=0,biji=0)
  } else if (s<0.75) { pS <- cS[1]*s+cS[2]; pR <- cR[1]*exp(cR[2]*s)
    c(daun=1-pS-pR,batang=pS,akar=pR,biji=0)
  } else if (s<0.9) { pL <- cL[1]*s+cL[2]; c(daun=pL,batang=0,akar=0,biji=1-pL)
  } else c(daun=0,batang=0,akar=0,biji=1)
}

# [KALIBRASI] Tiga pengali di atas f(s) Gorontalo, dicocokkan ke sheet (LAI maks 3,91; proporsi daun/batang/biji
# atas tanah 0,124/0,313/0,563 = sheet dinormalkan tanpa malai, rambut, kelobot) pada 8 tanam 2016-2019 dengan air
# tanpa stres. Nilainya TIDAK UNIK (3 pengali untuk 3 target) dan akar tidak dikalibrasi (tidak ada acuan sheet).
fL_veg     <- 0.56   # pengali pL pada s 0,25-0,75; selisihnya dialihkan ke batang
fL_rep     <- 0.61   # pengali pL pada s 0,75-0,90; selisihnya masuk bagian non-daun
f_stem_rep <- 0.36   # bagian non-daun pada s 0,75-0,90 yang ke batang (sisanya ke biji)
partisi_s <- function(s, varietas) {
  p <- partisi_s0(s, varietas)
  if (s >= 0.25 && s < 0.75) {
    d <- (1-fL_veg)*p[["daun"]]; p[["daun"]] <- p[["daun"]]-d; p[["batang"]] <- p[["batang"]]+d
  } else if (s >= 0.75 && s < 0.9) {
    d <- (1-fL_rep)*p[["daun"]]; p[["daun"]] <- p[["daun"]]-d
    nonleaf <- p[["biji"]]+d
    p[["batang"]] <- p[["batang"]]+f_stem_rep*nonleaf; p[["biji"]] <- (1-f_stem_rep)*nonleaf
  }
  p
}

# SLA per fase (opsional). Lampiran 9 (ha/kg x 1e5 = cm2/g): Arjuna 540/140/170/220; Pioneer 680/160/120/170
pakai_sla_fase <- FALSE            # FALSE = SLA tetap 
sla_fase <- if (varietas_partisi=="Arjuna") c(540,140,170,220) else c(680,160,120,170)

# Tanah dan air (dua lapis ala Handoko; fraksi volume m3/m3, satu sumber & satu basis)
Solum1 <- 500; Solum2 <- 500       # mm (0-50 dan 50-100 cm)
KL  <- c(0.42, 0.42)               # [ASUMSI] m3/m3, SAMA untuk dua lapis. Tidak ada KL di sheet (90% = perlakuan irigasi Amaru dkk.).
                                   # Dipilih = TLP + 0,13 (air tersedia 0,13 m3/m3, kisaran tanah bertekstur sedang-halus).
                                   # Nilai KL/TLP Gorontalo (Lampiran 5-8) TIDAK dipakai: berbasis gravimetri, bukan fraksi volume.
TLP <- c(0.29, 0.29)               # [SUMBER] sheet (IIETA), cm3/cm3; dianggap sebasis dengan KL asumsi di atas
KATawal <- NULL                    # [SUMBER] NULL = KL (Handoko: KAT awal = KL). Tanah diasumsikan jenuh-lapang saat tanam (musim hujan)
kemiringan_persen <- 8             # [ASUMSI] %, dalam kelas 2-20 di sheet (Wagir); limpasan = sin(atan(8%)) = ~8% CH efektif
coef_Ic <- 1.0; Ic_maks <- 1.27    # Handoko (teks): Ic = min(LAI,CH) bila LAI<=3; 1,27 mm bila LAI>3
                                   # (skrip Lampiran 9 beda: 1,27 bila LAI<3, 0,4233*LAI bila >=3; konfirmasi)
# [ASUMSI dari Kc FAO sheet: init 0,30; mid 1,20; end 0,60] fase1-2 = init; fase3 = rata-rata init-mid;
# fase4 = rata-rata berbobot mid-akhir. Ganti bila ada acuan dari asprak.
kc_fase <- c(0.30, 0.30, 0.75, 1.00)
U <- 8.0; alpha <- 3.5; reset_hujan <- 5.0   # Ritchie (kode asprak; laporan Gorontalo memakai U=12)

# 2. FUNGSI SIMULASI
simulasi_jagung <- function() {
  param <- list(Lat=Lat,Alt=Alt,tinggi_angin=tinggi_angin,k=k,sla=sla,rue=rue,tb=tb,kg=kg,
                wdaun_awal=wdaun_awal,wbatang_awal=wbatang_awal,wakar_awal=wakar_awal,
                Solum1=Solum1,Solum2=Solum2,kemiringan_persen=kemiringan_persen,
                coef_Ic=coef_Ic,Ic_maks=Ic_maks,U=U,alpha=alpha,reset_hujan=reset_hujan)
  kosong <- names(param)[!vapply(param,function(x) is.numeric(x)&&length(x)==1&&is.finite(x),logical(1))]
  if (length(kosong)) stop("Isi parameter ini: ",paste(kosong,collapse=", "))
  KAT0 <- if (is.null(KATawal)) KL else KATawal
  for (nm in c("KL","TLP","KAT0")) { x <- get(nm)
    if (!is.numeric(x)||length(x)!=2||any(!is.finite(x))) stop("Isi ",nm," (2 nilai: lapis 1 dan 2).") }
  if (!is.numeric(km)||length(km)!=4||any(!is.finite(km))||any(km<0)) stop("km harus 4 nilai >=0.")
  if (length(tgl_tanam)!=1||is.na(tgl_tanam)) stop("Isi tgl_tanam.")
  if (any(!is.finite(kc_fase))||length(kc_fase)!=4||any(kc_fase<=0)) stop("kc_fase: 4 nilai positif.")
  if (anyNA(tahap$tu)||any(tahap$tu<=0)||!all(tahap$fase_model %in% 1:4)||
      !all(1:4 %in% tahap$fase_model)||is.unsorted(tahap$fase_model)) stop("Tabel tahap tidak valid.")
  if (!varietas_partisi %in% c("Arjuna","Pioneer")) stop("varietas_partisi: Arjuna/Pioneer.")
  gs <- t(vapply(seq(0,1,0.005),partisi_s,numeric(4),varietas=varietas_partisi))
  if (any(gs< -1e-9)||any(abs(rowSums(gs)-1)>1e-9)) stop("Partisi f(s) tidak valid (negatif atau jumlah != 1).")
  if (any(c(k,sla,rue,Solum1,Solum2,U,alpha,reset_hujan,Ic_maks)<=0)||kg<0||kg>=1||wdaun_awal<=0||
      wbatang_awal<0||wakar_awal<0||coef_Ic<0||kemiringan_persen<0||kemiringan_persen>=100||
      any(TLP<0)||any(TLP>KAT0)||any(KAT0>KL)||any(KL>=1)||
      Lat< -90||Lat>90||Alt< -400||Alt>=5000||tinggi_angin<=0.2||tinggi_angin>=25)
    stop("Ada parameter di luar batas; cek satuan dan kondisi awal.")
  if (any(KL>0.60)) warning("KL > 0,60: verifikasi nilai kapasitas lapang tanah.")
  runoff_frac <- sin(atan(kemiringan_persen/100))      # Handoko: RO = sin(kemiringan) x CH efektif

# 3. BACA DAN PERIKSA DATA
  if (!file.exists(file_cuaca)) stop("File cuaca tidak ditemukan: ",file_cuaca)
  if (grepl("\\.xlsx?$",file_cuaca,ignore.case=TRUE)) {
    if (!requireNamespace("readxl",quietly=TRUE)) stop("Instal dulu: install.packages('readxl')")
    raw <- as.data.frame(readxl::read_excel(file_cuaca))
  } else raw <- read.csv(file_cuaca,check.names=FALSE)
  # Pemetaan kolom CSV ERA5. Radiasi_MJ_m2 harus berupa akumulasi radiasi global
  # harian dalam MJ/m2/hari (bukan J/m2 atau nilai per jam).
  peta <- c(tgl="Tanggal",ch="CH_mm",suhu="Tmean_C",rh="RH_percent",rs="Radiasi_MJ_m2",angin="Angin_ms")
  if (!all(peta %in% names(raw))) stop("Kolom wajib tidak lengkap: ",paste(setdiff(peta,names(raw)),collapse=", "))
  data0 <- data.frame(row.names=seq_len(nrow(raw)))
  for (nm in names(peta)) data0[[nm]] <- raw[[peta[[nm]]]]
  if (all(c("Tmax_C","Tmin_C") %in% names(raw))) {
    tw <- sum(raw$Tmax_C<raw$Tmean_C|raw$Tmin_C>raw$Tmean_C|raw$Tmax_C<raw$Tmin_C,na.rm=TRUE)
    if (tw>0) warning(tw," hari Tmax/Tmean/Tmin tidak konsisten.")
  }
  data0$tgl <- if (inherits(data0$tgl,"POSIXt")) as.Date(data0$tgl) else if (is.numeric(data0$tgl))
    as.Date(data0$tgl,origin="1899-12-30") else as.Date(as.character(data0$tgl))
  kol <- c("tgl","suhu","rh","ch","rs","angin")
  for (nama in kol[-1]) data0[[nama]] <- suppressWarnings(as.numeric(data0[[nama]]))
  variabel_rata <- c("suhu","rh","rs","angin")        # imputasi: rerata; CH NA -> 0
  for (nama in variabel_rata) {
    data0[[paste0(nama,"_diimputasi")]] <- is.na(data0[[nama]]); r <- mean(data0[[nama]],na.rm=TRUE)
    if (!is.finite(r)) stop("Tidak ada nilai valid untuk ",nama); data0[[nama]][is.na(data0[[nama]])] <- r }
  data0$CH_diimputasi <- is.na(data0$ch); data0$ch[is.na(data0$ch)] <- 0
  if (anyNA(data0$tgl)||anyDuplicated(data0$tgl)) stop("Tanggal tidak valid atau duplikat.")
  data0 <- data0[order(data0$tgl),,drop=FALSE]; data0 <- data0[data0$tgl>=tgl_tanam,,drop=FALSE]
  if (nrow(data0)<2) stop("Data setelah tgl_tanam tidak mencukupi.")

# 4. PERKEMBANGAN (s linear dari TU; s = 0 saat tanam)
  tu <- tahap$tu; batas <- c(0,cumsum(tu)); nT <- length(tu)
  TU_hari <- pmax(data0$suhu-tb,0)
  TU_kumul <- c(0,cumsum(TU_hari[-1]))              # hari 1 = saat tanam (keadaan awal)
  idx_matang <- which(TU_kumul>=sum(tu))[1]
  if (is.na(idx_matang)) stop("Kemasakan belum tercapai: cek panjang data, suhu NA, atau TU.")
  data <- data0[seq_len(idx_matang),,drop=FALSE]; TU_kumul <- TU_kumul[seq_len(idx_matang)]
  for (nama in variabel_rata) cat("Imputasi",nama,":",sum(data[[paste0(nama,"_diimputasi")]]),"hari\n")
  cat("Imputasi CH (NA -> 0):",sum(data$CH_diimputasi),"hari\n")
  if (any(diff(as.numeric(data$tgl))!=1)) stop("Ada tanggal hilang pada musim simulasi.")
  if (any(!is.finite(as.matrix(data[,kol[-1]])))) stop("Data meteorologi tidak valid setelah imputasi.")
  if (any(data$ch<0|data$rh<0|data$rh>100|data$rs<0|data$angin<0)) stop("Rentang cuaca tidak valid.")
  if (median(data$rs, na.rm=TRUE) > 45) {
    stop("Median radiasi >45. Periksa apakah Radiasi_MJ_m2 masih dalam J/m2 atau satuan lain.")
  }
  n <- nrow(data); HST <- seq_len(n)
  tahap_idx <- pmin(nT,findInterval(TU_kumul,batas,rightmost.closed=TRUE))
  fase_idx <- tahap$fase_model[tahap_idx]; fase <- paste0("Fase-",fase_idx)
  # [DUGAAN] s berbasis kejadian (Handoko 1994 hal. 10; sama dengan bobot_fase panduan):
  # tanam 0 -> muncul 0,25 -> tanaman muda (akhir V5) 0,50 -> tasseling (akhir VN) 0,75 -> panen 1,00.
  # Di dalam tiap fase, s naik linear terhadap TU. (Versi lama: s linear terhadap TU total.)
  bobot_fase <- c(.25,.25,.25,.25)
  tu_fase  <- as.numeric(tapply(tu,tahap$fase_model,sum))    # 71,8 / 223,7 / 489,7 / 505,9
  batas_f  <- c(0,cumsum(tu_fase)); awal_s <- c(0,cumsum(bobot_fase))
  prop_fase <- pmin(1,pmax(0,(TU_kumul-batas_f[fase_idx])/tu_fase[fase_idx]))
  s <- awal_s[fase_idx]+bobot_fase[fase_idx]*prop_fase
  s[n] <- 1; ds <- c(0,diff(s))
  sla_di <- function(i) if (pakai_sla_fase) sla_fase[fase_idx[i]] else sla

  # 5. INISIALISASI
  v <- function() numeric(n)
  Rs<-v();ETo<-v();kc<-v();etc<-v();em<-v();tm<-v();ea<-v();tr1<-v();tr2<-v();ta<-v()
  ic<-v();ch_ef<-v();ro<-v();infiltrasi<-v();pc<-v();dr<-v();wdf<-v();S1<-v();S2<-v();S<-v()
  Qint<-v();dW<-v();Ba<-v();Rg<-v();Rm<-v();lai<-v()
  wdaun<-v();wbatang<-v();wakar<-v();wbiji<-v();wtot<-v();residu_air<-v();residu_biomassa<-v()
  wdaun[1] <- wdaun_awal; wbatang[1] <- wbatang_awal; wakar[1] <- wakar_awal
  wtot[1] <- wdaun[1]+wbatang[1]+wakar[1]; lai[1] <- sla_di(1)*wdaun[1]/10000
  S1[1] <- KAT0[1]*Solum1; S2[1] <- KAT0[2]*Solum2; S[1] <- S1[1]+S2[1]
  wdf[1] <- pmin(1,pmax(0,(KAT0[1]-TLP[1])/(KL[1]-TLP[1])))
  S_fc1 <- KL[1]*Solum1; S_wp1 <- TLP[1]*Solum1; S_fc2 <- KL[2]*Solum2; S_wp2 <- TLP[2]*Solum2
  E1_kumul <- 0; hari_tahap2 <- 0L

  # 6. LOOP HARIAN
  for (i in 2:n) {
    # 6a. ETo FAO-56 dengan radiasi global harian ERA5 (langsung, tanpa Ångström–Prescott)
    T <- data$suhu[i]; RH <- data$rh[i]; CH <- data$ch[i]
    J <- as.integer(format(data$tgl[i],"%j")); dr_ <- 1+.033*cos(2*pi*J/365)
    delta <- .409*sin(2*pi*J/365-1.39); phi <- Lat*pi/180
    ws <- acos(pmax(-1,pmin(1,-tan(phi)*tan(delta))))
    Ra <- (24*60/pi)*.082*dr_*(ws*sin(phi)*sin(delta)+cos(phi)*cos(delta)*sin(ws))
    Rs[i] <- data$rs[i]
    if (Rs[i] > Ra * 1.05) stop("Radiasi ERA5 > 105% radiasi ekstraterestrial; periksa satuan/akumulasi, HST=", i)
    Rso <- (.75+2e-5*Alt)*Ra
    es <- .6108*exp(17.27*T/(T+237.3)); eakt <- RH/100*es; Delta <- 4098*es/(T+237.3)^2
    P <- 101.3*((293-.0065*Alt)/293)^5.26; gamma <- .000665*P
    Rn <- .77*Rs[i]-4.903e-9*(T+273.16)^4*(.34-.14*sqrt(eakt))*pmax(0,(1.35*pmin(1,Rs[i]/Rso)-.35))
    u2 <- data$angin[i]*4.87/log(67.8*tinggi_angin-5.42)
    ETo[i] <- max(0,(.408*Delta*Rn+gamma*(900/(T+273))*u2*(es-eakt))/(Delta+gamma*(1+.34*u2)))
    kc[i] <- kc_fase[fase_idx[i]]; etc[i] <- kc[i]*ETo[i]

    # 6b. Intersepsi, limpasan (sin kemiringan), infiltrasi
    lailama <- lai[i-1]
    ic[i] <- min(CH,if (lailama<=3) coef_Ic*lailama else Ic_maks)
    ch_ef[i] <- CH-ic[i]; ro[i] <- runoff_frac*ch_ef[i]; infiltrasi[i] <- ch_ef[i]-ro[i]

    # 6c. Neraca air dua lapis
    em[i] <- etc[i]*exp(-k*lailama); tm[i] <- max(0,etc[i]-em[i])
    setelah_hujan1 <- S1[i-1]+infiltrasi[i]
    if (infiltrasi[i]>=reset_hujan) {E1_kumul <- 0; hari_tahap2 <- 0L}
    if (E1_kumul<U) { Ea_pot <- em[i]
    } else { hari_tahap2 <- hari_tahap2+1L
      Ea_pot <- min(em[i],alpha*(sqrt(hari_tahap2)-sqrt(hari_tahap2-1))) }
    ea[i] <- min(Ea_pot,max(0,setelah_hujan1-S_wp1))
    if (E1_kumul<U) E1_kumul <- E1_kumul+ea[i]
    sisa1 <- setelah_hujan1-ea[i]
    f1 <- pmin(1,pmax(0,(sisa1-S_wp1)/(S_fc1-S_wp1)))
    tr1[i] <- min(tm[i]*f1,max(0,sisa1-S_wp1))
    f2 <- pmin(1,pmax(0,(S2[i-1]-S_wp2)/(S_fc2-S_wp2)))
    tr2[i] <- min(max(0,tm[i]-tr1[i]),tm[i]*f2,max(0,S2[i-1]-S_wp2))
    ta[i] <- tr1[i]+tr2[i]
    S1n <- sisa1-tr1[i]; pc[i] <- max(0,S1n-S_fc1); S1[i] <- S1n-pc[i]
    S2n <- S2[i-1]+pc[i]-tr2[i]; dr[i] <- max(0,S2n-S_fc2); S2[i] <- S2n-dr[i]
    S[i] <- S1[i]+S2[i]
    wdf[i] <- if (tm[i]>1e-12) ta[i]/tm[i] else 1
    residu_air[i] <- S[i]-(S[i-1]+CH-ic[i]-ro[i]-ea[i]-ta[i]-dr[i])

    # 6d. Biomassa: partisi f(s), respirasi
    Qint[i] <- Rs[i]*(1-exp(-k*lailama)); dW[i] <- rue*Qint[i]
    Ba[i] <- dW[i]*wdf[i]; Rg[i] <- kg*Ba[i]; Bnet <- Ba[i]-Rg[i]
    Q10 <- 2^((T-20)/10)
    Wlama <- c(wdaun[i-1],wbatang[i-1],wakar[i-1],wbiji[i-1])
    alokasi <- Bnet*partisi_s(s[i],varietas_partisi)
    resp <- pmin(km*Q10*Wlama,Wlama+alokasi)
    baru <- Wlama+alokasi-resp
    wdaun[i]<-baru[1];wbatang[i]<-baru[2];wakar[i]<-baru[3];wbiji[i]<-baru[4]
    Rm[i] <- sum(resp); wtot[i] <- sum(baru); lai[i] <- sla_di(i)*wdaun[i]/10000
    residu_biomassa[i] <- (wtot[i]-wtot[i-1])-(Bnet-Rm[i])
  }

  # 7. HASIL DAN KONTROL
  h <- data.frame(Tanggal=data$tgl,HST=HST,Tahap=tahap$kode[tahap_idx],Fase=fase,TU_kumul=TU_kumul,s=s,ds=ds,
    Suhu=data$suhu,RH=data$rh,CH=data$ch,Radiasi=Rs,ETo=ETo,ETc=etc,Em=em,Ea=ea,Tm=tm,
    Tr1=tr1,Tr2=tr2,Ta=ta,ETa=ea+ta,Intersepsi=ic,CH_ef=ch_ef,Runoff=ro,Infiltrasi=infiltrasi,
    Perkolasi_L1_L2=pc,Drainase=dr,Air_L1_mm=S1,Air_L2_mm=S2,SimpananAir_mm=S,
    KAT1=S1/Solum1,KAT2=S2/Solum2,KAT=S/(Solum1+Solum2),WDF=wdf,
    Qint=Qint,Bp=dW,Ba=Ba,Rg=Rg,Rm=Rm,Daun=wdaun,Batang=wbatang,Akar=wakar,Biji=wbiji,
    Total=wtot,LAI=lai,ProdBiji_tonBK_ha=0.01*wbiji,
    ResiduAir_mm=residu_air,ResiduBiomassa_gm2=residu_biomassa,
    CH_diimputasi=data$CH_diimputasi,Suhu_diimputasi=data$suhu_diimputasi,RH_diimputasi=data$rh_diimputasi,
    Radiasi_diimputasi=data$rs_diimputasi,Angin_diimputasi=data$angin_diimputasi)
  h$ProdDaun_tonBK_ha <- 0.01*wdaun; h$ProdBatang_tonBK_ha <- 0.01*wbatang
  h$ProdAkar_tonBK_ha <- 0.01*wakar; h$ProdTotal_tonBK_ha <- 0.01*wtot
  if (any(!is.finite(h$LAI))||any(h$LAI<0)||any(h$WDF< -1e-10|h$WDF>1+1e-10)||
      max(abs(residu_air))>1e-7||max(abs(residu_biomassa))>1e-7) stop("Pemeriksaan hasil gagal; cek input dan persamaan.")
  h$WUE_gL <- c(NA_real_,ifelse((ea+ta)[-1]>0.01,diff(wtot)/(ea+ta)[-1],NA_real_))
  h
}

# 8. SIMULASI LIMA TAHUN (1 FEBRUARI SETIAP TAHUN)
# Produktivitas BPS Kabupaten Malang: kolom Produktivitas (Kw/Ha), dikonversi ke ton bahan kering/ha.

if (!jalankan_model) {
  message("Script dimuat. Atur jalankan_model <- TRUE lalu source ulang.")
} else {
  dir.create(folder_hasil,showWarnings=FALSE,recursive=TRUE)
  tahun_simulasi <- 2015:2019
  tanggal_tanam_asumsi <- "02-01"  # tanggal yang sama setiap tahun
  bps <- data.frame(
    Tahun = 2015:2019,
    Produktivitas_BPS_Kw_ha = c(54.64,54.64,64.36,63.58,63.84)
  )
  bps$Produktivitas_BPS_ton_ha <- bps$Produktivitas_BPS_Kw_ha / 10
  bps$Produktivitas_BPS_BK_ton_ha <- bps$Produktivitas_BPS_ton_ha * (1 - kadar_air_bps)

  daftar_harian <- vector("list",length(tahun_simulasi))
  ringkasan <- vector("list",length(tahun_simulasi))

  for (j in seq_along(tahun_simulasi)) {
    th <- tahun_simulasi[j]
    tgl_tanam <- as.Date(paste0(th,"-",tanggal_tanam_asumsi))
    cat("\nMenjalankan simulasi tahun",th,"dengan tanggal tanam",as.character(tgl_tanam),"\n")
    hasil_hitung <- simulasi_jagung()
    hasil_hitung$Tahun_simulasi <- th
    daftar_harian[[j]] <- hasil_hitung
    write.csv(hasil_hitung,
      file.path(folder_hasil,paste0("hasil_harian_",th,".csv")),row.names=FALSE)

    akhir <- tail(hasil_hitung,1)
    ringkasan[[j]] <- data.frame(
      Tahun=th,
      Tanggal_tanam=tgl_tanam,
      Tanggal_panen=akhir$Tanggal,
      Lama_simulasi_HST=akhir$HST,
      Prod_model_biji_BK_ton_ha=akhir$ProdBiji_tonBK_ha,
      LAI_maks=max(hasil_hitung$LAI,na.rm=TRUE),
      Total_CH_mm=sum(hasil_hitung$CH,na.rm=TRUE),
      Total_ETa_mm=sum(hasil_hitung$ETa,na.rm=TRUE)
    )
    cat("Hasil biji kering model",th,":",akhir$ProdBiji_tonBK_ha,"ton BK/ha\n")
  }

  data_harian_5tahun <- do.call(rbind,daftar_harian)
  ringkasan_5tahun <- do.call(rbind,ringkasan)
  perbandingan <- merge(ringkasan_5tahun,bps,by="Tahun",all.x=TRUE,sort=TRUE)
  perbandingan$Selisih_model_vs_BPS_ton_ha <-
    perbandingan$Prod_model_biji_BK_ton_ha-perbandingan$Produktivitas_BPS_BK_ton_ha
  perbandingan$Catatan_keterbandingan <-
    paste0("Keduanya basis bahan kering; kadar air BPS diasumsikan ",100*kadar_air_bps,"%")

  write.csv(data_harian_5tahun,file.path(folder_hasil,"hasil_harian_gabungan_2015_2019.csv"),row.names=FALSE)
  write.csv(perbandingan,file.path(folder_hasil,"perbandingan_model_BPS_2015_2019.csv"),row.names=FALSE)
  print(perbandingan)

  png(file.path(folder_hasil,"grafik_perbandingan_model_BPS_2015_2019.png"),
      width=1400,height=850,res=130)
  matplot(perbandingan$Tahun,
    cbind(perbandingan$Prod_model_biji_BK_ton_ha,perbandingan$Produktivitas_BPS_BK_ton_ha),
    type="b",pch=c(16,17),lty=1,lwd=2,xaxt="n",
    xlab="Tahun",ylab="Produktivitas (ton BK/ha)",
    main="Simulasi jagung dan produktivitas BPS Kabupaten Malang")
  axis(1,at=perbandingan$Tahun,labels=perbandingan$Tahun)
  legend("topleft",legend=c("Model (biji kering)","BPS (bahan kering)"),
         col=1:2,pch=c(16,17),lty=1,lwd=2,bty="n")
  grid(); dev.off()

  message("Selesai. Semua keluaran 2015-2019 tersimpan di folder: ",folder_hasil)
  message("BPS sudah dikonversi ke bahan kering; kadar air masih asumsi.")
}


# 8. GRAFIK MODEL PER TAHUN 

if (jalankan_model) {
  
  # Warna grafik
  warna_organ <- c(
    "red3",
    "forestgreen",
    "steelblue3",
    "orange3"
  )
  
  warna_et <- c(
    "black",
    "blue3",
    "red3"
  )
  
# LOOP GRAFIK SETIAP TAHUN
  
  for (th in tahun_simulasi) {
    
    h <- daftar_harian[[which(tahun_simulasi == th)]]
    
    
# GRAFIK 1: MODEL UTAMA (4 PANEL)
    png(
      file.path(
        folder_hasil,
        paste0("grafik_model_", th, ".png")
      ),
      width = 1400,
      height = 900,
      res = 130,
      bg = "white"
    )
    
    op <- par(
      mfrow = c(2, 2),
      mar = c(4.2, 4.2, 2.5, 1),
      bg = "white"
    )

     # 1. BIOMASSA ORGAN
    matplot(
      h$HST,
      h[, c("Daun", "Batang", "Akar", "Biji")],
      type = "l",
      lty = 1,
      lwd = 2,
      col = warna_organ,
      xlab = "Hari Setelah Tanam (HST)",
      ylab = "Biomassa (g BK/m2)",
      main = paste("Biomassa Organ -", th),
      bty = "l"
    )
    
    legend(
      "topleft",
      legend = c("Daun", "Batang", "Akar", "Biji"),
      col = warna_organ,
      lty = 1,
      lwd = 2,
      cex = 0.75,
      bty = "n"
    )
    
# 2. LEAF AREA INDEX (LAI)
    plot(
      h$HST,
      h$LAI,
      type = "l",
      col = "darkgreen",
      lwd = 2,
      xlab = "Hari Setelah Tanam (HST)",
      ylab = "LAI",
      main = paste("Indeks Luas Daun -", th),
      bty = "l"
    )
    
# 3. KAT TOTAL

    plot(
      h$HST,
      h$KAT,
      type = "l",
      col = "blue3",
      lwd = 2,
      xlab = "Hari Setelah Tanam (HST)",
      ylab = expression(KAT~(m^3/m^3)),
      main = paste("Kadar Air Tanah Total -", th),
      bty = "l"
    )
    
    
 # 4. EVAPOTRANSPIRASI
   
    matplot(
      h$HST,
      h[, c("ETo", "ETc", "ETa")],
      type = "l",
      lty = 1,
      lwd = 2,
      col = warna_et,
      xlab = "Hari Setelah Tanam (HST)",
      ylab = "Evapotranspirasi (mm/hari)",
      main = paste("Evapotranspirasi -", th),
      bty = "l"
    )
    
    legend(
      "topleft",
      legend = c("ETo", "ETc", "ETa"),
      col = warna_et,
      lty = 1,
      lwd = 2,
      cex = 0.75,
      bty = "n"
    )
    
    par(op)
    dev.off()
    
 # GRAFIK 2: KAT GABUNGAN LAPISAN 1 DAN LAPISAN 2

    # Menentukan rentang nilai KAT dan batas KL-TLP
    rentang_KAT <- range(
      c(
        h$KAT1,
        h$KAT2,
        KL,
        TLP
      ),
      na.rm = TRUE
    )
    
    # Memberikan ruang tambahan pada sumbu Y
    jarak_KAT <- diff(rentang_KAT)
    
    ruang <- if (jarak_KAT > 0) {
      jarak_KAT * 0.15
    } else {
      0.02
    }
    
    batas_bawah <- max(0, rentang_KAT[1] - ruang)
    batas_atas <- rentang_KAT[2] + ruang
    
    
    png(
      file.path(
        folder_hasil,
        paste0("grafik_KAT_gabungan_", th, ".png")
      ),
      width = 1400,
      height = 800,
      res = 130,
      bg = "white"
    )
    
    par(
      mar = c(5, 5, 3, 2),
      bg = "white"
    )
    
    
       # KURVA KAT LAPISAN 1
  
    plot(
      h$HST,
      h$KAT1,
      type = "l",
      col = "blue3",
      lwd = 2.5,
      ylim = c(batas_bawah, batas_atas),
      xlab = "Hari Setelah Tanam (HST)",
      ylab = expression(KAT~(m^3/m^3)),
      main = paste("Dinamika Kadar Air Tanah per Lapisan -", th),
      bty = "l"
    )
    
# KURVA KAT LAPISAN 2

    lines(
      h$HST,
      h$KAT2,
      col = "forestgreen",
      lwd = 2.5
    )
    
# GARIS KL DAN TLP
   
    # KL lapisan 1
    abline(
      h = KL[1],
      col = "blue3",
      lty = 2,
      lwd = 2
    )
    
    # TLP lapisan 1
    abline(
      h = TLP[1],
      col = "red3",
      lty = 2,
      lwd = 2
    )
    
    # KL lapisan 2 ditampilkan jika berbeda dari lapisan 1
    if (!isTRUE(all.equal(KL[1], KL[2]))) {
      abline(
        h = KL[2],
        col = "darkblue",
        lty = 3,
        lwd = 2
      )
    }
    
    # TLP lapisan 2 ditampilkan jika berbeda dari lapisan 1
    if (!isTRUE(all.equal(TLP[1], TLP[2]))) {
      abline(
        h = TLP[2],
        col = "orange3",
        lty = 3,
        lwd = 2
      )
    }
    
# LEGENDA

    legenda <- c(
      "KAT Lapisan 1 (0-50 cm)",
      "KAT Lapisan 2 (50-100 cm)",
      "KL",
      "TLP"
    )
    
    warna_legenda <- c(
      "blue3",
      "forestgreen",
      "blue3",
      "red3"
    )
    
    jenis_garis <- c(
      1, 1, 2, 2
    )
    
    if (!isTRUE(all.equal(KL[1], KL[2]))) {
      legenda <- c(legenda, "KL Lapisan 2")
      warna_legenda <- c(warna_legenda, "darkblue")
      jenis_garis <- c(jenis_garis, 3)
    }
    
    if (!isTRUE(all.equal(TLP[1], TLP[2]))) {
      legenda <- c(legenda, "TLP Lapisan 2")
      warna_legenda <- c(warna_legenda, "orange3")
      jenis_garis <- c(jenis_garis, 3)
    }
    
    legend(
      "topright",
      legend = legenda,
      col = warna_legenda,
      lty = jenis_garis,
      lwd = 2.5,
      cex = 0.9,
      bty = "n"
    )
    
    dev.off()
    
# GRAFIK 3: PRODUKTIVITAS PER HST
    png(
      file.path(
        folder_hasil,
        paste0("grafik_produktivitas_per_HST_", th, ".png")
      ),
      width = 1500,
      height = 1100,
      res = 140,
      bg = "white"
    )
    
    op_prod <- par(
      mfrow = c(2, 1),
      mar = c(4.5, 5, 3, 1.5),
      bg = "white"
    )

    # 1. PRODUKTIVITAS BIJI
    
    plot(
      h$HST,
      h$ProdBiji_tonBK_ha,
      type = "l",
      col = "red3",
      lwd = 2.5,
      xlab = "Hari Setelah Tanam (HST)",
      ylab = "Biji (ton BK/ha)",
      main = paste("Produktivitas Biji Kering -", th),
      bty = "l"
    )
    
    
    # 2. BIOMASSA SELURUH ORGAN

    matplot(
      h$HST,
      as.matrix(
        h[, c(
          "ProdBiji_tonBK_ha",
          "ProdDaun_tonBK_ha",
          "ProdBatang_tonBK_ha",
          "ProdAkar_tonBK_ha",
          "ProdTotal_tonBK_ha"
        )]
      ),
      type = "l",
      lty = 1,
      lwd = 2,
      col = c(
        "red3",
        "forestgreen",
        "steelblue3",
        "orange3",
        "black"
      ),
      xlab = "Hari Setelah Tanam (HST)",
      ylab = "Biomassa (ton BK/ha)",
      main = paste("Biomassa Tiap Organ -", th),
      bty = "l"
    )
    
    legend(
      "topleft",
      legend = c(
        "Biji",
        "Daun",
        "Batang",
        "Akar",
        "Total"
      ),
      col = c(
        "red3",
        "forestgreen",
        "steelblue3",
        "orange3",
        "black"
      ),
      lty = 1,
      lwd = 2,
      cex = 0.8,
      bty = "n"
    )
    
    par(op_prod)
    dev.off()
    
  }
  
  message(
    "Seluruh grafik model tahun 2015-2019 berhasil dibuat."
  )
  
  message(
    "Grafik KAT lapisan 1 dan 2 sudah digabung dalam satu grafik."
  )
  
} else {
  
  message(
    "Grafik tidak dibuat karena jalankan_model = FALSE."
  )
  
}
