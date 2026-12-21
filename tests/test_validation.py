"""Tests for catalog-driven semantic validation."""

from __future__ import annotations

from shapeshifter_py.ir.models import UiDocument, UiNode, UiScreen
from shapeshifter_py.parser import MAX_TREE_DEPTH, SUPPORTED_VERSION, parse_data
from shapeshifter_py.validation import validate_document


def _parse_and_validate(
    root: dict[str, object], **screen_overrides: object
) -> list[tuple[str, str]]:
    screen: dict[str, object] = {"id": "main", "root": root}
    screen.update(screen_overrides)
    parsed = parse_data({"version": SUPPORTED_VERSION, "screen": screen})
    assert parsed.ok, parsed.diagnostics
    assert parsed.document is not None
    return [(d.code, d.path) for d in validate_document(parsed.document)]


def test_valid_rich_document_passes() -> None:
    diagnostics = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "position": {"x": 0, "y": 0, "z": 0},
            "size": {"width": "100%", "height": 480, "min_width": 100, "max_width": 800},
            "layout": {
                "type": "flex",
                "align": "center",
                "offset": {"x": 4, "y": -4},
                "flex": {
                    "flow": "column",
                    "main_place": "center",
                    "cross_place": "start",
                    "track_cross_place": "center",
                },
                "scroll": {
                    "direction": "ver",
                    "scrollbar_mode": "auto",
                    "snap_x": "none",
                    "snap_y": "center",
                },
            },
            "styles": {
                "main": {
                    "default": {
                        "bg_color": "#112233",
                        "radius": 8,
                        "pad_all": 12,
                        "width": "content",
                    },
                    "pressed|checked": {"bg_color": "#223344"},
                }
            },
            "flags": ["scrollable"],
            "states": ["focused"],
            "events": {"clicked": "on_root_click"},
            "children": [
                {
                    "id": "vol",
                    "kind": "slider",
                    "position": {"x": 10, "y": 20, "z": 2},
                    "size": {"width": 200, "height": 16},
                    "layout": {"item": {"flex_grow": 1, "flex_in_new_track": True}},
                    "properties": {"min": 0, "max": 100, "value": 42},
                    "events": {"value_changed": "on_volume_changed"},
                },
                {
                    "id": "title",
                    "kind": "label",
                    "position": {"x": 0, "y": 0, "z": 1},
                    "properties": {"text": "Hello", "long_mode": "wrap"},
                },
            ],
        },
        title="Demo",
        width=800,
        height=480,
        direction="ltr",
        background_color="#ffffff",
    )
    assert diagnostics == []


def test_screen_validation_errors() -> None:
    doc = UiDocument(
        version="9.9.9",
        screen=UiScreen(
            id="1bad",
            width=0,
            height=-5,
            direction="sideways",
            background_color="blue",
            root=UiNode(id="root", kind="obj"),
        ),
    )
    codes = {(d.code, d.path) for d in validate_document(doc)}
    assert ("unsupported-version", "$.version") in codes
    assert ("invalid-id", "$.screen.id") in codes
    assert ("invalid-value", "$.screen.width") in codes
    assert ("invalid-value", "$.screen.height") in codes
    assert ("invalid-enum-value", "$.screen.direction") in codes
    assert ("invalid-value", "$.screen.background_color") in codes


def test_size_and_position_validation() -> None:
    diags = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "position": {"x": 2**32, "y": 0, "z": 0},
            "size": {
                "width": 0,
                "height": "150%",
                "min_width": 200,
                "max_width": 100,
                "min_height": -1,
            },
        }
    )
    paths = dict((p, c) for c, p in diags)
    assert paths["$.screen.root.position.x"] == "invalid-value"
    assert paths["$.screen.root.size.width"] == "invalid-value"
    assert paths["$.screen.root.size.height"] == "invalid-value"
    assert paths["$.screen.root.size.max_width"] == "invalid-value"
    assert paths["$.screen.root.size.min_height"] == "invalid-value"


def test_layout_validation_conflicts_and_grid_rules() -> None:
    conflict = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "layout": {
                "offset": {"x": 5, "y": 0},
                "flex": {"flow": "row"},
                "grid": {"columns": [100], "rows": ["content"]},
            },
        }
    )
    assert ("invalid-value", "$.screen.root.layout") in conflict
    assert ("invalid-value", "$.screen.root.layout.offset") in conflict

    bad_grid = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "layout": {
                "type": "grid",
                "grid": {
                    "columns": [0, "fr:0", "bad"],
                    "rows": ["1fr", "fr:2", "content", 40],
                    "column_align": "stretch",
                },
            },
        }
    )
    paths = {p for _, p in bad_grid}
    assert "$.screen.root.layout.grid.columns[0]" in paths
    assert "$.screen.root.layout.grid.columns[1]" in paths
    assert "$.screen.root.layout.grid.columns[2]" in paths
    assert "$.screen.root.layout.grid.column_align" in paths

    missing_grid = _parse_and_validate({"id": "root", "kind": "obj", "layout": {"type": "grid"}})
    assert ("invalid-value", "$.screen.root.layout.grid") in missing_grid

    valid_grid = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "layout": {
                "type": "grid",
                "grid": {
                    "columns": [100, "1fr", "content"],
                    "rows": ["fr:2", 50],
                    "column_align": "start",
                    "row_align": "center",
                },
            },
            "children": [
                {
                    "id": "cell",
                    "kind": "label",
                    "layout": {
                        "item": {
                            "grid_cell": {
                                "column_align": "stretch",
                                "column_pos": 0,
                                "column_span": 2,
                                "row_align": "stretch",
                                "row_pos": 1,
                                "row_span": 1,
                            }
                        }
                    },
                    "properties": {"text": "cell"},
                }
            ],
        }
    )
    assert valid_grid == []


def test_widget_properties_aliases_composites_and_creation_params() -> None:
    diags = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "children": [
                {
                    "id": "s",
                    "kind": "slider",
                    "properties": {
                        "min": 0,
                        "min_value": 0,
                        "nope": 1,
                        "range": {"min": 0},
                    },
                },
                {
                    "id": "rl",
                    "kind": "rlottie",
                    "properties": {"width": 64},
                },
                {
                    "id": "kb",
                    "kind": "keyboard",
                    "properties": {"textarea": "@missing_ta"},
                },
            ],
        }
    )
    by_code_path = set(diags)
    assert ("duplicate-property", "$.screen.root.children[0].properties.min_value") in by_code_path
    assert ("unknown-property", "$.screen.root.children[0].properties.nope") in by_code_path
    assert (
        "missing-property-field",
        "$.screen.root.children[0].properties.range.max",
    ) in by_code_path
    assert ("missing-property", "$.screen.root.children[1].properties.height") in by_code_path
    assert ("missing-property", "$.screen.root.children[1].properties.path") in by_code_path
    assert (
        "undefined-node-reference",
        "$.screen.root.children[2].properties.textarea",
    ) in by_code_path


def test_styles_flags_states_and_events_validation() -> None:
    diags = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "styles": {
                "bad_part": {"default": {"bg_color": "#000000"}},
                "main": {
                    "any": {"bg_color": "#000000"},
                    "default": {
                        "text_font": "montserrat_14",
                        "no_such_style": 1,
                        "bg_color": "red",
                        "size": {"width": 100, "height": "content"},
                    },
                },
            },
            "flags": ["clickable", "clickable", "bad_flag"],
            "states": ["focused", "focused", "bad_state"],
            "events": {"bad_event": "ok_handler", "clicked": "1bad"},
        }
    )
    code_paths = set(diags)
    assert ("unknown-style-part", "$.screen.root.styles.bad_part") in code_paths
    assert ("invalid-style-state", "$.screen.root.styles.main.any") in code_paths
    assert (
        "invalid-font",
        "$.screen.root.styles.main.default.text_font",
    ) in code_paths
    assert (
        "unknown-style-property",
        "$.screen.root.styles.main.default.no_such_style",
    ) in code_paths
    assert ("invalid-value", "$.screen.root.styles.main.default.bg_color") in code_paths
    assert ("duplicate-flag", "$.screen.root.flags[1]") in code_paths
    assert ("unknown-flag", "$.screen.root.flags[2]") in code_paths
    assert ("duplicate-state", "$.screen.root.states[1]") in code_paths
    assert ("unknown-state", "$.screen.root.states[2]") in code_paths
    assert ("unknown-event", "$.screen.root.events.bad_event") in code_paths
    assert ("invalid-handler", "$.screen.root.events.clicked") in code_paths


def test_bitmask_enum_list_and_node_ref_validation() -> None:
    diags = _parse_and_validate(
        {
            "id": "root",
            "kind": "obj",
            "children": [
                {"id": "ta", "kind": "textarea"},
                {"id": "kb", "kind": "keyboard", "properties": {"textarea": "@ta"}},
                {
                    "id": "bm",
                    "kind": "buttonmatrix",
                    "properties": {"button_ctrl": {"btn_id": 0, "ctrl": ["disabled", "checked"]}},
                },
                {
                    "id": "a",
                    "kind": "arc",
                    "properties": {"angles": {"start": 0, "end": 270.5}},
                },
            ],
        }
    )
    assert diags == []


def test_depth_limit_validation() -> None:
    node = UiNode(id="leaf", kind="obj")
    for idx in range(MAX_TREE_DEPTH):
        node = UiNode(id=f"n{idx}", kind="obj", children=(node,))
    doc = UiDocument(
        version=SUPPORTED_VERSION,
        screen=UiScreen(id="main", root=node),
    )
    diags = validate_document(doc)
    assert any(d.code == "max-depth-exceeded" for d in diags)
