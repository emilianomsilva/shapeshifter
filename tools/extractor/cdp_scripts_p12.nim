## Phase 11-12 Chrome DevTools JS extractors: ARIA, reactive data-bind, compiled CSS class deltas, and split-docking.
## Imported cleanly by tools/extractor/cdp_scripts.nim.

const
  P12JsHelpers* = r"""
function ssColorEq(a, b) {
  return a.r === b.r && a.g === b.g && a.b === b.b && a.a === b.a;
}

function ssExtractClassDeltas(el, probe) {
  const rawList = (el.getAttribute("data-classes") || "").trim();
  if (!rawList) return [];
  const names = rawList.split(",").map(s => s.trim()).filter(Boolean);
  if (names.length === 0) return [];
  const wasActive = new Set(Array.from(el.classList));
  for (const cls of names) el.classList.remove(cls);
  const baseCs = getComputedStyle(el);
  const baseStyle = ssReadVisualStyle(el, probe);
  const baseVisible = !el.hasAttribute("hidden") && baseCs.display !== "none" && baseCs.visibility !== "hidden";
  const out = [];
  for (const cls of names) {
    el.classList.add(cls);
    const cs = getComputedStyle(el);
    const st = ssReadVisualStyle(el, probe);
    const vis = !el.hasAttribute("hidden") && cs.display !== "none" && cs.visibility !== "hidden";
    const d = { className: cls };
    let changed = false;
    if (!ssColorEq(st.bgColor, baseStyle.bgColor)) { d.bgColor = st.bgColor; changed = true; }
    if (!ssColorEq(st.borderColor, baseStyle.borderColor)) { d.borderColor = st.borderColor; changed = true; }
    if (!ssColorEq(st.textColor, baseStyle.textColor)) { d.textColor = st.textColor; changed = true; }
    if (Math.abs(st.borderWidth - baseStyle.borderWidth) > 0.01) { d.borderWidth = st.borderWidth; changed = true; }
    if (Math.abs(st.radius - baseStyle.radius) > 0.01) { d.radius = st.radius; changed = true; }
    if (Math.abs(st.opacity - baseStyle.opacity) > 0.01) { d.opacity = st.opacity; changed = true; }
    if (vis !== baseVisible) { d.visible = vis; changed = true; }
    if (changed) out.push(d);
    el.classList.remove(cls);
  }
  for (const cls of names) {
    if (wasActive.has(cls)) el.classList.add(cls);
  }
  return out;
}

function ssApplyP11AndP12(el, out, probe) {
  const rawRole = (el.getAttribute("role") || "").trim().toLowerCase();
  const roleMap = ["window", "group", "button", "textbox", "list", "listitem", "dialog",
                   "link", "heading", "slider", "switch", "progressbar", "tab", "image"];
  let tagRole = "";
  if (/^H[1-6]$/.test(el.tagName)) tagRole = "heading";
  else if (el.tagName === "A") tagRole = "link";
  else if (el.tagName === "IMG") tagRole = "image";
  else if (el.tagName === "PROGRESS" || el.getAttribute("role") === "progressbar") tagRole = "progressbar";
  const a11yRole = roleMap.includes(rawRole) ? rawRole : tagRole;
  if (a11yRole) out.a11yRole = a11yRole;
  const a11yLabel = (el.getAttribute("aria-label") || el.getAttribute("alt") || "").trim();
  if (a11yLabel) out.a11yLabel = a11yLabel;
  const a11yHint = (el.getAttribute("aria-description") || el.getAttribute("data-a11y-hint") || "").trim();
  if (a11yHint) out.a11yHint = a11yHint;
  const a11yValue = (el.getAttribute("aria-valuetext") || el.getAttribute("data-a11y-value") || "").trim();
  if (a11yValue) out.a11yValue = a11yValue;
  const roAttr = el.getAttribute("readonly");
  if (roAttr !== null || el.readOnly === true || el.getAttribute("aria-readonly") === "true" ||
      el.getAttribute("data-readonly") === "true") {
    out.readOnly = true;
  }

  const bindKey = (el.getAttribute("data-bind") || "").trim();
  if (bindKey) {
    out.bindKey = bindKey;
    const ba = (el.getAttribute("data-bind-attr") || "text").trim();
    if (["text", "value", "visible", "disabled"].includes(ba)) out.bindAttr = ba;
  }
  const activeAttr = (el.getAttribute("data-active-classes") || "").trim();
  if (activeAttr) {
    out.activeClasses = activeAttr.split(",").map(s => s.trim()).filter(Boolean);
  }
  const deltas = ssExtractClassDeltas(el, probe);
  if (deltas.length > 0) out.classDeltas = deltas;

  const dock = (el.getAttribute("data-dock") || "").trim().toLowerCase();
  if (["left", "right", "top", "bottom", "center", "floating"].includes(dock)) {
    out.dockZone = dock;
    const dt = (el.getAttribute("data-dock-title") || "").trim();
    if (dt) out.dockTitle = dt;
    const sr = parseFloat(el.getAttribute("data-split-ratio") || "");
    if (!Number.isNaN(sr) && sr > 0 && sr <= 1) out.splitRatio = sr;
  }
}

function ssNodeDesc(el) {
  return el.id || el.getAttribute("data-panel") || el.getAttribute("data-id") ||
    el.getAttribute("data-input") || el.getAttribute("data-viewport") ||
    el.getAttribute("data-table") || el.tagName.toLowerCase();
}

function ssIsInteractiveKind(kind) {
  return ["button", "textInput", "textArea", "checkbox", "radio", "select", "slider"].includes(kind);
}

function ssMapCursor(raw) {
  const c = (raw || "").trim().toLowerCase();
  if (c === "pointer") return "pointer";
  if (c === "text") return "text";
  if (c === "ew-resize" || c === "col-resize") return "resizeEW";
  if (c === "ns-resize" || c === "row-resize") return "resizeNS";
  if (c === "nwse-resize") return "resizeNWSE";
  if (c === "nesw-resize") return "resizeNESW";
  if (c === "grab") return "grab";
  if (c === "grabbing") return "grabbing";
  if (c === "not-allowed" || c === "no-drop") return "notAllowed";
  if (c === "wait" || c === "progress") return "wait";
  if (c === "crosshair") return "crosshair";
  if (c === "move" || c === "all-scroll") return "move";
  return "default";
}

function ssCollectExtractionWarnings() {
  const warnings = [];
  for (const el of document.querySelectorAll("*")) {
    if (el.shadowRoot) {
      warnings.push("Shadow DOM root ignored on '" + ssNodeDesc(el) + "' (shadow DOM content is not extracted)");
    }
    const cs = getComputedStyle(el);
    if (cs.backgroundImage && cs.backgroundImage !== "none" &&
        !/^(linear|radial)-gradient\(/i.test(cs.backgroundImage.trim())) {
      warnings.push("Unsupported background-image on '" + ssNodeDesc(el) + "': " + cs.backgroundImage.slice(0, 48));
    }
    if (/gradient\(/i.test(cs.backgroundImage || "") && ssSplitTopLevel(cs.backgroundImage, ",").length > 1) {
      warnings.push("Multiple gradient/background layers on '" + ssNodeDesc(el) + "': only the first gradient is extracted");
    }
    if (cs.strokeDasharray && cs.strokeDasharray !== "none" && cs.strokeDasharray.trim() !== "") {
      warnings.push("SVG stroke-dasharray on '" + ssNodeDesc(el) + "' not extracted (paths flatten to solid polylines)");
    }
    if (cs.transform && cs.transform !== "none") {
      const m2 = cs.transform.match(/^matrix\(([^)]+)\)$/);
      if (m2) {
        const p = m2[1].split(",").map(v => parseFloat(v.trim()) || 0);
        if (p.length >= 4 && (Math.abs(p[1]) > 1e-3 || Math.abs(p[2]) > 1e-3)) {
          warnings.push("Rotation/skew transform on '" + ssNodeDesc(el) + "' approximated as scale+translate");
        }
      }
    }
    if (el.tagName === "IMG" && (el.naturalWidth > 2048 || el.naturalHeight > 2048)) {
      warnings.push("Oversized <img> (" + el.naturalWidth + "x" + el.naturalHeight + ") on '" + ssNodeDesc(el) + "' re-encoded full-res");
    }
    for (const pseudo of ["::before", "::after"]) {
      const pcs = getComputedStyle(el, pseudo);
      const c = pcs.content;
      if (c && c !== "none" && c !== "normal" && c !== "\"\"" && c !== "''") {
        warnings.push("CSS " + pseudo + " content (" + c + ") ignored on '" + ssNodeDesc(el) + "'");
      }
    }
  }
  for (const ifr of document.querySelectorAll("iframe")) {
    const desc = ifr.id || ifr.getAttribute("src") || "iframe";
    warnings.push("Iframe ignored: '" + desc + "' (cross-document frames are not extracted)");
  }
  for (const cv of document.querySelectorAll("canvas")) {
    if (!cv.hasAttribute("data-scene2d") && !cv.hasAttribute("data-scene3d")) {
      warnings.push("Canvas bitmap ignored on '" + ssNodeDesc(cv) + "' (use data-scene2d/data-scene3d or <img>)");
    }
  }
  for (const svg of document.querySelectorAll("svg")) {
    if (svg.querySelector("text")) {
      warnings.push("SVG <text> ignored on '" + ssNodeDesc(svg) + "' (flattened shapes only)");
    }
    if (svg.querySelector("defs, use")) {
      warnings.push("SVG <defs>/<use> ignored on '" + ssNodeDesc(svg) + "' (flattened shapes only)");
    }
  }
  return warnings;
}
"""
