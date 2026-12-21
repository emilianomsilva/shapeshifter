"""Shapeshifter: a catalog-driven UI compiler targeting LVGL C."""

from importlib.metadata import PackageNotFoundError, version

try:
    __version__ = version("shapeshifter-py")
except PackageNotFoundError:  # pragma: no cover - only when run from an uninstalled tree
    __version__ = "0.0.0.dev0"

__all__ = ["__version__"]
