"""Checks whether the 3x3x3 search window in cellular3D() is large enough at the jitter iRASPA
uses. Gustavson's cellular noise finds F1 and F2 by looking only at the 27 cells around the one a
point falls in; when the feature points are jittered far from their cell centres the true second
nearest can lie outside that window, and F2 is then underestimated by an amount that jumps as the
point crosses a cell boundary. Any such error shows up as a seam on the cubic cell planes."""

import numpy as np

from probe_worley_selection import permute, K, Ko, K2, Kz, Kzo, cellular3D, fmod289


def feature_points(lo, hi, jitter):
    """Feature point of every cell in [lo, hi)^3, hashed exactly as the shader hashes it."""
    coords = np.arange(lo, hi, dtype=np.float64)
    i, j, k = np.meshgrid(coords, coords, coords, indexing="ij")
    h = permute(permute(permute(i) + j) + k)
    ox = (h * K) - np.floor(h * K) - Ko
    oy = np.fmod(np.floor(h * K), 7.0) * K - Ko
    oz = np.floor(h * K2) * Kz - Kzo
    return np.stack([i + 0.5 - jitter * ox,
                     j + 0.5 - jitter * oy,
                     k + 0.5 - jitter * oz], axis=-1).reshape(-1, 3)


def reference_F1_F2(P, jitter, margin=4):
    """True F1 and F2, by brute force over every cell within 'margin' of the sampled region."""
    flat = P.reshape(-1, 3)
    lo = int(np.floor(flat.min())) - margin
    hi = int(np.ceil(flat.max())) + margin
    points = feature_points(lo, hi, jitter)

    F1 = np.empty(len(flat))
    F2 = np.empty(len(flat))
    chunk = 4096
    for start in range(0, len(flat), chunk):
        block = flat[start:start + chunk]
        d = np.linalg.norm(block[:, None, :] - points[None, :, :], axis=-1)
        part = np.partition(d, 1, axis=-1)
        F1[start:start + chunk] = part[:, 0]
        F2[start:start + chunk] = part[:, 1]
    return F1.reshape(P.shape[:-1]), F2.reshape(P.shape[:-1])


def slice_through_lattice(frequency, jitter, resolution=260):
    """A plane through the noise domain, at the radius the atom selection samples."""
    axis = np.linspace(-frequency, frequency, resolution)
    u, v = np.meshgrid(axis, axis)
    return np.stack([u, v, np.full_like(u, 0.37)], axis=-1)


if __name__ == "__main__":
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(2, 3, figsize=(14, 9))

    for row, jitter in enumerate([1.0, 0.8]):
        P = slice_through_lattice(2.0, jitter)
        F1s, F2s = cellular3D(P, jitter, fmod289)
        F1r, F2r = reference_F1_F2(P, jitter)

        shipped = F2s - F1s
        truth = F2r - F1r
        error = shipped - truth

        axes[row][0].imshow(shipped, cmap="gray", origin="lower")
        axes[row][0].set_title(f"shipped 3x3x3 window, jitter {jitter}", fontsize=9)
        axes[row][1].imshow(truth, cmap="gray", origin="lower")
        axes[row][1].set_title(f"true F2-F1 (brute force), jitter {jitter}", fontsize=9)
        im = axes[row][2].imshow(np.abs(error), cmap="inferno", origin="lower")
        axes[row][2].set_title(f"|error|, jitter {jitter}\nmax {np.abs(error).max():.3f}", fontsize=9)
        fig.colorbar(im, ax=axes[row][2], fraction=0.046)
        for ax in axes[row]:
            ax.axis("off")

        wrong = np.abs(error) > 1e-6
        print(f"jitter {jitter}: {100.0 * wrong.mean():.1f}% of samples have the wrong F2-F1, "
              f"max error {np.abs(error).max():.4f}, "
              f"largest jump between neighbouring samples {np.abs(np.diff(shipped, axis=0)).max():.4f}")

    fig.tight_layout()
    fig.savefig("Scripts/worley_window_probe.png", dpi=130)
