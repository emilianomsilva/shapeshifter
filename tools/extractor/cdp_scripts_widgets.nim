## Browser-side JavaScript extractors for Formatted Tables & Form Controls (Task 3).
## Imported cleanly by tools/extractor/cdp_scripts.nim.

const
  WidgetJsHelpers* = r"""
function ssExtractTableSpec(el, cs, probe) {
  const ths = Array.from(el.querySelectorAll("thead th, th"));
  const columns = ths.map((th) => {
    const tcs = getComputedStyle(th);
    const tr = th.getBoundingClientRect();
    const ta = tcs.textAlign === "center" ? "center" : ((tcs.textAlign === "right" || tcs.textAlign === "end") ? "right" : "left");
    return {
      title: (th.textContent || "").replace(/\s+/g, " ").trim(),
      width: Math.max(24, tr.width || 100),
      align: ta,
      sortable: th.getAttribute("data-sortable") !== "false"
    };
  });
  if (columns.length === 0) {
    columns.push({ title: "Column 1", width: Math.max(60, el.getBoundingClientRect().width || 120), align: "left", sortable: true });
  }
  const initialRows = [];
  const trs = Array.from(el.querySelectorAll("tbody tr"));
  for (const row of trs) {
    const cells = Array.from(row.querySelectorAll("td")).map(td => (td.textContent || "").replace(/\s+/g, " ").trim());
    if (cells.length > 0) initialRows.push(cells);
  }
  const firstTh = ths[0];
  const hdrBg = firstTh ? ssParseRgba(getComputedStyle(firstTh).backgroundColor, { r: 17, g: 24, b: 39, a: 255 })
                        : ssResolveCssColor(probe, cs.getPropertyValue("--ss-header-bg"), { r: 17, g: 24, b: 39, a: 255 });
  const hdrTxt = firstTh ? ssParseRgba(getComputedStyle(firstTh).color, { r: 248, g: 250, b: 252, a: 255 })
                         : ssResolveCssColor(probe, cs.getPropertyValue("--ss-header-color"), { r: 248, g: 250, b: 252, a: 255 });
  const out = {
    columns,
    headerHeight: Math.max(22, parseFloat(cs.getPropertyValue("--ss-header-height")) || (firstTh ? firstTh.getBoundingClientRect().height : 34) || 34),
    rowHeight: Math.max(18, parseFloat(cs.getPropertyValue("--ss-row-height")) || 30),
    cellPaddingX: Math.max(0, parseFloat(cs.getPropertyValue("--ss-cell-padding-x")) || 10),
    headerBgColor: hdrBg,
    headerTextColor: hdrTxt,
    rowEvenBgColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-even"), { r: 12, g: 19, b: 34, a: 255 }),
    rowOddBgColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-odd"), { r: 17, g: 27, b: 46, a: 255 }),
    rowHoverColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-hover"), { r: 23, g: 37, b: 54, a: 255 }),
    rowSelectedColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-selected"), { r: 6, g: 78, b: 59, a: 255 }),
    gridLineColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-grid-line"), { r: 30, g: 41, b: 59, a: 255 }),
    scrollbarThumbColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-scrollbar-thumb"), { r: 16, g: 185, b: 129, a: 180 })
  };
  if (initialRows.length > 0) out.initialRows = initialRows;
  const trackRaw = cs.getPropertyValue("--ss-scrollbar-track").trim();
  if (trackRaw) out.scrollbarTrackColor = ssResolveCssColor(probe, trackRaw, { r: 0, g: 0, b: 0, a: 0 });
  const sbW = parseFloat(cs.getPropertyValue("--ss-scrollbar-width"));
  if (sbW > 0) out.scrollbarWidth = sbW;
  const sbR = parseFloat(cs.getPropertyValue("--ss-scrollbar-radius"));
  if (sbR >= 0) out.scrollbarRadius = sbR;
  return out;
}

function ssExtractFormSpec(el, kind, cs, probe) {
  const accent = ssResolveCssColor(probe, cs.accentColor || cs.getPropertyValue("--ss-accent"), { r: 16, g: 185, b: 129, a: 255 });
  if (kind === "checkbox" || kind === "radio") {
    return {
      checked: Boolean(el.checked || el.hasAttribute("checked") || el.getAttribute("data-checked") === "true"),
      radioGroup: (el.getAttribute("name") || el.getAttribute("data-group") || ""),
      accentColor: accent
    };
  }
  if (kind === "slider") {
    const sMin = parseFloat(el.getAttribute("min") || "0") || 0;
    const sMax = parseFloat(el.getAttribute("max") || "100");
    const stepRaw = parseFloat(el.getAttribute("step") || "1");
    const valRaw = parseFloat(el.value !== undefined && el.value !== "" ? el.value : (el.getAttribute("value") || String(sMin)));
    return {
      sliderMin: sMin,
      sliderMax: Number.isNaN(sMax) ? 100 : Math.max(sMin + 0.001, sMax),
      sliderStep: Number.isNaN(stepRaw) ? 1 : Math.max(0, stepRaw),
      sliderValue: Number.isNaN(valRaw) ? sMin : valRaw,
      accentColor: accent
    };
  }
  if (kind === "select") {
    const optEls = Array.from(el.querySelectorAll("option"));
    let options = optEls.map(o => (o.textContent || "").trim()).filter(Boolean);
    if (options.length === 0 && el.getAttribute("data-options")) {
      options = el.getAttribute("data-options").split(",").map(s => s.trim()).filter(Boolean);
    }
    const selIdx = Math.max(0, el.selectedIndex >= 0 ? el.selectedIndex : 0);
    return { options, selectedIndex: options.length > 0 ? Math.min(selIdx, options.length - 1) : -1, accentColor: accent };
  }
  return null;
}

function ssExtractThemeTokens(probe) {
  const rs = getComputedStyle(document.documentElement);
  const v = (k, alt) => (rs.getPropertyValue(k) || (alt ? rs.getPropertyValue(alt) : "") || "").trim();
  const colPairs = [
    ["bgApp", "--bg-app", "--ss-bg-app"],
    ["bgSurface", "--bg-surface", "--ss-bg-surface"],
    ["bgElevated", "--bg-elevated", "--ss-bg-elevated"],
    ["border", "--border", "--ss-border"],
    ["textMain", "--text-main", "--ss-text-primary"],
    ["textMuted", "--text-muted", "--ss-text-muted"],
    ["accent", "--accent", "--ss-accent"],
    ["accentHover", "--accent-hover", "--ss-accent-hover"],
    ["accentActive", "--accent-active", "--ss-accent-active"],
    ["selectionColor", "--ss-selection-color", "--selection-color"]
  ];
  const out = {};
  let hasAny = false;
  for (const [key, k1, k2] of colPairs) {
    const raw = v(k1, k2);
    if (raw.length > 0) {
      out[key] = ssResolveCssColor(probe, raw, { r: 16, g: 185, b: 129, a: 255 });
      hasAny = true;
    }
  }
  const fs = parseFloat(v("--font-size-base", "--ss-font-size-base"));
  const rad = parseFloat(v("--radius-md", "--ss-radius-md"));
  const ff = v("--font-family", "--ss-font-family");
  if (!Number.isNaN(fs) && fs >= 10 && fs <= 32) { out.fontSizeBase = fs; hasAny = true; }
  if (!Number.isNaN(rad) && rad >= 0 && rad <= 24) { out.radiusMd = rad; hasAny = true; }
  if (ff.length > 0) { out.fontFamily = ff.replace(/^["']|["']$/g, ""); hasAny = true; }
  return hasAny ? out : null;
}

function ssExtractDocBlocks(el, defCol) {
  const blocks = [];
  const children = Array.from(el.children);
  for (const ch of children) {
    const tag = ch.tagName;
    if (/^H[1-6]$/.test(tag)) {
      blocks.push({ kind: "heading", headingLevel: parseInt(tag[1], 10), spans: ssCollectRichSpans(ch, defCol) });
    } else if (tag === "P") {
      blocks.push({ kind: "paragraph", spans: ssCollectRichSpans(ch, defCol) });
    } else if (tag === "BLOCKQUOTE") {
      blocks.push({ kind: "blockQuote", spans: ssCollectRichSpans(ch, defCol) });
    } else if (tag === "PRE") {
      blocks.push({ kind: "code", spans: [{ text: ch.textContent || "", code: true, color: defCol }] });
    } else if (tag === "HR") {
      blocks.push({ kind: "horizontalRule" });
    } else if (tag === "UL" || tag === "OL") {
      const ord = tag === "OL";
      for (const li of Array.from(ch.children)) {
        if (li.tagName !== "LI") continue;
        const cb = li.querySelector('input[type="checkbox"]');
        if (cb) {
          blocks.push({ kind: "taskItem", taskChecked: !!cb.checked, taskId: cb.id || li.id || ("task_" + blocks.length), spans: ssCollectRichSpans(li, defCol) });
        } else {
          blocks.push({ kind: "listItem", ordered: ord, spans: ssCollectRichSpans(li, defCol) });
        }
      }
    }
  }
  return blocks;
}

function ssExtractWidgetHint(el, cs, kind, defCol) {
  const out = {};
  let hasAny = false;
  const dw = (el.getAttribute("data-widget") || "").trim();
  const da = (el.getAttribute("data-action") || "").trim();
  let dv = (el.getAttribute("data-variant") || "").trim();
  if (!dv && kind === "button") {
    const cls = (typeof el.className === "string") ? el.className : "";
    if (/\b(btn-primary|primary)\b/.test(cls)) dv = "primary";
    else if (/\b(btn-danger|danger)\b/.test(cls)) dv = "danger";
    else if (/\b(btn-ghost|ghost)\b/.test(cls)) dv = "ghost";
    else if (/\b(btn-nav|nav)\b/.test(cls)) dv = "nav";
  }
  if (dw) { out.widgetKind = dw; hasAny = true; }
  else if (el.tagName === "PROGRESS" || el.getAttribute("role") === "progressbar") { out.widgetKind = "progress"; hasAny = true; }
  if (da) { out.action = da; hasAny = true; }
  if (dv) { out.variant = dv; hasAny = true; }
  if (cs.display && cs.display.includes("flex")) {
    const dir = (cs.flexDirection || "row").startsWith("column") ? "column" : "row";
    if (!out.widgetKind) out.widgetKind = (cs.flexWrap === "wrap") ? "wrap" : dir;
    if (cs.flexWrap === "wrap") out.wrap = true;
    const g = parseFloat(cs.gap) || parseFloat(cs.columnGap) || parseFloat(cs.rowGap) || 0;
    if (g > 0) out.gap = g;
    if (cs.alignItems === "center" || cs.alignItems === "stretch" || cs.alignItems === "flex-end") {
      out.crossAlign = cs.alignItems === "flex-end" ? "end" : cs.alignItems;
    }
    if (cs.justifyContent === "space-between") out.mainAlign = "spaceBetween";
    else if (cs.justifyContent === "center") out.mainAlign = "center";
    else if (cs.justifyContent === "flex-end") out.mainAlign = "end";
    hasAny = true;
  }
  const fg = parseFloat(cs.flexGrow);
  if (fg > 0) { out.flexGrow = fg; hasAny = true; }
  if (cs.overflowY === "auto" || cs.overflowY === "scroll") { out.scrollY = true; hasAny = true; }
  if (dw === "document" || (el.tagName === "ARTICLE" && !dw)) {
    const dbs = ssExtractDocBlocks(el, defCol);
    if (dbs.length > 0) {
      if (!out.widgetKind) out.widgetKind = "document";
      out.docBlocks = dbs;
      hasAny = true;
    }
  }
  return hasAny ? out : null;
}
"""
