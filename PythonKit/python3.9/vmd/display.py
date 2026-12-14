"""VMD-compatible `display` module backed by iRASPA."""

import iraspa


def update():
  iraspa.update(redraw=True)


def update_ui():
  iraspa.update(redraw=True)


def resetview(direction=""):
  iraspa.camera.reset(direction)


def projection(mode=None):
  if mode is None:
    return iraspa.camera.projection
  iraspa.camera.projection = str(mode)


def background(color=None):
  if color is None:
    return iraspa.camera.background
  iraspa.camera.background = color


def rotate(x=0.0, y=0.0, z=0.0):
  iraspa.camera.rotate(x=x, y=y, z=z)


def zoom(factor):
  iraspa.camera.zoom(factor)
