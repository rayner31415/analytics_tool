
window.perspectiveBridge = {
  _isEChartsPlugin(el) {
    return Boolean(
      el &&
      typeof el.tagName === "string" &&
      el.tagName.startsWith("PERSPECTIVE-VIEWER-ECHARTS-")
    );
  },

  _findEChartsPluginElements(viewer) {
    if (!viewer) return [];
    const found = [];
    const seen = new Set();
    const visit = (root) => {
      if (!root || typeof root.querySelectorAll !== "function") return;
      root.querySelectorAll("*").forEach((el) => {
        if (this._isEChartsPlugin(el) && !seen.has(el)) {
          seen.add(el);
          found.push(el);
        }
        if (el.shadowRoot) visit(el.shadowRoot);
      });
    };
    visit(viewer);
    if (viewer.shadowRoot) visit(viewer.shadowRoot);
    return found;
  },

  _enrichSavedConfig(viewer, cfg) {
    if (!viewer || !cfg || typeof cfg !== "object") return cfg;
    const plugins = this._findEChartsPluginElements(viewer);
    if (plugins.length === 0) return cfg;

    const readPluginCfg = (el) => {
      if (!el) return null;
      try {
        if (typeof el.save === "function") {
          const raw = el.save();
          if (raw && typeof raw === "object" && typeof raw.then !== "function") {
            return JSON.parse(JSON.stringify(raw));
          }
        }
        if (el._pluginConfig && typeof el._pluginConfig === "object") {
          return JSON.parse(JSON.stringify(el._pluginConfig));
        }
      } catch (_) {}
      return null;
    };

    if (cfg.panels && typeof cfg.panels === "object") {
      for (const [panelKey, panelCfg] of Object.entries(cfg.panels)) {
        if (!panelCfg || typeof panelCfg !== "object") continue;
        const hasExisting =
          panelCfg.plugin_config &&
          typeof panelCfg.plugin_config === "object" &&
          Object.keys(panelCfg.plugin_config).length > 0;
        if (hasExisting) continue;
        const target =
          plugins.find((el) => el.getAttribute("slot") === panelKey) ||
          plugins.find((el) => el.name === panelCfg.plugin) ||
          (plugins.length === 1 ? plugins[0] : null);
        const saved = readPluginCfg(target);
        if (saved && Object.keys(saved).length > 0) {
          panelCfg.plugin_config = saved;
        }
      }
      return cfg;
    }

    const hasExisting =
      cfg.plugin_config &&
      typeof cfg.plugin_config === "object" &&
      Object.keys(cfg.plugin_config).length > 0;
    if (!hasExisting) {
      const target =
        plugins.find((el) => el.name === cfg.plugin) ||
        (plugins.length === 1 ? plugins[0] : null);
      const saved = readPluginCfg(target);
      if (saved && Object.keys(saved).length > 0) {
        cfg.plugin_config = saved;
      }
    }
    return cfg;
  },

  _applyPluginConfigs(viewer, cfg) {
    if (!viewer || !cfg || typeof cfg !== "object") return;
    const entries = [];
    if (cfg.panels && typeof cfg.panels === "object") {
      for (const [panelKey, panelCfg] of Object.entries(cfg.panels)) {
        if (
          panelCfg &&
          typeof panelCfg === "object" &&
          panelCfg.plugin_config &&
          typeof panelCfg.plugin_config === "object" &&
          Object.keys(panelCfg.plugin_config).length > 0
        ) {
          entries.push({
            slot: panelKey,
            plugin: panelCfg.plugin,
            config: JSON.parse(JSON.stringify(panelCfg.plugin_config)),
          });
        }
      }
    } else if (
      cfg.plugin_config &&
      typeof cfg.plugin_config === "object" &&
      Object.keys(cfg.plugin_config).length > 0
    ) {
      entries.push({
        slot: null,
        plugin: cfg.plugin,
        config: JSON.parse(JSON.stringify(cfg.plugin_config)),
      });
    }
    if (entries.length === 0) return;

    const applied = new Set();
    const tryApply = (attempt = 0) => {
      if (!viewer.isConnected) return;
      const plugins = this._findEChartsPluginElements(viewer);
      for (let i = 0; i < entries.length; i++) {
        if (applied.has(i)) continue;
        const entry = entries[i];
        const target =
          (entry.slot && plugins.find((el) => el.getAttribute("slot") === entry.slot)) ||
          (entry.plugin && plugins.find((el) => el.name === entry.plugin)) ||
          (entries.length === 1 && plugins.length === 1 ? plugins[0] : null);
        if (target && typeof target.restore === "function") {
          try {
            target.restore(entry.config);
            applied.add(i);
          } catch (_) {}
        }
      }
      if (applied.size < entries.length && attempt < 20) {
        setTimeout(() => tryApply(attempt + 1), 80);
      }
    };
    tryApply(0);
  },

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
      let tableData = options.data;
      if (tableData instanceof Uint8Array) {
        tableData = tableData.buffer.slice(
          tableData.byteOffset,
          tableData.byteOffset + tableData.byteLength
        );
      } else if (ArrayBuffer.isView(tableData) && tableData.buffer) {
        tableData = tableData.buffer.slice(
          tableData.byteOffset,
          tableData.byteOffset + tableData.byteLength
        );
      }
      table = await worker.table(tableData, { name: expectedTableName });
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
        if (cfg.columns_config && typeof cfg.columns_config === "object") {
          try {
            await viewer.restore({ columns_config: cfg.columns_config });
          } catch (_) { }
        }
      }
    } else if (targetTheme) {
      try {
        await viewer.restore({ theme: targetTheme });
      } catch (_) { }
    }

    if (cfg) {
      this._applyPluginConfigs(viewer, cfg);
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
          this._enrichSavedConfig(viewer, cfg);
          options.onConfigChange(JSON.stringify(cfg));
        } catch (_) { }
      });
    }

    if (typeof options.onDataUpdate === "function" && table) {
      let updateView = null;
      let updateTimer = null;
      let ignoreFirst = true;
      try {
        updateView = await table.view();
        updateView.on_update(() => {
          if (ignoreFirst) {
            ignoreFirst = false;
            return;
          }
          if (updateTimer) clearTimeout(updateTimer);
          updateTimer = setTimeout(() => {
            options.onDataUpdate();
          }, 300);
        });
      } catch (_) { }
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
      this._applyPluginConfigs(handle.viewer, config);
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
    this._applyPluginConfigs(handle.viewer, config);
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
    this._applyPluginConfigs(handle.viewer, config);
  },

  async saveConfig(handle) {
    if (!handle || !handle.viewer) return "{}";
    const cfg = await handle.viewer.save();
    this._enrichSavedConfig(handle.viewer, cfg);
    return JSON.stringify(cfg);
  },

  async getColumns(handle) {
    if (!handle) return "[]";
    try {
      if (handle.table && typeof handle.table.columns === "function") {
        const cols = await handle.table.columns();
        if (Array.isArray(cols) && cols.length > 0) {
          return JSON.stringify(cols.map(String));
        }
      }
      if (handle.viewer && typeof handle.viewer.getTable === "function") {
        const tbl = await handle.viewer.getTable();
        if (tbl && typeof tbl.columns === "function") {
          const cols = await tbl.columns();
          if (Array.isArray(cols) && cols.length > 0) {
            return JSON.stringify(cols.map(String));
          }
        }
      }
      if (handle.viewer) {
        const cfg = await handle.viewer.save();
        if (cfg && Array.isArray(cfg.columns)) {
          return JSON.stringify(cfg.columns.map(String));
        }
      }
    } catch (_) {}
    return "[]";
  },

  async getSchema(handle) {
    if (!handle) return "{}";
    try {
      const tbl = handle.table || (handle.viewer && typeof handle.viewer.getTable === "function" ? await handle.viewer.getTable() : null);
      if (tbl && typeof tbl.schema === "function") {
        const schema = await tbl.schema();
        if (schema && typeof schema === "object") {
          const out = {};
          for (const [k, v] of Object.entries(schema)) {
            out[String(k)] = String(v).toLowerCase();
          }
          return JSON.stringify(out);
        }
      }
    } catch (_) {}
    return "{}";
  },

  async getDistinctValues(handle, column, maxValues = 200) {
    if (!handle || !column) return "[]";
    try {
      const tbl = handle.table || (handle.viewer && typeof handle.viewer.getTable === "function" ? await handle.viewer.getTable() : null);
      if (!tbl || typeof tbl.view !== "function") return "[]";
      const view = await tbl.view({ group_by: [column], columns: [] });
      try {
        const colData = await view.to_columns();
        const raw = colData["__ROW_PATH__"] || [];
        const unique = [];
        const seen = new Set();
        for (const item of raw) {
          if (!Array.isArray(item) || item.length === 0) continue;
          const val = item[0];
          if (val === null || val === undefined || val === "") continue;
          const str = String(val);
          if (!seen.has(str)) {
            seen.add(str);
            unique.push(str);
            if (unique.length >= maxValues) break;
          }
        }
        unique.sort((a, b) => a.localeCompare(b));
        return JSON.stringify(unique);
      } finally {
        await view.delete();
      }
    } catch (_) {}
    return "[]";
  },

  async saveWorkspace(handle) {
    if (!handle || !handle.viewer) return "{}";
    const cfg = await handle.viewer.saveWorkspace();
    this._enrichSavedConfig(handle.viewer, cfg);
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

