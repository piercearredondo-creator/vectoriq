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
# el panel web (navegador) solo lee /api/v1/map/quadrants; la APK no necesita CORS
app.add_middleware(CORSMiddleware, allow_origin_regex=it.CORS_ORIGIN_REGEX, allow_methods=["GET"])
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


def get_model() -> dict:
    global _bundle
    if _bundle is None:
        path = it.resolve_model_path(MODEL_GCS_URI, MODEL_PATH, MODEL_CACHE_DIR)
        if not path.exists():
            raise HTTPException(503, f"No hay modelo en {path}. Corre train_audio.py o define MODEL_GCS_URI.")
        _bundle = joblib.load(path)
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
