import { SEMAFORO, RECIPIENTES_META } from './config.js';
import { getHorizonForecast } from './dataService.js';

export class DistrictDetailPanel {
  constructor({ onClose, onSelectHorizon } = {}) {
    this.backdropEl = document.getElementById('detail-panel-backdrop');
    this.panelEl = document.getElementById('detail-panel');
    this.contentEl = document.getElementById('detail-panel-content');
    this.onClose = onClose || (() => {});
    this.onSelectHorizon = onSelectHorizon || (() => {});

    document.getElementById('close-detail-panel')?.addEventListener('click', () => this.close());
    this.backdropEl?.addEventListener('click', () => this.close());
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && this.panelEl?.classList.contains('is-open')) this.close();
    });
  }

  open(distrito, { horizon = 1, cuadrantes = [] } = {}) {
    if (!distrito || !this.panelEl || !this.contentEl) return;
    this.render(distrito, { horizon, cuadrantes });
    this.backdropEl?.classList.remove('hidden');
    requestAnimationFrame(() => {
      this.backdropEl?.classList.remove('opacity-0');
      this.panelEl?.classList.remove('is-closed');
      this.panelEl?.classList.add('is-open');
    });
  }

  close() {
    if (!this.panelEl) return;
    this.panelEl.classList.remove('is-open');
    this.panelEl.classList.add('is-closed');
    this.backdropEl?.classList.add('opacity-0');
    setTimeout(() => this.backdropEl?.classList.add('hidden'), 250);
    this.onClose();
  }

  render(distrito, { horizon = 1, cuadrantes = [] } = {}) {
    if (!distrito || !this.contentEl) return;
    const f = getHorizonForecast(distrito, horizon);
    const meta = SEMAFORO[f.nivel] || SEMAFORO.bajo;
    const distQuads = cuadrantes.filter((q) => q.ubigeo === distrito.ubigeo);
    const totalAedes = distQuads.reduce((s, q) => s + q.count, 0);

    const floodBanner = distrito.alerta_inundacion
      ? `
      <section class="bg-primary-container text-on-primary-container rounded-xl p-4 shadow-sm space-y-2">
        <div class="flex items-center justify-between gap-2">
          <div class="flex items-center gap-2">
            <span class="material-symbols-outlined text-xl" style="font-variation-settings:'FILL' 1;">flood</span>
            <span class="bg-white/20 px-2.5 py-0.5 rounded-full text-[10px] font-semibold uppercase tracking-wider">Alerta Meteorológica Activa</span>
          </div>
          <span class="bg-tertiary-container text-on-tertiary-container px-2.5 py-0.5 rounded-lg text-[11px] font-bold">
            Vence en ${distrito.alerta_inundacion_detalle?.vence_en_semanas ?? 3} semanas
          </span>
        </div>
        <p class="text-xs leading-relaxed opacity-95">${distrito.alerta_inundacion_detalle?.motivo || 'Incremento de riesgo por lluvias en cuenca.'}</p>
        <p class="text-[11px] opacity-80">Fuente: ${distrito.alerta_inundacion_detalle?.fuente || 'Open-Meteo Flood / SUNASS'}</p>
      </section>`
      : '';

    const maxQ50 = Math.max(1, ...distrito.horizontes.map((x) => Number(x.q50 || 0)));
    const horizonCards = distrito.horizontes
      .map((hItem) => {
        const hm = SEMAFORO[hItem.nivel] || SEMAFORO.bajo;
        const active = hItem.h === horizon;
        const barPct = Math.max(8, Math.round((Number(hItem.q50 || 0) / maxQ50) * 100));
        return `
          <button type="button" data-panel-horizon="${hItem.h}" class="text-left p-2.5 rounded-xl border transition-all ${active ? 'border-primary bg-primary/5 ring-1 ring-primary' : 'border-outline-variant bg-surface hover:bg-surface-container'}">
            <div class="flex items-center justify-between">
              <span class="text-[11px] font-bold text-on-surface-variant">+${hItem.h} sem</span>
              <span class="w-2.5 h-2.5 rounded-full ${hm.dotClass}"></span>
            </div>
            <div class="text-base font-bold text-on-background tabular-nums mt-1">${hItem.q50} <span class="text-[10px] font-normal text-on-surface-variant">casos</span></div>
            <div class="text-[10px] text-on-surface-variant tabular-nums">Tasa: ${Number(hItem.tasa_q50 || 0).toFixed(1)}/100k</div>
            <div class="w-full bg-surface-container h-1.5 rounded-full overflow-hidden mt-1.5">
              <div class="${hm.dotClass} h-full rounded-full" style="width:${barPct}%"></div>
            </div>
          </button>`;
      })
      .join('');

    const totalRep = distrito.reportes?.total || 0;
    const porRec = distrito.reportes?.por_recipiente || {};
    const topBars = totalRep > 0
      ? RECIPIENTES_META.slice(0, 5)
          .map((item) => {
            const c = porRec[item.key] || 0;
            const pct = Math.round((c / totalRep) * 100);
            return `
              <div class="space-y-1">
                <div class="flex justify-between text-xs font-medium">
                  <span class="flex items-center gap-2"><span class="w-2.5 h-2.5 rounded-full ${item.colorClass}"></span>${item.label}</span>
                  <span class="text-on-surface-variant tabular-nums">${c} reportes (${pct}%)</span>
                </div>
                <div class="w-full bg-surface-container h-2.5 rounded-full overflow-hidden">
                  <div class="${item.colorClass} h-full rounded-full" style="width:${pct}%"></div>
                </div>
              </div>`;
          })
          .join('')
      : '<p class="text-xs text-on-surface-variant">Sin reportes ciudadanos registrados aún en este distrito.</p>';

    const quadRows = distQuads.length
      ? distQuads
          .map(
            (q) => `
          <div class="flex items-center justify-between p-2.5 rounded-lg border border-outline-variant bg-surface">
            <div>
              <p class="text-xs font-semibold text-on-background">${q.sector || 'Sector'}</p>
              <p class="text-[11px] text-on-surface-variant font-mono">(${q.lat.toFixed(3)}, ${q.lng.toFixed(3)}) · conf. ${Math.round((q.confidence_avg || 0.85) * 100)}%</p>
            </div>
            <span class="text-xs font-bold text-rose-700">${q.count} det.</span>
          </div>`
          )
          .join('')
      : '<p class="text-xs text-on-surface-variant">Sin cuadrantes de Aedes confirmado en este distrito.</p>';

    const actions = (distrito.acciones_minsa || [])
      .map(
        (txt) => `<li class="flex items-start gap-2 text-xs text-on-surface-variant"><span class="material-symbols-outlined text-[16px] text-primary shrink-0 mt-0.5">check_circle</span><span>${txt}</span></li>`
      )
      .join('');

    this.contentEl.innerHTML = `
      <section class="bg-white rounded-xl p-4 border border-outline-variant shadow-sm space-y-2">
        <div class="flex items-center justify-between gap-2">
          <span class="text-[11px] font-mono bg-surface-container px-2 py-0.5 rounded text-on-surface-variant">UBIGEO ${distrito.ubigeo} · ${distrito.zona}</span>
          <span class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-bold ${meta.badgeClass}">
            <span class="w-2 h-2 rounded-full ${meta.dotClass}"></span>${meta.label}
          </span>
        </div>
        <div class="flex items-end justify-between gap-3">
          <div>
            <h2 class="text-xl font-bold text-on-background">${distrito.nombre}</h2>
            <p class="text-xs text-on-surface-variant">${distrito.poblacion ? `Población estimada: ${distrito.poblacion.toLocaleString('es-PE')} hab.` : 'Cobertura: modelo semanal 2026'}</p>
          </div>
          <div class="text-right">
            <span class="text-[11px] text-on-surface-variant block">Esperados (+${horizon} sem)</span>
            <span class="text-lg font-bold ${meta.textClass} tabular-nums">${f.q50} casos</span>
          </div>
        </div>
      </section>

      ${floodBanner}

      <section class="bg-white rounded-xl p-4 border border-outline-variant shadow-sm space-y-2.5">
        <h3 class="text-sm font-semibold text-on-background">Pronóstico Epidemiológico (1–4 semanas)</h3>
        <div class="grid grid-cols-2 sm:grid-cols-4 gap-2">${horizonCards}</div>
      </section>

      <section class="bg-white rounded-xl p-4 border border-outline-variant shadow-sm space-y-2.5">
        <div class="flex items-center justify-between">
          <h3 class="text-sm font-semibold text-on-background">Cuadrantes Aedes confirmado (~110 m)</h3>
          <span class="px-2 py-0.5 rounded-full text-[11px] font-bold bg-rose-100 text-rose-800">${totalAedes} det.</span>
        </div>
        <div class="space-y-2">${quadRows}</div>
      </section>

      <section class="bg-white rounded-xl p-4 border border-outline-variant shadow-sm space-y-3">
        <div class="flex items-center justify-between">
          <h3 class="text-sm font-semibold text-on-background">Reportes por Tipo de Recipiente</h3>
          <span class="text-xs font-semibold text-primary">${distrito.reportes?.total || 0} reportes</span>
        </div>
        <div class="space-y-2.5">${topBars}</div>
      </section>

      <section class="bg-surface-container-low rounded-xl p-4 border border-outline-variant space-y-2">
        <h3 class="text-xs font-bold uppercase tracking-wider text-primary">Recomendaciones MINSA / OPS</h3>
        <ul class="space-y-1.5">${actions}</ul>
      </section>
    `;

    this.contentEl.querySelectorAll('[data-panel-horizon]').forEach((btn) => {
      btn.addEventListener('click', () => this.onSelectHorizon(Number(btn.dataset.panelHorizon)));
    });
  }
}
