"""VMD-compatible 4x4 affine transformation matrix helpers (`vmd.trans`)."""

import math


def identity():
  """Return 4x4 identity matrix."""
  return (
    (1.0, 0.0, 0.0, 0.0),
    (0.0, 1.0, 0.0, 0.0),
    (0.0, 0.0, 1.0, 0.0),
    (0.0, 0.0, 0.0, 1.0),
  )


def offset(vec):
  """Return 4x4 translation matrix for (dx, dy, dz)."""
  dx, dy, dz = float(vec[0]), float(vec[1]), float(vec[2])
  return (
    (1.0, 0.0, 0.0, dx),
    (0.0, 1.0, 0.0, dy),
    (0.0, 0.0, 1.0, dz),
    (0.0, 0.0, 0.0, 1.0),
  )


def scale(factor):
  """Return 4x4 uniform or (sx, sy, sz) scaling matrix."""
  if isinstance(factor, (tuple, list)):
    sx, sy, sz = float(factor[0]), float(factor[1]), float(factor[2])
  else:
    sx = sy = sz = float(factor)
  return (
    (sx, 0.0, 0.0, 0.0),
    (0.0, sy, 0.0, 0.0),
    (0.0, 0.0, sz, 0.0),
    (0.0, 0.0, 0.0, 1.0),
  )


def axis(axis_vec, angle, rad=False):
  """Return 4x4 rotation matrix around axis_vec through origin (angle in degrees unless rad=True)."""
  if isinstance(axis_vec, str):
    key = axis_vec.strip().lower()
    if key == "x":
      ax, ay, az = 1.0, 0.0, 0.0
    elif key == "y":
      ax, ay, az = 0.0, 1.0, 0.0
    elif key == "z":
      ax, ay, az = 0.0, 0.0, 1.0
    else:
      raise ValueError("Axis string must be 'x', 'y', or 'z'")
  else:
    ax, ay, az = float(axis_vec[0]), float(axis_vec[1]), float(axis_vec[2])

  norm = math.sqrt(ax * ax + ay * ay + az * az)
  if norm < 1e-12:
    raise ValueError("Rotation axis must be non-zero")
  ux, uy, uz = ax / norm, ay / norm, az / norm

  theta = float(angle) if rad else math.radians(float(angle))
  c = math.cos(theta)
  s = math.sin(theta)
  t = 1.0 - c

  return (
    (t * ux * ux + c,      t * ux * uy - s * uz, t * ux * uz + s * uy, 0.0),
    (t * ux * uy + s * uz, t * uy * uy + c,      t * uy * uz - s * ux, 0.0),
    (t * ux * uz - s * uy, t * uy * uz + s * ux, t * uz * uz + c,      0.0),
    (0.0,                  0.0,                  0.0,                  1.0),
  )


def mult(*matrices):
  """Multiply one or more 4x4 matrices left-to-right: mult(A, B) = A @ B."""
  if not matrices:
    return identity()
  res = matrices[0]
  for m in matrices[1:]:
    out = []
    for r in range(4):
      row = []
      for c in range(4):
        row.append(
          res[r][0] * m[0][c]
          + res[r][1] * m[1][c]
          + res[r][2] * m[2][c]
          + res[r][3] * m[3][c]
        )
      out.append(tuple(row))
    res = tuple(out)
  return res


def about(center, angle, axis_vec="z", rad=False):
  """Return 4x4 rotation matrix around axis_vec passing through center."""
  cx, cy, cz = float(center[0]), float(center[1]), float(center[2])
  t_to_origin = offset((-cx, -cy, -cz))
  rot = axis(axis_vec, angle, rad=rad)
  t_back = offset((cx, cy, cz))
  return mult(t_back, rot, t_to_origin)


def point(matrix, p):
  """Transform a 3D point (x, y, z) by a 4x4 affine matrix."""
  x, y, z = float(p[0]), float(p[1]), float(p[2])
  return (
    matrix[0][0] * x + matrix[0][1] * y + matrix[0][2] * z + matrix[0][3],
    matrix[1][0] * x + matrix[1][1] * y + matrix[1][2] * z + matrix[1][3],
    matrix[2][0] * x + matrix[2][1] * y + matrix[2][2] * z + matrix[2][3],
  )


def vec(matrix, v):
  """Transform a 3D direction vector (dx, dy, dz) by the upper-left 3x3 of matrix."""
  x, y, z = float(v[0]), float(v[1]), float(v[2])
  return (
    matrix[0][0] * x + matrix[0][1] * y + matrix[0][2] * z,
    matrix[1][0] * x + matrix[1][1] * y + matrix[1][2] * z,
    matrix[2][0] * x + matrix[2][1] * y + matrix[2][2] * z,
  )


def bond(p1, p2):
  """Distance in Angstroms between two 3D points."""
  dx = float(p2[0]) - float(p1[0])
  dy = float(p2[1]) - float(p1[1])
  dz = float(p2[2]) - float(p1[2])
  return math.sqrt(dx * dx + dy * dy + dz * dz)


def angle(p1, p2, p3):
  """Angle p1-p2-p3 in degrees."""
  v1x, v1y, v1z = float(p1[0]) - float(p2[0]), float(p1[1]) - float(p2[1]), float(p1[2]) - float(p2[2])
  v2x, v2y, v2z = float(p3[0]) - float(p2[0]), float(p3[1]) - float(p2[1]), float(p3[2]) - float(p2[2])
  d1 = math.sqrt(v1x * v1x + v1y * v1y + v1z * v1z)
  d2 = math.sqrt(v2x * v2x + v2y * v2y + v2z * v2z)
  if d1 * d2 < 1e-12:
    return 0.0
  cos_t = max(-1.0, min(1.0, (v1x * v2x + v1y * v2y + v1z * v2z) / (d1 * d2)))
  return math.degrees(math.acos(cos_t))


def dihedral(p1, p2, p3, p4):
  """Signed IUPAC dihedral angle p1-p2-p3-p4 in degrees [-180, 180]."""
  b0 = (float(p1[0]) - float(p2[0]), float(p1[1]) - float(p2[1]), float(p1[2]) - float(p2[2]))
  b1 = (float(p3[0]) - float(p2[0]), float(p3[1]) - float(p2[1]), float(p3[2]) - float(p2[2]))
  b2 = (float(p4[0]) - float(p3[0]), float(p4[1]) - float(p3[1]), float(p4[2]) - float(p3[2]))
  b1_len = math.sqrt(b1[0] * b1[0] + b1[1] * b1[1] + b1[2] * b1[2])
  if b1_len < 1e-12:
    return 0.0
  bh = (b1[0] / b1_len, b1[1] / b1_len, b1[2] / b1_len)
  d0 = b0[0] * bh[0] + b0[1] * bh[1] + b0[2] * bh[2]
  d2 = b2[0] * bh[0] + b2[1] * bh[1] + b2[2] * bh[2]
  v = (b0[0] - d0 * bh[0], b0[1] - d0 * bh[1], b0[2] - d0 * bh[2])
  w = (b2[0] - d2 * bh[0], b2[1] - d2 * bh[1], b2[2] - d2 * bh[2])
  x = v[0] * w[0] + v[1] * w[1] + v[2] * w[2]
  cx = bh[1] * v[2] - bh[2] * v[1]
  cy = bh[2] * v[0] - bh[0] * v[2]
  cz = bh[0] * v[1] - bh[1] * v[0]
  y = cx * w[0] + cy * w[1] + cz * w[2]
  return math.degrees(math.atan2(y, x))
