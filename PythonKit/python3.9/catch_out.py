import sys


class CatchOut:
  def __init__(self):
    self.value = ""

  def write(self, txt):
    self.value += txt

  def flush(self):
    pass

  def print(self):
    temp = self.value
    self.value = ""
    return temp


catchOut = CatchOut()
sys.stdout = catchOut
sys.stderr = catchOut


class InteractiveConsole:
  """Minimal interactive REPL using only Python built-ins (no stdlib code/traceback required)."""

  def __init__(self, namespace=None):
    self.namespace = namespace if namespace is not None else {}
    self.buffer = []

  def reset_buffer(self):
    self.buffer = []

  def _format_exception(self):
    exc_type, exc_value, exc_tb = sys.exc_info()
    lines = ["Traceback (most recent call last):"]
    tb = exc_tb
    # Skip internal InteractiveConsole frame(s)
    while tb is not None and tb.tb_frame.f_code.co_filename == __file__:
      tb = tb.tb_next
    while tb is not None:
      code = tb.tb_frame.f_code
      lines.append('  File "%s", line %d, in %s' % (code.co_filename, tb.tb_lineno, code.co_name))
      tb = tb.tb_next
    type_name = exc_type.__name__ if exc_type is not None else "Exception"
    msg = str(exc_value)
    if msg:
      lines.append("%s: %s" % (type_name, msg))
    else:
      lines.append(type_name)
    return "\n".join(lines) + "\n"

  def _try_compile_incomplete(self, source):
    """Returns (code_obj, needs_more). Raises SyntaxError for real syntax errors."""
    try:
      code = compile(source, "<console>", "single")
      return code, False
    except SyntaxError as err:
      msg = str(err.msg) if hasattr(err, "msg") and err.msg else str(err)
      lower = msg.lower()
      # In Python 3.9/3.10, incomplete constructs report EOF / unclosed / expected indented block
      incomplete_markers = (
        "unexpected eof",
        "eof while scanning",
        "was never closed",
        "expected an indented block",
        "incomplete input",
      )
      for marker in incomplete_markers:
        if marker in lower:
          return None, True
      # Check if adding a trailing newline makes a multi-line compound block incomplete
      try:
        compile(source + "\n", "<console>", "single")
        return None, True
      except SyntaxError as err2:
        msg2 = str(err2.msg) if hasattr(err2, "msg") and err2.msg else str(err2)
        lower2 = msg2.lower()
        for marker in incomplete_markers:
          if marker in lower2:
            return None, True
      raise

  def _strip_prompt_prefixes(self, text):
    cleaned = []
    for ln in text.splitlines():
      if ln.startswith(">>> "):
        cleaned.append(ln[4:])
      elif ln.startswith("... "):
        cleaned.append(ln[4:])
      else:
        cleaned.append(ln)
    return "\n".join(cleaned)

  def _run_multiline_paste(self, text):
    source = self._strip_prompt_prefixes(text).rstrip()
    if not source:
      return False
    # If the pasted snippet itself ends with an incomplete block header (e.g. 'for x in y:'), continue in buffer
    if source.endswith(":"):
      self.buffer = source.splitlines()
      return True
    try:
      code = compile(source + "\n", "<console>", "single")
    except SyntaxError as err:
      msg = str(err.msg) if hasattr(err, "msg") and err.msg else str(err)
      lower = msg.lower()
      if "multiple statements" in lower:
        try:
          code = compile(source + "\n", "<console>", "exec")
        except SyntaxError:
          sys.stderr.write(self._format_exception())
          return False
      elif any(m in lower for m in ("unexpected eof", "eof while scanning", "was never closed", "expected an indented block", "incomplete input")):
        self.buffer = source.splitlines()
        return True
      else:
        # Try exec as fallback for multi-statement blocks whose first error isn't labeled 'multiple statements'
        try:
          code = compile(source + "\n", "<console>", "exec")
        except SyntaxError:
          sys.stderr.write(self._format_exception())
          return False
    try:
      exec(code, self.namespace)
    except SystemExit:
      sys.stderr.write("SystemExit ignored in embedded console.\n")
    except BaseException:
      sys.stderr.write(self._format_exception())
    return False

  def push(self, line):
    """Feed a line (or pasted multi-line block) of input. Returns True if more lines are needed."""
    if "\n" in line and not self.buffer:
      return self._run_multiline_paste(line)

    if self.buffer:
      # In multi-line mode, a blank line terminates and executes the block
      if line.strip() == "":
        source = "\n".join(self.buffer) + "\n"
        self.buffer = []
        return self._run_source(source, allow_incomplete=False)
      for sub in self._strip_prompt_prefixes(line).splitlines():
        self.buffer.append(sub)
      return True

    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
      return False

    # Compound headers (ending with ':') always start a multi-line block
    if stripped.endswith(":"):
      self.buffer = [line]
      return True

    return self._run_source(line, allow_incomplete=True)

  def _run_source(self, source, allow_incomplete):
    try:
      if allow_incomplete:
        code, needs_more = self._try_compile_incomplete(source)
        if needs_more:
          self.buffer = source.splitlines()
          return True
      else:
        code = compile(source, "<console>", "single")
    except SyntaxError:
      sys.stderr.write(self._format_exception())
      self.buffer = []
      return False

    try:
      exec(code, self.namespace)
    except SystemExit:
      sys.stderr.write("SystemExit ignored in embedded console.\n")
    except BaseException:
      sys.stderr.write(self._format_exception())
    return False

  def run_script_file(self, path):
    """Read and execute a .py script file inside the interactive console namespace."""
    self.buffer = []
    try:
      with open(path, "r", encoding="utf-8") as handle:
        source = handle.read()
    except BaseException:
      sys.stderr.write(self._format_exception())
      return False

    try:
      code = compile(source, path, "exec")
    except SyntaxError:
      sys.stderr.write(self._format_exception())
      return False

    had_file = "__file__" in self.namespace
    old_file = self.namespace.get("__file__")
    self.namespace["__file__"] = path
    try:
      exec(code, self.namespace)
    except SystemExit:
      sys.stderr.write("SystemExit ignored in embedded console.\n")
    except BaseException:
      sys.stderr.write(self._format_exception())
    finally:
      if had_file:
        self.namespace["__file__"] = old_file
      else:
        self.namespace.pop("__file__", None)
    return True


_console = None


def init_console(namespace):
  global _console
  _console = InteractiveConsole(namespace)
  return _console


def push_line(line):
  global _console
  if _console is None:
    _console = InteractiveConsole({})
  return _console.push(line)


def run_script_file(path):
  global _console
  if _console is None:
    _console = InteractiveConsole({})
  return _console.run_script_file(path)


def reset_console_buffer():
  if _console is not None:
    _console.reset_buffer()
