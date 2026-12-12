"""Entrenamiento rápido del detector acústico (CPU).

Estructura esperada:
    data/aedes_aegypti/*.wav
    data/culex/*.wav
    data/background_noise/*.wav   (ruido real: calle, casa, TV, ventilador...)

Uso:
    python train_audio.py --data data --out models/audio_rf.joblib
    python train_audio.py --model lgbm          # si lightgbm está instalado
"""
from __future__ import annotations

import argparse
import time
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import classification_report, confusion_matrix
from sklearn.model_selection import GroupShuffleSplit

import audio_core as ac

AUDIO_EXT = {".wav", ".flac", ".webm", ".ogg", ".m4a", ".mp3"}


def file_blocks(path: Path, max_blocks: int) -> list[np.ndarray]:
    """Todos los bloques de 1 s de un archivo (filtrado), hasta max_blocks para no sesgar por audios largos."""
    y = ac.bandpass(ac.load_audio(path))
    blocks = ac.windows(y)
    if not blocks:  # archivo de menos de 1 s: se rellena
        blocks = ac.windows(ac.fit_clip(y, seconds=ac.WINDOW_SECONDS))
    return blocks[:max_blocks]


def build_dataset(data_dir: Path, max_blocks: int):
    X, y, groups = [], [], []
    for label in ac.CLASSES:
        files = sorted(p for p in (data_dir / label).glob("*") if p.suffix.lower() in AUDIO_EXT)
        if not files:
            raise SystemExit(f"Falta la clase '{label}' en {data_dir / label}: se entrena siempre con las 3 clases.")
        for f in files:
            try:
                for b in file_blocks(f, max_blocks):
                    X.append(ac.features(b))
                    y.append(label)
                    groups.append(str(f))
            except Exception as e:  # un archivo roto no detiene el entrenamiento
                print(f"  omitido {f.name}: {e}")
        print(f"{label:17s} {len(files):5d} archivos")
    return np.vstack(X), np.array(y), np.array(groups)


def make_model(kind: str, seed: int):
    if kind == "lgbm":
        from lightgbm import LGBMClassifier
        return LGBMClassifier(n_estimators=300, learning_rate=0.05, num_leaves=31,
                              class_weight="balanced", random_state=seed, verbose=-1)
    return RandomForestClassifier(n_estimators=300, min_samples_leaf=2, class_weight="balanced",
                                  n_jobs=-1, random_state=seed)


def train(data_dir: Path, out: Path, kind: str = "rf", test_size: float = 0.2,
          max_blocks: int = 30, seed: int = 42) -> dict:
    t0 = time.time()
    X, y, groups = build_dataset(data_dir, max_blocks)
    print(f"bloques de 1 s: {len(y)} · features: {X.shape[1]}")

    # separar por archivo para que bloques del mismo audio no estén en train y test
    split = GroupShuffleSplit(n_splits=1, test_size=test_size, random_state=seed)
    tr, te = next(split.split(X, y, groups))
    model = make_model(kind, seed).fit(X[tr], y[tr])
    pred = model.predict(X[te])
    report = classification_report(y[te], pred, labels=ac.CLASSES, zero_division=0)
    print("\nEvaluación por bloque (archivos no vistos):\n" + report)
    print("Matriz de confusión (filas = real, columnas = predicho):", ac.CLASSES)
    print(confusion_matrix(y[te], pred, labels=ac.CLASSES))

    final = make_model(kind, seed).fit(X, y)  # modelo final con todos los datos
    out.parent.mkdir(parents=True, exist_ok=True)
    joblib.dump({"model": final, "classes": ac.CLASSES, "kind": kind,
                 "config": {"sr": ac.SR, "band_hz": ac.BAND_HZ, "n_mfcc": ac.N_MFCC, "n_mels": ac.N_MELS}}, out)
    print(f"\nmodelo guardado en {out} ({time.time() - t0:.1f} s)")
    return {"report": report, "n_blocks": len(y)}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--data", type=Path, default=Path("data"))
    ap.add_argument("--out", type=Path, default=Path("models/audio_rf.joblib"))
    ap.add_argument("--model", choices=["rf", "lgbm"], default="rf")
    ap.add_argument("--test-size", type=float, default=0.2)
    ap.add_argument("--max-blocks", type=int, default=30, help="bloques de 1 s por archivo como máximo")
    args = ap.parse_args()
    train(args.data, args.out, args.model, args.test_size, args.max_blocks)


if __name__ == "__main__":
    main()
