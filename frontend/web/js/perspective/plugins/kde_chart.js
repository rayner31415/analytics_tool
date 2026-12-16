import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";

function toNullableNumber(val) {
  if (val === null || val === undefined || val === "") return null;
  const n = Number(val);
  return Number.isFinite(n) ? n : null;
}

function findCol(cols, candidates) {
  const lowerMap = new Map(cols.map((c) => [c.toLowerCase(), c]));
  for (const cand of candidates) {
    if (lowerMap.has(cand)) return lowerMap.get(cand);
  }
  return null;
}

registerEChartsPerspectivePlugin({
  name: "KDE & PDF (Densidade)",
  configColumnNames: ["Densidade"],
  buildOption({ categories, seriesColumns, rows }) {
    const allCols =
      rows && rows.length > 0
        ? Object.keys(rows[0]).filter((k) => k !== "__ROW_PATH__")
        : seriesColumns || [];
    const activeCols =
      seriesColumns && seriesColumns.length > 0 ? seriesColumns : allCols;

    const xCol = findCol(allCols, ["x", "value", "valor", "bin"]);
    const kdeCol = findCol(activeCols, ["kde_density", "kde", "density"]);
    const pdfCol = findCol(activeCols, ["normal_pdf", "pdf"]);

    const xLabels =
      xCol && rows.every((r) => r[xCol] !== undefined && r[xCol] !== null)
        ? rows.map((r) => {
            const v = r[xCol];
            return typeof v === "number" ? Number(v.toFixed(2)) : String(v);
          })
        : categories;

    const series = [];
    const usedCols = new Set();

    if (kdeCol) {
      usedCols.add(kdeCol);
      series.push({
        name: "KDE (Densidade Empírica)",
        type: "line",
        smooth: true,
        showSymbol: false,
        symbol: "none",
        lineStyle: { width: 2.5 },
        areaStyle: { opacity: 0.28 },
        data: rows.map((r) => toNullableNumber(r[kdeCol])),
      });
    }

    if (pdfCol) {
      usedCols.add(pdfCol);
      series.push({
        name: "PDF Normal (Teórica)",
        type: "line",
        smooth: true,
        showSymbol: false,
        symbol: "none",
        lineStyle: { width: 2, type: "dashed" },
        data: rows.map((r) => toNullableNumber(r[pdfCol])),
      });
    }

    if (series.length === 0) {
      for (const col of activeCols) {
        if (usedCols.has(col) || col === xCol) continue;
        series.push({
          name: col,
          type: "line",
          smooth: true,
          showSymbol: false,
          symbol: "none",
          areaStyle: { opacity: 0.2 },
          data: rows.map((r) => toNullableNumber(r[col])),
        });
      }
    }

    return {
      tooltip: {
        trigger: "axis",
        axisPointer: { type: "cross" },
      },
      legend: {
        top: 6,
        type: "scroll",
      },
      grid: {
        left: 56,
        right: 24,
        top: 42,
        bottom: 58,
      },
      xAxis: {
        type: "category",
        boundaryGap: false,
        data: xLabels,
      },
      yAxis: {
        type: "value",
      },
      dataZoom: [
        { type: "inside", start: 0, end: 100 },
        { type: "slider", height: 20, bottom: 8 },
      ],
      series,
    };
  },
});

