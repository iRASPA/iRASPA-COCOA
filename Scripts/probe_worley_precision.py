"""Runs cellular3D() in float32, as the shader does, against the same thing in float64.

mod289() reduces by multiplying by an inexact 1/289 and flooring, and permute() feeds it values up
to about 2.8e6. Near an exact multiple of 289 that floor can fall on the wrong side, which hands one
cell a hash belonging to another. A hash that disagrees with its neighbours breaks the noise along
the wall between the two cells, and the walls of the cells are the cubic lattice -- so any such
failure shows up as straight, axis-aligned seams.
"""

import numpy as np


def make_noise(dtype):
    one = dtype(1.0)

    def mod289(x):
        return x - np.floor(x * dtype(1.0 / 289.0)) * dtype(289.0)

    def permute(x):
        return mod289(((x * dtype(34.0)) + one) * x)

    K = dtype(0.142857142857)
    Ko = dtype(0.428571428571)
    K2 = dtype(0.020408163265306)
    Kz = dtype(0.166666666667)
    Kzo = dtype(0.416666666667)

    def cellular3D(P, jitter):
        P = P.astype(dtype)
        jitter = dtype(jitter)
        Pi = np.fmod(np.floor(P), dtype(289.0))
        Pf = P - np.floor(P) - dtype(0.5)

        off = np.array([1.0, 0.0, -1.0], dtype=dtype)
        Pfx = Pf[..., 0:1] + off
        Pfy = Pf[..., 1:2] + off
        Pfz = Pf[..., 2:3] + off

        p = permute(Pi[..., 0:1] + np.array([-1.0, 0.0, 1.0], dtype=dtype))
        rows = [permute(p + Pi[..., 1:2] + dtype(d)) for d in (-1.0, 0.0, 1.0)]

        d = []
        for yi, prow in enumerate(rows):
            for zi, zoff in enumerate((-1.0, 0.0, 1.0)):
                pp = permute(prow + Pi[..., 2:3] + dtype(zoff))
                ox = (pp * K) - np.floor(pp * K) - Ko
                oy = np.fmod(np.floor(pp * K), dtype(7.0)) * K - Ko
                oz = np.floor(pp * K2) * Kz - Kzo
                dx = Pfx + jitter * ox
                dy = Pfy[..., yi:yi + 1] + jitter * oy
                dz = Pfz[..., zi:zi + 1] + jitter * oz
                d.append(dx * dx + dy * dy + dz * dz)

        stacked = np.sort(np.concatenate(d, axis=-1), axis=-1)
        return np.sqrt(stacked[..., 0]), np.sqrt(stacked[..., 1])

    return cellular3D


def hemisphere(resolution):
    axis = np.linspace(-1.0, 1.0, resolution)
    x, y = np.meshgrid(axis, axis)
    zz = 1.0 - x * x - y * y
    return np.stack([x, y, np.sqrt(np.maximum(zz, 0.0))], axis=-1), zz > 0.0


def pattern(dtype, frequency, jitter, resolution=700):
    N, inside = hemisphere(resolution)
    P = frequency * np.stack([N[..., 0], N[..., 2], N[..., 1]], axis=-1)
    F1, F2 = make_noise(dtype)(P, jitter)
    return np.where(inside, F2 - F1, np.nan)


if __name__ == "__main__":
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    frequency, jitter = 2.0, 1.0
    single = pattern(np.float32, frequency, jitter)
    double = pattern(np.float64, frequency, jitter)
    error = np.abs(single - double)

    fig, axes = plt.subplots(1, 3, figsize=(15, 5.2))
    axes[0].imshow(single, cmap="gray", vmin=0.0, vmax=0.85, origin="lower")
    axes[0].set_title("float32, as the shader runs it", fontsize=10)
    axes[1].imshow(double, cmap="gray", vmin=0.0, vmax=0.85, origin="lower")
    axes[1].set_title("float64 reference", fontsize=10)
    im = axes[2].imshow(error, cmap="inferno", origin="lower")
    axes[2].set_title(f"|float32 - float64|\nmax {np.nanmax(error):.4f}", fontsize=10)
    fig.colorbar(im, ax=axes[2], fraction=0.046)
    for ax in axes:
        ax.axis("off")
    fig.tight_layout()
    fig.savefig("Scripts/worley_precision_probe.png", dpi=130)

    broken = np.nansum(error > 0.01)
    print(f"samples differing by more than 0.01: {broken} "
          f"({100.0 * broken / np.sum(~np.isnan(error)):.2f}%)")
    print(f"max difference: {np.nanmax(error):.6f}")

    # how far the float32 permute strays from an exact integer hash
    x = np.arange(0.0, 289.0)
    exact = ((x * 34.0 + 1.0) * x) % 289.0
    f32 = np.float32(0.0) + x.astype(np.float32)
    got = ((f32 * np.float32(34.0)) + np.float32(1.0)) * f32
    got = got - np.floor(got * np.float32(1.0 / 289.0)) * np.float32(289.0)
    bad = np.nonzero(np.abs(got.astype(np.float64) - exact) > 1e-6)[0]
    print(f"permute() inputs in [0,289) that hash wrongly in float32: {len(bad)}")
    if len(bad):
        print(f"  first few: {bad[:12].tolist()}")
        print(f"  expected {exact[bad[:6]].tolist()}")
        print(f"  got      {got.astype(np.float64)[bad[:6]].tolist()}")
