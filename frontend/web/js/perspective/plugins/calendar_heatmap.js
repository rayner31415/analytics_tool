import { registerEChartsPerspectivePlugin } from "./echarts_plugin_base.js";
import { COLOR_PALETTES, formatStyledNumber } from "./echarts_style_panel.js";

function pad2(n) {
  return String(n).padStart(2, "0");
}

function parseToIsoDate(raw) {
  if (raw == null || raw === "") return null;
  if (Array.isArray(raw)) {
    for (const part of raw) {
      const parsed = parseToIsoDate(part);
      if (parsed) return parsed;
    }
    return null;
  }

  let d = null;
  if (typeof raw === "number" && Number.isFinite(raw)) {
    // Handle Unix seconds vs milliseconds
    const ms = Math.abs(raw) < 1e11 ? raw * 1000 : raw;
    d = new Date(ms);
  } else {
    const s = String(raw).trim();
    if (!s) return null;
    if (/^\d{4}-\d{2}-\d{2}/.test(s)) {
      return s.slice(0, 10);
    }
    const br = s.match(/^(\d{2})\/(\d{2})\/(\d{4})/);
    if (br) {
      return `${br[3]}-${br[2]}-${br[1]}`;
    }
    const num = Number(s);
    if (Number.isFinite(num) && s !== "") {
      const ms = Math.abs(num) < 1e11 ? num * 1000 : num;
      d = new Date(ms);
    } else {
      d = new Date(s);
    }
  }

  if (!d || Number.isNaN(d.getTime())) return null;
  const y = d.getUTCFullYear();
  if (y < 1900 || y > 2200) return null;
  return `${y}-${pad2(d.getUTCMonth() + 1)}-${pad2(d.getUTCDate())}`;
}

function formatBrDate(iso) {
  const parts = String(iso || "").split("-");
  if (parts.length !== 3) return String(iso ?? "");
  return `${parts[2]}/${parts[1]}/${parts[0]}`;
}

registerEChartsPerspectivePlugin({
  name: "Mapa de Calor (Calendário)",
  configColumnNames: ["date", "value"],
  buildOption({ rows, seriesColumns, pluginConfig = {}, isDark = false }) {
    const sample = rows[0] || {};
    const keys = Object.keys(sample);
    const hasRowPath = keys.includes("__ROW_PATH__");

    // Pick date column: prefer __ROW_PATH__ (Group By), else first key that parses as date
    let dateCol = null;
    if (hasRowPath && rows.some((r) => parseToIsoDate(r.__ROW_PATH__))) {
      dateCol = "__ROW_PATH__";
    } else {
      dateCol =
        keys.find(
          (k) =>
            k !== "__ROW_PATH__" &&
            /date|data|day|dia|dt|timestamp|time/i.test(k) &&
            rows.some((r) => parseToIsoDate(r[k]))
        ) ||
        keys.find((k) => k !== "__ROW_PATH__" && rows.some((r) => parseToIsoDate(r[k]))) ||
        null;
    }

    // Pick all numeric value/split columns (avoid reusing the date column)
    const candidateCols = seriesColumns.filter(
      (c) => c !== dateCol && c !== "__ROW_PATH__"
    );
    const valueCols = candidateCols.length
      ? candidateCols
      : seriesColumns.length
        ? [seriesColumns[0]]
        : keys.filter((k) => k !== dateCol && k !== "__ROW_PATH__").slice(0, 1);

    const textColor = isDark ? "#e2e8f0" : "#1e293b";
    const mutedColor = isDark ? "#94a3b8" : "#64748b";
    const cellBorder = isDark ? "#1e293b" : "#ffffff";
    const splitBorder = isDark ? "#475569" : "#94a3b8";

    if (!dateCol || valueCols.length === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Arraste uma coluna de data para Group By (ou date) e uma métrica numérica.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    const formatSplitLabel = (col) => {
      const parts = String(col).split("|");
      if (parts.length <= 1) return col;
      const metric = parts[parts.length - 1];
      const split = parts.slice(0, -1).join(" | ");
      return `${split} (${metric})`;
    };

    // Aggregate daily totals per series/split column
    const perColTotals = new Map();
    const allYearsSet = new Set();
    let minVal = Infinity;
    let maxVal = -Infinity;

    for (const col of valueCols) {
      const daily = new Map();
      for (const row of rows) {
        const iso = parseToIsoDate(row[dateCol]);
        if (!iso) continue;
        const val = Number(row[col]);
        if (!Number.isFinite(val)) continue;
        const next = (daily.get(iso) || 0) + val;
        daily.set(iso, next);
      }
      if (daily.size > 0) {
        for (const [iso, val] of daily.entries()) {
          allYearsSet.add(iso.slice(0, 4));
          if (val < minVal) minVal = val;
          if (val > maxVal) maxVal = val;
        }
        perColTotals.set(col, daily);
      }
    }

    if (perColTotals.size === 0 || allYearsSet.size === 0) {
      return {
        graphic: {
          type: "text",
          left: "center",
          top: "middle",
          style: {
            text: "Nenhuma data válida encontrada para montar o calendário.",
            fill: mutedColor,
            fontSize: 13,
          },
        },
        series: [],
      };
    }

    if (!Number.isFinite(minVal)) minVal = 0;
    if (!Number.isFinite(maxVal) || maxVal === minVal) maxVal = minVal + 1;

    // Color ramp derived from the active style palette
    const activePalette = COLOR_PALETTES[pluginConfig.palette] || COLOR_PALETTES.emerald;
    const ramp =
      pluginConfig.palette === "mono"
        ? isDark
          ? ["#1e293b", "#475569", "#94a3b8", "#f1f5f9"]
          : ["#f1f5f9", "#cbd5e1", "#64748b", "#0f172a"]
        : [
            isDark ? "#1e293b" : "#ebedf0",
            activePalette[2] || activePalette[0],
            activePalette[0],
            activePalette[1] || activePalette[0],
          ];

    const isSplitMode = perColTotals.size > 1;
    const sortedYears = Array.from(allYearsSet).sort();

    // Build calendar panels:
    // - Single series: stack up to 4 most recent years
    // - Split / multiple series: one calendar per split (up to 6) for the latest year
    const blocks = [];
    if (!isSplitMode) {
      const [[onlyCol, daily]] = Array.from(perColTotals.entries());
      const label = formatSplitLabel(onlyCol);
      for (const year of sortedYears.slice(-4)) {
        const data = Array.from(daily.entries())
          .filter(([iso]) => iso.startsWith(`${year}-`))
          .sort((a, b) => a[0].localeCompare(b[0]));
        blocks.push({ year, label: year, seriesName: `${label} (${year})`, data });
      }
    } else {
      const latestYear = sortedYears[sortedYears.length - 1];
      for (const [col, daily] of Array.from(perColTotals.entries()).slice(0, 6)) {
        const label = formatSplitLabel(col);
        const data = Array.from(daily.entries())
          .filter(([iso]) => iso.startsWith(`${latestYear}-`))
          .sort((a, b) => a[0].localeCompare(b[0]));
        blocks.push({
          year: latestYear,
          label: `${label}\n${latestYear}`,
          seriesName: label,
          data,
        });
      }
    }

    const blockCount = blocks.length;
    const gapPct = blockCount > 3 ? 4 : 6;
    const perBlockPct = Math.max(
      11,
      Math.floor((76 - gapPct * Math.max(0, blockCount - 1)) / blockCount)
    );

    const calendars = blocks.map((blk, idx) => ({
      top: blockCount === 1 ? "middle" : `${8 + idx * (perBlockPct + gapPct)}%`,
      left: isSplitMode ? 120 : 56,
      right: 28,
      cellSize: blockCount === 1 ? ["auto", 20] : blockCount <= 3 ? ["auto", 14] : ["auto", 10],
      range: blk.year,
      splitLine: {
        show: true,
        lineStyle: { color: splitBorder, width: 1.2 },
      },
      itemStyle: {
        borderWidth: 1.5,
        borderColor: cellBorder,
        color: isDark ? "#0f172a" : "#f8fafc",
      },
      dayLabel: {
        firstDay: 0,
        nameMap: ["D", "S", "T", "Q", "Q", "S", "S"],
        color: mutedColor,
        fontSize: blockCount > 3 ? 8 : 10,
      },
      monthLabel: {
        show: idx === 0 || !isSplitMode,
        nameMap: [
          "Jan",
          "Fev",
          "Mar",
          "Abr",
          "Mai",
          "Jun",
          "Jul",
          "Ago",
          "Set",
          "Out",
          "Nov",
          "Dez",
        ],
        color: textColor,
        fontSize: 11,
      },
      yearLabel: {
        show: true,
        position: "left",
        margin: isSplitMode ? 18 : 26,
        formatter: () => blk.label,
        color: textColor,
        fontSize: isSplitMode ? 10 : 12,
        fontWeight: "bold",
      },
    }));

    const series = blocks.map((blk, idx) => ({
      name: blk.seriesName,
      type: "heatmap",
      coordinateSystem: "calendar",
      calendarIndex: idx,
      data: blk.data,
      emphasis: {
        itemStyle: {
          borderColor: textColor,
          borderWidth: 2,
        },
      },
    }));

    return {
      tooltip: {
        position: "top",
        formatter: (params) => {
          const [iso, val] = Array.isArray(params.value) ? params.value : ["", params.value];
          return `<strong>${formatBrDate(iso)}</strong><br/>${params.seriesName}: <strong>${formatStyledNumber(val, pluginConfig)}</strong>`;
        },
      },
      visualMap: {
        min: minVal,
        max: maxVal,
        calculable: true,
        orient: "horizontal",
        left: "center",
        bottom: 10,
        textStyle: { color: textColor, fontSize: 11 },
        formatter: (v) => formatStyledNumber(v, pluginConfig),
        inRange: {
          color: ramp,
        },
      },
      calendar: calendars,
      series,
    };
  },
});

