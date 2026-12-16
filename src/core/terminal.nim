## Embedded terminal facade (ADR-019): grid model + VT parser + key encoding.
## Pure and deterministic; PTY processes live in src/backends/pty_posix.nim.

import ./terminal_grid
import ./terminal_parser
import ./terminal_sgr

export terminal_grid, terminal_sgr, terminal_parser
