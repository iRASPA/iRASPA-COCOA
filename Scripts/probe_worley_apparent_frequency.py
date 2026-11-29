"""Why filtering the Worley selection changed what the frequency parameter appears to do.

Reading the noise once per pixel misses every cell boundary that falls between pixel centres, so the
line network that reaches the screen is a sparse and broken subset of the real one. Raising the
frequency then adds boundaries that are mostly invisible, and the parameter's effect saturates: the
picture stops getting denser well before the noise does. Filtering shows every boundary, so the
parameter does what it says, and a setting that used to look right now looks too dense.

This renders a sphere imposter at several frequencies, point sampled as the rasterizer used to do,
filtered as it does now, and converged, and reports how much of the surface reads as a dark line in
each. If the saturation account is right, the point-sampled coverage should stop tracking the
frequency while the filtered coverage keeps following the converged one.
"""

import numpy as np

from probe_worley_filter import (
    derivatives,
    factor,
    filter_by_supersampling,
    noise_coordinates,
    sphere_normals,
)

# a boundary reads as a line where the darkening factor falls below this
DARK = 0.15


def images(resolution, frequency, supersample=16, seed=0):
    rng = np.random.default_rng(seed)
    offsets = rng.random((supersample, supersample, 2))
    fine, fine_mask = sphere_normals(resolution, supersample, offsets)
    fine_factor = np.where(fine_mask, factor(noise_coordinates(fine, frequency)), np.nan)
    converged = np.nanmean(fine_factor.reshape(resolution, resolution, -1), axis=-1)

    centre, centre_mask = sphere_normals(resolution, 1)
    P = noise_coordinates(centre, frequency)[:, :, 0, 0, :]
    mask = centre_mask[:, :, 0, 0]

    point = np.where(mask, factor(P), np.nan)
    filtered = np.where(mask, filter_by_supersampling(P, 2), np.nan)

    solid = mask & np.isfinite(converged)
    solid[0, :] = solid[-1, :] = solid[:, 0] = solid[:, -1] = False
    return point, filtered, np.where(mask, converged, np.nan), solid


def dark_fraction(a, solid):
    v = a[solid]
    v = v[np.isfinite(v)]
    return float(np.mean(v < DARK))


if __name__ == "__main__":
    resolution = 64
    frequencies = (1.0, 2.0, 3.0, 4.0, 6.0, 8.0)

    print(f"sphere imposter {resolution} pixels across, jitter 1.0")
    print(f"fraction of the surface reading as a dark line (factor below {DARK})")
    print()
    header = f"{'freq':>6} {'cells/px':>9} {'point':>9} {'filtered':>9} {'converged':>10}"
    print(header)
    print("-" * len(header))

    rows = {}
    for frequency in frequencies:
        point, filtered, converged, solid = images(resolution, frequency)
        rows[frequency] = (point, filtered, converged)
        print(f"{frequency:>6.1f} {2.0 * frequency / resolution:>9.3f} "
              f"{dark_fraction(point, solid):>9.3f} {dark_fraction(filtered, solid):>9.3f} "
              f"{dark_fraction(converged, solid):>10.3f}")

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        raise SystemExit("\nmatplotlib not available, table only")

    shown = (2.0, 4.0, 8.0)
    fig, axes = plt.subplots(len(shown), 3, figsize=(9, 3 * len(shown)))
    for row, frequency in enumerate(shown):
        point, filtered, converged = rows[frequency]
        for col, (name, image) in enumerate((("point sampled (before)", point),
                                            ("filtered (now)", filtered),
                                            ("converged trace", converged))):
            ax = axes[row, col]
            ax.imshow(image, cmap="gray", vmin=0.0, vmax=0.6, interpolation="nearest")
            ax.set_xticks([])
            ax.set_yticks([])
            if row == 0:
                ax.set_title(name, fontsize=11)
            if col == 0:
                ax.set_ylabel(f"frequency {frequency:g}", fontsize=11)

    fig.suptitle("Worley selection: what the frequency parameter actually draws", fontsize=13)
    fig.tight_layout()
    fig.savefig("worley_apparent_frequency.png", dpi=130)
    print("\nwrote worley_apparent_frequency.png")
