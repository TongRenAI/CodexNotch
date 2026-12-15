#include <metal_stdlib>
using namespace metal;

struct Spark { float4 center, origin, speed, tint, style; };
struct Raster {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float2 extra;
};

float4 clip(float2 p, float2 world) {
    return float4(2.0*p/world-1.0,0,1);
}
float2 cornerAt(uint index) {
    return float2((index & 1u) ? 1.0 : -1.0,(index & 2u) ? 1.0 : -1.0);
}
Raster hidden() {
    return Raster{float4(3,3,0,1),float2(0),float4(0),float2(0)};
}
float4 light(float3 rgb, float gain) {
    // Premultiplied alpha keeps soft colored halos on a transparent CAMetalLayer.
    float3 value = saturate(rgb*gain);
    return float4(value,saturate(max(value.r,max(value.g,value.b))*1.14));
}
vertex Raster moonVertex(uint vid [[vertex_id]], constant float4 &frame [[buffer(0)]]) {
    float2 q = cornerAt(vid)*1.95;
    float2 center = frame.xy*float2(0.81,0.855);
    float alpha = smoothstep(0.0,1.35,frame.z)*smoothstep(0.0,1.48,8.0-frame.z);
    return Raster{clip(center+q*49.6,frame.xy),q,float4(alpha),float2(0)};
}
fragment float4 moonFragment(Raster r [[stage_in]], texture2d<float> moon [[texture(0)]]) {
    constexpr sampler tex(coord::normalized, address::clamp_to_zero, filter::linear);
    float2 uv = float2(0.5)+r.uv*float2(0.5,-0.5)/1.065;
    float4 m = moon.sample(tex,uv)*0.9;
    float d = length(r.uv);
    float aura = 0.11*exp(-5.6*abs(d-0.98))*(1.0-smoothstep(1.5,1.94,d));
    float rim = 0.11*exp(-58.0*abs(d-1.008));
    float4 halo = float4(0.66,0.78,1,1)*aura + float4(0.21,0.26,0.34,1)*rim;
    return r.color.a*(m+halo*(1-m.a));
}

// Analytic linear drag, gravity, perspective, and a gentle crosswind. This gives
// the same path at any refresh rate and for every point sampled along a trail.
float3 project(Spark p, float t, float2 world, int mode) {
    float2 base = p.center.xy*world;
    if (mode == 3) {
        float q = saturate(t/p.center.w), u = 1-q;
        float x = p.origin.x*(u+0.19*sin(q*M_PI_F));
        return float3(base+float2(x,-base.y*u*(0.33+0.67*u)),1);
    }
    float k = p.origin.w;
    float travel = (1-exp(-k*t))/k;
    float3 point = p.origin.xyz + p.speed.xyz*travel;
    if (mode == 7) { point.y += p.origin.y*(world.y-1); }
    point.y -= p.speed.w*(t-travel)/k;
    point.x += (3.3+1.9*sin(p.style.y))*t*t;
    float depth = 1250/(1250+point.z);
    return float3(base+point.xy*depth,depth);
}
float luminosity(Spark p, float age, float now, int mode) {
    float f = saturate(age/p.center.w);
    float fade = smoothstep(0.0,0.031,age)*(1.0-smoothstep(0.54,1.0,f));
    if (mode == 2) fade = smoothstep(0.0,0.042,age)*powr(max(0.0,1-f),2.4);
    if (mode == 3) fade = smoothstep(0.0,0.055,age);
    float phase = age*(18+7*sin(p.style.y))+p.style.y*4;
    if (mode == 1 || mode == 7) fade *= 0.31+0.79*powr(0.5+0.5*sin(phase),2.0);
    else if (mode == 5) fade *= 0.86 + 0.14*sin(phase);
    else if (mode == 0) fade *= 0.92 + 0.08*sin(phase);
    return fade*p.style.w*smoothstep(0.0,0.61,8-now);
}
vertex Raster headVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                         constant float4 &frame [[buffer(0)]], device const Spark* sparks [[buffer(1)]]) {
    Spark p = sparks[iid];
    float age = frame.z-p.center.z;
    if (age < 0 || age >= p.center.w) return hidden();
    int mode = int(p.style.z);
    float3 point = project(p,age,frame.xy,mode);
    float2 q = cornerAt(vid);
    float size = max(0.72*frame.w,p.tint.w*point.z);
    float rad = mode == 2 ? 3.3 : 6.7;
    float brightness = luminosity(p,age,frame.z,mode);
    float star = mode == 3 ? 1.0 : 0.06;
    if (mode == 1 || mode == 7) {
        star = smoothstep(0.75,1.0,brightness);
    }
    return Raster{clip(point.xy+q*(rad*size),frame.xy),q*rad,float4(p.tint.xyz,brightness),float2(mode,star)};
}
fragment float4 headFragment(Raster r [[stage_in]]) {
    float d2 = dot(r.uv,r.uv);
    if (r.extra.x == 2.0) {
        float glow = 1.58*exp(-7.2*d2)+0.48*exp(-1.13*d2)+0.075*exp(-0.38*d2);
        return light(mix(r.color.rgb,float3(1),0.55*exp(-5*d2)),r.color.a*glow);
    }
    float2 q = abs(r.uv);
    float points = exp(-min(q.x,q.y)*5-max(q.x,q.y)*0.48)*r.extra.y;
    float bright = exp(-1.32*d2);
    float aura = exp(-0.25*d2)*0.42 + exp(-0.081*d2)*0.163;
    float3 rgb = mix(r.color.rgb,float3(1),0.70*bright);
    return light(rgb,r.color.a*(bright*1.43+aura+points));
}
vertex Raster trailVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                          constant float4 &frame [[buffer(0)]], device const Spark* sparks [[buffer(1)]]) {
    Spark p = sparks[iid];
    float age = frame.z-p.center.z;
    if (age <= 0 || age >= p.center.w || p.style.x == 0) return hidden();
    int mode = int(p.style.z);
    float u = float(vid/2)/11;
    float side = (vid & 1u) ? 1.0 : -1.0;
    float t = age-u*min(age,p.style.x);
    float3 point = project(p,t,frame.xy,mode);
    float2 delta = project(p,t+0.01,frame.xy,mode).xy-point.xy;
    float2 normal = float2(-delta.y,delta.x)*rsqrt(max(dot(delta,delta),0.000001));
    float thickness = max(0.46*frame.w,p.tint.w*point.z*(1.0-u*0.76));
    float2 pos = point.xy + side*normal*thickness*2.3;
    float gain = luminosity(p,age,frame.z,mode);
    float3 color = p.tint.xyz;
    if (mode == 5 || mode == 3) color = mix(color,float3(1.0,0.36,0.09),u*0.74);
    return Raster{clip(pos,frame.xy),float2(side,u),float4(color,gain),float2(p.style.y,float(mode))};
}
fragment float4 trailFragment(Raster r [[stage_in]]) {
    float x = r.uv.x, along = r.uv.y;
    float core = exp(-20*x*x);
    float halo = exp(-4.5*x*x);
    float end = powr(max(0.0,1-along),1.15);
    float strength = r.extra.y == 5.0 ? 1.11 : 1.04;
    float3 color = mix(r.color.rgb,float3(1.0),core*0.31*end);
    return light(color,(0.72*core+0.38*halo)*end*r.color.a*strength);
}
