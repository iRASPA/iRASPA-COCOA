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

vertex AxesVertexShaderOut LocalAxesSystemVertexShader(const device InPrimitivePerVertex *vertices [[buffer(0)]],
                                              constant FrameUniforms& frameUniforms [[buffer(1)]],
                                              constant StructureUniforms& structureUniforms [[buffer(2)]],
                                              constant LightUniforms& lightUniforms [[buffer(3)]],
                                              uint vid [[vertex_id]])
{
  AxesVertexShaderOut vert;
  
  float4 pos = vertices[vid].position + structureUniforms.localAxesPosition;
  
  
  vert.N = (frameUniforms.normalMatrix * structureUniforms.modelMatrix * vertices[vid].normal).xyz;
  vert.Model_N = vertices[vid].normal.xyz;
  
  vert.ambient = vertices[vid].color * 0.2;
  vert.diffuse = vertices[vid].color;
  vert.specular = float4(1.0,1.0,1.0,1.0);
  
  float4 P =  frameUniforms.viewMatrix * structureUniforms.modelMatrix * pos;
  
            
  // Calculate view vector
  vert.V = -P.xyz;
  
  vert.position = frameUniforms.mvpMatrix * structureUniforms.modelMatrix * pos;
  
  return vert;
}

fragment float4 LocalAxesSystemFragmentShader(AxesVertexShaderOut vert [[stage_in]],
                                              constant FrameUniforms& frameUniforms [[buffer(0)]],
                                              constant StructureUniforms& structureUniforms [[buffer(1)]],
                                              constant LightUniforms& lightUniforms [[buffer(2)]])
{
  // Normalize the incoming N and V vectors
  float3 N = normalize(vert.N);
  float3 V = normalize(vert.V);
  
  LightingWeights lighting = accumulateLighting(lightUniforms, N, V, float4(-vert.V, 1.0), 0.0);
  
  // Compute the diffuse and specular components for each fragment
  float3 ambient = lighting.ambient * vert.ambient.xyz;
  float3 diffuse = lighting.diffuse * vert.diffuse.xyz;
  float3 specular = lighting.specular * vert.specular.xyz;
  
  float4 color= float4((ambient.xyz + diffuse.xyz + specular.xyz), 1.0);
  
  float4 vLdrColor = 1.0 - exp2(-color * 1.5);
  vLdrColor.a = 1.0;
  color= vLdrColor;
    
  return color;
}

// MARK: - Interactive 3D Transform Gizmo Overlay

struct TransformGizmoVertexOut
{
  float4 position [[position]];
  float3 N;
  float3 V;
  float4 color;
};

vertex TransformGizmoVertexOut TransformGizmoVertexShader(const device InPrimitivePerVertex *vertices [[buffer(0)]],
                                                          constant FrameUniforms& frameUniforms [[buffer(1)]],
                                                          uint vid [[vertex_id]])
{
  TransformGizmoVertexOut out;
  float4 pos = float4(vertices[vid].position.xyz, 1.0);
  out.N = (frameUniforms.normalMatrix * float4(vertices[vid].normal.xyz, 0.0)).xyz;
  float4 P = frameUniforms.viewMatrix * pos;
  out.V = -P.xyz;
  out.color = vertices[vid].color;
  out.position = frameUniforms.mvpMatrix * pos;
  return out;
}

fragment float4 TransformGizmoFragmentShader(TransformGizmoVertexOut vert [[stage_in]])
{
  float3 N = normalize(vert.N);
  float3 V = normalize(vert.V);
  float3 L = normalize(float3(0.35, 0.60, 0.72));
  float ndotl = abs(dot(N, L));
  float3 H = normalize(L + V);
  float spec = pow(max(abs(dot(N, H)), 0.0), 32.0) * 0.35;
  float3 lit = vert.color.rgb * (0.42 + 0.68 * ndotl) + float3(spec);
  return float4(min(lit, float3(1.0)), vert.color.a);
}
