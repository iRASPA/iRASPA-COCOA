"""Replica of cellular3D() from RenderKit/RenderObjects/Shaders/CellularNoise.metal, used to see
what the atom-selection Worley pattern looks like on a sphere imposter and whether the fmod/mod
difference is visible at the frequencies iRASPA actually uses."""

import numpy as np


def mod289(x):
    return x - np.floor(x * (1.0 / 289.0)) * 289.0


def permute(x):
    return mod289(((x * 34.0) + 1.0) * x)


K = 0.142857142857
Ko = 0.428571428571
K2 = 0.020408163265306
Kz = 0.166666666667
Kzo = 0.416666666667


def cellular3D(P, jitter, wrap):
    """P has shape (..., 3). 'wrap' is fmod (as shipped) or mod289-style floored mod (GLSL)."""
    Pi = wrap(np.floor(P))
    Pf = P - np.floor(P) - 0.5

    off = np.array([1.0, 0.0, -1.0])
    Pfx = Pf[..., 0:1] + off
    Pfy = Pf[..., 1:2] + off
    Pfz = Pf[..., 2:3] + off

    p = permute(Pi[..., 0:1] + np.array([-1.0, 0.0, 1.0]))
    p1 = permute(p + Pi[..., 1:2] - 1.0)
    p2 = permute(p + Pi[..., 1:2])
    p3 = permute(p + Pi[..., 1:2] + 1.0)

    d = []
    for prow, dy_src in ((p1, 0), (p2, 1), (p3, 2)):
        for zoff, dz_src in ((-1.0, 0), (0.0, 1), (1.0, 2)):
            pp = permute(prow + Pi[..., 2:3] + zoff)
            ox = (pp * K) - np.floor(pp * K) - Ko
            oy = wrap7(np.floor(pp * K)) * K - Ko
            oz = np.floor(pp * K2) * Kz - Kzo
            dx = Pfx + jitter * ox
            dy = Pfy[..., dy_src:dy_src + 1] + jitter * oy
            dz = Pfz[..., dz_src:dz_src + 1] + jitter * oz
            d.append(dx * dx + dy * dy + dz * dz)

    stacked = np.concatenate(d, axis=-1)
    stacked = np.sort(stacked, axis=-1)
    return np.sqrt(stacked[..., 0]), np.sqrt(stacked[..., 1])


def wrap7(x):
    return np.fmod(x, 7.0)


def fmod289(x):
    return np.fmod(x, 289.0)


def floored289(x):
    return x - np.floor(x / 289.0) * 289.0


def hemisphere(resolution=400):
    axis = np.linspace(-1.0, 1.0, resolution)
    x, y = np.meshgrid(axis, axis)
    zz = 1.0 - x * x - y * y
    inside = zz > 0.0
    z = np.sqrt(np.maximum(zz, 0.0))
    return np.stack([x, y, z], axis=-1), inside


def selection_brightness(frequency, jitter, wrap, rotation=None, resolution=400):
    N, inside = hemisphere(resolution)
    t1 = N if rotation is None else N @ rotation.T
    P = frequency * np.stack([t1[..., 0], t1[..., 2], t1[..., 1]], axis=-1)
    F1, F2 = cellular3D(P, jitter, wrap)
    n = F2 - F1
    return np.where(inside, n, np.nan)


def rotation_matrix(axis, angle):
    axis = axis / np.linalg.norm(axis)
    c, s = np.cos(angle), np.sin(angle)
    K = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) * c + s * K + (1 - c) * np.outer(axis, axis)


if __name__ == "__main__":
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    jitters = [1.0, 0.0]
    wraps = [("fmod (shipped)", fmod289), ("mod (GLSL)", floored289)]

    fig, axes = plt.subplots(len(jitters), len(wraps) + 1, figsize=(13, 8))
    for row, jitter in enumerate(jitters):
        for col, (label, wrap) in enumerate(wraps):
            n = selection_brightness(2.0, jitter, wrap)
            axes[row][col].imshow(n, cmap="gray", vmin=0.0, vmax=1.0, origin="lower")
            axes[row][col].set_title(f"{label}\nfreq 2, jitter {jitter}", fontsize=9)
            axes[row][col].axis("off")
        rot = rotation_matrix(np.array([0.3, 1.0, 0.2]), 0.7)
        n = selection_brightness(2.0, jitter, fmod289, rotation=rot)
        axes[row][-1].imshow(n, cmap="gray", vmin=0.0, vmax=1.0, origin="lower")
        axes[row][-1].set_title(f"fmod, rotated structure\nfreq 2, jitter {jitter}", fontsize=9)
        axes[row][-1].axis("off")

    fig.tight_layout()
    fig.savefig("Scripts/worley_selection_probe.png", dpi=130)

    for jitter in jitters:
        a = selection_brightness(2.0, jitter, fmod289)
        b = selection_brightness(2.0, jitter, floored289)
        diff = np.nanmax(np.abs(a - b))
        print(f"jitter {jitter}: max |fmod - mod| over the visible hemisphere = {diff:.3e}")

    for frequency in (2.0, 8.0, 40.0, 300.0):
        a = selection_brightness(frequency, 1.0, fmod289)
        b = selection_brightness(frequency, 1.0, floored289)
        print(f"freq {frequency}: max |fmod - mod| = {np.nanmax(np.abs(a - b)):.3e}")
