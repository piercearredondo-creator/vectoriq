import { VECTORIQ_CONFIG, SEMAFORO } from './config.js';

export function getHorizonForecast(distrito, horizon = 1) {
  const list = Array.isArray(distrito.horizontes) ? distrito.horizontes : [];
  return list.find((h) => h.h === horizon) || list[0] || { h: horizon, q10: 0, q50: 0, q90: 0, tasa_q50: 0, nivel: 'bajo' };
}

export function sortDistrictsForPriority(distritos, horizon = 1) {
  return [...distritos].sort((a, b) => {
    const fa = getHorizonForecast(a, horizon);
    const fb = getHorizonForecast(b, horizon);
    const pa = SEMAFORO[fa.nivel]?.priority || 0;
    const pb = SEMAFORO[fb.nivel]?.priority || 0;
    if (pb !== pa) return pb - pa;
    if (b.alerta_inundacion !== a.alerta_inundacion) return b.alerta_inundacion ? 1 : -1;
    if (fb.q50 !== fa.q50) return fb.q50 - fa.q50;
    return (b.reportes?.total || 0) - (a.reportes?.total || 0);
  });
}

/**
 * Replica exacta de `integrations.aggregate_quadrants()` para usar al migrar a Firestore (`detecciones_acusticas`).
 */
export function aggregateConfirmedAedesFromDocs(docs) {
  const { species, status, quadrantDecimals } = VECTORIQ_CONFIG.ACOUSTIC_FILTER;
  const cells = new Map();

  for (const d of docs) {
    if (d.species !== species || d.status !== status) continue;
    const lat = Number(Number(d.lat).toFixed(quadrantDecimals));
    const lng = Number(Number(d.lng).toFixed(quadrantDecimals));
    const key = `${lat}_${lng}`;
    if (!cells.has(key)) {
      cells.set(key, {
        quadrant_id: `q_${key}`,
        lat,
        lng,
        count: 0,
        last_seen: '',
        district: d.district || '',
        ubigeo: String(d.ubigeo || ''),
        sector: d.sector || 'Sector monitoreado',
        _confSum: 0,
      });
    }
    const cell = cells.get(key);
    cell.count += 1;
    cell._confSum += Number(d.confidence || 0);
    if ((d.timestamp || '') > cell.last_seen) cell.last_seen = d.timestamp || '';
  }

  return Array.from(cells.values())
    .map((c) => ({
      quadrant_id: c.quadrant_id,
      lat: c.lat,
      lng: c.lng,
      count: c.count,
      last_seen: c.last_seen,
      district: c.district,
      ubigeo: c.ubigeo,
      sector: c.sector,
      confidence_avg: Number((c._confSum / c.count).toFixed(2)),
    }))
    .sort((a, b) => b.count - a.count);
}

const DEFAULT_ACCIONES_MINSA = [
  'Tapar herméticamente tanques altos, cilindros y baldes con agua.',
  'Voltear o eliminar llantas, botellas y recipientes que acumulen agua.',
  'Cepillar paredes internas de floreros y bebederos al cambiar el agua.',
];

const EXTRA_DISTRITOS_META = {
  '070101': { nombre: 'Callao', sigla: 'CA', zona: 'Callao', cuenca: 'Rímac', centroide: { lat: -12.052, lng: -77.125 } },
  '070102': { nombre: 'Bellavista', sigla: 'BV', zona: 'Callao', cuenca: 'Rímac', centroide: { lat: -12.062, lng: -77.107 } },
  '070103': { nombre: 'Carmen de la Legua Reynoso', sigla: 'CL', zona: 'Callao', cuenca: 'Rímac', centroide: { lat: -12.043, lng: -77.092 } },
  '070104': { nombre: 'La Perla', sigla: 'LP', zona: 'Callao', cuenca: 'Rímac', centroide: { lat: -12.071, lng: -77.118 } },
  '070105': { nombre: 'La Punta', sigla: 'PU', zona: 'Callao', cuenca: 'Callao', centroide: { lat: -12.071, lng: -77.163 } },
  '070106': { nombre: 'Ventanilla', sigla: 'VN', zona: 'Callao', cuenca: 'Chillón', centroide: { lat: -11.878, lng: -77.127 } },
  '070107': { nombre: 'Mi Perú', sigla: 'MP', zona: 'Callao', cuenca: 'Chillón', centroide: { lat: -11.855, lng: -77.122 } },
};

function mapFirestoreHorizons(doc) {
  if (Array.isArray(doc.horizontes) && doc.horizontes.length) {
    return doc.horizontes.map((h) => {
      const q50 = Math.round(Number(h.q50 ?? doc.casos ?? 0));
      return {
        h: Number(h.h || 1),
        target_week_start: h.target_week_start || null,
        q10: h.q10 != null ? Math.round(Number(h.q10)) : null,
        q50,
        q90: h.q90 != null ? Math.round(Number(h.q90)) : null,
        tasa_q50: Number(h.tasa_q50 ?? doc.tasa_100k ?? 0),
        nivel: h.nivel_web || (doc.nivel === 'rojo' ? 'alto' : doc.nivel === 'verde' ? 'bajo' : 'medio'),
      };
    });
  }
  const q50 = Math.round(Number(doc.casos || 0));
  const nivel = doc.nivel === 'rojo' ? 'alto' : doc.nivel === 'verde' ? 'bajo' : 'medio';
  return [1, 2, 3, 4].map((h) => ({
    h,
    target_week_start: null,
    q10: null,
    q50,
    q90: null,
    tasa_q50: Number(doc.tasa_100k || 0),
    nivel,
  }));
}

export async function fetchLiveClimate() {
  const fallback = {
    source: 'respaldo',
    tempMaxAvg: 25.8,
    tempMinAvg: 19.2,
    humidityAvg: 78,
    precipTotalMm: 1.4,
    rimacPeakM3s: 42.5,
    aedesThermalRisk: 'Óptimo Aedes (25–30 °C)',
    oni: '+2.73 (El Niño fuerte)',
  };
  try {
    const weatherUrl =
      'https://api.open-meteo.com/v1/forecast?latitude=-12.0464&longitude=-77.0428&daily=temperature_2m_max,temperature_2m_min,precipitation_sum,relative_humidity_2m_mean&forecast_days=14&timezone=America/Lima';
    const floodUrl =
      'https://flood-api.open-meteo.com/v1/flood?latitude=-11.95&longitude=-76.70&daily=river_discharge&forecast_days=14';
    const [wRes, fRes] = await Promise.all([
      fetch(weatherUrl, { cache: 'no-store' }),
      fetch(floodUrl, { cache: 'no-store' }),
    ]);
    if (!wRes.ok) return fallback;
    const w = await wRes.json();
    const d = w.daily || {};
    const avg = (arr) => (Array.isArray(arr) && arr.length ? arr.reduce((s, x) => s + (Number(x) || 0), 0) / arr.length : 0);
    const sum = (arr) => (Array.isArray(arr) && arr.length ? arr.reduce((s, x) => s + (Number(x) || 0), 0) : 0);

    const tempMaxAvg = Number(avg(d.temperature_2m_max).toFixed(1));
    const tempMinAvg = Number(avg(d.temperature_2m_min).toFixed(1));
    const humidityAvg = Math.round(avg(d.relative_humidity_2m_mean));
    const precipTotalMm = Number(sum(d.precipitation_sum).toFixed(1));

    let rimacPeakM3s = fallback.rimacPeakM3s;
    if (fRes.ok) {
      const fl = await fRes.json();
      const q = (fl.daily?.river_discharge || []).filter((v) => v != null).map(Number);
      if (q.length) rimacPeakM3s = Number(Math.max(...q).toFixed(1));
    }

    return {
      source: 'open-meteo',
      tempMaxAvg,
      tempMinAvg,
      humidityAvg,
      precipTotalMm,
      rimacPeakM3s,
      aedesThermalRisk: tempMaxAvg >= 25 ? 'Óptimo Aedes (25–30 °C)' : 'Moderado (<25 °C)',
      oni: '+2.73 (El Niño fuerte)',
    };
  } catch {
    return fallback;
  }
}

export async function fetchLiveQuadrants() {
  if (!VECTORIQ_CONFIG.DETECTOR_URL) return [];
  try {
    const res = await fetch(`${VECTORIQ_CONFIG.DETECTOR_URL}/api/v1/map/quadrants`, { cache: 'no-store' });
    if (!res.ok) return [];
    const rows = await res.json();
    if (!Array.isArray(rows)) return [];
    return rows.map((r, i) => ({
      quadrant_id: `q_${r.lat}_${r.lng}_${i}`,
      lat: Number(r.lat),
      lng: Number(r.lng),
      count: Number(r.count || 1),
      last_seen: r.last_seen || '',
      district: r.district || '',
      ubigeo: String(r.ubigeo || ''),
      sector: 'Sector monitoreado',
    }));
  } catch {
    return [];
  }
}

export async function classifyAudioReport({ file, lat, lng, district, ubigeo, riskLevel = null }) {
  const FB_VER = '11.0.2';
  const [{ initializeApp, getApps }, { getAuth, signInAnonymously }] = await Promise.all([
    import(`https://www.gstatic.com/firebasejs/${FB_VER}/firebase-app.js`),
    import(`https://www.gstatic.com/firebasejs/${FB_VER}/firebase-auth.js`),
  ]);

  const app = getApps().length ? getApps()[0] : initializeApp(VECTORIQ_CONFIG.FIREBASE_WEB_CONFIG);
  const auth = getAuth(app);
  if (!auth.currentUser) await signInAnonymously(auth);
  const token = await auth.currentUser.getIdToken();

  const form = new FormData();
  form.append('file', file);
  form.append('lat', String(lat));
  form.append('lng', String(lng));
  form.append('district', district);
  form.append('ubigeo', ubigeo);
  if (riskLevel) form.append('risk_level', riskLevel);

  const res = await fetch(`${VECTORIQ_CONFIG.DETECTOR_URL}/api/v1/audio/classify`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
    body: form,
  });

  const payload = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(payload.detail || `Error del detector (HTTP ${res.status})`);
  }
  return payload;
}

/**
 * Adaptador para leer `pronosticos` y `meta/ultima_corrida` desde Firestore (`gdp-event-rhgdh4`).
 */
export class FirestoreDataAdapter {
  async loadAll(localDistJson, localQuadJson) {
    const FB_VER = '11.0.2';
    const [{ initializeApp, getApps }, { getAuth, signInAnonymously }, { getFirestore, collection, doc, getDoc, getDocs }] =
      await Promise.all([
        import(`https://www.gstatic.com/firebasejs/${FB_VER}/firebase-app.js`),
        import(`https://www.gstatic.com/firebasejs/${FB_VER}/firebase-auth.js`),
        import(`https://www.gstatic.com/firebasejs/${FB_VER}/firebase-firestore.js`),
      ]);

    const app = getApps().length ? getApps()[0] : initializeApp(VECTORIQ_CONFIG.FIREBASE_WEB_CONFIG);
    const auth = getAuth(app);
    if (!auth.currentUser) await signInAnonymously(auth);
    const db = getFirestore(app);

    const [pronSnap, metaSnap, liveQuads] = await Promise.all([
      getDocs(collection(db, VECTORIQ_CONFIG.FIRESTORE_COLLECTIONS.pronosticos)),
      getDoc(doc(db, VECTORIQ_CONFIG.FIRESTORE_COLLECTIONS.meta, 'ultima_corrida')),
      fetchLiveQuadrants(),
    ]);

    const localByUbigeo = new Map((localDistJson.distritos || []).map((d) => [d.ubigeo, d]));
    const distritos = [];

    pronSnap.forEach((snap) => {
      const d = snap.data();
      const ubigeo = String(d.ubigeo || snap.id);
      if (!ubigeo.startsWith('1501') && !ubigeo.startsWith('0701')) return; // Lima Metropolitana + Ventanilla
      const base = localByUbigeo.get(ubigeo) || EXTRA_DISTRITOS_META[ubigeo];
      const nombre = base?.nombre || d.distrito || ubigeo;
      const sigla = base?.sigla || nombre.slice(0, 2).toUpperCase();
      distritos.push({
        ubigeo,
        nombre,
        sigla,
        zona: base?.zona || 'Lima Metropolitana',
        cuenca: base?.cuenca || 'Lima',
        centroide: base?.centroide || { lat: -12.0464, lng: -77.0428 },
        poblacion: base?.poblacion || 0,
        alerta_inundacion: Boolean(d.alerta_inundacion),
        alerta_inundacion_detalle: null,
        horizontes: mapFirestoreHorizons(d),
        reportes: { rojo: 0, amarillo: 0, verde: 0, total: 0, procesados: 0, por_recipiente: {} },
        acciones_minsa: base?.acciones_minsa || DEFAULT_ACCIONES_MINSA,
      });
    });

    if (distritos.length === 0) throw new Error('Firestore pronosticos vacío');

    const fsMeta = metaSnap.exists() ? metaSnap.data() : {};
    return {
      source: 'firestore',
      meta: { ...(localDistJson.meta || {}), ...fsMeta },
      distritos,
      cuadrantes: liveQuads,
      metricasAcusticas: {},
    };
  }
}

export async function loadDashboardData() {
  const [distRes, quadRes, climate] = await Promise.all([
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.distritos, { cache: 'no-store' }),
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes, { cache: 'no-store' }),
    fetchLiveClimate(),
  ]);

  if (!distRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.distritos}`);
  if (!quadRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes}`);

  const distJson = await distRes.json();
  const quadJson = await quadRes.json();

  if (VECTORIQ_CONFIG.DATA_SOURCE === 'firestore') {
    try {
      const live = await new FirestoreDataAdapter().loadAll(distJson, quadJson);
      return { ...live, climate };
    } catch (err) {
      console.warn('Respaldo a JSON local por error en Firestore:', err);
    }
  }

  return {
    source: 'local',
    meta: distJson.meta || {},
    distritos: distJson.distritos || [],
    cuadrantes: quadJson.cuadrantes || [],
    metricasAcusticas: quadJson.metricas_globales || {},
    climate,
  };
}

export function exportDistrictsCsv(distritos, cuadrantes, horizon = 1) {
  const quadCount = cuadrantes.reduce((acc, q) => {
    acc[q.ubigeo] = (acc[q.ubigeo] || 0) + q.count;
    return acc;
  }, {});

  const headers = ['ubigeo', 'distrito', 'zona', 'horizonte_sem', 'fecha_objetivo', 'semaforo', 'casos_estimados', 'tasa_100k', 'aedes_confirmado'];
  const rows = sortDistrictsForPriority(distritos, horizon).map((d) => {
    const f = getHorizonForecast(d, horizon);
    return [
      `"${d.ubigeo}"`,
      `"${d.nombre}"`,
      `"${d.zona}"`,
      horizon,
      `"${f.target_week_start || ''}"`,
      f.nivel,
      f.q50,
      Number(f.tasa_q50 || 0).toFixed(2),
      quadCount[d.ubigeo] || 0,
    ].join(',');
  });

  const blob = new Blob(['\uFEFF' + [headers.join(','), ...rows].join('\n')], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = `vectoriq_lima_h${horizon}.csv`;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
}
