"""Pruebas de token, recomendación con Gemini/Gemma y almacenamiento, con dobles (sin red ni GCP)."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import integrations as it  # noqa: E402

DET = {
    "detection_id": "det_20261212_094512_a1b2", "lat": -12.0054, "lng": -77.0078,
    "district": "San Juan de Lurigancho", "ubigeo": "150132", "species": "aedes_aegypti",
    "confidence": 0.87, "status": "confirmed", "windows_matched": 3, "windows_total": 4,
    "timestamp": "2026-12-12T14:45:12-05:00",
}


# ---------- token ----------

def test_bearer_token_valido():
    assert it.bearer_token("Bearer abc.def") == "abc.def"


@pytest.mark.parametrize("header", [None, "", "abc", "Basic abc", "Bearer "])
def test_bearer_token_invalido(header):
    with pytest.raises(it.AuthError):
        it.bearer_token(header)


def test_verify_user_devuelve_uid():
    assert it.verify_user("Bearer t1", verifier=lambda t: {"uid": "u-" + t}) == "u-t1"


def test_verify_user_token_rechazado():
    def bad(_):
        raise ValueError("expirado")
    with pytest.raises(it.AuthError):
        it.verify_user("Bearer t1", verifier=bad)


# ---------- recomendación ----------

def test_prompt_lleva_contexto_y_limites():
    p = it.build_prompt(DET, risk_level="naranja")
    assert "aedes_aegypti" in p and "San Juan de Lurigancho" in p and "naranja" in p
    assert "diagnóstico" in p  # le prohíbe diagnosticar personas


def test_advise_usa_respaldo_si_gemini_falla():
    def gemini(_):
        raise TimeoutError
    out = it.advise(DET, "naranja", callers=[("gemini", gemini), ("gemma", lambda p: "Tapa el tanque.")])
    assert out == {"text": "Tapa el tanque.", "model": "gemma"}


def test_advise_texto_fijo_si_todos_fallan():
    def boom(_):
        raise RuntimeError
    out = it.advise(DET, None, callers=[("gemini", boom), ("gemma", boom)])
    assert out["model"] == "fijo"
    assert out["text"] == it.FIXED_ADVICE["confirmed"]


def test_advise_ruido_no_llama_al_modelo():
    called = []
    out = it.advise(dict(DET, species="background_noise", status="rejected_noise"), None,
                    callers=[("gemini", lambda p: called.append(p) or "x")])
    assert called == []
    assert out == {"text": it.FIXED_ADVICE["rejected_noise"], "model": "fijo"}


def test_advise_respuesta_vacia_cuenta_como_fallo():
    out = it.advise(DET, None, callers=[("gemini", lambda p: "  "), ("gemma", lambda p: "Voltea el balde.")])
    assert out["model"] == "gemma"


# ---------- almacenamiento y mapa ----------

def test_jsonl_store_guarda_y_filtra_confirmados(tmp_path):
    store = it.JsonlStore(tmp_path / "det.jsonl")
    store.add(DET)
    store.add(dict(DET, detection_id="det_2", status="inconclusive"))
    store.add(dict(DET, detection_id="det_3", species="culex", status="non_target"))
    assert [d["detection_id"] for d in store.confirmed_aedes()] == [DET["detection_id"]]


class FakeFirestore:
    """Imita lo mínimo de google.cloud.firestore.Client."""
    def __init__(self):
        self.docs = {}

    def collection(self, name):
        fs = self

        class Col:
            def document(self, doc_id):
                class Doc:
                    def set(self, data):
                        fs.docs[(name, doc_id)] = data
                return Doc()

            def stream(self):
                class Snap:
                    def __init__(self, d):
                        self._d = d

                    def to_dict(self):
                        return self._d
                return [Snap(d) for (n, _), d in fs.docs.items() if n == name]
        return Col()


def test_firestore_store_usa_coleccion_y_id():
    fake = FakeFirestore()
    store = it.FirestoreStore(client=fake)
    store.add(DET)
    store.add(dict(DET, detection_id="det_2", status="rejected_noise", species="background_noise"))
    assert fake.docs[("detecciones_acusticas", DET["detection_id"])] == DET
    assert [d["detection_id"] for d in store.confirmed_aedes()] == [DET["detection_id"]]


def test_cuadrantes_agrupa_a_3_decimales():
    dets = [DET, dict(DET, detection_id="b", lat=-12.00541, lng=-77.00779, timestamp="2026-12-12T15:00:00-05:00"),
            dict(DET, detection_id="c", lat=-12.1, lng=-77.0)]
    cells = it.aggregate_quadrants(dets)
    assert cells[0] == {"lat": -12.1, "lng": -77.0, "count": 1,
                        "last_seen": DET["timestamp"], "district": "San Juan de Lurigancho"}
    assert cells[1]["count"] == 2 and cells[1]["last_seen"] == "2026-12-12T15:00:00-05:00"
