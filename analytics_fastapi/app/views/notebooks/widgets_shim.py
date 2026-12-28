"""Jupyter/ipywidgets-compatible HTML widgets with live Python callback support.

Supports:
- Value widgets: `IntSlider`, `FloatSlider`, `Dropdown`, `Checkbox`, `Text`
  with `.observe(callback, names='value')`
- Action widget: `Button` with `.on_click(callback)`
- Layout widgets: `VBox`, `HBox`
- `interact(func, **kwargs)` with 1 or multiple parameters (live backend
  re-evaluation updating HTML, DataFrames, Matplotlib PNGs, and Plotly charts)
- `HTML`, `Markdown`
"""

from __future__ import annotations

import html
import uuid
from typing import Any, Callable


class WidgetRegistry:
    """Per-session registry mapping widget/interact IDs to live Python handlers."""

    def __init__(self) -> None:
        self._widgets: dict[str, _BaseWidget] = {}
        self._interacts: dict[str, dict[str, Any]] = {}

    def clear(self) -> None:
        self._widgets.clear()
        self._interacts.clear()

    def register_widget(self, widget: _BaseWidget) -> None:
        self._widgets[widget.widget_id] = widget

    def register_interact(
        self,
        interact_id: str,
        func: Callable[..., Any],
        widgets: dict[str, _BaseWidget],
    ) -> None:
        self._interacts[interact_id] = {
            "func": func,
            "widgets": widgets,
        }

    def get_interact(self, interact_id: str) -> dict[str, Any] | None:
        return self._interacts.get(interact_id)

    def get_widget(self, widget_id: str) -> _BaseWidget | None:
        return self._widgets.get(widget_id)


# Active session registry injected during cell execution
_CURRENT_REGISTRY: WidgetRegistry | None = None


def set_current_registry(registry: WidgetRegistry | None) -> None:
    global _CURRENT_REGISTRY
    _CURRENT_REGISTRY = registry


def _register_if_active(widget: _BaseWidget) -> None:
    if _CURRENT_REGISTRY is not None:
        _CURRENT_REGISTRY.register_widget(widget)


class HTML:
    """IPython.display.HTML compatible wrapper."""

    def __init__(self, data: str = ""):
        self.data = str(data)

    def _repr_html_(self) -> str:
        return self.data


class Markdown:
    """IPython.display.Markdown compatible wrapper."""

    def __init__(self, data: str = ""):
        self.data = str(data)

    def _repr_html_(self) -> str:
        escaped = html.escape(self.data).replace("\n", "<br/>")
        return f'<div class="nb-md">{escaped}</div>'


class _BaseWidget:
    def __init__(self, value: Any = None, description: str = ""):
        self.widget_id = f"w_{uuid.uuid4().hex[:10]}"
        self.value = value
        self.description = description
        self._observers: list[Callable[[dict[str, Any]], Any]] = []
        _register_if_active(self)

    def observe(self, handler: Callable[[dict[str, Any]], Any], names: str = "value") -> None:
        """Registers an ipywidgets-compatible observer called on value change."""
        if callable(handler):
            self._observers.append(handler)
            _register_if_active(self)

    def coerce_value(self, raw: Any) -> Any:
        return raw

    def fire_change(self, new_raw_value: Any) -> list[Any]:
        old_val = self.value
        new_val = self.coerce_value(new_raw_value)
        self.value = new_val
        change = {"name": "value", "old": old_val, "new": new_val, "owner": self}
        results = []
        for fn in list(self._observers):
            res = fn(change)
            if res is not None:
                results.append(res)
        return results

    def _has_live_callbacks(self) -> bool:
        return bool(self._observers)

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        raise NotImplementedError

    def _repr_html_(self) -> str:
        base = self.to_html()
        if self._has_live_callbacks():
            wid = self.widget_id
            return (
                f'<div class="nb-live-box">'
                f"{base}"
                f'<div id="{wid}_out" class="nb-interact-out"></div>'
                f"</div>"
            )
        return base


class IntSlider(_BaseWidget):
    def __init__(
        self,
        value: int = 0,
        min: int = 0,
        max: int = 100,
        step: int = 1,
        description: str = "Valor",
    ):
        super().__init__(value=int(value), description=description)
        self.min = int(min)
        self.max = int(max)
        self.step = int(step)

    def coerce_value(self, raw: Any) -> int:
        return int(round(float(raw)))

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        data_attr = (
            f' data-interact="{interact_id}" data-param="{html.escape(param_name)}"'
            if interact_id and param_name
            else (f' data-widget-live="{wid}"' if self._has_live_callbacks() else "")
        )
        return (
            f'<div class="nb-widget">'
            f'<label for="{wid}">{desc}</label>'
            f'<input id="{wid}" type="range" min="{self.min}" max="{self.max}" '
            f'step="{self.step}" value="{self.value}"{data_attr} '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=this.value;'
            f'window._nbEmitChange && window._nbEmitChange(this)"/>'
            f'<span id="{wid}_val" class="nb-widget-val">{self.value}</span>'
            f"</div>"
        )


class FloatSlider(_BaseWidget):
    def __init__(
        self,
        value: float = 0.0,
        min: float = 0.0,
        max: float = 10.0,
        step: float = 0.1,
        description: str = "Valor",
    ):
        super().__init__(value=float(value), description=description)
        self.min = float(min)
        self.max = float(max)
        self.step = float(step)

    def coerce_value(self, raw: Any) -> float:
        return float(raw)

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        data_attr = (
            f' data-interact="{interact_id}" data-param="{html.escape(param_name)}"'
            if interact_id and param_name
            else (f' data-widget-live="{wid}"' if self._has_live_callbacks() else "")
        )
        return (
            f'<div class="nb-widget">'
            f'<label for="{wid}">{desc}</label>'
            f'<input id="{wid}" type="range" min="{self.min}" max="{self.max}" '
            f'step="{self.step}" value="{self.value}"{data_attr} '
            f'oninput="document.getElementById(\'{wid}_val\').textContent=Number(this.value).toFixed(2);'
            f'window._nbEmitChange && window._nbEmitChange(this)"/>'
            f'<span id="{wid}_val" class="nb-widget-val">{self.value:.2f}</span>'
            f"</div>"
        )


class Dropdown(_BaseWidget):
    def __init__(
        self,
        options: list[Any] | None = None,
        value: Any = None,
        description: str = "Opção",
    ):
        opts = list(options or [])
        if value is None and opts:
            value = opts[0]
        super().__init__(value=value, description=description)
        self.options = opts

    def coerce_value(self, raw: Any) -> Any:
        raw_str = str(raw)
        for opt in self.options:
            if str(opt) == raw_str:
                return opt
        return raw

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        data_attr = (
            f' data-interact="{interact_id}" data-param="{html.escape(param_name)}"'
            if interact_id and param_name
            else (f' data-widget-live="{wid}"' if self._has_live_callbacks() else "")
        )
        opts_html = "".join(
            f'<option value="{html.escape(str(o))}"'
            f'{" selected" if o == self.value else ""}>{html.escape(str(o))}</option>'
            for o in self.options
        )
        return (
            f'<div class="nb-widget">'
            f'<label for="{wid}">{desc}</label>'
            f'<select id="{wid}"{data_attr} '
            f'onchange="window._nbEmitChange && window._nbEmitChange(this, true)">{opts_html}</select>'
            f"</div>"
        )


class Checkbox(_BaseWidget):
    def __init__(self, value: bool = False, description: str = "Ativar"):
        super().__init__(value=bool(value), description=description)

    def coerce_value(self, raw: Any) -> bool:
        if isinstance(raw, bool):
            return raw
        return str(raw).lower() in {"true", "1", "yes", "on"}

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        checked = " checked" if self.value else ""
        data_attr = (
            f' data-interact="{interact_id}" data-param="{html.escape(param_name)}"'
            if interact_id and param_name
            else (f' data-widget-live="{wid}"' if self._has_live_callbacks() else "")
        )
        return (
            f'<div class="nb-widget">'
            f'<input id="{wid}" type="checkbox"{checked}{data_attr} '
            f'onchange="window._nbEmitChange && window._nbEmitChange(this, true)"/>'
            f'<label for="{wid}">{desc}</label>'
            f"</div>"
        )


class Text(_BaseWidget):
    def __init__(self, value: str = "", description: str = "Texto", placeholder: str = ""):
        super().__init__(value=str(value), description=description)
        self.placeholder = placeholder

    def coerce_value(self, raw: Any) -> str:
        return str(raw)

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        data_attr = (
            f' data-interact="{interact_id}" data-param="{html.escape(param_name)}"'
            if interact_id and param_name
            else (f' data-widget-live="{wid}"' if self._has_live_callbacks() else "")
        )
        return (
            f'<div class="nb-widget">'
            f'<label for="{wid}">{desc}</label>'
            f'<input id="{wid}" type="text" value="{html.escape(self.value)}" '
            f'placeholder="{html.escape(self.placeholder)}"{data_attr} '
            f'oninput="window._nbEmitChange && window._nbEmitChange(this)"/>'
            f"</div>"
        )


class Button(_BaseWidget):
    """ipywidgets.Button compatible button with `.on_click(callback)`."""

    def __init__(self, description: str = "Executar", button_style: str = "primary"):
        super().__init__(value=None, description=description)
        self.button_style = button_style
        self._click_handlers: list[Callable[[Button], Any]] = []

    def on_click(self, handler: Callable[[Button], Any]) -> None:
        if callable(handler):
            self._click_handlers.append(handler)
            _register_if_active(self)

    def fire_click(self) -> list[Any]:
        results = []
        for fn in list(self._click_handlers):
            res = fn(self)
            if res is not None:
                results.append(res)
        return results

    def _has_live_callbacks(self) -> bool:
        return bool(self._click_handlers)

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        wid = self.widget_id
        desc = html.escape(self.description)
        return (
            f'<button id="{wid}" type="button" class="nb-btn nb-btn-{html.escape(self.button_style)}" '
            f'onclick="window._nbEmitClick && window._nbEmitClick(\'{wid}\')">{desc}</button>'
        )


class VBox(_BaseWidget):
    def __init__(self, children: list[Any] | None = None):
        super().__init__(value=None, description="")
        self.children = list(children or [])

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        inner = "".join(
            c._repr_html_() if hasattr(c, "_repr_html_") else html.escape(str(c))
            for c in self.children
        )
        return f'<div class="nb-vbox">{inner}</div>'


class HBox(_BaseWidget):
    def __init__(self, children: list[Any] | None = None):
        super().__init__(value=None, description="")
        self.children = list(children or [])

    def to_html(self, interact_id: str | None = None, param_name: str | None = None) -> str:
        inner = "".join(
            c._repr_html_() if hasattr(c, "_repr_html_") else html.escape(str(c))
            for c in self.children
        )
        return f'<div class="nb-hbox">{inner}</div>'


def _coerce_spec_to_widget(name: str, spec: Any) -> _BaseWidget:
    if isinstance(spec, _BaseWidget):
        if not spec.description:
            spec.description = name
        return spec
    if isinstance(spec, bool):
        return Checkbox(value=spec, description=name)
    if isinstance(spec, tuple) and len(spec) in (2, 3):
        if all(isinstance(v, int) for v in spec):
            step = spec[2] if len(spec) == 3 else 1
            return IntSlider(value=spec[0], min=spec[0], max=spec[1], step=step, description=name)
        if all(isinstance(v, (int, float)) for v in spec):
            step = float(spec[2]) if len(spec) == 3 else 0.1
            return FloatSlider(value=float(spec[0]), min=float(spec[0]), max=float(spec[1]), step=step, description=name)
    if isinstance(spec, list):
        return Dropdown(options=spec, value=spec[0] if spec else None, description=name)
    if isinstance(spec, int):
        return IntSlider(value=spec, min=min(0, spec), max=max(spec * 3, 10), step=1, description=name)
    if isinstance(spec, float):
        return FloatSlider(value=spec, min=min(0.0, spec), max=max(spec * 3.0, 10.0), step=0.1, description=name)
    return Text(value=str(spec), description=name)


def interact(func: Callable[..., Any], **kwargs: Any) -> HTML:
    """Live ipywidgets-compatible `interact` supporting 1 or multiple parameters.

    Registers the Python function and widgets in the active kernel session so
    any change to sliders, dropdowns, checkboxes, or text inputs re-executes
    `func(...)` in Python and updates the rendered output (HTML, DataFrames,
    Matplotlib PNGs, or Plotly charts) in real time.
    """
    interact_id = f"interact_{uuid.uuid4().hex[:10]}"
    widgets_map: dict[str, _BaseWidget] = {}
    resolved: dict[str, Any] = {}
    controls_html: list[str] = []

    for param_name, spec in kwargs.items():
        w = _coerce_spec_to_widget(param_name, spec)
        widgets_map[param_name] = w
        resolved[param_name] = w.value
        controls_html.append(w.to_html(interact_id=interact_id, param_name=param_name))

    if _CURRENT_REGISTRY is not None:
        _CURRENT_REGISTRY.register_interact(interact_id, func, widgets_map)

    initial_res = func(**resolved)
    body_parts: list[str] = []
    has_figs = False

    # Embed any Matplotlib figures generated during initial render directly
    # inside the interact output div so live updates replace them cleanly
    # instead of leaving a stale duplicate PNG below the iframe.
    try:
        import base64
        import io
        import matplotlib.pyplot as _plt

        fig_nums = _plt.get_fignums()
        has_figs = bool(fig_nums)
        for fig_num in fig_nums:
            fig = _plt.figure(fig_num)
            img_buf = io.BytesIO()
            fig.savefig(
                img_buf,
                format="png",
                dpi=130,
                bbox_inches="tight",
                facecolor=fig.get_facecolor(),
            )
            img_b64 = base64.b64encode(img_buf.getvalue()).decode("ascii")
            body_parts.append(
                f'<div class="nb-cb-img"><img src="data:image/png;base64,{img_b64}" '
                f'style="max-width:100%;height:auto;border-radius:6px;background:#fff;padding:6px;"/></div>'
            )
        if fig_nums:
            _plt.close("all")
    except Exception:
        pass

    if initial_res is not None:
        if hasattr(initial_res, "_repr_html_"):
            body_parts.insert(0, str(initial_res._repr_html_()))
        elif not has_figs and isinstance(initial_res, (str, int, float, bool)):
            text = str(initial_res)
            if len(text) <= 300:
                body_parts.append(f"<pre>{html.escape(text)}</pre>")

    initial_body = "".join(body_parts)

    return HTML(
        f'<div class="nb-interact" data-interact-root="{interact_id}">'
        f'<div class="nb-hbox">{"".join(controls_html)}</div>'
        f'<div id="{interact_id}_out" class="nb-interact-out">{initial_body}</div>'
        f"</div>"
    )
