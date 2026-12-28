import { EditorState, Compartment } from "https://esm.sh/@codemirror/state@6";
import { EditorView, keymap, lineNumbers, highlightActiveLineGutter, highlightActiveLine, rectangularSelection, crosshairCursor, drawSelection } from "https://esm.sh/@codemirror/view@6";
import { defaultKeymap, history, historyKeymap, copyLineDown, copyLineUp, moveLineDown, moveLineUp, deleteLine, toggleComment, indentMore, indentLess } from "https://esm.sh/@codemirror/commands@6";
import { searchKeymap, selectNextOccurrence, selectSelectionMatches, highlightSelectionMatches } from "https://esm.sh/@codemirror/search@6";
import { sql, PostgreSQL } from "https://esm.sh/@codemirror/lang-sql@6";
import { python } from "https://esm.sh/@codemirror/lang-python@6";
import { markdown } from "https://esm.sh/@codemirror/lang-markdown@6";
import { oneDark } from "https://esm.sh/@codemirror/theme-one-dark@6";
import { syntaxHighlighting, defaultHighlightStyle, bracketMatching, StreamLanguage } from "https://esm.sh/@codemirror/language@6";
import { r as rMode } from "https://esm.sh/@codemirror/legacy-modes@6/mode/r";
import { autocompletion, completionKeymap, completionStatus, acceptCompletion } from "https://esm.sh/@codemirror/autocomplete@6";

const themeCompartment = new Compartment();
const paletteCompartment = new Compartment();
const readOnlyCompartment = new Compartment();
const languageCompartment = new Compartment();

function buildLanguageExtensions(language) {
  if (language === "markdown") {
    return [markdown(), EditorView.lineWrapping];
  }
  if (language === "r") {
    return [StreamLanguage.define(rMode)];
  }
  if (language === "python") {
    return [python()];
  }
  return [sql({ dialect: PostgreSQL })];
}

const lightTheme = EditorView.theme({
  "&": {
    height: "100%",
    fontSize: "13px",
    backgroundColor: "transparent",
  },
  ".cm-scroller": {
    overflow: "auto",
    fontFamily: "'JetBrains Mono', 'Fira Code', monospace",
  },
  ".cm-gutters": {
    backgroundColor: "transparent",
    borderRight: "1px solid rgba(128, 128, 128, 0.2)",
  },
});

const darkTheme = [
  oneDark,
  EditorView.theme({
    "&, &.cm-editor": {
      height: "100%",
      fontSize: "13px",
      backgroundColor: "transparent",
    },
    ".cm-scroller": {
      overflow: "auto",
      fontFamily: "'JetBrains Mono', 'Fira Code', monospace",
    },
    ".cm-gutters": {
      backgroundColor: "transparent",
      borderRight: "1px solid rgba(128, 128, 128, 0.2)",
    },
  }),
];

function buildPaletteTheme(palette) {
  if (!palette) return [];
  return EditorView.theme({
    "&, &.cm-editor": {
      backgroundColor: palette.surface,
      color: palette.onSurface,
    },
    ".cm-gutters": {
      backgroundColor: palette.surface,
      color: palette.onSurfaceVariant,
      borderRight: `1px solid ${palette.outlineVariant}`,
    },
    ".cm-activeLine": {
      backgroundColor: palette.activeLine,
    },
    ".cm-activeLineGutter": {
      backgroundColor: palette.activeLine,
    },
    ".cm-cursor, .cm-dropCursor": {
      borderLeftColor: palette.primary,
    },
    "&.cm-focused .cm-selectionBackground, .cm-selectionBackground, .cm-content ::selection": {
      backgroundColor: palette.primaryContainer,
    },
    ".cm-tooltip": {
      backgroundColor: palette.surface,
      color: palette.onSurface,
      border: `1px solid ${palette.outlineVariant}`,
      borderRadius: "8px",
      boxShadow: "0 6px 18px rgba(0, 0, 0, 0.28)",
      fontFamily: "'JetBrains Mono', 'Fira Code', monospace",
      fontSize: "12.5px",
    },
    ".cm-tooltip.cm-tooltip-autocomplete > ul": {
      maxHeight: "180px",
    },
    ".cm-tooltip-autocomplete ul li[aria-selected]": {
      backgroundColor: palette.primaryContainer,
      color: palette.onSurface,
    },
  });
}

// Intercept Tab / Shift+Tab in window capture phase before Flutter Web's
// focus traversal listener can steal the event from CodeMirror cells.
if (!window.__cm6TabInterceptorInstalled) {
  window.__cm6TabInterceptorInstalled = true;
  window.addEventListener(
    "keydown",
    (e) => {
      if (e.key !== "Tab" || e.ctrlKey || e.metaKey || e.altKey) return;
      const path = typeof e.composedPath === "function" ? e.composedPath() : [];
      const activeEl = document.activeElement;
      const editorEl =
        path.find((n) => n && n.classList && n.classList.contains("cm-editor")) ||
        (activeEl && activeEl.closest ? activeEl.closest(".cm-editor") : null);
      if (!editorEl) return;

      const view = EditorView.findFromDOM(editorEl);
      if (!view) return;

      e.preventDefault();
      e.stopPropagation();
      e.stopImmediatePropagation();

      if (e.shiftKey) {
        indentLess(view);
      } else {
        if (!acceptCompletion(view)) {
          indentMore(view);
        }
      }
    },
    true
  );
}

window.cm6SqlEditor = {
  create(container, options = {}) {
    const {
      initialValue = "",
      isDark = false,
      readOnly = false,
      language = "sql",
      palette = null,
      onChange = null,
      onExecute = null,
      onComplete = null,
      onCompletionOpenChange = null,
      onFocus = null,
    } = options;

    let lastCompletionOpen = false;

    const customCompletion = onComplete
      ? autocompletion({
          activateOnTyping: true,
          maxRenderedOptions: 20,
          override: [
            async (context) => {
              // Trigger on identifier, dot, dollar (R), quote (df[' / query_duckdb('), or explicit Ctrl+Space
              const trigger = context.matchBefore(/[A-Za-z0-9_.$'"]+$/);
              if (!trigger && !context.explicit) return null;
              if (trigger && trigger.from === trigger.to && !context.explicit) return null;
              try {
                const rawJson = await onComplete(
                  context.state.doc.toString(),
                  context.pos
                );
                if (!rawJson) return null;
                const parsed = JSON.parse(rawJson);
                if (!parsed || !Array.isArray(parsed.items) || parsed.items.length === 0) {
                  return null;
                }
                return {
                  from: typeof parsed.from === "number" ? parsed.from : context.pos,
                  options: parsed.items.map((it) => ({
                    label: String(it.label || ""),
                    type: String(it.type || "variable"),
                    detail: it.detail ? String(it.detail) : undefined,
                    boost: typeof it.boost === "number" ? it.boost : 0,
                  })),
                };
              } catch (_) {
                return null;
              }
            },
          ],
        })
      : autocompletion();

    const executeKeymap = onExecute
      ? [
          {
            key: "Mod-Enter",
            run: (view) => {
              onExecute(view.state.doc.toString());
              return true;
            },
          },
        ]
      : [];

    const vscodeKeymap = [
      { key: "Shift-Alt-ArrowDown", run: copyLineDown },
      { key: "Shift-Alt-ArrowUp", run: copyLineUp },
      { key: "Alt-ArrowDown", run: moveLineDown },
      { key: "Alt-ArrowUp", run: moveLineUp },
      { key: "Mod-d", run: selectNextOccurrence, preventDefault: true },
      { key: "Mod-Shift-l", run: selectSelectionMatches, preventDefault: true },
      { key: "Mod-/", run: toggleComment, preventDefault: true },
      { key: "Mod-Shift-k", run: deleteLine, preventDefault: true },
      {
        key: "Tab",
        preventDefault: true,
        run: (view) => {
          if (acceptCompletion(view)) return true;
          return indentMore(view);
        },
      },
      {
        key: "Shift-Tab",
        preventDefault: true,
        run: (view) => indentLess(view),
      },
    ];

    const extensions = [
      lineNumbers(),
      highlightActiveLineGutter(),
      highlightActiveLine(),
      history(),
      drawSelection(),
      EditorState.allowMultipleSelections.of(true),
      rectangularSelection(),
      crosshairCursor(),
      highlightSelectionMatches(),
      bracketMatching(),
      customCompletion,
      syntaxHighlighting(defaultHighlightStyle, { fallback: true }),
      languageCompartment.of(buildLanguageExtensions(language)),
      keymap.of([
        ...executeKeymap,
        ...vscodeKeymap,
        ...searchKeymap,
        ...defaultKeymap,
        ...historyKeymap,
        ...completionKeymap,
      ]),
      themeCompartment.of(isDark ? darkTheme : lightTheme),
      paletteCompartment.of(buildPaletteTheme(palette)),
      readOnlyCompartment.of(EditorState.readOnly.of(readOnly)),
      EditorView.updateListener.of((update) => {
        if (update.docChanged && typeof onChange === "function") {
          onChange(update.state.doc.toString());
        }
        if (typeof onCompletionOpenChange === "function") {
          const isOpen = completionStatus(update.state) === "active";
          if (isOpen !== lastCompletionOpen) {
            lastCompletionOpen = isOpen;
            onCompletionOpenChange(isOpen);
          }
        }
        if (update.focusChanged && update.view.hasFocus && typeof onFocus === "function") {
          onFocus();
        }
      }),
    ];

    const state = EditorState.create({
      doc: initialValue,
      extensions,
    });

    const view = new EditorView({
      state,
      parent: container,
    });

    if (typeof onFocus === "function") {
      container.addEventListener("pointerdown", () => onFocus(), true);
    }

    return view;
  },

  setValue(view, value) {
    if (!view) return;
    const current = view.state.doc.toString();
    if (current === value) return;
    view.dispatch({
      changes: { from: 0, to: current.length, insert: value },
    });
  },

  getValue(view) {
    return view ? view.state.doc.toString() : "";
  },

  setDark(view, isDark) {
    if (!view) return;
    view.dispatch({
      effects: themeCompartment.reconfigure(isDark ? darkTheme : lightTheme),
    });
  },

  setPalette(view, palette) {
    if (!view) return;
    view.dispatch({
      effects: paletteCompartment.reconfigure(buildPaletteTheme(palette)),
    });
  },

  setReadOnly(view, readOnly) {
    if (!view) return;
    view.dispatch({
      effects: readOnlyCompartment.reconfigure(EditorState.readOnly.of(readOnly)),
    });
  },

  setLanguage(view, language) {
    if (!view) return;
    view.dispatch({
      effects: languageCompartment.reconfigure(buildLanguageExtensions(language)),
    });
  },

  destroy(view) {
    if (view) {
      view.destroy();
    }
  },
};

