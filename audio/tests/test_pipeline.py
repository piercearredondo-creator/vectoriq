"""Prueba de punta a punta con audio sintético: entrena, levanta el servicio y clasifica.

No mide precisión real (el audio es inventado); comprueba que filtro, features,
modelo, regla y endpoints encajan. Se salta si faltan las librerías de audio.
"""
import importlib.util
import json
import sys
from pathlib import Path

import numpy as np
import pytest

for mod in ("librosa", "soundfile", "sklearn", "fastapi", "httpx"):
    if importlib.util.find_spec(mod) is None:
        pytest.skip(f"falta {mod}", allow_module_level=True)

import soundfile as sf  # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import audio_core as ac  # noqa: E402

SR = ac.SR
RNG = np.random.default_rng(0)


def hum(f0, seconds=4.0, noise=0.05):
    """Zumbido sintético: fundamental con leve vibrato + 2 armónicos + ruido."""
    t = np.arange(int(SR * seconds)) / SR
    f = f0 * (1 + 0.02 * np.sin(2 * np.pi * 3 * t))
    phase = 2 * np.pi * np.cumsum(f) / SR
    y = np.sin(phase) + 0.5 * np.sin(2 * phase) + 0.25 * np.sin(3 * phase)
    return (0.3 * y / np.abs(y).max() + noise * RNG.standard_normal(len(t))).astype(np.float32)


def street(seconds=4.0):
    """Ruido de fondo: banda ancha + zumbido grave de tráfico."""
    t = np.arange(int(SR * seconds)) / SR
    return (0.2 * RNG.standard_normal(len(t)) + 0.3 * np.sin(2 * np.pi * 60 * t)).astype(np.float32)


def test_bandpass_quita_grave_y_agudo():
    t = np.arange(SR * 2) / SR
    energy = lambda y: float(np.mean(ac.bandpass(y.astype(np.float32)) ** 2))  # noqa: E731
    assert energy(np.sin(2 * np.pi * 600 * t)) > 20 * energy(np.sin(2 * np.pi * 80 * t))
    assert energy(np.sin(2 * np.pi * 600 * t)) > 20 * energy(np.sin(2 * np.pi * 3000 * t))


def test_features_tamano_fijo():
    assert ac.features(hum(500, 1.0)).shape == (2 * ac.N_MFCC + 2 * ac.N_MELS,)


def test_entrena_y_clasifica_por_api(tmp_path, monkeypatch):
    data = tmp_path / "data"
    makers = {"aedes_aegypti": lambda: hum(RNG.uniform(480, 560)),
              "culex": lambda: hum(RNG.uniform(330, 380)),
              "background_noise": street}
    for label, make in makers.items():
        (data / label).mkdir(parents=True)
        for i in range(12):
            sf.write(data / label / f"{i}.wav", make(), SR)

    import train_audio
    model_path = tmp_path / "models" / "m.joblib"
    train_audio.train(data, model_path, "rf", test_size=0.25, max_blocks=4)
    assert model_path.exists()

    monkeypatch.setenv("MODEL_PATH", str(model_path))
    monkeypatch.setenv("DETECTIONS_LOG", str(tmp_path / "det.jsonl"))
    sys.modules.pop("audio_service", None)
    import audio_service
    from fastapi.testclient import TestClient

    audio_service.CALLERS = [("gemini", lambda prompt: "Tapa el tanque hoy.")]
    audio_service.VERIFIER = lambda token: {"uid": "u-" + token}
    client = TestClient(audio_service.app, headers={"Authorization": "Bearer t1"})
    form = {"lat": "-12.0054", "lng": "-77.0078", "district": "San Juan de Lurigancho", "ubigeo": "150132"}

    clip = tmp_path / "aedes.wav"
    sf.write(clip, hum(520), SR)
    r = client.post("/api/v1/audio/classify", data=form, files={"file": ("aedes.wav", clip.read_bytes(), "audio/wav")})
    assert r.status_code == 200, r.text
    det = r.json()
    assert det["species"] == "aedes_aegypti"
    assert det["status"] == "confirmed"
    assert det["windows_total"] == 4
    assert det["detection_id"].startswith("det_")
    assert det["timestamp"].endswith("-05:00")
    assert det["advice"] == "Tapa el tanque hoy." and det["advice_model"] == "gemini"

    sin_token = TestClient(audio_service.app)
    r = sin_token.post("/api/v1/audio/classify", data=form, files={"file": ("a.wav", clip.read_bytes(), "audio/wav")})
    assert r.status_code == 401

    noise = tmp_path / "ruido.wav"
    sf.write(noise, street(), SR)
    r = client.post("/api/v1/audio/classify", data=form, files={"file": ("ruido.wav", noise.read_bytes(), "audio/wav")})
    assert r.json()["status"] == "rejected_noise"
    assert r.json()["advice_model"] == "fijo"  # el ruido no gasta llamadas al modelo

    r = client.get("/api/v1/map/quadrants", headers={"Origin": "https://gdp-event-rhgdh4.web.app"})
    assert r.headers["access-control-allow-origin"] == "https://gdp-event-rhgdh4.web.app"
    r = client.get("/api/v1/map/quadrants", headers={"Origin": "https://otro.web.app"})
    assert "access-control-allow-origin" not in r.headers

    cells = client.get("/api/v1/map/quadrants").json()
    assert cells == [{"lat": -12.005, "lng": -77.008, "count": 1,
                      "last_seen": det["timestamp"], "district": "San Juan de Lurigancho"}]

    # el contrato exacto también se acepta por POST directo
    body = {k: v for k, v in det.items() if not k.startswith("advice")}
    body.update(detection_id="det_20261212_094512_a1b2", status="inconclusive")
    r = client.post("/api/v1/detections/acoustic", content=json.dumps(body), headers={"Content-Type": "application/json"})
    assert r.json() == {"stored": True, "alert": False}
