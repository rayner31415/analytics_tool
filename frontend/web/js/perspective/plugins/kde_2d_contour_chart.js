import { injectPluginIconStyle } from "./echarts_plugin_base.js";

const PLUGIN_NAME = "KDE 2D (Contorno)";
const TAG_NAME = "perspective-viewer-plotly-kde-2d-contour";

function findCol(cols, candidates) {
  const lowerMap = new Map(cols.map((c) => [c.toLowerCase(), c]));
  for (const cand of candidates) {
    if (lowerMap.has(cand)) return lowerMap.get(cand);
  }
  return null;
}

/**
 * Hexagonal binning over (x, y) with optional z weights (density).
 * Returns center coordinates (hx, hy) and aggregated values (hz).
 */
function computeHexbins(xs, ys, zs, bins) {
  const n = xs.length;
  if (n === 0) return { hx: [], hy: [], hz: [] };

  let minX = Infinity, maxX = -Infinity;
  let minY = Infinity, maxY = -Infinity;
  for (let i = 0; i < n; i++) {
    if (xs[i] < minX) minX = xs[i];
    if (xs[i] > maxX) maxX = xs[i];
    if (ys[i] < minY) minY = ys[i];
    if (ys[i] > maxY) maxY = ys[i];
  }
  const spanX = maxX - minX || 1;
  const spanY = maxY - minY || 1;
  const dx = spanX / bins;
  const dy = (spanY / bins) * 0.8660254; // sqrt(3)/2 hex vertical spacing

  const map = new Map();
  for (let i = 0; i < n; i++) {
    const row = Math.round((ys[i] - minY) / dy);
    const xOffset = (row & 1) ? dx * 0.5 : 0;
    const col = Math.round((xs[i] - minX - xOffset) / dx);
    const key = `${col},${row}`;
    let entry = map.get(key);
    if (!entry) {
      entry = {
        cx: minX + col * dx + xOffset,
        cy: minY + row * dy,
        sum: 0,
        count: 0,
      };
      map.set(key, entry);
    }
    entry.count += 1;
    entry.sum += zs ? zs[i] : 1;
  }

  const hx = [];
  const hy = [];
  const hz = [];
  map.forEach((e) => {
    hx.push(e.cx);
    hy.push(e.cy);
    hz.push(zs ? e.sum / e.count : e.count);
  });
  return { hx, hy, hz };
}

class PlotlyKde2DPlugin extends HTMLElement {
  constructor() {
    super();
    this._container = null;
    this._lastView = null;
    this._resizeObserver = null;
    this._config = {
      chartMode: "contour", // contour | histogram2d | hexbin | scatter
      colorscale: "Viridis",
      bins: 20,
      showLabels: true,
      smooth: true,
    };
  }

  get name() {
    return PLUGIN_NAME;
  }

  get select_mode() {
    return "select";
  }

  get min_config_columns() {
    return 2;
  }

  get config_column_names() {
    return ["Eixo X", "Eixo Y", "Densidade (Opcional)"];
  }

  get_static_config() {
    return {
      name: PLUGIN_NAME,
      select_mode: "select",
      config_column_names: ["Eixo X", "Eixo Y", "Densidade (Opcional)"],
    };
  }

  column_style_config() {
    return {};
  }

  _ensureDom() {
    this.style.display = "block";
    this.style.width = "100%";
    this.style.height = "100%";
    this.style.position = "relative";

    if (!this._container) {
      this._container = document.createElement("div");
      this._container.style.width = "100%";
      this._container.style.height = "100%";
      this.appendChild(this._container);
      this._mountSettingsPanel();
    }

    if (!this._resizeObserver && typeof ResizeObserver !== "undefined") {
      this._resizeObserver = new ResizeObserver(() => {
        if (this._container && window.Plotly && this._container.data) {
          window.Plotly.Plots.resize(this._container);
        }
      });
      this._resizeObserver.observe(this);
    }
  }

  _mountSettingsPanel() {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.title = "Configurar KDE 2D (Plotly)";
    btn.textContent = "⚙";
    btn.style.cssText =
      "position:absolute;top:8px;right:8px;z-index:25;width:28px;height:28px;" +
      "border-radius:6px;border:1px solid rgba(128,128,128,0.4);" +
      "background:rgba(30,30,36,0.8);color:#fff;cursor:pointer;font-size:14px;";

    const panel = document.createElement("div");
    panel.style.cssText =
      "display:none;position:absolute;top:40px;right:8px;z-index:26;width:235px;" +
      "padding:12px;border-radius:10px;border:1px solid rgba(128,128,128,0.4);" +
      "background:rgba(24,24,30,0.95);color:#fff;font-size:12px;" +
      "box-shadow:0 6px 20px rgba(0,0,0,0.35);font-family:inherit;";

    const c = this._config;
    panel.innerHTML = `
      <div style="font-weight:700;margin-bottom:8px;">KDE 2D • Plotly</div>
      <label style="display:block;margin-bottom:8px;">Tipo de Gráfico:
        <select data-k="chartMode" style="width:100%;margin-top:3px;padding:4px;border-radius:4px;">
          <option value="contour" ${c.chartMode === "contour" ? "selected" : ""}>2D Density Contours</option>
          <option value="histogram2d" ${c.chartMode === "histogram2d" ? "selected" : ""}>2D Histogram</option>
          <option value="hexbin" ${c.chartMode === "hexbin" ? "selected" : ""}>Hexbin</option>
          <option value="scatter" ${c.chartMode === "scatter" ? "selected" : ""}>Scatter</option>
        </select>
      </label>
      <label style="display:block;margin-bottom:8px;">Paleta (Colorscale):
        <select data-k="colorscale" style="width:100%;margin-top:3px;padding:4px;border-radius:4px;">
          <option value="Viridis" ${c.colorscale === "Viridis" ? "selected" : ""}>Viridis</option>
          <option value="Plasma" ${c.colorscale === "Plasma" ? "selected" : ""}>Plasma</option>
          <option value="Magma" ${c.colorscale === "Magma" ? "selected" : ""}>Magma</option>
          <option value="Inferno" ${c.colorscale === "Inferno" ? "selected" : ""}>Inferno</option>
          <option value="Cividis" ${c.colorscale === "Cividis" ? "selected" : ""}>Cividis</option>
          <option value="RdPu" ${c.colorscale === "RdPu" ? "selected" : ""}>RdPu</option>
          <option value="Blues" ${c.colorscale === "Blues" ? "selected" : ""}>Blues</option>
          <option value="Turbo" ${c.colorscale === "Turbo" ? "selected" : ""}>Turbo</option>
        </select>
      </label>
      <label style="display:block;margin-bottom:8px;">Bins / Níveis de Contorno:
        <select data-k="bins" style="width:100%;margin-top:3px;padding:4px;border-radius:4px;">
          <option value="10" ${c.bins === 10 ? "selected" : ""}>10</option>
          <option value="15" ${c.bins === 15 ? "selected" : ""}>15</option>
          <option value="20" ${c.bins === 20 ? "selected" : ""}>20</option>
          <option value="30" ${c.bins === 30 ? "selected" : ""}>30</option>
          <option value="40" ${c.bins === 40 ? "selected" : ""}>40</option>
        </select>
      </label>
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:6px;cursor:pointer;">
        <input type="checkbox" data-k="showLabels" ${c.showLabels ? "checked" : ""} />
        Exibir rótulos de contorno
      </label>
      <label style="display:flex;align-items:center;gap:6px;cursor:pointer;">
        <input type="checkbox" data-k="smooth" ${c.smooth ? "checked" : ""} />
        Suavizar curvas / mapa
      </label>
    `;

    btn.onclick = (e) => {
      e.stopPropagation();
      panel.style.display = panel.style.display === "none" ? "block" : "none";
    };

    panel.querySelectorAll("select, input").forEach((el) => {
      el.onchange = () => {
        const k = el.getAttribute("data-k");
        this._config[k] =
          el.type === "checkbox"
            ? el.checked
            : k === "bins"
              ? Number(el.value)
              : el.value;
        if (this._lastView) this.draw(this._lastView);
      };
    });

    this.appendChild(btn);
    this.appendChild(panel);
    this._panel = panel;
  }

  _syncPanelInputs() {
    if (!this._panel) return;
    this._panel.querySelectorAll("select, input").forEach((el) => {
      const k = el.getAttribute("data-k");
      if (!(k in this._config)) return;
      if (el.type === "checkbox") {
        el.checked = Boolean(this._config[k]);
      } else {
        el.value = String(this._config[k]);
      }
    });
  }

  async draw(view) {
    this._lastView = view;
    this._ensureDom();

    if (!window.Plotly) {
      this._container.innerHTML =
        '<div style="padding:16px;opacity:0.75;">Carregando Plotly.js...</div>';
      setTimeout(() => {
        if (this._lastView === view && window.Plotly) this.draw(view);
      }, 300);
      return;
    }

    const rows = await view.to_json({ end_row: 5000 });
    if (!rows || rows.length === 0) return;

    const allCols = Object.keys(rows[0]).filter((k) => k !== "__ROW_PATH__");
    const numericCols = allCols.filter((k) =>
      rows.some((r) => typeof r[k] === "number" && Number.isFinite(r[k]))
    );

    const xCol = findCol(numericCols, ["x", "x_val", "col_x"]) || numericCols[0];
    const yCol =
      findCol(numericCols, ["y", "y_val", "col_y"]) ||
      numericCols.find((c) => c !== xCol);
    const zCol = findCol(numericCols, ["density", "kde_density", "z"]);

    if (!xCol || !yCol) {
      this._container.innerHTML =
        '<div style="padding:16px;opacity:0.75;">Selecione ao menos 2 colunas numéricas (Eixo X e Eixo Y).</div>';
      return;
    }

    const xs = [];
    const ys = [];
    const zs = zCol ? [] : null;
    for (const r of rows) {
      const xv = Number(r[xCol]);
      const yv = Number(r[yCol]);
      if (!Number.isFinite(xv) || !Number.isFinite(yv)) continue;
      if (zCol) {
        const zv = Number(r[zCol]);
        if (!Number.isFinite(zv)) continue;
        zs.push(zv);
      }
      xs.push(xv);
      ys.push(yv);
    }

    const viewer = this.closest("perspective-viewer");
    const styles = viewer ? getComputedStyle(viewer) : null;
    const onSurface = styles?.getPropertyValue("--plugin--color").trim() || "#1F1F1F";
    const primary = styles?.getPropertyValue("--active--color").trim() || "#6750A4";
    const isDark =
      viewer?.getAttribute("theme")?.toLowerCase().includes("dark") ?? false;
    const gridColor = isDark ? "rgba(255,255,255,0.12)" : "rgba(0,0,0,0.1)";

    const { chartMode, colorscale, bins, showLabels, smooth } = this._config;
    const traces = [];

    if (chartMode === "contour") {
      if (zs) {
        traces.push({
          type: "contour",
          x: xs,
          y: ys,
          z: zs,
          colorscale,
          ncontours: bins,
          line: { smoothing: smooth ? 0.85 : 0, width: 1 },
          contours: {
            coloring: "heatmap",
            showlabels: showLabels,
            labelfont: {
              size: 10,
              color: isDark ? "#ffffff" : "#111111",
            },
          },
          colorbar: { title: zCol },
        });
      } else {
        traces.push({
          type: "histogram2dcontour",
          x: xs,
          y: ys,
          colorscale,
          nbinsx: bins,
          nbinsy: bins,
          ncontours: bins,
          reversescale: false,
          line: { smoothing: smooth ? 0.85 : 0, width: 1 },
          contours: {
            coloring: "heatmap",
            showlabels: showLabels,
          },
          colorbar: { title: "Densidade" },
        });
      }
    } else if (chartMode === "histogram2d") {
      traces.push({
        type: "histogram2d",
        x: xs,
        y: ys,
        ...(zs ? { z: zs, histfunc: "avg" } : {}),
        colorscale,
        nbinsx: bins,
        nbinsy: bins,
        zsmooth: smooth ? "best" : false,
        colorbar: { title: zs ? zCol : "Contagem" },
      });
    } else if (chartMode === "hexbin") {
      const { hx, hy, hz } = computeHexbins(xs, ys, zs, bins);
      const containerW = this._container.clientWidth || 600;
      const hexSize = Math.max(8, Math.min(28, Math.floor((containerW / bins) * 0.72)));
      traces.push({
        type: "scatter",
        mode: "markers",
        x: hx,
        y: hy,
        marker: {
          symbol: "hexagon",
          size: hexSize,
          color: hz,
          colorscale,
          showscale: true,
          colorbar: { title: zs ? zCol : "Contagem" },
          line: { width: 0.6, color: isDark ? "rgba(255,255,255,0.2)" : "rgba(0,0,0,0.15)" },
        },
        hovertemplate: `${xCol}: %{x:.3f}<br>${yCol}: %{y:.3f}<br>${zs ? zCol : "Contagem"}: %{marker.color:.5g}<extra></extra>`,
      });
    } else {
      // Scatter
      traces.push({
        type: "scatter",
        mode: "markers",
        x: xs,
        y: ys,
        marker: {
          size: 7,
          opacity: 0.78,
          ...(zs
            ? {
                color: zs,
                colorscale,
                showscale: true,
                colorbar: { title: zCol },
              }
            : { color: primary }),
        },
        hovertemplate: `${xCol}: %{x:.3f}<br>${yCol}: %{y:.3f}${zs ? `<br>${zCol}: %{marker.color:.5g}` : ""}<extra></extra>`,
      });
    }

    const layout = {
      autosize: true,
      paper_bgcolor: "rgba(0,0,0,0)",
      plot_bgcolor: "rgba(0,0,0,0)",
      font: { color: onSurface, size: 12 },
      margin: { l: 56, r: 24, t: 28, b: 48 },
      xaxis: {
        title: { text: xCol },
        gridcolor: gridColor,
        zerolinecolor: gridColor,
      },
      yaxis: {
        title: { text: yCol },
        gridcolor: gridColor,
        zerolinecolor: gridColor,
      },
    };

    const plotConfig = {
      responsive: true,
      displaylogo: false,
      modeBarButtonsToRemove: ["lasso2d", "select2d"],
    };

    await window.Plotly.react(this._container, traces, layout, plotConfig);
  }

  async update(view) {
    return this.draw(view);
  }

  async resize() {
    if (this._container && window.Plotly && this._container.data) {
      window.Plotly.Plots.resize(this._container);
    }
  }

  async restyle() {
    if (this._lastView) {
      await this.draw(this._lastView);
    }
  }

  async clear() {
    if (this._container && window.Plotly) {
      window.Plotly.purge(this._container);
    }
  }

  async delete() {
    if (this._resizeObserver) {
      this._resizeObserver.disconnect();
      this._resizeObserver = null;
    }
    await this.clear();
  }

  async save() {
    return { ...this._config };
  }

  async restore(config) {
    if (config && typeof config === "object") {
      this._config = { ...this._config, ...config };
      this._syncPanelInputs();
    }
    if (this._lastView) {
      await this.draw(this._lastView);
    }
  }
}

if (!customElements.get(TAG_NAME)) {
  customElements.define(TAG_NAME, PlotlyKde2DPlugin);
}

customElements.whenDefined("perspective-viewer").then(() => {
  const pv = customElements.get("perspective-viewer");
  if (pv && typeof pv.registerPlugin === "function") {
    pv.registerPlugin(TAG_NAME);
  }
  injectPluginIconStyle(TAG_NAME, PLUGIN_NAME);
});
