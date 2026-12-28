/**
 * ECharts-powered initial splash/loading screen with animated stroke-to-fill
 * typography ("Analytical Tools") and pulsing mini analytical bars.
 * Automatically fades out and disposes when Flutter paints its first frame.
 */
(function () {
  const splashEl = document.getElementById("app-splash-screen");
  const chartEl = document.getElementById("app-splash-echarts");
  if (!splashEl || !chartEl) return;

  let chart = null;
  let disposed = false;

  const isDark =
    window.matchMedia &&
    window.matchMedia("(prefers-color-scheme: dark)").matches;

  const strokeColor = isDark ? "#A8C7FA" : "#0B57D0";
  const accentColor = isDark ? "#6DD58C" : "#00639B";
  const fillGradient = {
    type: "linear",
    x: 0,
    y: 0,
    x2: 1,
    y2: 0,
    colorStops: isDark
      ? [
          { offset: 0, color: "#A8C7FA" },
          { offset: 0.55, color: "#7FCFFF" },
          { offset: 1, color: "#D0BCFF" },
        ]
      : [
          { offset: 0, color: "#0B57D0" },
          { offset: 0.55, color: "#00639B" },
          { offset: 1, color: "#5E35B1" },
        ],
  };

  function initSplashChart() {
    if (disposed || typeof window.echarts === "undefined") return;
    chart = window.echarts.init(chartEl, null, { renderer: "canvas" });

    const fontSize = Math.min(72, Math.max(36, Math.floor(window.innerWidth * 0.065)));

    // 5 subtle animated data-bar accents below the title
    const barCount = 5;
    const barWidth = 8;
    const barGap = 10;
    const totalBarsWidth = barCount * barWidth + (barCount - 1) * barGap;
    const barElements = [];
    for (let i = 0; i < barCount; i++) {
      barElements.push({
        type: "rect",
        x: i * (barWidth + barGap),
        y: 0,
        shape: { width: barWidth, height: 22, r: 4 },
        style: { fill: i % 2 === 0 ? strokeColor : accentColor, opacity: 0.85 },
        originY: 22,
        keyframeAnimation: {
          duration: 950,
          delay: i * 130,
          loop: true,
          keyframes: [
            { percent: 0, scaleY: 0.35, easing: "cubicInOut" },
            { percent: 0.5, scaleY: 1.0, easing: "cubicInOut" },
            { percent: 1, scaleY: 0.35, easing: "cubicInOut" },
          ],
        },
      });
    }

    chart.setOption({
      backgroundColor: "transparent",
      graphic: {
        elements: [
          {
            type: "text",
            left: "center",
            top: "38%",
            style: {
              text: "Analytical Tools",
              fontSize: fontSize,
              fontWeight: 700,
              fontFamily: "system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif",
              lineDash: [0, 200],
              lineDashOffset: 0,
              fill: "transparent",
              stroke: strokeColor,
              lineWidth: 1.6,
            },
            keyframeAnimation: {
              duration: 2800,
              loop: true,
              keyframes: [
                {
                  percent: 0.0,
                  style: {
                    fill: "transparent",
                    lineDashOffset: 0,
                    lineDash: [0, 200],
                  },
                },
                {
                  percent: 0.65,
                  style: {
                    fill: "transparent",
                    lineDashOffset: 200,
                    lineDash: [200, 0],
                  },
                },
                {
                  percent: 0.82,
                  style: {
                    fill: fillGradient,
                    lineDashOffset: 200,
                    lineDash: [200, 0],
                  },
                },
                {
                  percent: 1.0,
                  style: {
                    fill: fillGradient,
                    lineDashOffset: 200,
                    lineDash: [200, 0],
                  },
                },
              ],
            },
          },
          {
            type: "group",
            left: "center",
            top: "68%",
            width: totalBarsWidth,
            height: 22,
            children: barElements,
          },
        ],
      },
    });
  }

  function handleResize() {
    if (chart && !disposed) {
      chart.resize();
    }
  }

  function hideSplash() {
    if (disposed) return;
    disposed = true;
    window.removeEventListener("resize", handleResize);
    splashEl.classList.add("splash-hidden");
    setTimeout(function () {
      if (chart) {
        try {
          chart.dispose();
        } catch (_) {}
        chart = null;
      }
      if (splashEl.parentNode) {
        splashEl.parentNode.removeChild(splashEl);
      }
    }, 450);
  }

  window.__hideAppSplash = hideSplash;
  window.addEventListener("resize", handleResize);
  window.addEventListener("flutter-first-frame", hideSplash, { once: true });

  // Safety fallback in case flutter-first-frame already fired or is delayed
  setTimeout(function () {
    if (document.querySelector("flt-glass-pane, flutter-view")) {
      hideSplash();
    }
  }, 8000);

  if (typeof window.echarts !== "undefined") {
    initSplashChart();
  } else {
    window.addEventListener("load", initSplashChart, { once: true });
  }
})();

