"""Copia audios de HumBugDB a data/<clase>/ según su metadata.

HumBugDB (Zenodo, CC BY 4.0 [confirmar]) trae los WAV en zips y la metadata en el repo
github.com/HumBug-Mosquito/HumBugDB (data/metadata/*.csv). Antes de correr, revisa en el CSV
los nombres de columnas y los valores de especie; aquí se usan:
    id, sound_type ('mosquito' | 'background' | 'audio'), species (texto libre)

Uso:
    python prepare_humbugdb.py --meta neurips_2021_zenodo_0_0_1.csv --audio carpeta_wavs --out data --limit 300
"""
from __future__ import annotations

import argparse
import csv
import shutil
from collections import Counter
from pathlib import Path


def label_for(row: dict) -> str | None:
    sound = (row.get("sound_type") or "").strip().lower()
    species = (row.get("species") or "").strip().lower()
    if sound == "background":
        return "background_noise"
    if sound == "mosquito" and "aegypti" in species:
        return "aedes_aegypti"
    if sound == "mosquito" and "culex" in species:
        return "culex"
    return None  # otras especies (Anopheles, etc.) no se usan


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--meta", type=Path, required=True)
    ap.add_argument("--audio", type=Path, required=True, help="carpeta con <id>.wav")
    ap.add_argument("--out", type=Path, default=Path("data"))
    ap.add_argument("--limit", type=int, default=300, help="máximo de archivos por clase")
    args = ap.parse_args()

    copied, missing = Counter(), 0
    with args.meta.open(encoding="utf-8", newline="") as fh:
        for row in csv.DictReader(fh):
            label = label_for(row)
            if label is None or copied[label] >= args.limit:
                continue
            src = args.audio / f"{row['id']}.wav"
            if not src.exists():
                missing += 1
                continue
            dst = args.out / label / f"humbug_{row['id']}.wav"
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
            copied[label] += 1

    for label in ("aedes_aegypti", "culex", "background_noise"):
        print(f"{label:17s} {copied[label]}")
    print(f"sin archivo local: {missing}")
    print("Agrega también ruido grabado en Lima (calle, casa, TV) en data/background_noise/.")


if __name__ == "__main__":
    main()
