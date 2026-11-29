"""Tests whether the jitter default going from 0 to 1 is what made the frequency parameter appear to
double.

Jitter 0 puts every feature point at the exact centre of its cell, so the cells are the cubes of the
lattice and their boundaries are the lattice planes: a few long straight walls, many of which run
nearly parallel and read as one. Jitter 1 scatters the points inside their cells, and the boundaries
become an irregular network in which far more cells are separately visible even though there are
exactly as many of them. If that is what changed, jitter 1 at a given frequency should resemble
jitter 0 at a higher one.
"""

import numpy as np

from probe_worley_selection import cellular3D, fmod289
from probe_worley_filter import noise_coordinates, sphere_normals


def render(resolution, frequency, jitter, supersample=8, seed=0):
    """Converged, so that sampling plays no part in the comparison."""
    rng = np.random.default_rng(seed)
    offsets = rng.random((supersample, supersample, 2))
    normals, mask = sphere_normals(resolution, supersample, offsets)
    P = noise_coordinates(normals, frequency)
    F1, F2 = cellular3D(P, jitter, fmod289)
    fine = np.where(mask, F2 - F1, np.nan)
    return np.nanmean(fine.reshape(resolution, resolution, -1), axis=-1)


def wall_length(image, threshold):
    """How much wall the eye is offered: the fraction of neighbouring pixel pairs that straddle the
    threshold, which counts boundaries rather than the area they cover, so it does not simply follow
    how dark the picture is."""
    a = np.nan_to_num(image, nan=1.0)
    dark = a < threshold
    edges = (dark[:, :-1] != dark[:, 1:]).sum() + (dark[:-1, :] != dark[1:, :]).sum()
    return edges / np.isfinite(image).sum()


if __name__ == "__main__":
    resolution = 96
    print(f"converged sphere imposter {resolution} pixels across")
    print("visible wall per unit area, at the threshold that puts a fifth of the surface in shadow")
    print()
    header = f"{'freq':>6} {'jitter 0':>10} {'jitter 1':>10}"
    print(header)
    print("-" * len(header))

    images = {}
    for frequency in (1.0, 2.0, 3.0, 4.0, 6.0):
        row = f"{frequency:>6.1f}"
        for jitter in (0.0, 1.0):
            image = render(resolution, frequency, jitter)
            images[(frequency, jitter)] = image
            finite = image[np.isfinite(image)]
            row += f" {wall_length(image, np.quantile(finite, 0.2)):>10.4f}"
        print(row)

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        raise SystemExit("\nmatplotlib not available, table only")

    shown = (1.0, 2.0, 4.0)
    fig, axes = plt.subplots(2, len(shown), figsize=(3.2 * len(shown), 7))
    for col, frequency in enumerate(shown):
        for row, jitter in enumerate((0.0, 1.0)):
            ax = axes[row, col]
            ax.imshow(images[(frequency, jitter)], cmap="gray", vmin=0.0, vmax=0.6)
            ax.set_xticks([])
            ax.set_yticks([])
            if row == 0:
                ax.set_title(f"frequency {frequency:g}", fontsize=11)
            if col == 0:
                ax.set_ylabel(f"jitter {jitter:g}" + ("\n(old default)" if jitter == 0.0 else "\n(now)"), fontsize=11)

    fig.suptitle("Worley selection: jitter changes how many cells are separately visible", fontsize=13)
    fig.tight_layout()
    fig.savefig("worley_jitter_vs_frequency.png", dpi=130)
    print("\nwrote worley_jitter_vs_frequency.png")
