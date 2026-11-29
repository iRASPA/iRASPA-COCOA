"""Cross-sections of the MFI well-surface mesh, to locate the 'flaps' in the zigzag channels.

The mesh dump is 9 float4 per triangle (position, normal, pad) x 3 vertices, fractional coordinates.
The zigzag channels run in the xz-plane near y = 0.25 and y = 0.75; the straight channels along y.
"""
import numpy as np
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import sys

name = sys.argv[1] if len(sys.argv) > 1 else "helium_128"
raw = np.fromfile(f"/tmp/mfi_mesh_{name}.bin", dtype=np.float32).reshape(-1, 3, 3, 4)
positions = raw[:, :, 0, :3].reshape(-1, 3)          # (3T, 3) fractional
normals = raw[:, :, 1, :3].reshape(-1, 3)

cell = np.diag([20.022, 19.899, 13.383])
cart = positions @ cell

fig, axes = plt.subplots(2, 3, figsize=(18, 10))
slabs = [
    ("zigzag plane y=0.25", 1, 0.25, 0, 2),
    ("zigzag plane y=0.75", 1, 0.75, 0, 2),
    ("straight channel x=0.5 (yz)", 0, 0.50, 1, 2),
    ("straight channel z=0.0 (xy)", 2, 0.00, 0, 1),
    ("mid slab z=0.25 (xy)", 2, 0.25, 0, 1),
    ("mid slab y=0.5 (xz)", 1, 0.50, 0, 2),
]
for ax, (title, axis, level, h, v) in zip(axes.flat, slabs):
    frac = positions[:, axis]
    d = np.abs(frac - level)
    d = np.minimum(d, 1.0 - d)
    mask = d < 0.015
    pts = cart[mask]
    ny = np.abs(normals[mask, 1])
    sc = ax.scatter(pts[:, h], pts[:, v], s=0.6, c=ny, cmap="coolwarm", vmin=0, vmax=1)
    ax.set_title(f"{title} ({mask.sum()} vertices)")
    ax.set_aspect("equal")
    ax.set_xlabel("xyz"[h] + " (Å)")
    ax.set_ylabel("xyz"[v] + " (Å)")
fig.colorbar(sc, ax=axes.flat[-1], label="|n·ŷ|")
fig.suptitle(f"MFI well surface sections — {name}")
fig.tight_layout()
out = f"/tmp/mfi_sections_{name}.png"
fig.savefig(out, dpi=110)
print(out)
