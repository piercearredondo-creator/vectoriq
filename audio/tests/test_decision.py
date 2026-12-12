"""Pruebas de la regla de ventanas (no necesitan librosa ni modelo)."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from audio_core import CLASSES, decide, quadrant  # noqa: E402

A, C, N = CLASSES  # aedes_aegypti, culex, background_noise


def probs(*rows):
    """Cada fila: (p_aedes, p_culex, p_ruido) de un bloque de 1 s."""
    return [list(r) for r in rows]


def test_aedes_fuerte_en_3_bloques_es_confirmed():
    r = decide(probs((0.9, 0.05, 0.05), (0.85, 0.1, 0.05), (0.8, 0.1, 0.1), (0.2, 0.1, 0.7)))
    assert r["species"] == A
    assert r["status"] == "confirmed"
    assert r["windows_matched"] == 3
    assert r["windows_total"] == 4


def test_aedes_en_un_solo_bloque_no_confirma():
    # gana aedes con confianza alta en 1 bloque y ruido en el resto -> gana ruido
    r = decide(probs((0.95, 0.0, 0.05), (0.1, 0.1, 0.8), (0.1, 0.1, 0.8), (0.1, 0.1, 0.8)))
    assert r["status"] == "rejected_noise"


def test_aedes_confianza_media_es_inconclusive():
    r = decide(probs((0.6, 0.3, 0.1), (0.55, 0.35, 0.1), (0.5, 0.4, 0.1), (0.6, 0.3, 0.1)))
    assert r["species"] == A
    assert r["status"] == "inconclusive"


def test_aedes_confianza_alta_pero_1_bloque_es_inconclusive():
    # empate 1-1-... : aedes gana por probabilidad media pero solo coincide 1 bloque
    r = decide(probs((0.99, 0.01, 0.0), (0.4, 0.6, 0.0)), min_windows=2)
    assert r["windows_matched"] == 1
    assert r["status"] == "inconclusive"


def test_gana_ruido_es_rejected_noise():
    r = decide(probs((0.1, 0.1, 0.8), (0.2, 0.1, 0.7), (0.1, 0.2, 0.7), (0.3, 0.1, 0.6)))
    assert r["species"] == N
    assert r["status"] == "rejected_noise"


def test_confianza_bajo_040_es_rejected_noise():
    r = decide(probs((0.38, 0.32, 0.30), (0.36, 0.34, 0.30), (0.37, 0.33, 0.30), (0.39, 0.31, 0.30)))
    assert r["species"] == A
    assert r["status"] == "rejected_noise"


def test_culex_fuerte_no_es_confirmed():
    r = decide(probs((0.05, 0.9, 0.05), (0.05, 0.85, 0.1), (0.1, 0.8, 0.1), (0.1, 0.8, 0.1)))
    assert r["species"] == C
    assert r["status"] == "non_target"


def test_cuadrante_redondea_a_3_decimales():
    assert quadrant(-12.00544, -77.00781) == (-12.005, -77.008)
