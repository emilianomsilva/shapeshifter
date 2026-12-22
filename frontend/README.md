# Shapeshifter Renderer frontend

This directory is the self-hosted renderer UI: its screens, components, themes,
tokens, styles, and event dispatch are authored as Shapeshifter JSON under this
folder, then compiled to LVGL C and shown in the native SDL2 preview.

The visual system mirrors the reference Qt frontend:

- **Icons:** exact SVG paths from the reference Qt icon pack (`icons.json`),
  rasterized to transparent white masks (16 px and 20 px) and tinted through
  LVGL `image_recolor` token classes. Icon-only buttons have zero border in
  every state.
- **Themes:** all eight built-in palettes are copied byte-for-value from the
  reference pack (`themes/builtins.json`) and switched at runtime via
  `ui_set_theme`; every color is consumed through token-bound style classes, so
  backgrounds, borders, text, icons, and swatches switch together.
- **Spacing & type:** the same spacing values, control heights, radii, and
  DejaVu Sans/Mono sizes as the Qt frontend (`styles/theme.json`,
  `fonts/fonts.json`).

## Run live preview

```sh
uv run shapeshifter preview frontend/app.json --handlers frontend/handlers.c
```

Saving any JSON, asset, font, or handler source under `frontend/` triggers an
incremental rebuild and relaunches the preview only after a successful build.
Failed builds keep the last good window open and print diagnostics.

Build-only check:

```sh
uv run shapeshifter preview frontend/app.json --handlers frontend/handlers.c --build-only
```

## Layout

```text
app.json                  entry: state, event_dispatch, imports
screens/renderer.json     app bar, sidebar, three pages, status bar
overlays/theme_picker.json  modal theme chooser
components/widgets.json   typed reusable components using slots/params
styles/theme.json         token-bound classes (borderless icons, cards, etc.)
themes/builtins.json      eight palette definitions
fonts/                    DejaVu sources + font definitions
assets/icons/             exact Qt/Lucide masks + license
assets/icons.json         asset declarations packed into ui_assets.{h,c}
handlers.c                renderer_dispatch: theme switching via generated APIs
```

## Interaction model

- Page switching uses declarative node `actions` (`set_state active_tab`) and
  `bind.style_class`; shortcuts are `Ctrl+1..3`.
- Theme selection uses `renderer_dispatch` → generated `ui_set_theme` plus
  reactive subjects `active_theme` and `theme_name`.
- The renderer uses typed component params (`FeatureCard`, `PipelineStep`,
  `ToolbarIconBtn`) from the Shapeshifter JSON schema; no preview-only schema
  fields are used.
