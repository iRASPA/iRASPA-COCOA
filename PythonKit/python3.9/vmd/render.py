"""VMD-compatible `render` module for scripted PNG snapshot and path-traced picture export."""

import _iraspa_native as _native


def listall():
  """Return supported render methods."""
  return ["snapshot", "raster", "raytrace", "pathtrace"]


def render(method, filename=None, width=0, height=0, samples=0, bounces=0):
  """Render the current scene to PNG/JPEG/TIFF using 'snapshot'/'raster' or 'raytrace'/'pathtrace'.

  Relative filenames write into `iraspa.cwd` (defaults to ~/Downloads).
  Pass `filename=None` (or omit it) to open a native macOS Save dialog.
  """
  m = str(method).strip().lower()
  if m in ("snapshot", "raster", "metal"):
    use_raytrace = False
  elif m in ("raytrace", "pathtrace", "path_tracing", "tachyon", "pov3"):
    use_raytrace = True
  else:
    raise ValueError("Unsupported render method %r (use 'snapshot' or 'raytrace')" % (method,))
  target = None if filename is None else str(filename)
  return _native.render_picture(target, int(width), int(height), use_raytrace, int(samples), int(bounces))


def snapshot(filename=None, width=0, height=0):
  """Render a fast GPU rasterized image (relative names save to ~/Downloads; None opens Save dialog)."""
  return render("snapshot", filename, width=width, height=height)


def raytrace(filename=None, width=0, height=0, samples=64, bounces=2):
  """Render a GPU path-traced image (relative names save to ~/Downloads; None opens Save dialog)."""
  return render("raytrace", filename, width=width, height=height, samples=samples, bounces=bounces)
