"""Side-by-side of the atom-selection Worley pattern at jitter 0 and jitter 1, on a sphere imposter
tilted roughly as the atoms in the reported screenshot are, so the two can be compared directly."""

import numpy as np

from probe_worley_selection import selection_brightness, rotation_matrix, fmod289

if __name__ == "__main__":
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    rotation = rotation_matrix(np.array([0.25, 1.0, 0.15]), 0.55)

    fig, axes = plt.subplots(1, 2, figsize=(10, 5.4))
    for ax, jitter in zip(axes, [0.0, 1.0]):
        n = selection_brightness(2.0, jitter, fmod289, rotation=rotation, resolution=600)
        ax.imshow(n, cmap="gray", vmin=0.0, vmax=0.85, origin="lower")
        ax.set_title(f"jitter {jitter:.1f}", fontsize=12)
        ax.axis("off")

    fig.suptitle("Atom selection Worley noise, frequency 2, same structure orientation", fontsize=11)
    fig.tight_layout()
    fig.savefig("Scripts/worley_jitter_comparison.png", dpi=130)
