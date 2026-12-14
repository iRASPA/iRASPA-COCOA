"""VMD-compatible `molecule` module backed by iRASPA."""

import _iraspa_native as _native
from .atomsel import atomsel


def num():
  """Return the number of loaded structures/movies in the active project."""
  return _native.get_project_info()["num_structures"]


def listall():
  """Return list of all valid molids (0-based indices)."""
  return list(range(num()))


def exists(molid):
  idx = int(molid)
  return 0 <= idx < num()


def get_top():
  """Return the active (top) molid, or -1 if none."""
  return _native.get_project_info()["active_index"]


def set_top(molid):
  """Set the active (top) molecule/structure."""
  _native.set_active_structure(int(molid))


def name(molid):
  return _native.get_movie_info(int(molid))["name"]


def numatoms(molid):
  return _native.get_movie_info(int(molid))["num_atoms"]


def numframes(molid):
  return _native.get_movie_info(int(molid))["num_frames"]


def get_frame(molid):
  return _native.get_movie_info(int(molid))["frame"]


def set_frame(molid, frame):
  _native.set_movie_frame(int(molid), int(frame))


def get_periodic(molid, frame=-1):
  info = _native.get_cell_info(int(molid), int(frame))
  return {
    "a": info["a"],
    "b": info["b"],
    "c": info["c"],
    "alpha": info["alpha"],
    "beta": info["beta"],
    "gamma": info["gamma"],
  }


def load(filetype="", filename=None):
  """Load a structure file (pdb, xyz, cif, mmcif) and return its new molid.

  Relative paths resolve in `iraspa.cwd` (defaults to ~/Downloads).
  Pass `filename=None` to open a native macOS Open dialog.
  """
  target = None if filename is None else str(filename)
  return _native.load_structure(target, str(filetype))


def write(molid, filetype, filename=None, first=-1, last=-1, step=1, selection=None):
  """Write a molecule (or atomsel subset) to pdb, xyz, cif, or mmcif.

  Relative paths write into `iraspa.cwd` (defaults to ~/Downloads).
  Pass `filename=None` to open a native macOS Save dialog.
  """
  indices = None
  frame = int(first) if int(first) >= 0 else -1
  if isinstance(selection, atomsel):
    indices = selection.list()
    if frame < 0:
      frame = selection._sel.frame
  elif hasattr(selection, "indices"):
    indices = list(selection.indices)
  target = None if filename is None else str(filename)
  return _native.write_structure(int(molid), target, str(filetype), indices, frame)


def delete(molid):
  """Delete a molecule/movie from the active project."""
  _native.delete_structure(int(molid))
