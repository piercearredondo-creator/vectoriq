"""Servicio FastAPI del detector acústico.

Correr en local (sin GCP):
    set AUTH_DISABLED=1
    uvicorn audio_service:app --host 0.0.0.0 --port 8000

Endpoints:
    POST /api/v1/audio/classify        audio (~4 s) + lat/lng/distrito/ubigeo [+ risk_level] -> detección + recomendación
    POST /api/v1/detections/acoustic   guarda una detección (JSON exacto del contrato)
    GET  /api/v1/map/quadrants         cuadrantes con Aedes confirmado (para el mapa)
    GET  /health

Variables de entorno:
    MODEL_PATH       modelo entrenado (default models/audio_rf.joblib)
    MODEL_GCS_URI    opcional, gs://bucket/modelo/audio_rf.joblib: se baja al arrancar; si falla, usa MODEL_PATH
    STORE            jsonl (default, local) | firestore (Cloud Run)
    DETECTIONS_LOG   archivo JSONL si STORE=jsonl (default data/detections.jsonl)
    AUTH_DISABLED    1 = no pide token de Firebase (solo para pruebas locales)
    CORS_ORIGIN_REGEX  orígenes del panel web que pueden leer el mapa (default: Hosting + localhost)
    GOOGLE_CLOUD_PROJECT, GEMINI_MODEL, GEMMA_MODEL, LLM_TIMEOUT_S   ver integrations.py
"""
from __future__ import annotations

import logging
import os
import secrets
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Literal, Optional

import joblib
import numpy as np
from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field

import audio_core as ac
import integrations as it

LIMA_TZ = timezone(timedelta(hours=-5))  # Perú no tiene horario de verano
MAX_UPLOAD_BYTES = 5 * 1024 * 1024
MODEL_PATH = Path(os.getenv("MODEL_PATH", "models/audio_rf.joblib"))
MODEL_GCS_URI = os.getenv("MODEL_GCS_URI", "")
MODEL_CACHE_DIR = Path(tempfile.gettempdir()) / "vectoriq_model"
AUTH_DISABLED = os.getenv("AUTH_DISABLED") == "1"

log = logging.getLogger("audio_service")
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

app = FastAPI(title="VectorIQ · detector acústico", version="0.2.0")
# el panel web (navegador) lee /api/v1/map/quadrants y puede enviar audio a /api/v1/audio/classify
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=it.CORS_ORIGIN_REGEX,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)
_bundle: dict | None = None
store = it.make_store()
CALLERS = it.DEFAULT_CALLERS   # las pruebas lo reemplazan por dobles
VERIFIER = it.firebase_verifier


class Detection(BaseModel):
    detection_id: str
    lat: float = Field(ge=-90, le=90)
    lng: float = Field(ge=-180, le=180)
    district: str
    ubigeo: str = Field(pattern=r"^\d{6}$")
    species: Literal["aedes_aegypti", "culex", "background_noise"]
    confidence: float = Field(ge=0, le=1)
    status: Literal["confirmed", "inconclusive", "rejected_noise", "non_target"]
    windows_matched: int = Field(ge=0)
    windows_total: int = Field(ge=1)
    timestamp: str


class ClassifyResponse(Detection):
    advice: str
    advice_model: Literal["gemini", "gemma", "fijo"]


def current_user(authorization: Optional[str] = Header(default=None)) -> str:
    if AUTH_DISABLED:
        return "local"
    try:
        return it.verify_user(authorization, verifier=VERIFIER)
    except it.AuthError as e:
        raise HTTPException(401, str(e))


class QuantizedRFModel:
    """Random Forest cuantizado a 16 bits (.npz) con inferencia vectorizada en NumPy."""

    def __init__(self, path: Path):
        with np.load(path, allow_pickle=False) as d:
            self.classes_ = [str(c) for c in d["classes"]]
            self.roots = d["roots"]
            self.codebook = d["codebook"]
            self.codebook_offsets = d["codebook_offsets"]
            self.feature = d["feature"]
            self.threshold = d["threshold"]
            self.left = d["left"]
            self.right = d["right"]
            self.missing_left = d["missing_left"]
            self.votes = d["votes"]

    def predict_proba(self, X: np.ndarray) -> np.ndarray:
        X = np.asarray(X, dtype=np.float32)
        n_samples = X.shape[0]
        nodes = np.broadcast_to(self.roots, (n_samples, len(self.roots))).copy()
        row_grid = np.broadcast_to(np.arange(n_samples)[:, None], nodes.shape)
        while True:
            active = self.feature[nodes] != 255
            if not np.any(active):
                break
            n_act = nodes[active]
            f = self.feature[n_act]
            thr = self.codebook[self.codebook_offsets[f] + self.threshold[n_act]]
            val = X[row_grid[active], f]
            go_left = np.where(np.isnan(val), self.missing_left[n_act] != 0, val <= thr)
            nodes[active] = np.where(go_left, self.left[n_act], self.right[n_act])
        v = self.votes[nodes].astype(np.float64)
        return (v / v.sum(axis=-1, keepdims=True)).mean(axis=1)


def load_model_bundle(path: Path) -> dict:
    if path.suffix.lower() == ".npz":
        model = QuantizedRFModel(path)
        return {"model": model, "classes": model.classes_, "kind": "rf_q16"}
    return joblib.load(path)


def get_model() -> dict:
    global _bundle
    if _bundle is None:
        path = it.resolve_model_path(MODEL_GCS_URI, MODEL_PATH, MODEL_CACHE_DIR)
        if not path.exists():
            raise HTTPException(503, f"No hay modelo en {path}. Corre train_audio.py o define MODEL_GCS_URI.")
        _bundle = load_model_bundle(path)
    return _bundle


def classify_signal(y: np.ndarray) -> dict:
    """Audio crudo -> filtro -> 4 bloques -> probabilidades por bloque -> regla de ventanas."""
    model = get_model()["model"]
    X = np.vstack([ac.features(b) for b in ac.clip_blocks(y)])
    raw = model.predict_proba(X)
    order = [list(model.classes_).index(c) for c in ac.CLASSES]  # columnas en el orden de CLASSES
    return ac.decide(raw[:, order])


def new_detection_id(now: datetime) -> str:
    return f"det_{now:%Y%m%d_%H%M%S}_{secrets.token_hex(2)}"


def save(det: Detection) -> bool:
    """Guarda la detección y dice si dispara alerta en el mapa (solo Aedes confirmado)."""
    store.add(det.model_dump())
    alert = det.species == "aedes_aegypti" and det.status == "confirmed"
    if alert:
        log.info("ALERTA aedes confirmado %s cuadrante=%s %s",
                 det.detection_id, ac.quadrant(det.lat, det.lng), det.district)
    else:
        log.info("registro sin alerta %s species=%s status=%s conf=%.2f",
                 det.detection_id, det.species, det.status, det.confidence)
    return alert


@app.get("/health")
def health():
    return {"ok": True, "model": _bundle is not None or MODEL_PATH.exists(), "model_gcs": bool(MODEL_GCS_URI),
            "store": type(store).__name__, "auth": not AUTH_DISABLED}


@app.on_event("startup")
def _cargar_modelo():
    """Baja/carga el modelo al arrancar para que la primera grabación no espere; si no hay, /classify da 503."""
    try:
        get_model()
    except HTTPException as e:
        log.warning("Arranque sin modelo: %s", e.detail)


@app.post("/api/v1/audio/classify", response_model=ClassifyResponse)
async def classify(
    file: UploadFile = File(...),
    lat: float = Form(...),
    lng: float = Form(...),
    district: str = Form(...),
    ubigeo: str = Form(...),
    risk_level: Optional[str] = Form(default=None),
    uid: str = Depends(current_user),
):
    data = await file.read()
    if not data:
        raise HTTPException(400, "Audio vacío")
    if len(data) > MAX_UPLOAD_BYTES:
        raise HTTPException(413, "Audio de más de 5 MB; se esperan ~4 s")
    suffix = Path(file.filename or "clip.wav").suffix.lower() or ".wav"

    # el audio solo vive en una carpeta temporal: nunca se guarda
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / f"clip{suffix}"
        path.write_bytes(data)
        try:
            y = ac.load_audio(path)
        except Exception as e:
            raise HTTPException(415, f"No se pudo leer el audio ({suffix}): {e}")

    if len(y) < ac.SR * ac.WINDOW_SECONDS:
        raise HTTPException(422, "Audio de menos de 1 s")

    now = datetime.now(LIMA_TZ)
    det = Detection(detection_id=new_detection_id(now), lat=lat, lng=lng, district=district, ubigeo=ubigeo,
                    timestamp=now.isoformat(timespec="seconds"), **classify_signal(y))
    save(det)
    advice = it.advise(det.model_dump(), risk_level, callers=CALLERS)
    return ClassifyResponse(**det.model_dump(), advice=advice["text"], advice_model=advice["model"])


@app.post("/api/v1/detections/acoustic")
def detections_acoustic(det: Detection, uid: str = Depends(current_user)):
    return {"stored": True, "alert": save(det)}


@app.get("/api/v1/map/quadrants")
def map_quadrants():
    """Solo Aedes confirmado; lat/lng redondeados a 3 decimales."""
    return it.aggregate_quadrants(store.confirmed_aedes())


if AUTH_DISABLED:
    _LOCAL_TEST_HTML = """<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>VectorIQ · Prueba rápida de micrófono</title>
<style>
  :root { color-scheme: dark; font-family: system-ui, -apple-system, sans-serif; }
  body { max-width: 680px; margin: 28px auto; padding: 0 16px; background: #0f172a; color: #e2e8f0; }
  h1 { font-size: 1.35rem; margin: 0 0 6px; }
  .sub { color: #94a3b8; font-size: .9rem; margin: 0 0 20px; }
  .card { background: #1e293b; border: 1px solid #334155; border-radius: 12px; padding: 18px; margin-bottom: 16px; }
  .row { display: flex; gap: 10px; flex-wrap: wrap; align-items: center; }
  button { background: #2563eb; color: #fff; border: 0; border-radius: 10px; padding: 12px 18px; font-size: 1rem; font-weight: 600; cursor: pointer; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  button.rec { background: #dc2626; }
  input[type=file] { color: #cbd5e1; }
  .meter { height: 10px; background: #0f172a; border-radius: 99px; overflow: hidden; margin-top: 12px; }
  .meter > div { height: 100%; width: 0%; background: #22c55e; transition: width 60ms linear; }
  .badge { display: inline-block; padding: 4px 10px; border-radius: 99px; font-weight: 700; font-size: .85rem; text-transform: uppercase; }
  .confirmed { background: #dc2626; color: #fff; }
  .inconclusive { background: #d97706; color: #fff; }
  .non_target { background: #0284c7; color: #fff; }
  .rejected_noise { background: #475569; color: #f8fafc; }
  pre { background: #0f172a; padding: 12px; border-radius: 8px; overflow-x: auto; font-size: .82rem; color: #cbd5e1; }
  .hist-item { border-top: 1px solid #334155; padding: 10px 0; font-size: .9rem; }
  .hist-item:first-child { border-top: 0; }
</style>
</head>
<body>
  <h1>VectorIQ · Prueba local del modelo acústico</h1>
  <p class="sub">Graba 4 s con el micrófono de tu laptop (WAV 16 kHz mono) o sube un audio para probar <code>POST /api/v1/audio/classify</code>.</p>

  <div class="card">
    <div class="row">
      <button id="btnRec">🎙️ Grabar 4 s y clasificar</button>
      <label style="font-size:.9rem;color:#94a3b8;">o subir archivo: <input id="fileIn" type="file" accept="audio/*"></label>
    </div>
    <div class="meter"><div id="bar"></div></div>
    <p id="status" style="margin:10px 0 0;color:#94a3b8;font-size:.92rem;">Listo para grabar.</p>
    <audio id="player" controls style="width:100%;margin-top:10px;display:none;"></audio>
  </div>

  <div class="card" id="resCard" style="display:none;">
    <div class="row" style="justify-content:space-between;">
      <div><strong id="rSpecies" style="font-size:1.15rem;"></strong></div>
      <span id="rBadge" class="badge"></span>
    </div>
    <p id="rMeta" style="margin:8px 0;color:#cbd5e1;"></p>
    <p id="rAdvice" style="margin:8px 0 12px;color:#94a3b8;font-size:.92rem;"></p>
    <details><summary style="cursor:pointer;color:#94a3b8;font-size:.85rem;">Ver JSON completo</summary><pre id="rJson"></pre></details>
  </div>

  <div class="card" id="histCard" style="display:none;">
    <strong style="display:block;margin-bottom:8px;">Historial de pruebas</strong>
    <div id="hist"></div>
  </div>

<script>
const btnRec = document.getElementById('btnRec');
const fileIn = document.getElementById('fileIn');
const bar = document.getElementById('bar');
const statusEl = document.getElementById('status');
const player = document.getElementById('player');

function encodeWav(samples, sampleRate) {
  const buf = new ArrayBuffer(44 + samples.length * 2);
  const v = new DataView(buf);
  const w = (o, s) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
  w(0, 'RIFF'); v.setUint32(4, 36 + samples.length * 2, true); w(8, 'WAVE');
  w(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
  v.setUint32(24, sampleRate, true); v.setUint32(28, sampleRate * 2, true);
  v.setUint16(32, 2, true); v.setUint16(34, 16, true); w(36, 'data'); v.setUint32(40, samples.length * 2, true);
  let off = 44;
  for (let i = 0; i < samples.length; i++, off += 2) {
    const s = Math.max(-1, Math.min(1, samples[i]));
    v.setInt16(off, s < 0 ? s * 0x8000 : s * 0x7fff, true);
  }
  return new Blob([buf], { type: 'audio/wav' });
}

function downsample(buf, inRate, outRate) {
  if (inRate === outRate) return buf;
  const ratio = inRate / outRate;
  const out = new Float32Array(Math.round(buf.length / ratio));
  for (let i = 0; i < out.length; i++) out[i] = buf[Math.min(buf.length - 1, Math.round(i * ratio))];
  return out;
}

async function sendAudio(blob, filename) {
  statusEl.textContent = 'Clasificando...';
  const fd = new FormData();
  fd.append('file', blob, filename);
  fd.append('lat', '-12.0464');
  fd.append('lng', '-77.0428');
  fd.append('district', 'Lima');
  fd.append('ubigeo', '150101');
  const t0 = performance.now();
  const r = await fetch('/api/v1/audio/classify', { method: 'POST', body: fd });
  const ms = Math.round(performance.now() - t0);
  const data = await r.json();
  if (!r.ok) { statusEl.textContent = 'Error ' + r.status + ': ' + JSON.stringify(data); return; }

  statusEl.textContent = `Listo en ${ms} ms.`;
  document.getElementById('resCard').style.display = 'block';
  document.getElementById('rSpecies').textContent = data.species;
  const b = document.getElementById('rBadge');
  b.textContent = data.status; b.className = 'badge ' + data.status;
  document.getElementById('rMeta').textContent = `Confianza: ${(data.confidence * 100).toFixed(0)}% · Bloques: ${data.windows_matched}/${data.windows_total} · Tiempo: ${ms} ms`;
  document.getElementById('rAdvice').textContent = data.advice;
  document.getElementById('rJson').textContent = JSON.stringify(data, null, 2);

  document.getElementById('histCard').style.display = 'block';
  const item = document.createElement('div');
  item.className = 'hist-item';
  item.innerHTML = `<span class="badge ${data.status}">${data.status}</span> <strong>${data.species}</strong> (${(data.confidence*100).toFixed(0)}%, ${data.windows_matched}/${data.windows_total}) · <span style="color:#94a3b8">${filename} · ${ms} ms</span>`;
  document.getElementById('hist').prepend(item);
}

btnRec.onclick = async () => {
  try {
    btnRec.disabled = true; btnRec.classList.add('rec');
    const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
    const ctx = new (window.AudioContext || window.webkitAudioContext)();
    const src = ctx.createMediaStreamSource(stream);
    const proc = ctx.createScriptProcessor(4096, 1, 1);
    const chunks = [];
    proc.onaudioprocess = e => {
      const ch = e.inputBuffer.getChannelData(0);
      chunks.push(new Float32Array(ch));
      let sum = 0; for (let i = 0; i < ch.length; i++) sum += ch[i] * ch[i];
      bar.style.width = Math.min(100, Math.sqrt(sum / ch.length) * 350) + '%';
    };
    src.connect(proc); proc.connect(ctx.destination);

    for (let s = 4; s > 0; s--) {
      btnRec.textContent = `🔴 Grabando... ${s} s`;
      statusEl.textContent = `Acercá el sonido al micrófono (${s} s)...`;
      await new Promise(r => setTimeout(r, 1000));
    }
    proc.disconnect(); src.disconnect(); stream.getTracks().forEach(t => t.stop());
    bar.style.width = '0%';
    const total = chunks.reduce((a, c) => a + c.length, 0);
    const merged = new Float32Array(total);
    let pos = 0; for (const c of chunks) { merged.set(c, pos); pos += c.length; }
    const wav = encodeWav(downsample(merged, ctx.sampleRate, 16000), 16000);
    await ctx.close();
    player.src = URL.createObjectURL(wav); player.style.display = 'block';
    await sendAudio(wav, 'mic_4s.wav');
  } catch (e) {
    statusEl.textContent = 'No se pudo acceder al micrófono: ' + e.message;
  } finally {
    btnRec.disabled = false; btnRec.classList.remove('rec'); btnRec.textContent = '🎙️ Grabar 4 s y clasificar';
  }
};

fileIn.onchange = async () => {
  const f = fileIn.files[0];
  if (!f) return;
  player.src = URL.createObjectURL(f); player.style.display = 'block';
  await sendAudio(f, f.name);
  fileIn.value = '';
};
</script>
</body>
</html>"""

    @app.get("/test", response_class=HTMLResponse, include_in_schema=False)
    def local_test_page():
        return _LOCAL_TEST_HTML
