"""Is the pinched-off methane well surface physical? Evaluate the exact LJ potential across the MFI
straight channel: where the well sheet vanished, is there still an equilibrium (zero-force) position,
and how deep is it?"""
import numpy as np

cell = np.diag([20.022, 19.899, 13.383])
inv = np.linalg.inv(cell)

asym_si = [(0.42238, 0.0565, -0.33598), (0.30716, 0.02772, -0.1893), (0.27911, 0.06127, 0.0312),
           (0.12215, 0.06298, 0.0267), (0.07128, 0.02722, -0.18551), (0.18641, 0.05896, -0.32818),
           (0.42265, -0.1725, -0.32718), (0.30778, -0.13016, -0.18548), (0.27554, -0.17279, 0.03109),
           (0.12058, -0.1731, 0.02979), (0.07044, -0.13037, -0.182), (0.18706, -0.17327, -0.31933)]
asym_o = [(0.3726, 0.0534, -0.2442), (0.3084, 0.0587, -0.0789), (0.2007, 0.0592, 0.0289),
          (0.0969, 0.0611, -0.0856), (0.1149, 0.0541, -0.2763), (0.2435, 0.0553, -0.246),
          (0.3742, -0.1561, -0.2372), (0.3085, -0.1552, -0.0728), (0.198, -0.1554, 0.0288),
          (0.091, -0.1614, -0.0777), (0.1169, -0.1578, -0.2694), (0.2448, -0.1594, -0.2422),
          (0.3047, -0.051, -0.1866), (0.0768, -0.0519, -0.1769), (0.4161, 0.1276, -0.3896),
          (0.4086, -0.0017, -0.4136), (0.402, -0.1314, -0.4239), (0.1886, 0.1298, -0.3836),
          (0.194, 0.0007, -0.4082), (0.1951, -0.1291, -0.419), (-0.0037, 0.0502, -0.208),
          (-0.004, -0.1528, -0.2078), (0.4192, -0.25, -0.354), (0.1884, -0.25, -0.3538),
          (0.2883, -0.25, 0.0579), (0.1085, -0.25, 0.0611)]

ops = [lambda p: p,
       lambda p: (-p[0] + 0.5, -p[1], p[2] + 0.5),
       lambda p: (-p[0], p[1] + 0.5, -p[2]),
       lambda p: (p[0] + 0.5, -p[1] + 0.5, -p[2] + 0.5),
       lambda p: (-p[0], -p[1], -p[2]),
       lambda p: (p[0] + 0.5, p[1], -p[2] + 0.5),
       lambda p: (p[0], -p[1] + 0.5, p[2]),
       lambda p: (-p[0] + 0.5, p[1] + 0.5, p[2] + 0.5)]

def expand(sites):
    out = []
    for s in sites:
        for op in ops:
            q = np.mod(op(s), 1.0)
            if not any(np.linalg.norm((np.mod(q - r + 0.5, 1.0) - 0.5) @ cell) < 1e-2 for r in out):
                out.append(q)
    return np.array(out)

si = expand(asym_si)
ox = expand(asym_o)
atoms = np.vstack([si, ox])
eps_atom = np.array([22.0] * len(si) + [53.0] * len(ox))
sig_atom = np.array([2.30] * len(si) + [3.30] * len(ox))

probes = {"helium": (10.9, 2.64), "methane": (158.5, 3.72)}

def energy(frac, eps_p, sig_p):
    """LJ energy (K) at fractional position, minimum image over 3x3x3 images (cutoff 12 A)."""
    d = frac - atoms
    d -= np.rint(d)
    best = None
    u = 0.0
    for sx in (-1, 0, 1):
        for sy in (-1, 0, 1):
            for sz in (-1, 0, 1):
                cart = (d + [sx, sy, sz]) @ cell
                rr = np.einsum("ij,ij->i", cart, cart)
                mask = rr < 144.0
                if not mask.any(): continue
                eps = 4.0 * np.sqrt(eps_atom[mask] * eps_p)
                sig = 0.5 * (sig_atom[mask] + sig_p)
                s6 = (sig * sig / rr[mask]) ** 3
                u += np.sum(eps * (s6 * s6 - s6))
    return u

# straight channel axis: (x, y, 0) near x = 0.5 (from the mesh sections). For each y, find the minimum of
# U over the transverse (x, z) plane and report where it sits and how deep it is.
for name, (eps_p, sig_p) in probes.items():
    print(f"\n=== {name} ===")
    print("  y (A)   Umin (K)   transverse offset from axis (A)   U on axis (K)")
    for yfrac in np.linspace(0.0, 0.5, 11):
        # transverse scan around the axis
        best_u, best_off = 1e30, None
        for dx in np.linspace(-1.2, 1.2, 25):
            for dz in np.linspace(-1.2, 1.2, 25):
                f = np.array([0.5 + dx / cell[0, 0], yfrac, 0.0 + dz / cell[2, 2]])
                u = energy(f, eps_p, sig_p)
                if u < best_u:
                    best_u, best_off = u, np.hypot(dx, dz)
        u_axis = energy(np.array([0.5, yfrac, 0.0]), eps_p, sig_p)
        print(f"  {yfrac * cell[1,1]:6.2f}  {best_u:9.1f}   {best_off:5.2f}                             {u_axis:9.1f}")
