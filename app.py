from pathlib import Path
import subprocess
import shutil
import pandas as pd
import numpy as np
import streamlit as st
import plotly.express as px
import plotly.graph_objects as go

# ============================================================
# JAGUNGLAB | Dashboard simulasi pertumbuhan tanaman jagung
# Sumber data: hasil simulasi harian 2015-2019 + keluaran
# kalibrasi/validasi yang disediakan pengguna.
# ============================================================

ROOT = Path(__file__).parent
DATA = ROOT / "data"

st.set_page_config(
    page_title="JAGUNGLAB | Smart Corn Growth",
    page_icon="🌽",
    layout="wide",
    initial_sidebar_state="expanded",
)

# Palette
GREEN = "#1F6B45"
DARK = "#153D2B"
LIME = "#B7D96B"
GOLD = "#E8B44A"
PALETTE = ["#1F6B45", "#8DBB62", "#E8B44A", "#6C9BCF", "#C47D54"]

st.markdown("""
<style>
@import url('https://fonts.googleapis.com/css2?family=DM+Sans:wght@400;500;600;700;800&family=Manrope:wght@600;700;800&display=swap');
html, body, [class*="css"] {font-family:'DM Sans',sans-serif;}
.stApp {background:#F5F7F3;}
.block-container {padding-top:1.25rem; padding-bottom:2.5rem; max-width:1500px;}
[data-testid="stSidebar"] {background:linear-gradient(180deg,#153D2B 0%,#1C5038 100%);}
[data-testid="stSidebar"] * {color:#F5F8F3 !important;}
.brand {font-family:'Manrope',sans-serif;font-size:1.65rem;font-weight:800;letter-spacing:.04em;color:#FFFFFF;}
.brand-sub {font-size:.78rem;color:#C9DDCE;margin-top:-8px;margin-bottom:18px;}
.hero {background:linear-gradient(115deg,#153D2B 0%,#276B48 70%,#5C8F4A 100%);padding:28px 30px;border-radius:22px;color:white;margin-bottom:20px;}
.hero h1 {font-family:'Manrope',sans-serif;font-size:2rem;line-height:1.15;margin:0 0 8px 0;color:white;}
.hero p {color:#DCEBE0;margin:0;font-size:.98rem;}
.eyebrow {text-transform:uppercase;letter-spacing:.13em;font-size:.7rem;font-weight:800;color:#B7D96B;margin-bottom:9px;}
.kpi {background:white;border:1px solid #E7ECE5;border-radius:17px;padding:17px 18px;min-height:116px;box-shadow:0 4px 14px rgba(24,55,36,.035);}
.kpi-label {color:#6B7A6E;font-size:.78rem;font-weight:600;}
.kpi-value {font-family:'Manrope',sans-serif;font-size:1.65rem;font-weight:800;color:#183E2B;margin:6px 0 2px;}
.kpi-note {color:#849087;font-size:.72rem;}
.section-title {font-family:'Manrope',sans-serif;font-size:1.15rem;font-weight:800;color:#1B3D2B;margin:18px 0 10px;}
.info {background:#EAF3E9;border-left:4px solid #4D8A58;padding:12px 15px;border-radius:8px;color:#294D35;font-size:.88rem;}
.warning {background:#FFF5E3;border-left:4px solid #D89A2B;padding:12px 15px;border-radius:8px;color:#654A1B;font-size:.88rem;}
.small-muted {font-size:.78rem;color:#778579;}
div[data-testid="stMetric"] {background:white;border:1px solid #E7ECE5;padding:14px 16px;border-radius:15px;}
.stTabs [data-baseweb="tab-list"] {gap:8px;}
.stTabs [data-baseweb="tab"] {background:#EAF0E8;border-radius:10px 10px 0 0;padding:10px 16px;}
/* Navigasi halaman berbentuk tombol teks, bukan radio bulat. */
[data-testid="stSidebar"] .stButton > button {width:100%;text-align:left;border:1px solid rgba(255,255,255,.18);background:rgba(255,255,255,.055);color:#F5F8F3;border-radius:10px;padding:.55rem .8rem;margin:.12rem 0;font-weight:600;}
[data-testid="stSidebar"] .stButton > button:hover {border-color:#B7D96B;background:rgba(183,217,107,.14);color:#FFFFFF;}
[data-testid="stSidebar"] .stButton > button[kind="primary"] {background:#B7D96B;border-color:#B7D96B;color:#173B29;}
</style>
""", unsafe_allow_html=True)

@st.cache_data
def load_csv(filename):
    p = DATA / filename
    if not p.exists():
        return pd.DataFrame()
    # Deteksi delimiter karena sebagian CSV keluaran R memakai titik koma (;),
    # sedangkan file lain memakai koma (,).
    with p.open("r", encoding="utf-8-sig", errors="replace") as f:
        header = f.readline()
    delimiter = ";" if header.count(";") > header.count(",") else ","
    return pd.read_csv(p, sep=delimiter, encoding="utf-8-sig")

daily = load_csv("hasil_harian_gabungan_2015_2019.csv")
comparison = load_csv("perbandingan_model_BPS_2015_2019.csv")
year_results = load_csv("hasil_per_tahun.csv")
params = load_csv("parameter_terkalibrasi.csv")
loocv = load_csv("hasil_LOOCV.csv")
sens = load_csv("sensitivitas_kadar_air.csv")
morph = load_csv("validasi_silang_LAI_proporsi.csv")
planting = load_csv("diagnostik_tanggal_tanam.csv")
stats = load_csv("statistik_kalibrasi_validasi.csv")
baseline = load_csv("diagnosis_baseline.csv")

if daily.empty or comparison.empty:
    st.error("Data utama tidak ditemukan. Pastikan folder data/ berisi hasil_harian_gabungan_2015_2019.csv dan perbandingan_model_BPS_2015_2019.csv.")
    st.stop()

daily["Tanggal"] = pd.to_datetime(daily["Tanggal"], errors="coerce")
daily["Tahun_simulasi"] = pd.to_numeric(daily["Tahun_simulasi"], errors="coerce").astype("Int64")
comparison["Tahun"] = pd.to_numeric(comparison["Tahun"], errors="coerce").astype("Int64")
if not planting.empty:
    planting["Tahun"] = pd.to_numeric(planting["Tahun"], errors="coerce").astype("Int64")

def fmt(x, digits=2):
    try:
        return f"{float(x):,.{digits}f}".replace(",", "X").replace(".", ",").replace("X", ".")
    except Exception:
        return "—"

def kpi(label, value, note=""):
    st.markdown(f"""<div class="kpi"><div class="kpi-label">{label}</div>
    <div class="kpi-value">{value}</div><div class="kpi-note">{note}</div></div>""", unsafe_allow_html=True)

def chart_layout(fig, height=350):
    fig.update_layout(
        height=height, margin=dict(l=12,r=12,t=42,b=12),
        paper_bgcolor="rgba(0,0,0,0)", plot_bgcolor="white",
        font=dict(family="DM Sans", color="#425348"),
        legend=dict(orientation="h", y=1.12, x=0),
        hoverlabel=dict(bgcolor="white", font_size=12),
    )
    fig.update_xaxes(showgrid=False, linecolor="#E6ECE5")
    fig.update_yaxes(gridcolor="#EEF2EC", zeroline=False)
    return fig

def title_block(kicker, title, desc):
    st.markdown(f'<div class="eyebrow">{kicker}</div><div class="section-title" style="font-size:1.55rem;margin-top:0">{title}</div><p style="color:#718075;margin-top:-5px">{desc}</p>', unsafe_allow_html=True)

def download_df(df, filename, label="Unduh data CSV"):
    if not df.empty:
        st.download_button(label, df.to_csv(index=False).encode("utf-8-sig"),
                           file_name=filename, mime="text/csv")

# Sidebar navigation — satu tampilan untuk seluruh pengguna
with st.sidebar:
    st.markdown('<div class="brand">🌽 JAGUNGLAB</div><div class="brand-sub">SMART CORN GROWTH PLATFORM</div>', unsafe_allow_html=True)
    st.markdown("---")
    page_options = [
        "Overview", "Growth Monitoring", "Water & Soil", "Yield & Productivity",
        "Plant Lab", "Model Performance", "Interactive Simulation", "Proyeksi SSP"
    ]
    st.caption("JELAJAHI DASHBOARD")
    if st.session_state.get("jl_page") not in page_options:
        st.session_state["jl_page"] = "Overview"
    nav_labels = {
        "Overview": "⌂  Ringkasan",
        "Growth Monitoring": "🌿  Pantau Pertumbuhan",
        "Water & Soil": "💧  Air dan Tanah",
        "Yield & Productivity": "🌽  Produktivitas",
        "Plant Lab": "🌱  Plant Lab",
        "Model Performance": "📊  Kinerja Model",
        "Interactive Simulation": "⚙️  Simulasi Interaktif",
        "Proyeksi SSP": "🌍  Proyeksi Iklim SSP",
    }
    for page_key in page_options:
        if st.button(nav_labels[page_key], key=f"nav_{page_key}",
                     type="primary" if st.session_state["jl_page"] == page_key else "secondary",
                     use_container_width=True):
            st.session_state["jl_page"] = page_key
            st.rerun()
    page = st.session_state["jl_page"]
    st.markdown("---")
    st.markdown("**Wilayah kajian**  \nKabupaten Malang")
    st.markdown("---")
    st.caption("JAGUNGLAB • Belajar dan memahami pertumbuhan jagung")

# Top hero
descriptions = {
    "Plant Lab": ("LAB TANAMAN INTERAKTIF", "Eksplorasi pertumbuhan jagung secara interaktif.",
                  "Atur parameter lingkungan dan amati perubahan fase pertumbuhan, kondisi tanaman, serta lapisan tanah."),
    "Proyeksi SSP": ("IKLIM MASA DEPAN", "Uji respons jagung terhadap skenario iklim masa depan.",
                    "Bandingkan data SSP2-4.5 dan SSP5-8.5, lalu jalankan model jagung dengan iklim proyeksi."),
    "Overview": ("PUSAT INFORMASI", "Pertumbuhan jagung, lebih mudah dipahami.",
                 "Ringkasan simulasi pertumbuhan, kondisi lingkungan, dan produktivitas jagung."),
    "Growth Monitoring": ("PANTAU TANAMAN", "Lihat perjalanan tanaman dari tanam hingga panen.",
                          "Pilih tahun dan umur tanaman untuk menelusuri perubahan fase, LAI, dan biomassa."),
    "Water & Soil": ("KONDISI AIR & TANAH", "Pahami hubungan hujan, tanah, dan kebutuhan air.",
                     "Pantau kadar air tanah dua lapisan, evapotranspirasi, dan komponen neraca air."),
    "Yield & Productivity": ("HASIL SIMULASI", "Seberapa besar hasil biji yang terbentuk?",
                             "Bandingkan produktivitas model dengan data pembanding BPS dan telusuri biomassa."),
    "Model Performance": ("EVALUASI MODEL", "Periksa kemampuan model secara transparan.",
                          "Lihat hasil kalibrasi, validasi, dan metrik evaluasi model."),
    "Interactive Simulation": ("LAB SKENARIO", "Eksplorasi skenario tanam secara interaktif.",
                               "Bandingkan diagnostik tanggal tanam yang sudah dihitung model dan jelajahi data harian.")
}
ey, head, sub = descriptions[page]
st.markdown(f'<div class="hero"><div class="eyebrow">{ey}</div><h1>{head}</h1><p>{sub}</p></div>', unsafe_allow_html=True)

# Common year selector (tidak ditampilkan pada lab interaktif khusus)
years = sorted([int(x) for x in daily["Tahun_simulasi"].dropna().unique()])
if not years:
    years = [2015,2016,2017,2018,2019]
if page in ["Plant Lab", "Proyeksi SSP"]:
    selected_year = years[-1]
else:
    selected_year = st.selectbox("Pilih tahun simulasi", years, index=len(years)-1, key="global_year")
d = daily[daily["Tahun_simulasi"] == selected_year].sort_values("HST").copy()
c = comparison[comparison["Tahun"] == selected_year]
row = c.iloc[0] if not c.empty else None

# ---------------- EDUCATION PLANT LAB ----------------
if page == "Plant Lab":
    title_block("MINI GAME BERBASIS PARAMETER", "Rawat jagungmu dengan kondisi tanah dan iklim yang tepat", "Atur parameter fisik tanah, suhu, radiasi, dan parameter kanopi. Tanaman berkembang mengikuti akumulasi satuan panas; ketersediaan air memengaruhi potensi pertumbuhan ilustratif.")

    # Parameter tanah dua lapisan: nilai awal mengacu pada konfigurasi sementara model,
    # tetapi pengguna dapat mengubah setiap lapisan secara terpisah.
    left, right = st.columns([0.9, 1.55], gap="large")
    with left:
        st.markdown("#### 🟤 Parameter tanah per lapisan")
        st.caption("Satuan kadar air volumetrik: m³/m³. Setiap lapisan memiliki nilai sendiri.")
        with st.expander("Lapisan 1 · 0–50 cm", expanded=True):
            kl1 = st.number_input("KL1", 0.05, 0.80, 0.42, 0.01, key="pl_kl1", help="Kapasitas lapang lapisan 1.")
            tlp1 = st.number_input("TLP1", 0.01, 0.79, 0.29, 0.01, key="pl_tlp1", help="Titik layu permanen lapisan 1.")
            kat1 = st.number_input("KAT awal 1", 0.01, 0.80, 0.40, 0.01, key="pl_kat1", help="Kadar air aktual awal lapisan 1.")
        with st.expander("Lapisan 2 · 50–100 cm", expanded=True):
            kl2 = st.number_input("KL2", 0.05, 0.80, 0.42, 0.01, key="pl_kl2")
            tlp2 = st.number_input("TLP2", 0.01, 0.79, 0.29, 0.01, key="pl_tlp2")
            kat2 = st.number_input("KAT awal 2", 0.01, 0.80, 0.38, 0.01, key="pl_kat2")

        st.markdown("#### ☀️ Kondisi atmosfer & parameter tanaman")
        tmean = st.number_input("Suhu rata-rata harian (°C)", 0.0, 45.0, 27.0, 0.5, key="pl_tmean")
        radiation = st.number_input("Radiasi global (MJ/m²/hari)", 0.0, 40.0, 15.0, 0.5, key="pl_rad")
        rue = st.number_input("RUE (g/MJ)", 0.1, 5.0, 1.8, 0.05, key="pl_rue")
        k_ext = st.number_input("Koefisien pemadaman (k)", 0.1, 1.5, 0.65, 0.05, key="pl_k")
        lai = st.number_input("LAI tanaman saat ini", 0.0, 8.0, 2.0, 0.1, key="pl_lai")
        tb = 11.5
        st.caption("Tb = 11,5 °C mengikuti parameter pada skrip model PBL. RUE, k, dan LAI dapat diubah untuk eksperimen.")

        valid_soil = (tlp1 < kl1 and tlp2 < kl2 and tlp1 <= kat1 <= kl1 and tlp2 <= kat2 <= kl2)
        if not valid_soil:
            st.error("Periksa nilai tanah: setiap lapisan harus memenuhi TLP < KL dan TLP ≤ KAT ≤ KL.")
            st.stop()

        # Fraksi air tersedia relatif (0-1), dihitung terpisah untuk masing-masing lapisan.
        aw1 = float(np.clip((kat1 - tlp1) / (kl1 - tlp1), 0, 1))
        aw2 = float(np.clip((kat2 - tlp2) / (kl2 - tlp2), 0, 1))
        aw_profile = (aw1 * 0.5 + aw2 * 0.5)
        # Faktor air ini adalah indikator ketersediaan relatif untuk edukasi,
        # bukan WDF aktual dari model (WDF model dihitung dari Ta/Tm).
        water_factor = aw_profile
        intercepted_fraction = 1 - np.exp(-k_ext * lai)
        intercepted_radiation = radiation * intercepted_fraction
        potential_biomass = rue * intercepted_radiation
        thermal_unit_day = max(tmean - tb, 0.0)

        st.markdown("#### 📊 Diagnosis kondisi")
        m1, m2 = st.columns(2)
        m1.metric("Air tersedia lapisan 1", f"{aw1*100:.0f}%")
        m2.metric("Air tersedia lapisan 2", f"{aw2*100:.0f}%")
        st.metric("Air tersedia profil 0–100 cm", f"{aw_profile*100:.0f}%")
        if aw_profile < 0.25:
            st.warning("Air tersedia rendah: tanaman berpotensi mengalami cekaman air.")
        elif aw_profile < 0.60:
            st.info("Air tersedia sedang: masih ada air yang dapat diekstrak, tetapi cadangannya terbatas.")
        else:
            st.success("Cadangan air relatif cukup dibandingkan rentang TLP–KL yang dimasukkan.")
        st.metric("Radiasi terintersepsi", f"{intercepted_radiation:.2f} MJ/m²/hari")
        st.metric("Potensi pertambahan biomassa bruto", f"{potential_biomass:.2f} g/m²/hari")

    # Game state: fase bergerak berdasarkan thermal time dari parameter suhu.
    if "plant_tu" not in st.session_state: st.session_state.plant_tu = 0.0
    if "plant_calendar_days" not in st.session_state: st.session_state.plant_calendar_days = 0
    if "plant_harvested" not in st.session_state: st.session_state.plant_harvested = False

    stages_tu = [
        (0, "Benih ditanam", "SEED"), (71.8, "VE · Muncul kecambah", "VE"),
        (131.8, "V1–V2 · Daun awal", "V1–V2"), (295.5, "V3–V5 · Pertumbuhan vegetatif", "V3–V5"),
        (559.2, "V6–V10 · Pembentukan tajuk", "V6–V10"), (785.2, "V11–VN · Daun lanjut", "V11–VN"),
        (813.3, "VT–R1 · Pembungaan", "VT–R1"), (959.1, "R1–R2 · Pembentukan biji", "R1–R2"),
        (1291.1, "R6 · Matang fisiologis / siap panen", "R6")
    ]
    current = stages_tu[0]
    for item in stages_tu:
        if st.session_state.plant_tu >= item[0]: current = item
    stage_code = current[2]
    stage_fraction = float(np.clip(st.session_state.plant_tu / 1291.1, 0, 1))

    with left:
        st.markdown("#### 🎮 Aksi permainan")
        b1, b2 = st.columns(2)
        with b1:
            if st.button("⏩ Majukan 7 hari", use_container_width=True, type="primary", disabled=st.session_state.plant_harvested):
                st.session_state.plant_calendar_days += 7
                st.session_state.plant_tu = min(1291.1, st.session_state.plant_tu + 7 * thermal_unit_day)
                st.rerun()
        with b2:
            if st.button("↺ Mulai ulang", use_container_width=True):
                st.session_state.plant_tu = 0.0
                st.session_state.plant_calendar_days = 0
                st.session_state.plant_harvested = False
                st.rerun()
        st.markdown(f"**Fase saat ini: {current[1]}**")
        st.progress(stage_fraction)
        st.caption(f"Hari kalender mini game: {st.session_state.plant_calendar_days} hari · Akumulasi TU: {st.session_state.plant_tu:.1f} / 1.291,1 °C hari")
        st.caption(f"TU harian ilustratif = max(Tmean − Tb, 0) = {thermal_unit_day:.1f} °C hari. Tahapan TU mengikuti tabel tahap pada skrip PBL.")
        if stage_fraction >= 1 and not st.session_state.plant_harvested:
            st.success("🌽 Jagung mencapai ambang TU tahap akhir. Siap menyelesaikan mini game panen!")
            if st.button("🌽 PANEN JAGUNG", type="primary", use_container_width=True):
                st.session_state.plant_harvested = True
                st.rerun()
        elif st.session_state.plant_harvested:
            st.success("Panen berhasil! Kamu menyelesaikan satu siklus mini game.")
        else:
            st.caption("Pertumbuhan fase mengikuti suhu dan akumulasi thermal unit. Ketersediaan air dan radiasi ditampilkan sebagai indikator kondisi pertumbuhan.")

    with right:
        # SVG tanaman jagung: tinggi dan bentuk tajuk mengikuti akumulasi TU.
        effective_day = st.session_state.plant_tu
        plant_height = 35 + 305 * stage_fraction
        leaf_count = 0 if effective_day < 71.8 else min(12, 2 + int(stage_fraction * 10))
        leaf_color = "#3F8C3F" if aw_profile >= 0.60 else ("#A2A64A" if aw_profile >= 0.25 else "#9A7440")
        leaf_dark = "#286B35" if aw_profile >= 0.60 else ("#7F853D" if aw_profile >= 0.25 else "#795A35")
        stem_color = "#438C43" if aw_profile >= 0.25 else "#8C8745"
        droop = max(0.0, (0.25 - aw_profile) / 0.25) * 32
        base_x, soil_y = 350, 420
        top_y = soil_y - plant_height
        svg_parts = [
            f'<svg viewBox="0 0 700 610" role="img" aria-label="Ilustrasi tanaman jagung fase {stage_code}" xmlns="http://www.w3.org/2000/svg">',
            '<defs><linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#EAF6FC"/><stop offset="1" stop-color="#F8FBF7"/></linearGradient>',
            '<linearGradient id="soil1" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#D7B58A"/><stop offset="1" stop-color="#BD9367"/></linearGradient>',
            '<linearGradient id="soil2" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#A77D5D"/><stop offset="1" stop-color="#8B654B"/></linearGradient>',
            f'<linearGradient id="leaf" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#70B957"/><stop offset=".55" stop-color="{leaf_color}"/><stop offset="1" stop-color="{leaf_dark}"/></linearGradient></defs>',
            '<rect width="700" height="610" rx="18" fill="url(#sky)"/>',
            f'<circle cx="585" cy="76" r="34" fill="#F8D96B" opacity="{0.25+min(radiation/40,1)*0.65:.2f}"/>',
            '<rect x="0" y="420" width="700" height="90" fill="url(#soil1)"/><rect x="0" y="510" width="700" height="100" fill="url(#soil2)"/>',
            '<path d="M0 420 H700" stroke="#8B6948" stroke-width="4"/>',
            '<text x="22" y="452" fill="#684B32" font-size="17" font-weight="700">Lapisan 1 · 0–50 cm</text>',
            '<text x="22" y="545" fill="#F7E8D8" font-size="17" font-weight="700">Lapisan 2 · 50–100 cm</text>',
            f'<text x="675" y="452" text-anchor="end" fill="#684B32" font-size="13">KAT1 {kat1:.2f}</text>',
            f'<text x="675" y="545" text-anchor="end" fill="#F7E8D8" font-size="13">KAT2 {kat2:.2f}</text>'
        ]
        # Moisture markers density reflects relative available water per layer.
        for layer_y, aw in [(470, aw1), (565, aw2)]:
            for j in range(int(aw*8)):
                x = 65 + j*78
                svg_parts.append(f'<circle cx="{x}" cy="{layer_y + (j%2)*12}" r="5" fill="#56B7E8" opacity=".75"/>')
        if effective_day >= 71.8:
            svg_parts.append('<g fill="none" stroke="#F1D9B5" stroke-width="4" stroke-linecap="round">')
            svg_parts.append(f'<path d="M{base_x} 420 C{base_x-4} 445 {base_x+4} 465 {base_x} 495 C{base_x-5} 520 {base_x-10} 545 {base_x-18} 575"/>')
            for i, side in enumerate([-1,-.72,-.43,.43,.72,1]):
                x2=base_x+side*(45+stage_fraction*85); y2=458+(i%2)*22+stage_fraction*48
                svg_parts.append(f'<path d="M{base_x} 432 C{base_x+side*22} 450 {x2-side*12} {y2-18} {x2} {y2} l{side*13} 17"/>')
            svg_parts.append('</g>')
            svg_parts.append(f'<path d="M{base_x-10} 421 C{base_x-7} 350 {base_x-5} {top_y+80} {base_x-3} {top_y} L{base_x+8} {top_y} C{base_x+7} {top_y+110} {base_x+8} 350 {base_x+11} 421 Z" fill="{stem_color}" stroke="#2F7139" stroke-width="2"/>')
        for i in range(leaf_count):
            side = -1 if i % 2 == 0 else 1
            frac=(i+1)/(leaf_count+1)
            y=soil_y-plant_height*(0.22+0.68*frac)
            length=95+stage_fraction*95
            tip_x=base_x+side*length
            tip_y=y-25+((i%3)-1)*13+droop*(0.35+frac)
            mid_x=base_x+side*(length*.48)
            mid_y=y+(-32 if side < 0 else -12)+droop*.45
            width=13+stage_fraction*5
            path=f'M {base_x} {y} C {base_x+side*28} {y-18} {mid_x-side*15} {mid_y-width} {tip_x} {tip_y} C {mid_x+side*5} {mid_y+width*.65} {base_x+side*28} {y+13} {base_x} {y} Z'
            svg_parts.append(f'<path d="{path}" fill="url(#leaf)" stroke="{leaf_dark}" stroke-width="1.5"/>')
            svg_parts.append(f'<path d="M{base_x} {y} Q{mid_x} {mid_y} {tip_x} {tip_y}" stroke="#A8D17A" stroke-width="2" fill="none" opacity=".8"/>')
        if effective_day >= 813.3:
            tassel_y=top_y-8
            svg_parts.append(f'<g fill="none" stroke="#B98A36" stroke-width="4" stroke-linecap="round"><path d="M{base_x} {top_y+4} Q{base_x-4} {tassel_y-22} {base_x} {tassel_y-42}"/>')
            for j in range(7):
                sx=base_x+(j-3)*7; ex=base_x+(j-3)*17; ey=tassel_y-70+abs(j-3)*8
                svg_parts.append(f'<path d="M{sx} {tassel_y-35} Q{ex} {ey+12} {ex} {ey}"/>')
            svg_parts.append('</g>')
        if effective_day >= 959.1:
            ear_y=soil_y-plant_height*.48
            maturity=min(1,(effective_day-959.1)/(1291.1-959.1))
            ex=base_x+15
            svg_parts.append(f'<g transform="translate({ex},{ear_y}) rotate(-8)"><path d="M0 8 C-20 -8 -28 12 -22 54 C-15 79 8 86 22 54 C29 20 18 -2 0 8Z" fill="#4D963E" stroke="#2F7139" stroke-width="2"/><path d="M0 12 C-8 28 -8 55 1 78" stroke="#9CCB66" stroke-width="3" fill="none"/>')
            if effective_day >= 1050:
                svg_parts.append('<path d="M-3 14 C-13 22 -13 57 0 68 C13 58 13 23 3 14Z" fill="#E8C34F" stroke="#B58A2D" stroke-width="1.5"/>')
                for ky in range(4):
                    for kx in [-5,0,5]:
                        svg_parts.append(f'<ellipse cx="{kx}" cy="{25+ky*9}" rx="2.5" ry="3" fill="#F7E08A" opacity="{.45+.5*maturity:.2f}"/>')
            svg_parts.append('</g>')
        if effective_day < 71.8:
            svg_parts.append('<ellipse cx="350" cy="418" rx="17" ry="9" fill="#D7B16B" stroke="#9A7440" stroke-width="2"/>')
        svg_parts.append(f'<text x="350" y="592" text-anchor="middle" fill="#F7E8D8" font-size="13">TU {effective_day:.0f} °C hari · Air tersedia {aw_profile*100:.0f}%</text></svg>')
        svg = ''.join(svg_parts)
        st.markdown(f'<div style="background:#fff;border:1px solid #e4ece2;border-radius:20px;padding:10px;box-shadow:0 8px 24px rgba(28,62,40,.06)">{svg}</div>', unsafe_allow_html=True)
        st.markdown(f"<div style='text-align:center;font-weight:800;color:#24543A;font-size:1.1rem;margin-top:8px'>{stage_code} · {current[1]}</div>", unsafe_allow_html=True)

    st.markdown("#### Perjalanan fase pertumbuhan jagung")
    phase_cols = st.columns(6)
    phase_labels = [("VE", "Kecambah"), ("V1–V10", "Vegetatif"), ("VT", "Bunga jantan"), ("R1", "Rambut tongkol"), ("R3–R5", "Pengisian biji"), ("R6", "Matang fisiologis")]
    for col, (code, label) in zip(phase_cols, phase_labels):
        col.markdown(f"<div style='background:#F0F5ED;border-radius:12px;padding:10px;text-align:center'><b>{code}</b><br><small>{label}</small></div>", unsafe_allow_html=True)
    st.markdown("#### Cara membaca parameter")
    c1, c2, c3 = st.columns(3)
    with c1:
        st.markdown("**💧 Air tanah dua lapisan**")
        st.write("Fraksi air tersedia dihitung sebagai (KAT − TLP) / (KL − TLP) untuk masing-masing lapisan. Nilai 0% berarti KAT berada di TLP; 100% berarti KAT mencapai KL.")
    with c2:
        st.markdown("**☀️ Radiasi dan RUE**")
        st.write("Radiasi terintersepsi dihitung dengan Rs × [1 − exp(−k × LAI)]. Potensi biomassa bruto dihitung dari RUE × radiasi terintersepsi.")
    with c3:
        st.markdown("**🌡️ Thermal unit**")
        st.write("TU harian dihitung sebagai max(Tmean − 11,5 °C, 0). Akumulasi TU menggerakkan fase berdasarkan tabel tahap pada skrip PBL.")

# ---------------- SSP PROJECTION ----------------
if page == "Proyeksi SSP":
    title_block(
        "LAB IKLIM MASA DEPAN",
        "Jelajahi skenario iklim dan respons jagung",
        "Dataset NASA NEX-GDDP-CMIP6 untuk Kabupaten Malang · ACCESS-CM2 · 2026–2030"
    )

    ssp_files = {
        "SSP2-4.5": ("JAGUNGLAB_SSP245_2026_2030.csv", "ssp245"),
        "SSP5-8.5": ("JAGUNGLAB_SSP585_2026_2030.csv", "ssp585"),
    }

    @st.cache_data
    def load_ssp_file(filename):
        path = DATA / filename
        if not path.exists():
            return pd.DataFrame()
        return pd.read_csv(path, parse_dates=["Tanggal"])

    ssp_data = {label: load_ssp_file(info[0]) for label, info in ssp_files.items()}
    available = [label for label, frame in ssp_data.items() if not frame.empty]

    if not available:
        st.error("Dataset SSP bawaan tidak ditemukan di folder data/.")
        st.stop()

    st.markdown(
        '<div class="info"><b>Dataset siap digunakan.</b> Dua skenario iklim sudah disertakan dalam paket JAGUNGLAB. '
        'Kamu dapat melihat perbandingan iklim dan menjalankan model jagung menggunakan salah satu skenario.</div>',
        unsafe_allow_html=True
    )

    selected_ssp = st.selectbox("Pilih skenario untuk dieksplorasi", available, key="ssp_builtin_choice")
    climate = ssp_data[selected_ssp].copy()
    climate = climate.dropna(subset=["Tanggal"]).sort_values("Tanggal")
    climate["Tahun"] = climate["Tanggal"].dt.year

    # Metadata cards
    meta1, meta2, meta3, meta4 = st.columns(4)
    with meta1:
        st.metric("Skenario", selected_ssp)
    with meta2:
        st.metric("Model iklim", str(climate["Model"].iloc[0]))
    with meta3:
        st.metric("Jumlah data", f"{len(climate):,} hari")
    with meta4:
        st.metric("Periode", f"{climate['Tahun'].min()}–{climate['Tahun'].max()}")

    st.markdown("#### Perbandingan dua skenario")
    compare_rows = []
    for label, frame in ssp_data.items():
        if frame.empty:
            continue
        frame = frame.copy()
        frame["Tanggal"] = pd.to_datetime(frame["Tanggal"], errors="coerce")
        compare_rows.append({
            "Skenario": label,
            "Suhu rata-rata (°C)": frame["Tmean_C"].mean(),
            "Curah hujan (mm/hari)": frame["CH_mm"].mean(),
            "Radiasi (MJ/m²/hari)": frame["Radiasi_MJ_m2"].mean(),
            "Kelembapan (%)": frame["RH_percent"].mean()
        })
    comparison_ssp = pd.DataFrame(compare_rows)
    if not comparison_ssp.empty:
        st.dataframe(
            comparison_ssp.style.format({
                "Suhu rata-rata (°C)": "{:.2f}",
                "Curah hujan (mm/hari)": "{:.2f}",
                "Radiasi (MJ/m²/hari)": "{:.2f}",
                "Kelembapan (%)": "{:.1f}"
            }),
            use_container_width=True, hide_index=True
        )

    st.markdown("#### Dinamika iklim harian")
    variable_options = {
        "Tmean_C": "Suhu rata-rata (°C)",
        "CH_mm": "Curah hujan (mm/hari)",
        "Radiasi_MJ_m2": "Radiasi matahari (MJ/m²/hari)",
        "RH_percent": "Kelembapan relatif (%)",
        "Angin_ms": "Kecepatan angin (m/s)"
    }
    selected_var = st.selectbox(
        "Variabel iklim",
        list(variable_options.keys()),
        format_func=lambda x: variable_options[x],
        key="ssp_variable"
    )
    fig_climate = px.line(
        climate, x="Tanggal", y=selected_var,
        title=f"{variable_options[selected_var]} · {selected_ssp}",
        labels={"Tanggal": "Tanggal", selected_var: variable_options[selected_var]}
    )
    st.plotly_chart(chart_layout(fig_climate, 350), use_container_width=True)

    st.markdown("#### Ringkasan iklim tahunan")
    annual = climate.groupby("Tahun", as_index=False).agg(
        Suhu_rata_rata_C=("Tmean_C", "mean"),
        Curah_hujan_tahunan_mm=("CH_mm", "sum"),
        Radiasi_rata_rata=("Radiasi_MJ_m2", "mean"),
        Kelembapan_rata_rata=("RH_percent", "mean")
    )
    st.dataframe(annual.round(2), use_container_width=True, hide_index=True)
    download_df(climate, f"JAGUNGLAB_{ssp_files[selected_ssp][1]}_iklim_2026_2030.csv", "Unduh data iklim skenario terpilih")

    st.markdown("---")
    st.markdown("#### Jalankan model jagung dengan skenario iklim")
    st.caption("Model R akan menggunakan data iklim skenario terpilih. Parameter dua lapisan tanah dapat diatur secara terpisah.")
    with st.container(border=True):
        p1, p2 = st.columns(2)
        with p1:
            projection_date = st.date_input(
                "Tanggal tanam",
                value=climate["Tanggal"].min().date(),
                min_value=climate["Tanggal"].min().date(),
                max_value=(climate["Tanggal"].max() - pd.Timedelta(days=120)).date(),
                key="ssp_projection_date"
            )
            projection_rue = st.number_input("RUE (g/MJ)", min_value=0.1, max_value=5.0, value=1.498154, step=0.05, key="ssp_rue")
        with p2:
            projection_model = str(climate["Model"].iloc[0])
            st.text_input("Model iklim", value=projection_model, disabled=True)

        st.markdown("**Lapisan tanah 1 · 0–50 cm**")
        a1, a2, a3 = st.columns(3)
        with a1:
            kl1p = st.number_input("KL1", min_value=0.01, max_value=0.8, value=0.42, step=0.01, key="ssp_kl1")
        with a2:
            tlp1p = st.number_input("TLP1", min_value=0.01, max_value=0.8, value=0.29, step=0.01, key="ssp_tlp1")
        with a3:
            kat1p = st.number_input("KAT awal 1", min_value=0.01, max_value=0.8, value=0.40, step=0.01, key="ssp_kat1")

        st.markdown("**Lapisan tanah 2 · 50–100 cm**")
        b1, b2, b3 = st.columns(3)
        with b1:
            kl2p = st.number_input("KL2", min_value=0.01, max_value=0.8, value=0.42, step=0.01, key="ssp_kl2")
        with b2:
            tlp2p = st.number_input("TLP2", min_value=0.01, max_value=0.8, value=0.29, step=0.01, key="ssp_tlp2")
        with b3:
            kat2p = st.number_input("KAT awal 2", min_value=0.01, max_value=0.8, value=0.40, step=0.01, key="ssp_kat2")

        if st.button("Jalankan simulasi skenario ini", type="primary", use_container_width=True):
            rscript_proj = shutil.which("Rscript") or shutil.which("Rscript.exe")
            runner_proj = ROOT / "model" / "run_simulation.R"
            model_proj = ROOT / "model" / "model_jagung.R"
            valid_layers = (
                tlp1p <= kat1p <= kl1p and
                tlp2p <= kat2p <= kl2p
            )
            if not valid_layers:
                st.error("Periksa parameter: setiap lapisan harus memenuhi TLP ≤ KAT awal ≤ KL.")
            elif not rscript_proj:
                st.error("Rscript belum terdeteksi. Pastikan PATH R sudah aktif, lalu buka ulang VS Code.")
            elif not (runner_proj.exists() and model_proj.exists()):
                st.error("File runner atau model R tidak ditemukan di folder model/.")
            else:
                climate_input = DATA / f"iklim_{ssp_files[selected_ssp][1]}_untuk_model.csv"
                result_output = DATA / f"hasil_{ssp_files[selected_ssp][1]}_proyeksi_jagung.csv"
                climate[["Tanggal", "CH_mm", "Tmean_C", "Tmin_C", "Tmax_C", "RH_percent", "Radiasi_MJ_m2", "Angin_ms"]].to_csv(climate_input, index=False)
                cmd = [
                    rscript_proj, str(runner_proj), str(model_proj), str(climate_input), str(result_output),
                    projection_date.isoformat(), str(projection_rue),
                    str(kl1p), str(kl2p), str(tlp1p), str(tlp2p), str(kat1p), str(kat2p)
                ]
                with st.spinner("R sedang menghitung pertumbuhan jagung berdasarkan iklim proyeksi..."):
                    try:
                        run = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                        if run.returncode == 0 and result_output.exists():
                            result = pd.read_csv(result_output)
                            st.success("Simulasi R berhasil dijalankan dengan parameter yang dipilih.")
                            if "ProdBiji_tonBK_ha" in result.columns:
                                st.metric("Produktivitas biji (BK)", f"{fmt(result['ProdBiji_tonBK_ha'].iloc[-1])} ton BK/ha")
                            if "LAI" in result.columns:
                                st.metric("LAI maksimum", fmt(result["LAI"].max()))
                                lai_fig = px.line(result, x="HST", y="LAI", title="Perkembangan LAI hasil simulasi")
                                st.plotly_chart(chart_layout(lai_fig, 320), use_container_width=True)
                            if "KAT" in result.columns:
                                kat_cols = [c for c in ["KAT", "KAT1", "KAT2"] if c in result.columns]
                                if kat_cols:
                                    kat_fig = px.line(result, x="HST", y=kat_cols, title="Dinamika kadar air tanah")
                                    st.plotly_chart(chart_layout(kat_fig, 320), use_container_width=True)
                            download_df(result, f"hasil_{ssp_files[selected_ssp][1]}_simulasi_jagung.csv", "Unduh hasil simulasi jagung")
                        else:
                            st.error("Simulasi R gagal. Periksa pesan berikut:")
                            st.code(run.stderr or run.stdout or "Tidak ada pesan error dari R.")
                    except subprocess.TimeoutExpired:
                        st.error("Simulasi melebihi batas waktu 300 detik.")


# ---------------- OVERVIEW ----------------
elif page == "Overview":
    avg_prod = comparison["Prod_model_biji_BK_ton_ha"].mean()
    best = comparison.loc[comparison["Prod_model_biji_BK_ton_ha"].idxmax()]
    current_prod = row["Prod_model_biji_BK_ton_ha"] if row is not None else np.nan
    current_lai = row["LAI_maks"] if row is not None else np.nan
    current_hst = row["Lama_simulasi_HST"] if row is not None else np.nan
    a,b,c1,d1 = st.columns(4)
    with a: kpi("Produktivitas model", f"{fmt(current_prod)}", "ton BK/ha · tahun terpilih")
    with b: kpi("LAI maksimum", fmt(current_lai), "indeks luas daun")
    with c1: kpi("Lama simulasi", f"{int(current_hst) if pd.notna(current_hst) else '—'} HST", "hingga panen")
    with d1: kpi("Curah hujan musim", f"{fmt(row['Total_CH_mm'])} mm" if row is not None else "—", "akumulasi selama simulasi")
    left, right = st.columns([1.55,1])
    with left:
        st.markdown('<div class="section-title">Produktivitas model per tahun</div>', unsafe_allow_html=True)
        fig = px.bar(comparison, x="Tahun", y="Prod_model_biji_BK_ton_ha",
                     color="Prod_model_biji_BK_ton_ha", color_continuous_scale=["#CFE2C5",GREEN],
                     labels={"Prod_model_biji_BK_ton_ha":"Produktivitas (ton BK/ha)","Tahun":"Tahun"})
        fig.update_coloraxes(showscale=False)
        st.plotly_chart(chart_layout(fig,330), use_container_width=True)
    with right:
        st.markdown('<div class="section-title">Sorotan simulasi</div>', unsafe_allow_html=True)
        st.markdown(f"""<div class="kpi"><div class="kpi-label">Produktivitas tertinggi pada periode</div>
        <div class="kpi-value">{int(best['Tahun'])}</div>
        <div class="kpi-note">{fmt(best['Prod_model_biji_BK_ton_ha'])} ton BK/ha</div></div>""", unsafe_allow_html=True)
        st.write("")
        st.markdown('<div class="info">Gunakan menu di sebelah kiri untuk menelusuri fase pertumbuhan, kondisi air tanah, produktivitas, dan evaluasi model.</div>', unsafe_allow_html=True)
    st.markdown('<div class="section-title">Model dibandingkan data BPS</div>', unsafe_allow_html=True)
    comp_long = comparison.melt(id_vars="Tahun", value_vars=["Prod_model_biji_BK_ton_ha","Produktivitas_BPS_ton_ha"],
                                var_name="Sumber", value_name="Produktivitas_ton_ha")
    comp_long["Sumber"] = comp_long["Sumber"].map({"Prod_model_biji_BK_ton_ha":"Model (BK)","Produktivitas_BPS_ton_ha":"BPS"})
    fig = px.line(comp_long, x="Tahun", y="Produktivitas_ton_ha", color="Sumber", markers=True,
                  color_discrete_map={"Model (BK)":GREEN,"BPS":GOLD},
                  labels={"Produktivitas_ton_ha":"Produktivitas (ton/ha)","Tahun":"Tahun"})
    st.plotly_chart(chart_layout(fig,320), use_container_width=True)
    download_df(comparison, "ringkasan_perbandingan_model_BPS.csv")

# ---------------- GROWTH ----------------
elif page == "Growth Monitoring":
    title_block("PERKEMBANGAN TANAMAN", f"Perjalanan jagung · {selected_year}", "Gunakan slider HST untuk melihat kondisi tanaman pada hari tertentu.")
    max_hst = int(d["HST"].max())
    hst = st.slider("Geser umur tanaman (HST)", int(d["HST"].min()), max_hst, min(60,max_hst), 1)
    current = d.iloc[(d["HST"]-hst).abs().argsort()[:1]].iloc[0]
    x1,x2,x3,x4 = st.columns(4)
    with x1: kpi("Fase / tahap", str(current["Tahap"]), str(current["Fase"]))
    with x2: kpi("LAI", fmt(current["LAI"],3), "indeks luas daun")
    with x3: kpi("Biomassa total", f"{fmt(current['Total'])} g/m²", "berat kering")
    with x4: kpi("Biji terbentuk", f"{fmt(current['ProdBiji_tonBK_ha'])} ton/ha", "akumulasi hasil BK")
    st.markdown('<div class="section-title">Posisi tanaman dalam siklus pertumbuhan</div>', unsafe_allow_html=True)
    progress = (hst-1)/max(1,max_hst-1)
    st.progress(progress, text=f"HST {hst} dari {max_hst} · {current['Tahap']} · {current['Fase']}")
    t1,t2,t3 = st.tabs(["LAI & biomassa","Organ tanaman","Cuaca harian"])
    with t1:
        fig = go.Figure()
        fig.add_trace(go.Scatter(x=d.HST,y=d.LAI,name="LAI",line=dict(color=GREEN,width=3),yaxis="y"))
        fig.add_trace(go.Scatter(x=d.HST,y=d.Total,name="Biomassa total",line=dict(color=GOLD,width=2),yaxis="y2"))
        fig.add_vline(x=hst,line_dash="dash",line_color="#60786A")
        fig.update_layout(yaxis=dict(title="LAI"),yaxis2=dict(title="Biomassa (g/m²)",overlaying="y",side="right"))
        st.plotly_chart(chart_layout(fig,370),use_container_width=True)
    with t2:
        organ = d.melt(id_vars="HST",value_vars=["Daun","Batang","Akar","Biji"],var_name="Organ",value_name="Biomassa_g_m2")
        fig=px.area(organ,x="HST",y="Biomassa_g_m2",color="Organ",color_discrete_sequence=PALETTE,
                    labels={"Biomassa_g_m2":"Biomassa (g/m²)"})
        fig.add_vline(x=hst,line_dash="dash",line_color="#52675A")
        st.plotly_chart(chart_layout(fig,370),use_container_width=True)
    with t3:
        weather=d.melt(id_vars="HST",value_vars=["Suhu","RH","CH","Radiasi"],var_name="Variabel",value_name="Nilai")
        fig=px.line(weather,x="HST",y="Nilai",color="Variabel",facet_row="Variabel",
                    labels={"Nilai":"Nilai harian"})
        st.plotly_chart(chart_layout(fig,440),use_container_width=True)
    st.markdown('<div class="info">HST adalah hari setelah tanam. LAI menggambarkan luas daun per satuan luas lahan; biomassa menunjukkan akumulasi bahan kering organ tanaman.</div>', unsafe_allow_html=True)
    download_df(d, f"data_harian_{selected_year}.csv")

# ---------------- WATER ----------------
elif page == "Water & Soil":
    title_block("DINAMIKA AIR", f"Air tanah dan kebutuhan air · {selected_year}", "Pantau simpanan air pada dua lapisan tanah serta komponen neraca air.")
    x1,x2,x3,x4=st.columns(4)
    with x1: kpi("KAT rata-rata",fmt(d.KAT.mean(),3),"m³/m³ · profil 0–100 cm")
    with x2: kpi("ETa musim",f"{fmt(d.ETa.sum())} mm","evapotranspirasi aktual")
    with x3: kpi("ETc musim",f"{fmt(d.ETc.sum())} mm","evapotranspirasi tanaman")
    with x4: kpi("Hari WDF < 0,99",str(int((d.WDF<0.99).sum())),"indikasi hari cekaman dalam hasil model")
    tab1,tab2,tab3=st.tabs(["Kadar air tanah","ETa vs ETc","Neraca air"])
    with tab1:
        soil=d.melt(id_vars="HST",value_vars=["KAT1","KAT2","KAT"],var_name="Lapisan",value_name="KAT_m3_m3")
        soil["Lapisan"]=soil["Lapisan"].map({"KAT1":"Lapisan 1 (0–50 cm)","KAT2":"Lapisan 2 (50–100 cm)","KAT":"Gabungan 0–100 cm"})
        fig=px.line(soil,x="HST",y="KAT_m3_m3",color="Lapisan",color_discrete_sequence=PALETTE,
                    labels={"KAT_m3_m3":"Kadar air (m³/m³)"})
        st.plotly_chart(chart_layout(fig,370),use_container_width=True)
        st.caption("KAT1 dan KAT2 adalah kadar air volumetrik tiap lapisan; KAT merupakan kadar air gabungan.")
        annual_graph = DATA / "grafik_KAT_CH" / f"KAT_curah_hujan_{selected_year}.png"
        if annual_graph.exists():
            st.markdown("**Grafik kadar air tanah dan curah hujan**")
            st.image(str(annual_graph), use_container_width=True)
    with tab2:
        ev=d.melt(id_vars="HST",value_vars=["ETa","ETc"],var_name="Komponen",value_name="mm_hari")
        fig=px.line(ev,x="HST",y="mm_hari",color="Komponen",markers=False,
                    color_discrete_map={"ETa":GREEN,"ETc":GOLD},labels={"mm_hari":"mm/hari"})
        st.plotly_chart(chart_layout(fig,370),use_container_width=True)
    with tab3:
        water=d[["CH","Intersepsi","Runoff","Infiltrasi","Ea","Ta","Perkolasi_L1_L2","Drainase"]].sum().reset_index()
        water.columns=["Komponen","Akumulasi_mm"]
        fig=px.bar(water,x="Komponen",y="Akumulasi_mm",color="Komponen",color_discrete_sequence=PALETTE,
                   labels={"Akumulasi_mm":"Akumulasi (mm)"})
        fig.update_layout(showlegend=False)
        st.plotly_chart(chart_layout(fig,370),use_container_width=True)
        st.dataframe(water.style.format({"Akumulasi_mm":"{:.2f}"}),use_container_width=True,hide_index=True)
    download_df(d, f"data_air_tanah_{selected_year}.csv")

# ---------------- YIELD ----------------
elif page == "Yield & Productivity":
    title_block("PRODUKTIVITAS", "Dari biomassa menuju hasil panen", "Lihat produktivitas biji dan kontribusi organ tanaman dalam simulasi.")
    if row is not None:
        a,b,c1,d1=st.columns(4)
        with a:kpi("Biji model",f"{fmt(row['Prod_model_biji_BK_ton_ha'])} ton/ha","basis bahan kering")
        with b:kpi("BPS",f"{fmt(row['Produktivitas_BPS_ton_ha'])} ton/ha","konversi dari kwintal/ha")
        with c1:kpi("LAI maksimum",fmt(row["LAI_maks"]),"m² daun/m² lahan")
        with d1:kpi("Selisih angka",f"{fmt(row['Selisih_model_vs_BPS_ton_ha'])} ton/ha","model BK dikurangi BPS")
    tab1,tab2=st.tabs(["Perbandingan tahunan","Komposisi biomassa"])
    with tab1:
        long=comparison.melt(id_vars="Tahun",value_vars=["Prod_model_biji_BK_ton_ha","Produktivitas_BPS_ton_ha"],
                             var_name="Sumber",value_name="Hasil_ton_ha")
        long["Sumber"]=long["Sumber"].map({"Prod_model_biji_BK_ton_ha":"Model (biji BK)","Produktivitas_BPS_ton_ha":"BPS"})
        fig=px.bar(long,x="Tahun",y="Hasil_ton_ha",color="Sumber",barmode="group",
                   color_discrete_map={"Model (biji BK)":GREEN,"BPS":GOLD},labels={"Hasil_ton_ha":"ton/ha"})
        st.plotly_chart(chart_layout(fig,380),use_container_width=True)
    with tab2:
        final=d.iloc[-1]
        organs=pd.DataFrame({"Organ":["Daun","Batang","Akar","Biji"],
                             "Biomassa_g_m2":[final["Daun"],final["Batang"],final["Akar"],final["Biji"]]})
        fig=px.pie(organs,names="Organ",values="Biomassa_g_m2",hole=.58,color_discrete_sequence=PALETTE)
        fig.update_traces(textposition="inside",textinfo="label+percent")
        st.plotly_chart(chart_layout(fig,380),use_container_width=True)
        st.dataframe(organs,use_container_width=True,hide_index=True)
    download_df(comparison,"produktivitas_model_vs_BPS.csv")

# ---------------- MODEL PERFORMANCE ----------------
elif page == "Model Performance":
    title_block("KUALITAS SIMULASI", "Bagaimana hasil model diperiksa?", "Halaman edukasi untuk memahami proses penyesuaian dan pengujian model pertumbuhan jagung.")
    st.markdown("""
    **Kalibrasi** adalah proses menyesuaikan parameter model menggunakan data pada periode tertentu.

    **Validasi** adalah pemeriksaan model menggunakan data pada periode berbeda yang tidak dipakai saat kalibrasi.

    Pada simulasi ini, data 2015–2017 digunakan untuk kalibrasi dan data 2018–2019 untuk validasi. Hasil model merupakan alat bantu untuk memahami hubungan cuaca, air tanah, pertumbuhan, dan hasil jagung—bukan jaminan hasil panen di lahan.
    """)
    result_dir = DATA / "hasil_satu_RUE"
    def read_r_output(name):
        f = result_dir / name
        if not f.exists():
            return pd.DataFrame()
        return pd.read_csv(f, sep=";", decimal=",", encoding="utf-8-sig")
    fresh_params = read_r_output("parameter_terkalibrasi.csv")
    fresh_year = read_r_output("hasil_per_tahun.csv")
    fresh_stats = read_r_output("statistik_kalibrasi_validasi.csv")
    fresh_sens = read_r_output("sensitivitas_kadar_air.csv")
    fresh_morph = read_r_output("pemeriksaan_LAI_proporsi.csv")
    if not fresh_params.empty:
        pcal = fresh_params.iloc[0]
        a,b,c1 = st.columns(3)
        with a: kpi("RUE hasil kalibrasi", fmt(pcal.get("RUE_kalibrasi", np.nan), 3), "g/MJ")
        with b: kpi("Periode kalibrasi", "2015–2017", "data untuk penyesuaian model")
        with c1: kpi("Periode validasi", "2018–2019", "data untuk pengujian model")
        t1,t2,t3 = st.tabs(["Hasil per tahun", "Statistik evaluasi", "Sensitivitas & pertumbuhan"])
        with t1:
            if not fresh_year.empty:
                st.dataframe(fresh_year, use_container_width=True, hide_index=True)
                download_df(fresh_year, "hasil_simulasi_per_tahun.csv")
        with t2:
            if not fresh_stats.empty:
                st.dataframe(fresh_stats, use_container_width=True, hide_index=True)
                download_df(fresh_stats, "evaluasi_model.csv")
        with t3:
            if not fresh_sens.empty:
                st.markdown("**Perubahan hasil pada asumsi kadar air tanah yang berbeda**")
                st.dataframe(fresh_sens, use_container_width=True, hide_index=True)
            if not fresh_morph.empty:
                st.markdown("**Pemeriksaan perkembangan tajuk dan bagian tanaman**")
                st.dataframe(fresh_morph, use_container_width=True, hide_index=True)
    else:
        st.info("Ringkasan evaluasi model belum tersedia pada paket data ini.")

# ---------------- INTERACTIVE SCENARIO ----------------
elif page == "Interactive Simulation":
    title_block("LAB SKENARIO", "Jalankan simulasi jagung baru", "Atur tanggal tanam, RUE, serta parameter air tanah untuk masing-masing lapisan 0–50 cm dan 50–100 cm, lalu jalankan model R.")
    climate_file = DATA / "Data_Meteorologi_Kab_Malang_2015_2019.csv"
    model_file = ROOT / "model" / "model_jagung.R"
    runner_file = ROOT / "model" / "run_simulation.R"
    rscript = shutil.which("Rscript") or shutil.which("Rscript.exe")

    st.markdown('<div class="info">Berbeda dari halaman diagnostik pra-hitung, formulir ini menjalankan ulang fungsi simulasi_jagung() pada script R untuk menghasilkan kurva dan ringkasan baru sesuai input yang dipilih.</div>', unsafe_allow_html=True)

    if not climate_file.exists():
        st.error("File meteorologi belum ditemukan di folder data/.")
    elif not model_file.exists() or not runner_file.exists():
        st.error("Script model atau runner R belum ditemukan di folder model/.")
    elif not rscript:
        st.info("Fitur menjalankan simulasi dengan parameter pilihan tersedia pada perangkat yang mendukung mesin perhitungan R. Grafik dan hasil simulasi historis tetap dapat dipelajari melalui halaman lainnya.")
    else:
        st.markdown("#### 1. Atur skenario")
        with st.form("scenario_form"):
            chosen_date = st.date_input(
                "Tanggal tanam",
                value=pd.Timestamp("2019-02-01").date(),
                min_value=pd.Timestamp("2015-01-01").date(),
                max_value=pd.Timestamp("2019-12-31").date(),
                help="Pilih tanggal dalam rentang data meteorologi 2015–2019. Pastikan sisa data cukup untuk mencapai kemasakan."
            )
            rue_input = st.number_input("RUE (g/MJ)", min_value=0.5, max_value=4.0, value=1.4308, step=0.05,
                                        help="RUE menggambarkan efisiensi tanaman mengubah energi radiasi menjadi biomassa.")
            st.markdown("#### Parameter lapisan tanah")
            layer1, layer2 = st.columns(2)
            with layer1:
                st.markdown("**Lapisan 1 · 0–50 cm**")
                kl1 = st.number_input("KL lapisan 1 (m³/m³)", 0.05, 0.70, 0.42, 0.01, key="kl1")
                tlp1 = st.number_input("TLP lapisan 1 (m³/m³)", 0.01, 0.60, 0.29, 0.01, key="tlp1")
                kat01 = st.number_input("KAT awal lapisan 1 (m³/m³)", 0.01, 0.70, 0.40, 0.01, key="kat01")
            with layer2:
                st.markdown("**Lapisan 2 · 50–100 cm**")
                kl2 = st.number_input("KL lapisan 2 (m³/m³)", 0.05, 0.70, 0.40, 0.01, key="kl2")
                tlp2 = st.number_input("TLP lapisan 2 (m³/m³)", 0.01, 0.60, 0.28, 0.01, key="tlp2")
                kat02 = st.number_input("KAT awal lapisan 2 (m³/m³)", 0.01, 0.70, 0.38, 0.01, key="kat02")
            submitted = st.form_submit_button("🌱 Jalankan simulasi baru", type="primary", use_container_width=True)

        if submitted:
            valid1 = tlp1 <= kat01 <= kl1
            valid2 = tlp2 <= kat02 <= kl2
            if not (valid1 and valid2):
                st.error("Periksa masing-masing lapisan: TLP1 ≤ KAT01 ≤ KL1 dan TLP2 ≤ KAT02 ≤ KL2.")
            else:
                out_file = DATA / "hasil_simulasi_interaktif.csv"
                command = [
                    rscript, str(runner_file), str(model_file), str(climate_file), str(out_file),
                    chosen_date.isoformat(), str(rue_input),
                    str(kl1), str(kl2), str(tlp1), str(tlp2),
                    str(kat01), str(kat02)
                ]
                with st.spinner("Model R sedang menghitung pertumbuhan jagung..."):
                    try:
                        proc = subprocess.run(command, capture_output=True, text=True, timeout=180)
                        if proc.returncode == 0 and out_file.exists():
                            st.session_state["interactive_output"] = str(out_file)
                            st.session_state["interactive_stdout"] = proc.stdout
                            st.success("Simulasi baru berhasil dijalankan.")
                        else:
                            st.error("Simulasi belum berhasil. Periksa pesan dari R di bawah.")
                            st.code((proc.stderr or proc.stdout or "Tidak ada pesan error."), language="text")
                    except subprocess.TimeoutExpired:
                        st.error("Simulasi melewati batas waktu 180 detik. Coba tanggal tanam lebih awal atau periksa script R.")
                    except Exception as exc:
                        st.error(f"Tidak dapat menjalankan Rscript: {exc}")

        output_path = st.session_state.get("interactive_output")
        if output_path and Path(output_path).exists():
            sim = pd.read_csv(output_path)
            sim["Tanggal"] = pd.to_datetime(sim["Tanggal"], errors="coerce")
            last = sim.iloc[-1]
            st.markdown("---")
            st.markdown("#### 2. Hasil simulasi terbaru")
            a,b,c1,d1=st.columns(4)
            with a:kpi("Produktivitas biji BK",f"{fmt(last['ProdBiji_tonBK_ha'])} ton/ha","hasil simulasi baru")
            with b:kpi("LAI maksimum",fmt(sim["LAI"].max()),"indeks luas daun")
            with c1:kpi("Lama pertumbuhan",f"{int(last['HST'])} HST","sampai matang")
            with d1:kpi("Hari cekaman",str(int((sim["WDF"]<0.99).sum())),"WDF < 0,99")
            tab1,tab2,tab3=st.tabs(["Pertumbuhan","Air tanah","Cuaca"])
            with tab1:
                growth=sim.melt(id_vars="HST",value_vars=["Daun","Batang","Akar","Biji"],var_name="Organ",value_name="Biomassa_g_m2")
                fig=px.area(growth,x="HST",y="Biomassa_g_m2",color="Organ",color_discrete_sequence=PALETTE,
                            labels={"Biomassa_g_m2":"Biomassa (g/m²)"})
                st.plotly_chart(chart_layout(fig,350),use_container_width=True)
                fig2=px.line(sim,x="HST",y="LAI",labels={"LAI":"Indeks luas daun"})
                st.plotly_chart(chart_layout(fig2,280),use_container_width=True)
            with tab2:
                soil=sim.melt(id_vars="HST",value_vars=["KAT1","KAT2","KAT"],var_name="Lapisan",value_name="KAT_m3_m3")
                fig=px.line(soil,x="HST",y="KAT_m3_m3",color="Lapisan",color_discrete_sequence=PALETTE,
                            labels={"KAT_m3_m3":"Kadar air (m³/m³)"})
                st.plotly_chart(chart_layout(fig,330),use_container_width=True)
                et=sim.melt(id_vars="HST",value_vars=["ETa","ETc"],var_name="Komponen",value_name="mm_hari")
                fig2=px.line(et,x="HST",y="mm_hari",color="Komponen",labels={"mm_hari":"mm/hari"})
                st.plotly_chart(chart_layout(fig2,300),use_container_width=True)
            with tab3:
                weather=sim.melt(id_vars="HST",value_vars=["Suhu","RH","CH","Radiasi"],var_name="Variabel",value_name="Nilai")
                fig=px.line(weather,x="HST",y="Nilai",color="Variabel",facet_row="Variabel")
                st.plotly_chart(chart_layout(fig,420),use_container_width=True)
            download_df(sim,"hasil_simulasi_jagung_interaktif.csv","Unduh hasil simulasi baru")

st.markdown("---")
st.caption("JAGUNGLAB · Simulasi dan edukasi pertumbuhan jagung")
