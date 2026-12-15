## Template locale JSON + starter HTML validation (AUDIT STEP-28/DOC-09).
## Checks that the committed template locale catalogs parse, carry the required
## fields/keys, agree with each other, and that the starter HTML references only
## keys present in those catalogs (and stays in sync with ui/main.html).

import std/[algorithm, json, os, sets, strutils]

const
  TemplateRequiredKeys = ["schemaVersion", "locale", "displayName", "direction", "messages"]
  TemplateExpectedLocales = ["templates/locales_en_US.json", "templates/locales_pt_BR.json"]
  TemplateHtml = "templates/ui_starter_main.html"

proc collectHtmlI18nKeys(html: string): HashSet[string] =
  result = initHashSet[string]()
  for marker in ["data-i18n=\"", "data-i18n-placeholder=\""]:
    var pos = 0
    while true:
      let hit = html.find(marker, pos)
      if hit < 0: break
      let start = hit + marker.len
      let close = html.find('"', start)
      if close < 0: break
      let key = html[start ..< close]
      if key.len > 0: result.incl(key)
      pos = close + 1

proc validateTemplateLocale(rootDir, rel: string;
                            errors: var seq[string]): HashSet[string] =
  result = initHashSet[string]()
  let path = rootDir / rel
  try:
    let doc = parseFile(path)
    if doc.kind != JObject:
      errors.add(rel & ": template locale JSON must be an object")
      return
    for field in TemplateRequiredKeys:
      if not doc.hasKey(field):
        errors.add(rel & ": template locale missing field `" & field & "`")
    if doc.hasKey("direction"):
      if doc["direction"].kind != JString or
         doc["direction"].getStr() notin ["ltr", "rtl"]:
        errors.add(rel & ": template locale direction must be \"ltr\" or \"rtl\"")
    if doc.hasKey("messages"):
      if doc["messages"].kind != JObject:
        errors.add(rel & ": template locale `messages` must be an object")
      else:
        for key, value in doc["messages"]:
          discard value
          result.incl(key)
        if "lang.ar" notin result:
          errors.add(rel & ": template locale messages missing `lang.ar`")
  except CatchableError as e:
    errors.add(rel & ": invalid template locale JSON: " & e.msg)

proc auditTemplateGuards*(rootDir: string; errors: var seq[string]) =
  let tmplDir = rootDir / "templates"
  if not dirExists(tmplDir): return
  let htmlPath = rootDir / TemplateHtml
  var localeFiles: seq[string] = @[]
  for kind, path in walkDir(tmplDir):
    if kind != pcFile: continue
    let fname = extractFilename(path)
    if fname.startsWith("locales_") and fname.endsWith(".json"):
      localeFiles.add(relativePath(path, rootDir).replace("\\", "/"))
  if localeFiles.len == 0 and not fileExists(htmlPath): return
  for expected in TemplateExpectedLocales:
    if not fileExists(rootDir / expected) and expected notin localeFiles:
      errors.add(expected & ": missing template locale file")
  var sortedLocales = localeFiles
  sortedLocales.sort()
  var keySet = initHashSet[string]()
  var haveKeys = false
  for rel in sortedLocales:
    let keys = validateTemplateLocale(rootDir, rel, errors)
    if not haveKeys:
      keySet = keys
      haveKeys = true
    elif keys != keySet:
      errors.add(rel & ": template locale message keys differ from other template locales")
  if not fileExists(htmlPath):
    errors.add(TemplateHtml & ": missing template HTML")
    return
  let html = readFile(htmlPath)
  let lowHtml = html.toLowerAscii()
  if not lowHtml.strip().startsWith("<!doctype html>"):
    errors.add(TemplateHtml & ": must start with <!DOCTYPE html>")
  if "charset" notin lowHtml:
    errors.add(TemplateHtml & ": missing charset meta declaration")
  let htmlKeys = collectHtmlI18nKeys(html)
  if htmlKeys.len == 0:
    errors.add(TemplateHtml & ": no data-i18n keys found")
  for key in htmlKeys:
    if haveKeys and key notin keySet:
      errors.add(TemplateHtml & ": i18n key `" & key &
        "` missing from template locale message catalogs")
  let mainHtml = rootDir / "ui" / "main.html"
  if fileExists(mainHtml) and readFile(mainHtml) != html:
    errors.add(TemplateHtml & ": stale vs ui/main.html (refresh the starter template)")
