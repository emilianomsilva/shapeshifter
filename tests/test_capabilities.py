"""Tests for LVGL emitter capability checking."""

from __future__ import annotations

from shapeshifter_py.emitters.lvgl.capabilities import check_lvgl_capabilities
from shapeshifter_py.ir.models import UiDocument, UiNode, UiScreen
from shapeshifter_py.parser import SUPPORTED_VERSION, parse_data


def _doc(root: dict[str, object], screen_id: str = "main") -> UiDocument:
    parsed = parse_data({"version": SUPPORTED_VERSION, "screen": {"id": screen_id, "root": root}})
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    return parsed.document


def test_valid_document_has_no_capability_errors() -> None:
    doc = _doc(
        {
            "id": "root",
            "kind": "obj",
            "styles": {
                "main": {
                    "default": {"bg_color": "#112233", "radius": 4},
                    "pressed|checked": {"bg_color": "#223344"},
                }
            },
            "flags": ["clickable"],
            "states": ["focused"],
            "events": {"clicked": "on_click"},
            "children": [
                {"id": "ta", "kind": "textarea"},
                {"id": "kb", "kind": "keyboard", "properties": {"textarea": "@ta"}},
            ],
        }
    )
    assert check_lvgl_capabilities(doc) == ()


def test_reports_invalid_ids_unknown_kind_and_missing_creation_params() -> None:
    doc = UiDocument(
        version=SUPPORTED_VERSION,
        screen=UiScreen(
            id="bad-screen",
            root=UiNode(
                id="bad-root",
                kind="imaginary_widget",
                children=(UiNode(id="rl", kind="rlottie"),),
            ),
        ),
    )
    diags = {(d.code, d.path) for d in check_lvgl_capabilities(doc)}
    assert ("invalid-id", "$.screen.id") in diags
    assert ("invalid-id", "$.screen.root.id") in diags
    assert ("unknown-kind", "$.screen.root.kind") in diags
    assert ("missing-property", "$.screen.root.children[0].properties.width") in diags
    assert ("missing-property", "$.screen.root.children[0].properties.height") in diags
    assert ("missing-property", "$.screen.root.children[0].properties.path") in diags


def test_reports_unknown_and_unsupported_styles_flags_states_events() -> None:
    doc = _doc(
        {
            "id": "root",
            "kind": "obj",
            "styles": {
                "unknown_part": {"default": {"bg_color": "#000000"}},
                "main": {
                    "any": {"bg_color": "#000000"},
                    "pressed|": {"bg_color": "#000000"},
                    "default": {"text_font": "f", "nope": 1},
                },
            },
            "flags": ["no_flag"],
            "states": ["no_state"],
            "events": {"no_event": "ok", "clicked": "1bad"},
        }
    )
    diags = {(d.code, d.path) for d in check_lvgl_capabilities(doc)}
    assert ("unknown-style-part", "$.screen.root.styles.unknown_part") in diags
    assert ("invalid-style-state", "$.screen.root.styles.main.any") in diags
    assert ("invalid-style-state", "$.screen.root.styles.main.pressed|") in diags
    assert ("invalid-font", "$.screen.root.styles.main.default.text_font") in diags
    assert ("unknown-style-property", "$.screen.root.styles.main.default.nope") in diags
    assert ("unknown-flag", "$.screen.root.flags[0]") in diags
    assert ("unknown-state", "$.screen.root.states[0]") in diags
    assert ("unknown-event", "$.screen.root.events.no_event") in diags
    assert ("invalid-handler", "$.screen.root.events.clicked") in diags


def test_reports_handler_collisions_with_locals_wrapper_and_screen_fn() -> None:
    doc = _doc(
        {
            "id": "screen",
            "kind": "obj",
            "events": {
                "clicked": "ui_screen",
                "pressed": "ui_screen_1",
                "released": "ui_create_screen_main",
            },
        }
    )
    diags = {(d.code, d.path) for d in check_lvgl_capabilities(doc)}
    assert ("emitter-symbol-collision", "$.screen.root.events.clicked") in diags
    assert ("emitter-symbol-collision", "$.screen.root.events.pressed") in diags
    assert ("emitter-symbol-collision", "$.screen.root.events.released") in diags


def test_reports_node_ref_and_asset_symbol_and_alias_issues() -> None:
    doc = _doc(
        {
            "id": "root",
            "kind": "obj",
            "styles": {
                "main": {
                    "default": {"bg_image_src": "&bad-img"},
                }
            },
            "children": [
                {"id": "kb", "kind": "keyboard", "properties": {"textarea": "@missing"}},
                {
                    "id": "sc",
                    "kind": "scale",
                    "properties": {
                        "line_needle_value": {
                            "needle_line": "no_line",
                            "needle_length": 20,
                            "value": 5,
                        }
                    },
                },
                {"id": "img", "kind": "image", "properties": {"src": "&ui_root"}},
                {
                    "id": "sl",
                    "kind": "slider",
                    "properties": {"min": 0, "min_value": 1},
                },
            ],
        }
    )
    diags = {(d.code, d.path) for d in check_lvgl_capabilities(doc)}
    assert ("invalid-asset-symbol", "$.screen.root.styles.main.default.bg_image_src") in diags
    assert ("undefined-node-reference", "$.screen.root.children[0].properties.textarea") in diags
    assert (
        "undefined-node-reference",
        "$.screen.root.children[1].properties.line_needle_value.needle_line",
    ) in diags
    assert ("emitter-symbol-collision", "$.screen.root.children[2].properties.src") in diags
    assert ("duplicate-property", "$.screen.root.children[3].properties.min_value") in diags
