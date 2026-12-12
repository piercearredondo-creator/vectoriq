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

/**
 * Adaptador preparado para leer `pronosticos` y `detecciones_acusticas` desde Firestore (proyecto `gdp-event-rhgdh4`).
 */
export class FirestoreDataAdapter {
  constructor(db) {
    this.db = db;
  }

  async loadAll() {
    throw new Error('Configura firebase-config.js y activa DATA_SOURCE="firestore" para leer desde gdp-event-rhgdh4.');
  }
}

export async function loadDashboardData({ firestoreDb = null } = {}) {
  if (VECTORIQ_CONFIG.DATA_SOURCE === 'firestore' && firestoreDb) {
    return new FirestoreDataAdapter(firestoreDb).loadAll();
  }

  const [distRes, quadRes] = await Promise.all([
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.distritos, { cache: 'no-store' }),
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes, { cache: 'no-store' }),
  ]);

  if (!distRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.distritos}`);
  if (!quadRes.ok) throw new Error(`Error cargando ${VECTORIQ_CONFIG.LOCAL_PATHS.cuadrantesAedes}`);

  const distJson = await distRes.json();
  const quadJson = await quadRes.json();

  return {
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
