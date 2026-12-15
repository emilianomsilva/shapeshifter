## Browser-side JavaScript helpers evaluated inside headless Chrome via CDP.
## Kept separate from cdp_session.nim to respect the <=350-LOC file ceiling.

import std/strformat
import ./[cdp_scripts_p10, cdp_scripts_p12, cdp_scripts_p8, cdp_scripts_scene, cdp_scripts_v2, cdp_scripts_widgets]

const
  WaitReadyJs* = """
(async () => {
  if (document.readyState !== "complete") {
    await new Promise((resolve) => window.addEventListener("load", resolve, { once: true }));
  }
  await document.fonts.ready;
  return true;
})()
"""

  FreezeTransitionsJs* = """
(() => {
  let el = document.getElementById("__ss_freeze");
  if (!el) {
    el = document.createElement("style");
    el.id = "__ss_freeze";
    el.textContent = "* { transition: none !important; animation: none !important; }";
    document.head.appendChild(el);
  }
  return true;
})()
"""

  WaitTwoFramesJs* = """
(async () => {
  await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
  return true;
})()
"""

  SharedJsHelpers = """
function ssEnsureProbe() {
  let probe = document.getElementById("__ss_probe");
  if (!probe) {
    probe = document.createElement("span");
    probe.id = "__ss_probe";
    probe.style.display = "none";
    document.body.appendChild(probe);
  }
  return probe;
}

function ssParseRgba(raw, fallback) {
  if (!raw || raw === "transparent") return raw === "transparent" ? { r: 0, g: 0, b: 0, a: 0 } : fallback;
  const m = raw.match(/rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:[,\/\s]+([\d.]+%?))?\s*\)/i);
  if (!m) return fallback;
  let a = 1.0;
  if (m[4] !== undefined) {
    a = m[4].endsWith("%") ? parseFloat(m[4]) / 100.0 : parseFloat(m[4]);
  }
  return {
    r: Math.max(0, Math.min(255, Math.round(parseFloat(m[1])))),
    g: Math.max(0, Math.min(255, Math.round(parseFloat(m[2])))),
    b: Math.max(0, Math.min(255, Math.round(parseFloat(m[3])))),
    a: Math.max(0, Math.min(255, Math.round(a * 255)))
  };
}

function ssResolveCssColor(probe, rawExpr, fallback) {
  if (!rawExpr) return fallback;
  const trimmed = rawExpr.trim();
  if (!trimmed) return fallback;
  probe.style.color = "";
  probe.style.color = trimmed;
  if (!probe.style.color) return fallback;
  return ssParseRgba(getComputedStyle(probe).color, fallback);
}

function ssReadVisualStyle(el, probe) {
  const cs = getComputedStyle(el);
  const bg = ssParseRgba(cs.backgroundColor, { r: 0, g: 0, b: 0, a: 0 });
  const borderCol = ssParseRgba(cs.borderTopColor, { r: 0, g: 0, b: 0, a: 0 });
  const bt = cs.borderTopStyle === "none" ? 0 : (parseFloat(cs.borderTopWidth) || 0);
  const br = cs.borderRightStyle === "none" ? 0 : (parseFloat(cs.borderRightWidth) || 0);
  const bb = cs.borderBottomStyle === "none" ? 0 : (parseFloat(cs.borderBottomWidth) || 0);
  const bl = cs.borderLeftStyle === "none" ? 0 : (parseFloat(cs.borderLeftWidth) || 0);
  const uniformBorder = (bt > 0 && Math.abs(bt - br) < 0.01 && Math.abs(bt - bb) < 0.01 && Math.abs(bt - bl) < 0.01) ? bt : 0;
  const anyBorder = (bt > 0 || br > 0 || bb > 0 || bl > 0);
  const cTop = bt > 0 ? ssParseRgba(cs.borderTopColor, { r: 0, g: 0, b: 0, a: 0 }) : { r: 0, g: 0, b: 0, a: 0 };
  const cRight = br > 0 ? ssParseRgba(cs.borderRightColor, { r: 0, g: 0, b: 0, a: 0 }) : { r: 0, g: 0, b: 0, a: 0 };
  const cBottom = bb > 0 ? ssParseRgba(cs.borderBottomColor, { r: 0, g: 0, b: 0, a: 0 }) : { r: 0, g: 0, b: 0, a: 0 };
  const cLeft = bl > 0 ? ssParseRgba(cs.borderLeftColor, { r: 0, g: 0, b: 0, a: 0 }) : { r: 0, g: 0, b: 0, a: 0 };
  const sameBorderCols = JSON.stringify(cTop) === JSON.stringify(cRight) && JSON.stringify(cTop) === JSON.stringify(cBottom) && JSON.stringify(cTop) === JSON.stringify(cLeft);
  const needsEdgeBorders = anyBorder && (uniformBorder === 0 || !sameBorderCols);
  const rtl = Math.max(0, parseFloat(cs.borderTopLeftRadius) || 0);
  const rtr = Math.max(0, parseFloat(cs.borderTopRightRadius) || 0);
  const rbr = Math.max(0, parseFloat(cs.borderBottomRightRadius) || 0);
  const rbl = Math.max(0, parseFloat(cs.borderBottomLeftRadius) || 0);
  const needsAsymRadii = Math.abs(rtl - rtr) > 0.01 || Math.abs(rtl - rbr) > 0.01 || Math.abs(rtl - rbl) > 0.01;
  const shadows = ssParseShadowList(cs.boxShadow);
  const gradient = ssParseGradient(cs.backgroundImage);
  const fs = Math.max(1, parseFloat(cs.fontSize) || 14);
  const lh = cs.lineHeight === "normal" ? fs * 1.2 : (parseFloat(cs.lineHeight) || fs * 1.2);
  let fw = 400;
  if (cs.fontWeight === "bold") fw = 700;
  else if (cs.fontWeight !== "normal") fw = Math.max(100, Math.min(900, parseInt(cs.fontWeight, 10) || 400));
  const ta = cs.textAlign === "center" ? "center" : ((cs.textAlign === "right" || cs.textAlign === "end") ? "right" : "left");
  const selRaw = cs.getPropertyValue("--ss-selection-color");
  const styleOut = {
    bgColor: bg,
    borderColor: borderCol,
    textColor: ssParseRgba(cs.color, { r: 230, g: 236, b: 245, a: 255 }),
    selectionColor: ssResolveCssColor(probe, selRaw, { r: 51, g: 122, b: 255, a: 110 }),
    borderWidth: uniformBorder,
    radius: rtl,
    fontSize: fs,
    lineHeight: lh,
    fontWeight: fw,
    opacity: Math.max(0, Math.min(1, parseFloat(cs.opacity ?? "1"))),
    padding: {
      top: Math.max(0, parseFloat(cs.paddingTop) || 0),
      right: Math.max(0, parseFloat(cs.paddingRight) || 0),
      bottom: Math.max(0, parseFloat(cs.paddingBottom) || 0),
      left: Math.max(0, parseFloat(cs.paddingLeft) || 0)
    },
    textAlign: ta
  };
  const ls = parseFloat(cs.letterSpacing || "0");
  if (!Number.isNaN(ls) && Math.abs(ls) > 0.0001) styleOut.letterSpacing = ls;
  const ff = (cs.fontFamily || "").toLowerCase();
  if (/(^|,\s*)(monospace|courier new|courier|consolas|menlo|monaco|dejavu sans mono|liberation mono|jetbrains mono|fira code|source code pro|ubuntu mono)\b/.test(ff)) {
    styleOut.monospace = true;
  }
  const olStyle = (cs.outlineStyle || "none").trim().toLowerCase();
  const olW = parseFloat(cs.outlineWidth || "0") || 0;
  if (olStyle !== "none" && olW > 0) {
    styleOut.outlineWidth = olW;
    styleOut.outlineColor = ssParseRgba(cs.outlineColor, { r: 59, g: 130, b: 246, a: 255 });
    styleOut.outlineOffset = parseFloat(cs.outlineOffset || "0") || 0;
  }
  if (needsAsymRadii) {
    styleOut.radii = { topLeft: rtl, topRight: rtr, bottomRight: rbr, bottomLeft: rbl };
  }
  if (needsEdgeBorders) {
    styleOut.edgeWidths = { top: bt, right: br, bottom: bb, left: bl };
    styleOut.edgeColors = { top: cTop, right: cRight, bottom: cBottom, left: cLeft };
  }
  if (shadows.length > 0) {
    styleOut.shadow = shadows[0];
    if (shadows.length > 1) styleOut.shadows = shadows;
  }
  if (gradient) styleOut.gradient = gradient;
  const tr = ssParseMatrixTransform(cs.transform);
  if (tr.hasTransform) {
    styleOut.transform = {
      translateX: tr.translateX, translateY: tr.translateY,
      scaleX: tr.scaleX, scaleY: tr.scaleY
    };
  }
  return styleOut;
}

const SS_R1_SEL = "[data-panel],[data-id],[data-input],[data-viewport],[data-scene2d],[data-scene3d],[data-textarea],[data-rich],[data-table],[data-checkbox],[data-radio],[data-select],[data-slider]";

function ssR1Candidates(warnings) {
  const rawEls = Array.from(document.querySelectorAll(SS_R1_SEL));
  const items = [];
  const seenIds = new Set();
  for (let i = 0; i < rawEls.length; i++) {
    const el = rawEls[i];
    const tags = [
      el.hasAttribute("data-panel") ? ["panel", el.getAttribute("data-panel")] : null,
      el.hasAttribute("data-id") ? ["button", el.getAttribute("data-id")] : null,
      el.hasAttribute("data-input") ? [el.tagName === "TEXTAREA" ? "textArea" : "textInput", el.getAttribute("data-input")] : null,
      el.hasAttribute("data-textarea") ? ["textArea", el.getAttribute("data-textarea")] : null,
      el.hasAttribute("data-rich") ? ["richText", el.getAttribute("data-rich")] : null,
      el.hasAttribute("data-viewport") ? ["viewport", el.getAttribute("data-viewport")] :
        (el.hasAttribute("data-scene2d") ? ["viewport", el.id || "scene2dView"] :
         (el.hasAttribute("data-scene3d") ? ["viewport", el.id || "scene3dView"] : null)),
      el.hasAttribute("data-table") ? ["table", el.getAttribute("data-table")] : null,
      el.hasAttribute("data-checkbox") ? ["checkbox", el.getAttribute("data-checkbox")] : null,
      el.hasAttribute("data-radio") ? ["radio", el.getAttribute("data-radio")] : null,
      el.hasAttribute("data-select") ? ["select", el.getAttribute("data-select")] : null,
      el.hasAttribute("data-slider") ? ["slider", el.getAttribute("data-slider")] : null
    ].filter(Boolean);
    if (tags.length !== 1) return { error: "Element has multiple structural data-* tags at DOM index " + i };
    let [kind, id] = tags[0];
    if (kind === "panel" && !el.querySelector(SS_R1_SEL) && el.querySelector("b,strong,i,em,code,a")) {
      kind = "richText";
    }
    if (!id || !/^[A-Za-z_][A-Za-z0-9_.-]*$/.test(id)) return { error: "Invalid or empty node id: '" + id + "'" };
    if (seenIds.has(id)) return { error: "Duplicate node id: '" + id + "'" };
    const elCs = getComputedStyle(el);
    if (ssIsInteractiveKind(kind) && (elCs.display === "none" || el.getClientRects().length === 0)) {
      warnings.push("Skipped display:none interactive node '" + id + "' (" + kind + ")");
      continue;
    }
    seenIds.add(id);
    const zRaw = parseInt(elCs.zIndex, 10);
    items.push({ el, kind, id, domIdx: i, z: Number.isNaN(zRaw) ? 0 : zRaw });
  }
  items.sort((a, b) => (a.z !== b.z) ? (a.z - b.z) : (a.domIdx - b.domIdx));
  return { items };
}
""" & V2JsHelpers & P8JsHelpers & P10JsHelpers & P12JsHelpers & WidgetJsHelpers & SceneJsHelpers

include ./cdp_scripts_consts_inc

proc sampleStyleForIdxJs*(idx: int): string =
  result = "(() => {\n" & SharedJsHelpers & fmt"""
  const el = document.querySelector('[data-ss-idx="{idx}"]');
  if (!el) return JSON.stringify(null);
  return JSON.stringify(ssReadVisualStyle(el, ssEnsureProbe()));
}})()
"""
