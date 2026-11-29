#!/usr/bin/env python3
"""Adds per-pixel ("fast") variants of the per-sample imposter fragment shaders.

For each listed fragment shader the body is moved into a templated static
implementation function; two thin fragment entry points are emitted: the
existing per-sample one and a new ...PerPixelFragmentShader one whose stage-in
struct interpolates at the pixel center (no [[sample_perspective]]).
"""
import re, sys

ROOT = "/Users/dubbelda/Research/iRASPA-COCOA/RenderKit/RenderObjects/Shaders/"

PER_PIXEL_COMMENT = '// "fast" per-pixel variant: identical shading, but with center interpolation the\n// fragment shader runs once per pixel even under MSAA\n'

def strip_attrs(param):
    # remove [[ ... ]] attributes
    return re.sub(r"\s*\[\[[^\]]*\]\]", "", param).strip()

def param_name(param):
    p = strip_attrs(param)
    # last identifier token
    m = re.findall(r"[A-Za-z_][A-Za-z0-9_]*", p)
    return m[-1]

def transform(src, name, per_sample_struct, per_pixel_struct):
    start = src.index("fragment FragOutput %s(" % name)
    open_paren = src.index("(", start)
    depth = 0
    i = open_paren
    while True:
        if src[i] == "(":
            depth += 1
        elif src[i] == ")":
            depth -= 1
            if depth == 0:
                break
        i += 1
    close_paren = i
    params_text = src[open_paren + 1:close_paren]
    # split at top-level commas
    params, depth, cur = [], 0, ""
    for ch in params_text:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            params.append(cur)
            cur = ""
        else:
            cur += ch
    params.append(cur)
    assert "stage_in" in params[0], params[0]

    body_open = src.index("{", close_paren)
    body_close = src.index("\n}", body_open) + 2
    body = src[body_open:body_close]

    impl_name = name.replace("FragmentShader", "FragmentImpl")
    per_pixel_name = name.replace("FragmentShader", "PerPixelFragmentShader")

    impl_params = ["VertexIn vert"] + [strip_attrs(p) for p in params[1:]]
    indent = " " * (len("static FragOutput %s(" % impl_name))
    impl_sig = ("template <typename VertexIn>\nstatic FragOutput %s(" % impl_name
                + (",\n" + indent).join(impl_params) + ")")

    call_args = ", ".join(["vert"] + [param_name(p) for p in params[1:]])

    def wrapper(fn_name, struct):
        ind = " " * (len("fragment FragOutput %s(" % fn_name))
        sig_params = ["%s vert [[stage_in]]" % struct] + [p.strip() for p in params[1:]]
        return ("fragment FragOutput %s(" % fn_name
                + (",\n" + ind).join(sig_params) + ")\n{\n  return "
                + impl_name + "(" + call_args + ");\n}")

    replacement = (impl_sig + "\n" + body + "\n\n"
                   + wrapper(name, per_sample_struct) + "\n\n"
                   + PER_PIXEL_COMMENT
                   + wrapper(per_pixel_name, per_pixel_struct) + "\n")
    return src[:start] + replacement + src[body_close:]

def process(path, jobs):
    with open(path) as f:
        src = f.read()
    for name, per_sample, per_pixel in jobs:
        src = transform(src, name, per_sample, per_pixel)
    with open(path, "w") as f:
        f.write(src)
    print("processed", path)

process(ROOT + "AtomSphereShader.metal", [
    ("AtomSphereImposterOrthographicFragmentShader", "AtomSphereImposterFragmentShaderIn", "AtomSphereImposterPerPixelFragmentShaderIn"),
    ("AtomSphereImposterPerspectiveFragmentShader", "AtomSphereImposterFragmentShaderIn", "AtomSphereImposterPerPixelFragmentShaderIn"),
])

process(ROOT + "BondCylinderShader.metal", [
    ("BondCylinderImposterFragmentShader", "BondCylinderImposterVertexShaderOut", "BondCylinderImposterPerPixelFragmentShaderIn"),
    ("ExternalBondCylinderImposterFragmentShader", "BondCylinderImposterVertexShaderOut", "BondCylinderImposterPerPixelFragmentShaderIn"),
    ("internalBondSelectionGlowImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
    ("internalBondSelectionStripedImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
    ("internalBondSelectionWorleyNoise3DImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
    ("externalBondSelectionGlowImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
    ("externalBondSelectionStripedImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
    ("externalBondSelectionWorleyNoise3DImposterFragmentShader", "BondSelectionImposterVertexShaderOut", "BondSelectionImposterPerPixelFragmentShaderIn"),
])
print("done")
