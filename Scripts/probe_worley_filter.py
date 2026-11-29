"""Decides how the rasterizer should filter the Worley-noise selection so that it agrees with the
path tracer, and is the evidence for what filteredWorleyFactor() in Common.h ended up doing.

The tracer averages many jittered sub-pixel readings, so what it converges to is the mean of the
darkening factor F2-F1 over each pixel. The rasterizer reads the factor once per pixel, which is
unbiased but aliased: a cell boundary narrower than a pixel comes out either fully dark or missing
altogether.

Five ways of getting closer to that mean are compared against it on a sphere imposter, at a range of
pixel sizes and frequencies:

  point       one reading at the pixel centre, which is what the rasterizer used to do
  coordinate  one reading, corrected by a closed form that assumes the factor falls to zero at the
              slope of 2 it has where two cells face each other exactly
  gradient    the same closed form, with the slope measured by differencing the factor
  analytic    the same closed form, with the slope taken exactly from the two nearest feature points
  2x2, 3x3    readings spread across the pixel's own footprint and averaged

The closed forms lose. `coordinate` is far worse than doing nothing, its assumed slope being much too
steep. `analytic` is worse than `gradient` precisely because it gets the slope right: the true slope
at a boundary is steep, so the correction over-widens. `gradient` only wins by a tenth because
differencing across the crease underestimates the slope, which happens to be the milder correction.
The premise is what fails — the factor has a crease at every boundary rather than a smooth minimum,
and at any frequency worth using a pixel spans more than one boundary, so there is no single valley to
fit. Spreading the readings works instead, and that is what the shader does.
"""

import numpy as np

from probe_worley_selection import cellular3D, fmod289


def sphere_normals(resolution, supersample=1, jitter_offsets=None):
    """Unit normals of a sphere imposter filling a `resolution`-pixel square, at `supersample` by
    `supersample` points per pixel. Returns the normals and a mask of which points are on the sphere.

    `jitter_offsets` places the sub-pixel points at given offsets in [0,1) instead of on a regular
    grid, which is what the tracer does."""
    if jitter_offsets is None:
        step = (np.arange(supersample) + 0.5) / supersample
        offsets = np.stack(np.meshgrid(step, step, indexing="ij"), axis=-1)
    else:
        offsets = jitter_offsets

    pixel = np.arange(resolution)
    # pixel index plus sub-pixel offset, mapped to [-1, 1]
    gx = (pixel[None, :, None, None] + offsets[None, None, :, :][..., 1]) * (2.0 / resolution) - 1.0
    gy = (pixel[:, None, None, None] + offsets[None, None, :, :][..., 0]) * (2.0 / resolution) - 1.0

    gx = np.broadcast_to(gx, (resolution, resolution) + offsets.shape[:2])
    gy = np.broadcast_to(gy, (resolution, resolution) + offsets.shape[:2])

    zz = 1.0 - gx * gx - gy * gy
    on_sphere = zz > 0.0
    gz = np.sqrt(np.maximum(zz, 0.0))
    return np.stack([gx, gy, gz], axis=-1), on_sphere


def noise_coordinates(normals, frequency):
    """What the atom selection shader reads the noise at: the model-space normal, y and z swapped."""
    return frequency * np.stack([normals[..., 0], normals[..., 2], normals[..., 1]], axis=-1)


def factor(P):
    F1, F2 = cellular3D(P, 1.0, fmod289)
    return F2 - F1


def factor_and_gradient(P):
    """F2-F1 and its exact gradient with respect to the noise coordinate.

    F1 and F2 are distances to the two nearest feature points, so each has a gradient of unit length
    pointing away from its own point, and the gradient of the difference follows. Measuring the slope
    this way rather than by differencing the factor across the pixel matters at a cell boundary, which
    is where a filter is wanted: the factor has a crease there, so a difference taken across it sees
    the two opposite slopes cancel and reports a slope near zero."""
    from probe_worley_selection import permute, K, Ko, K2, Kz, Kzo, wrap7

    jitter = 1.0
    Pi = fmod289(np.floor(P))
    Pf = P - np.floor(P) - 0.5

    off = np.array([1.0, 0.0, -1.0])
    Pfx = Pf[..., 0:1] + off
    Pfy = Pf[..., 1:2] + off
    Pfz = Pf[..., 2:3] + off

    p = permute(Pi[..., 0:1] + np.array([-1.0, 0.0, 1.0]))
    p1 = permute(p + Pi[..., 1:2] - 1.0)
    p2 = permute(p + Pi[..., 1:2])
    p3 = permute(p + Pi[..., 1:2] + 1.0)

    d2, vx, vy, vz = [], [], [], []
    for prow, dy_src in ((p1, 0), (p2, 1), (p3, 2)):
        for zoff, dz_src in ((-1.0, 0), (0.0, 1), (1.0, 2)):
            pp = permute(prow + Pi[..., 2:3] + zoff)
            ox = (pp * K) - np.floor(pp * K) - Ko
            oy = wrap7(np.floor(pp * K)) * K - Ko
            oz = np.floor(pp * K2) * Kz - Kzo
            dx = Pfx + jitter * ox
            dy = np.broadcast_to(Pfy[..., dy_src:dy_src + 1] + jitter * oy, dx.shape)
            dz = np.broadcast_to(Pfz[..., dz_src:dz_src + 1] + jitter * oz, dx.shape)
            d2.append(dx * dx + dy * dy + dz * dz)
            vx.append(dx)
            vy.append(dy)
            vz.append(dz)

    d2 = np.concatenate(d2, axis=-1)
    v = np.stack([np.concatenate(vx, axis=-1), np.concatenate(vy, axis=-1), np.concatenate(vz, axis=-1)], axis=-1)

    order = np.argsort(d2, axis=-1)
    i1, i2 = order[..., 0], order[..., 1]
    take = lambda a, i: np.take_along_axis(a, i[..., None], axis=-1)[..., 0]

    F1 = np.sqrt(take(d2, i1))
    F2 = np.sqrt(take(d2, i2))
    v1 = np.take_along_axis(v, i1[..., None, None], axis=-2)[..., 0, :]
    v2 = np.take_along_axis(v, i2[..., None, None], axis=-2)[..., 0, :]

    gradient = v2 / np.maximum(F2, 1e-30)[..., None] - v1 / np.maximum(F1, 1e-30)[..., None]
    return F2 - F1, gradient


def filter_by_analytic_gradient(P):
    """Width from the exact gradient of the factor, carried into pixel units by how far the noise
    coordinate moves for one pixel step."""
    n, gradient = factor_and_gradient(P)
    dPdx, dPdy = derivatives(P)
    gx = np.sum(gradient * dPdx, axis=-1)
    gy = np.sum(gradient * dPdy, axis=-1)
    g = np.sqrt(gx * gx + gy * gy)
    out = np.where(n >= 0.5 * g, n, n * n / np.maximum(g, 1e-30) + 0.25 * g)
    return np.where(g > 0.0, out, n)


def filter_by_supersampling(P, k):
    """Reads the noise at k by k points spread across the pixel's own footprint in noise coordinate
    and averages them, which estimates the pixel mean directly instead of reconstructing it from one
    reading and a slope."""
    dPdx, dPdy = derivatives(P)
    total = np.zeros(P.shape[:-1])
    for i in range(k):
        for j in range(k):
            u = (i + 0.5) / k - 0.5
            v = (j + 0.5) / k - 0.5
            total += factor(P + u * dPdx + v * dPdy)
    return total / (k * k)


def derivatives(a):
    """Forward differences along each screen axis, standing in for the 2x2 quad the GPU differences
    over. `a` may be scalar per pixel or a vector per pixel."""
    dx = np.zeros_like(a)
    dy = np.zeros_like(a)
    dx[:, :-1] = a[:, 1:] - a[:, :-1]
    dx[:, -1] = dx[:, -2]
    dy[:-1, :] = a[1:, :] - a[:-1, :]
    dy[-1, :] = dy[-2, :]
    return dx, dy


def filter_by_coordinate(P):
    """Width taken from the extent of the noise coordinate across the pixel, assuming the factor falls
    off at the slope of 2 it has where two cells face each other exactly."""
    n = factor(P)
    dx, dy = derivatives(P)
    width = np.maximum(np.linalg.norm(dx, axis=-1), np.linalg.norm(dy, axis=-1))
    out = np.where(n >= width, n, (n * n + width * width) / (2.0 * np.maximum(width, 1e-30)))
    return np.where(width > 0.0, out, n)


def filter_by_gradient(P):
    """Width taken from how much the factor itself varies across the pixel, which is the slope the
    factor actually has here rather than an assumed one."""
    n = factor(P)
    dx, dy = derivatives(n)
    g = np.sqrt(dx * dx + dy * dy)
    out = np.where(n >= 0.5 * g, n, n * n / np.maximum(g, 1e-30) + 0.25 * g)
    return np.where(g > 0.0, out, n)


def run(resolution, frequency, supersample=16, seed=0):
    # the converged trace: many jittered samples per pixel, averaged
    rng = np.random.default_rng(seed)
    offsets = rng.random((supersample, supersample, 2))
    fine, fine_mask = sphere_normals(resolution, supersample, offsets)
    fine_factor = np.where(fine_mask, factor(noise_coordinates(fine, frequency)), np.nan)
    with np.errstate(invalid="ignore"):
        converged = np.nanmean(fine_factor.reshape(resolution, resolution, -1), axis=-1)

    # the rasterizer: one read at the pixel centre
    centre, centre_mask = sphere_normals(resolution, 1)
    P = noise_coordinates(centre, frequency)[:, :, 0, 0, :]
    mask = centre_mask[:, :, 0, 0]
    candidates = {
        "point": np.where(mask, factor(P), np.nan),
        "coordinate": np.where(mask, filter_by_coordinate(P), np.nan),
        "gradient": np.where(mask, filter_by_gradient(P), np.nan),
        "analytic": np.where(mask, filter_by_analytic_gradient(P), np.nan),
        "2x2": np.where(mask, filter_by_supersampling(P, 2), np.nan),
        "3x3": np.where(mask, filter_by_supersampling(P, 3), np.nan),
    }

    # only pixels the sphere fully covers, so a silhouette does not enter the comparison
    solid = mask & np.isfinite(converged)
    solid[0, :] = solid[-1, :] = solid[:, 0] = solid[:, -1] = False

    def error(a):
        d = (a - converged)[solid]
        d = d[np.isfinite(d)]
        return np.sqrt(np.mean(d * d)), np.max(np.abs(d))

    return {name: error(a) for name, a in candidates.items()}


if __name__ == "__main__":
    print("sphere imposter of N pixels across, jitter 1.0, converged = 256 jittered samples/pixel")
    print("RMS and max difference from the converged pixel mean, over fully covered pixels")
    print()
    names = ("point", "coordinate", "gradient", "analytic", "2x2", "3x3")
    header = f"{'pixels':>7} {'freq':>6} {'cells/px':>9} " + " ".join(f"{n + ' RMS':>15}" for n in names)
    print(header)
    print("-" * len(header))

    for resolution in (24, 48, 96, 192):
        for frequency in (5.0, 10.0, 20.0):
            errors = run(resolution, frequency)
            cells = 2.0 * frequency / resolution
            row = f"{resolution:>7} {frequency:>6.1f} {cells:>9.3f} "
            row += " ".join(f"{errors[n][0]:>15.4f}" for n in names)
            print(row)
