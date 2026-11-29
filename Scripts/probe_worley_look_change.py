"""Tests the report that filtering made frequency 2 look like frequency 4 used to.

Puts the old point-sampled rendering, the new filtered one and a converged trace side by side at a
few atom sizes, so that what filtering actually changed can be seen rather than inferred, and so the
claim can be checked against the one thing it must be measured against: the converged trace, which is
what the filtered rendering is supposed to agree with. If filtered frequency 2 matches point-sampled
frequency 4, but converged frequency 2 does not, then the filter is wrong rather than the old look.
"""

import numpy as np

from probe_worley_filter import (
    factor,
    filter_by_supersampling,
    noise_coordinates,
    sphere_normals,
)


def renderings(resolution, frequency, supersample=16, seed=0):
    rng = np.random.default_rng(seed)
    offsets = rng.random((supersample, supersample, 2))
    fine, fine_mask = sphere_normals(resolution, supersample, offsets)
    fine_factor = np.where(fine_mask, factor(noise_coordinates(fine, frequency)), np.nan)
    converged = np.nanmean(fine_factor.reshape(resolution, resolution, -1), axis=-1)

    centre, centre_mask = sphere_normals(resolution, 1)
    P = noise_coordinates(centre, frequency)[:, :, 0, 0, :]
    mask = centre_mask[:, :, 0, 0]

    return (np.where(mask, factor(P), np.nan),
            np.where(mask, filter_by_supersampling(P, 2), np.nan),
            np.where(mask, converged, np.nan))


def mean_factor(a):
    v = a[np.isfinite(a)]
    return float(np.mean(v))


if __name__ == "__main__":
    print("mean darkening factor over the atom: filtering must not change it, being an average")
    print()
    header = f"{'pixels':>7} {'freq':>6} {'point':>8} {'filtered':>9} {'converged':>10}"
    print(header)
    print("-" * len(header))

    grid = {}
    for resolution in (16, 24, 32, 48, 64):
        for frequency in (2.0, 4.0):
            point, filtered, converged = renderings(resolution, frequency)
            grid[(resolution, frequency)] = (point, filtered, converged)
            print(f"{resolution:>7} {frequency:>6.1f} {mean_factor(point):>8.4f} "
                  f"{mean_factor(filtered):>9.4f} {mean_factor(converged):>10.4f}")

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        raise SystemExit("\nmatplotlib not available, table only")

    # the comparison the report is about: does filtered 2 look like point 4?
    resolution = 32
    panels = [("point, freq 2\n(old look)", grid[(resolution, 2.0)][0]),
              ("filtered, freq 2\n(new look)", grid[(resolution, 2.0)][1]),
              ("converged, freq 2\n(what it should be)", grid[(resolution, 2.0)][2]),
              ("point, freq 4\n(old look, doubled)", grid[(resolution, 4.0)][0]),
              ("filtered, freq 4", grid[(resolution, 4.0)][1]),
              ("converged, freq 4", grid[(resolution, 4.0)][2])]

    fig, axes = plt.subplots(2, 3, figsize=(10, 7))
    for ax, (name, image) in zip(axes.ravel(), panels):
        ax.imshow(image, cmap="gray", vmin=0.0, vmax=0.6, interpolation="nearest")
        ax.set_title(name, fontsize=10)
        ax.set_xticks([])
        ax.set_yticks([])

    fig.suptitle(f"Worley selection on a {resolution}-pixel atom", fontsize=13)
    fig.tight_layout()
    fig.savefig("worley_look_change.png", dpi=130)
    print("\nwrote worley_look_change.png")
