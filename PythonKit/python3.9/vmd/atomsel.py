"""VMD-compatible `atomsel` class backed by iRASPA."""

import _iraspa_native as _native
import iraspa


_READ_ATTRS = frozenset((
  "x", "y", "z", "name", "type", "element", "atomicnumber", "resname", "resid",
  "chain", "segname", "altloc", "insertion", "serial", "index", "charge",
  "occupancy", "beta", "bfactor", "radius", "mass", "numbonds", "phi", "psi",
  "color", "visible", "selected", "backbone", "ligand", "solvent",
))

_WRITE_ATTRS = frozenset((
  "x", "y", "z", "name", "type", "element", "atomicnumber", "resname", "resid",
  "chain", "segname", "charge", "occupancy", "beta", "bfactor", "radius",
  "color", "visible", "selected",
))


def _resolve_molid(molid):
  if molid is None or int(molid) < 0:
    info = _native.get_project_info()
    idx = info["active_index"]
    if idx < 0:
      raise RuntimeError("No active molecule/structure loaded")
    return idx
  return int(molid)


class atomsel:
  """Drop-in VMD-style `atomsel(selection='all', molid=-1, frame=-1, all_frames=False)`."""

  def __init__(self, selection="all", molid=-1, frame=-1, all_frames=False, _indices=None):
    resolved_mol = _resolve_molid(molid)
    resolved_frame = iraspa._parse_frame_arg(frame, all_frames=all_frames)
    read_frame = -1 if resolved_frame == iraspa._ALL_FRAMES else resolved_frame
    query = str(selection)
    if _indices is None:
      indices = _native.select_atoms(resolved_mol, query, read_frame)
    else:
      indices = list(_indices)
    object.__setattr__(self, "_sel", iraspa.AtomSel(resolved_mol, indices, query=query, frame=resolved_frame))

  @property
  def molid(self):
    return self._sel._structure_index

  @property
  def frame(self):
    if self._sel.frame == iraspa._ALL_FRAMES:
      return "all"
    if self._sel.frame >= 0:
      return self._sel.frame
    return _native.get_movie_info(self._sel._structure_index)["frame"]

  @frame.setter
  def frame(self, value):
    self._sel.frame = iraspa._parse_frame_arg(value)

  @property
  def text(self):
    return self._sel.query

  def __len__(self):
    return len(self._sel)

  def __bool__(self):
    return bool(self._sel)

  def __iter__(self):
    return iter(self._sel.indices)

  def __and__(self, other):
    if not isinstance(other, atomsel):
      raise TypeError("Expected atomsel")
    merged = self._sel & other._sel
    return atomsel(merged.query, molid=merged._structure_index, frame=merged.frame, _indices=merged.indices)

  def __or__(self, other):
    if not isinstance(other, atomsel):
      raise TypeError("Expected atomsel")
    merged = self._sel | other._sel
    return atomsel(merged.query, molid=merged._structure_index, frame=merged.frame, _indices=merged.indices)

  def __sub__(self, other):
    if not isinstance(other, atomsel):
      raise TypeError("Expected atomsel")
    merged = self._sel - other._sel
    return atomsel(merged.query, molid=merged._structure_index, frame=merged.frame, _indices=merged.indices)

  def __invert__(self):
    all_sel = atomsel("all", molid=self.molid, frame=self._sel.frame)
    return all_sel - self

  def __getattr__(self, name):
    if name in _READ_ATTRS:
      return self._sel.get(name)
    raise AttributeError("'atomsel' object has no attribute '%s'" % name)

  def __setattr__(self, name, value):
    if name in ("_sel", "frame"):
      if name == "frame":
        self._sel.frame = iraspa._parse_frame_arg(value)
      else:
        object.__setattr__(self, name, value)
      return
    if name in _WRITE_ATTRS:
      self._sel.set(name, value)
      return
    raise AttributeError("Cannot set attribute '%s' on atomsel" % name)

  def get(self, attr):
    return self._sel.get(attr)

  def set(self, attr, value):
    self._sel.set(attr, value)

  def update(self):
    self._sel.update()
    return self

  def list(self):
    return list(self._sel.indices)

  def moveby(self, vec):
    self._sel.moveby(vec)

  def move(self, matrix):
    self._sel.move(matrix)

  def rotate(self, angle_deg, axis=(0.0, 0.0, 1.0), center=None):
    self._sel.rotate(angle_deg, axis=axis, center=center)

  def center(self, weights=None):
    return self._sel.center(weights=weights).to_tuple()

  def minmax(self):
    lo, hi = self._sel.minmax()
    return (lo.to_tuple(), hi.to_tuple())

  def rmsd(self, other, weights=None):
    other_sel = other._sel if isinstance(other, atomsel) else other
    weighted = (weights == "mass") or (weights is True)
    return self._sel.rmsd(other_sel, weighted=weighted)

  def fit(self, reference, weights=None):
    ref_sel = reference._sel if isinstance(reference, atomsel) else reference
    weighted = (weights == "mass") or (weights is True)
    return self._sel.fit(ref_sel, weighted=weighted)

  def contacts(self, cutoff, other=None):
    other_sel = other._sel if isinstance(other, atomsel) else other
    pairs = self._sel.contacts(cutoff, other=other_sel)
    return ([p[0] for p in pairs], [p[1] for p in pairs])

  def hbonds(self, cutoff=3.5, angle=30.0, other=None):
    """Find hydrogen bonds as ([donors], [acceptors], [hydrogens]) matching VMD's atomsel.hbonds()."""
    other_sel = other._sel if isinstance(other, atomsel) else other
    triples = self._sel.hbonds(cutoff=cutoff, angle=angle, other=other_sel)
    return ([t[0] for t in triples], [t[1] for t in triples], [t[2] for t in triples])

  def sasa(self, srad=1.4, samples=500, restrict=None):
    """Compute solvent-accessible surface area (Angstroms^2) using Shrake-Rupley algorithm."""
    restrict_sel = restrict._sel if isinstance(restrict, atomsel) else restrict
    return self._sel.sasa(srad=srad, samples=samples, restrict=restrict_sel)

  def rmsf(self, first=0, last=-1, step=1):
    """Compute per-atom root-mean-square fluctuation (Angstroms) across trajectory frames."""
    return self._sel.rmsf(first=first, last=last, step=step)

  def align(self, reference, apply_to=None, weights=None):
    """Compute Kabsch fit onto reference and apply it to apply_to (or self)."""
    ref_sel = reference._sel if isinstance(reference, atomsel) else reference
    target_sel = apply_to._sel if isinstance(apply_to, atomsel) else apply_to
    weighted = (weights == "mass") or (weights is True)
    return self._sel.align(ref_sel, apply_to=target_sel, weighted=weighted)

  def write(self, filetype, filename):
    self._sel.write(filename, filetype=filetype)

  def select(self, mode="replace"):
    self._sel.select(mode=mode)

  def show(self):
    self._sel.show()

  def hide(self):
    self._sel.hide()

  def color(self, value):
    self._sel.color(value)

  def __repr__(self):
    return "atomsel('%s', molid=%d, frame=%r) [%d atoms]" % (
      self._sel.query, self.molid, self.frame, len(self._sel)
    )
