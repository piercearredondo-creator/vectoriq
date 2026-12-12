"""Núcleo del detector acústico: carga, filtro, ventanas, features y regla de decisión.

Lo comparten train_audio.py y audio_service.py para que entrenamiento y servicio
procesen el audio exactamente igual.
"""
from __future__ import annotations

import shutil
import subprocess
import tempfile
from collections import Counter
from pathlib import Path

import numpy as np

CLASSES = ["aedes_aegypti", "culex", "background_noise"]
SR = 8000            # 8 kHz alcanza: la banda útil termina en 1500 Hz
CLIP_SECONDS = 4.0
WINDOW_SECONDS = 1.0
BAND_HZ = (250.0, 1500.0)
N_MFCC = 20
N_MELS = 32
N_FFT = 1024         # ~7.8 Hz por bin a 8 kHz
HOP = 256

CONFIRM_MIN = 0.75
INCONCLUSIVE_MIN = 0.40
MIN_WINDOWS = 2


# ---------- audio ----------

def load_audio(path: str | Path, sr: int = SR) -> np.ndarray:
    """Lee WAV/FLAC con soundfile; WEBM/OGG/M4A/MP3 pasan antes por ffmpeg."""
    import librosa

    path = Path(path)
    if path.suffix.lower() in {".wav", ".flac"}:
        y, _ = librosa.load(path, sr=sr, mono=True)
        return y
    if shutil.which("ffmpeg") is None:
        raise RuntimeError(f"{path.suffix} necesita ffmpeg en el PATH")
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "clip.wav"
        subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-y", "-i", str(path), "-ac", "1", "-ar", str(sr), str(wav)],
            check=True,
        )
        y, _ = librosa.load(wav, sr=sr, mono=True)
    return y


def bandpass(y: np.ndarray, sr: int = SR, band: tuple[float, float] = BAND_HZ) -> np.ndarray:
    """Butterworth orden 4, fase cero: deja el aleteo y sus armónicos."""
    from scipy.signal import butter, sosfiltfilt

    sos = butter(4, band, btype="bandpass", fs=sr, output="sos")
    return sosfiltfilt(sos, y).astype(np.float32)


def fit_clip(y: np.ndarray, sr: int = SR, seconds: float = CLIP_SECONDS) -> np.ndarray:
    """Recorta o rellena con ceros a la duración exacta del clip."""
    n = int(sr * seconds)
    return y[:n] if len(y) >= n else np.pad(y, (0, n - len(y)))


def windows(y: np.ndarray, sr: int = SR, seconds: float = WINDOW_SECONDS) -> list[np.ndarray]:
    """Bloques consecutivos de 1 s; descarta el resto incompleto."""
    n = int(sr * seconds)
    return [y[i:i + n] for i in range(0, len(y) - n + 1, n)]


def features(block: np.ndarray, sr: int = SR) -> np.ndarray:
    """MFCC + Mel en la banda 250–1500 Hz: media y desviación de cada coeficiente (104 valores)."""
    import librosa

    fmin, fmax = BAND_HZ
    mel = librosa.feature.melspectrogram(
        y=block, sr=sr, n_fft=N_FFT, hop_length=HOP, n_mels=N_MELS, fmin=fmin, fmax=fmax
    )
    log_mel = librosa.power_to_db(mel + 1e-10)
    mfcc = librosa.feature.mfcc(S=log_mel, n_mfcc=N_MFCC)
    return np.concatenate([mfcc.mean(1), mfcc.std(1), log_mel.mean(1), log_mel.std(1)]).astype(np.float32)


def clip_blocks(y: np.ndarray, sr: int = SR) -> list[np.ndarray]:
    """Clip del micrófono -> filtro -> 4 s -> 4 bloques de 1 s."""
    return windows(fit_clip(bandpass(y, sr), sr), sr)


# ---------- decisión ----------

def decide(block_probs, classes=CLASSES, confirm_min=CONFIRM_MIN,
           inconclusive_min=INCONCLUSIVE_MIN, min_windows=MIN_WINDOWS) -> dict:
    """Regla de ventanas deslizantes sobre las probabilidades de cada bloque.

    - species: la clase que gana más bloques (empate: mayor probabilidad media).
    - confidence: probabilidad media de esa clase en los bloques que ganó.
    - confirmed: solo aedes, confianza >= 0.75 y >= 2 bloques coincidentes.
    - rejected_noise: gana el ruido o la confianza queda bajo 0.40.
    - non_target: culex con confianza >= 0.75 (se registra, no alerta).
    - inconclusive: el resto.
    """
    p = np.asarray(block_probs, dtype=float)
    winners = p.argmax(axis=1)
    votes = Counter(winners.tolist())
    mean_p = p.mean(axis=0)
    best = max(votes, key=lambda k: (votes[k], mean_p[k]))
    matched = winners == best
    confidence = float(p[matched, best].mean())
    species = classes[best]
    n_matched = int(matched.sum())

    if species == "background_noise" or confidence < inconclusive_min:
        status = "rejected_noise"
    elif species == "aedes_aegypti" and confidence >= confirm_min and n_matched >= min_windows:
        status = "confirmed"
    elif species == "culex" and confidence >= confirm_min:
        status = "non_target"
    else:
        status = "inconclusive"

    return {
        "species": species,
        "confidence": round(confidence, 2),
        "status": status,
        "windows_matched": n_matched,
        "windows_total": int(len(p)),
    }


def quadrant(lat: float, lng: float) -> tuple[float, float]:
    """Cuadrante del mapa: lat/lng a 3 decimales (~110 m)."""
    return round(lat, 3), round(lng, 3)
