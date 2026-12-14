"""VMD-compatible `label` module for bond/angle/dihedral measurements & trajectory series."""

import _iraspa_native as _native

BONDS = "Bonds"
ANGLES = "Angles"
DIHEDRALS = "Dihedrals"

_labels = {
  BONDS: [],
  ANGLES: [],
  DIHEDRALS: [],
}


def _normalize_category(category):
  key = str(category).strip().lower()
  if key in ("bond", "bonds", "distance"):
    return BONDS
  if key in ("angle", "angles"):
    return ANGLES
  if key in ("dihedral", "dihedrals"):
    return DIHEDRALS
  raise ValueError("Unsupported label category %r (use 'Bonds', 'Angles', or 'Dihedrals')" % (category,))


def add(category, molids, atomids):
  """Register a Bonds (2 atoms), Angles (3 atoms), or Dihedrals (4 atoms) measurement label."""
  cat = _normalize_category(category)
  mols = [int(m) for m in molids]
  atoms = [int(a) for a in atomids]
  val = _native.measure_geometry(cat.lower(), mols, atoms, -1)
  entry = {"molid": tuple(mols), "atomid": tuple(atoms), "value": val}
  _labels[cat].append(entry)
  return len(_labels[cat]) - 1


def listall(category):
  """Return all registered labels in a category with their current-frame values."""
  cat = _normalize_category(category)
  out = []
  for entry in _labels[cat]:
    val = _native.measure_geometry(cat.lower(), list(entry["molid"]), list(entry["atomid"]), -1)
    entry["value"] = val
    out.append({"molid": entry["molid"], "atomid": entry["atomid"], "value": val})
  return out


def delete(category, index=None):
  """Delete a label by index, or all labels in the category when index is None."""
  cat = _normalize_category(category)
  if index is None:
    _labels[cat].clear()
  else:
    del _labels[cat][int(index)]


def getvalues(category, index, first=0, last=-1, step=1):
  """Compute the trajectory time series of a registered label across movie frames."""
  cat = _normalize_category(category)
  entry = _labels[cat][int(index)]
  return _native.measure_series(
    cat.lower(), list(entry["molid"]), list(entry["atomid"]), int(first), int(last), int(step)
  )


def measure_bond(molid, a1, a2, frame=-1):
  """Measure distance (Angstroms) between two atom indices."""
  m = int(molid)
  return _native.measure_geometry("bond", [m, m], [int(a1), int(a2)], int(frame))


def measure_angle(molid, a1, a2, a3, frame=-1):
  """Measure angle a1-a2-a3 (degrees)."""
  m = int(molid)
  return _native.measure_geometry("angle", [m, m, m], [int(a1), int(a2), int(a3)], int(frame))


def measure_dihedral(molid, a1, a2, a3, a4, frame=-1):
  """Measure signed dihedral a1-a2-a3-a4 (degrees)."""
  m = int(molid)
  return _native.measure_geometry("dihedral", [m, m, m, m], [int(a1), int(a2), int(a3), int(a4)], int(frame))
