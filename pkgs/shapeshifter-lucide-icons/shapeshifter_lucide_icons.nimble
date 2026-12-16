# Package
version       = "0.1.0"
author        = "Emiliano M. Silva"
description   = "Lucide icons (ISC/MIT) as shapeshifter vector IconSpecs, with fallback-provider wiring"
license       = "ISC"
srcDir        = "src"

# Dependencies
requires "nim >= 2.4.2"
requires "shapeshifter >= 0.5.3"  # needs fallbackIconProvider hook (post-0.5.2 main)
