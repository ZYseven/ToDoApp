#version 460 core
#include <flutter/runtime_effect.glsl>
uniform vec2 size;
uniform sampler2D source;
out vec4 color;
void main(){
  vec2 uv=FlutterFragCoord().xy/size;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y=1.0-uv.y;
#endif
  vec2 p=(uv-0.5)*size;
  vec2 axis=max(size*0.5-vec2(min(size.x,size.y)*0.5),vec2(0.0));
  vec2 radial=p-clamp(p,-axis,axis);
  float dist=clamp(length(radial)*2.0/min(size.x,size.y),0.0,1.0);
  float edge=smoothstep(0.66,1.0,dist);
  vec2 offset=radial/size*(0.04+0.24*edge*edge);
  vec2 d=1.4/size;
  vec4 c=texture(source,uv-offset);
  vec4 soft=0.25*(texture(source,uv-offset+d)+texture(source,uv-offset-d)+texture(source,uv-offset+vec2(d.x,-d.y))+texture(source,uv-offset+vec2(-d.x,d.y)));
  c=mix(c,soft,0.65);
  c.r=mix(c.r,texture(source,uv-offset*1.08).r,edge);
  c.b=mix(c.b,texture(source,uv-offset*0.92).b,edge);
  color=vec4(c.rgb+vec3(0.14*pow(edge,4.0)*c.a),c.a);
}
