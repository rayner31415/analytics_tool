"""Normalization & validation helpers for Dashboard Canvas Carousel items.

A carousel `DashboardCanvasItem` stores its configuration inside
`perspective_config` (JSONField, zero breaking migrations):

```json
{
  "type": "carousel",
  "auto_play": false,
  "interval_seconds": 8,
  "show_indicators": true,
  "slides": [
    {
      "id": "slide-1",
      "title": "Slide 1",
      "items": [
        {
          "item_id": "nested-1",
          "title": "Receita",
          "table_name": "sales",
          "x": 0, "y": 0, "w": 12, "h": 8,
          "perspective_config": {}
        }
      ]
    }
  ]
}
```
"""

from __future__ import annotations

from typing import Any


def _safe_int(value: Any, default: int, min_val: int, max_val: int) -> int:
    try:
        v = int(value)
    except (TypeError, ValueError):
        return default
    return max(min_val, min(max_val, v))


def normalize_carousel_item(raw: Any, fallback_idx: int) -> dict[str, Any] | None:
    if not isinstance(raw, dict):
        return None
    item_id = str(raw.get("item_id") or raw.get("id") or f"nested-{fallback_idx}").strip()[:64]
    title = str(raw.get("title") or item_id).strip()[:160]
    table_name = str(raw.get("table_name") or "").strip()[:160]
    cfg = raw.get("perspective_config")
    if not isinstance(cfg, dict):
        cfg = raw.get("config") if isinstance(raw.get("config"), dict) else {}
    return {
        "item_id": item_id,
        "title": title,
        "table_name": table_name,
        "x": _safe_int(raw.get("x"), 0, 0, 48),
        "y": _safe_int(raw.get("y"), 0, 0, 500),
        "w": _safe_int(raw.get("w"), 12, 2, 24),
        "h": _safe_int(raw.get("h"), 8, 2, 100),
        "perspective_config": dict(cfg),
    }


def normalize_carousel_config(raw_cfg: Any) -> dict[str, Any]:
    cfg = raw_cfg if isinstance(raw_cfg, dict) else {}
    raw_slides = cfg.get("slides")
    slides: list[dict[str, Any]] = []
    if isinstance(raw_slides, list):
        for s_idx, raw_slide in enumerate(raw_slides):
            if not isinstance(raw_slide, dict):
                continue
            slide_id = str(raw_slide.get("id") or f"slide-{s_idx + 1}").strip()[:64]
            title = str(raw_slide.get("title") or f"Slide {s_idx + 1}").strip()[:120]
            raw_items = raw_slide.get("items")
            items: list[dict[str, Any]] = []
            if isinstance(raw_items, list):
                for i_idx, raw_item in enumerate(raw_items):
                    normalized = normalize_carousel_item(raw_item, i_idx + 1)
                    if normalized is not None:
                        items.append(normalized)
            slides.append(
                {
                    "id": slide_id,
                    "title": title,
                    "items": items,
                }
            )
    if not slides:
        slides = [{"id": "slide-1", "title": "Slide 1", "items": []}]

    return {
        "type": "carousel",
        "auto_play": bool(cfg.get("auto_play", False)),
        "interval_seconds": _safe_int(cfg.get("interval_seconds"), 8, 2, 120),
        "show_indicators": bool(cfg.get("show_indicators", True)),
        "slides": slides,
    }


def is_carousel_item(table_name: str, cfg: Any) -> bool:
    if str(table_name or "").strip().lower() == "carousel":
        return True
    return isinstance(cfg, dict) and str(cfg.get("type") or "").strip().lower() == "carousel"


def normalize_canvas_item_payload(item_data: dict[str, Any]) -> dict[str, Any]:
    """Normalizes carousel items in-place before saving DashboardCanvasItem."""
    table_name = str(item_data.get("table_name") or "")
    cfg = item_data.get("perspective_config")
    if is_carousel_item(table_name, cfg):
        item_data = dict(item_data)
        item_data["table_name"] = "carousel"
        item_data["perspective_config"] = normalize_carousel_config(cfg)
    return item_data

