"""Lightweight `IPython` / `IPython.display` compatibility shim for Notebook Studio.

Allows standard Jupyter notebooks using:
    from IPython.display import HTML, Video, Image, Audio, Markdown, Latex, Math, display, clear_output
to run cleanly even when the full `IPython` package is not installed.
"""

from __future__ import annotations

import base64
import html as _html
import json as _json
import mimetypes
import sys
import types
from pathlib import Path
from typing import Any, Callable

from views.notebooks.widgets_shim import HTML, Markdown

_ACTIVE_DISPLAY_FN: Callable[..., Any] | None = None


def set_active_display(fn: Callable[..., Any] | None) -> None:
    global _ACTIVE_DISPLAY_FN
    _ACTIVE_DISPLAY_FN = fn


def display(*objs: Any, **kwargs: Any) -> None:
    if _ACTIVE_DISPLAY_FN is not None:
        _ACTIVE_DISPLAY_FN(*objs)
    else:
        for o in objs:
            print(o)


def clear_output(wait: bool = False) -> None:
    return None


class Latex:
    def __init__(self, data: str = ""):
        self.data = str(data or "")

    def _repr_markdown_(self) -> str:
        s = self.data.strip()
        if s.startswith("$") and s.endswith("$"):
            return s
        return f"$${s}$$"

    def _repr_html_(self) -> str:
        return f"<div class=\"nb-latex\">{_html.escape(self.data)}</div>"

    def __repr__(self) -> str:
        return self.data


class Math(Latex):
    pass


class SVG:
    def __init__(self, data: str = "", filename: str | None = None):
        if filename:
            data = Path(filename).read_text(encoding="utf-8")
        self.data = str(data or "")

    def _repr_html_(self) -> str:
        return f'<div class="nb-svg">{self.data}</div>'


class JSON:
    def __init__(self, data: Any):
        self.data = data

    def _repr_html_(self) -> str:
        try:
            pretty = _json.dumps(self.data, indent=2, ensure_ascii=False)
        except Exception:
            pretty = str(self.data)
        return f"<pre>{_html.escape(pretty)}</pre>"


class Code:
    def __init__(self, data: str = "", language: str | None = None):
        self.data = str(data or "")
        self.language = language or ""

    def _repr_html_(self) -> str:
        return f"<pre><code>{_html.escape(self.data)}</code></pre>"


class Pretty:
    def __init__(self, data: Any):
        self.data = data

    def _repr_html_(self) -> str:
        return f"<pre>{_html.escape(str(self.data))}</pre>"


def _read_media_bytes(data: Any = None, filename: str | None = None) -> tuple[bytes | None, str]:
    mime = ""
    if isinstance(data, (bytes, bytearray)):
        return bytes(data), mime
    path_str = filename or (str(data) if isinstance(data, (str, Path)) and Path(str(data)).exists() else None)
    if path_str:
        p = Path(path_str)
        if p.exists() and p.is_file():
            guessed, _ = mimetypes.guess_type(str(p))
            return p.read_bytes(), (guessed or "")
    return None, mime


class Image:
    def __init__(
        self,
        data: Any = None,
        url: str | None = None,
        filename: str | None = None,
        format: str | None = None,
        width: int | str | None = None,
        height: int | str | None = None,
        embed: bool | None = None,
    ):
        self.data = data
        self.url = url
        self.filename = filename
        self.format = format
        self.width = width
        self.height = height

    def _repr_html_(self) -> str:
        style_parts = ["max-width:100%", "height:auto", "border-radius:6px"]
        if self.width:
            w = f"{self.width}px" if isinstance(self.width, int) else str(self.width)
            style_parts.append(f"width:{w}")
        if self.height:
            h = f"{self.height}px" if isinstance(self.height, int) else str(self.height)
            style_parts.append(f"height:{h}")
        style = ";".join(style_parts)

        if self.url:
            return f'<img src="{_html.escape(self.url)}" style="{style}"/>'
        raw, mime = _read_media_bytes(self.data, self.filename)
        if raw is not None:
            mime = mime or (f"image/{self.format}" if self.format else "image/png")
            b64 = base64.b64encode(raw).decode("ascii")
            return f'<img src="data:{mime};base64,{b64}" style="{style}"/>'
        return ""


class Video:
    def __init__(
        self,
        data: Any = None,
        url: str | None = None,
        filename: str | None = None,
        embed: bool = False,
        mimetype: str | None = None,
        width: int | str | None = None,
        height: int | str | None = None,
        html_attributes: str = "controls",
    ):
        self.data = data
        self.url = url
        self.filename = filename
        self.embed = embed
        self.mimetype = mimetype
        self.width = width
        self.height = height
        self.html_attributes = html_attributes

    def _repr_html_(self) -> str:
        style = "max-width:100%;height:auto;border-radius:6px;"
        if self.url:
            return f'<video {self.html_attributes} style="{style}" src="{_html.escape(self.url)}"></video>'
        raw, mime = _read_media_bytes(self.data, self.filename)
        if raw is not None:
            mime = self.mimetype or mime or "video/mp4"
            b64 = base64.b64encode(raw).decode("ascii")
            return (
                f'<video {self.html_attributes} style="{style}">'
                f'<source src="data:{mime};base64,{b64}" type="{mime}">'
                f"</video>"
            )
        return ""


class Audio:
    def __init__(
        self,
        data: Any = None,
        url: str | None = None,
        filename: str | None = None,
        autoplay: bool = False,
    ):
        self.data = data
        self.url = url
        self.filename = filename
        self.autoplay = autoplay

    def _repr_html_(self) -> str:
        auto = " autoplay" if self.autoplay else ""
        if self.url:
            return f'<audio controls{auto} src="{_html.escape(self.url)}"></audio>'
        raw, mime = _read_media_bytes(self.data, self.filename)
        if raw is not None:
            mime = mime or "audio/mpeg"
            b64 = base64.b64encode(raw).decode("ascii")
            return f'<audio controls{auto} src="data:{mime};base64,{b64}"></audio>'
        return ""


def ensure_ipython_shim() -> None:
    """Installs lightweight `IPython` / `IPython.display` modules into `sys.modules`
    if the real `IPython` package is not installed."""
    if "IPython" in sys.modules:
        return
    try:
        import IPython  # noqa: F401

        return
    except ImportError:
        pass

    ip_mod = types.ModuleType("IPython")
    ip_mod.__path__ = []  # mark as package
    ip_mod.__version__ = "8.30.0"
    ip_mod.version_info = (8, 30, 0, "")
    ip_mod.get_ipython = lambda: None

    disp_mod = types.ModuleType("IPython.display")
    for name, obj in {
        "HTML": HTML,
        "Markdown": Markdown,
        "Latex": Latex,
        "Math": Math,
        "SVG": SVG,
        "JSON": JSON,
        "Code": Code,
        "Pretty": Pretty,
        "Image": Image,
        "Video": Video,
        "Audio": Audio,
        "display": display,
        "clear_output": clear_output,
    }.items():
        setattr(disp_mod, name, obj)

    ip_mod.display = disp_mod
    sys.modules["IPython"] = ip_mod
    sys.modules["IPython.display"] = disp_mod

