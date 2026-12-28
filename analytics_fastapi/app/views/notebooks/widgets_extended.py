"""Extended ipywidgets-compatible HTML widgets built on top of `widgets_shim`.

Covers all remaining common Jupyter widgets:
- Numeric & Range: `IntRangeSlider`, `FloatRangeSlider`, `FloatLogSlider`,
  `IntText`, `FloatText`, `BoundedIntText`, `BoundedFloatText`,
  `IntProgress`, `FloatProgress`, `Play`, `Valid`
- Selection: `Select`, `SelectMultiple`, `RadioButtons`, `ToggleButton`,
  `ToggleButtons`, `SelectionSlider`, `SelectionRangeSlider`, `Combobox`,
  `TagsInput`, `ColorsInput`
- Text, Date, Color & Media: `Textarea`, `Password`, `DatePicker`,
  `DatetimePicker`, `NaiveDatetimePicker`, `TimePicker`, `ColorPicker`,
  `FileUpload`, `Image`, `Video`, `Audio`, `Label`, `HTMLMath`, `Output`
- Layout: `Box`, `GridBox`, `Tab`, `Accordion`, `Stack`, `AppLayout`,
  `GridspecLayout`, `TwoByTwoLayout`
- Helpers: `fixed`, `interactive`, `interactive_output`, `interact_manual`,
  `link`, `dlink`, `jslink`
"""

from __future__ import annotations

import base64
import html
import json
import math
import uuid
from typing import Any, Callable

from views.notebooks.widgets_shim import (
    Button,
    HTML,
    HBox,
    VBox,
    _BaseWidget,
    _CURRENT_REGISTRY,
    _coerce_spec_to_widget,
    interact,
)


def _render_child(child: Any) -> str:
    if child is None:
        return ""
    if hasattr(child, "_repr_html_"):
        return str(child._repr_html_())
    return html.escape(str(child))


def _change_js(wid: str, interact_id: str | None, param_name: str | None, expr: str) -> str:
    if interact_id and param_name:
        return f"window._nbEmitChange && window._nbEmitChange('{interact_id}', '{param_name}', {expr})"
    return f"window._nbEmitWidgetChange && window._nbEmitWidgetChange('{wid}', {expr})"


# ── Numeric, Range, Progress & Control ──────────────────────────────────────


class IntRangeSlider(_BaseWidget):
    def __init__(self, value=(20, 80), min=0, max=100, step=1, description=""):
        super().__init__(value=(int(value[0]), int(value[1])), description=description)
        self.min = int(min)
        self.max = int(max)
        self.step = int(step)

    def coerce_value(self, raw: Any) -> tuple[int, int]:
        if isinstance(raw, str):
            raw = json.loads(raw)
        a, b = int(raw[0]), int(raw[1])
        return (min(a, b), max(a, b))

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        lo, hi = self.value
        desc = html.escape(self.description)
        cb_lo = _change_js(
            wid,
            interact_id,
            param_name,
            f"JSON.stringify([Number(this.value), Number(document.getElementById('{wid}_hi').value)])",
        )
        cb_hi = _change_js(
            wid,
            interact_id,
            param_name,
            f"JSON.stringify([Number(document.getElementById('{wid}_lo').value), Number(this.value)])",
        )
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}_lo" type="range" min="{self.min}" max="{self.max}" step="{self.step}" value="{lo}" '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=this.value+\'–\'+document.getElementById(\'{wid}_hi\').value" '
            f'onchange="{cb_lo}"/>'
            f'<input id="{wid}_hi" type="range" min="{self.min}" max="{self.max}" step="{self.step}" value="{hi}" '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=document.getElementById(\'{wid}_lo\').value+\'–\'+this.value" '
            f'onchange="{cb_hi}"/>'
            f'<span id="{wid}_val" class="nb-val">{lo}–{hi}</span></div>'
        )


class FloatRangeSlider(_BaseWidget):
    def __init__(self, value=(0.2, 0.8), min=0.0, max=1.0, step=0.05, description=""):
        super().__init__(value=(float(value[0]), float(value[1])), description=description)
        self.min = float(min)
        self.max = float(max)
        self.step = float(step)

    def coerce_value(self, raw: Any) -> tuple[float, float]:
        if isinstance(raw, str):
            raw = json.loads(raw)
        a, b = float(raw[0]), float(raw[1])
        return (min(a, b), max(a, b))

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        lo, hi = self.value
        desc = html.escape(self.description)
        cb_lo = _change_js(
            wid,
            interact_id,
            param_name,
            f"JSON.stringify([Number(this.value), Number(document.getElementById('{wid}_hi').value)])",
        )
        cb_hi = _change_js(
            wid,
            interact_id,
            param_name,
            f"JSON.stringify([Number(document.getElementById('{wid}_lo').value), Number(this.value)])",
        )
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}_lo" type="range" min="{self.min}" max="{self.max}" step="{self.step}" value="{lo}" '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=this.value+\'–\'+document.getElementById(\'{wid}_hi\').value" '
            f'onchange="{cb_lo}"/>'
            f'<input id="{wid}_hi" type="range" min="{self.min}" max="{self.max}" step="{self.step}" value="{hi}" '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=document.getElementById(\'{wid}_lo\').value+\'–\'+this.value" '
            f'onchange="{cb_hi}"/>'
            f'<span id="{wid}_val" class="nb-val">{lo:.2f}–{hi:.2f}</span></div>'
        )


class FloatLogSlider(_BaseWidget):
    def __init__(self, value=1.0, base=10, min=-2, max=4, step=0.1, description=""):
        super().__init__(value=float(value), description=description)
        self.base = float(base)
        self.min = float(min)
        self.max = float(max)
        self.step = float(step)

    def coerce_value(self, raw: Any) -> float:
        return float(raw)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        exp = math.log(max(self.value, 1e-12), self.base)
        desc = html.escape(self.description)
        cb = _change_js(wid, interact_id, param_name, f"Math.pow({self.base}, Number(this.value))")
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}" type="range" min="{self.min}" max="{self.max}" step="{self.step}" value="{exp:.4f}" '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=Math.pow({self.base},Number(this.value)).toPrecision(4)" '
            f'onchange="{cb}"/>'
            f'<span id="{wid}_val" class="nb-val">{self.value:.4g}</span></div>'
        )


class IntText(_BaseWidget):
    def __init__(self, value=0, step=1, description=""):
        super().__init__(value=int(value), description=description)
        self.step = int(step)

    def coerce_value(self, raw: Any) -> int:
        return int(float(raw))

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        cb = _change_js(wid, interact_id, param_name, "Number(this.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}" class="nb-input" type="number" step="{self.step}" value="{self.value}" onchange="{cb}"/></div>'
        )


class FloatText(_BaseWidget):
    def __init__(self, value=0.0, step=0.1, description=""):
        super().__init__(value=float(value), description=description)
        self.step = float(step)

    def coerce_value(self, raw: Any) -> float:
        return float(raw)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        cb = _change_js(wid, interact_id, param_name, "Number(this.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}" class="nb-input" type="number" step="{self.step}" value="{self.value}" onchange="{cb}"/></div>'
        )


class BoundedIntText(IntText):
    def __init__(self, value=0, min=0, max=100, step=1, description=""):
        super().__init__(value=value, step=step, description=description)
        self.min = int(min)
        self.max = int(max)

    def coerce_value(self, raw: Any) -> int:
        return max(self.min, min(self.max, int(float(raw))))

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        cb = _change_js(wid, interact_id, param_name, "Number(this.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}" class="nb-input" type="number" min="{self.min}" max="{self.max}" step="{self.step}" value="{self.value}" onchange="{cb}"/></div>'
        )


class BoundedFloatText(FloatText):
    def __init__(self, value=0.0, min=0.0, max=100.0, step=0.1, description=""):
        super().__init__(value=value, step=step, description=description)
        self.min = float(min)
        self.max = float(max)

    def coerce_value(self, raw: Any) -> float:
        return max(self.min, min(self.max, float(raw)))

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        cb = _change_js(wid, interact_id, param_name, "Number(this.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{desc}</label>'
            f'<input id="{wid}" class="nb-input" type="number" min="{self.min}" max="{self.max}" step="{self.step}" value="{self.value}" onchange="{cb}"/></div>'
        )


class IntProgress(_BaseWidget):
    def __init__(self, value=0, min=0, max=100, description="", bar_style="info"):
        super().__init__(value=int(value), description=description)
        lo = int(min)
        hi = int(max)
        self.min = lo
        self.max = hi if hi > lo else lo + 1
        self.bar_style = bar_style

    def to_html(self, interact_id=None, param_name=None) -> str:
        pct = max(0.0, min(100.0, (self.value - self.min) / (self.max - self.min) * 100.0))
        colors = {"success": "#16a34a", "info": "#0284c7", "warning": "#d97706", "danger": "#dc2626"}
        color = colors.get(self.bar_style, "#6366f1")
        desc = html.escape(self.description)
        return (
            f'<div class="nb-widget" style="min-width:220px;"><label class="nb-label">{desc}</label>'
            f'<div style="flex:1;height:10px;border-radius:999px;background:rgba(148,163,184,0.28);overflow:hidden;">'
            f'<div style="width:{pct:.1f}%;height:100%;background:{color};transition:width 0.2s;"></div></div>'
            f'<span class="nb-val">{pct:.0f}%</span></div>'
        )


class FloatProgress(IntProgress):
    def __init__(self, value=0.0, min=0.0, max=1.0, description="", bar_style="info"):
        _BaseWidget.__init__(self, value=float(value), description=description)
        lo = float(min)
        hi = float(max)
        self.min = lo
        self.max = hi if hi > lo else lo + 1e-9
        self.bar_style = bar_style


class Valid(_BaseWidget):
    def __init__(self, value=True, description="", readout="Válido"):
        super().__init__(value=bool(value), description=description)
        self.readout = readout

    def to_html(self, interact_id=None, param_name=None) -> str:
        icon = "✓" if self.value else "✕"
        color = "#16a34a" if self.value else "#dc2626"
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<span style="color:{color};font-weight:700;">{icon} {html.escape(str(self.readout))}</span></div>'
        )


class Play(_BaseWidget):
    def __init__(self, value=0, min=0, max=100, step=1, interval=500, description=""):
        super().__init__(value=int(value), description=description)
        self.min = int(min)
        self.max = int(max)
        self.step = int(step)
        self.interval = int(interval)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "Number(el.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<button type="button" class="nb-btn" onclick="'
            f"const el=document.getElementById('{wid}_v');let n=Number(el.value)+{self.step};"
            f"if(n>{self.max})n={self.min};el.value=n;document.getElementById('{wid}_lbl').textContent=n;{cb}"
            f'">▶</button>'
            f'<input id="{wid}_v" type="hidden" value="{self.value}"/>'
            f'<span id="{wid}_lbl" class="nb-val">{self.value}</span></div>'
        )


# ── Selection Widgets ───────────────────────────────────────────────────────


class Select(_BaseWidget):
    def __init__(self, options=None, value=None, rows=5, description=""):
        opts = list(options or [])
        val = value if value is not None else (opts[0] if opts else None)
        super().__init__(value=val, description=description)
        self.options = opts
        self.rows = int(rows)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        opts_html = "".join(
            f'<option value="{html.escape(str(o))}"{" selected" if o == self.value else ""}>{html.escape(str(o))}</option>'
            for o in self.options
        )
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<select id="{wid}" class="nb-select" size="{self.rows}" onchange="{cb}">{opts_html}</select></div>'
        )


class SelectMultiple(_BaseWidget):
    def __init__(self, options=None, value=(), rows=5, description=""):
        self.options = list(options or [])
        self.rows = int(rows)
        super().__init__(value=tuple(value), description=description)

    def coerce_value(self, raw: Any) -> tuple[Any, ...]:
        if isinstance(raw, str):
            raw = json.loads(raw)
        return tuple(raw)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(
            wid,
            interact_id,
            param_name,
            "JSON.stringify(Array.from(this.selectedOptions).map(o=>o.value))",
        )
        sel = set(str(x) for x in self.value)
        opts_html = "".join(
            f'<option value="{html.escape(str(o))}"{" selected" if str(o) in sel else ""}>{html.escape(str(o))}</option>'
            for o in self.options
        )
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<select id="{wid}" class="nb-select" multiple size="{self.rows}" onchange="{cb}">{opts_html}</select></div>'
        )


class RadioButtons(_BaseWidget):
    def __init__(self, options=None, value=None, description=""):
        opts = list(options or [])
        val = value if value is not None else (opts[0] if opts else None)
        super().__init__(value=val, description=description)
        self.options = opts

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        items = "".join(
            f'<label style="display:inline-flex;align-items:center;gap:4px;margin-right:10px;font-size:12px;">'
            f'<input type="radio" name="{wid}" value="{html.escape(str(o))}"{" checked" if o == self.value else ""} onchange="{cb}"/>'
            f'{html.escape(str(o))}</label>'
            for o in self.options
        )
        return f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>{items}</div>'


class ToggleButton(_BaseWidget):
    def __init__(self, value=False, description="", icon=""):
        super().__init__(value=bool(value), description=description)
        self.icon = icon

    def coerce_value(self, raw: Any) -> bool:
        return raw if isinstance(raw, bool) else str(raw).lower() in {"true", "1", "yes"}

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.dataset.on === '1'")
        on = "1" if self.value else "0"
        style = "background:#6366f1;color:#fff;" if self.value else ""
        return (
            f'<button id="{wid}" type="button" class="nb-btn" data-on="{on}" style="{style}" '
            f'onclick="this.dataset.on=this.dataset.on===\'1\'?\'0\':\'1\';'
            f"this.style.background=this.dataset.on==='1'?'#6366f1':'';"
            f"this.style.color=this.dataset.on==='1'?'#fff':'';{cb}\">"
            f"{html.escape(self.description)}</button>"
        )


class ToggleButtons(_BaseWidget):
    def __init__(self, options=None, value=None, description=""):
        opts = list(options or [])
        val = value if value is not None else (opts[0] if opts else None)
        super().__init__(value=val, description=description)
        self.options = opts

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        btns = []
        for o in self.options:
            active = o == self.value
            val_esc = html.escape(str(o))
            cb = _change_js(wid, interact_id, param_name, f"'{val_esc}'")
            bg = "background:#6366f1;color:#fff;" if active else ""
            btns.append(
                f'<button type="button" class="nb-btn" style="{bg}margin-right:4px;" onclick="{cb}">{val_esc}</button>'
            )
        return f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>{"".join(btns)}</div>'


class SelectionSlider(_BaseWidget):
    def __init__(self, options=None, value=None, description=""):
        opts = list(options or [])
        val = value if value is not None else (opts[0] if opts else None)
        super().__init__(value=val, description=description)
        self.options = opts

    def coerce_value(self, raw: Any) -> Any:
        idx = int(raw) if str(raw).isdigit() else -1
        if 0 <= idx < len(self.options):
            return self.options[idx]
        return raw

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        idx = self.options.index(self.value) if self.value in self.options else 0
        opts_js = json.dumps([str(o) for o in self.options])
        cb = _change_js(wid, interact_id, param_name, "Number(this.value)")
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input id="{wid}" type="range" min="0" max="{max(0, len(self.options)-1)}" step="1" value="{idx}" '
            f'oninput="document.getElementById(\'{wid}_v\').textContent={opts_js}[Number(this.value)]" onchange="{cb}"/>'
            f'<span id="{wid}_v" class="nb-val">{html.escape(str(self.value))}</span></div>'
        )


class SelectionRangeSlider(IntRangeSlider):
    def __init__(self, options=None, value=None, description=""):
        self.options = list(options or [])
        max_i = max(0, len(self.options) - 1)
        if value and len(value) == 2 and value[0] in self.options and value[1] in self.options:
            idx_val = (self.options.index(value[0]), self.options.index(value[1]))
        else:
            idx_val = (0, max_i)
        super().__init__(value=idx_val, min=0, max=max_i, step=1, description=description)


class Combobox(_BaseWidget):
    def __init__(self, options=None, value="", placeholder="", description=""):
        super().__init__(value=str(value), description=description)
        self.options = list(options or [])
        self.placeholder = placeholder

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        opts = "".join(f'<option value="{html.escape(str(o))}"/>' for o in self.options)
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input id="{wid}" list="{wid}_dl" class="nb-input" value="{html.escape(self.value)}" '
            f'placeholder="{html.escape(self.placeholder)}" onchange="{cb}"/>'
            f'<datalist id="{wid}_dl">{opts}</datalist></div>'
        )


class TagsInput(_BaseWidget):
    def __init__(self, value=(), allowed_tags=None, description=""):
        super().__init__(value=list(value), description=description)
        self.allowed_tags = list(allowed_tags) if allowed_tags else []

    def coerce_value(self, raw: Any) -> list[str]:
        if isinstance(raw, list):
            return [str(x) for x in raw]
        return [t.strip() for t in str(raw).split(",") if t.strip()]

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        joined = html.escape(", ".join(str(x) for x in self.value))
        cb = _change_js(wid, interact_id, param_name, "this.value")
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input id="{wid}" class="nb-input" value="{joined}" placeholder="tag1, tag2, ..." onchange="{cb}"/></div>'
        )


class ColorsInput(TagsInput):
    pass


# ── Text, Date, Time, Color, File & Media Widgets ──────────────────────────


class Textarea(_BaseWidget):
    def __init__(self, value="", placeholder="", rows=3, description=""):
        super().__init__(value=str(value), description=description)
        self.placeholder = placeholder
        self.rows = int(rows)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        return (
            f'<div class="nb-widget" style="align-items:flex-start;"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<textarea id="{wid}" class="nb-input" rows="{self.rows}" style="min-width:220px;" '
            f'placeholder="{html.escape(self.placeholder)}" onchange="{cb}">{html.escape(self.value)}</textarea></div>'
        )


class Password(_BaseWidget):
    def __init__(self, value="", placeholder="", description=""):
        super().__init__(value=str(value), description=description)
        self.placeholder = placeholder

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input id="{wid}" type="password" class="nb-input" value="{html.escape(self.value)}" '
            f'placeholder="{html.escape(self.placeholder)}" onchange="{cb}"/></div>'
        )


class _InputTypeWidget(_BaseWidget):
    _input_type = "text"

    def __init__(self, value="", description=""):
        super().__init__(value=str(value) if value is not None else "", description=description)

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        cb = _change_js(wid, interact_id, param_name, "this.value")
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input id="{wid}" type="{self._input_type}" class="nb-input" value="{html.escape(self.value)}" onchange="{cb}"/></div>'
        )


class DatePicker(_InputTypeWidget):
    _input_type = "date"


class DatetimePicker(_InputTypeWidget):
    _input_type = "datetime-local"


class NaiveDatetimePicker(DatetimePicker):
    pass


class TimePicker(_InputTypeWidget):
    _input_type = "time"


class ColorPicker(_InputTypeWidget):
    _input_type = "color"

    def __init__(self, value="#6366f1", description=""):
        super().__init__(value=value, description=description)


class FileUpload(_BaseWidget):
    def __init__(self, accept="", multiple=False, description="Upload"):
        super().__init__(value=(), description=description)
        self.accept = accept
        self.multiple = bool(multiple)

    def to_html(self, interact_id=None, param_name=None) -> str:
        mult = " multiple" if self.multiple else ""
        return (
            f'<div class="nb-widget"><label class="nb-label">{html.escape(self.description)}</label>'
            f'<input type="file" accept="{html.escape(self.accept)}"{mult}/></div>'
        )


class Image(_BaseWidget):
    def __init__(self, value: bytes | str = b"", format="png", width="", height=""):
        super().__init__(value=value, description="")
        self.format = format
        self.width = width
        self.height = height

    def to_html(self, interact_id=None, param_name=None) -> str:
        if isinstance(self.value, bytes):
            b64 = base64.b64encode(self.value).decode("ascii")
            src = f"data:image/{html.escape(self.format)};base64,{b64}"
        else:
            src = html.escape(str(self.value))
        w = f' width="{html.escape(str(self.width))}"' if self.width else ""
        h = f' height="{html.escape(str(self.height))}"' if self.height else ""
        return f'<img src="{src}"{w}{h} style="max-width:100%;border-radius:6px;"/>'


class Video(_BaseWidget):
    def __init__(self, value: str = "", format="mp4", width="", height=""):
        super().__init__(value=value, description="")
        self.format = format
        self.width = width
        self.height = height

    def to_html(self, interact_id=None, param_name=None) -> str:
        return f'<video controls src="{html.escape(str(self.value))}" style="max-width:100%;border-radius:6px;"></video>'


class Audio(_BaseWidget):
    def __init__(self, value: str = "", format="mp3"):
        super().__init__(value=value, description="")
        self.format = format

    def to_html(self, interact_id=None, param_name=None) -> str:
        return f'<audio controls src="{html.escape(str(self.value))}"></audio>'


class Label(_BaseWidget):
    def __init__(self, value="", description=""):
        super().__init__(value=str(value), description=description)

    def to_html(self, interact_id=None, param_name=None) -> str:
        return f'<span class="nb-label">{html.escape(self.value)}</span>'


class HTMLMath(_BaseWidget):
    def __init__(self, value="", description=""):
        super().__init__(value=str(value), description=description)

    def to_html(self, interact_id=None, param_name=None) -> str:
        return f'<div class="nb-math">{html.escape(self.value)}</div>'


class Output(_BaseWidget):
    """Minimal context-manager Output widget compatible with `with out:`."""

    def __init__(self):
        super().__init__(value="", description="")
        self.outputs: list[str] = []

    def clear_output(self, wait: bool = False) -> None:
        self.outputs.clear()

    def append_stdout(self, text: str) -> None:
        self.outputs.append(f"<pre>{html.escape(text)}</pre>")

    def append_display_data(self, obj: Any) -> None:
        self.outputs.append(_render_child(obj))

    def __enter__(self) -> "Output":
        return self

    def __exit__(self, exc_type, exc, tb) -> None:
        return None

    def to_html(self, interact_id=None, param_name=None) -> str:
        return f'<div id="{self.widget_id}" class="nb-interact-out">{"".join(self.outputs)}</div>'


# ── Layout & Container Widgets ─────────────────────────────────────────────


class Box(HBox):
    pass


class GridBox(_BaseWidget):
    def __init__(self, children=None, columns: int = 2):
        super().__init__(value=None, description="")
        self.children = list(children or [])
        self.columns = max(1, int(columns))

    def to_html(self, interact_id=None, param_name=None) -> str:
        inner = "".join(f"<div>{_render_child(c)}</div>" for c in self.children)
        return f'<div style="display:grid;grid-template-columns:repeat({self.columns},minmax(0,1fr));gap:10px;">{inner}</div>'


class Tab(_BaseWidget):
    def __init__(self, children=None, titles=None):
        super().__init__(value=0, description="")
        self.children = list(children or [])
        self._titles = list(titles or [f"Aba {i+1}" for i in range(len(self.children))])

    def set_title(self, index: int, title: str) -> None:
        while len(self._titles) <= index:
            self._titles.append(f"Aba {len(self._titles)+1}")
        self._titles[index] = title

    def to_html(self, interact_id=None, param_name=None) -> str:
        wid = self.widget_id
        headers = []
        panels = []
        for i, c in enumerate(self.children):
            title = html.escape(self._titles[i] if i < len(self._titles) else f"Aba {i+1}")
            display = "block" if i == 0 else "none"
            headers.append(
                f'<button type="button" class="nb-btn" style="margin-right:4px;" '
                f'onclick="document.querySelectorAll(\'.{wid}_p\').forEach(p=>p.style.display=\'none\');'
                f"document.getElementById('{wid}_p{i}').style.display='block';\">{title}</button>"
            )
            panels.append(f'<div id="{wid}_p{i}" class="{wid}_p" style="display:{display};padding-top:8px;">{_render_child(c)}</div>')
        return f'<div class="nb-vbox"><div>{"".join(headers)}</div>{"".join(panels)}</div>'


class Accordion(_BaseWidget):
    def __init__(self, children=None, titles=None):
        super().__init__(value=None, description="")
        self.children = list(children or [])
        self._titles = list(titles or [f"Seção {i+1}" for i in range(len(self.children))])

    def set_title(self, index: int, title: str) -> None:
        while len(self._titles) <= index:
            self._titles.append(f"Seção {len(self._titles)+1}")
        self._titles[index] = title

    def to_html(self, interact_id=None, param_name=None) -> str:
        items = []
        for i, c in enumerate(self.children):
            title = html.escape(self._titles[i] if i < len(self._titles) else f"Seção {i+1}")
            open_attr = " open" if i == 0 else ""
            items.append(
                f'<details{open_attr} style="border:1px solid rgba(148,163,184,0.35);border-radius:6px;padding:6px 10px;margin-bottom:6px;">'
                f'<summary style="cursor:pointer;font-weight:600;">{title}</summary>'
                f'<div style="padding-top:8px;">{_render_child(c)}</div></details>'
            )
        return f'<div class="nb-vbox">{"".join(items)}</div>'


class Stack(_BaseWidget):
    def __init__(self, children=None, selected_index=0):
        super().__init__(value=int(selected_index), description="")
        self.children = list(children or [])
        self.selected_index = int(selected_index)

    def to_html(self, interact_id=None, param_name=None) -> str:
        if 0 <= self.selected_index < len(self.children):
            return _render_child(self.children[self.selected_index])
        return ""


class AppLayout(_BaseWidget):
    def __init__(self, header=None, left_sidebar=None, center=None, right_sidebar=None, footer=None):
        super().__init__(value=None, description="")
        self.header = header
        self.left_sidebar = left_sidebar
        self.center = center
        self.right_sidebar = right_sidebar
        self.footer = footer

    def to_html(self, interact_id=None, param_name=None) -> str:
        mid = "".join(
            f"<div>{_render_child(p)}</div>"
            for p in (self.left_sidebar, self.center, self.right_sidebar)
            if p is not None
        )
        return (
            f'<div class="nb-vbox">'
            f"{_render_child(self.header)}"
            f'<div class="nb-hbox">{mid}</div>'
            f"{_render_child(self.footer)}</div>"
        )


class GridspecLayout(_BaseWidget):
    def __init__(self, n_rows: int = 2, n_columns: int = 2):
        super().__init__(value=None, description="")
        self.n_rows = max(1, int(n_rows))
        self.n_columns = max(1, int(n_columns))
        self._grid: list[list[Any]] = [[None] * self.n_columns for _ in range(self.n_rows)]

    def __setitem__(self, key, val):
        r, c = key
        self._grid[r][c] = val

    def __getitem__(self, key):
        r, c = key
        return self._grid[r][c]

    def to_html(self, interact_id=None, param_name=None) -> str:
        cells = "".join(
            f"<div>{_render_child(self._grid[r][c])}</div>"
            for r in range(self.n_rows)
            for c in range(self.n_columns)
        )
        return f'<div style="display:grid;grid-template-columns:repeat({self.n_columns},minmax(0,1fr));gap:10px;">{cells}</div>'


class TwoByTwoLayout(_BaseWidget):
    def __init__(self, top_left=None, top_right=None, bottom_left=None, bottom_right=None):
        super().__init__(value=None, description="")
        self.items = [top_left, top_right, bottom_left, bottom_right]

    def to_html(self, interact_id=None, param_name=None) -> str:
        cells = "".join(f"<div>{_render_child(x)}</div>" for x in self.items)
        return f'<div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px;">{cells}</div>'


# ── Helpers & Linking ──────────────────────────────────────────────────────


class fixed:
    """Marks a parameter as constant in `interact` / `interactive`."""

    def __init__(self, value: Any):
        self.value = value


class InteractiveWidget(HTML):
    """ipywidgets-compatible `interactive` widget exposing `.result`, `.kwargs`,
    `.children`, and `.update()` so notebooks like JupyterLab's `Lorenz.ipynb`
    work seamlessly."""

    def __init__(
        self,
        html_value: str,
        func: Callable[..., Any],
        initial_kwargs: dict[str, Any],
        initial_result: Any,
        children: tuple[Any, ...] = (),
    ):
        super().__init__(html_value)
        self._func = func
        self.kwargs: dict[str, Any] = dict(initial_kwargs)
        self.result: Any = initial_result
        self.children: tuple[Any, ...] = children

    def update(self) -> Any:
        self.result = self._func(**self.kwargs)
        return self.result


def interactive(func: Callable[..., Any], **kwargs: Any) -> InteractiveWidget:
    fixed_kwargs: dict[str, Any] = {
        k: v.value for k, v in kwargs.items() if isinstance(v, fixed)
    }
    dynamic_kwargs: dict[str, Any] = {
        k: v for k, v in kwargs.items() if not isinstance(v, fixed)
    }
    state: dict[str, Any] = {"kwargs": dict(fixed_kwargs), "result": None}
    holder: dict[str, InteractiveWidget | None] = {"widget": None}

    def _wrapped(**call_kwargs: Any) -> Any:
        merged = {**fixed_kwargs, **call_kwargs}
        res = func(**merged)
        state["kwargs"] = merged
        state["result"] = res
        w_ref = holder["widget"]
        if w_ref is not None:
            w_ref.kwargs = merged
            w_ref.result = res
        return res

    html_widget = interact(_wrapped, **dynamic_kwargs)
    html_str = (
        getattr(html_widget, "value", None)
        or (html_widget._repr_html_() if hasattr(html_widget, "_repr_html_") else "")
    )
    iw = InteractiveWidget(
        html_value=str(html_str),
        func=func,
        initial_kwargs=state["kwargs"],
        initial_result=state["result"],
    )
    holder["widget"] = iw
    return iw


def interactive_output(func: Callable[..., Any], controls: dict[str, Any]) -> HTML:
    return interact(func, **controls)


def interact_manual(func: Callable[..., Any], **kwargs: Any) -> HTML:
    """Manual-trigger variant: renders controls + 'Executar' button."""
    interact_id = f"interact_{uuid.uuid4().hex[:10]}"
    widgets_map: dict[str, _BaseWidget] = {}
    controls_html = []
    for name, spec in kwargs.items():
        if isinstance(spec, fixed):
            continue
        w = _coerce_spec_to_widget(name, spec)
        widgets_map[name] = w
        controls_html.append(w.to_html(interact_id=interact_id, param_name=name))
    if _CURRENT_REGISTRY is not None:
        _CURRENT_REGISTRY.register_interact(interact_id, func, widgets_map)
    btn = Button(description="Executar", button_style="primary")
    btn.on_click(lambda _b: func(**{k: w.value for k, w in widgets_map.items()}))
    return HTML(
        f'<div class="nb-interact" data-interact-root="{interact_id}">'
        f'<div class="nb-hbox">{"".join(controls_html)}{btn.to_html()}</div>'
        f'<div id="{interact_id}_out" class="nb-interact-out"></div></div>'
    )


class _LinkHandle:
    def __init__(self, source: Any, src_attr: str, target: Any, dst_attr: str, bidirectional: bool):
        self.source = source
        self.target = target
        self.src_attr = src_attr
        self.dst_attr = dst_attr
        if hasattr(source, "observe"):
            source.observe(lambda ch: setattr(target, dst_attr, ch["new"]))
        if bidirectional and hasattr(target, "observe"):
            target.observe(lambda ch: setattr(source, src_attr, ch["new"]))


def link(source: tuple[Any, str], target: tuple[Any, str]) -> _LinkHandle:
    return _LinkHandle(source[0], source[1], target[0], target[1], bidirectional=True)


def dlink(source: tuple[Any, str], target: tuple[Any, str]) -> _LinkHandle:
    return _LinkHandle(source[0], source[1], target[0], target[1], bidirectional=False)


def jslink(source: tuple[Any, str], target: tuple[Any, str]) -> _LinkHandle:
    return link(source, target)


EXTENDED_WIDGET_EXPORTS: dict[str, Any] = {
    "IntRangeSlider": IntRangeSlider,
    "FloatRangeSlider": FloatRangeSlider,
    "FloatLogSlider": FloatLogSlider,
    "IntText": IntText,
    "FloatText": FloatText,
    "BoundedIntText": BoundedIntText,
    "BoundedFloatText": BoundedFloatText,
    "IntProgress": IntProgress,
    "FloatProgress": FloatProgress,
    "Valid": Valid,
    "Play": Play,
    "Select": Select,
    "SelectMultiple": SelectMultiple,
    "RadioButtons": RadioButtons,
    "ToggleButton": ToggleButton,
    "ToggleButtons": ToggleButtons,
    "SelectionSlider": SelectionSlider,
    "SelectionRangeSlider": SelectionRangeSlider,
    "Combobox": Combobox,
    "TagsInput": TagsInput,
    "ColorsInput": ColorsInput,
    "Textarea": Textarea,
    "Password": Password,
    "DatePicker": DatePicker,
    "DatetimePicker": DatetimePicker,
    "NaiveDatetimePicker": NaiveDatetimePicker,
    "TimePicker": TimePicker,
    "ColorPicker": ColorPicker,
    "FileUpload": FileUpload,
    "Image": Image,
    "Video": Video,
    "Audio": Audio,
    "Label": Label,
    "HTMLMath": HTMLMath,
    "Output": Output,
    "Box": Box,
    "GridBox": GridBox,
    "Tab": Tab,
    "Accordion": Accordion,
    "Stack": Stack,
    "AppLayout": AppLayout,
    "GridspecLayout": GridspecLayout,
    "TwoByTwoLayout": TwoByTwoLayout,
    "fixed": fixed,
    "interactive": interactive,
    "interactive_output": interactive_output,
    "interact_manual": interact_manual,
    "link": link,
    "dlink": dlink,
    "jslink": jslink,
}

try:
    from views.notebooks.widget_perspective import (
        PerspectiveEditor,
        perspective_editor,
    )

    EXTENDED_WIDGET_EXPORTS["PerspectiveEditor"] = PerspectiveEditor
    EXTENDED_WIDGET_EXPORTS["perspective_editor"] = perspective_editor
except Exception:
    pass

try:
    from views.notebooks.widget_aggrid import AgGrid, ag_grid

    EXTENDED_WIDGET_EXPORTS["AgGrid"] = AgGrid
    EXTENDED_WIDGET_EXPORTS["ag_grid"] = ag_grid
except Exception:
    pass

try:
    from views.notebooks.widget_data_editor import (
        DataEditor,
        column_config,
        data_editor,
    )

    EXTENDED_WIDGET_EXPORTS["DataEditor"] = DataEditor
    EXTENDED_WIDGET_EXPORTS["data_editor"] = data_editor
    EXTENDED_WIDGET_EXPORTS["column_config"] = column_config
    EXTENDED_WIDGET_EXPORTS["Spreadsheet"] = lambda data=None, **kw: DataEditor(
        data,
        default_rows=kw.pop("default_rows", 1000),
        default_cols=kw.pop("default_cols", 26),
        **kw,
    )
except Exception:
    pass
