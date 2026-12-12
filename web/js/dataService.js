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
  '070106': {
    nombre: 'Ventanilla',
    sigla: 'VN',
    zona: 'Callao',
    cuenca: 'Chillón',
    centroide: { lat: -11.878, lng: -77.127 },
  },
};

function mapFirestoreHorizons(doc) {
  if (Array.isArray(doc.horizontes) && doc.horizontes.length) {
    return doc.horizontes.map((h) => {
      const q50 = Math.round(Number(h.q50 ?? doc.casos ?? 0));
      return {
        h: Number(h.h || 1),
        q10: h.q10 != null ? Math.round(Number(h.q10)) : Math.max(0, Math.round(q50 * 0.75)),
        q50,
        q90: h.q90 != null ? Math.round(Number(h.q90)) : Math.round(q50 * 1.25),
        tasa_q50: Number(h.tasa_q50 ?? doc.tasa_100k ?? 0),
        nivel: h.nivel_web || (doc.nivel === 'rojo' ? 'alto' : doc.nivel === 'verde' ? 'bajo' : 'medio'),
      };
    });
  }
  const q50 = Math.round(Number(doc.casos || 0));
  const nivel = doc.nivel === 'rojo' ? 'alto' : doc.nivel === 'verde' ? 'bajo' : 'medio';
  return [1, 2, 3, 4].map((h) => ({
    h,
    q10: Math.max(0, Math.round(q50 * 0.75)),
    q50,
    q90: Math.round(q50 * 1.25),
    tasa_q50: Number(doc.tasa_100k || 0),
    nivel,
  }));
}

async function fetchLiveQuadrants() {
  if (!VECTORIQ_CONFIG.DETECTOR_URL) return null;
  try {
    const res = await fetch(`${VECTORIQ_CONFIG.DETECTOR_URL}/api/v1/map/quadrants`, { cache: 'no-store' });
    if (!res.ok) return null;
    const rows = await res.json();
    if (!Array.isArray(rows) || rows.length === 0) return null;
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
    return null;
  }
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
        alerta_inundacion: Boolean(d.alerta_inundacion ?? base?.alerta_inundacion),
        alerta_inundacion_detalle: base?.alerta_inundacion_detalle || null,
        horizontes: mapFirestoreHorizons(d),
        reportes: base?.reportes || { rojo: 0, amarillo: 0, verde: 0, total: 0, procesados: 0, por_recipiente: {} },
        acciones_minsa: base?.acciones_minsa || DEFAULT_ACCIONES_MINSA,
      });
    });

    if (distritos.length === 0) throw new Error('Firestore pronosticos vacío');

    const fsMeta = metaSnap.exists() ? metaSnap.data() : {};
    return {
      source: 'firestore',
      meta: { ...(localDistJson.meta || {}), ...fsMeta },
      distritos,
      cuadrantes: liveQuads || localQuadJson.cuadrantes || [],
      metricasAcusticas: localQuadJson.metricas_globales || {},
    };
  }
}

export async function loadDashboardData() {
  const [distRes, quadRes] = await Promise.all([
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.distritos, { cache: 'no-store' }),
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes, { cache: 'no-store' }),
  ]);

  if (!distRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.distritos}`);
  if (!quadRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes}`);

  const distJson = await distRes.json();
  const quadJson = await quadRes.json();

  if (VECTORIQ_CONFIG.DATA_SOURCE === 'firestore') {
    try {
      return await new FirestoreDataAdapter().loadAll(distJson, quadJson);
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
  };
}

export function exportDistrictsCsv(distritos, cuadrantes, horizon = 1) {
  const quadCount = cuadrantes.reduce((acc, q) => {
    acc[q.ubigeo] = (acc[q.ubigeo] || 0) + q.count;
    return acc;
  }, {});

  const headers = ['ubigeo', 'distrito', 'zona', 'horizonte_sem', 'semaforo', 'alerta_inundacion', 'q10', 'q50', 'q90', 'aedes_confirmado', 'reportes_total'];
  const rows = sortDistrictsForPriority(distritos, horizon).map((d) => {
    const f = getHorizonForecast(d, horizon);
    return [
      `"${d.ubigeo}"`,
      `"${d.nombre}"`,
      `"${d.zona}"`,
      horizon,
      f.nivel,
      d.alerta_inundacion ? 'si' : 'no',
      f.q10,
      f.q50,
      f.q90,
      quadCount[d.ubigeo] || 0,
      d.reportes?.total || 0,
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
