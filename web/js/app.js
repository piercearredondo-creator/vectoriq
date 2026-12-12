import { SEMAFORO } from './config.js';
import { loadDashboardData, getHorizonForecast, sortDistrictsForPriority, exportDistrictsCsv } from './dataService.js';
import { LimaMapRenderer } from './mapRenderer.js';
import { DistrictDetailPanel } from './detailPanel.js';

const state = {
  meta: {},
  distritos: [],
  cuadrantes: [],
  metricasAcusticas: {},
  horizon: 1,
  showFloodLayer: true,
  showAedesLayer: true,
  riskFilter: 'all',
  searchQuery: '',
  selectedUbigeo: null,
};

let mapRenderer;
let detailPanel;

async function bootstrap() {
  detailPanel = new DistrictDetailPanel({
    onClose: () => {
      state.selectedUbigeo = null;
      renderAll();
    },
    onSelectHorizon: (h) => setHorizon(h),
  });

  mapRenderer = new LimaMapRenderer('lima-map', {
    onSelectDistrict: (ubigeo) => openDistrict(ubigeo),
    onSelectQuadrant: (q) => openDistrict(q.ubigeo),
  });
  mapRenderer.init();

  bindControls();

  try {
    const data = await loadDashboardData();
    state.meta = data.meta;
    state.distritos = data.distritos;
    state.cuadrantes = data.cuadrantes;
    state.metricasAcusticas = data.metricasAcusticas;
    setText(
      'data-source-label',
      data.source === 'firestore'
        ? 'Firestore en vivo · Modelo ML (gdp-event-rhgdh4)'
        : 'JSON local · respaldo (gdp-event-rhgdh4)'
    );
    renderAll();
  } catch (err) {
    const el = document.getElementById('lima-map');
    if (el) el.innerHTML = `<div class="p-6 text-center text-sm text-error">${err.message}</div>`;
  }
}

function bindControls() {
  document.querySelectorAll('[data-horizon]').forEach((btn) => {
    btn.addEventListener('click', () => setHorizon(Number(btn.dataset.horizon)));
  });

  document.getElementById('flood-layer-toggle')?.addEventListener('change', (e) => {
    state.showFloodLayer = e.target.checked;
    renderAll();
  });

  document.getElementById('aedes-layer-toggle')?.addEventListener('change', (e) => {
    state.showAedesLayer = e.target.checked;
    renderAll();
  });

  document.getElementById('risk-filter')?.addEventListener('change', (e) => {
    state.riskFilter = e.target.value;
    renderAll();
  });

  document.getElementById('district-search')?.addEventListener('input', (e) => {
    state.searchQuery = e.target.value.trim().toLowerCase();
    renderTable();
  });

  document.getElementById('btn-export-csv')?.addEventListener('click', () => {
    exportDistrictsCsv(state.distritos, state.cuadrantes, state.horizon);
  });

  document.getElementById('map-zoom-in')?.addEventListener('click', () => mapRenderer.zoomIn());
  document.getElementById('map-zoom-out')?.addEventListener('click', () => mapRenderer.zoomOut());
  document.getElementById('map-reset-view')?.addEventListener('click', () => mapRenderer.resetView());
}

function setHorizon(h) {
  state.horizon = h;
  document.querySelectorAll('[data-horizon]').forEach((btn) => {
    const active = Number(btn.dataset.horizon) === h;
    btn.classList.toggle('bg-surface', active);
    btn.classList.toggle('shadow-sm', active);
    btn.classList.toggle('text-primary', active);
    btn.classList.toggle('font-bold', active);
    btn.classList.toggle('text-on-surface-variant', !active);
  });
  renderAll();
}

function openDistrict(ubigeo) {
  const d = state.distritos.find((x) => x.ubigeo === ubigeo);
  if (!d) return;
  state.selectedUbigeo = ubigeo;
  mapRenderer.focusDistrict(ubigeo);
  renderAll();
  detailPanel.open(d, { horizon: state.horizon, cuadrantes: state.cuadrantes });
}

function renderAll() {
  renderHeaderMeta();
  renderKpis();
  renderTable();
  mapRenderer.render({
    distritos: state.distritos,
    cuadrantes: state.cuadrantes,
    horizon: state.horizon,
    showFloodLayer: state.showFloodLayer,
    showAedesLayer: state.showAedesLayer,
    selectedUbigeo: state.selectedUbigeo,
    riskFilter: state.riskFilter,
  });

  if (state.selectedUbigeo) {
    const d = state.distritos.find((x) => x.ubigeo === state.selectedUbigeo);
    if (d) detailPanel.render(d, { horizon: state.horizon, cuadrantes: state.cuadrantes });
  }
}

function renderHeaderMeta() {
  const model = state.meta?.modelo_version || 'ensemble-int16-leaves-1';
  const count = state.distritos.length || 44;
  setText('meta-model-badge', `Modelo ML · ${model} (${count} distritos)`);
  const origin = state.meta?.origin_week_start || '2026-12-06';
  setText('meta-updated-label', `Corte base: ${origin} · Horizonte +${state.horizon} sem`);
}

function renderKpis() {
  let altoCount = 0;
  let medioCount = 0;
  let bajoCount = 0;
  let floodCount = 0;
  let totalCases = 0;
  let peakDistrict = null;
  let peakRate = -1;

  for (const d of state.distritos) {
    const f = getHorizonForecast(d, state.horizon);
    if (f.nivel === 'alto') altoCount += 1;
    else if (f.nivel === 'medio') medioCount += 1;
    else bajoCount += 1;

    if (d.alerta_inundacion) floodCount += 1;
    totalCases += Number(f.q50 || 0);
    const rate = Number(f.tasa_q50 || 0);
    if (rate > peakRate) {
      peakRate = rate;
      peakDistrict = d;
    }
  }

  const confirmedClips = state.cuadrantes.reduce((s, q) => s + q.count, 0);

  setText('kpi-red-count', altoCount);
  setText('kpi-levels-breakdown', `Alto: ${altoCount} · Medio: ${medioCount} · Bajo: ${bajoCount}`);

  setText('kpi-cases-title', `Casos estimados (+${state.horizon} sem)`);
  setText('kpi-cases-total', Math.round(totalCases).toLocaleString('es-PE'));
  setText('kpi-flood-summary', `${floodCount} distritos con alerta por lluvias`);

  setText('kpi-quadrants-count', state.cuadrantes.length);
  setText('kpi-aedes-clips', `${confirmedClips} detecciones Aedes confirmadas`);

  setText('kpi-peak-rate', peakRate >= 0 ? `${peakRate.toFixed(1)} /100k` : '--');
  setText('kpi-peak-district', peakDistrict ? `${peakDistrict.nombre} · ver detalle →` : '--');
  const peakCard = document.getElementById('kpi-peak-card');
  if (peakCard && peakDistrict) {
    peakCard.onclick = () => openDistrict(peakDistrict.ubigeo);
  }
}

function trendBadge(d) {
  const h1 = getHorizonForecast(d, 1).q50 || 0;
  const h4 = getHorizonForecast(d, 4).q50 || 0;
  const diff = h4 - h1;
  const pct = h1 > 0 ? (diff / h1) * 100 : 0;
  if (pct > 5) return `<span class="text-error font-bold" title="Sube hacia +4 sem (${Math.round(h1)} → ${Math.round(h4)})">↑ +${Math.round(pct)}%</span>`;
  if (pct < -5) return `<span class="text-emerald-600 font-bold" title="Baja hacia +4 sem (${Math.round(h1)} → ${Math.round(h4)})">↓ ${Math.round(pct)}%</span>`;
  return `<span class="text-on-surface-variant" title="Estable hacia +4 sem (${Math.round(h1)} → ${Math.round(h4)})">→ Estable</span>`;
}

function renderTable() {
  const tbody = document.getElementById('priority-table-body');
  if (!tbody) return;

  let rows = sortDistrictsForPriority(state.distritos, state.horizon);
  if (state.riskFilter !== 'all') {
    rows = rows.filter((d) => getHorizonForecast(d, state.horizon).nivel === state.riskFilter);
  }
  if (state.searchQuery) {
    rows = rows.filter((d) => d.nombre.toLowerCase().includes(state.searchQuery) || d.ubigeo.includes(state.searchQuery));
  }

  tbody.innerHTML = rows
    .map((d) => {
      const f = getHorizonForecast(d, state.horizon);
      const meta = SEMAFORO[f.nivel] || SEMAFORO.bajo;
      const sel = d.ubigeo === state.selectedUbigeo;
      return `
        <tr data-row-ubigeo="${d.ubigeo}" class="cursor-pointer hover:bg-surface-container/50 transition-colors ${sel ? 'vq-row-selected' : ''}">
          <td class="py-2.5 px-3">
            <div class="font-medium text-on-surface flex items-center gap-1.5">
              <span>${d.nombre}</span>
              ${d.alerta_inundacion ? '<span class="material-symbols-outlined text-[15px] text-rain-blue" title="Alerta por lluvias">water_drop</span>' : ''}
            </div>
            <div class="text-[10px] text-on-surface-variant">${d.zona || 'Lima'}</div>
          </td>
          <td class="py-2.5 px-2 text-center">
            <span class="inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-semibold ${meta.badgeClass}">
              <span class="w-1.5 h-1.5 rounded-full ${meta.dotClass}"></span>${meta.shortLabel}
            </span>
          </td>
          <td class="py-2.5 px-2 text-right tabular-nums font-bold text-on-surface">${Math.round(f.q50 || 0)}</td>
          <td class="py-2.5 px-2 text-right tabular-nums text-on-surface-variant">${Number(f.tasa_q50 || 0).toFixed(1)}</td>
          <td class="py-2.5 px-3 text-center text-[11px] tabular-nums">${trendBadge(d)}</td>
        </tr>`;
    })
    .join('');

  tbody.querySelectorAll('[data-row-ubigeo]').forEach((row) => {
    row.addEventListener('click', () => openDistrict(row.dataset.rowUbigeo));
  });

  setText('table-showing-count', `Mostrando ${rows.length} de ${state.distritos.length} distritos`);
}

function setText(id, val) {
  const el = document.getElementById(id);
  if (el) el.textContent = String(val);
}

document.addEventListener('DOMContentLoaded', bootstrap);
