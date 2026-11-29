#!/usr/bin/env python3
"""Adds the per-pixel ("fast") imposter pipeline state next to each per-sample
imposter pipeline, and selects between the two at render time based on
RKMetal.perSampleImposterShading."""

ROOT = "/Users/dubbelda/Research/iRASPA-COCOA/RenderKit/RenderObjects/"

# (file, pipeline property, descriptor variable, per-sample fragment function)
JOBS = [
    ("MetalInternalBondSelectionStripedShader.swift", "imposterPipeLine", "imposterPipelineDescriptor", "internalBondSelectionStripedImposterFragmentShader"),
    ("MetalInternalBondSelectionWorleyNoise3DShader.swift", "imposterPipeLine", "imposterPipelineDescriptor", "internalBondSelectionWorleyNoise3DImposterFragmentShader"),
    ("MetalExternalBondSelectionGlowShader.swift", "imposterPipeLine", "imposterPipelineDescriptor", "externalBondSelectionGlowImposterFragmentShader"),
    ("MetalExternalBondSelectionStripedShader.swift", "imposterPipeLine", "imposterPipelineDescriptor", "externalBondSelectionStripedImposterFragmentShader"),
    ("MetalExternalBondSelectionWorleyNoise3DShader.swift", "imposterPipeLine", "imposterPipelineDescriptor", "externalBondSelectionWorleyNoise3DImposterFragmentShader"),
]

for fname, prop, desc, frag in JOBS:
    path = ROOT + fname
    with open(path) as f:
        src = f.read()

    per_pixel_prop = "perPixel" + prop[0].upper() + prop[1:]
    per_pixel_frag = frag.replace("FragmentShader", "PerPixelFragmentShader")

    # 1) property declaration
    decl = "var %s: MTLRenderPipelineState! = nil" % prop
    assert src.count(decl) == 1, (fname, "decl")
    src = src.replace(decl, decl + "\n  var %s: MTLRenderPipelineState! = nil" % per_pixel_prop)

    # 2) build the per-pixel pipeline after the per-sample one: locate the
    # assignment, then the end of the enclosing do/catch block
    assign = "self.%s = try device.makeRenderPipelineState(descriptor: %s)" % (prop, desc)
    assert src.count(assign) == 1, (fname, "assign")
    i = src.index(assign)
    i = src.index("catch", i)
    i = src.index("\n    }", i) + len("\n    }")
    insertion = """
    
    // "fast" per-pixel quality mode: identical shading, but interpolated at the pixel
    // center so the fragment shader runs once per pixel even under MSAA
    %s.fragmentFunction = library.makeFunction(name: "%s")!
    do
    {
      self.%s = try device.makeRenderPipelineState(descriptor: %s)
    }
    catch
    {
      fatalError("Error occurred when creating render pipeline state \\(error)")
    }""" % (desc, per_pixel_frag, per_pixel_prop, desc)
    src = src[:i] + insertion + src[i:]

    # 3) pipeline selection at render time
    use = "commandEncoder.setRenderPipelineState(%s)" % prop
    assert src.count(use) == 1, (fname, "use")
    src = src.replace(use, "commandEncoder.setRenderPipelineState(RKMetal.perSampleImposterShading ? %s : %s)" % (prop, per_pixel_prop))

    with open(path, "w") as f:
        f.write(src)
    print("processed", fname)
print("done")
