"""Edge-on closeups of suspected flap regions in the MFI well-surface mesh."""
import numpy as np
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import sys

name = sys.argv[1] if len(sys.argv) > 1 else "helium_128"
raw = np.fromfile(f"/tmp/mfi_mesh_{name}.bin", dtype=np.float32).reshape(-1, 3, 3, 4)
positions = raw[:, :, 0, :3].reshape(-1, 3)
normals = raw[:, :, 1, :3].reshape(-1, 3)
cell = np.diag([20.022, 19.899, 13.383])
cart = positions @ cell

fig, axes = plt.subplots(1, 3, figsize=(18, 6))

# 1: helium spike (4.0, 12.5) seen in an x-slab: plot (y, z)
d = np.abs(cart[:, 0] - 4.0)
mask = d < 0.25
ax = axes[0]
sc = ax.scatter(cart[mask, 1], cart[mask, 2], s=1.5, c=np.abs(normals[mask, 0]), cmap="coolwarm", vmin=0, vmax=1)
ax.set_title(f"x = 4.0 slab, color |n.x| ({mask.sum()})")
ax.set_xlabel("y")
ax.set_ylabel("z")
ax.set_aspect("equal")

# 2: nitrogen red patch (12.0, 10.5) at y=0.25: z-slab, plot (x, y)
d = np.abs(cart[:, 2] - 10.5)
mask = (d < 0.25) & (np.abs(cart[:, 1] - 4.97) < 3.0)
ax = axes[1]
sc = ax.scatter(cart[mask, 0], cart[mask, 1], s=1.5, c=np.abs(normals[mask, 1]), cmap="coolwarm", vmin=0, vmax=1)
ax.set_title(f"z = 10.5 slab near y=5, color |n.y| ({mask.sum()})")
ax.set_xlabel("x")
ax.set_ylabel("y")
ax.set_aspect("equal")

# 3: same patch, x-slab at 12.0, plot (y, z)
d = np.abs(cart[:, 0] - 12.0)
mask = (d < 0.25) & (np.abs(cart[:, 1] - 4.97) < 3.0)
ax = axes[2]
sc = ax.scatter(cart[mask, 1], cart[mask, 2], s=1.5, c=np.abs(normals[mask, 1]), cmap="coolwarm", vmin=0, vmax=1)
ax.set_title(f"x = 12.0 slab near y=5, color |n.y| ({mask.sum()})")
ax.set_xlabel("y")
ax.set_ylabel("z")
ax.set_aspect("equal")

fig.colorbar(sc, ax=axes[-1])
fig.suptitle(f"flap closeups — {name}")
fig.tight_layout()
out = f"/tmp/mfi_flap_closeup_{name}.png"
fig.savefig(out, dpi=110)
print(out)
