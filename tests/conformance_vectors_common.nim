## Shared compact-JSON builders for conformance vector extension runners.
## Pure, deterministic helpers: no OS/GPU/display dependencies.
## Facade: scalar decoders live in conformance_vectors_common_base.nim and
## node/widget/screen decoders in conformance_vectors_common_widgets.nim.

import ./conformance_vectors_common_base
import ./conformance_vectors_common_widgets
export conformance_vectors_common_base
export conformance_vectors_common_widgets
