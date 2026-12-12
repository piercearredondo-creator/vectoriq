/**
 * VectorIQ — Configuración central del Panel Web
 * Proyecto Firebase / Hosting: gdp-event-rhgdh4 (https://gdp-event-rhgdh4.web.app)
 */
export const VECTORIQ_CONFIG = {
  // 'firestore' lee gdp-event-rhgdh4 en vivo con respaldo automático a 'local' (web/data/*.json)
  DATA_SOURCE: 'firestore',
  FIREBASE_PROJECT_ID: 'gdp-event-rhgdh4',
  HOSTING_URL: 'https://gdp-event-rhgdh4.web.app',
  DETECTOR_URL: 'https://vectoriq-detector-516760942299.southamerica-west1.run.app',
  FIREBASE_WEB_CONFIG: {
    apiKey: 'AIzaSyBqdWS_E7-tnBc7UvRCAultSqzocq7xo28',
    authDomain: 'gdp-event-rhgdh4.firebaseapp.com',
    projectId: 'gdp-event-rhgdh4',
    storageBucket: 'gdp-event-rhgdh4.firebasestorage.app',
    messagingSenderId: '516760942299',
    appId: '1:516760942299:web:2476f99554454449a3fefe',
  },

  LOCAL_PATHS: {
    distritos: './data/distritos.json',
    cuadrantesAedes: './data/cuadrantes_aedes.json',
    limitesDistritos: './data/lima_distritos.geojson', // 43 distritos de Lima (IGN)
  },

  FIRESTORE_COLLECTIONS: {
    pronosticos: 'pronosticos',
    deteccionesAcusticas: 'detecciones_acusticas',
    reportes: 'reportes',
    meta: 'meta',
  },

  ACOUSTIC_FILTER: {
    species: 'aedes_aegypti',
    status: 'confirmed',
    confirmMinConfidence: 0.75,
    minWindows: 2,
    quadrantDecimals: 3, // ~110 m por cuadrante
  },

  MAP: {
    center: [-12.0464, -77.0428],
    zoom: 11,
    minZoom: 10,
    maxZoom: 17,
  },
};

/**
 * Semáforo por distrito (Alto, Medio, Bajo) acorde a Stitch y al requerimiento del panel
 */
export const SEMAFORO = {
  alto: {
    key: 'alto',
    label: 'Riesgo Alto',
    shortLabel: 'Alto',
    priority: 3,
    color: '#ba1a1a',
    fillColor: '#ef4444',
    strokeColor: '#991b1b',
    badgeClass: 'bg-error-container text-on-error-container',
    dotClass: 'bg-error',
    textClass: 'text-error',
  },
  medio: {
    key: 'medio',
    label: 'Riesgo Medio',
    shortLabel: 'Medio',
    priority: 2,
    color: '#d97706',
    fillColor: '#f59e0b',
    strokeColor: '#b45309',
    badgeClass: 'bg-amber-100 text-amber-800',
    dotClass: 'bg-amber-500',
    textClass: 'text-amber-600',
  },
  bajo: {
    key: 'bajo',
    label: 'Riesgo Bajo',
    shortLabel: 'Bajo',
    priority: 1,
    color: '#059669',
    fillColor: '#10b981',
    strokeColor: '#047857',
    badgeClass: 'bg-emerald-100 text-emerald-800',
    dotClass: 'bg-emerald-600',
    textClass: 'text-emerald-600',
  },
};

export const RECIPIENTES_META = [
  { key: 'llanta', label: 'Llanta', colorClass: 'bg-error' },
  { key: 'tanque', label: 'Tanque', colorClass: 'bg-amber-500' },
  { key: 'cilindro', label: 'Cilindro', colorClass: 'bg-amber-500' },
  { key: 'balde', label: 'Balde', colorClass: 'bg-emerald-500' },
  { key: 'florero', label: 'Florero', colorClass: 'bg-emerald-500' },
  { key: 'botella', label: 'Botella', colorClass: 'bg-slate-500' },
  { key: 'canaleta', label: 'Canaleta', colorClass: 'bg-sky-600' },
  { key: 'otro', label: 'Otro', colorClass: 'bg-slate-400' },
];
