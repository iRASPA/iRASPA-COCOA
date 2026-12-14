"""VMD-compatible `animate` module backed by iRASPA."""

import iraspa


def goto(frame):
  iraspa.movie.frame = int(frame)


def frame():
  return iraspa.movie.frame


def numframes():
  return iraspa.movie.num_frames


def next():
  iraspa.movie.next()


def prev():
  iraspa.movie.prev()


def forward():
  iraspa.movie.play("forward")


def reverse():
  iraspa.movie.play("backward")


def pause():
  iraspa.movie.pause()


def speed(fps=None):
  if fps is None:
    return iraspa.movie.fps
  iraspa.movie.fps = int(fps)
  return iraspa.movie.fps
