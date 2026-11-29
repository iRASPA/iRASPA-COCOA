"""Painter's-algorithm render of a dumped well-surface mesh (9 float4 per triangle, fractional coords),
orthographic along a chosen axis, to compare directly against app screenshots."""
import numpy as np
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.collections import PolyCollection
import sys

name = sys.argv[1] if len(sys.argv) > 1 else "nitrogen_128"
axis = int(sys.argv[2]) if len(sys.argv) > 2 else 1   # view down y = straight channels

import os

raw = np.fromfile(f"/tmp/mfi_mesh_{name}.bin", dtype=np.float32).reshape(-1, 3, 3, 4)
tri_frac = raw[:, :, 0, :3]                       # (T, 3 verts, xyz) fractional
is_filament = np.zeros(len(tri_frac), dtype=bool)
filament_path = f"/tmp/mfi_filament_{name}.bin"
if os.path.exists(filament_path):
    fil = np.fromfile(filament_path, dtype=np.float32).reshape(-1, 3, 3, 4)[:, :, 0, :3]
    is_filament = np.concatenate([is_filament, np.ones(len(fil), dtype=bool)])
    tri_frac = np.concatenate([tri_frac, fil])
cell = np.diag([20.022, 19.899, 13.383])

# 2x2 periodic tiling in the two in-plane axes so boundary tubes look like the app render
h, v = [(1, 2), (0, 2), (0, 1)][axis]
tiles = []
for i in (0, 1):
    for j in (0, 1):
        shifted = tri_frac.copy()
        shifted[:, :, h] += i
        shifted[:, :, v] += j
        tiles.append(shifted)
is_filament = np.tile(is_filament, 4)
tri_frac = np.concatenate(tiles)
tri = tri_frac @ cell

# face normals for shading, depth for painter's sort
e1 = tri[:, 1] - tri[:, 0]
e2 = tri[:, 2] - tri[:, 0]
n = np.cross(e1, e2)
norm = np.linalg.norm(n, axis=1, keepdims=True)
keep = norm[:, 0] > 1e-12
tri, n, norm, is_filament = tri[keep], n[keep], norm[keep], is_filament[keep]
n = n / norm

light = np.array([0.3, 0.8, 0.5]) if axis != 1 else np.array([0.3, 0.8, 0.5])
light = light / np.linalg.norm(light)
lambert = n @ light
front = lambert >= 0
shade = np.where(front, 0.35 + 0.6 * np.abs(lambert), 0.10 + 0.25 * np.abs(lambert))  # backfaces dark

depth = tri[:, :, axis].mean(axis=1)
order = np.argsort(depth)   # far to near along +axis (camera looks along -axis from +infinity)

polys = tri[order][:, :, [h, v]]
colors = plt.cm.gray(shade[order])
# the merged-well filament tube in orange, shaded by the same lambert term
fil = is_filament[order]
colors[fil] = plt.cm.Oranges(0.3 + 0.5 * (1.0 - shade[order][fil]))

fig, ax = plt.subplots(figsize=(11, 11))
pc = PolyCollection(polys, facecolors=colors, edgecolors="none", antialiaseds=False)
ax.add_collection(pc)
ax.set_xlim(polys[:, :, 0].min(), polys[:, :, 0].max())
ax.set_ylim(polys[:, :, 1].min(), polys[:, :, 1].max())
ax.set_aspect("equal")
ax.set_title(f"{name} — view down {'xyz'[axis]}")
out = f"/tmp/mfi_render_{name}_axis{axis}.png"
fig.savefig(out, dpi=110, bbox_inches="tight")
print(out)
