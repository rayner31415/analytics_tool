import {
  applyStyledConfigToOption,
  defaultPluginStyleConfig,
  formatStyledNumber,
  mountEChartsStylePanel,
} from "./echarts_style_panel.js";

/**
 * Modular data-structuring helper for Perspective -> ECharts plugins.
 * Extracts X-axis (group_by), Y-axis (columns), and series splits (split_by)
 * from `view.to_json()` output for series, hierarchy, and heatmap charts.
 */
export function buildChartData(json, config = {}, chartKind = "series") {
  const rows = Array.isArray(json) ? json : [];
  const groupBy = Array.isArray(config.group_by) ? config.group_by : [];
  const splitBy = Array.isArray(config.split_by) ? config.split_by : [];
  const metrics = Array.isArray(config.columns) ? config.columns : [];

  console.log(json);
  console.log(rows);

  const dataRows = rows.filter(
    (r) => !Array.isArray(r.__ROW_PATH__) || r.__ROW_PATH__.length > 0 || groupBy.length === 0
  );

  const xLabels = dataRows.map((r, i) =>
    Array.isArray(r.__ROW_PATH__) && r.__ROW_PATH__.length > 0
      ? r.__ROW_PATH__.join(" / ")
      : `#${i + 1}`
  );

  const sample = dataRows[0] || {};
  const valueKeys = Object.keys(sample).filter((k) => k !== "__ROW_PATH__");

  const series = valueKeys.map((key) => {
    const parts = key.split("|");
    const metric = parts.length > 1 ? parts[parts.length - 1] : key;
    const split = parts.length > 1 ? parts.slice(0, -1).join(" | ") : "";
    return {
      name: split ? `${split} (${metric})` : metric,
      split,
      metric,
      data: dataRows.map((r) => {
        const v = Number(r[key]);
        return Number.isFinite(v) ? v : 0;
      }),
    };
  });

  if (chartKind === "hierarchy" || chartKind === "pie") {
    const firstKey = valueKeys[0];
    const items = dataRows.map((r, i) => ({
      name: xLabels[i],
      value: firstKey ? Number(r[firstKey]) || 0 : 0,
    }));
    return { xLabels, series, items, groupBy, splitBy, metrics };
  }

  if (chartKind === "heatmap") {
    const yCategories = series.map((s) => s.name);
    const points = [];
    series.forEach((s, yIdx) => {
      s.data.forEach((val, xIdx) => {
        points.push([xIdx, yIdx, val]);
      });
    });
    return {
      xCategories: xLabels,
      yCategories,
      points,
      series,
      groupBy,
      splitBy,
      metrics,
    };
  }

  return {
    xLabels,
    xAxisName: groupBy.join(" / "),
    yAxisName: metrics.join(", "),
    series,
    groupBy,
    splitBy,
    metrics,
  };
}

/**
 * Builds hierarchical `{ name, value, children }` tree data for Treemap & Sunburst
 * from Perspective `__ROW_PATH__` or fallback categorical columns.
 */
export function buildHierarchicalData(rows, config = {}, fallbackLevels) {
  const list = Array.isArray(rows) ? rows : [];
  const levels = fallbackLevels || [
    "sector",
    "subsector",
    "strategy",
    "symbol",
    "category",
    "product",
    "region",
  ];
  const metrics = Array.isArray(config.columns) ? config.columns : [];
  const sample = list[0] || {};
  const valueKey =
    metrics[0] ||
    Object.keys(sample).find(
      (k) => k !== "__ROW_PATH__" && typeof sample[k] === "number"
    ) ||
    "volume";

  const hasRowPath = list.some(
    (r) => Array.isArray(r.__ROW_PATH__) && r.__ROW_PATH__.length > 0
  );
  const root = { children: new Map() };

  function getVal(row) {
    const raw =
      row[valueKey] ?? row.volume ?? row.size ?? row.sales ?? row.value ?? 0;
    const n = Number(raw);
    return Number.isFinite(n) ? n : 0;
  }

  function insertPath(pathArray, row) {
    let current = root;
    const val = getVal(row);
    for (let i = 0; i < pathArray.length; i++) {
      const key = String(pathArray[i] ?? "Outros");
      if (!current.children.has(key)) {
        current.children.set(key, { name: key, value: 0, children: new Map() });
      }
      const node = current.children.get(key);
      if (i === pathArray.length - 1) {
        node.value = Math.max(node.value, val);
      }
      current = node;
    }
  }

  if (hasRowPath) {
    for (const r of list) {
      if (Array.isArray(r.__ROW_PATH__) && r.__ROW_PATH__.length > 0) {
        insertPath(r.__ROW_PATH__, r);
      }
    }
  } else {
    for (const r of list) {
      let dynamicPath = levels
        .map((col) => r[col])
        .filter((v) => v !== undefined && v !== null && v !== "");
      if (dynamicPath.length === 0) dynamicPath = ["Outros"];
      let curr = root;
      const val = getVal(r) || 1;
      for (const lvl of dynamicPath) {
        const key = String(lvl);
        if (!curr.children.has(key)) {
          curr.children.set(key, { name: key, value: 0, children: new Map() });
        }
        const target = curr.children.get(key);
        target.value += val;
        curr = target;
      }
    }
  }

  function formatTree(nodeMap) {
    const result = [];
    nodeMap.forEach((node) => {
      const item = { name: node.name };
      if (node.children.size > 0) {
        item.children = formatTree(node.children);
      } else {
        item.value = Math.max(1, Math.round(node.value));
      }
      result.push(item);
    });
    return result;
  }

  return formatTree(root.children);
}

const PLUGIN_ICONS = {
  "Área (Linha do Tempo)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><path d="M4 16l4-6 4 3 4-7 4 4v6H4z" fill="#000" fill-opacity="0.28"/></svg>`,
  "Linha com Banda de Confiança": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><path d="M4 14l5-4 5 2 6-6v6l-6 4-5-2-5 3z" fill="#000" fill-opacity="0.22" stroke="none"/><path d="M4 15.5l5-3.5 5 2 6-5"/></svg>`,
  "Barras Verticais": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><rect x="6" y="12" width="3" height="8" fill="#000"/><rect x="11" y="7" width="3" height="13" fill="#000"/><rect x="16" y="10" width="3" height="10" fill="#000"/></svg>`,
  "Barras com Rótulos": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><rect x="6" y="11" width="3" height="9" fill="#000"/><rect x="11" y="6" width="3" height="14" fill="#000"/><rect x="16" y="9" width="3" height="11" fill="#000"/><path d="M6 8h3M11 3.5h3M16 6.5h3"/></svg>`,
  "Barras Empilhadas 100%": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><rect x="6" y="6" width="3" height="14"/><rect x="6" y="13" width="3" height="7" fill="#000"/><rect x="11" y="6" width="3" height="14"/><rect x="11" y="10" width="3" height="10" fill="#000"/><rect x="16" y="6" width="3" height="14"/><rect x="16" y="15" width="3" height="5" fill="#000"/></svg>`,
  "Barras Empilhadas + Variação": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><rect x="5.5" y="11" width="3" height="9" fill="#000"/><rect x="11" y="8" width="3" height="12" fill="#000"/><rect x="16.5" y="6" width="3" height="14" fill="#000"/><path d="M8.5 11L11 8M14 8l2.5-2" stroke-dasharray="2 1.5"/></svg>`,
  "Cascata (Waterfall)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><rect x="5.5" y="13" width="3" height="7" fill="#000"/><rect x="10.5" y="8" width="3" height="5" fill="#000"/><rect x="15.5" y="8" width="3" height="8"/></svg>`,
  "Barras Horizontais Empilhadas": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><rect x="3" y="6" width="14" height="3"/><rect x="3" y="6" width="8" height="3" fill="#000"/><rect x="3" y="11" width="17" height="3"/><rect x="3" y="11" width="11" height="3" fill="#000"/><rect x="3" y="16" width="11" height="3"/><rect x="3" y="16" width="6" height="3" fill="#000"/></svg>`,
  "Rosca (Doughnut)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8"><circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="4"/><path d="M12 4v4M19 15l-3.5-2"/></svg>`,
  "Radar": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><polygon points="12,3 20,9 17,19 7,19 4,9"/><polygon points="12,7 16,10 15,16 9,16 8,10" fill="#000" fill-opacity="0.25"/><path d="M12 3v16M4 9l16 0"/></svg>`,
  "Treemap Hierárquico": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><rect x="3" y="4" width="18" height="16"/><path d="M11 4v16M11 12h10M16 12v8"/></svg>`,
  "Sunburst (Explosão Solar)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="2"/><path d="M12 3.5v6.5M12 14v6.5M3.5 12h6.5M14 12h6.5"/></svg>`,
  "Mapa de Calor": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.4"><rect x="4" y="4" width="5" height="5" fill="#000" fill-opacity="0.2"/><rect x="9.5" y="4" width="5" height="5" fill="#000" fill-opacity="0.6"/><rect x="15" y="4" width="5" height="5" fill="#000"/><rect x="4" y="9.5" width="5" height="5" fill="#000" fill-opacity="0.6"/><rect x="9.5" y="9.5" width="5" height="5" fill="#000"/><rect x="15" y="9.5" width="5" height="5" fill="#000" fill-opacity="0.4"/><rect x="4" y="15" width="5" height="5" fill="#000" fill-opacity="0.3"/><rect x="9.5" y="15" width="5" height="5" fill="#000" fill-opacity="0.5"/><rect x="15" y="15" width="5" height="5" fill="#000" fill-opacity="0.8"/></svg>`,
  "Mapa de Calor (Matriz)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.4"><rect x="4" y="4" width="16" height="16"/><path d="M4 9.3h16M4 14.6h16M9.3 4v16M14.6 4v16"/><rect x="9.3" y="9.3" width="5.3" height="5.3" fill="#000"/></svg>`,
  "Mapa de Calor (Calendário)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.4"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/><rect x="6.5" y="13" width="3" height="3" fill="#000" fill-opacity="0.3"/><rect x="10.5" y="13" width="3" height="3" fill="#000" fill-opacity="0.7"/><rect x="14.5" y="13" width="3" height="3" fill="#000"/><rect x="6.5" y="17" width="3" height="2" fill="#000" fill-opacity="0.6"/></svg>`,
  "Forecast (Real / Ajustado / Previsão)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><path d="M4 16l4-5 4 2 2-3"/><path d="M14 10l3-2 4-3" stroke-dasharray="2.2 1.8"/></svg>`,
  "KDE & PDF (Densidade)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><path d="M4 19C7 19 8.5 6 12 6s5 13 8 13" fill="#000" fill-opacity="0.22"/></svg>`,
  "KDE 2D (Contorno)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><ellipse cx="12.5" cy="11.5" rx="7" ry="5.5"/><ellipse cx="12.5" cy="11.5" rx="4.2" ry="3.2"/><ellipse cx="12.5" cy="11.5" rx="1.8" ry="1.3"/></svg>`,
  "Data Clustering (Scatter)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.4"><path d="M3 20h18M3 4v16"/><circle cx="8" cy="14" r="2.2" fill="#000" fill-opacity="0.3"/><circle cx="10.5" cy="11.5" r="1.4" fill="#000" fill-opacity="0.3"/><circle cx="15.5" cy="8.5" r="3" fill="#000" fill-opacity="0.75"/><circle cx="18" cy="12" r="1.7" fill="#000" fill-opacity="0.75"/><circle cx="12.5" cy="16.5" r="1.9" fill="#000"/></svg>`,
  "Y Line (ECharts)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.7"><path d="M3 20h18M3 4v16"/><path d="M4 15l4-5 4 3 4-7 4 4"/></svg>`,
  "X/Y (ECharts)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6"><path d="M3 20h18M3 4v16"/><circle cx="7" cy="15" r="1.6" fill="#000"/><circle cx="11" cy="10" r="1.6" fill="#000"/><circle cx="15" cy="13" r="1.6" fill="#000"/><circle cx="18" cy="7" r="1.6" fill="#000"/><path d="M7 15L11 10l4 3 3-6" stroke-dasharray="2 1.8" stroke-width="1.1"/></svg>`,
  "Boxplot (ECharts)": `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.5"><path d="M3 20h18M3 4v16"/><line x1="9" y1="6" x2="9" y2="9"/><line x1="9" y1="15" x2="9" y2="18"/><line x1="7" y1="6" x2="11" y2="6"/><line x1="7" y1="18" x2="11" y2="18"/><rect x="6.5" y="9" width="5" height="6" fill="#000" fill-opacity="0.2"/><line x1="6.5" y1="12" x2="11.5" y2="12"/><line x1="16.5" y1="4.5" x2="16.5" y2="7.5"/><line x1="16.5" y1="13.5" x2="16.5" y2="16.5"/><line x1="14.5" y1="4.5" x2="18.5" y2="4.5"/><line x1="14.5" y1="16.5" x2="18.5" y2="16.5"/><rect x="14" y="7.5" width="5" height="6" fill="#000" fill-opacity="0.2"/><line x1="14" y1="10.5" x2="19" y2="10.5"/></svg>`,
};

const DEFAULT_ECHARTS_ICON = PLUGIN_ICONS["Barras Verticais"];

export function registerEChartsPerspectivePlugin({
  name,
  buildOption,
  configColumnNames = ["X Axis", "Y Axis", "Values"],
  icon = PLUGIN_ICONS[name] || DEFAULT_ECHARTS_ICON,
  unaggregated = false,
}) {
  const slug = name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
  const tagName = `perspective-viewer-echarts-${slug}`;

  if (customElements.get(tagName)) return;

  class EChartsPerspectivePlugin extends HTMLElement {
    constructor() {
      super();
      this._chart = null;
      this._container = null;
      this._lastView = null;
      this._pluginConfig = defaultPluginStyleConfig();
    }

    get name() {
      return name;
    }

    get select_mode() {
      return "select";
    }

    get min_config_columns() {
      return 1;
    }

    get config_column_names() {
      return configColumnNames;
    }

    connectedCallback() {
      this.style.display = "block";
      this.style.width = "100%";
      this.style.height = "100%";
      this.style.position = "relative";
    }

    async resize() {
      this.style.display = "block";
      this.style.width = "100%";
      this.style.height = "100%";
      this._chart?.resize();
    }

    async draw(view) {
      this._lastView = view;
      this.style.display = "block";
      this.style.width = "100%";
      this.style.height = "100%";
      this.style.position = "relative";
      if (!this._container) {
        this._container = document.createElement("div");
        this._container.style.width = "100%";
        this._container.style.height = "100%";
        this.appendChild(this._container);
        this._mountSettingsButton();
      }

      if (!this._chart && window.echarts) {
        this._chart = window.echarts.init(this._container);
        if (!this._resizeObserver && typeof ResizeObserver !== "undefined") {
          this._resizeObserver = new ResizeObserver(() => {
            this._chart?.resize();
          });
          this._resizeObserver.observe(this);
        }
      }

      const viewer = this.closest("perspective-viewer");
      let activeViewCfg = {};
      if (viewer) {
        try {
          if (typeof viewer.getViewConfig === "function") {
            activeViewCfg = (await viewer.getViewConfig()) || {};
          } else if (typeof viewer.save === "function") {
            activeViewCfg = (await viewer.save()) || {};
          }
        } catch (_) {}
      }

      let rows = [];
      if (unaggregated && viewer && typeof viewer.getTable === "function") {
        const gb = Array.isArray(activeViewCfg.group_by) ? activeViewCfg.group_by : [];
        const sb = Array.isArray(activeViewCfg.split_by) ? activeViewCfg.split_by : [];
        const cols = Array.isArray(activeViewCfg.columns) ? activeViewCfg.columns : [];
        if (gb.length > 0 || sb.length > 0) {
          let flatView = null;
          try {
            const tbl = await viewer.getTable();
            const wantedCols = Array.from(new Set([...cols, ...gb, ...sb].filter(Boolean)));
            flatView = await tbl.view({
              ...(wantedCols.length > 0 ? { columns: wantedCols } : {}),
              ...(Array.isArray(activeViewCfg.filter) && activeViewCfg.filter.length > 0
                ? { filter: activeViewCfg.filter }
                : {}),
              ...(Array.isArray(activeViewCfg.sort) && activeViewCfg.sort.length > 0
                ? { sort: activeViewCfg.sort }
                : {}),
            });
            rows = await flatView.to_json({ end_row: 2500 });
          } catch (_) {
            rows = await view.to_json({ end_row: 2500 });
          } finally {
            try {
              await flatView?.delete();
            } catch (_) {}
          }
        } else {
          rows = await view.to_json({ end_row: 2500 });
        }
      } else {
        rows = await view.to_json({ end_row: 2500 });
      }
      if (!this._chart || !rows || rows.length === 0) return;

      const sample = rows[0];
      const keys = Object.keys(sample);
      const hasRowPath = keys.includes("__ROW_PATH__");

      const numericCols = keys.filter(
        (k) =>
          k !== "__ROW_PATH__" &&
          rows.some((r) => typeof r[k] === "number" && Number.isFinite(r[k]))
      );
      const categoryCol = hasRowPath
        ? "__ROW_PATH__"
        : keys.find((k) => !numericCols.includes(k)) || keys[0];

      const categories = rows.map((r) => {
        const val = r[categoryCol];
        return Array.isArray(val) ? val.join(" / ") : String(val ?? "");
      });

      const seriesColumns =
        numericCols.length > 0 ? numericCols : [keys[keys.length - 1]];

      const styles = viewer ? getComputedStyle(viewer) : null;
      const primary = styles?.getPropertyValue("--active--color").trim() || "#0B57D0";
      const secondary = styles?.getPropertyValue("--chart--secondary").trim() || "#00639B";
      const tertiary = styles?.getPropertyValue("--chart--tertiary").trim() || "#146C2E";
      const onSurface = styles?.getPropertyValue("--plugin--color").trim() || "#1F1F1F";

      const chartData = buildChartData(rows, activeViewCfg);
      const formattedCategories = categories.map((c) => this._formatCategory(c));
      const option = buildOption({
        categories: formattedCategories,
        seriesColumns,
        rows,
        viewConfig: activeViewCfg,
        chartData: { ...chartData, xLabels: formattedCategories },
        pluginConfig: this._pluginConfig,
        isDark:
          viewer?.getAttribute("theme")?.toLowerCase().includes("dark") ??
          false,
      });

      const finalOption = {
        backgroundColor: "transparent",
        color: [primary, secondary, tertiary, "#E37400", "#7B1FA2"],
        textStyle: { color: onSurface },
        ...option,
      };

      finalOption.backgroundColor = "transparent";
      this._applyPluginConfig(finalOption);
      this._chart.setOption(finalOption, true);
      requestAnimationFrame(() => this._chart?.resize());
    }

    async update(view) {
      await this.draw(view);
    }

    async resize() {
      this._chart?.resize();
    }

    async delete() {
      this._chart?.dispose();
      this._chart = null;
    }

    get_static_config() {
      return {
        name: this.name,
        category: "ECharts",
        config_column_names: configColumnNames,
      };
    }

    _formatCategory(val) {
      const df = this._pluginConfig.dateFormat;
      if (!df || df === "auto" || val == null) return String(val ?? "");
      const num = Number(val);
      const d =
        Number.isFinite(num) && String(val).trim() !== ""
          ? new Date(num)
          : new Date(val);
      if (Number.isNaN(d.getTime())) return String(val);
      const pad = (n) => String(n).padStart(2, "0");
      const yyyy = d.getFullYear();
      const mm = pad(d.getMonth() + 1);
      const dd = pad(d.getDate());
      const hh = pad(d.getHours());
      const mi = pad(d.getMinutes());
      switch (df) {
        case "dd/mm/yyyy":
          return `${dd}/${mm}/${yyyy}`;
        case "mm/yyyy":
          return `${mm}/${yyyy}`;
        case "yyyy-mm-dd":
          return `${yyyy}-${mm}-${dd}`;
        case "dd/mm hh:mm":
          return `${dd}/${mm} ${hh}:${mi}`;
        default:
          return String(val);
      }
    }

    _formatNumber(val) {
      return formatStyledNumber(val, this._pluginConfig);
    }

    _applyPluginConfig(opt) {
      if (Array.isArray(opt.series)) {
        this._lastSeriesNames = opt.series
          .filter((s) => s && s.stack !== "confidence-band" && !s.silent && s.name)
          .map((s) => s.name);
      }
      applyStyledConfigToOption(opt, this._pluginConfig, (v) => this._formatNumber(v));
      if (typeof this._refreshStylePanel === "function") {
        this._refreshStylePanel();
      }
    }

    _mountSettingsButton() {
      this._pluginConfig = { ...defaultPluginStyleConfig(), ...(this._pluginConfig || {}) };
      mountEChartsStylePanel(this);
    }

    save() {
      try {
        return JSON.parse(JSON.stringify(this._pluginConfig || defaultPluginStyleConfig()));
      } catch (_) {
        return { ...defaultPluginStyleConfig(), ...(this._pluginConfig || {}) };
      }
    }

    restore(config) {
      if (config && typeof config === "object") {
        const nextSeries =
          config.seriesStyles && typeof config.seriesStyles === "object"
            ? JSON.parse(JSON.stringify(config.seriesStyles))
            : this._pluginConfig?.seriesStyles && typeof this._pluginConfig.seriesStyles === "object"
              ? { ...this._pluginConfig.seriesStyles }
              : {};
        this._pluginConfig = {
          ...defaultPluginStyleConfig(),
          ...(this._pluginConfig || {}),
          ...config,
          seriesStyles: nextSeries,
        };
      }
      if (typeof this._refreshStylePanel === "function") {
        this._refreshStylePanel();
      }
      if (this._lastView) {
        void this.draw(this._lastView);
      }
    }
  }

  customElements.define(tagName, EChartsPerspectivePlugin);
  customElements.whenDefined("perspective-viewer").then(() => {
    const pv = customElements.get("perspective-viewer");
    if (pv && typeof pv.registerPlugin === "function") {
      pv.registerPlugin(tagName);
    }
    injectPluginIconStyle(tagName, name, icon);
  });
}


export function injectPluginIconStyle(tagName, pluginName, icon) {
  const resolvedIcon = icon || PLUGIN_ICONS[pluginName] || DEFAULT_ECHARTS_ICON;
  const maskUrl = resolvedIcon.trim().startsWith("<svg")
    ? `url("data:image/svg+xml,${encodeURIComponent(resolvedIcon.trim())}")`
    : resolvedIcon;

  const styleId = `pv-plugin-style-${tagName}`;
  const cssRule = `
    .plugin-select-item[data-plugin="${pluginName}"] .icon {
      background-color: transparent !important;
      background-image: none !important;
      display: inline-flex !important;
      align-items: center !important;
      justify-content: center !important;
    }
    .plugin-select-item[data-plugin="${pluginName}"] .icon::before {
      content: "" !important;
      display: inline-block !important;
      width: 24px !important;
      height: 24px !important;
      background-image: none !important;
      background-color: currentColor !important;
      -webkit-mask-image: ${maskUrl} !important;
      mask-image: ${maskUrl} !important;
      -webkit-mask-repeat: no-repeat !important;
      mask-repeat: no-repeat !important;
      -webkit-mask-position: center !important;
      mask-position: center !important;
      -webkit-mask-size: 22px 22px !important;
      mask-size: 22px 22px !important;
    }
  `;

  function applyToRoot(root) {
    if (!root) return;
    root.querySelectorAll("perspective-viewer").forEach((viewer) => {
      if (viewer.shadowRoot && !viewer.shadowRoot.getElementById(styleId)) {
        const style = document.createElement("style");
        style.id = styleId;
        style.textContent = cssRule;
        viewer.shadowRoot.appendChild(style);
      }
    });
    root.querySelectorAll("*").forEach((el) => {
      if (el.shadowRoot) applyToRoot(el.shadowRoot);
    });
  }

  applyToRoot(document);
  setInterval(() => applyToRoot(document), 1500);
}
