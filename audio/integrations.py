"""Conexiones del detector con GCP: token de Firebase, recomendación con Gemini/Gemma y almacenamiento.

Cada pieza recibe sus dependencias (verificador, llamadores del modelo, cliente de Firestore)
para poder probarla sin red. Las librerías de Google se importan solo al usarse.
"""
from __future__ import annotations

import json
import logging
import os
import urllib.request
from collections import defaultdict
from pathlib import Path
from typing import Callable, Iterable

log = logging.getLogger("audio_service")

PROJECT = os.getenv("GOOGLE_CLOUD_PROJECT", "")
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-3.5-flash-lite")  # probado 12 dic: ~3 s; 2.5-flash ya no existe
GEMMA_MODEL = os.getenv("GEMMA_MODEL", "google/gemma-4-26b-a4b-it-maas")  # [confirmar] prefijo del endpoint
LLM_TIMEOUT_S = float(os.getenv("LLM_TIMEOUT_S", "15"))
COLLECTION = "detecciones_acusticas"


# ---------- CORS: orígenes del panel web ----------

# Panel en Firebase Hosting y localhost (cualquier puerto) para desarrollo. Solo se usa en GET.
CORS_ORIGIN_REGEX = os.getenv(
    "CORS_ORIGIN_REGEX",
    r"https://gdp-event-rhgdh4\.(web\.app|firebaseapp\.com)|http://localhost(:\d+)?",
)


def cors_origin_allowed(origin: str) -> bool:
    import re
    return re.fullmatch(CORS_ORIGIN_REGEX, origin or "") is not None


# ---------- token de Firebase ----------

class AuthError(Exception):
    pass


def bearer_token(header: str | None) -> str:
    if not header or not header.startswith("Bearer ") or not header[7:].strip():
        raise AuthError("Falta 'Authorization: Bearer <token de Firebase>'")
    return header[7:].strip()


_firebase_ready = False


def firebase_verifier(token: str) -> dict:
    """Verifica el ID token con firebase_admin (credenciales por defecto en Cloud Run)."""
    global _firebase_ready
    import firebase_admin
    from firebase_admin import auth

    if not _firebase_ready:
        if not firebase_admin._apps:
            firebase_admin.initialize_app()
        _firebase_ready = True
    return auth.verify_id_token(token)


def verify_user(header: str | None, verifier: Callable[[str], dict] = firebase_verifier) -> str:
    token = bearer_token(header)
    try:
        return verifier(token)["uid"]
    except Exception as e:
        raise AuthError(f"Token de Firebase inválido: {e}") from e


# ---------- recomendación ----------

FIXED_ADVICE = {
    "confirmed": ("Se detectó zumbido compatible con Aedes aegypti, el mosquito del dengue. "
                  "Revisa hoy recipientes con agua cerca: tapa tanques y baldes, voltea los que no uses, "
                  "cambia el agua de floreros y bebederos y cepilla sus paredes. Usa repelente."),
    "inconclusive": ("No se pudo confirmar el tipo de mosquito. Graba de nuevo más cerca del zumbido y en "
                     "silencio. Igual revisa recipientes con agua: tapa, voltea, cambia el agua y cepilla."),
    "non_target": ("El zumbido se parece más a un Culex (zancudo común), que no transmite dengue. "
                   "Igual elimina el agua estancada cerca de tu casa."),
    "rejected_noise": ("No se detectó zumbido de mosquito; se escuchó sobre todo ruido. "
                       "Intenta en un lugar más silencioso y acerca el celular al mosquito."),
}


def build_prompt(det: dict, risk_level: str | None) -> str:
    risk = f"El semáforo de dengue del distrito esta semana es {risk_level}." if risk_level else ""
    return (
        "Eres un asistente de salud pública en Lima, Perú. Escribe en español sencillo, máximo 4 frases, "
        "solo acciones del hogar recomendadas por MINSA y OPS (tapar, voltear, cambiar el agua, cepillar, "
        "botar, repelente, mosquiteros). No hagas ningún diagnóstico de personas ni menciones medicamentos; "
        "si alguien tiene fiebre, que acuda al establecimiento de salud.\n"
        f"Resultado del detector acústico: especie={det['species']}, estado={det['status']}, "
        f"confianza={det['confidence']}, bloques coincidentes={det['windows_matched']}/{det['windows_total']}. "
        f"Distrito: {det['district']}. {risk}\n"
        "Explica qué significa el resultado y qué hacer hoy."
    )


def gemini_caller(prompt: str) -> str:
    from google import genai
    from google.genai import types

    client = genai.Client(vertexai=True, project=PROJECT or None, location="global",
                          http_options=types.HttpOptions(timeout=int(LLM_TIMEOUT_S * 1000)))
    resp = client.models.generate_content(
        model=GEMINI_MODEL, contents=prompt,
        config=types.GenerateContentConfig(temperature=0.3, max_output_tokens=300),
    )
    return resp.text or ""


def gemma_caller(prompt: str) -> str:
    """Gemma 4 serverless (MaaS) por el endpoint compatible con OpenAI de Vertex AI."""
    import google.auth
    import google.auth.transport.requests

    creds, project = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
    creds.refresh(google.auth.transport.requests.Request())
    url = (f"https://aiplatform.googleapis.com/v1/projects/{PROJECT or project}"
           "/locations/global/endpoints/openapi/chat/completions")
    body = {"model": GEMMA_MODEL, "messages": [{"role": "user", "content": prompt}], "max_tokens": 300}
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json",
                                          "Authorization": f"Bearer {creds.token}"})
    with urllib.request.urlopen(req, timeout=LLM_TIMEOUT_S) as r:
        return json.load(r)["choices"][0]["message"]["content"]


DEFAULT_CALLERS = [("gemini", gemini_caller), ("gemma", gemma_caller)]


def advise(det: dict, risk_level: str | None,
           callers: Iterable[tuple[str, Callable[[str], str]]] = DEFAULT_CALLERS) -> dict:
    """Gemini primero, Gemma si falla, texto fijo si fallan los dos. El ruido no gasta llamadas."""
    if det["status"] == "rejected_noise":
        return {"text": FIXED_ADVICE["rejected_noise"], "model": "fijo"}
    prompt = build_prompt(det, risk_level)
    for name, call in callers:
        try:
            text = (call(prompt) or "").strip()
            if text:
                return {"text": text, "model": name}
            log.warning("%s devolvió texto vacío", name)
        except Exception as e:
            log.warning("%s falló: %s", name, e)
    return {"text": FIXED_ADVICE[det["status"]], "model": "fijo"}


# ---------- modelo desde Cloud Storage ----------

def gcs_download(bucket: str, blob: str, destino: Path) -> None:
    from google.cloud import storage

    storage.Client(project=PROJECT or None).bucket(bucket).blob(blob).download_to_filename(str(destino))


def resolve_model_path(gcs_uri: str, local: Path, cache_dir: Path,
                       downloader: Callable[[str, str, Path], None] = gcs_download) -> Path:
    """Con MODEL_GCS_URI=gs://bucket/ruta.joblib baja el modelo a cache_dir y usa esa copia.
    Sin URI, con URI inválida o si la descarga falla, usa el modelo local (MODEL_PATH)."""
    local = Path(local)
    if not gcs_uri:
        return local
    bucket, _, blob = gcs_uri.removeprefix("gs://").partition("/")
    if not gcs_uri.startswith("gs://") or not bucket or not blob:
        log.warning("MODEL_GCS_URI inválida (%s): uso %s", gcs_uri, local)
        return local
    destino = Path(cache_dir) / Path(blob).name
    try:
        destino.parent.mkdir(parents=True, exist_ok=True)
        downloader(bucket, blob, destino)
        log.info("Modelo bajado de %s", gcs_uri)
        return destino
    except Exception as e:
        log.warning("No se pudo bajar %s (%s): uso %s", gcs_uri, e, local)
        return local


# ---------- almacenamiento ----------

def _is_confirmed_aedes(d: dict) -> bool:
    return d.get("species") == "aedes_aegypti" and d.get("status") == "confirmed"


class JsonlStore:
    """Para pruebas locales. En Cloud Run el disco se borra al reiniciar: usar FirestoreStore."""

    def __init__(self, path: Path):
        self.path = Path(path)

    def add(self, det: dict) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(det, ensure_ascii=False) + "\n")

    def confirmed_aedes(self) -> list[dict]:
        if not self.path.exists():
            return []
        rows = (json.loads(l) for l in self.path.read_text(encoding="utf-8").splitlines() if l.strip())
        return [d for d in rows if _is_confirmed_aedes(d)]


class FirestoreStore:
    def __init__(self, client=None, collection: str = COLLECTION):
        if client is None:
            from google.cloud import firestore
            client = firestore.Client(project=PROJECT or None)
        self.client = client
        self.collection = collection

    def add(self, det: dict) -> None:
        self.client.collection(self.collection).document(det["detection_id"]).set(det)

    def confirmed_aedes(self) -> list[dict]:
        # filtra en Python: para el volumen del MVP no hace falta un índice compuesto
        docs = (s.to_dict() for s in self.client.collection(self.collection).stream())
        return [d for d in docs if _is_confirmed_aedes(d)]


def make_store():
    if os.getenv("STORE", "jsonl") == "firestore":
        return FirestoreStore()
    return JsonlStore(Path(os.getenv("DETECTIONS_LOG", "data/detections.jsonl")))


# ---------- mapa ----------

def aggregate_quadrants(dets: Iterable[dict]) -> list[dict]:
    """Cuenta detecciones por cuadrante (lat/lng a 3 decimales, ~110 m)."""
    cells: dict[tuple[float, float], dict] = defaultdict(lambda: {"count": 0, "last_seen": "", "district": ""})
    for d in dets:
        c = cells[(round(d["lat"], 3), round(d["lng"], 3))]
        c["count"] += 1
        c["district"] = d["district"]
        c["last_seen"] = max(c["last_seen"], d["timestamp"])
    return [{"lat": k[0], "lng": k[1], **v} for k, v in sorted(cells.items())]
