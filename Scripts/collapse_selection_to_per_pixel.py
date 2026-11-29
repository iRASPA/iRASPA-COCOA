#!/usr/bin/env python3
"""Bond selection imposters always shade per-pixel: removes the per-sample
variant and the dual-pipeline machinery for the six bond selection shaders,
collapsing each templated impl + two wrappers back to a single fragment shader."""
import re

METAL = "/Users/dubbelda/Research/iRASPA-COCOA/RenderKit/RenderObjects/Shaders/BondCylinderShader.metal"
SWIFT_ROOT = "/Users/dubbelda/Research/iRASPA-COCOA/RenderKit/RenderObjects/"

SELECTION_FRAGS = [
    "internalBondSelectionGlowImposterFragmentShader",
    "internalBondSelectionStripedImposterFragmentShader",
    "internalBondSelectionWorleyNoise3DImposterFragmentShader",
    "externalBondSelectionGlowImposterFragmentShader",
    "externalBondSelectionStripedImposterFragmentShader",
    "externalBondSelectionWorleyNoise3DImposterFragmentShader",
]

with open(METAL) as f:
    src = f.read()

# 1) frag_pos of the selection vertex-out struct: back to plain center interpolation
old = """  float4 specular [[ flat ]];
  // sample-interpolated: forces per-sample execution of the fragment shader, so the
  // ray-traced silhouette, discards and depth are anti-aliased by MSAA
  float3 frag_pos [[ sample_perspective ]];
  float3 pointA [[ flat ]];
  float3 pointB [[ flat ]];
  float radius [[ flat ]];
  float3 axisX [[ flat ]];
  float3 axisZ [[ flat ]];
};"""
new = """  float4 specular [[ flat ]];
  // center-interpolated: the selection effects don't need the per-sample anti-aliased
  // treatment of the main bond imposters, so they always shade once per pixel
  float3 frag_pos;
  float3 pointA [[ flat ]];
  float3 pointB [[ flat ]];
  float radius [[ flat ]];
  float3 axisX [[ flat ]];
  float3 axisZ [[ flat ]];
};"""
assert src.count(old) == 1
src = src.replace(old, new)

# 2) drop the now-redundant per-pixel fragment-input struct
m = re.search(r"\n// fragment-input variant of BondSelectionImposterVertexShaderOut.*?\n};\n", src, re.DOTALL)
assert m
src = src[:m.start()] + src[m.end():]

# 3) helpers back to the concrete struct type
src = src.replace("""template <typename VertexIn>
static float4 bondSelectionImposterShade(VertexIn vert,""",
"""static float4 bondSelectionImposterShade(BondSelectionImposterVertexShaderOut vert,""")
src = src.replace("""template <typename VertexIn>
static float3 bondSelectionImposterModelCoords(VertexIn vert, float3 pos, float ct)""",
"""static float3 bondSelectionImposterModelCoords(BondSelectionImposterVertexShaderOut vert, float3 pos, float ct)""")

# 4) collapse impl + two wrappers into one plain fragment shader
for name in SELECTION_FRAGS:
    impl_marker = "template <typename VertexIn>\nstatic FragOutput %sImpl(" % (name.replace("FragmentShader", "Fragment"))
    start = src.index(impl_marker)
    body_open = src.index("{", start)
    body_close = src.index("\n}", body_open) + 2
    body = src[body_open:body_close]
    # end of the second (per-pixel) wrapper
    pp = src.index("fragment FragOutput %s(" % name.replace("FragmentShader", "PerPixelFragmentShader"), body_close)
    end = src.index("\n}", pp) + 2
    replacement = """fragment FragOutput %s(BondSelectionImposterVertexShaderOut vert [[stage_in]],
                                           constant FrameUniforms& frameUniforms [[buffer(0)]],
                                           constant StructureUniforms& structureUniforms [[buffer(1)]],
                                           constant LightUniforms& lightUniforms [[buffer(2)]])
%s""" % (name, body)
    src = src[:start] + replacement + src[end:]

with open(METAL, "w") as f:
    f.write(src)
print("processed", METAL)

# 5) Swift: back to a single pipeline for the six selection classes
SWIFT_FILES = [
    "MetalInternalBondSelectionGlowShader.swift",
    "MetalInternalBondSelectionStripedShader.swift",
    "MetalInternalBondSelectionWorleyNoise3DShader.swift",
    "MetalExternalBondSelectionGlowShader.swift",
    "MetalExternalBondSelectionStripedShader.swift",
    "MetalExternalBondSelectionWorleyNoise3DShader.swift",
]
for fname in SWIFT_FILES:
    path = SWIFT_ROOT + fname
    with open(path) as f:
        src = f.read()
    src = src.replace("\n  var perPixelImposterPipeLine: MTLRenderPipelineState! = nil", "")
    m = re.search(r"\n    \n    // \"fast\" per-pixel quality mode.*?\n    catch\n    \{\n      fatalError\(\"Error occurred when creating render pipeline state \\\(error\)\"\)\n    \}", src, re.DOTALL)
    assert m, fname
    src = src[:m.start()] + src[m.end():]
    src = src.replace("commandEncoder.setRenderPipelineState(RKMetal.perSampleImposterShading ? imposterPipeLine : perPixelImposterPipeLine)",
                      "commandEncoder.setRenderPipelineState(imposterPipeLine)")
    with open(path, "w") as f:
        f.write(src)
    print("processed", fname)
print("done")
