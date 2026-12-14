"""VMD-Python compatibility package backed by iRASPA's live Swift/Metal engine.

Supports standard VMD idioms:
  from vmd import atomsel, molecule, animate, display, trans, label, render
"""

from .atomsel import atomsel
from . import molecule
from . import animate
from . import display
from . import trans
from . import label
from . import render
from iraspa import all_frames

__all__ = ["atomsel", "molecule", "animate", "display", "trans", "label", "render", "all_frames"]
