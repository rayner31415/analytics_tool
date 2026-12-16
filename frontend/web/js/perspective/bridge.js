
window.perspectiveBridge = {
  async createViewer(container, options = {}) {
    const p = perspective || window.perspective;
    if (!p) {
      throw new Error("Perspective is not loaded");
    }

    const viewer = document.createElement("perspective-viewer");
    viewer.style.width = "100%";
    viewer.style.height = "100%";
    viewer.style.display = "block";

    const cfg = options.config ? { ...options.config } : null;
    const targetTheme = cfg?.theme || null;
    if (targetTheme) {
      viewer.setAttribute("theme", targetTheme);
    }
    if (options.palette) {
      this._applyPalette(viewer, options.palette, false);
    }
    container.appendChild(viewer);

    const worker = await p.worker();
    let table = null;
    const firstPanelKey = cfg?.panels ? Object.keys(cfg.panels)[0] : null;
    const expectedTableName = firstPanelKey ? cfg.panels[firstPanelKey].table : "untitled-1";

    if (options.data !== undefined && options.data !== null) {
      table = await worker.table(options.data, { name: expectedTableName });
      if (cfg && (cfg.layout || cfg.panels)) {
        await viewer.load(worker);
      } else {
        await viewer.load(table);
      }
    }

    if (cfg && Object.keys(cfg).length > 0) {
      if (cfg.layout || cfg.panels) {
        const wsCfg = { ...cfg };
        delete wsCfg.theme;
        try {
          await viewer.restoreWorkspace(wsCfg);
        } catch (e) {
          console.warn("restoreWorkspace fallback:", e);
          try {
            await viewer.restore(cfg);
          } catch (_) { }
        }
        if (targetTheme) {
          try {
            await viewer.restore({ theme: targetTheme });
          } catch (_) { }
        }
      } else {
        try {
          await viewer.restore(cfg);
        } catch (e) {
          console.warn("restore fallback:", e);
        }
      }
    } else if (targetTheme) {
      try {
        await viewer.restore({ theme: targetTheme });
      } catch (_) { }
    }

    if (options.palette) {
      this._applyPalette(viewer, options.palette, true);
      if (viewer.shadowRoot) {
        const observer = new MutationObserver(() => {
          this._applyPaletteToShadowFrames(viewer, viewer.__currentPalette || options.palette);
        });
        observer.observe(viewer.shadowRoot, { childList: true, subtree: true });
        viewer.__paletteObserver = observer;
      }
      requestAnimationFrame(() =>
        this._applyPalette(viewer, viewer.__currentPalette || options.palette, true)
      );
    }

    if (typeof options.onConfigChange === "function") {
      viewer.addEventListener("perspective-config-update", async () => {
        try {
          const cfg = await viewer.save();
          options.onConfigChange(JSON.stringify(cfg));
        } catch (_) { }
      });
    }

    return { viewer, worker, table };
  },

  async updateData(handle, data) {
    if (!handle || !handle.worker || !handle.viewer) return;
    if (handle.table) {
      await handle.table.replace(data);
    } else {
      handle.table = await handle.worker.table(data);
      await handle.viewer.load(handle.table);
    }
  },

  async appendData(handle, data) {
    if (!handle || !handle.table) return;
    await handle.table.update(data);
  },

  async restoreConfig(handle, config) {
    if (!handle || !handle.viewer || !config) return;
    if ((config.layout || config.panels) && typeof handle.viewer.restoreWorkspace === "function") {
      await handle.viewer.restoreWorkspace(config);
      return;
    }
    const cleanConfig = { ...config };
    if (cleanConfig.plugin === "Datagrid") {
      delete cleanConfig.plugin_config;
    }
    try {
      await handle.viewer.restore(cleanConfig);
    } catch (_) {
      const fallback = { ...cleanConfig };
      delete fallback.plugin_config;
      await handle.viewer.restore(fallback);
    }
  },

  async restoreWorkspace(handle, config) {
    if (!handle || !handle.viewer || !config) return;
    const cleanConfig = { ...config };
    if (cleanConfig.plugin === "Datagrid") {
      delete cleanConfig.plugin_config;
    }
    try {
      await handle.viewer.restoreWorkspace(cleanConfig);
    } catch (_) {
      const fallback = { ...cleanConfig };
      delete fallback.plugin_config;
      await handle.viewer.restore(fallback);
    }
  },

  async saveConfig(handle) {
    if (!handle || !handle.viewer) return "{}";
    const cfg = await handle.viewer.save();
    return JSON.stringify(cfg);
  },

  async saveWorkspace(handle) {
    if (!handle || !handle.viewer) return "{}";
    const cfg = await handle.viewer.saveWorkspace();
    return JSON.stringify(cfg);
  },

  async reset(handle, all = false) {
    if (!handle || !handle.viewer) return;
    await handle.viewer.reset(all);
  },

  async toggleConfig(handle, force) {
    if (!handle || !handle.viewer) return;
    if (typeof force === "boolean") {
      await handle.viewer.toggleConfig(force);
    } else {
      await handle.viewer.toggleConfig();
    }
  },

  async setTheme(handle, themeName) {
    if (!handle || !handle.viewer) return;
    handle.viewer.setAttribute("theme", themeName);
    await handle.viewer.restore({ theme: themeName });
  },

  setPalette(handle, palette) {
    console.log('Apliquei a po.. da paleta 2');
    if (!handle || !handle.viewer || !palette) return;
    this._applyPalette(handle.viewer, palette);
    if (typeof handle.viewer.restyleElement === "function") {
      handle.viewer.restyleElement();
    }
  },

  _applyPaletteToShadowFrames(viewer, palette) {
    if (!palette || !palette.surface || !viewer || !viewer.shadowRoot) return;
    viewer.shadowRoot.querySelectorAll("regular-layout-frame").forEach((frame) => {
      frame.style.setProperty("--psp--background-color", palette.surface);
    });
  },

  _applyPalette(viewer, palette, shouldRestyle = true) {
    if (!viewer || !palette) return;
    viewer.__currentPalette = palette;
    window.__APP_ECHARTS_PALETTE__ = palette;
    const s = viewer.style;
    if (palette.surface) {
      s.setProperty("--plugin--background", palette.surface);
      s.setProperty("--interface--background", palette.surface);
      s.setProperty("--psp--background-color", palette.surface);
    }
    if (palette.onSurface) {
      s.setProperty("--plugin--color", palette.onSurface);
      s.setProperty("--interface--color", palette.onSurface);
      s.setProperty("--psp--color", palette.onSurface);
    }
    if (palette.primary) {
      s.setProperty("--active--color", palette.primary);
      s.setProperty("--psp-active--color", palette.primary);
      s.setProperty("--psp-charts--series--color", palette.primary);
      s.setProperty("--psp-charts--series-1--color", palette.primary);
      s.setProperty("--psp-datagrid--series-1--color", palette.primary);
    }
    if (palette.secondary) {
      s.setProperty("--chart--secondary", palette.secondary);
      s.setProperty("--psp-charts--series-2--color", palette.secondary);
      s.setProperty("--psp-datagrid--series-2--color", palette.secondary);
    }
    if (palette.tertiary) {
      s.setProperty("--chart--tertiary", palette.tertiary);
      s.setProperty("--psp-charts--series-3--color", palette.tertiary);
      s.setProperty("--psp-datagrid--series-3--color", palette.tertiary);
    }
    if (palette.onSurfaceVariant) {
      s.setProperty("--inactive--color", palette.onSurfaceVariant);
      s.setProperty("--psp-inactive--color", palette.onSurfaceVariant);
    }
    if (palette.outlineVariant) {
      s.setProperty("--border--color", palette.outlineVariant);
      s.setProperty("--psp-inactive--border-color", palette.outlineVariant);
    }
    let styleEl = document.getElementById("perspective-system-theme");
    if (!styleEl) {
      styleEl = document.createElement("style");
      styleEl.id = "perspective-system-theme";
      document.head.appendChild(styleEl);
    }
    styleEl.textContent = `
      perspective-viewer[theme="Pro Light"],
      perspective-viewer[theme="Pro Dark"],
      perspective-viewer {
        ${palette.surface ? `--psp--background-color: ${palette.surface} !important;` : ""}
        ${palette.onSurface ? `--psp--color: ${palette.onSurface} !important;` : ""}
        ${palette.primary ? `--psp-active--color: ${palette.primary} !important;` : ""}
        ${palette.primary ? `--psp-charts--series--color: ${palette.primary} !important;` : ""}
        ${palette.primary ? `--psp-charts--series-1--color: ${palette.primary} !important;` : ""}
        ${palette.primary ? `--psp-datagrid--series-1--color: ${palette.primary} !important;` : ""}
        ${palette.secondary ? `--psp-charts--series-2--color: ${palette.secondary} !important;` : ""}
        ${palette.secondary ? `--psp-datagrid--series-2--color: ${palette.secondary} !important;` : ""}
        ${palette.tertiary ? `--psp-charts--series-3--color: ${palette.tertiary} !important;` : ""}
        ${palette.tertiary ? `--psp-datagrid--series-3--color: ${palette.tertiary} !important;` : ""}
        ${palette.onSurfaceVariant ? `--psp-inactive--color: ${palette.onSurfaceVariant} !important;` : ""}
        ${palette.outlineVariant ? `--psp-inactive--border-color: ${palette.outlineVariant} !important;` : ""}
      }
    `;
    this._applyPaletteToShadowFrames(viewer, palette);
    if (shouldRestyle && typeof viewer.restyleElement === "function") {
      viewer.restyleElement();
    }
  },

  async exportCsv(handle) {
    if (!handle || !handle.viewer) return "";
    const view = await handle.viewer.getView();
    return await view.to_csv();
  },

  async exportJson(handle) {
    if (!handle || !handle.viewer) return "[]";
    const view = await handle.viewer.getView();
    const json = await view.to_json();
    return JSON.stringify(json);
  },

  notifyResize(handle) {
    if (handle && handle.viewer && typeof handle.viewer.notifyResize === "function") {
      handle.viewer.notifyResize();
    }
  },

  async destroy(handle) {
    if (!handle) return;
    try {
      if (handle.viewer) {
        if (handle.viewer.__paletteObserver) {
          handle.viewer.__paletteObserver.disconnect();
          delete handle.viewer.__paletteObserver;
        }
        await handle.viewer.delete();
        handle.viewer.remove();
      }
      if (handle.table) {
        await handle.table.delete();
      }
      if (handle.worker) {
        await handle.worker.terminate();
      }
    } catch (_) { }
  },
};

