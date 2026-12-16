import { EditorState, Compartment } from "https://esm.sh/@codemirror/state@6";
import { EditorView, keymap, lineNumbers, highlightActiveLineGutter, highlightActiveLine } from "https://esm.sh/@codemirror/view@6";
import { defaultKeymap, history, historyKeymap } from "https://esm.sh/@codemirror/commands@6";
import { sql, PostgreSQL } from "https://esm.sh/@codemirror/lang-sql@6";
import { python } from "https://esm.sh/@codemirror/lang-python@6";
import { markdown } from "https://esm.sh/@codemirror/lang-markdown@6";
import { oneDark } from "https://esm.sh/@codemirror/theme-one-dark@6";
import { syntaxHighlighting, defaultHighlightStyle, bracketMatching, StreamLanguage } from "https://esm.sh/@codemirror/language@6";
import { r as rMode } from "https://esm.sh/@codemirror/legacy-modes@6/mode/r";
import { autocompletion, completionKeymap } from "https://esm.sh/@codemirror/autocomplete@6";

const themeCompartment = new Compartment();
const paletteCompartment = new Compartment();
const readOnlyCompartment = new Compartment();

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
    "&": {
      height: "100%",
      fontSize: "13px",
    },
    ".cm-scroller": {
      overflow: "auto",
      fontFamily: "'JetBrains Mono', 'Fira Code', monospace",
    },
  }),
];

function buildPaletteTheme(palette) {
  if (!palette) return [];
  return EditorView.theme({
    "&": {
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
  });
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
    } = options;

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

    const extensions = [
      lineNumbers(),
      highlightActiveLineGutter(),
      highlightActiveLine(),
      history(),
      bracketMatching(),
      autocompletion(),
      syntaxHighlighting(defaultHighlightStyle, { fallback: true }),
      ...(language === "markdown"
        ? [markdown(), EditorView.lineWrapping]
        : language === "r"
          ? [StreamLanguage.define(rMode)]
          : [language === "python" ? python() : sql({ dialect: PostgreSQL })]),
      keymap.of([
        ...executeKeymap,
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
      }),
    ];

    const state = EditorState.create({
      doc: initialValue,
      extensions,
    });

    return new EditorView({
      state,
      parent: container,
    });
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

  destroy(view) {
    if (view) {
      view.destroy();
    }
  },
};

