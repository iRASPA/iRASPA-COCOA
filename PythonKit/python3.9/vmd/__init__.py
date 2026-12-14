"""VMD-Python compatibility package backed by iRASPA's live Swift/Metal engine.

Supports standard VMD idioms:
  from vmd import atomsel, molecule, animate, display
"""

from .atomsel import atomsel
from . import molecule
from . import animate
from . import display
from iraspa import all_frames

__all__ = ["atomsel", "molecule", "animate", "display", "all_frames"]
