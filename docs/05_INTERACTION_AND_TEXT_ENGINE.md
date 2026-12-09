# 05 - Interaction State Machine, UTF-8 Text Engine, VirtualList & DrawBuilder

All logic specified here lives in Layer 2 (`src/core/interaction.nim`, `src/core/text_utf8.nim`, `src/core/text_input.nim`, `src/core/virtual_list.nim`, `src/core/draw_builder.nim`) with **zero OS, GPU, or C FFI imports**. Every rule is verified headlessly by:
- [spec/conformance/test_interaction_v1.json](../spec/conformance/test_interaction_v1.json)
- [spec/conformance/test_utf8_text_editing_v1.json](../spec/conformance/test_utf8_text_editing_v1.json)
- [spec/conformance/test_virtual_list_and_draw_v1.json](../spec/conformance/test_virtual_list_and_draw_v1.json)

---

## 1. Reverse Z-Order Hit-Testing & Pointer State Machine (`src/core/interaction.nim`)

### 1.1 Hit-Testing Algorithm (`hitTest`)
Given logical pointer coordinates `(mouseX, mouseY)` and `nodes` sorted in non-decreasing `zOrder`:

1. Iterate backwards from `nodes.high` down to `0` (topmost painter's-order node first).
2. Skip any node where `node.kind == nkPanel` or `node.disabled` or `not node.visible`.
3. Check inclusive point-in-rect:
   ```nim
   px >= r.x and px <= (r.x + r.w) and py >= r.y and py <= (r.y + r.h)
   ```
4. If the node has a non-empty `parentClipId`, walk the ancestor chain (`cid = node.parentClipId`, then ancestor's `parentClipId`, etc.). If any ancestor is not `visible` or `(px, py)` falls outside the ancestor's resolved `rect`, reject this node and continue scanning.
5. First matching node wins (`hitId = node.id`). If none matches, `hitId = ""`.

### 1.2 Pointer State Transitions (`updateInteraction`)
Execute in this exact order on each frame:

1. **Hover Transition**:
   - If `hitId != state.hoveredId`:
     - If `state.hoveredId.len > 0`: emit `UiEvent(kind: evMouseLeave, targetId: state.hoveredId, rowIndex: NoRow)`.
     - If `hitId.len > 0`: emit `UiEvent(kind: evMouseEnter, targetId: hitId, rowIndex: NoRow)`.
     - Set `state.hoveredId = hitId`.
2. **Mouse Press (`state.mouseJustPressed`)**:
   - Set `state.activeId = hitId`.
   - If `hitId != state.focusedId`:
     - If `state.focusedId.len > 0`: emit `UiEvent(kind: evBlur, targetId: state.focusedId, rowIndex: NoRow)`.
     - Set `state.focusedId = hitId`.
     - If `hitId.len > 0`: emit `UiEvent(kind: evFocus, targetId: hitId, rowIndex: NoRow)`.
   - Reset `state.caretBlinkTimer = 0.0'f32` and `state.caretVisible = true`.
3. **Mouse Release (`state.mouseJustReleased`)**:
   - If `state.activeId.len > 0 and state.activeId == hitId`:
     - Emit `UiEvent(kind: evClick, targetId: state.activeId, rowIndex: NoRow)`.
   - Clear `state.activeId = ""`.
   *(Pressing inside a button, dragging outside, and releasing cancels the click cleanly.)*

### 1.3 Visual Style Resolution Priority (`resolveStyle`)
- `nkPanel`, `nkViewport`: always `styleNormal`.
- `nkButton`:
  - `node.disabled` -> `styleNormal` (rendered at `opacity * 0.5` by `draw_builder`).
  - `state.activeId == node.id and state.hoveredId == node.id` -> `styleActive`.
  - `state.hoveredId == node.id or state.activeId == node.id` -> `styleHover`.
  - Else -> `styleNormal`.
- `nkTextInput`:
  - `node.disabled` -> `styleNormal` (rendered at `opacity * 0.5`).
  - `state.focusedId == node.id` -> `styleFocus`.
  - `state.hoveredId == node.id` -> `styleHover`.
  - Else -> `styleNormal`.

---

## 2. UTF-8 Rune Text Engine (`src/core/text_utf8.nim` & `src/core/text_input.nim`)

### 2.1 State Representation
- `text: string` - Always valid UTF-8.
- `caretRuneIdx: int32` - Cursor position in Unicode code points (`0 .. int32(text.runeLen)`).
- `selectionAnchor: int32` - Selection anchor in Unicode code points. When `selectionAnchor == caretRuneIdx`, there is no selection. Otherwise the selected half-open rune interval is `[min(selectionAnchor, caretRuneIdx), max(selectionAnchor, caretRuneIdx))`.
- `scrollOffsetX: float32` - Non-negative horizontal pixel scroll (`>= 0.0'f32`).

### 2.2 Mandatory UTF-8 Helpers (`src/core/text_utf8.nim`)
```nim
func runeByteOffset*(s: string; targetRune: int32): int =
  var rIdx = 0'i32
  var bIdx = 0
  while bIdx < s.len and rIdx < targetRune:
    bIdx += runeLenAt(s, bIdx)
    inc rIdx
  result = bIdx
```
- **Deletion**: always use half-open byte slice `s.delete(startByte ..< endByte)`.
- **Word boundaries** (for `Ctrl+Left`, `Ctrl+Right`, `Ctrl+Backspace`, double-click): classify runes via `std/unicode` (`isAlpha`, ASCII digits `'0'..'9'`, `'_'`) vs. whitespace vs. punctuation.

### 2.3 Complete Keyboard & Clipboard Contract (`processTextInput`)
1. If `state.focusedId.len == 0`: set `state.caretVisible = false` and return immediately.
2. Advance blink timer: `state.caretBlinkTimer += dt`; when `state.caretBlinkTimer >= CaretBlinkPeriod` (`0.53'f32`), set `state.caretBlinkTimer = 0.0'f32` and toggle `state.caretVisible = not state.caretVisible`.
3. Find node `idx` matching `state.focusedId` with `kind == nkTextInput and not disabled and visible`. If none, return.
4. Clamp `caretRuneIdx` and `selectionAnchor` to `0 .. int32(field.text.runeLen)`.
5. Handle exhaustive `keyEv.keyAction`:

| `KeyAction` | No Active Selection | With Active Selection | Events Emitted |
|---|---|---|---|
| `kaLeft` (no Shift) | `caret = max(0, caret - 1)`, `anchor = caret` | Collapse to `min(anchor, caret)` | None |
| `kaRight` (no Shift) | `caret = min(len, caret + 1)`, `anchor = caret` | Collapse to `max(anchor, caret)` | None |
| `kaLeft` / `kaRight` (+ Shift) | Move `caret` by `-1`/`+1`; keep `anchor` fixed | Expand/shrink `caret`; keep `anchor` fixed | None |
| `kaHome` / `kaEnd` | Move `caret` to `0` / `len` (preserve `anchor` if Shift) | Same | None |
| `kaSelectAll` (`Ctrl+A`) | `anchor = 0`, `caret = len` | Same | None |
| `kaCopy` (`Ctrl+C`) | No-op | Write selected UTF-8 slice via `clipboard.setText` | None |
| `kaCut` (`Ctrl+X`) | No-op | Copy selected slice via `clipboard.setText`, delete selection | `evChange` |
| `kaPaste` (`Ctrl+V`) | Replace `"\r\n"`, `"\n"`, `"\r"` (in that order) with `" "`; if non-empty, insert at `caret`, advance `caret` | Delete selection first, then insert sanitized text | `evChange` (if non-empty) |
| `kaBackspace` | If `caret > 0`, delete 1 rune before `caret`, decrement `caret` | Delete entire selection, collapse to start | `evChange` (if changed) |
| `kaDelete` | If `caret < len`, delete 1 rune at `caret` | Delete entire selection, collapse to start | `evChange` (if changed) |
| `kaEnter` | No text mutation | No text mutation | `evSubmit` |
| `kaTab` | Focus next enabled & visible `nkTextInput` (wrapping modulo `nodes.len`), moving its caret & anchor to end | Same | `evBlur(old)` + `evFocus(new)` if focus moved |
| `kaNone` | No-op | No-op | None |

6. **Committed UTF-8 text (`keyEv.textInput.len > 0`)**: delete selection if active, insert `keyEv.textInput` at `runeByteOffset(field.text, caret)`, advance `caret` by `int32(keyEv.textInput.runeLen)`, set `anchor = caret`, mark `textChanged = true`.
7. If cursor moved or text changed: reset `state.caretBlinkTimer = 0.0'f32` and `state.caretVisible = true`.
8. If `textChanged`: emit `UiEvent(kind: evChange, targetId: field.id, rowIndex: NoRow)`.

### 2.4 Mouse Click-to-Caret & Drag Selection
- **`runeIndexAtX(field, mouseX, paddingLeft, measure)`**:
  - `localX = (mouseX - field.rect.x - paddingLeft) + field.scrollOffsetX`.
  - If `localX <= 0.0'f32`: return `0'i32`.
  - Loop `r` from `1` to `totalRunes`: compute `w = measure(prefix(r), fontSize, fontWeight)`. If `localX < (prevW + w) * 0.5'f32`, return `int32(r - 1)`. Update `prevW = w`.
  - Return `int32(totalRunes)`.
- **`updateTextMouseSelection`**:
  - On `state.mouseJustPressed and state.hoveredId == field.id`: `moveCaretTo(idx, keepSelection = false)`.
  - On `state.mouseDown and not state.mouseJustPressed and state.activeId == field.id`: `moveCaretTo(idx, keepSelection = true)`.

---

## 3. VirtualList Engine (`src/core/virtual_list.nim`)

For lists of `0` to `1,000,000+` rows inside any `nkViewport` node, all calculations are $O(1)$ and draw work is $O(\text{visible rows})$:

### 3.1 Normative Constants
- `WheelLinesPerNotch = 3.0'f32`
- `ScrollbarWidth = 6.0'f32`
- `ScrollbarMarginRight = 3.0'f32`
- `ScrollbarMarginY = 3.0'f32`
- `ScrollbarMinThumbH = 24.0'f32`

### 3.2 Scrolling & Visible Row Range
- `maxScroll = max(0.0'f32, float32(itemCount) * rowHeight - rect.h)`
- On wheel input while hovered (`state.hoveredId == node.id` and `state.wheelDeltaY != 0.0'f32`):
  ```nim
  list.scrollY = clamp(list.scrollY - state.wheelDeltaY * rowHeight * WheelLinesPerNotch,
                       0.0'f32, maxScroll)
  ```
- Visible index interval (empty when `itemCount <= 0` or `rect.h <= 0.0'f32`, represented by `firstIdx = 0, lastIdx = -1`):
  ```nim
  firstIdx = max(0'i32, int32(floor(list.scrollY / rowHeight)))
  lastIdx  = min(itemCount - 1'i32,
                 max(firstIdx - 1'i32,
                     int32(ceil((list.scrollY + rect.h) / rowHeight)) - 1'i32))
  ```

### 3.3 Scrollbar Thumb Geometry
Emitted ONLY when `maxScroll > 0.0'f32` and `rect.h > ScrollbarMarginY * 2.0'f32`:
- `trackH = rect.h - ScrollbarMarginY * 2.0'f32`
- `totalContentH = float32(itemCount) * rowHeight`
- `thumbH = clamp(trackH * (rect.h / totalContentH), min(ScrollbarMinThumbH, trackH), trackH)`
- `thumbTravel = trackH - thumbH`
- `scrollRatio = list.scrollY / maxScroll`
- `thumbRect = Rect(x: rect.x + rect.w - ScrollbarWidth - ScrollbarMarginRight, y: rect.y + ScrollbarMarginY + scrollRatio * thumbTravel, w: ScrollbarWidth, h: thumbH)`

### 3.4 Row Hover & Row Selection
- If `state.hoveredId == node.id` and `itemCount > 0`:
  - `rowIdx = int32(floor((state.mouseY - rect.y + list.scrollY) / rowHeight))`
  - `list.hoveredIndex = if rowIdx >= 0 and rowIdx < itemCount: rowIdx else: NoRow`
  - On `state.mouseJustPressed` with valid `rowIdx`: set `list.selectedIndex = rowIdx` and emit `UiEvent(kind: evListSelect, targetId: node.id, rowIndex: rowIdx)`.
- Otherwise set `list.hoveredIndex = NoRow`.

---

## 4. Exact `DrawCmd` Layering (`src/core/draw_builder.nim`)

Every node is processed in painter's order (`nodes[0 .. nodes.high]`). Invisible nodes (`not node.visible`) emit zero commands. If `node.parentClipId.len > 0`, wrap the node's commands in `cmdClipPush(ancestor.rect)` ... `cmdClipPop`.

Effective opacity is `effOpacity = if node.disabled: style.opacity * 0.5'f32 else: style.opacity`. Every color's alpha is scaled by `uint8(round(float32(c.a) * effOpacity))`.

### 4.1 `nkPanel` and `nkButton`
1. Emit `cmdRect` if `effBg.a > 0'u8` or `(style.borderWidth > 0.0'f32 and effBorder.a > 0'u8)`.
2. Let `label = if node.displayText.len > 0: node.displayText else: node.text`.
3. If `label.len > 0`:
   - `contentX = node.rect.x + style.padding.left`
   - `contentW = max(0.0'f32, node.rect.w - style.padding.left - style.padding.right)`
   - Run `fitTextToWidth(label, contentW, style.fontSize, style.fontWeight, node.overflowPolicy, node.minFontSize, measure)` -> `(fittedText, fittedSize, needsClip)`.
   - Compute `textX` from `style.textAlign`:
     - `taLeft`: `contentX`
     - `taCenter`: `contentX + max(0.0'f32, (contentW - measuredW) * 0.5'f32)`
     - `taRight`: `contentX + max(0.0'f32, contentW - measuredW)`
   - Compute `textY` from `node.textVAlign`:
     - `tvCenter`: `node.rect.y + (node.rect.h - style.lineHeight) * 0.5'f32`
     - `tvTop`: `node.rect.y + style.padding.top`
   - If `needsClip`: emit `cmdClipPush(Rect(x: contentX, y: node.rect.y, w: contentW, h: node.rect.h))`.
   - Emit `cmdText(x: textX, y: textY, lineHeight: style.lineHeight, text: fittedText, fontSize: fittedSize, fontWeight: style.fontWeight, color: effTextColor)`.
   - If `needsClip`: emit `cmdClipPop`.

### 4.2 `nkTextInput` (Exact 6-Layer Order)
1. `cmdRect`: Input box (`fillColor`, `borderColor`, `borderWidth`, `radius`).
2. Update `node.scrollOffsetX` using `caretPx = measure(prefix(caretRuneIdx), style.fontSize, style.fontWeight)`:
   - If `caretPx - scrollOffsetX > contentW`: `scrollOffsetX = caretPx - contentW`
   - Elif `caretPx - scrollOffsetX < 0.0'f32`: `scrollOffsetX = caretPx`
   - `scrollOffsetX = max(0.0'f32, scrollOffsetX)`
3. `cmdClipPush(Rect(x: contentX, y: node.rect.y, w: contentW, h: node.rect.h))`.
4. **Selection highlight (drawn BEHIND text)** if `isFocused and hasSelection`:
   - `cmdRect(rect: Rect(x: contentX + startPx - scrollOffsetX, y: node.rect.y + 5.0'f32, w: max(2.0'f32, endPx - startPx), h: max(2.0'f32, node.rect.h - 10.0'f32)), fillColor: effSelectionColor, borderColor: transparent, borderWidth: 0.0'f32, radius: 2.0'f32)`.
5. `cmdText`: If `node.text.len > 0`, draw `node.text` at `x: contentX - scrollOffsetX` in `effTextColor`; else if `placeholder.len > 0`, draw `placeholder` at `x: contentX` in `effPlaceholderColor`.
6. **Blinking caret (drawn IN FRONT of text)** if `isFocused and state.caretVisible`:
   - `cmdRect(rect: Rect(x: contentX + caretPx - scrollOffsetX, y: node.rect.y + 6.0'f32, w: 1.5'f32, h: max(2.0'f32, node.rect.h - 12.0'f32)), fillColor: effTextColor, borderColor: transparent, borderWidth: 0.0'f32, radius: 0.0'f32)`.
7. `cmdClipPop`.

### 4.3 `nkViewport` (`VirtualList`)
1. `cmdRect`: Viewport container background and border.
2. `cmdClipPush(node.rect)`.
3. For each visible row `idx` in `firstIdx .. lastIdx`:
   - `rowY = node.rect.y + float32(idx) * vp.rowHeight - list.scrollY`
   - If `idx == list.selectedIndex`: emit full-width `cmdRect` with `vp.rowSelectedColor`.
   - Elif `idx == list.hoveredIndex`: emit full-width `cmdRect` with `vp.rowHoverColor`.
   - Emit row `cmdText` (ellipsized if wider than `node.rect.w - vp.rowPaddingX * 2.0'f32 - (if maxScroll > 0: ScrollbarWidth + ScrollbarMarginRight else: 0.0'f32)`) at `x: node.rect.x + vp.rowPaddingX`, `y: rowY + (vp.rowHeight - style.lineHeight) * 0.5'f32`.
4. If `maxScroll > 0.0'f32`: emit scrollbar thumb `cmdRect` (`radius: 3.0'f32`, `fillColor: vp.scrollbarThumbColor`, `borderWidth: 0.0'f32`).
5. `cmdClipPop`.
