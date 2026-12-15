const
  ExtractMotionJs* = "(() => {\n" & SharedJsHelpers & """
  const probe = ssEnsureProbe();
  const cand = ssR1Candidates([]);
  if (cand.error) return JSON.stringify({ error: cand.error });
  const items = cand.items;
  const animations = ssCollectKeyframes(probe);
  const ids = [];
  const byIdx = items.map((it) => {
    ids.push(it.id);
    const el = it.el;
    const cs = getComputedStyle(el);
    const r = el.getBoundingClientRect();
    const m = {};
    const trs = ssReadTransitions(cs);
    if (trs.length > 0) m.transitions = trs;
    const anim = ssReadAnimationSpec(cs);
    if (anim) m.animation = anim;
    const ov = ssExtractOverlay(el, cs, r, probe);
    if (ov) {
      m.overlay = ov;
      m.overlayInitialOpen = el.getAttribute("data-overlay-open") !== "false";
    }
    return m;
  });
  return JSON.stringify({ animations, ids, byIdx });
})()
"""

  DiscoverR1Js* = "(() => {\n" & SharedJsHelpers & """
  const probe = ssEnsureProbe();
  const warnings = ssCollectExtractionWarnings();
  const cand = ssR1Candidates(warnings);
  if (cand.error) return JSON.stringify({ error: cand.error });
  const items = cand.items;
  const titleEl = document.querySelector("title");
  const bodyCs = getComputedStyle(document.body);
  const images = [];
  const seenImgMap = new Map();
  const nodes = items.map((it, idx) => {
    const { el, kind, id } = it;
    el.setAttribute("data-ss-idx", String(idx));
    const cs = getComputedStyle(el);
    let parentClipId = "";
    let parentId = "";
    let hasLayoutParent = false;
    let p = el.parentElement;
    while (p && p !== document.body) {
      const pid = p.getAttribute("data-panel") || p.getAttribute("data-id") || p.getAttribute("data-input") || p.getAttribute("data-viewport") || p.getAttribute("data-textarea") || p.getAttribute("data-rich") || p.getAttribute("data-table");
      if (pid) {
        if (!parentId) {
          parentId = pid;
          hasLayoutParent = p.hasAttribute("data-layout");
        }
        const pcs = getComputedStyle(p);
        if (!parentClipId && (["hidden", "clip", "scroll", "auto"].includes(pcs.overflowX) || ["hidden", "clip", "scroll", "auto"].includes(pcs.overflowY))) {
          parentClipId = pid;
        }
      }
      p = p.parentElement;
    }
    const r = el.getBoundingClientRect();
    const uRect = ssUntransformRect(r, cs);
    let text = "";
    if (kind === "button" || kind === "checkbox" || kind === "radio") text = (el.getAttribute("data-label") || el.textContent || "").replace(/\s+/g, " ").trim();
    else if (kind === "panel" && !el.querySelector(SS_R1_SEL)) text = (el.textContent || "").replace(/\s+/g, " ").trim();
    else if (kind === "textInput" || kind === "textArea") text = el.value !== undefined ? el.value : (el.textContent || "");
    else if (kind === "select") { const opts = Array.from(el.querySelectorAll("option")); const sel = opts[el.selectedIndex >= 0 ? el.selectedIndex : 0]; text = sel ? (sel.textContent || "").trim() : ""; }
    const ovAttr = (el.getAttribute("data-overflow") || "").trim();
    const overflowPolicy = (ovAttr === "shrink" || ovAttr === "shrinkToFit") ? "shrinkToFit" : ((ovAttr === "clip" || ovAttr === "ellipsis") ? ovAttr : ((kind === "textInput" || kind === "textArea") ? "clip" : "ellipsis"));
    const vaAttr = (el.getAttribute("data-valign") || "").trim();
    const textVAlign = (vaAttr === "top" || vaAttr === "center") ? vaAttr : ((kind === "button" || kind === "textInput" || (cs.display.includes("flex") && cs.alignItems === "center")) ? "center" : "top");
    const phColor = (kind === "textInput" || kind === "textArea") ? ssParseRgba(getComputedStyle(el, "::placeholder").color, { r: 140, g: 153, b: 176, a: 255 }) : { r: 140, g: 153, b: 176, a: 255 };
    const out = {
      id, kind, zOrder: idx, parentClipId,
      baseRect: uRect,
      minW: (parseFloat(cs.minWidth) > 0) ? parseFloat(cs.minWidth) : 0,
      minH: (parseFloat(cs.minHeight) > 0) ? parseFloat(cs.minHeight) : 0,
      styleNormal: ssReadVisualStyle(el, probe),
      text,
      i18nKey: el.getAttribute("data-i18n") || "",
      placeholder: (kind === "textInput" || kind === "textArea") ? (el.getAttribute("placeholder") || "") : "",
      placeholderI18nKey: (kind === "textInput" || kind === "textArea") ? (el.getAttribute("data-i18n-placeholder") || "") : "",
      placeholderColor: phColor,
      overflowPolicy,
      minFontSize: Math.max(1, parseFloat(el.getAttribute("data-min-font-size") || "") || 10),
      textVAlign,
      cursor: ssMapCursor(cs.cursor),
      disabled: el.hasAttribute("disabled"),
      visible: !el.hasAttribute("hidden") && cs.display !== "none" && cs.visibility !== "hidden"
    };
    const vpOut = {
      rowHeight: Math.max(1, parseFloat(cs.getPropertyValue("--ss-row-height")) || 32),
      rowPaddingX: Math.max(0, parseFloat(cs.getPropertyValue("--ss-row-padding-x")) || 12),
      rowHoverColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-hover"), { r: 30, g: 38, b: 54, a: 255 }),
      rowSelectedColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-row-selected"), { r: 36, g: 52, b: 82, a: 255 }),
      scrollbarThumbColor: ssResolveCssColor(probe, cs.getPropertyValue("--ss-scrollbar-thumb"), { r: 140, g: 153, b: 176, a: 115 })
    };
    const trackColRaw = cs.getPropertyValue("--ss-scrollbar-track").trim();
    if (trackColRaw) vpOut.scrollbarTrackColor = ssResolveCssColor(probe, trackColRaw, { r: 0, g: 0, b: 0, a: 0 });
    const sbW = parseFloat(cs.getPropertyValue("--ss-scrollbar-width"));
    if (sbW > 0) vpOut.scrollbarWidth = sbW;
    const sbR = parseFloat(cs.getPropertyValue("--ss-scrollbar-radius"));
    if (sbR >= 0) vpOut.scrollbarRadius = sbR;
    if (kind === "viewport") {
      out.viewport = vpOut;
      const sc2 = ssExtractScene2D(el, cs, r, probe);
      if (sc2) out.scene2d = sc2;
      const sc3 = ssExtractScene3D(el, cs, probe);
      if (sc3) out.scene3d = sc3;
    }
    else if (kind === "table") out.table = ssExtractTableSpec(el, cs, probe);
    else if (kind === "checkbox" || kind === "radio" || kind === "select" || kind === "slider") {
      out.form = ssExtractFormSpec(el, kind, cs, probe);
      if (out.cursor === "default") out.cursor = "pointer";
    } else if (kind === "textArea") out.textArea = ssExtractTextAreaSpec(el, cs, probe);
    else if (kind === "richText") out.spans = ssCollectRichSpans(el, out.styleNormal.textColor);
    else {
      const b64 = ssExtractImageB64(el);
      if (b64) {
        const imgId = "img_" + id;
        if (!seenImgMap.has(imgId)) { seenImgMap.set(imgId, true); images.push({ id: imgId, mimeType: "image/png", dataBase64: b64 }); }
        out.imageId = imgId;
      }
      const svgOps = ssFlattenSvgShapes(el, r, SS_R1_SEL);
      if (svgOps.length > 0) out.svgPaths = svgOps;
    }
    if (parentId) out.parentId = parentId;
    const layOut = ssExtractContainerLayout(el, cs);
    if (layOut) out.layout = layOut;
    const fiOut = ssExtractFlexItem(el, cs, hasLayoutParent);
    if (fiOut) out.flexItem = fiOut;
    const bpsOut = ssCollectBreakpoints(el);
    if (bpsOut.length > 0) out.breakpoints = bpsOut;
    const whOut = ssExtractWidgetHint(el, cs, kind, out.styleNormal.textColor);
    if (whOut) out.widgetHint = whOut;
    ssApplyP11AndP12(el, out, probe);
    return out;
  });
  const themeTokens = ssExtractThemeTokens(probe);
  const lightThemeTokens = ssExtractLightThemeTokens(probe, themeTokens);
  return JSON.stringify({
    screenId: (document.body.getAttribute("data-screen") || "").trim(),
    title: titleEl ? (titleEl.textContent || "").trim() : "",
    titleI18nKey: titleEl ? (titleEl.getAttribute("data-i18n") || "") : "",
    direction: document.documentElement.getAttribute("dir") === "rtl" ? "rtl" : "ltr",
    backgroundColor: ssParseRgba(bodyCs.backgroundColor, { r: 15, g: 19, b: 26, a: 255 }),
    fontFamily: (bodyCs.fontFamily || "Inter").trim() || "Inter",
    minWindowW: Math.max(1, parseFloat(bodyCs.minWidth) || 320),
    minWindowH: Math.max(1, parseFloat(bodyCs.minHeight) || 240),
    images,
    ...(themeTokens ? { themeTokens } : {}),
    ...(lightThemeTokens ? { lightThemeTokens } : {}),
    warnings,
    nodes
  });
})()
"""

  SampleR2RectsJs* = "(() => {\n" & P8JsHelpers & """
  const els = Array.from(document.querySelectorAll("[data-ss-idx]")), out = new Array(els.length);
  for (const el of els) {
    const idx = parseInt(el.getAttribute("data-ss-idx"), 10);
    out[idx] = ssUntransformRect(el.getBoundingClientRect(), getComputedStyle(el));
  }
  return JSON.stringify(out);
})()
"""
