/**
 * Reusable Perspective-style configuration panel for all ECharts plugins.
 *
 * Provides:
 * - Color palette presets + per-series color, glyph type, alt Y-axis, null interpolation
 * - Rich numeric formatting (Decimal, Percent, Currency R$/US$, Compact, decimals, prefix/suffix)
 * - Date formatting & general display toggles (legend, position, labels, smooth, grid, dataZoom)
 *
 * All state lives inside `plugin._pluginConfig` so Perspective's `save()` / `restore()`
 * persists it automatically across Reports, Canvas, and Dashboard Viewer.
 */

export const COLOR_PALETTES = {
  default: ["#5470c6", "#91cc75", "#fac858", "#ee6666", "#73c0de", "#3ba272", "#fc8452", "#9a60b4"],
  ocean: ["#0284c7", "#06b6d4", "#0ea5e9", "#38bdf8", "#0369a1", "#14b8a6", "#6366f1", "#22d3ee"],
  sunset: ["#f97316", "#ef4444", "#eab308", "#ec4899", "#f43f5e", "#fb923c", "#a855f7", "#f59e0b"],
  emerald: ["#10b981", "#059669", "#34d399", "#14b8a6", "#0d9488", "#65a30d", "#22c55e", "#06b6d4"],
  neon: ["#6366f1", "#ec4899", "#22d3ee", "#a3e635", "#f59e0b", "#c084fc", "#fb7185", "#2dd4bf"],
  mono: ["#e2e8f0", "#94a3b8", "#64748b", "#475569", "#cbd5e1", "#334155", "#f1f5f9", "#1e293b"],
};

export function defaultPluginStyleConfig() {
  return {
    numberFormat: "auto",
    dateFormat: "auto",
    decimals: 2,
    minFractionDigits: 0,
    maxFractionDigits: 2,
    minIntegerDigits: 1,
    percentMultiply: false,
    prefix: "",
    suffix: "",
    palette: "default",
    seriesType: "auto",
    actualMode: "scatter",
    showLegend: true,
    legendPosition: "top",
    showLabels: false,
    smooth: true,
    showGrid: true,
    showDataZoom: false,
    seriesStyles: {},
  };
}

export function formatStyledNumber(val, cfg = {}) {
  const n = Number(val);
  if (!Number.isFinite(n)) return String(val ?? "");

  const fmt = cfg.numberFormat || "auto";
  const minFrac = Math.max(0, Math.min(8, Number(cfg.minFractionDigits ?? cfg.decimals ?? 0)));
  const maxFrac = Math.max(minFrac, Math.min(8, Number(cfg.maxFractionDigits ?? cfg.decimals ?? 2)));
  const minInt = Math.max(1, Math.min(10, Number(cfg.minIntegerDigits ?? 1)));
  const prefix = String(cfg.prefix || "");
  const suffix = String(cfg.suffix || "");

  let out;
  switch (fmt) {
    case "currency":
    case "currency_brl":
      out = n.toLocaleString("pt-BR", {
        style: "currency",
        currency: "BRL",
        minimumFractionDigits: minFrac,
        maximumFractionDigits: maxFrac,
        minimumIntegerDigits: minInt,
      });
      break;
    case "currency_usd":
      out = n.toLocaleString("en-US", {
        style: "currency",
        currency: "USD",
        minimumFractionDigits: minFrac,
        maximumFractionDigits: maxFrac,
        minimumIntegerDigits: minInt,
      });
      break;
    case "percentage": {
      const pctVal = cfg.percentMultiply ? n * 100 : n;
      out = `${pctVal.toLocaleString("pt-BR", {
        minimumFractionDigits: minFrac,
        maximumFractionDigits: maxFrac,
        minimumIntegerDigits: minInt,
      })}%`;
      break;
    }
    case "compact":
      out = n.toLocaleString("pt-BR", {
        notation: "compact",
        compactDisplay: "short",
        maximumFractionDigits: maxFrac,
      });
      break;
    case "number":
      out = n.toLocaleString("pt-BR", {
        minimumFractionDigits: minFrac,
        maximumFractionDigits: maxFrac,
        minimumIntegerDigits: minInt,
      });
      break;
    default:
      out = n.toLocaleString("pt-BR", { maximumFractionDigits: maxFrac });
  }
  return `${prefix}${out}${suffix}`;
}

export function applyStyledConfigToOption(opt, cfg = {}, formatNumberFn) {
  const palette = COLOR_PALETTES[cfg.palette] || COLOR_PALETTES.default;
  opt.color = palette;

  // Legend
  if (opt.legend) {
    opt.legend.show = cfg.showLegend !== false;
    const pos = cfg.legendPosition || "top";
    if (pos === "bottom") {
      opt.legend = { ...opt.legend, top: undefined, bottom: 2, left: "center", orient: "horizontal", right: undefined };
    } else if (pos === "right") {
      opt.legend = { ...opt.legend, top: "center", right: 6, left: undefined, bottom: undefined, orient: "vertical" };
    } else {
      opt.legend = { ...opt.legend, top: 2, bottom: undefined, left: "center", orient: "horizontal", right: undefined };
    }
  }

  // Grid splitLines
  if (opt.yAxis) {
    const applyGrid = (ax) => {
      if (!ax || typeof ax !== "object") return ax;
      const showGrid = cfg.showGrid !== false;
      return {
        ...ax,
        splitLine: { ...(ax.splitLine || {}), show: showGrid },
        axisLabel: {
          ...(ax.axisLabel || {}),
          formatter: (ax.axisLabel && ax.axisLabel.formatter) || ((v) => formatNumberFn(v)),
        },
      };
    };
    opt.yAxis = Array.isArray(opt.yAxis) ? opt.yAxis.map(applyGrid) : applyGrid(opt.yAxis);
  }

  // DataZoom toggle (preserves built-in `inside` zoom and toggles slider bar)
  if (typeof cfg.showDataZoom === "boolean") {
    const current = Array.isArray(opt.dataZoom) ? opt.dataZoom : [];
    const hasSlider = current.some((dz) => dz && dz.type === "slider");
    if (cfg.showDataZoom && !hasSlider) {
      const hasInside = current.some((dz) => dz && dz.type === "inside");
      opt.dataZoom = [
        ...(hasInside ? current : [{ type: "inside" }, ...current]),
        { type: "slider", xAxisIndex: 0, height: 18, bottom: 4 },
      ];
    } else if (!cfg.showDataZoom && hasSlider) {
      opt.dataZoom = current.filter((dz) => dz && dz.type !== "slider");
    }
  }

  // Series customizations (color, glyph type, alt axis, null interpolation, smooth, labels)
  const seriesStyles = cfg.seriesStyles && typeof cfg.seriesStyles === "object" ? cfg.seriesStyles : {};
  let needsAltAxis = false;

  if (Array.isArray(opt.series)) {
    opt.series.forEach((s, idx) => {
      if (!s || s.stack === "confidence-band" || s.silent) return;
      const key = s.name || `series_${idx}`;
      const st = seriesStyles[key] || {};

      if (st.color) {
        s.itemStyle = { ...(s.itemStyle || {}), color: st.color };
        s.lineStyle = { ...(s.lineStyle || {}), color: st.color };
        if (s.areaStyle) {
          s.areaStyle = { ...(s.areaStyle || {}), color: st.color };
        }
      }

      if (cfg.seriesType === "line" || cfg.seriesType === "scatter") {
        if (s.type === "line" || s.type === "scatter") {
          s.type = cfg.seriesType;
          if (cfg.seriesType === "scatter") {
            s.showSymbol = true;
            if (!s.symbolSize) s.symbolSize = 8;
          }
        }
      }

      if (st.glyph && st.glyph !== "auto") {
        if (st.glyph === "area") {
          s.type = "line";
          s.areaStyle = { ...(s.areaStyle || {}), opacity: 0.28 };
        } else {
          s.type = st.glyph;
          if (st.glyph !== "line") delete s.areaStyle;
        }
      }

      if (s.type === "line") {
        s.smooth = Boolean(cfg.smooth);
      }

      if (st.nullMode === "connect") {
        s.connectNulls = true;
      } else if (st.nullMode === "zero" && Array.isArray(s.data)) {
        s.data = s.data.map((v) => (v == null || Number.isNaN(Number(v)) ? 0 : v));
      } else if (st.nullMode === "skip") {
        s.connectNulls = false;
      }

      if (st.altAxis) {
        s.yAxisIndex = 1;
        needsAltAxis = true;
      }

      s.label = {
        ...(s.label || {}),
        show: Boolean(cfg.showLabels),
        formatter: (p) => {
          const raw = Array.isArray(p.value) ? p.value[p.value.length - 1] : p.value;
          return formatNumberFn(raw);
        },
      };
    });
  }

  // Ensure secondary Y axis exists when any series opts into Alt Axis
  if (needsAltAxis && opt.yAxis && !Array.isArray(opt.yAxis)) {
    opt.yAxis = [
      opt.yAxis,
      {
        type: "value",
        position: "right",
        splitLine: { show: false },
        axisLabel: { formatter: (v) => formatNumberFn(v) },
      },
    ];
  }

  if (opt.tooltip && !opt.tooltip.formatter) {
    opt.tooltip.valueFormatter = (v) => formatNumberFn(v);
  }
}

function escapeHtml(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/**
 * Mounts the collapsible Perspective-style configuration drawer on a plugin host element.
 */
export function mountEChartsStylePanel(hostEl) {
  const btn = document.createElement("button");
  btn.type = "button";
  btn.title = "Estilo e formatação do gráfico";
  btn.innerHTML = "&#9881; Estilo";
  btn.style.cssText = [
    "position:absolute",
    "top:6px",
    "right:8px",
    "z-index:25",
    "background:rgba(30,41,59,0.72)",
    "color:#f8fafc",
    "border:1px solid rgba(148,163,184,0.4)",
    "border-radius:6px",
    "padding:3px 9px",
    "cursor:pointer",
    "font-size:11.5px",
    "font-weight:600",
    "backdrop-filter:blur(6px)",
  ].join(";");

  const panel = document.createElement("div");
  panel.style.cssText = [
    "display:none",
    "position:absolute",
    "top:34px",
    "right:8px",
    "bottom:8px",
    "z-index:30",
    "width:270px",
    "overflow-y:auto",
    "background:var(--psp--background-color,#18181b)",
    "color:var(--psp--color,#f4f4f5)",
    "border:1px solid rgba(148,163,184,0.35)",
    "border-radius:10px",
    "padding:12px",
    "box-shadow:0 12px 28px rgba(0,0,0,0.38)",
    "font-size:12px",
    "font-family:system-ui,-apple-system,sans-serif",
  ].join(";");

  const secTitle = (text) =>
    `<div style="font-size:10px;font-weight:700;letter-spacing:0.6px;text-transform:uppercase;opacity:0.68;margin:10px 0 6px;border-top:1px solid rgba(148,163,184,0.2);padding-top:8px;">${text}</div>`;

  function detectIsDark() {
    const appPal = window.__APP_ECHARTS_PALETTE__;
    if (appPal && typeof appPal.isDark === "boolean") return appPal.isDark;
    const bgStr =
      (appPal && appPal.surface) ||
      getComputedStyle(hostEl).backgroundColor ||
      getComputedStyle(document.body).backgroundColor ||
      "";
    const m = bgStr.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/);
    if (m) {
      const lum = (0.299 * Number(m[1]) + 0.587 * Number(m[2]) + 0.114 * Number(m[3])) / 255;
      if (lum < 0.5) return true;
      if (lum > 0.6) return false;
    }
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
  }

  const styleTag = document.createElement("style");
  styleTag.setAttribute("data-echarts-panel-theme", "true");
  hostEl.appendChild(styleTag);

  function renderPanel() {
    const isDark = detectIsDark();
    const bg = isDark ? "#18181b" : "#ffffff";
    const fg = isDark ? "#f4f4f5" : "#18181b";
    const ctrlBg = isDark ? "#27272a" : "#f4f4f5";
    const border = isDark ? "rgba(148,163,184,0.38)" : "rgba(100,116,139,0.35)";
    const colorScheme = isDark ? "dark" : "light";

    panel.style.colorScheme = colorScheme;
    panel.style.background = bg;
    panel.style.color = fg;
    panel.style.borderColor = border;

    const inputCss =
      `width:100%;box-sizing:border-box;padding:4px 6px;border-radius:5px;border:1px solid ${border};background:${ctrlBg};color:${fg};color-scheme:${colorScheme};font-size:11.5px;`;

    styleTag.textContent = `
      .ec-style-panel select,
      .ec-style-panel input {
        color-scheme: ${colorScheme};
        background-color: ${ctrlBg};
        color: ${fg};
        border-color: ${border};
      }
      .ec-style-panel select option {
        background-color: ${ctrlBg};
        color: ${fg};
      }
    `;
    panel.classList.add("ec-style-panel");

    const cfg = hostEl._pluginConfig;
    const seriesNames = Array.isArray(hostEl._lastSeriesNames) ? hostEl._lastSeriesNames : [];
    const palette = COLOR_PALETTES[cfg.palette] || COLOR_PALETTES.default;
    const sStyles = cfg.seriesStyles || {};

    const seriesHtml = seriesNames.length
      ? seriesNames
          .map((name, idx) => {
            const st = sStyles[name] || {};
            const col = st.color || palette[idx % palette.length];
            const glyph = st.glyph || "auto";
            const nullMode = st.nullMode || "skip";
            return `
              <div style="border:1px solid rgba(148,163,184,0.22);border-radius:6px;padding:6px;margin-bottom:6px;background:rgba(128,128,128,0.06);">
                <div style="display:flex;align-items:center;gap:6px;margin-bottom:5px;">
                  <input type="color" data-series="${escapeHtml(name)}" data-sk="color" value="${escapeHtml(col)}" style="width:26px;height:20px;padding:0;border:none;background:none;cursor:pointer;" />
                  <span style="font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;flex:1;" title="${escapeHtml(name)}">${escapeHtml(name)}</span>
                </div>
                <div style="display:grid;grid-template-columns:1fr 1fr;gap:5px;margin-bottom:4px;">
                  <select data-series="${escapeHtml(name)}" data-sk="glyph" style="${inputCss}">
                    <option value="auto"${glyph === "auto" ? " selected" : ""}>Tipo: Auto</option>
                    <option value="line"${glyph === "line" ? " selected" : ""}>Linha</option>
                    <option value="area"${glyph === "area" ? " selected" : ""}>Área</option>
                    <option value="bar"${glyph === "bar" ? " selected" : ""}>Barra</option>
                    <option value="scatter"${glyph === "scatter" ? " selected" : ""}>Scatter</option>
                  </select>
                  <select data-series="${escapeHtml(name)}" data-sk="nullMode" style="${inputCss}">
                    <option value="skip"${nullMode === "skip" ? " selected" : ""}>Nulos: Skip</option>
                    <option value="zero"${nullMode === "zero" ? " selected" : ""}>Nulos: 0</option>
                    <option value="connect"${nullMode === "connect" ? " selected" : ""}>Conectar</option>
                  </select>
                </div>
                <label style="display:flex;align-items:center;gap:5px;font-size:11px;cursor:pointer;">
                  <input type="checkbox" data-series="${escapeHtml(name)}" data-sk="altAxis"${st.altAxis ? " checked" : ""} /> Eixo Y secundário (Alt Axis)
                </label>
              </div>`;
          })
          .join("")
      : `<div style="opacity:0.6;font-size:11px;margin-bottom:4px;">Execute uma consulta para editar cores por série.</div>`;

    panel.innerHTML = `
      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:6px;">
        <span style="font-weight:700;font-size:12.5px;">Estilo &amp; Formatação</span>
        <button type="button" data-action="reset" style="font-size:10.5px;padding:2px 6px;border-radius:4px;border:1px solid rgba(148,163,184,0.35);background:transparent;color:inherit;cursor:pointer;">Resetar</button>
      </div>

      ${secTitle("Paleta de Cores")}
      <select data-k="palette" style="${inputCss}">
        <option value="default"${cfg.palette === "default" ? " selected" : ""}>Padrão ECharts</option>
        <option value="ocean"${cfg.palette === "ocean" ? " selected" : ""}>Oceano</option>
        <option value="sunset"${cfg.palette === "sunset" ? " selected" : ""}>Pôr do Sol</option>
        <option value="emerald"${cfg.palette === "emerald" ? " selected" : ""}>Esmeralda</option>
        <option value="neon"${cfg.palette === "neon" ? " selected" : ""}>Neon</option>
        <option value="mono"${cfg.palette === "mono" ? " selected" : ""}>Monocromático</option>
      </select>

      ${secTitle("Tipo de Gráfico (Global)")}
      <select data-k="seriesType" style="${inputCss}">
        <option value="auto"${!cfg.seriesType || cfg.seriesType === "auto" ? " selected" : ""}>Padrão do Plugin</option>
        <option value="line"${cfg.seriesType === "line" ? " selected" : ""}>Linha (Line)</option>
        <option value="scatter"${cfg.seriesType === "scatter" ? " selected" : ""}>Dispersão (Scatter)</option>
      </select>

      ${secTitle("Séries (Estilo Individual)")}
      ${seriesHtml}

      ${secTitle("Formatação Numérica")}
      <label style="display:block;margin-bottom:5px;">Estilo
        <select data-k="numberFormat" style="${inputCss};margin-top:2px;">
          <option value="auto"${cfg.numberFormat === "auto" ? " selected" : ""}>Auto</option>
          <option value="number"${cfg.numberFormat === "number" ? " selected" : ""}>Decimal</option>
          <option value="percentage"${cfg.numberFormat === "percentage" ? " selected" : ""}>Percentual (%)</option>
          <option value="currency_brl"${cfg.numberFormat === "currency_brl" || cfg.numberFormat === "currency" ? " selected" : ""}>Moeda (R$)</option>
          <option value="currency_usd"${cfg.numberFormat === "currency_usd" ? " selected" : ""}>Moeda (US$)</option>
          <option value="compact"${cfg.numberFormat === "compact" ? " selected" : ""}>Compacto (mil / mi)</option>
        </select>
      </label>
      <div style="display:grid;grid-template-columns:1fr 1fr 1fr;gap:5px;margin-bottom:5px;">
        <label style="font-size:10.5px;">Dec. mín
          <input type="number" min="0" max="8" data-k="minFractionDigits" value="${cfg.minFractionDigits ?? 0}" style="${inputCss};margin-top:2px;" />
        </label>
        <label style="font-size:10.5px;">Dec. máx
          <input type="number" min="0" max="8" data-k="maxFractionDigits" value="${cfg.maxFractionDigits ?? 2}" style="${inputCss};margin-top:2px;" />
        </label>
        <label style="font-size:10.5px;">Int. mín
          <input type="number" min="1" max="10" data-k="minIntegerDigits" value="${cfg.minIntegerDigits ?? 1}" style="${inputCss};margin-top:2px;" />
        </label>
      </div>
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:5px;margin-bottom:5px;">
        <label style="font-size:10.5px;">Prefixo
          <input type="text" data-k="prefix" value="${escapeHtml(cfg.prefix || "")}" placeholder="ex: ~" style="${inputCss};margin-top:2px;" />
        </label>
        <label style="font-size:10.5px;">Sufixo
          <input type="text" data-k="suffix" value="${escapeHtml(cfg.suffix || "")}" placeholder="ex: pts" style="${inputCss};margin-top:2px;" />
        </label>
      </div>
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:5px;cursor:pointer;">
        <input type="checkbox" data-k="percentMultiply"${cfg.percentMultiply ? " checked" : ""} /> Multiplicar % por 100
      </label>
      <label style="display:block;margin-bottom:5px;">Formato Data
        <select data-k="dateFormat" style="${inputCss};margin-top:2px;">
          <option value="auto"${cfg.dateFormat === "auto" ? " selected" : ""}>Auto</option>
          <option value="dd/mm/yyyy"${cfg.dateFormat === "dd/mm/yyyy" ? " selected" : ""}>DD/MM/YYYY</option>
          <option value="mm/yyyy"${cfg.dateFormat === "mm/yyyy" ? " selected" : ""}>MM/YYYY</option>
          <option value="yyyy-mm-dd"${cfg.dateFormat === "yyyy-mm-dd" ? " selected" : ""}>YYYY-MM-DD</option>
          <option value="dd/mm hh:mm"${cfg.dateFormat === "dd/mm hh:mm" ? " selected" : ""}>DD/MM HH:mm</option>
        </select>
      </label>

      ${secTitle("Exibição")}
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:4px;cursor:pointer;">
        <input type="checkbox" data-k="showLegend"${cfg.showLegend !== false ? " checked" : ""} /> Exibir legenda
      </label>
      <label style="display:block;margin-bottom:5px;">Posição da legenda
        <select data-k="legendPosition" style="${inputCss};margin-top:2px;">
          <option value="top"${cfg.legendPosition === "top" ? " selected" : ""}>Topo</option>
          <option value="bottom"${cfg.legendPosition === "bottom" ? " selected" : ""}>Base</option>
          <option value="right"${cfg.legendPosition === "right" ? " selected" : ""}>Direita</option>
        </select>
      </label>
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:4px;cursor:pointer;">
        <input type="checkbox" data-k="showLabels"${cfg.showLabels ? " checked" : ""} /> Exibir rótulos de dados
      </label>
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:4px;cursor:pointer;">
        <input type="checkbox" data-k="smooth"${cfg.smooth ? " checked" : ""} /> Suavizar curvas
      </label>
      <label style="display:flex;align-items:center;gap:6px;margin-bottom:4px;cursor:pointer;">
        <input type="checkbox" data-k="showGrid"${cfg.showGrid !== false ? " checked" : ""} /> Exibir grade
      </label>
      <label style="display:flex;align-items:center;gap:6px;cursor:pointer;">
        <input type="checkbox" data-k="showDataZoom"${cfg.showDataZoom ? " checked" : ""} /> Exibir slider de zoom
      </label>
    `;

    const notifyConfigChange = () => {
      const viewer = hostEl.closest("perspective-viewer");
      if (viewer) {
        viewer.dispatchEvent(new CustomEvent("perspective-config-update", { bubbles: true }));
      }
    };

    // Global config handlers
    panel.querySelectorAll("[data-k]").forEach((el) => {
      el.onchange = el.oninput = (ev) => {
        if (ev.type === "input" && el.type !== "text" && el.type !== "number") return;
        const k = el.getAttribute("data-k");
        if (el.type === "checkbox") {
          hostEl._pluginConfig[k] = el.checked;
        } else if (el.type === "number") {
          hostEl._pluginConfig[k] = Number(el.value);
        } else {
          hostEl._pluginConfig[k] = el.value;
        }
        if (hostEl._lastView) hostEl.draw(hostEl._lastView);
        notifyConfigChange();
      };
    });

    // Per-series style handlers
    panel.querySelectorAll("[data-series]").forEach((el) => {
      const handler = () => {
        const sName = el.getAttribute("data-series");
        const sk = el.getAttribute("data-sk");
        if (!hostEl._pluginConfig.seriesStyles) hostEl._pluginConfig.seriesStyles = {};
        if (!hostEl._pluginConfig.seriesStyles[sName]) hostEl._pluginConfig.seriesStyles[sName] = {};
        hostEl._pluginConfig.seriesStyles[sName][sk] = el.type === "checkbox" ? el.checked : el.value;
        if (hostEl._lastView) hostEl.draw(hostEl._lastView);
        notifyConfigChange();
      };
      el.onchange = handler;
      if (el.type === "color") el.oninput = handler;
    });

    const resetBtn = panel.querySelector("[data-action='reset']");
    if (resetBtn) {
      resetBtn.onclick = () => {
        hostEl._pluginConfig = defaultPluginStyleConfig();
        renderPanel();
        if (hostEl._lastView) hostEl.draw(hostEl._lastView);
        notifyConfigChange();
      };
    }
  }

  btn.onclick = (e) => {
    e.stopPropagation();
    const opening = panel.style.display === "none";
    if (opening) renderPanel();
    panel.style.display = opening ? "block" : "none";
  };
  panel.addEventListener("click", (e) => e.stopPropagation());

  hostEl.appendChild(btn);
  hostEl.appendChild(panel);
  hostEl._refreshStylePanel = () => {
    if (panel.style.display !== "none") renderPanel();
  };
}

