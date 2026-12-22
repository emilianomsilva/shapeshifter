"""Canonical, framework-neutral UI IR models.

All models are strict (no unknown fields, no coercion) and immutable. The
canonical tree stores validated JSON-like values for widget properties and
styles; catalog-specific semantic validation happens in
:mod:`shapeshifter_py.validation`, keeping this module free of LVGL knowledge.
"""

from __future__ import annotations

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, JsonValue, field_validator


class StrictModel(BaseModel):
    """Base model that rejects unknown fields, coercion, and mutation."""

    model_config = ConfigDict(extra="forbid", frozen=True, strict=True)


class UiPosition(StrictModel):
    """Widget coordinates.

    ``x`` and ``y`` are pixel offsets. ``z`` is the sibling stacking order:
    higher values draw later/on top of lower values.
    """

    x: int = Field(default=0, description="Horizontal offset in pixels.")
    y: int = Field(default=0, description="Vertical offset in pixels.")
    z: int = Field(
        default=0,
        description="Sibling stacking order; higher values draw later/on top.",
    )


class UiSize(StrictModel):
    """Size and min/max constraints.

    Width and height accept an integer pixel value, ``"content"``, or a
    percentage string such as ``"50%"``. Constraint fields accept integers or
    LVGL expressions where the catalog allows them.
    """

    width: int | str | None = None
    height: int | str | None = None
    min_width: int | str | None = None
    min_height: int | str | None = None
    max_width: int | str | None = None
    max_height: int | str | None = None


class UiOffset(StrictModel):
    """Pixel offset used with alignment."""

    x: int = 0
    y: int = 0


class UiFlexLayout(StrictModel):
    """Flex container and item configuration."""

    flow: str | None = None
    main_place: str | None = None
    cross_place: str | None = None
    track_cross_place: str | None = None


class UiGridLayout(StrictModel):
    """Grid container track configuration.

    Tracks are integer pixel sizes, ``"content"``, or fractional strings such
    as ``"fr:1"``/``"1fr"``.
    """

    columns: list[int | str] | None = None
    rows: list[int | str] | None = None
    column_align: str | None = None
    row_align: str | None = None


class UiGridCell(StrictModel):
    """Placement of an item inside a parent grid."""

    column_align: str | None = None
    column_pos: int | None = None
    column_span: int | None = None
    row_align: str | None = None
    row_pos: int | None = None
    row_span: int | None = None


class UiItemLayout(StrictModel):
    """How a node participates as an item in its parent's layout."""

    flex_grow: int | None = None
    flex_in_new_track: bool | None = None
    grid_cell: UiGridCell | None = None


class UiScrollLayout(StrictModel):
    """Scroll behavior mapped to LVGL base-object scroll APIs."""

    direction: str | None = None
    scrollbar_mode: str | None = None
    snap_x: str | None = None
    snap_y: str | None = None


class UiLayout(StrictModel):
    """Layout, alignment, item, and scroll configuration for a node."""

    type: str | None = None
    align: str | None = None
    offset: UiOffset = Field(default_factory=UiOffset)
    flex: UiFlexLayout | None = None
    grid: UiGridLayout | None = None
    item: UiItemLayout | None = None
    scroll: UiScrollLayout | None = None


class UiInput(StrictModel):
    """Unified keyboard, mouse, touch, and accessibility metadata."""

    focusable: bool | None = None
    tab_index: int | None = None
    shortcut: str | None = None
    accessible_label: str | None = None
    role: str | None = None


class UiStateVar(StrictModel):
    """Typed reactive state variable mapped to LVGL ``lv_subject_t``."""

    type: str
    default: int | float | str | bool | None = None
    min: int | float | None = None
    max: int | float | None = None
    buffer_size: int = 128


class UiBindCondition(StrictModel):
    """Conditional subject binding for flags/states."""

    subject: str
    eq: int | bool
    negate: bool = False


class UiTextBind(StrictModel):
    """Formatted text binding targeting a reactive subject."""

    subject: str
    fmt: str | None = None


class UiNeedleBind(StrictModel):
    """Scale needle binding targeting a line or image widget."""

    subject: str
    node: str
    length: int | None = None


class UiScaleSectionBind(StrictModel):
    """Scale section min/max binding targeting a declared section index."""

    subject: str
    section: int


class UiSpanTextBind(StrictModel):
    """Spangroup span text binding targeting a declared span index."""

    subject: str
    span: int
    fmt: str | None = None


class UiStylePropBind(StrictModel):
    """Bind a single LVGL style property directly to a reactive subject."""

    subject: str
    prop: str
    part: str = "main"
    state: str = "default"


class UiStyleClassBind(StrictModel):
    """Conditionally attach a declared style class when a subject equals ``ref_value``."""

    subject: str
    style_class: str
    ref_value: int | bool = 1
    part: str = "main"
    state: str = "default"


class UiBindings(StrictModel):
    """Declarative reactive bindings on a widget node."""

    text: str | UiTextBind | None = None
    value: str | None = None
    checked: str | None = None
    src: str | None = None
    hidden_if: str | UiBindCondition | None = None
    disabled_if: str | UiBindCondition | None = None
    needle_value: UiNeedleBind | None = None
    section_min: UiScaleSectionBind | None = None
    section_max: UiScaleSectionBind | None = None
    span_text: UiSpanTextBind | None = None
    style_prop: tuple[UiStylePropBind, ...] = ()
    style_class: tuple[UiStyleClassBind, ...] = ()

    @field_validator("style_prop", "style_class", mode="before")
    @classmethod
    def _accept_bind_lists(cls, value: object) -> object:
        if isinstance(value, list):
            return tuple(value)
        return value


class UiAnimation(StrictModel):
    """Declarative trigger-based tween animation."""

    model_config = ConfigDict(extra="forbid", frozen=True, strict=True, populate_by_name=True)

    trigger: str
    prop: str
    from_value: int = Field(alias="from")
    to_value: int = Field(alias="to")
    duration_ms: int = 250
    delay_ms: int = 0
    easing: str = "ease_out"
    repeat_count: int = 1
    reverse_duration_ms: int = 0


class UiAssetDef(StrictModel):
    """Declared image asset packed into ``ui_assets.{h,c}`` / HTML data URIs."""

    path: str | None = None
    format: str = "argb8888"
    mime_type: str | None = None
    data_base64: str | None = None


class UiFontDef(StrictModel):
    """Declared TrueType font embedded via LVGL ``lv_tiny_ttf`` and CSS ``@font-face``."""

    path: str | None = None
    size: int = 16
    strip_metadata: bool = True
    subset_chars: str | None = None
    mime_type: str | None = None
    data_base64: str | None = None


class UiTemplateParam(StrictModel):
    """Typed runtime field accepted by a dynamic UI template."""

    type: str = "string"


class UiTemplateDef(StrictModel):
    """Reusable runtime-instantiated widget template.

    Unlike static ``components`` (expanded while parsing), templates are
    emitted as C create/update/render functions so frontends can instantiate
    arbitrary repeated items (file rows, tabs, breadcrumbs, sidebar entries)
    from JSON-defined widget trees without hand-building LVGL objects.
    """

    params: dict[str, UiTemplateParam] = Field(default_factory=dict)
    root: UiNode


class UiOverlay(StrictModel):
    """Top-layer overlay/modal rendered on ``lv_layer_top()``."""

    id: str
    title: str | None = None
    modal: bool = True
    scrim_color: str = "#000000"
    scrim_opa: int = 128
    root: UiNode


class UiScreenTransition(StrictModel):
    """Declarative screen-load transition used with ``navigate_to``."""

    type: str = "fade_in"
    duration_ms: int = 200
    delay_ms: int = 0
    auto_delete: bool = True


class UiSetStateAction(StrictModel):
    """Set a reactive state subject to a literal value when ``trigger`` fires."""

    type: Literal["set_state"] = "set_state"
    trigger: str = "clicked"
    state: str
    value: JsonValue


class UiAdjustStateAction(StrictModel):
    """Add ``delta`` to a numeric state subject when ``trigger`` fires."""

    type: Literal["adjust_state"] = "adjust_state"
    trigger: str = "clicked"
    state: str
    delta: int | float


class UiToggleStateAction(StrictModel):
    """Toggle a bool (or 0/1 int) state subject when ``trigger`` fires."""

    type: Literal["toggle_state"] = "toggle_state"
    trigger: str = "clicked"
    state: str


UiStateAction = Annotated[
    UiSetStateAction | UiAdjustStateAction | UiToggleStateAction,
    Field(discriminator="type"),
]


class UiComponentParam(StrictModel):
    """Typed component parameter with an optional default value.

    ``type`` is one of ``json``, ``string``, ``int``, ``float``, ``bool``,
    ``color`` or ``enum``. Enum options live in ``values``. Omitting
    ``default`` makes the parameter required.
    """

    type: Literal["json", "string", "int", "float", "bool", "color", "enum"] = "json"
    default: JsonValue | None = None
    values: tuple[JsonValue, ...] = ()

    @field_validator("values", mode="before")
    @classmethod
    def _accept_values_list(cls, value: object) -> object:
        if isinstance(value, list):
            return tuple(value)
        return value


class UiComponentSlotDef(StrictModel):
    """Declared content slot accepted by a reusable component."""

    required: bool = False


class UiComponentDef(StrictModel):
    """Reusable pure-JSON component definition expanded during parsing.

    ``params`` is either the legacy list of required, untyped parameter names
    or a mapping of parameter names to :class:`UiComponentParam` definitions.
    Components may declare slots filled by the caller's ``slots`` object.
    """

    params: tuple[str, ...] | dict[str, UiComponentParam] = ()
    slots: dict[str, UiComponentSlotDef] = Field(default_factory=dict)
    template: dict[str, JsonValue]

    @field_validator("params", mode="before")
    @classmethod
    def _accept_json_list(cls, value: object) -> object:
        if isinstance(value, list):
            return tuple(value)
        return value


class UiTransform(StrictModel):
    """2D affine transform matrix mapped to LVGL ``lv_obj_set_transform`` / CSS."""

    translate_x: float = 0.0
    translate_y: float = 0.0
    scale_x: float = 1.0
    scale_y: float = 1.0
    rotate: float = 0.0
    skew_x: float = 0.0
    skew_y: float = 0.0


class UiScrollTo(StrictModel):
    """Initial scroll position mapped to ``lv_obj_scroll_to[_x|_y]``."""

    x: int | None = None
    y: int | None = None
    animated: bool = False


class UiFade(StrictModel):
    """Fade animation mapped to ``lv_obj_fade_in`` / ``lv_obj_fade_out``."""

    duration_ms: int
    delay_ms: int = 0


class UiExternalData(StrictModel):
    """External C data pointer and optional free callback (``LV_USE_EXT_DATA``)."""

    symbol: str
    free_cb: str | None = None


class UiNode(StrictModel):
    """A widget node in the canonical UI tree."""

    id: str
    kind: str
    name: str | None = None
    obj_id: str | None = None
    slot: str | None = None
    position: UiPosition = Field(default_factory=UiPosition)
    size: UiSize = Field(default_factory=UiSize)
    layout: UiLayout = Field(default_factory=UiLayout)
    ext_click_area: int | None = None
    ext_draw_size: int | None = None
    transform: UiTransform | None = None
    remove_style_all: bool = False
    remove_theme: bool = False
    initial_scroll: UiScrollTo | None = None
    scroll_to_view: bool = False
    fade_in: UiFade | None = None
    fade_out: UiFade | None = None
    user_data: str | None = None
    user_flags: tuple[int, ...] = ()
    delete_cb: str | None = None
    external_data: UiExternalData | None = None
    classes: tuple[str, ...] = ()
    icon: str | None = None
    icon_color: str | None = None
    icon_size: int | None = None
    input: UiInput | None = None
    navigate_to: str | None = None
    screen_transition: UiScreenTransition | None = None
    open_overlay: str | None = None
    close_overlay: bool = False
    actions: tuple[UiStateAction, ...] = ()
    animations: tuple[UiAnimation, ...] = ()
    bind: UiBindings | None = None
    data: dict[str, JsonValue] | None = None
    properties: dict[str, JsonValue] = Field(default_factory=dict)
    styles: dict[str, dict[str, dict[str, JsonValue]]] = Field(default_factory=dict)
    flags: tuple[str, ...] = ()
    states: tuple[str, ...] = ()
    events: dict[str, str] = Field(default_factory=dict)
    children: tuple[UiNode, ...] = ()

    @field_validator(
        "classes",
        "flags",
        "states",
        "user_flags",
        "children",
        "animations",
        "actions",
        mode="before",
    )
    @classmethod
    def _accept_json_lists(cls, value: object) -> object:
        if isinstance(value, list):
            return tuple(value)
        return value


class UiScreen(StrictModel):
    """Top-level screen metadata and root widget."""

    id: str
    title: str | None = None
    width: int | None = None
    height: int | None = None
    direction: str | None = None
    background_color: str | None = None
    root: UiNode


class UiDocument(StrictModel):
    """Versioned top-level canonical document."""

    version: str
    icon_set: str = "outline"
    event_dispatch: str | None = None
    theme: str | None = None
    themes: dict[str, dict[str, JsonValue]] = Field(default_factory=dict)
    theme_bindings: dict[str, str] = Field(default_factory=dict)
    state: dict[str, UiStateVar] = Field(default_factory=dict)
    tokens: dict[str, JsonValue] = Field(default_factory=dict)
    style_classes: dict[str, dict[str, dict[str, dict[str, JsonValue]]]] = Field(
        default_factory=dict
    )
    components: dict[str, UiComponentDef] = Field(default_factory=dict)
    templates: dict[str, UiTemplateDef] = Field(default_factory=dict)
    screen: UiScreen
    screens: tuple[UiScreen, ...] = ()
    overlays: tuple[UiOverlay, ...] = ()
    translations: dict[str, dict[str, str]] = Field(default_factory=dict)
    default_language: str | None = None
    assets: dict[str, UiAssetDef] = Field(default_factory=dict)
    fonts: dict[str, UiFontDef] = Field(default_factory=dict)

    @field_validator("screens", "overlays", mode="before")
    @classmethod
    def _accept_json_list(cls, value: object) -> object:
        if isinstance(value, list):
            return tuple(value)
        return value

    def all_screens(self) -> tuple[UiScreen, ...]:
        """Return the primary screen followed by any additional screens."""
        return (self.screen, *self.screens)


UiNode.model_rebuild()
