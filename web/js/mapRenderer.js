import { VECTORIQ_CONFIG, SEMAFORO } from './config.js';
import { getHorizonForecast } from './dataService.js';

export function heatStyleForRate(tasa) {
  const r = Number(tasa || 0);
  if (r >= 25) return { fill: '#991b1b', stroke: '#7f1d1d', opacity: 0.72, label: 'Crítico (≥25/100k)' };
  if (r >= 12) return { fill: '#ef4444', stroke: '#b91c1c', opacity: 0.60, label: 'Alto (12–25/100k)' };
  if (r >= 6) return { fill: '#f97316', stroke: '#c2410c', opacity: 0.50, label: 'Naranja (6–12/100k)' };
  if (r >= 3) return { fill: '#f59e0b', stroke: '#b45309', opacity: 0.38, label: 'Amarillo (3–6/100k)' };
  return { fill: '#10b981', stroke: '#047857', opacity: 0.28, label: 'Bajo (<3/100k)' };
}

export class LimaMapRenderer {
  constructor(containerId, { onSelectDistrict, onSelectQuadrant } = {}) {
    this.containerId = containerId;
    this.onSelectDistrict = onSelectDistrict || (() => {});
    this.onSelectQuadrant = onSelectQuadrant || (() => {});
    this.map = null;
    this.districtsLayer = null;
    this.quadrantsLayer = null;
    this.markerByUbigeo = new Map();
    this.mode = 'leaflet';
  }

  init() {
    const el = document.getElementById(this.containerId);
    if (!el) return;

    if (typeof window.L === 'undefined') {
      this.mode = 'svg-fallback';
      return;
    }

    this.mode = 'leaflet';
    this.map = window.L.map(this.containerId, {
      center: VECTORIQ_CONFIG.MAP.center,
      zoom: VECTORIQ_CONFIG.MAP.zoom,
      minZoom: VECTORIQ_CONFIG.MAP.minZoom,
      maxZoom: VECTORIQ_CONFIG.MAP.maxZoom,
      zoomControl: false,
    });

    this._addBaseLayer();

    this.map.createPane('limitesPane');
    this.map.getPane('limitesPane').style.zIndex = 405;

    this.map.createPane('districtsPane');
    this.map.getPane('districtsPane').style.zIndex = 410;

    this.map.createPane('aedesQuadrantsPane');
    this.map.getPane('aedesQuadrantsPane').style.zIndex = 460;

    this.districtsLayer = window.L.layerGroup().addTo(this.map);
    this.quadrantsLayer = window.L.layerGroup().addTo(this.map);

    // Límites de los 43 distritos de Lima (IGN). Cada distrito se pinta entero con su nivel.
    fetch(VECTORIQ_CONFIG.LOCAL_PATHS.limitesDistritos)
      .then((r) => (r.ok ? r.json() : null))
      .then((geo) => {
        this.limites = geo;
        if (this.lastState) this.render(this.lastState);
      })
      .catch(() => {});
  }

  // Fondo: Google Maps si hay clave en maps-config.js (no se sube a GitHub); si no, OpenStreetMap.
  async _addBaseLayer() {
    const L = window.L;
    let osm = null;
    const useOsm = () => {
      if (osm) return;
      osm = L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
        attribution: '&copy; OpenStreetMap',
        maxZoom: 19,
      }).addTo(this.map);
    };

    let key = '';
    try {
      ({ MAPS_API_KEY: key } = await import('./maps-config.js'));
    } catch {
      key = '';
    }
    if (!key) return useOsm();

    let google = null;
    window.gm_authFailure = () => {
      // Clave rechazada (dominio no permitido o API apagada): volver a OpenStreetMap.
      if (google) this.map.removeLayer(google);
      useOsm();
    };
    try {
      await loadScript(`https://maps.googleapis.com/maps/api/js?key=${encodeURIComponent(key)}&loading=async&callback=__vqMapsReady`, '__vqMapsReady');
      await loadScript('https://unpkg.com/leaflet.gridlayer.googlemutant@0.16.0/dist/Leaflet.GoogleMutant.js');
      google = L.gridLayer.googleMutant({ type: 'roadmap', maxZoom: 19 }).addTo(this.map);
    } catch {
      useOsm();
    }
  }

  render(state) {
    this.lastState = state;
    if (this.mode === 'leaflet' && this.map) {
      this._renderLeaflet(state);
    } else {
      this._renderSvgFallback(state);
    }
  }

  _renderLeaflet({ distritos, cuadrantes, horizon, showFloodLayer, showAedesLayer, showPins = false, selectedUbigeo, riskFilter }) {
    this.districtsLayer.clearLayers();
    this.quadrantsLayer.clearLayers();
    this.markerByUbigeo.clear();

    const conLimite = this._renderLimites({ distritos, horizon, selectedUbigeo, riskFilter });

    for (const d of distritos) {
      const f = getHorizonForecast(d, horizon);
      if (riskFilter && riskFilter !== 'all' && f.nivel !== riskFilter) continue;

      const meta = SEMAFORO[f.nivel] || SEMAFORO.bajo;
      const heat = heatStyleForRate(f.tasa_q50);
      const { lat, lng } = d.centroide;
      const isSelected = d.ubigeo === selectedUbigeo;
      const radiusMeters = Math.max(1200, Math.min(3200, 1000 + Math.sqrt(f.q50) * 280));

      const circle = window.L.circle([lat, lng], {
        pane: 'districtsPane',
        radius: radiusMeters,
        color: isSelected ? '#0f766e' : heat.stroke,
        weight: isSelected ? 3 : d.alerta_inundacion && showFloodLayer ? 2 : 1.2,
        dashArray: d.alerta_inundacion && showFloodLayer ? '5 4' : null,
        fillColor: heat.fill,
        fillOpacity: isSelected ? 0.55 : heat.opacity,
      });

      const size = f.nivel === 'alto' ? 28 : f.nivel === 'medio' ? 25 : 22;
      const pulse = f.nivel === 'alto' ? `<span class="vq-pin-pulse" style="background:${heat.fill};"></span>` : '';
      const flood = d.alerta_inundacion && showFloodLayer
        ? `<span class="vq-flood-chip"><span class="material-symbols-outlined" style="font-size:12px;">water_drop</span></span>`
        : '';

      const marker = window.L.marker([lat, lng], {
        pane: 'districtsPane',
        icon: window.L.divIcon({
          className: '',
          html: `<div class="vq-district-pin ${isSelected ? 'is-selected' : ''}" style="width:${size}px;height:${size}px;">${pulse}<div class="vq-pin-badge" style="width:${size}px;height:${size}px;background:${heat.fill};">${d.sigla}</div>${flood}</div>`,
          iconSize: [size, size],
          iconAnchor: [size / 2, size / 2],
        }),
      });

      const tooltip = `
        <div class="min-w-[205px]">
          <p class="font-bold text-xs text-slate-900">${d.nombre}</p>
          <p class="text-[11px] font-bold mt-0.5" style="color:${heat.stroke};">${heat.label}${d.alerta_inundacion ? ' · Lluvias' : ''}</p>
          <div class="mt-1.5 pt-1.5 border-t border-slate-100 text-[11px] text-slate-600 space-y-0.5">
            <div class="flex justify-between"><span>Casos est. (+${horizon} sem):</span><strong class="text-slate-900">${f.q50} casos</strong></div>
            <div class="flex justify-between"><span>Tasa estimada:</span><strong class="text-slate-900">${Number(f.tasa_q50 || 0).toFixed(1)} /100k</strong></div>
          </div>
        </div>
      `;

      circle.bindTooltip(tooltip, { className: 'vq-leaflet-tooltip', sticky: true });
      marker.bindTooltip(tooltip, { className: 'vq-leaflet-tooltip', offset: [0, -10] });

      circle.on('click', () => this.onSelectDistrict(d.ubigeo));
      marker.on('click', () => this.onSelectDistrict(d.ubigeo));

      if (!conLimite.has(d.ubigeo)) circle.addTo(this.districtsLayer);
      if (showPins) marker.addTo(this.districtsLayer);
      this.markerByUbigeo.set(d.ubigeo, { lat, lng });
    }

    if (showAedesLayer) {
      const half = 0.0022;
      for (const q of cuadrantes) {
        const rect = window.L.rectangle(
          [
            [q.lat - half, q.lng - half],
            [q.lat + half, q.lng + half],
          ],
          {
            pane: 'aedesQuadrantsPane',
            color: '#991b1b',
            weight: 2,
            fillColor: '#e11d48',
            fillOpacity: 0.48,
          }
        );

        const dot = window.L.circleMarker([q.lat, q.lng], {
          pane: 'aedesQuadrantsPane',
          radius: 5,
          color: '#ffffff',
          weight: 1.5,
          fillColor: '#be123c',
          fillOpacity: 1,
        });

        const quadTooltip = `
          <div class="min-w-[200px]">
            <p class="font-bold text-xs text-rose-800">Aedes confirmado (acústico)</p>
            <p class="text-[11px] text-slate-700 mt-0.5">${q.district} · ${q.sector || ''}</p>
            <div class="mt-1.5 pt-1.5 border-t border-slate-100 text-[11px] text-slate-600 space-y-0.5">
              <div class="flex justify-between"><span>Cuadrante (~110 m):</span><strong class="font-mono">${q.lat.toFixed(3)}, ${q.lng.toFixed(3)}</strong></div>
              <div class="flex justify-between"><span>Detecciones:</span><strong class="text-rose-700">${q.count}</strong></div>
            </div>
          </div>
        `;

        rect.bindTooltip(quadTooltip, { className: 'vq-leaflet-tooltip' });
        dot.bindTooltip(quadTooltip, { className: 'vq-leaflet-tooltip' });

        const onClick = (e) => {
          window.L.DomEvent.stopPropagation(e);
          this.onSelectQuadrant(q);
        };
        rect.on('click', onClick);
        dot.on('click', onClick);

        rect.addTo(this.quadrantsLayer);
        dot.addTo(this.quadrantsLayer);
      }
    }
  }

  // Un polígono por distrito con el color de su pronóstico; gris claro si aún no hay dato.
  _renderLimites({ distritos, horizon, selectedUbigeo, riskFilter }) {
    const dibujados = new Set();
    if (!this.limites) return dibujados;
    const porDistrito = new Map(distritos.map((d) => [d.ubigeo, d]));

    for (const feature of this.limites.features || []) {
      const { ubigeo, nombre } = feature.properties;
      const d = porDistrito.get(ubigeo);
      const f = d ? getHorizonForecast(d, horizon) : null;
      const filtrado = riskFilter && riskFilter !== 'all' && (!f || f.nivel !== riskFilter);
      const heat = f && !filtrado ? heatStyleForRate(f.tasa_q50) : null;
      const isSelected = ubigeo === selectedUbigeo;

      const layer = window.L.geoJSON(feature, {
        pane: 'limitesPane',
        style: {
          color: isSelected ? '#0f766e' : heat ? heat.stroke : '#64748b',
          weight: isSelected ? 3 : heat ? 1.1 : 1.2,
          dashArray: heat ? null : '4 3',
          fillColor: heat ? heat.fill : '#cbd5e1',
          fillOpacity: heat ? (isSelected ? Math.min(0.85, heat.opacity + 0.15) : heat.opacity) : 0.18,
        },
      });

      const weekTag = f?.target_week_start ? ` (${f.target_week_start})` : '';
      const detalle = heat
        ? `${heat.label} · <strong>${f.q50}</strong> casos est. (${Number(f.tasa_q50 || 0).toFixed(1)}/100k)${weekTag}`
        : 'Sin pronóstico todavía';
      layer.bindTooltip(
        `<div class="min-w-[200px]"><p class="font-bold text-xs text-slate-900">${d ? d.nombre : nombre}</p><p class="text-[11px] font-medium mt-0.5" style="color:${heat ? heat.stroke : '#64748b'};">${detalle}</p></div>`,
        { className: 'vq-leaflet-tooltip', sticky: true }
      );
      if (d) layer.on('click', () => this.onSelectDistrict(ubigeo));
      layer.addTo(this.districtsLayer);
      dibujados.add(ubigeo);
    }
    return dibujados;
  }

  focusDistrict(ubigeo) {
    if (this.mode !== 'leaflet' || !this.map) return;
    // Encuadra el distrito completo si tenemos su límite.
    const limite = this.limites?.features?.find((f) => f.properties.ubigeo === ubigeo);
    if (limite) {
      this.map.flyToBounds(window.L.geoJSON(limite).getBounds(), { padding: [24, 24], duration: 0.5 });
      return;
    }
    const coords = this.markerByUbigeo.get(ubigeo);
    if (coords) {
      this.map.flyTo([coords.lat, coords.lng], Math.max(this.map.getZoom(), 13), { duration: 0.5 });
    }
  }

  resetView() {
    if (this.mode === 'leaflet' && this.map) {
      this.map.flyTo(VECTORIQ_CONFIG.MAP.center, VECTORIQ_CONFIG.MAP.zoom, { duration: 0.45 });
    }
  }

  zoomIn() {
    if (this.mode === 'leaflet' && this.map) this.map.zoomIn();
  }

  zoomOut() {
    if (this.mode === 'leaflet' && this.map) this.map.zoomOut();
  }

  _renderSvgFallback({ distritos, cuadrantes, horizon, showFloodLayer, showAedesLayer, selectedUbigeo }) {
    const container = document.getElementById(this.containerId);
    if (!container) return;
    const minLat = -12.30, maxLat = -11.82, minLng = -77.15, maxLng = -76.68, W = 720, H = 520;
    const project = (lat, lng) => ({
      x: ((lng - minLng) / (maxLng - minLng)) * (W - 80) + 40,
      y: ((maxLat - lat) / (maxLat - minLat)) * (H - 60) + 30,
    });

    const nodes = distritos
      .map((d) => {
        const f = getHorizonForecast(d, horizon);
        const meta = SEMAFORO[f.nivel] || SEMAFORO.bajo;
        const { x, y } = project(d.centroide.lat, d.centroide.lng);
        const sel = d.ubigeo === selectedUbigeo;
        return `<g class="cursor-pointer" data-ubigeo="${d.ubigeo}"><circle cx="${x}" cy="${y}" r="18" fill="${meta.fillColor}" fill-opacity="${sel ? 0.35 : 0.16}" /><circle cx="${x}" cy="${y}" r="12" fill="${meta.color}" stroke="#fff" stroke-width="2" /><text x="${x}" y="${y + 3}" text-anchor="middle" fill="#fff" font-size="8" font-weight="700">${d.sigla}</text>${d.alerta_inundacion && showFloodLayer ? `<circle cx="${x + 10}" cy="${y - 10}" r="4" fill="#0284c7" stroke="#fff" />` : ''}</g>`;
      })
      .join('');

    const quads = showAedesLayer
      ? cuadrantes
          .map((q) => {
            const { x, y } = project(q.lat, q.lng);
            return `<rect class="cursor-pointer" data-quad-ubigeo="${q.ubigeo}" x="${x - 5}" y="${y - 5}" width="10" height="10" rx="2" fill="#e11d48" stroke="#fff" stroke-width="1.5" />`;
          })
          .join('')
      : '';

    container.innerHTML = `<svg viewBox="0 0 ${W} ${H}" class="w-full h-full bg-slate-50">${nodes}${quads}</svg>`;
    container.querySelectorAll('[data-ubigeo]').forEach((n) => n.addEventListener('click', () => this.onSelectDistrict(n.dataset.ubigeo)));
    container.querySelectorAll('[data-quad-ubigeo]').forEach((n) => n.addEventListener('click', () => this.onSelectDistrict(n.dataset.quadUbigeo)));
  }
}

// Carga un <script> una sola vez. Con `callbackName`, espera a que el script llame a esa función global.
function loadScript(src, callbackName) {
  return new Promise((resolve, reject) => {
    const s = document.createElement('script');
    s.src = src;
    s.async = true;
    if (callbackName) {
      window[callbackName] = () => resolve();
    } else {
      s.onload = () => resolve();
    }
    s.onerror = () => reject(new Error(`No cargó ${src}`));
    document.head.appendChild(s);
  });
}
