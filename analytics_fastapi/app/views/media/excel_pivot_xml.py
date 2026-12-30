"""Pure-Python OOXML native Excel PivotTable injector.

Post-processes an `.xlsx` byte buffer produced by `openpyxl` using only
`zipfile` and `xml.etree.ElementTree` to inject:
- `xl/pivotCache/pivotCacheDefinition1.xml` (`refreshOnLoad="1"`)
- `xl/pivotTables/pivotTable1.xml` (respecting exact row/col/value order)
- Relationship files (`.rels`) for workbook, pivotTable, and worksheet
- `[Content_Types].xml` overrides
- `<pivotCaches>` entry in `xl/workbook.xml`

When opened in Microsoft Excel (Windows/Mac), Excel automatically populates
the interactive native PivotTable directly from the `Dados` worksheet.
"""

from __future__ import annotations

import io
import zipfile
from xml.etree import ElementTree as ET
from xml.sax.saxutils import quoteattr

_SSML_NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
_REL_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
_PKG_REL_NS = "http://schemas.openxmlformats.org/package/2006/relationships"
_CT_NS = "http://schemas.openxmlformats.org/package/2006/content-types"

_REL_TYPE_PIVOT_CACHE = (
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/pivotCacheDefinition"
)
_REL_TYPE_PIVOT_TABLE = (
    "http://schemas.openxmlformats.org/officeDocument/2006/relationships/pivotTable"
)
_CT_PIVOT_CACHE = (
    "application/vnd.openxmlformats-officedocument.spreadsheetml.pivotCacheDefinition+xml"
)
_CT_PIVOT_TABLE = (
    "application/vnd.openxmlformats-officedocument.spreadsheetml.pivotTable+xml"
)

_SUBTOTAL_MAP = {
    "SUM": "sum",
    "AVG": "average",
    "MEAN": "average",
    "COUNT": "count",
    "MIN": "min",
    "MAX": "max",
}


def _col_letter(idx_1based: int) -> str:
    letters = ""
    n = idx_1based
    while n > 0:
        n, rem = divmod(n - 1, 26)
        letters = chr(65 + rem) + letters
    return letters


def _next_rid(rels_root: ET.Element) -> str:
    max_num = 0
    for el in rels_root:
        rid = el.attrib.get("Id", "")
        if rid.startswith("rId") and rid[3:].isdigit():
            max_num = max(max_num, int(rid[3:]))
    return f"rId{max_num + 1}"


def _build_cache_definition_xml(
    *,
    source_sheet: str,
    source_ref: str,
    columns: list[str],
    numeric_cols: set[str],
) -> bytes:
    fields_xml = []
    for col in columns:
        is_num = col in numeric_cols
        shared_attr = (
            'containsSemiMixedTypes="0" containsString="0" containsNumber="1"'
            if is_num
            else 'containsBlank="1"'
        )
        fields_xml.append(
            f'<cacheField name={quoteattr(col)} numFmtId="0">'
            f"<sharedItems {shared_attr}/>"
            f"</cacheField>"
        )
    xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        f'<pivotCacheDefinition xmlns="{_SSML_NS}" xmlns:r="{_REL_NS}" '
        'refreshOnLoad="1" saveData="0" recordCount="0">'
        '<cacheSource type="worksheet">'
        f"<worksheetSource ref={quoteattr(source_ref)} sheet={quoteattr(source_sheet)}/>"
        "</cacheSource>"
        f'<cacheFields count="{len(columns)}">'
        + "".join(fields_xml)
        + "</cacheFields>"
        "</pivotCacheDefinition>"
    )
    return xml.encode("utf-8")


def _build_pivot_table_xml(
    *,
    cache_id: int,
    columns: list[str],
    row_fields: list[str],
    col_fields: list[str],
    value_fields: list[dict[str, str]],
    location_ref: str,
) -> bytes:
    col_index = {c: i for i, c in enumerate(columns)}
    row_set = set(row_fields)
    col_set = set(col_fields)
    val_set = {v["column"] for v in value_fields}

    pivot_fields_xml = []
    for col in columns:
        attrs = ['showAll="0"']
        if col in row_set:
            attrs.insert(0, 'axis="axisRow"')
        elif col in col_set:
            attrs.insert(0, 'axis="axisCol"')
        if col in val_set:
            attrs.append('dataField="1"')
        if col in row_set or col in col_set:
            pivot_fields_xml.append(
                f'<pivotField {" ".join(attrs)}>'
                '<items count="1"><item t="default"/></items>'
                "</pivotField>"
            )
        else:
            pivot_fields_xml.append(f'<pivotField {" ".join(attrs)}/>')

    row_xml = ""
    if row_fields:
        r_items = "".join(f'<field x="{col_index[rf]}"/>' for rf in row_fields)
        row_xml = f'<rowFields count="{len(row_fields)}">{r_items}</rowFields>'

    col_entries = [str(col_index[cf]) for cf in col_fields]
    if len(value_fields) > 1:
        # `-2` is the OOXML sentinel for the virtual "Values" field
        col_entries.append("-2")
    col_xml = ""
    if col_entries:
        c_items = "".join(f'<field x="{x}"/>' for x in col_entries)
        col_xml = f'<colFields count="{len(col_entries)}">{c_items}</colFields>'

    data_items = []
    for vf in value_fields:
        vcol = vf["column"]
        agg = vf.get("aggregation", "SUM").upper()
        subtotal = _SUBTOTAL_MAP.get(agg, "sum")
        display_name = f"{agg} de {vcol}"
        data_items.append(
            f'<dataField name={quoteattr(display_name)} fld="{col_index[vcol]}" '
            f'subtotal="{subtotal}" baseField="0" baseItem="0"/>'
        )
    data_xml = (
        f'<dataFields count="{len(data_items)}">' + "".join(data_items) + "</dataFields>"
        if data_items
        else ""
    )

    xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        f'<pivotTableDefinition xmlns="{_SSML_NS}" '
        f'name="PivotTable1" cacheId="{cache_id}" '
        'applyNumberFormats="0" applyBorderFormats="0" applyFontFormats="0" '
        'applyPatternFormats="0" applyAlignmentFormats="0" applyWidthHeightFormats="1" '
        'dataCaption="Valores" updatedVersion="6" minRefreshableVersion="3" '
        'useAutoFormatting="1" itemPrintTitles="1" createdVersion="6" indent="0" '
        'outline="1" outlineData="1" multipleFieldFilters="0">'
        f'<location ref={quoteattr(location_ref)} firstHeaderRow="1" firstDataRow="1" firstDataCol="1"/>'
        f'<pivotFields count="{len(columns)}">'
        + "".join(pivot_fields_xml)
        + "</pivotFields>"
        + row_xml
        + col_xml
        + data_xml
        + '<pivotTableStyleInfo name="PivotStyleMedium9" showRowHeaders="1" '
        'showColHeaders="1" showRowStripes="0" showColStripes="0" showLastColumn="1"/>'
        "</pivotTableDefinition>"
    )
    return xml.encode("utf-8")


def inject_native_pivot_table(
    xlsx_bytes: bytes,
    *,
    source_sheet: str,
    target_sheet_index_1based: int,
    columns: list[str],
    row_count: int,
    numeric_cols: set[str],
    row_fields: list[str],
    col_fields: list[str],
    value_fields: list[dict[str, str]],
    location_ref: str = "A4:F20",
) -> bytes:
    """Injects a native OOXML PivotTable into an existing `.xlsx` buffer."""
    if not columns or row_count <= 0 or not value_fields:
        return xlsx_bytes

    valid_rows = [r for r in row_fields if r in columns]
    valid_cols = [c for c in col_fields if c in columns and c not in valid_rows]
    valid_vals = [v for v in value_fields if v.get("column") in columns]
    if not valid_vals:
        return xlsx_bytes

    source_ref = f"A1:{_col_letter(len(columns))}{row_count + 1}"
    cache_id = 1

    in_buf = io.BytesIO(xlsx_bytes)
    with zipfile.ZipFile(in_buf, "r") as zin:
        entries: dict[str, bytes] = {name: zin.read(name) for name in zin.namelist()}

    # 1. Add pivotCacheDefinition1.xml and pivotTable1.xml
    cache_path = "xl/pivotCache/pivotCacheDefinition1.xml"
    pt_path = "xl/pivotTables/pivotTable1.xml"
    pt_rels_path = "xl/pivotTables/_rels/pivotTable1.xml.rels"

    entries[cache_path] = _build_cache_definition_xml(
        source_sheet=source_sheet,
        source_ref=source_ref,
        columns=columns,
        numeric_cols=numeric_cols,
    )
    entries[pt_path] = _build_pivot_table_xml(
        cache_id=cache_id,
        columns=columns,
        row_fields=valid_rows,
        col_fields=valid_cols,
        value_fields=valid_vals,
        location_ref=location_ref,
    )
    entries[pt_rels_path] = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        f'<Relationships xmlns="{_PKG_REL_NS}">'
        f'<Relationship Id="rId1" Type="{_REL_TYPE_PIVOT_CACHE}" '
        'Target="../pivotCache/pivotCacheDefinition1.xml"/>'
        "</Relationships>"
    ).encode("utf-8")

    # 2. Register pivotTable1.xml on target worksheet rels
    ws_rels_path = f"xl/worksheets/_rels/sheet{target_sheet_index_1based}.xml.rels"
    ET.register_namespace("", _PKG_REL_NS)
    if ws_rels_path in entries:
        ws_rels_root = ET.fromstring(entries[ws_rels_path])
    else:
        ws_rels_root = ET.Element(f"{{{_PKG_REL_NS}}}Relationships")
    ws_rid = _next_rid(ws_rels_root)
    ET.SubElement(
        ws_rels_root,
        f"{{{_PKG_REL_NS}}}Relationship",
        {"Id": ws_rid, "Type": _REL_TYPE_PIVOT_TABLE, "Target": "../pivotTables/pivotTable1.xml"},
    )
    entries[ws_rels_path] = ET.tostring(ws_rels_root, encoding="utf-8", xml_declaration=True)

    # 3. Register pivotCacheDefinition1.xml in xl/_rels/workbook.xml.rels
    wb_rels_path = "xl/_rels/workbook.xml.rels"
    wb_rels_root = ET.fromstring(entries[wb_rels_path])
    cache_rid = _next_rid(wb_rels_root)
    ET.SubElement(
        wb_rels_root,
        f"{{{_PKG_REL_NS}}}Relationship",
        {
            "Id": cache_rid,
            "Type": _REL_TYPE_PIVOT_CACHE,
            "Target": "pivotCache/pivotCacheDefinition1.xml",
        },
    )
    entries[wb_rels_path] = ET.tostring(wb_rels_root, encoding="utf-8", xml_declaration=True)

    # 4. Add <pivotCaches> to xl/workbook.xml
    wb_path = "xl/workbook.xml"
    ET.register_namespace("", _SSML_NS)
    ET.register_namespace("r", _REL_NS)
    wb_root = ET.fromstring(entries[wb_path])
    pivot_caches = wb_root.find(f"{{{_SSML_NS}}}pivotCaches")
    if pivot_caches is None:
        pivot_caches = ET.SubElement(wb_root, f"{{{_SSML_NS}}}pivotCaches")
    ET.SubElement(
        pivot_caches,
        f"{{{_SSML_NS}}}pivotCache",
        {"cacheId": str(cache_id), f"{{{_REL_NS}}}id": cache_rid},
    )
    entries[wb_path] = ET.tostring(wb_root, encoding="utf-8", xml_declaration=True)

    # 5. Register MIME type overrides in [Content_Types].xml
    ct_path = "[Content_Types].xml"
    ET.register_namespace("", _CT_NS)
    ct_root = ET.fromstring(entries[ct_path])
    existing_parts = {el.attrib.get("PartName") for el in ct_root}
    for part_name, ctype in [
        (f"/{cache_path}", _CT_PIVOT_CACHE),
        (f"/{pt_path}", _CT_PIVOT_TABLE),
    ]:
        if part_name not in existing_parts:
            ET.SubElement(
                ct_root,
                f"{{{_CT_NS}}}Override",
                {"PartName": part_name, "ContentType": ctype},
            )
    entries[ct_path] = ET.tostring(ct_root, encoding="utf-8", xml_declaration=True)

    out_buf = io.BytesIO()
    with zipfile.ZipFile(out_buf, "w", zipfile.ZIP_DEFLATED) as zout:
        for name, data in entries.items():
            zout.writestr(name, data)
    return out_buf.getvalue()

