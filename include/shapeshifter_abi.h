/*
 * shapeshifter_abi.h - portable C11 declaration of the shapeshifter flat
 * C ABI v2 (single source of truth for host/interop bindings).
 *
 * Matches every {.exportc.} proc and wire constant in
 * tools/wasm/shapeshifter_wasm.nim and tools/wasm/wasm_serialize.nim, and
 * is compiled both to WASM32/WASI for tools/wasm/host/host.js and as a
 * native shared library for bindings (e.g. ctypes). No dependencies beyond
 * C11 <stdint.h>/<stddef.h>; no Python or browser dependency.
 *
 * Companion prose: tools/wasm/ABI_V2.md and docs/15_C_ABI_REFERENCE.md.
 *
 * Conventions:
 *  - All functions use int32_t / float (IEEE-754 binary32) parameters and
 *    returns. No pointers are retained past the call; callers own every
 *    buffer. Single global engine instance; state is not thread-safe and
 *    calls from multiple threads must be externally serialized.
 *  - Input buffers (const uint8_t *) are borrowed for the duration of the
 *    call and copied by the engine. Where a function rejects NULL it does so
 *    even when len == 0 (the only exception is ss_clipboard_set(NULL, 0),
 *    which clears the clipboard).
 *  - Float output buffers: when buf != NULL and cap > 0 the engine writes
 *    min(cap, needed) floats; otherwise it writes nothing. Except
 *    ss_clipboard_get (cap < 0 returns SS_ERR_BAD_ARG), negative cap is
 *    treated as cap 0 (no write) and the needed count is still returned.
 *  - String output buffers (ss_clipboard_get, ss_drawcmd_text, ss_asset_*,
 *    ss_event_target, ss_event_payload, ss_a11y_id/parent/name/value/hint)
 *    return total UTF-8 byte length, write min(cap, len) bytes when
 *    buf != NULL and cap > 0, and never append a NUL terminator. Call with
 *    (NULL, 0) or (buf, 0) to size, allocate need bytes, then call again;
 *    the return value is the full byte length regardless of cap. Empty
 *    string returns 0.
 *  - Negative returns are error codes: SS_ERR_NO_SCREEN (-1),
 *    SS_ERR_ENGINE (-2, parse/engine error), SS_ERR_BAD_ARG (-3, invalid
 *    index / wrong command kind / bad argument) unless a negative count is
 *    documented for that function.
 *  - No engine-owned buffers or pointers are returned. On WASI runtimes
 *    malloc/free are runtime exports used by the host to allocate buffers
 *    for these calls; they are not ABI v2 prototypes and are not declared
 *    here. Native callers may use any allocator for their own buffers.
 *
 * Engine subset (v2, by design): no src/widgets reconciler/flex/hydrator/
 * catalog imports, no host callbacks (deterministic built-in text measurer
 * runeLen * fontSize * 0.5, in-engine clipboard only), and no renderer ABI.
 * See tools/wasm/ABI_V2.md for the full list of approximated/dropped fields.
 */
#ifndef SHAPESHIFTER_ABI_H
#define SHAPESHIFTER_ABI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ---------------------------------------------------------------------- */
/* Version, status codes, and numeric wire strides                        */
/* ---------------------------------------------------------------------- */

#define SS_ABI_VERSION 2

#define SS_OK 0
#define SS_ERR_NO_SCREEN (-1) /* no screen loaded (ss_frame, ss_set_rows) */
#define SS_ERR_ENGINE (-2)    /* parse/engine error (also unknown locale) */
#define SS_ERR_BAD_ARG (-3)   /* bad argument, invalid index, wrong kind */

#define SS_CMD_FLOATS 36   /* DrawCmd stride: float[36] */
#define SS_EVENT_FLOATS 9  /* UiEvent stride: float[9] */
#define SS_A11Y_FLOATS 10  /* A11yNode stride: float[10] */

/* ---------------------------------------------------------------------- */
/* Enumerated wire ordinals (stored as integer-valued floats in buffers)  */
/* ---------------------------------------------------------------------- */

/* DrawCmdKind: float slot 0 of ss_drawcmd_at. */
typedef enum ss_drawcmd_kind {
  SS_DRAWCMD_RECT = 0,
  SS_DRAWCMD_TEXT = 1,
  SS_DRAWCMD_CLIP_PUSH = 2,
  SS_DRAWCMD_CLIP_POP = 3,
  SS_DRAWCMD_SHADOW = 4,
  SS_DRAWCMD_GRADIENT = 5,
  SS_DRAWCMD_IMAGE = 6,
  SS_DRAWCMD_PATH = 7,
  SS_DRAWCMD_LAYER_PUSH = 8,
  SS_DRAWCMD_LAYER_POP = 9
} ss_drawcmd_kind;

/* DrawCmd blend mode: float slot 10 (meaningful for rect/image/path). */
typedef enum ss_blend_mode {
  SS_BLEND_NORMAL = 0,   /* source-over alpha blend */
  SS_BLEND_ADDITIVE = 1, /* additive / lighter */
  SS_BLEND_MULTIPLY = 2  /* multiply */
} ss_blend_mode;

/* KeyAction ordinals accepted by ss_key(action, ...). */
typedef enum ss_key_action {
  SS_KEY_NONE = 0,
  SS_KEY_BACKSPACE = 1,
  SS_KEY_DELETE = 2,
  SS_KEY_LEFT = 3,
  SS_KEY_RIGHT = 4,
  SS_KEY_UP = 5,
  SS_KEY_DOWN = 6,
  SS_KEY_HOME = 7,
  SS_KEY_END = 8,
  SS_KEY_ENTER = 9,
  SS_KEY_TAB = 10,
  SS_KEY_ESCAPE = 11,
  SS_KEY_COPY = 12,
  SS_KEY_CUT = 13,
  SS_KEY_PASTE = 14,
  SS_KEY_SELECT_ALL = 15,
  SS_KEY_UNDO = 16,
  SS_KEY_REDO = 17,
  SS_KEY_INSERT = 18,
  SS_KEY_PAGE_UP = 19,
  SS_KEY_PAGE_DOWN = 20
} ss_key_action;

/* GradientKind: float slot 0 of ss_drawcmd_grad. */
typedef enum ss_gradient_kind {
  SS_GRADIENT_NONE = 0,
  SS_GRADIENT_LINEAR = 1,
  SS_GRADIENT_RADIAL = 2
} ss_gradient_kind;

/* UiEventKind: float slot 0 of ss_event_at. */
typedef enum ss_event_kind {
  SS_EVENT_CLICK = 0,
  SS_EVENT_MOUSE_ENTER = 1,
  SS_EVENT_MOUSE_LEAVE = 2,
  SS_EVENT_FOCUS = 3,
  SS_EVENT_BLUR = 4,
  SS_EVENT_CHANGE = 5,
  SS_EVENT_SUBMIT = 6,
  SS_EVENT_LIST_SELECT = 7,
  SS_EVENT_OVERLAY_OPEN = 8,
  SS_EVENT_OVERLAY_CLOSE = 9,
  SS_EVENT_LINK_CLICK = 10,
  SS_EVENT_TAP = 11,
  SS_EVENT_DOUBLE_TAP = 12,
  SS_EVENT_LONG_PRESS = 13,
  SS_EVENT_PAN_START = 14,
  SS_EVENT_PAN_UPDATE = 15,
  SS_EVENT_PAN_END = 16,
  SS_EVENT_SCALE_UPDATE = 17,
  SS_EVENT_POINTER_MOVE = 18,
  SS_EVENT_POINTER_CANCEL = 19
} ss_event_kind;

/* Pointer kind: float slot 8 of ss_event_at. */
typedef enum ss_pointer_kind {
  SS_POINTER_KIND_MOUSE = 0,
  SS_POINTER_KIND_TOUCH = 1,
  SS_POINTER_KIND_PEN = 2
} ss_pointer_kind;

/* A11yRole: float slot 0 of ss_a11y_at. */
typedef enum ss_a11y_role {
  SS_A11Y_ROLE_WINDOW = 0,
  SS_A11Y_ROLE_GROUP = 1,
  SS_A11Y_ROLE_BUTTON = 2,
  SS_A11Y_ROLE_TEXT_BOX = 3,
  SS_A11Y_ROLE_LIST = 4,
  SS_A11Y_ROLE_LIST_ITEM = 5,
  SS_A11Y_ROLE_DIALOG = 6,
  SS_A11Y_ROLE_LINK = 7,
  SS_A11Y_ROLE_HEADING = 8,
  SS_A11Y_ROLE_SLIDER = 9,
  SS_A11Y_ROLE_SWITCH = 10,
  SS_A11Y_ROLE_PROGRESS = 11,
  SS_A11Y_ROLE_TAB = 12,
  SS_A11Y_ROLE_IMAGE = 13
} ss_a11y_role;

/* ---------------------------------------------------------------------- */
/* Wire layouts                                                           */
/* ---------------------------------------------------------------------- */

/*
 * DrawCmd layout: float[SS_CMD_FLOATS] (36 slots, unused slots are 0.0).
 * ss_drawcmd_at always returns 36; fields not listed for a kind are 0.0.
 *
 *   0      kind (ss_drawcmd_kind ordinal)
 *   1..4   x, y, w, h of rect / clipRect / shadowRect / gradRect /
 *          imageRect / layerRect; for SS_DRAWCMD_PATH the points bounding
 *          box (all 0 if empty); for SS_DRAWCMD_TEXT x, y, w=0,
 *          h=lineHeight
 *   5..8   primary RGBA, normalized 0..1: rect fill / text color /
 *          shadow color / path fill / image tint (alpha is meaningful;
 *          RGB tint is host-approximated); unused for gradient
 *   9      radius (rect/shadow) or layerOpacity (layerPush)
 *   10     blend (ss_blend_mode; meaningful for rect/image/path)
 *   11     fontSize (text)
 *   12     borderWidth (rect)
 *   13     lineHeight (text)
 *   14     fontWeight (text, integer-valued float)
 *   15     strokeWidth (path)
 *   16     offsetX (shadow)
 *   17     offsetY (shadow)
 *   18     blurRadius (shadow) or backdropBlurRadius (layerPush)
 *   19     spreadRadius (shadow)
 *   20     closed01 (path; 0.0 or 1.0)
 *   21     inset01 (shadow) or hasLayerRadii01 (layerPush; 0.0 or 1.0)
 *   22..25 stroke RGBA, normalized 0..1 (path)
 *   26     italic01 (text; 0.0 or 1.0)
 *   27     monospace01 (text; 0.0 or 1.0)
 *   28..31 border RGBA, normalized 0..1 (rect) [ABI v2]
 *   32     uniform corner radius, topLeft (gradient/image) [ABI v2]
 *   33     spare (0.0)
 *   34     clip radius, topLeft, 0 if no rounded clip (clipPush) [ABI v2]
 *   35     spare (0.0)
 *
 * Per-kind populated slots:
 *   RECT      1..4 rect, 5..8 fill, 9 radius, 10 blend, 12 borderWidth,
 *             28..31 border color
 *   TEXT      1..2 x/y, 4 + 13 lineHeight, 5..8 color, 11 fontSize,
 *             14 fontWeight, 26 italic01, 27 monospace01;
 *             text bytes via ss_drawcmd_text
 *   CLIP_PUSH 1..4 clipRect, 34 clip radius
 *   CLIP_POP  none besides 0/10 defaults
 *   SHADOW    1..4 shadowRect, 5..8 shadowColor, 9 radius (topLeft),
 *             16 offsetX, 17 offsetY, 18 blurRadius, 19 spreadRadius,
 *             21 inset01
 *   GRADIENT  1..4 gradRect, 32 radius (topLeft); gradient payload via
 *             ss_drawcmd_grad
 *   IMAGE     1..4 imageRect, 5..8 tint, 10 blend, 32 radius (topLeft);
 *             image id bytes via ss_drawcmd_text
 *   PATH      1..4 points bounding box, 5..8 fill, 22..25 stroke,
 *             15 strokeWidth, 20 closed01; points via ss_drawcmd_path
 *   LAYER_PUSH 1..4 layerRect, 9 layerOpacity, 18 backdropBlurRadius,
 *             21 hasLayerRadii01
 *   LAYER_POP none besides 0/10 defaults
 */

/*
 * Gradient payload layout (ss_drawcmd_grad, SS_DRAWCMD_GRADIENT only):
 * total float count = 5 + 5 * stopCount, returned by ss_drawcmd_grad.
 *   [0] kind (ss_gradient_kind ordinal)
 *   [1] angleDeg
 *   [2] cx
 *   [3] cy
 *   [4] stopCount (integer-valued float, >= 0)
 *   [5 + 5*k + 0] stop[k].offset
 *   [5 + 5*k + 1] stop[k].color.r (0..1)
 *   [5 + 5*k + 2] stop[k].color.g (0..1)
 *   [5 + 5*k + 3] stop[k].color.b (0..1)
 *   [5 + 5*k + 4] stop[k].color.a (0..1)
 */

/*
 * Event payload layout (ss_event_at): float[SS_EVENT_FLOATS] (9 slots):
 *   [0] kind (ss_event_kind ordinal)
 *   [1] rowIndex (integer-valued float; -1 / NoRow when not applicable)
 *   [2] px, [3] py (logical px)
 *   [4] deltaX, [5] deltaY
 *   [6] scaleFactor
 *   [7] pointerId (integer-valued float)
 *   [8] pointerKind (ss_pointer_kind ordinal as integer-valued float)
 * Target id and payload strings via ss_event_target / ss_event_payload.
 * Events are cleared at the start of each ss_frame and belong to the most
 * recent ss_frame until the next one.
 */

/*
 * A11y node layout (ss_a11y_at): float[SS_A11Y_FLOATS] (10 slots):
 *   [0] role (ss_a11y_role ordinal)
 *   [1] focusable01, [2] focused01, [3] disabled01, [4] expanded01,
 *   [5] hidden01 (0.0 or 1.0)
 *   [6] x, [7] y, [8] w, [9] h (logical px)
 * Strings via ss_a11y_id / _parent / _name / _value / _hint.
 */

/* ---------------------------------------------------------------------- */
/* Lifecycle, input, and frame stepping                                   */
/* ---------------------------------------------------------------------- */

/* Returns SS_ABI_VERSION (2). */
int32_t ss_abi_version(void);

/*
 * Parse IR bytes (JSON .ssir) and replace the current screen.
 * Returns SS_OK (0), SS_ERR_BAD_ARG (data == NULL or len <= 0), or
 * SS_ERR_ENGINE (parse error; previous screen/state is kept).
 * On success resets input/animator/overlay/frame state, preserves registered
 * locale catalogs and clipboard, applies the active locale, sets logical size
 * to the screen's refW1/refH1, and rebuilds the a11y tree.
 */
int32_t ss_load_ir(const uint8_t *data, int32_t len);

/*
 * Clear screen, locale catalogs/active locale, clipboard, input/rows,
 * animator/overlays, queued keys/events/cmds, and a11y tree; returns SS_OK.
 */
int32_t ss_reset(void);

/*
 * Set logical viewport size in px. Returns SS_OK or SS_ERR_BAD_ARG if w or h
 * is non-finite (NaN/Inf). No screen is required.
 */
int32_t ss_resize(float w, float h);

/*
 * Set pointer position (logical px) and button state (down != 0 means down).
 * Press/release edges are derived from transitions. Returns SS_OK or
 * SS_ERR_BAD_ARG if x or y is non-finite.
 */
int32_t ss_pointer(float x, float y, int32_t down);

/*
 * Accumulate vertical wheel delta until the next ss_frame. Returns SS_OK or
 * SS_ERR_BAD_ARG if dy is non-finite.
 */
int32_t ss_wheel(float dy);

/*
 * Queue UTF-8 text input (keyAction = none, no modifiers) for the next
 * ss_frame. Returns SS_OK, or SS_ERR_BAD_ARG if data == NULL or len < 0
 * (len == 0 with non-NULL data is accepted).
 */
int32_t ss_text(const uint8_t *data, int32_t len);

/*
 * Replace the in-engine UTF-8 clipboard. len == 0 clears the clipboard
 * (data may be NULL). Returns SS_OK, or SS_ERR_BAD_ARG if len < 0 or
 * (len > 0 and data == NULL).
 */
int32_t ss_clipboard_set(const uint8_t *data, int32_t len);

/*
 * Copy clipboard bytes into buf (no NUL terminator). Returns total byte
 * length needed, writing min(cap, len) bytes when buf != NULL and cap > 0.
 * Returns SS_ERR_BAD_ARG if cap < 0.
 */
int32_t ss_clipboard_get(uint8_t *buf, int32_t cap);

/*
 * Parse locale catalog JSON, register it, make it active, and apply it to
 * the current screen/a11y if loaded. Returns SS_OK, SS_ERR_BAD_ARG if
 * data == NULL or len <= 0, or SS_ERR_ENGINE on parse error.
 */
int32_t ss_load_locale(const uint8_t *data, int32_t len);

/*
 * Make a previously registered locale active by its locale name bytes and
 * apply it to the current screen/a11y if loaded. Returns SS_OK,
 * SS_ERR_BAD_ARG if data == NULL or len <= 0, or SS_ERR_ENGINE if the name
 * is not registered.
 */
int32_t ss_set_locale(const uint8_t *data, int32_t len);

/*
 * Queue a key action for the next ss_frame. action is an ss_key_action
 * ordinal (0..17 inclusive); shift01 and ctrl01 are nonzero for held
 * modifiers. Returns SS_OK or SS_ERR_BAD_ARG if action is out of range.
 */
int32_t ss_key(int32_t action, int32_t shift01, int32_t ctrl01);

/*
 * Set newline-separated UTF-8 rows for the list node whose id is
 * id_data/id_len, and update that node's itemCount if present.
 * Returns the row count, SS_ERR_NO_SCREEN if no screen is loaded, or
 * SS_ERR_BAD_ARG if id_data == NULL, data == NULL, id_len <= 0, or len < 0.
 * Row splitting follows Nim splitLines on non-empty payloads: len == 0
 * yields 0 rows and a trailing newline yields a trailing empty row. Stored
 * rows persist across frames until replaced, ss_load_ir, or ss_reset.
 */
int32_t ss_set_rows(const uint8_t *id_data, int32_t id_len,
                    const uint8_t *data, int32_t len);

/*
 * Selects the live widget reconciler (on != 0) over baked-IR drawing (0).
 * In widget mode the loaded IR is hydrated into a Widget tree and reconciled
 * into the same node/DrawCmd stream on every ss_frame. Always returns 0.
 */
int32_t ss_set_widget_mode(int32_t on);

/*
 * Advance one deterministic frame by dt_ms milliseconds (non-finite values
 * are treated as 0; finite values are clamped to [0, 1000]).
 * Returns the emitted DrawCmd count, SS_ERR_NO_SCREEN if no screen is
 * loaded, or SS_ERR_ENGINE on engine error. On success clears queued keys,
 * press/release edges, wheel accumulator, and rebuilds DrawCmds, events,
 * and the a11y tree. On engine error queued keys/events, press/release
 * edges, and the wheel accumulator are also cleared so a failed frame cannot
 * replay them.
 */
int32_t ss_frame(float dt_ms);

/* ---------------------------------------------------------------------- */
/* DrawCmd accessors                                                      */
/* ---------------------------------------------------------------------- */

/* Number of DrawCmds emitted by the most recent ss_frame (0 initially). */
int32_t ss_drawcmd_count(void);

/*
 * Serialize DrawCmd idx into buf as float[SS_CMD_FLOATS] (36 floats; layout
 * above). Writes min(cap, 36) floats when buf != NULL and cap > 0, and
 * always returns SS_CMD_FLOATS. Returns SS_ERR_BAD_ARG for invalid idx.
 */
int32_t ss_drawcmd_at(int32_t idx, float *buf, int32_t cap);

/*
 * Bytes of the payload string for DrawCmd idx: text bytes for
 * SS_DRAWCMD_TEXT, image id bytes for SS_DRAWCMD_IMAGE, empty (0) for other
 * kinds. String length/return semantics above (no NUL). Returns
 * SS_ERR_BAD_ARG for invalid idx.
 */
int32_t ss_drawcmd_text(int32_t idx, uint8_t *buf, int32_t cap);

/*
 * SS_DRAWCMD_PATH only: copy alternating x,y point floats into buf.
 * Returns total float count (even; 0 if the path has no points), writing
 * min(cap, count) floats when buf != NULL and cap > 0. Returns
 * SS_ERR_BAD_ARG for invalid idx or a non-path DrawCmd.
 */
int32_t ss_drawcmd_path(int32_t idx, float *buf, int32_t cap);

/*
 * SS_DRAWCMD_GRADIENT only: copy gradient payload floats into buf (layout
 * above; total 5 + 5 * stopCount). Returns total float count, writing
 * min(cap, count) floats when buf != NULL and cap > 0. Returns
 * SS_ERR_BAD_ARG for invalid idx or a non-gradient DrawCmd.
 */
int32_t ss_drawcmd_grad(int32_t idx, float *buf, int32_t cap);

/* ---------------------------------------------------------------------- */
/* Asset accessors (ScreenIR.images)                                      */
/* ---------------------------------------------------------------------- */

/* Number of image assets on the loaded screen (0 when no screen). */
int32_t ss_asset_count(void);

/* Asset string accessors: string length/return semantics above (no NUL);
 * SS_ERR_BAD_ARG for invalid idx. */
int32_t ss_asset_id(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_asset_mime(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_asset_b64(int32_t idx, uint8_t *buf, int32_t cap);

/* ---------------------------------------------------------------------- */
/* Event accessors                                                        */
/* ---------------------------------------------------------------------- */

/* Number of events emitted by the most recent ss_frame (0 initially). */
int32_t ss_event_count(void);

/* Event float stride SS_EVENT_FLOATS (9); layout above. Always returns 9,
 * writes min(cap, 9) floats when buf != NULL and cap > 0. Returns
 * SS_ERR_BAD_ARG for invalid idx. */
int32_t ss_event_at(int32_t idx, float *buf, int32_t cap);

/* Event target id / payload strings: string semantics above; return
 * SS_ERR_BAD_ARG for invalid idx. Payload is e.g. href for link clicks,
 * empty otherwise. */
int32_t ss_event_target(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_event_payload(int32_t idx, uint8_t *buf, int32_t cap);

/* ---------------------------------------------------------------------- */
/* Accessibility tree accessors                                           */
/* ---------------------------------------------------------------------- */

/* Number of a11y nodes (updated after load_ir, locale changes, ss_frame;
 * 0 without a screen). */
int32_t ss_a11y_count(void);

/* A11y node float stride SS_A11Y_FLOATS (10); layout above. Always returns
 * 10, writes min(cap, 10) floats when buf != NULL and cap > 0. Returns
 * SS_ERR_BAD_ARG for invalid idx. */
int32_t ss_a11y_at(int32_t idx, float *buf, int32_t cap);

/* A11y string accessors: string semantics above (no NUL); return
 * SS_ERR_BAD_ARG for invalid idx. */
int32_t ss_a11y_id(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_a11y_parent(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_a11y_name(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_a11y_value(int32_t idx, uint8_t *buf, int32_t cap);
int32_t ss_a11y_hint(int32_t idx, uint8_t *buf, int32_t cap);

/* ---------------------------------------------------------------------- */
/* Nim runtime helpers (not part of stable ss_* ABI)                      */
/* ---------------------------------------------------------------------- */

/*
 * Native shared-library runtime initialization exported by Nim in the
 * .so/.dylib/.dll. Call exactly once after loading the library and before
 * any stateful ss_* call; stateful calls can crash without it. Not part of
 * the stable ss_* ABI and not exported by the WASM build.
 */
void NimMain(void);

/*
 * Optional Nim runtime teardown exported by the native shared library. Call
 * before unloading the library; no further ss_* calls are valid after it.
 * Not part of the stable ss_* ABI.
 */
void NimDestroyGlobals(void);

#ifdef __cplusplus
} /* extern "C" */
#endif

#endif /* SHAPESHIFTER_ABI_H */
