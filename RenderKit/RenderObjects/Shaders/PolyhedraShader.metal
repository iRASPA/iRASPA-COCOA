/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

#include <metal_stdlib>
#include "Common.h"
using namespace metal;

struct PolyhedronRangeUniforms
{
  float4 color;
  float opacity;
  uint clipToUnitCell;
  float shininess;
  float edgeStrength;
};

struct PolyhedraVertexShaderOut
{
  float4 position [[position]];
  float3 N;
  float3 V;
  float4 modelPosition;
  float4 vertexColor;
  float2 st;
};

/// Transforms object-space polyhedron vertices, replicated across periodic supercells by
/// `replicaShifts[iid]`.
vertex PolyhedraVertexShaderOut PolyhedraVertexShader(const device InPrimitivePerVertex *vertices [[buffer(0)]],
                                                      const device float4 *replicaShifts [[buffer(1)]],
                                                      constant FrameUniforms& frameUniforms [[buffer(2)]],
                                                      constant StructureUniforms& structureUniforms [[buffer(3)]],
                                                      uint vid [[vertex_id]],
                                                      uint iid [[instance_id]])
{
  PolyhedraVertexShaderOut vert;

  float4 pos = float4(vertices[vid].position.xyz + replicaShifts[iid].xyz, 1.0);
  vert.modelPosition = pos;

  vert.N = (frameUniforms.normalMatrix * structureUniforms.modelMatrix * float4(vertices[vid].normal.xyz, 0.0)).xyz;

  float4 P = frameUniforms.viewMatrix * structureUniforms.modelMatrix * pos;
  vert.V = -P.xyz;

  vert.vertexColor = vertices[vid].color;
  vert.st = vertices[vid].st;
  vert.position = frameUniforms.mvpMatrix * structureUniforms.modelMatrix * pos;

  return vert;
}

/// Renders translucent two-sided polyhedra with crisp anti-aliased polygon perimeter outlines.
///
/// Each polygonal face is fan-triangulated from its center (`st.x == 0`) to its outer perimeter
/// vertices (`st.x == 1`), so `st.x` reaches `1.0` only along true polygon edges and never along
/// interior fan spokes. Using `fwidth(vert.st.x)` keeps the outline width uniform in screen space.
fragment float4 PolyhedraFragmentShader(PolyhedraVertexShaderOut vert [[stage_in]],
                                        constant StructureUniforms& structureUniforms [[buffer(0)]],
                                        constant FrameUniforms& frameUniforms [[buffer(1)]],
                                        constant LightUniforms& lightUniforms [[buffer(2)]],
                                        constant PolyhedronRangeUniforms& rangeUniforms [[buffer(3)]],
                                        bool frontfacing [[front_facing]])
{
  if (rangeUniforms.clipToUnitCell != 0u)
  {
    if (dot(structureUniforms.clipPlaneLeft, vert.modelPosition) < 0.0) discard_fragment();
    if (dot(structureUniforms.clipPlaneRight, vert.modelPosition) < 0.0) discard_fragment();
    if (dot(structureUniforms.clipPlaneTop, vert.modelPosition) < 0.0) discard_fragment();
    if (dot(structureUniforms.clipPlaneBottom, vert.modelPosition) < 0.0) discard_fragment();
    if (dot(structureUniforms.clipPlaneFront, vert.modelPosition) < 0.0) discard_fragment();
    if (dot(structureUniforms.clipPlaneBack, vert.modelPosition) < 0.0) discard_fragment();
  }

  float3 N = normalize(vert.N);
  float3 V = normalize(vert.V);
  float3 shadingN = frontfacing ? N : -N;

  LightingWeights lighting = accumulateLighting(lightUniforms, shadingN, V, float4(-vert.V, 1.0), rangeUniforms.shininess);

  float3 baseColor = (rangeUniforms.color.w > 0.0) ? rangeUniforms.color.xyz : vert.vertexColor.xyz;
  float3 ambient = 0.30 * lighting.ambient * baseColor;
  float3 diffuse = 0.85 * lighting.diffuse * baseColor;
  float3 specular = 0.30 * lighting.specular * float3(1.0);

  float3 shaded = ambient + diffuse + specular;
  shaded = 1.0 - exp2(-shaded * 1.4);

  // Crisp anti-aliased outline along true polygon edges (st.x == 1).
  float edgeDist = max(0.0, 1.0 - vert.st.x);
  float edgeWidth = max(fwidth(vert.st.x), 1e-4);
  float edgeFactor = 1.0 - smoothstep(0.55 * edgeWidth, 1.75 * edgeWidth, edgeDist);
  float edgeMask = edgeFactor * saturate(rangeUniforms.edgeStrength);

  float3 edgeColor = baseColor * 0.28;
  float3 finalRGB = mix(shaded, edgeColor, edgeMask * 0.78);
  float baseAlpha = saturate(rangeUniforms.opacity);
  float finalAlpha = saturate(mix(baseAlpha, max(baseAlpha, 0.82), edgeMask));

  return finalAlpha * float4(finalRGB, 1.0);
}
