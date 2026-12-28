import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";
import { COLOR_PALETTES, formatStyledNumber } from "./echarts_style_panel.js";

registerEChartsPerspectivePlugin({
  name: "X/Y (ECharts)",
  configColumnNames: ["x", "y"],
  unaggregated: true,
  buildOption({ rows, seriesColumns, viewConfig = {}, pluginConfig = {}, isDark = false }) {
    const sample = rows[0] || {};
    const keys = Object.keys(sample);
    const mutedColor = isDark ? "#94a3b8" : "#64748b";
    const textColor = isDark ? "#e2e8f0" : "#1e293b";
    const palette = COLOR_PALETTES[pluginConfig.palette] || COLOR_PALETTES.default;

    const groupByCols = Array.isArray(viewConfig.group_by) ? viewConfig.group_by : [];
    const splitByCols = Array.isArray(viewConfig.split_by) ? viewConfig.split_by : [];
    const labelCols = [...splitByCols, ...groupByCols].filter((c) => keys.includes(c));
    const configuredCols = Array.isArray(viewConfig.columns)
      ? viewConfig.columns.filter((c) => keys.includes(c) && !labelCols.includes(c))
      : [];

    const baseNumeric = configuredCols.length > 0
      ? configuredCols
      : seriesColumns.filter((c) => !String(c).includes("|") && !labelCols.includes(c));
    const xCol = baseNumeric[0] || seriesColumns[0] || null;
    const yCols = baseNumeric.length > 1 ? baseNumeric.slice(1) : seriesColumns.slice(1, 2);

    if (!xCol || yCols.length === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Selecione ao menos 2 colunas numéricas (X e Y).",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    // Default to scatter for X/Y; allow global switch to line via Estilo panel
    const defaultType = pluginConfig.seriesType === "line" ? "line" : "scatter";
    const hasSplit = labelCols.length > 0;
    const groups = new Map();

    for (const row of rows) {
      const x = Number(row[xCol]);
      if (!Number.isFinite(x)) continue;

      const splitPrefix = hasSplit
        ? labelCols
            .map((c) => row[c])
            .filter((v) => v != null && v !== "")
            .map(String)
            .join(" / ")
        : "";

      for (const yCol of yCols) {
        const y = Number(row[yCol]);
        if (!Number.isFinite(y)) continue;
        const seriesName = splitPrefix
          ? yCols.length > 1
            ? `${splitPrefix} (${yCol})`
            : splitPrefix
          : yCol;
        if (!groups.has(seriesName)) groups.set(seriesName, []);
        groups.get(seriesName).push([x, y]);
      }
    }

    if (groups.size === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Nenhum par numérico (X, Y) válido encontrado.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    const sStyles = pluginConfig.seriesStyles || {};
    const series = Array.from(groups.entries()).map(([name, pts], idx) => {
      const st = sStyles[name] || {};
      const resolvedType = st.glyph && st.glyph !== "auto" ? st.glyph : defaultType;
      // Sort by X when rendering as line/area so points connect cleanly left-to-right
      const data =
        resolvedType === "line" || resolvedType === "area"
          ? [...pts].sort((a, b) => a[0] - b[0])
          : pts;

      return {
        name,
        type: defaultType,
        smooth: defaultType === "line" ? Boolean(pluginConfig.smooth) : false,
        showSymbol: defaultType === "scatter" || data.length <= 80,
        symbolSize: defaultType === "scatter" ? 8 : 5,
        data,
        itemStyle: {
          color: palette[idx % palette.length],
          opacity: defaultType === "scatter" ? 0.8 : 1,
        },
        lineStyle: {
          width: 2,
          color: palette[idx % palette.length],
        },
      };
    });

    return {
      tooltip: {
        trigger: "item",
        formatter: (params) => {
          const d = Array.isArray(params.value) ? params.value : [];
          return [
            `<strong>${params.seriesName}</strong>`,
            `${xCol}: <strong>${formatStyledNumber(d[0], pluginConfig)}</strong>`,
            `Y: <strong>${formatStyledNumber(d[1], pluginConfig)}</strong>`,
          ].join("<br/>");
        },
      },
      legend: {
        show: pluginConfig.showLegend !== false,
        top: 4,
        textStyle: { color: textColor },
      },
      dataZoom: [
        { type: "inside", xAxisIndex: 0, filterMode: "none" },
        { type: "inside", yAxisIndex: 0, filterMode: "none" },
        ...(pluginConfig.showDataZoom
          ? [{ type: "slider", xAxisIndex: 0, height: 18, bottom: 4 }]
          : []),
      ],
      grid: {
        left: 56,
        right: 28,
        top: 42,
        bottom: pluginConfig.showDataZoom ? 68 : 48,
        containLabel: false,
      },
      xAxis: {
        type: "value",
        name: xCol,
        nameLocation: "middle",
        nameGap: 26,
        nameTextStyle: { color: mutedColor, fontSize: 11 },
        splitLine: { show: pluginConfig.showGrid !== false },
        axisLabel: {
          color: mutedColor,
          formatter: (v) => formatStyledNumber(v, pluginConfig),
        },
      },
      yAxis: {
        type: "value",
        name: yCols.join(", "),
        nameTextStyle: { color: mutedColor, fontSize: 11 },
        splitLine: { show: pluginConfig.showGrid !== false },
        axisLabel: {
          color: mutedColor,
          formatter: (v) => formatStyledNumber(v, pluginConfig),
        },
      },
      series,
    };
  },
});

