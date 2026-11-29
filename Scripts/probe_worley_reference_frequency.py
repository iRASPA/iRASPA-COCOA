"""Reads the frequency off a screenshot of the Worley selection, by rendering the same noise at a
range of frequencies and matching cell size against it.

The report was that a frequency of 2 now looks like 4 used to. Nothing in the selection code that
changed can alter how many cells there are: the jitter default is overwritten from the model, the
shell margin never enters the noise coordinate, and a pixel filter cannot move a cell boundary. So
either the screenshot is not frequency 4, or the perceived change is not a change of cell count.

This renders a sphere imposter at the size the atoms occupy in that screenshot, converged so that
sampling plays no part, at each frequency worth considering.
"""

import matplotlib
matplotlib.use("Agg")  # writes a file, rather than trying to open a window

import numpy as np
import matplotlib.pyplot as plt

from probe_worley_filter import factor, noise_coordinates


def converged_sphere(resolution, frequency, supersample=8, seed=0, rows_per_tile=8):
    """A sphere imposter shaded with the Worley factor, averaged over many jittered samples.

    Done a few rows at a time: the noise expands every sample point to the 27 cells around it, so a
    whole image at once costs gigabytes and is killed before it finishes."""
    rng = np.random.default_rng(seed)
    offsets = rng.random((supersample, supersample, 2))

    image = np.full((resolution, resolution), np.nan)
    column = np.arange(resolution)
    gx = (column[None, :, None, None] + offsets[None, None, :, :][..., 1]) * (2.0 / resolution) - 1.0

    for start in range(0, resolution, rows_per_tile):
        stop = min(start + rows_per_tile, resolution)
        row = np.arange(start, stop)
        gy = (row[:, None, None, None] + offsets[None, None, :, :][..., 0]) * (2.0 / resolution) - 1.0

        shape = (stop - start, resolution) + offsets.shape[:2]
        x = np.broadcast_to(gx, shape)
        y = np.broadcast_to(gy, shape)
        zz = 1.0 - x * x - y * y
        mask = zz > 0.0
        normals = np.stack([x, y, np.sqrt(np.maximum(zz, 0.0))], axis=-1)

        values = np.where(mask, factor(noise_coordinates(normals, frequency)), np.nan)
        with np.errstate(invalid="ignore"):
            tile = np.nanmean(values.reshape(stop - start, resolution, -1), axis=-1)
        image[start:stop] = tile

    return image


def cell_scale(image):
    """Mean spacing between dark walls, in pixels, from the radial autocorrelation of the image.

    Cell size is what the eye reads as frequency, and it is what a filter cannot change. Measured as
    the distance at which the image stops correlating with itself, which for a cell network is about
    half a cell across."""
    a = np.nan_to_num(image - np.nanmean(image))
    spectrum = np.abs(np.fft.fft2(a)) ** 2
    correlation = np.real(np.fft.ifft2(spectrum))
    correlation /= correlation[0, 0]

    profile = correlation[0, : image.shape[1] // 2]
    below = np.nonzero(profile <= 0.0)[0]
    return float(below[0]) if below.size else float(profile.size)


def run(resolution, frequencies):
    images = {f: converged_sphere(resolution, f) for f in frequencies}

    print(f"converged sphere imposter, {resolution} pixels across, jitter 1.0")
    print()
    print(f"{'freq':>6} {'wall spacing':>13} {'cells across':>13}")
    print("-" * 34)
    for f, image in images.items():
        spacing = cell_scale(image)
        print(f"{f:>6.1f} {spacing:>13.1f} {resolution / max(spacing, 1e-9):>13.1f}")

    fig, axes = plt.subplots(1, len(frequencies), figsize=(3.2 * len(frequencies), 3.6))
    for ax, f in zip(np.atleast_1d(axes), frequencies):
        ax.imshow(images[f], cmap="gray", vmin=0.0, vmax=1.0, interpolation="nearest")
        ax.set_title(f"frequency {f:g}")
        ax.set_xticks([])
        ax.set_yticks([])
    fig.suptitle(f"Worley selection, jitter 1, sphere {resolution} pixels across")
    fig.tight_layout()
    fig.savefig("worley_reference_frequency.png", dpi=110)
    print()
    print("wrote worley_reference_frequency.png")


if __name__ == "__main__":
    run(320, (1.0, 2.0, 3.0, 4.0))
