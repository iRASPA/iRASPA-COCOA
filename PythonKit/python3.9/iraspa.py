"""VMD-like live Python scripting interface for iRASPA."""

import fnmatch
import math
import sys
import _iraspa_native as _native


def _flatten_mat4(matrix):
  """Convert a 4x4 nested sequence or 16-element flat sequence into a 16-float list."""
  flat = list(matrix)
  if len(flat) == 4 and hasattr(flat[0], "__len__"):
    out = []
    for row in flat:
      if len(row) != 4:
        raise ValueError("4x4 matrix rows must each have 4 elements")
      out.extend(float(v) for v in row)
    return out
  if len(flat) == 16:
    return [float(v) for v in flat]
  raise ValueError("Transformation matrix must be 4x4 or length 16")


class Vec3:
  """Lightweight 3D vector with arithmetic and geometric helpers."""

  __slots__ = ("x", "y", "z")

  def __init__(self, x=0.0, y=0.0, z=0.0):
    if isinstance(x, (tuple, list, Vec3)):
      self.x = float(x[0])
      self.y = float(x[1])
      self.z = float(x[2])
    else:
      self.x = float(x)
      self.y = float(y)
      self.z = float(z)

  def __len__(self):
    return 3

  def __iter__(self):
    yield self.x
    yield self.y
    yield self.z

  def __getitem__(self, idx):
    if idx == 0:
      return self.x
    if idx == 1:
      return self.y
    if idx == 2:
      return self.z
    raise IndexError("Vec3 index out of range")

  def __repr__(self):
    return "Vec3(%.4f, %.4f, %.4f)" % (self.x, self.y, self.z)

  def __eq__(self, other):
    if isinstance(other, (Vec3, tuple, list)) and len(other) == 3:
      return (
        abs(self.x - float(other[0])) < 1e-9
        and abs(self.y - float(other[1])) < 1e-9
        and abs(self.z - float(other[2])) < 1e-9
      )
    return False

  def __neg__(self):
    return Vec3(-self.x, -self.y, -self.z)

  def __add__(self, other):
    o = Vec3(other)
    return Vec3(self.x + o.x, self.y + o.y, self.z + o.z)

  def __radd__(self, other):
    return self.__add__(other)

  def __sub__(self, other):
    o = Vec3(other)
    return Vec3(self.x - o.x, self.y - o.y, self.z - o.z)

  def __rsub__(self, other):
    o = Vec3(other)
    return Vec3(o.x - self.x, o.y - self.y, o.z - self.z)

  def __mul__(self, scalar):
    s = float(scalar)
    return Vec3(self.x * s, self.y * s, self.z * s)

  def __rmul__(self, scalar):
    return self.__mul__(scalar)

  def __truediv__(self, scalar):
    s = float(scalar)
    return Vec3(self.x / s, self.y / s, self.z / s)

  def dot(self, other):
    o = Vec3(other)
    return self.x * o.x + self.y * o.y + self.z * o.z

  def cross(self, other):
    o = Vec3(other)
    return Vec3(
      self.y * o.z - self.z * o.y,
      self.z * o.x - self.x * o.z,
      self.x * o.y - self.y * o.x,
    )

  def norm(self):
    return math.sqrt(self.x * self.x + self.y * self.y + self.z * self.z)

  def normalized(self):
    n = self.norm()
    if n < 1e-12:
      return Vec3(0.0, 0.0, 0.0)
    return Vec3(self.x / n, self.y / n, self.z / n)

  def distance(self, other):
    return (self - Vec3(other)).norm()

  def to_tuple(self):
    return (self.x, self.y, self.z)


_ALL_FRAMES = -2


def _parse_frame_arg(frame, all_frames=False):
  if all_frames:
    return _ALL_FRAMES
  if isinstance(frame, str):
    if frame.strip().lower() == "all":
      return _ALL_FRAMES
    raise ValueError("frame must be an integer or 'all', got %r" % (frame,))
  return int(frame)


class _BatchContext:
  """Context manager that defers Metal/UI flushes until exit."""

  def __enter__(self):
    _native.begin_batch()
    return self

  def __exit__(self, exc_type, exc_val, exc_tb):
    _native.end_batch()
    return False


def batch():
  """Coalesce many edits into a single GPU upload & UI refresh: `with iraspa.batch():`"""
  return _BatchContext()


class _AllFramesContext:
  """Context manager that applies structure and selection edits across all frames (or a subset)."""

  def __init__(self, frames=None):
    self._frames = None if frames is None else [int(f) for f in frames]

  def __enter__(self):
    _native.begin_all_frames(self._frames)
    return self

  def __exit__(self, exc_type, exc_val, exc_tb):
    _native.end_all_frames()
    return False


def all_frames(frames=None):
  """Apply edits across every frame of a movie (coalesced into one refresh): `with iraspa.all_frames():`"""
  return _AllFramesContext(frames=frames)


def update(redraw=True):
  """Flush pending changes to Metal and pump a live frame redraw."""
  _native.update(bool(redraw))


class Cell:
  """Read-only snapshot of a structure's unit cell."""

  def __init__(self, info):
    self.a = info["a"]
    self.b = info["b"]
    self.c = info["c"]
    self.alpha = info["alpha"]
    self.beta = info["beta"]
    self.gamma = info["gamma"]
    self.volume = info["volume"]
    self.vectors = tuple(Vec3(v) for v in info["vectors"])
    self.is_periodic = info["is_periodic"]
    self.is_fractional = info["is_fractional"]

  def __repr__(self):
    return (
      "Cell(a=%.3f, b=%.3f, c=%.3f, alpha=%.2f, beta=%.2f, gamma=%.2f, volume=%.2f)"
      % (self.a, self.b, self.c, self.alpha, self.beta, self.gamma, self.volume)
    )


class Atom:
  """Live proxy to a single atom in a Structure (optionally pinned to a specific frame)."""

  __slots__ = ("_structure_index", "index", "frame")

  def __init__(self, structure_index, index, frame=-1):
    self._structure_index = int(structure_index)
    self.index = int(index)
    self.frame = int(frame)

  def _get(self, attr):
    return _native.get_atom_attr(self._structure_index, [self.index], attr, self.frame)[0]

  def _set(self, attr, value):
    _native.set_atom_attr(self._structure_index, [self.index], attr, value, False, self.frame)

  @property
  def pos(self):
    return Vec3(self._get("pos"))

  @pos.setter
  def pos(self, value):
    v = Vec3(value)
    self._set("pos", v.to_tuple())

  @property
  def xyz(self):
    return self.pos

  @xyz.setter
  def xyz(self, value):
    self.pos = value

  @property
  def x(self):
    return self._get("x")

  @x.setter
  def x(self, value):
    self._set("x", float(value))

  @property
  def y(self):
    return self._get("y")

  @y.setter
  def y(self, value):
    self._set("y", float(value))

  @property
  def z(self):
    return self._get("z")

  @z.setter
  def z(self, value):
    self._set("z", float(value))

  @property
  def name(self):
    return self._get("name")

  @name.setter
  def name(self, value):
    self._set("name", str(value))

  @property
  def element(self):
    return self._get("element")

  @element.setter
  def element(self, value):
    self._set("element", str(value))

  @property
  def atomic_number(self):
    return self._get("atomic_number")

  @atomic_number.setter
  def atomic_number(self, value):
    self._set("atomic_number", int(value))

  @property
  def resname(self):
    return self._get("resname")

  @resname.setter
  def resname(self, value):
    self._set("resname", str(value))

  @property
  def resid(self):
    return self._get("resid")

  @resid.setter
  def resid(self, value):
    self._set("resid", int(value))

  @property
  def chain(self):
    return self._get("chain")

  @chain.setter
  def chain(self, value):
    self._set("chain", str(value))

  @property
  def segname(self):
    return self._get("segname")

  @property
  def serial(self):
    return self._get("serial")

  @property
  def charge(self):
    return self._get("charge")

  @charge.setter
  def charge(self, value):
    self._set("charge", float(value))

  @property
  def occupancy(self):
    return self._get("occupancy")

  @occupancy.setter
  def occupancy(self, value):
    self._set("occupancy", float(value))

  @property
  def bfactor(self):
    return self._get("bfactor")

  @bfactor.setter
  def bfactor(self, value):
    self._set("bfactor", float(value))

  @property
  def beta(self):
    return self.bfactor

  @beta.setter
  def beta(self, value):
    self.bfactor = value

  @property
  def radius(self):
    return self._get("radius")

  @radius.setter
  def radius(self, value):
    self._set("radius", float(value))

  @property
  def mass(self):
    return self._get("mass")

  @property
  def numbonds(self):
    return self._get("numbonds")

  @property
  def phi(self):
    return self._get("phi")

  @property
  def psi(self):
    return self._get("psi")

  @property
  def color(self):
    return self._get("color")

  @color.setter
  def color(self, value):
    self._set("color", value)

  @property
  def ribbon_color(self):
    return self._get("ribbon_color")

  @ribbon_color.setter
  def ribbon_color(self, value):
    self._set("ribbon_color", value)

  @property
  def visible(self):
    return self._get("visible")

  @visible.setter
  def visible(self, value):
    self._set("visible", bool(value))

  @property
  def ribbon_visible(self):
    return self._get("ribbon_visible")

  @ribbon_visible.setter
  def ribbon_visible(self, value):
    self._set("ribbon_visible", bool(value))

  @property
  def selected(self):
    return self._get("selected")

  @selected.setter
  def selected(self, value):
    self._set("selected", bool(value))

  @property
  def backbone(self):
    return self._get("backbone")

  @property
  def ligand(self):
    return self._get("ligand")

  @property
  def solvent(self):
    return self._get("solvent")

  @property
  def style(self):
    return self._get("style")

  @style.setter
  def style(self, value):
    self._set("style", value)

  @property
  def style_scale(self):
    return self._get("style_scale")

  @style_scale.setter
  def style_scale(self, value):
    self._set("style_scale", float(value))

  @property
  def group(self):
    return self._get("group")

  @property
  def group_path(self):
    return self._get("group_path")

  def moveby(self, vec):
    v = Vec3(vec)
    _native.move_atoms_by(self._structure_index, [self.index], v.x, v.y, v.z, self.frame)

  def select(self, mode="replace"):
    _native.set_selection(self._structure_index, [self.index], mode)

  def show(self):
    self.visible = True

  def hide(self):
    self.visible = False

  def __repr__(self):
    p = self.pos
    res = self.resname.strip()
    ch = self.chain.strip()
    if res:
      return "<Atom %d %s (%s) %s:%s%d at (%.2f, %.2f, %.2f)>" % (
        self.index, self.name.strip(), self.element, ch, res, self.resid, p.x, p.y, p.z
      )
    return "<Atom %d %s (%s) at (%.2f, %.2f, %.2f)>" % (
      self.index, self.name.strip(), self.element, p.x, p.y, p.z
    )


class AtomSel:
  """VMD-like atom selection supporting bulk get/set, per-frame analysis, and live UI sync."""

  def __init__(self, structure_index, indices, query="", frame=-1):
    self._structure_index = int(structure_index)
    self.indices = list(indices)
    self.query = str(query)
    self.frame = int(frame)

  @property
  def structure(self):
    return Structure(self._structure_index)

  def __len__(self):
    return len(self.indices)

  def __bool__(self):
    return len(self.indices) > 0

  def __iter__(self):
    sidx = self._structure_index
    fr = self.frame
    for idx in self.indices:
      yield Atom(sidx, idx, frame=fr)

  def __getitem__(self, item):
    if isinstance(item, slice):
      return AtomSel(self._structure_index, self.indices[item], query=self.query, frame=self.frame)
    return Atom(self._structure_index, self.indices[item], frame=self.frame)

  def __and__(self, other):
    self._require_same_structure(other)
    other_set = set(other.indices)
    merged = [i for i in self.indices if i in other_set]
    return AtomSel(self._structure_index, merged, query="(%s) and (%s)" % (self.query, other.query), frame=self.frame)

  def __or__(self, other):
    self._require_same_structure(other)
    merged = sorted(set(self.indices) | set(other.indices))
    return AtomSel(self._structure_index, merged, query="(%s) or (%s)" % (self.query, other.query), frame=self.frame)

  def __sub__(self, other):
    self._require_same_structure(other)
    other_set = set(other.indices)
    merged = [i for i in self.indices if i not in other_set]
    return AtomSel(self._structure_index, merged, query="(%s) and not (%s)" % (self.query, other.query), frame=self.frame)

  def _require_same_structure(self, other):
    if not isinstance(other, AtomSel) or other._structure_index != self._structure_index:
      raise ValueError("Selections must belong to the same structure")

  def _read_frame(self):
    return -1 if self.frame == _ALL_FRAMES else self.frame

  def update(self):
    """Re-evaluate this selection's query on its current frame."""
    if self.query:
      self.indices = _native.select_atoms(self._structure_index, self.query, self._read_frame())
    return self

  def get(self, attr):
    """Bulk-read an attribute across all selected atoms."""
    values = _native.get_atom_attr(self._structure_index, self.indices, str(attr), self._read_frame())
    if attr in ("pos", "xyz"):
      return [Vec3(v) for v in values]
    return values

  def set(self, attr, value):
    """Bulk-set an attribute with either a single value or a per-atom sequence."""
    attr_name = str(attr)
    if not self.indices and self.frame != _ALL_FRAMES and not self.query:
      return self
    is_list = False
    if attr_name in ("pos", "xyz"):
      if isinstance(value, (list, tuple)) and len(value) == len(self.indices) and len(value) > 0 and isinstance(value[0], (list, tuple, Vec3)):
        value = [Vec3(v).to_tuple() for v in value]
        is_list = True
      else:
        value = Vec3(value).to_tuple()
    elif attr_name == "color":
      if isinstance(value, list) and len(value) == len(self.indices) and (
        len(value) == 0 or isinstance(value[0], (str, tuple, list)) or value[0] is None
      ):
        is_list = True
    elif isinstance(value, (list, tuple)):
      is_list = True
    _native.set_atom_attr(
      self._structure_index, self.indices, attr_name, value, is_list, self.frame, self.query or None
    )
    return self

  def moveby(self, vec):
    """Translate all selected atoms by (dx, dy, dz) in Angstroms."""
    v = Vec3(vec)
    _native.move_atoms_by(
      self._structure_index, self.indices, v.x, v.y, v.z, self.frame, self.query or None
    )
    return self

  def move(self, matrix):
    """Apply a 4x4 row-major affine transformation matrix (VMD atomsel.move convention)."""
    flat = _flatten_mat4(matrix)
    _native.move_atoms_mat4(self._structure_index, self.indices, flat, self.frame, self.query or None)
    return self

  def rotate(self, angle_deg, axis=(0.0, 0.0, 1.0), center=None):
    """Rotate selected atoms by angle_deg around axis through center (defaults to selection center)."""
    a = Vec3(axis)
    c = self.center() if center is None else Vec3(center)
    _native.rotate_atoms(
      self._structure_index, self.indices, float(angle_deg), a.x, a.y, a.z, c.x, c.y, c.z, self.frame, self.query or None
    )
    return self

  def center(self, weights=None):
    """Geometric center (or mass-weighted center when weights='mass') as Vec3."""
    weighted = (weights == "mass") or (weights is True)
    return Vec3(_native.atom_center(self._structure_index, self.indices, weighted, self._read_frame()))

  def com(self):
    """Mass-weighted center of mass of the selection as Vec3."""
    return Vec3(_native.atom_center(self._structure_index, self.indices, True, self._read_frame()))

  def minmax(self):
    """Bounding box of the selection as (min_vec, max_vec)."""
    lo, hi = _native.atom_minmax(self._structure_index, self.indices, self._read_frame())
    return (Vec3(lo), Vec3(hi))

  def rmsd(self, other, weighted=False):
    """Compute RMSD in Angstroms between two equal-length selections (even across different frames)."""
    if not isinstance(other, AtomSel):
      raise TypeError("rmsd() requires another AtomSel")
    return _native.atom_rmsd(
      self._structure_index, self.indices, self._read_frame(),
      other._structure_index, other.indices, other._read_frame(),
      bool(weighted)
    )

  def fit(self, reference, weighted=False):
    """Compute optimal Kabsch 4x4 superposition matrix aligning this selection onto reference."""
    if not isinstance(reference, AtomSel):
      raise TypeError("fit() requires a reference AtomSel")
    return _native.atom_fit(
      self._structure_index, self.indices, self._read_frame(),
      reference._structure_index, reference.indices, reference._read_frame(),
      bool(weighted)
    )

  def align(self, reference, apply_to=None, weighted=False):
    """Compute fit(reference) and apply the rigid-body transform to apply_to (or self)."""
    mat = self.fit(reference, weighted=weighted)
    target = apply_to if apply_to is not None else self
    target.move(mat)
    return mat

  def contacts(self, cutoff, other=None):
    """Find all atom pairs within cutoff Angstroms as [(idx1, idx2, distance), ...]."""
    rhs = other if other is not None else self
    if not isinstance(rhs, AtomSel):
      raise TypeError("contacts() 'other' must be an AtomSel")
    return _native.atom_contacts(
      self._structure_index, self.indices, self._read_frame(),
      rhs._structure_index, rhs.indices, rhs._read_frame(),
      float(cutoff)
    )

  def hbonds(self, cutoff=3.5, angle=30.0, other=None):
    """Find hydrogen bonds as [(donor_idx, acceptor_idx, h_idx), ...] using VMD's distance/angle criteria."""
    rhs = other if other is not None else self
    if not isinstance(rhs, AtomSel):
      raise TypeError("hbonds() 'other' must be an AtomSel")
    return _native.atom_hbonds(
      self._structure_index, self.indices, self._read_frame(),
      rhs._structure_index, rhs.indices, rhs._read_frame(),
      float(cutoff), float(angle)
    )

  def sasa(self, srad=1.4, samples=500, restrict=None, per_atom=False):
    """Compute Shrake-Rupley solvent-accessible surface area in Angstroms^2 (or per-atom list)."""
    restrict_indices = restrict.indices if isinstance(restrict, AtomSel) else restrict
    return _native.atom_sasa(
      self._structure_index, self.indices, self._read_frame(),
      float(srad), int(samples), restrict_indices, bool(per_atom)
    )

  def rmsf(self, first=0, last=-1, step=1):
    """Compute per-atom root-mean-square fluctuation (Angstroms) across movie frames."""
    return _native.atom_rmsf(self._structure_index, self.indices, int(first), int(last), int(step))

  def measure_distance(self, other):
    """Distance in Angstroms between the centers of two selections (or atoms/Vec3)."""
    p1 = self.center()
    if isinstance(other, AtomSel):
      p2 = other.center()
    elif isinstance(other, Atom):
      p2 = other.pos
    else:
      p2 = Vec3(other)
    return p1.distance(p2)

  def write(self, path, filetype=""):
    """Write selected atoms to a file (pdb, xyz, cif, mmcif)."""
    _native.write_structure(self._structure_index, str(path), str(filetype), self.indices, self._read_frame())

  def select(self, mode="replace"):
    """Highlight these atoms as the active UI selection ('replace', 'add', or 'remove')."""
    _native.set_selection(self._structure_index, self.indices, str(mode), self.frame, self.query or None)
    return self

  def deselect(self):
    """Remove these atoms from the active UI selection."""
    _native.set_selection(self._structure_index, self.indices, "remove", self.frame, self.query or None)
    return self

  def show(self):
    """Make all atoms in this selection visible."""
    return self.set("visible", True)

  def hide(self):
    """Hide all atoms in this selection."""
    return self.set("visible", False)

  def color(self, value):
    """Set color of all atoms in this selection (name, '#RRGGBB', (r,g,b), or None to reset)."""
    return self.set("color", value)

  def show_ribbon(self):
    """Make the ribbon visible for all residues in this selection."""
    return self.set("ribbon_visible", True)

  def hide_ribbon(self):
    """Hide the ribbon for all residues in this selection."""
    return self.set("ribbon_visible", False)

  def ribbon_color(self, value):
    """Set ribbon color for all residues in this selection (name, '#RRGGBB', (r,g,b), or None to reset)."""
    return self.set("ribbon_color", value)

  def style(self, mode, scale=None):
    """Set per-atom visual style override ('inherit', 'ball_and_stick', 'licorice', 'vdw', 'wireframe', 'balls_only', 'forcefield')."""
    self.set("style", mode)
    if scale is not None:
      self.set("style_scale", float(scale))
    return self

  def group(self, name):
    """Wrap the atoms in this selection into a new Atom Tree group and return the AtomGroup handle."""
    path = _native.create_group(self._structure_index, str(name), self.indices, self._read_frame())
    return AtomGroup(self._structure_index, path, frame=self._read_frame())

  def solo(self):
    """Isolate this selection by making its atoms visible and hiding all other atoms in the structure."""
    with batch():
      Structure(self._structure_index).select("all", frame=self.frame).hide()
      self.show()
    return self

  def focus(self):
    """Focus the 3D camera on this selection while keeping current viewing orientation."""
    _native.camera_focus(self._structure_index, self.indices, self._read_frame())
    return self

  def subselect(self, query):
    """Intersect this selection with another VMD-style query on the same structure and frame."""
    other = Structure(self._structure_index).select(query, frame=self.frame)
    return self & other

  def __repr__(self):
    if self.frame == _ALL_FRAMES:
      frame_note = " frame=all"
    elif self.frame >= 0:
      frame_note = " frame=%d" % self.frame
    else:
      frame_note = ""
    if self.query:
      return "<AtomSel '%s': %d atoms%s>" % (self.query, len(self.indices), frame_note)
    return "<AtomSel: %d atoms%s>" % (len(self.indices), frame_note)


class AtomGroup:
  """Live handle to a hierarchical Atom Tree group (folder, chain, residue, building block, etc.)."""

  def __init__(self, structure_index, key, frame=-1):
    self._structure_index = int(structure_index)
    self._key = key
    self.frame = int(frame)

  def _info(self):
    groups = _native.list_groups(self._structure_index, self.frame)
    if isinstance(self._key, int):
      idx = self._key if self._key >= 0 else len(groups) + self._key
      if 0 <= idx < len(groups):
        return groups[idx]
      raise KeyError("Group index %r out of range" % (self._key,))
    key_str = str(self._key)
    for g in groups:
      if g["path"] == key_str:
        return g
    for g in groups:
      if g["name"] == key_str:
        return g
    key_lower = key_str.lower()
    for g in groups:
      if g["path"].lower() == key_lower or g["name"].lower() == key_lower:
        return g
    raise KeyError("Group %r not found" % (self._key,))

  @property
  def name(self):
    return self._info()["name"]

  @name.setter
  def name(self, value):
    info = self._info()
    old_path = info["path"]
    new_name = str(value)
    _native.set_group_prop(self._structure_index, old_path, "name", new_name, self.frame)
    if isinstance(self._key, str):
      parts = old_path.split("/")
      parts[-1] = new_name
      self._key = "/".join(parts)

  @property
  def path(self):
    return self._info()["path"]

  @property
  def depth(self):
    return self._info()["depth"]

  @property
  def kind(self):
    return self._info()["kind"]

  @property
  def indices(self):
    return list(self._info()["atom_indices"])

  @property
  def atoms(self):
    info = self._info()
    return AtomSel(self._structure_index, info["atom_indices"], query="group '%s'" % info["path"], frame=self.frame)

  @property
  def atom_count(self):
    return self._info()["atom_count"]

  @property
  def copy_count(self):
    return self._info()["copy_count"]

  @property
  def formula(self):
    return self._info()["formula"]

  @property
  def mass(self):
    return self._info()["mass"]

  @property
  def charge(self):
    return self._info()["charge"]

  @property
  def visible(self):
    return self._info()["visible"]

  @visible.setter
  def visible(self, value):
    _native.set_group_prop(self._structure_index, self.path, "visible", bool(value), self.frame)

  @property
  def style_override(self):
    return self._info()["style_override"]

  @property
  def style_scale(self):
    return self._info()["style_scale"]

  @style_scale.setter
  def style_scale(self, value):
    _native.set_group_prop(self._structure_index, self.path, "style_scale", float(value), self.frame)

  @property
  def exclude_from_surface(self):
    return bool(self._info().get("exclude_from_surface", False))

  @exclude_from_surface.setter
  def exclude_from_surface(self, value):
    _native.set_group_prop(self._structure_index, self.path, "exclude_from_surface", bool(value), self.frame)

  def style(self, mode=None, scale=None):
    """Get or set this group's visual style override ('inherit', 'ball_and_stick', 'licorice', 'vdw', 'wireframe', 'balls_only', 'forcefield')."""
    if mode is None and scale is None:
      return self._info()["style"]
    p = self.path
    if mode is not None:
      _native.set_group_prop(self._structure_index, p, "style", mode, self.frame)
    if scale is not None:
      _native.set_group_prop(self._structure_index, p, "style_scale", float(scale), self.frame)
    return self

  def color(self, value):
    """Set color of all atoms in this group (name, '#RRGGBB', (r,g,b), or None to reset)."""
    _native.set_group_prop(self._structure_index, self.path, "color", value, self.frame)
    return self

  def ribbon_color(self, value):
    """Set ribbon color for residues in this group (name, '#RRGGBB', (r,g,b), or None to reset)."""
    _native.set_group_prop(self._structure_index, self.path, "ribbon_color", value, self.frame)
    return self

  def show(self):
    """Show this group and all its descendant atoms."""
    _native.set_group_prop(self._structure_index, self.path, "visible", True, self.frame)
    return self

  def hide(self):
    """Hide this group and all its descendant atoms."""
    _native.set_group_prop(self._structure_index, self.path, "visible", False, self.frame)
    return self

  def show_ribbon(self):
    """Show the ribbon for residues in this group."""
    _native.set_group_prop(self._structure_index, self.path, "ribbon_visible", True, self.frame)
    return self

  def hide_ribbon(self):
    """Hide the ribbon for residues in this group."""
    _native.set_group_prop(self._structure_index, self.path, "ribbon_visible", False, self.frame)
    return self

  def solo(self):
    """Show only this group and hide all other atoms in the structure."""
    _native.set_group_prop(self._structure_index, self.path, "solo", True, self.frame)
    return self

  def select(self, mode="replace"):
    """Select all atoms in this group in the active UI selection."""
    return self.atoms.select(mode=mode)

  def focus(self):
    """Focus the 3D camera on this group while keeping current viewing orientation."""
    _native.camera_focus(self._structure_index, self.indices, self.frame)
    return self

  def rename(self, new_name):
    """Rename this group in the Atom Tree."""
    self.name = new_name
    return self

  def ungroup(self):
    """Splice this group's children into its parent and remove the group container."""
    _native.ungroup(self._structure_index, self.path, self.frame)

  def __len__(self):
    return self.atom_count

  def __repr__(self):
    info = self._info()
    parts = []
    if info["formula"]:
      parts.append(info["formula"])
    parts.append("%d atoms" % info["atom_count"])
    if info["style_override"] != "inherit":
      parts.append("style=%s" % info["style_override"])
    return "<AtomGroup '%s' (%s)>" % (info["path"], ", ".join(parts))


class DetectedCBU:
  """An official IZA Composite Building Unit detected in a zeolite structure."""

  def __init__(self, structure_index, info, frame=-1):
    self._structure_index = int(structure_index)
    self.frame = int(frame)
    self.symbol = info["symbol"]
    self.face_symbol = info["face_symbol"]
    self.description = info["description"]
    self.size = int(info["size"])
    self.count = int(info["count"])
    self._atom_indices = list(info["atom_indices"])
    self._occurrences = [list(occ) for occ in info["occurrences"]]

  @property
  def atoms(self):
    return AtomSel(self._structure_index, self._atom_indices, query="cbu %s" % self.symbol, frame=self.frame)

  @property
  def occurrences(self):
    return [AtomSel(self._structure_index, occ, query="cbu %s #%d" % (self.symbol, i + 1), frame=self.frame)
            for i, occ in enumerate(self._occurrences)]

  def select(self, mode="replace"):
    return self.atoms.select(mode=mode)

  def focus(self):
    return self.atoms.focus()

  def __len__(self):
    return self.count

  def __repr__(self):
    fs = (" " + self.face_symbol) if self.face_symbol else ""
    return "<CBU %s%s (%d T-atoms, x%d)>" % (self.symbol, fs, self.size, self.count)


class TileType:
  """Live handle to one natural tile / cage type in a zeolite or ZIF natural tiling."""

  def __init__(self, structure_index, info, signature="", transitivity=None, frame=-1):
    self._structure_index = int(structure_index)
    self.frame = int(frame)
    self.index = int(info["index"])
    self.code = info["code"]
    self.face_symbol = info["face_symbol"]
    self.vertices = int(info["vertices"])
    self.edges = int(info["edges"])
    self.faces = int(info["faces"])
    self.count = int(info["count"])
    self.volume = float(info["volume"])
    self.signature = signature
    self.transitivity = tuple(int(round(v)) for v in transitivity) if transitivity else None
    self._atom_indices = list(info["atom_indices"])
    self._visible = bool(info["visible"])
    self._color = tuple(info["color"])

  @property
  def visible(self):
    return self._visible

  @visible.setter
  def visible(self, value):
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "visible", bool(value), self.frame)
    self._visible = bool(value)

  @property
  def atoms(self):
    label = self.code if self.code else self.face_symbol
    return AtomSel(self._structure_index, self._atom_indices, query="tile %s" % label, frame=self.frame)

  def show(self):
    """Show this tile type's polyhedra in 3D."""
    self.visible = True
    return self

  def hide(self):
    """Hide this tile type's polyhedra in 3D."""
    self.visible = False
    return self

  def solo(self):
    """Show only this tile type's polyhedra and hide all other tile types."""
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "solo", True, self.frame)
    self._visible = True
    return self

  def color(self, value=None):
    """Set this tile type's polyhedron color (name, '#RRGGBB', (r,g,b), or None to reset)."""
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "color", value, self.frame)
    return self

  def select(self, mode="replace"):
    """Select the framework atoms participating in this tile type."""
    return self.atoms.select(mode=mode)

  def focus(self):
    """Focus the 3D camera on the atoms participating in this tile type."""
    return self.atoms.focus()

  def __repr__(self):
    code_str = ("%s " % self.code) if self.code else ""
    return "<TileType[%d] %s%s (x%d, vol=%.1f A^3)>" % (self.index, code_str, self.face_symbol, self.count, self.volume)


class PolyhedronType:
  """Live handle to one coordination polyhedron type (e.g. MOF metal clusters or perovskite BX6 octahedra)."""

  def __init__(self, structure_index, info, frame=-1):
    self._structure_index = int(structure_index)
    self.frame = int(frame)
    self.index = int(info["index"])
    self.label = info["label"]
    self.center_element = info["center_element"]
    self.coordination_number = int(info["coordination_number"])
    self.count = int(info["count"])
    self.volume = float(info["volume"])
    self.bond_length = float(info["bond_length"])
    self._atom_indices = list(info["atom_indices"])
    self._visible = bool(info["visible"])
    self._color = tuple(info["color"])

  @property
  def visible(self):
    return self._visible

  @visible.setter
  def visible(self, value):
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "visible", bool(value), self.frame)
    self._visible = bool(value)

  @property
  def atoms(self):
    return AtomSel(self._structure_index, self._atom_indices, query="polyhedron %s" % self.label, frame=self.frame)

  def show(self):
    self.visible = True
    return self

  def hide(self):
    self.visible = False
    return self

  def solo(self):
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "solo", True, self.frame)
    self._visible = True
    return self

  def color(self, value=None):
    _native.set_polyhedron_type_prop(self._structure_index, self.index, "color", value, self.frame)
    return self

  def select(self, mode="replace"):
    return self.atoms.select(mode=mode)

  def focus(self):
    return self.atoms.focus()

  def __repr__(self):
    return "<PolyhedronType[%d] %s (CN=%d, x%d, vol=%.2f A^3)>" % (
      self.index, self.label, self.coordination_number, self.count, self.volume
    )


class _AllFramesStructureProxy:
  """Proxy returned by `structure.all_frames` that broadcasts property writes across all frames."""

  def __init__(self, index):
    object.__setattr__(self, "index", int(index))

  def _set(self, prop, value):
    _native.set_structure_prop(self.index, prop, value, True)

  @property
  def name(self):
    return Structure(self.index).name

  @name.setter
  def name(self, value):
    self._set("name", str(value))

  @property
  def visible(self):
    return Structure(self.index).visible

  @visible.setter
  def visible(self, value):
    self._set("visible", bool(value))

  @property
  def draw_atoms(self):
    return Structure(self.index).draw_atoms

  @draw_atoms.setter
  def draw_atoms(self, value):
    self._set("draw_atoms", bool(value))

  @property
  def draw_bonds(self):
    return Structure(self.index).draw_bonds

  @draw_bonds.setter
  def draw_bonds(self, value):
    self._set("draw_bonds", bool(value))

  @property
  def draw_ribbon(self):
    return Structure(self.index).draw_ribbon

  @draw_ribbon.setter
  def draw_ribbon(self, value):
    self._set("draw_ribbon", bool(value))

  @property
  def draw_unit_cell(self):
    return Structure(self.index).draw_unit_cell

  @draw_unit_cell.setter
  def draw_unit_cell(self, value):
    self._set("draw_unit_cell", bool(value))

  @property
  def atom_scale(self):
    return Structure(self.index).atom_scale

  @atom_scale.setter
  def atom_scale(self, value):
    self._set("atom_scale", float(value))

  @property
  def bond_scale(self):
    return Structure(self.index).bond_scale

  @bond_scale.setter
  def bond_scale(self, value):
    self._set("bond_scale", float(value))

  @property
  def ribbon_scale(self):
    return Structure(self.index).ribbon_scale

  @ribbon_scale.setter
  def ribbon_scale(self, value):
    self._set("ribbon_scale", float(value))

  @property
  def style(self):
    return Structure(self.index).style

  @style.setter
  def style(self, value):
    self._set("style", str(value))

  @property
  def representation(self):
    return Structure(self.index).representation

  @representation.setter
  def representation(self, value):
    self._set("representation", str(value))

  def select(self, query="all"):
    return Structure(self.index).select(query, frame="all")

  atomselect = select

  @property
  def atoms(self):
    return self.select("all")

  def recompute_bonds(self):
    return _native.recompute_bonds(self.index, True)

  def rebuild_ribbon(self):
    _native.rebuild_ribbon(self.index, True)

  def __repr__(self):
    s = Structure(self.index)
    return "<Structure[%d].all_frames '%s' (%d frames)>" % (self.index, s.name, s.num_frames)


class Structure:
  """Live handle to a structure/movie in the active project."""

  def __init__(self, index=0):
    self.index = int(index)

  def _info(self, frame=-1):
    return _native.get_structure_info(self.index, int(frame))

  def _movie_info(self):
    return _native.get_movie_info(self.index)

  def _set(self, prop, value):
    _native.set_structure_prop(self.index, prop, value)

  @property
  def name(self):
    return self._info()["name"]

  @name.setter
  def name(self, value):
    self._set("name", str(value))

  @property
  def type(self):
    return self._info()["type"]

  @property
  def num_atoms(self):
    return self._info()["num_atoms"]

  @property
  def num_bonds(self):
    return self._info()["num_bonds"]

  @property
  def num_frames(self):
    return self._movie_info()["num_frames"]

  @property
  def frame(self):
    return self._movie_info()["frame"]

  @frame.setter
  def frame(self, value):
    _native.set_movie_frame(self.index, int(value))

  @property
  def visible(self):
    return self._info()["visible"]

  @visible.setter
  def visible(self, value):
    self._set("visible", bool(value))

  @property
  def draw_atoms(self):
    return self._info()["draw_atoms"]

  @draw_atoms.setter
  def draw_atoms(self, value):
    self._set("draw_atoms", bool(value))

  @property
  def draw_bonds(self):
    return self._info()["draw_bonds"]

  @draw_bonds.setter
  def draw_bonds(self, value):
    self._set("draw_bonds", bool(value))

  @property
  def draw_ribbon(self):
    return self._info()["draw_ribbon"]

  @draw_ribbon.setter
  def draw_ribbon(self, value):
    self._set("draw_ribbon", bool(value))

  @property
  def has_ribbon(self):
    return self._info()["has_ribbon"]

  @property
  def material_type(self):
    return self._info()["material_type"]

  @property
  def draw_polyhedra(self):
    return self._info()["draw_polyhedra"]

  @draw_polyhedra.setter
  def draw_polyhedra(self, value):
    self._set("draw_polyhedra", bool(value))

  @property
  def polyhedra_opacity(self):
    return self._info()["polyhedra_opacity"]

  @polyhedra_opacity.setter
  def polyhedra_opacity(self, value):
    self._set("polyhedra_opacity", float(value))

  @property
  def polyhedra_clip(self):
    return self._info()["polyhedra_clip"]

  @polyhedra_clip.setter
  def polyhedra_clip(self, value):
    self._set("polyhedra_clip", bool(value))

  @property
  def polyhedra_edge_strength(self):
    return self._info()["polyhedra_edge_strength"]

  @polyhedra_edge_strength.setter
  def polyhedra_edge_strength(self, value):
    self._set("polyhedra_edge_strength", float(value))

  def show_polyhedra(self):
    self.draw_polyhedra = True
    return self

  def hide_polyhedra(self):
    self.draw_polyhedra = False
    return self

  @property
  def draw_unit_cell(self):
    return self._info()["draw_unit_cell"]

  @draw_unit_cell.setter
  def draw_unit_cell(self, value):
    self._set("draw_unit_cell", bool(value))

  @property
  def atom_scale(self):
    return self._info()["atom_scale"]

  @atom_scale.setter
  def atom_scale(self, value):
    self._set("atom_scale", float(value))

  @property
  def bond_scale(self):
    return self._info()["bond_scale"]

  @bond_scale.setter
  def bond_scale(self, value):
    self._set("bond_scale", float(value))

  @property
  def ribbon_scale(self):
    return self._info()["ribbon_scale"]

  @ribbon_scale.setter
  def ribbon_scale(self, value):
    self._set("ribbon_scale", float(value))

  @property
  def style(self):
    return self._info()["style"]

  @style.setter
  def style(self, value):
    self._set("style", str(value))

  @property
  def representation(self):
    return self._info()["representation"]

  @representation.setter
  def representation(self, value):
    self._set("representation", str(value))

  @property
  def is_periodic(self):
    return self._info()["is_periodic"]

  @property
  def is_fractional(self):
    return self._info()["is_fractional"]

  @property
  def cell(self):
    return Cell(_native.get_cell_info(self.index, -1))

  @property
  def all_frames(self):
    """Broadcast property writes or selections across every frame of this movie."""
    return _AllFramesStructureProxy(self.index)

  def select(self, query="all", frame=-1, all_frames=False):
    """VMD-style atom selection, optionally on a specific 0-based frame or frame='all'."""
    fr = _parse_frame_arg(frame, all_frames=all_frames)
    read_fr = -1 if fr == _ALL_FRAMES else fr
    indices = _native.select_atoms(self.index, str(query), read_fr)
    return AtomSel(self.index, indices, query=query, frame=fr)

  atomselect = select

  @property
  def atoms(self):
    return self.select("all")

  @property
  def selected(self):
    return self.select("selected")

  def groups(self, pattern=None, frame=-1):
    """Return AtomGroup handles for all groups in this structure's Atom Tree (optionally filtered by glob/substring)."""
    raw = _native.list_groups(self.index, int(frame))
    result = []
    pat = None if pattern is None else str(pattern).lower()
    has_glob = pat is not None and any(ch in pat for ch in "*?[")
    for g in raw:
      if pat is not None:
        name_l = g["name"].lower()
        path_l = g["path"].lower()
        if has_glob:
          if not (fnmatch.fnmatchcase(name_l, pat) or fnmatch.fnmatchcase(path_l, pat)):
            continue
        else:
          if pat not in name_l and pat not in path_l:
            continue
      result.append(AtomGroup(self.index, g["path"], frame=int(frame)))
    return result

  def group(self, key, frame=-1):
    """Return a single AtomGroup by name, path ('Chain A/HETATM'), or index."""
    g = AtomGroup(self.index, key, frame=int(frame))
    g._info()
    return g

  def assign_building_blocks(self, scheme="auto", frame=-1):
    """Organize this structure's Atom Tree into building blocks ('auto', 'sbu', 'cbu', 'mof', 'cof', 'perovskite', 'pieces')."""
    ok = _native.assign_building_blocks(self.index, str(scheme), int(frame))
    return self.groups(frame=frame) if ok else []

  def cbus(self, frame=-1):
    """Detect all official IZA Composite Building Units (cages, double rings, chains) in a zeolite structure."""
    raw = _native.detect_cbus(self.index, int(frame))
    return [DetectedCBU(self.index, item, frame=int(frame)) for item in raw]

  def tiles(self, mode="auto", frame=-1):
    """Compute the natural tiling (zeolite/ZIF cages) and return live TileType handles."""
    data = _native.get_tiles(self.index, str(mode), int(frame))
    if data is None:
      return []
    sig = data.get("signature", "")
    trans = data.get("transitivity", None)
    return [TileType(self.index, item, signature=sig, transitivity=trans, frame=int(frame))
            for item in data.get("tile_types", [])]

  def polyhedra(self, mode="auto", frame=-1):
    """Compute metal coordination polyhedra (MOFs / perovskites) and return live PolyhedronType handles."""
    raw = _native.get_polyhedra(self.index, str(mode), int(frame))
    return [PolyhedronType(self.index, item, frame=int(frame)) for item in raw]

  def clear_selection(self):
    _native.set_selection(self.index, [], "clear")

  def recompute_bonds(self):
    return _native.recompute_bonds(self.index)

  def rebuild_ribbon(self):
    _native.rebuild_ribbon(self.index)

  def write(self, path=None, filetype="", selection=None, frame=-1):
    """Write this structure (or an AtomSel subset) to pdb, xyz, cif, or mmcif.

    Relative filenames save to `iraspa.cwd` (defaults to ~/Downloads).
    Pass `path=None` (or omit it) to open a Save dialog.
    """
    indices = selection.indices if isinstance(selection, AtomSel) else None
    fr = selection.frame if (isinstance(selection, AtomSel) and frame < 0) else int(frame)
    target = None if path is None else str(path)
    return _native.write_structure(self.index, target, str(filetype), indices, fr)

  def center(self):
    return self.atoms.center()

  def com(self):
    return self.atoms.com()

  def minmax(self):
    return self.atoms.minmax()

  def __len__(self):
    return self.num_atoms

  def __getitem__(self, idx):
    if isinstance(idx, slice):
      all_indices = list(range(self.num_atoms))
      return AtomSel(self.index, all_indices[idx])
    n = self.num_atoms
    if idx < 0:
      idx += n
    if idx < 0 or idx >= n:
      raise IndexError("Atom index out of range")
    return Atom(self.index, idx)

  def __repr__(self):
    info = self._info()
    return "<Structure[%d] '%s' (%s): %d atoms, %d bonds>" % (
      self.index, info["name"], info["type"], info["num_atoms"], info["num_bonds"]
    )


class Camera:
  """Live handle to the active project's camera and display settings."""

  def _info(self):
    return _native.get_camera_info()

  def _set(self, prop, value):
    _native.set_camera_prop(prop, value)

  @property
  def center(self):
    return Vec3(self._info()["center"])

  @center.setter
  def center(self, value):
    self._set("center", Vec3(value).to_tuple())

  @property
  def distance(self):
    return self._info()["distance"]

  @distance.setter
  def distance(self, value):
    self._set("distance", float(value))

  @property
  def ortho_scale(self):
    return self._info()["ortho_scale"]

  @ortho_scale.setter
  def ortho_scale(self, value):
    self._set("ortho_scale", float(value))

  @property
  def rotation(self):
    return self._info()["rotation"]

  @rotation.setter
  def rotation(self, quat):
    self._set("rotation", tuple(float(x) for x in quat))

  @property
  def projection(self):
    return self._info()["projection"]

  @projection.setter
  def projection(self, value):
    self._set("projection", str(value))

  @property
  def angle_of_view(self):
    return self._info()["angle_of_view"]

  @angle_of_view.setter
  def angle_of_view(self, degrees):
    self._set("angle_of_view", float(degrees))

  @property
  def background(self):
    return self._info()["background"]

  @background.setter
  def background(self, color):
    self._set("background", color)

  @property
  def bounding_box(self):
    return self._info()["bounding_box"]

  @bounding_box.setter
  def bounding_box(self, visible):
    self._set("bounding_box", bool(visible))

  def rotate(self, x=0.0, y=0.0, z=0.0):
    """Incrementally rotate camera by (x, y, z) degrees."""
    _native.camera_rotate(float(x), float(y), float(z))

  def zoom(self, factor):
    """Zoom camera (>1 zooms in, <1 zooms out)."""
    _native.camera_zoom(float(factor))

  def reset(self, direction=""):
    """Reset camera to fit the scene. Optional direction: '+x', '-x', '+y', '-y', '+z', '-z'."""
    _native.camera_reset(str(direction))

  def focus(self, target):
    """Focus the 3D camera on an AtomSel or AtomGroup while preserving viewing orientation."""
    if isinstance(target, AtomGroup):
      return target.focus()
    if isinstance(target, AtomSel):
      return target.focus()
    raise TypeError("camera.focus() expects an AtomSel or AtomGroup")

  def __repr__(self):
    info = self._info()
    return "<Camera %s dist=%.2f center=%s>" % (
      info["projection"], info["distance"], Vec3(info["center"])
    )


class Movie:
  """Live handle to movie frames and playback."""

  @property
  def frame(self):
    return _native.get_project_info()["frame"]

  @frame.setter
  def frame(self, index):
    _native.set_frame(int(index))

  @property
  def num_frames(self):
    return _native.get_project_info()["num_frames"]

  @property
  def fps(self):
    return _native.get_project_info()["fps"]

  @fps.setter
  def fps(self, value):
    _native.set_fps(int(value))

  @property
  def style(self):
    return _native.movie_style()

  @style.setter
  def style(self, mode):
    _native.movie_style(str(mode))

  def play(self, direction="forward"):
    _native.movie_control(str(direction))

  def pause(self):
    _native.movie_control("pause")

  def stop(self):
    _native.movie_control("stop")

  def next(self):
    if self.num_frames > 0:
      self.frame = (self.frame + 1) % self.num_frames

  def prev(self):
    if self.num_frames > 0:
      self.frame = (self.frame - 1) % self.num_frames

  def __len__(self):
    return self.num_frames

  def __repr__(self):
    info = _native.get_project_info()
    return "<Movie frame %d/%d @ %d fps>" % (info["frame"], info["num_frames"], info["fps"])


camera = Camera()
movie = Movie()


def structure(index=0):
  """Return a Structure handle by 0-based index."""
  info = _native.get_project_info()
  n = info["num_structures"]
  idx = int(index)
  if idx < 0:
    idx += n
  if idx < 0 or idx >= n:
    raise IndexError("Structure index %d out of range (count: %d)" % (index, n))
  return Structure(idx)


def select(query="all", struct=None, frame=-1, all_frames=False):
  """VMD-style selection on the active structure (or a specific Structure/frame or frame='all')."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.select(query, frame=frame, all_frames=all_frames)


atomselect = select


def groups(pattern=None, struct=None, frame=-1):
  """List Atom Tree groups on the active structure (optionally filtered by name/path glob or substring)."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.groups(pattern=pattern, frame=frame)


def group(key, struct=None, frame=-1):
  """Look up an Atom Tree group by name, path ('Chain A/HETATM'), or index on the active structure."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.group(key, frame=frame)


def assign_building_blocks(scheme="auto", struct=None, frame=-1):
  """Auto-group the active structure into building blocks ('auto', 'sbu', 'cbu', 'mof', 'cof', 'perovskite', 'pieces')."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.assign_building_blocks(scheme=scheme, frame=frame)


def cbus(struct=None, frame=-1):
  """Detect all official IZA Composite Building Units (CBUs) in the active zeolite structure."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.cbus(frame=frame)


def tiles(mode="auto", struct=None, frame=-1):
  """Compute natural tiling cages/tiles on the active zeolite or ZIF structure and return live TileType handles."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.tiles(mode=mode, frame=frame)


def polyhedra(mode="auto", struct=None, frame=-1):
  """Compute metal coordination polyhedra on the active MOF or perovskite structure and return live PolyhedronType handles."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.polyhedra(mode=mode, frame=frame)


def choose_folder(prompt="Choose"):
  """Open a native macOS folder picker to grant sandbox access and set `iraspa.cwd`."""
  return _native.choose_folder(str(prompt))


def chdir(path=None):
  """Change `iraspa.cwd` for relative paths (or open a folder picker if path is None)."""
  if path is None:
    return choose_folder()
  return _native.set_cwd(str(path))


def save_panel(default_name="output", allowed_types=None):
  """Open a native macOS Save dialog (grants sandbox write access) and return the path or None."""
  exts = list(allowed_types) if allowed_types is not None else None
  return _native.save_panel(str(default_name), exts)


def open_panel(allowed_types=None):
  """Open a native macOS Open dialog (grants sandbox read access) and return the path or None."""
  exts = list(allowed_types) if allowed_types is not None else None
  return _native.open_panel(exts)


def load(path=None, filetype=""):
  """Load a PDB, XYZ, CIF, or mmCIF file (relative to `iraspa.cwd`, or Open dialog if path is None)."""
  target = None if path is None else str(path)
  molid = _native.load_structure(target, str(filetype))
  if molid is None:
    return None
  return Structure(molid)


def write(path=None, struct=None, filetype="", selection=None, frame=-1):
  """Write a structure (or AtomSel) to PDB, XYZ, CIF, or mmCIF (defaults to `iraspa.cwd`, or Save dialog if path is None)."""
  target = struct if isinstance(struct, Structure) else _get_active_structure()
  if target is None:
    raise RuntimeError("No active structure in the current project")
  return target.write(path, filetype=filetype, selection=selection, frame=frame)


def delete(struct):
  """Remove a structure/movie from the active project."""
  idx = struct.index if isinstance(struct, Structure) else int(struct)
  _native.delete_structure(idx)


def render(path=None, width=0, height=0, raytrace=False, samples=0, bounces=0):
  """Render the current scene to PNG/JPEG/TIFF (relative names save to ~/Downloads; None opens Save dialog)."""
  target = None if path is None else str(path)
  return _native.render_picture(target, int(width), int(height), bool(raytrace), int(samples), int(bounces))


def measure_bond(a1, a2, struct=None, frame=-1):
  """Measure distance (Angstroms) between two atom indices."""
  s = struct if isinstance(struct, Structure) else _get_active_structure()
  if s is None:
    raise RuntimeError("No active structure")
  return _native.measure_geometry("bond", [s.index, s.index], [int(a1), int(a2)], int(frame))


def measure_angle(a1, a2, a3, struct=None, frame=-1):
  """Measure angle a1-a2-a3 (degrees)."""
  s = struct if isinstance(struct, Structure) else _get_active_structure()
  if s is None:
    raise RuntimeError("No active structure")
  return _native.measure_geometry("angle", [s.index, s.index, s.index], [int(a1), int(a2), int(a3)], int(frame))


def measure_dihedral(a1, a2, a3, a4, struct=None, frame=-1):
  """Measure signed IUPAC dihedral a1-a2-a3-a4 (degrees)."""
  s = struct if isinstance(struct, Structure) else _get_active_structure()
  if s is None:
    raise RuntimeError("No active structure")
  return _native.measure_geometry("dihedral", [s.index, s.index, s.index, s.index], [int(a1), int(a2), int(a3), int(a4)], int(frame))


def play(direction="forward"):
  movie.play(direction)


def pause():
  movie.pause()


def stop():
  movie.stop()


def run(path=None, namespace=None):
  """Execute a Python script file with live iRASPA updates (opens file picker if path is None)."""
  if path is None:
    resolved = open_panel(["py"])
    if resolved is None:
      return None
  else:
    resolved = _native.resolve_path(str(path))
  with open(resolved, "r", encoding="utf-8") as handle:
    source = handle.read()
  if namespace is not None:
    ns = namespace
  else:
    mod = sys.modules[__name__]
    ns = {
      "__name__": "__main__",
      "__file__": resolved,
      "iraspa": mod,
      "select": select,
      "atomselect": atomselect,
      "groups": groups,
      "group": group,
      "cbus": cbus,
      "tiles": tiles,
      "polyhedra": polyhedra,
      "assign_building_blocks": assign_building_blocks,
      "camera": camera,
      "movie": movie,
    }
    try:
      import vmd as _vmd_mod
      ns["vmd"] = _vmd_mod
    except Exception:
      pass
  code = compile(source, resolved, "exec")
  exec(code, ns)
  update(redraw=True)
  return ns


def _get_active_structure():
  info = _native.get_project_info()
  idx = info["active_index"]
  if idx < 0:
    return None
  return Structure(idx)


def help():
  """Print a quick-reference guide to the iRASPA Python console."""
  print(
    """iRASPA Python Interface (VMD-style / VMD-compatible)
----------------------------------------
VMD Compatibility Shim:
  from vmd import atomsel, molecule, animate, display, trans, label, render
  sel = atomsel("protein and name CA", molid=0, frame=0)
  sel.rmsd(atomsel("protein and name CA", molid=0, frame=10))
  sel.hbonds(3.5, 30) / sel.sasa(1.4) / sel.rmsf()
  label.add("Bonds", [0, 0], [0, 1]); label.getvalues("Bonds", 0)
  render.snapshot("view.png") / render.raytrace("pt.png", samples=64)
  render.snapshot()                    (omit filename for macOS Save dialog)
  molecule.load("pdb", "dna.pdb") / molecule.write(0, "pdb", "out.pdb")

Sandbox-Safe File Paths:
  Relative names ("view.png") save to iraspa.cwd (defaults to ~/Downloads)
  iraspa.choose_folder()               Pick any folder to grant read/write access
  iraspa.cwd / iraspa.downloads / iraspa.tempdir
  iraspa.save_panel() / iraspa.open_panel()

Structures, Movies & I/O:
  iraspa.active / iraspa.structures    Active Structure & list of all structures
  iraspa.load(path) / iraspa.write(p)  Load/write PDB, XYZ, CIF, mmCIF
  iraspa.frame = 10 / iraspa.num_frames / iraspa.fps / iraspa.play() / pause()

VMD Selection Language:
  sel = select("protein and hydrophobic and resid 1 to 20")
  sel = select("exwithin 4.0 of (acidic or basic)")
  sel = select("x*x + y*y < 25 and not hydrogen")
  sel = select("name =~ 'C[AB]' and same fragment as resid 1")
  Keywords: all, none, selected, visible, hidden, protein, dna, rna,
    nucleic, purine, pyrimidine, base, sugar, polymer, backbone, sidechain,
    helix, sheet, coil, acidic, basic, charged, neutral, polar, hydrophobic,
    aromatic, aliphatic, cyclic, acyclic, small, medium, large, ligand,
    water, solvent, ions, lipid, hydrogen, heavy, name, type, element,
    atomicnumber, resname, resid, residue, chain, segname, altloc, insertion,
    fragment, numbonds, phi, psi, index, serial, x/y/z, charge, occupancy,
    bfactor, beta, radius, mass, within/exwithin/pbwithin <d> of <sel>,
    withinbonds <n> of <sel>, bonded to <sel>,
    same residue/chain/resname/fragment as <sel>,
    group '<name/glob>', style <mode>,
    arithmetic (+ - * / sqr sqrt abs sin cos exp log), regex (=~)

Atom Tree Groups & Per-Group Styles:
  groups() / groups("H2O*") / group("HETATM") / group("Chain A/HETATM")
  g.style("licorice"|"vdw"|"ball_and_stick"|"wireframe"|"balls_only"|"forcefield"|"inherit")
  g.color("orange") / g.ribbon_color("teal") / g.show()/hide() / g.solo()
  g.focus() / g.select() / g.rename("Ligand") / g.ungroup()
  g.formula / g.mass / g.charge / g.atom_count / g.atoms
  sel.style("vdw") / sel.group("Active Site") / sel.solo() / sel.focus()
  camera.focus(sel) / camera.focus(group("HETATM"))

Zeolite / MOF Building Blocks, CBUs, Natural Tilings & Polyhedra:
  assign_building_blocks("auto"|"sbu"|"cbu"|"mof"|"cof"|"perovskite"|"pieces")
  cbus()                               Detect all official IZA zeolite CBUs
  tiles()                              Zeolite/ZIF natural tiling cages (TileType)
  polyhedra()                          MOF/perovskite coordination polyhedra
  t = tiles()[0]; t.color("teal").solo() / t.show()/hide() / t.focus() / t.atoms
  s.draw_polyhedra / s.polyhedra_opacity / s.polyhedra_clip / s.show_polyhedra()

Running Scripts & Undo:
  Drag & drop any .py file directly onto the console (or right-click -> Run Script...)
  iraspa.run("script.py") / iraspa.run()   Run a Python script file
  Edits made from the console or dropped scripts support Cmd-Z / Shift-Cmd-Z Undo

Analysis & Live Editing:
  sel.get(attr) / sel.set(attr, val) / sel.color("orange") / sel.show()/hide()
  sel.ribbon_color("orange") / sel.show_ribbon() / sel.hide_ribbon()
  sel.moveby(v) / sel.move(mat4) / sel.rotate(deg, axis=(0,1,0))
  sel.center() / sel.com() / sel.minmax() / sel.contacts(4.0)
  sel.rmsd(other) / sel.rmsf() / sel.hbonds() / sel.sasa()
  sel.fit(ref) / sel.align(ref, apply_to=s.atoms)
  iraspa.measure_bond(i, j) / measure_angle(i, j, k) / measure_dihedral(i,j,k,l)
  iraspa.render("out.png", width=1200, height=800, raytrace=False)
  with iraspa.batch(): ...             Coalesce edits into one GPU upload
  with iraspa.all_frames(): ...        Apply style/color/visibility to all frames
  select("helix", frame="all").ribbon_color("orange") / s.all_frames.style = "fancy"
  iraspa.update()                      Pump live Metal redraw inside a loop
"""
  )


class _IRASPAModule(type(sys)):
  @property
  def active(self):
    return _get_active_structure()

  @property
  def top(self):
    return _get_active_structure()

  @property
  def structures(self):
    n = _native.get_project_info()["num_structures"]
    return [Structure(i) for i in range(n)]

  @property
  def project_name(self):
    return _native.get_project_info()["name"]

  @property
  def frame(self):
    return movie.frame

  @frame.setter
  def frame(self, value):
    movie.frame = value

  @property
  def num_frames(self):
    return movie.num_frames

  @property
  def fps(self):
    return movie.fps

  @fps.setter
  def fps(self, value):
    movie.fps = value

  @property
  def cwd(self):
    return _native.get_paths()["cwd"]

  @cwd.setter
  def cwd(self, value):
    _native.set_cwd(str(value))

  @property
  def downloads(self):
    return _native.get_paths()["downloads"]

  @property
  def tempdir(self):
    return _native.get_paths()["tempdir"]

  @property
  def sandboxed(self):
    return _native.get_paths()["sandboxed"]


_module = sys.modules[__name__]
_module.__class__ = _IRASPAModule
