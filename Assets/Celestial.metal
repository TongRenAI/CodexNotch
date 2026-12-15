// Additional scenes in CodexNotch. Same short-edge units and time as Fireworks.metal.
// Positions are functions of absolute time, shared across all connected screens.
float cnEnvelope(float t) { return smoothstep(0.0,1.1,t)*smoothstep(0.0,1.38,8.0-t); }
float cnRand(uint x) {
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
    return float(x & 0x00ffffffu)*(1.0/16777216.0);
}
float2 cnRotate(float2 p, float a) {
    float s = sin(a), c = cos(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}

// A folded ribbon of light. The magnetic field tips with screen position.
// Different optical depths, lead edges and ray frequencies for each curtain.
vertex Raster auroraVertex(uint v [[vertex_id]], uint i [[instance_id]], constant float4 &frame [[buffer(0)]]) {
    float u = float(v/2)/512.0, h = (v & 1) ? 1.0 : -0.085;
    float k = float(i), t = frame.z;
    float x = (u-0.5)*1.28, phase = k*2.13;
    float z = 0.5+0.5*sin(9.5*x+t*0.57+phase);
    float arc = sin(x*7.5-0.42*t+phase)*0.089 + 0.054*cos(x*13.0+0.45*t-0.73*k);
    float ripple = 0.019*sin(x*24.0-0.8*t+3.0*z)+0.008*cos(49*x+t*0.63+phase);
    float base = 0.52+0.085*k + arc + ripple -0.060*cos(2.8*x+t*0.44);
    float curtainHeight = (0.22+0.14*z+0.048*sin(14*x-t+phase))*min(frame.y,1020.0);
    float2 p = float2(0.5+x,base)*frame.xy + float2(-0.28*x+0.05*sin(t*0.35+k),1.0)*curtainHeight*h;
    float opening = smoothstep(-0.28,0.35,t*0.45-abs(x)*0.89-0.14*k);
    float alpha = cnEnvelope(t)*opening*(1-smoothstep(0.41,0.61,abs(x)))*(0.94-0.16*k);
    return Raster{clip(p,frame.xy),float2(x,h),float4(z,k,t,alpha),float2(0)};
}
fragment float4 auroraFragment(Raster in [[stage_in]]) {
    float x = in.uv.x, h = in.uv.y, z = in.color.x, k = in.color.y, t = in.color.z;
    float a = x +0.026*sin(15*x-t*0.64+2*k)+0.009*cos(35*x+0.6*t+k)+0.0012*h;
    float beam = 0.5+0.5*sin(178*a+2.2*sin(80*a-0.8*t)+k*4.7+1.4*t);
    float silk = 0.5+0.5*cos(493*a-0.65*t+sin(301*a+2.9*k));
    float fine = 0.5+0.5*cos(1064*a+2.2*silk+k*3.4+t*1.1);
    float ray = 0.16+0.33*beam+0.26*silk+0.17*fine+0.10*sin(65*a+0.75*t);
    float fade = smoothstep(-0.052,0.014,h)*(1-smoothstep(0.48,0.98,h));
    float lip = exp(-abs(h-0.014)*34.0)*0.40 + exp(-abs(h)*9.0)*0.35;
    float body = exp(-max(0.0,h)*3.6)*(0.37+1.18*ray)*fade;
    float3 green = float3(0.07,1.0,0.71), blue = float3(0.13,0.61,1.0);
    float3 violet = float3(0.61,0.23,1.0), rose = float3(0.98,0.24,0.76);
    float hue = 0.5+0.5*sin(x*9.2+k*1.45-t*0.55+0.5*z);
    float3 low = mix(green,blue,smoothstep(0.0,0.94,hue));
    low = mix(low,violet,smoothstep(0.74,1.0,hue)*0.72);
    float3 high = mix(violet,rose,0.55*z);
    float3 rgb = mix(low,high,smoothstep(0.04,0.79,h+0.11*beam));
    float energy = in.color.w*(0.27+0.63*z+0.11*beam)*smoothstep(-0.085,-0.009,h);
    float3 color = rgb*(0.59*body+0.46*lip)+mix(low,float3(0.72,1.0,1.0),0.55)*lip*0.37;
    return light(color,energy);
}

// The disk, horizon and orbital dust all share a moving camera and inclination.
float cnRoll(float t) { return 0.30+0.12*sin(t*0.79-1.25); }
float cnTilt(float t) { return 0.35+0.105*cos(t*0.82); }
float cnScale(float t) {
    return (0.32+0.68*smoothstep(0.0,1.86,t)) * (1.0+0.035*sin(t*2.14)+0.18*smoothstep(6.35,8.0,t));
}
float2 cnCenter(float2 world,float t) {
    return world*0.5+float2(19*sin(t*0.8),22+13*cos(t*0.93));
}
vertex Raster orbitVertex(uint v [[vertex_id]],constant float4 &frame [[buffer(0)]]) {
    float t = frame.z;
    float2 q = cornerAt(v)*float2(2.03,1.15);
    float2 p = cnCenter(frame.xy,t)+cnRotate(q,cnRoll(t))*266*cnScale(t);
    return Raster{clip(p,frame.xy),q,float4(t,cnTilt(t),cnEnvelope(t),0),float2(0)};
}
float cnBand(float v,float width) { float d = v/width; return exp(-d*d); }
fragment float4 orbitFragment(Raster in [[stage_in]]) {
    float2 p = in.uv;
    float t = in.color.x, tilt = in.color.y, fade = in.color.z;
    float d = length(p);
    float angle = atan2(p.y,p.x+0.000001);
    float horizon = 0.296 + 0.003*sin(4.0*angle+2.0*t);
    float rim = d-horizon;
    float3 ice = float3(0.16,0.61,1.0), blue = float3(0.22,0.30,1.0);
    float3 honey = float3(1.0,0.54,0.13), sun = float3(1.0,0.84,0.52);
    float side = smoothstep(-0.56,0.49,p.x);
    float3 palette = mix(ice,honey,side);
    float2 q = float2(p.x,(p.y+0.024*sin(p.x*4+t))/tilt);
    float r = length(q), phi = atan2(q.y,q.x+0.00001);
    float spin = t*1.12*rsqrt(max(0.25,r*r*r));
    float spiral = phi-spin+4.1*log(max(0.18,r));
    float swirl = 0.5+0.5*cos(4.0*spiral+1.2*sin(spiral*3+2.0*r));
    float filaments = 0.5+0.5*sin(96*r+5.0*spiral+3.5*sin(27*r+2*phi));
    float intensity = (0.25+0.58*swirl+0.17*filaments);
    float feather = (1-smoothstep(0.69,1.69,r))*smoothstep(0.30,0.55,r);
    float silhouette = mix(1.0,smoothstep(-0.005,0.018,rim),smoothstep(-0.04,0.055,p.y));
    float3 lightDisk = mix(blue,honey,side)*intensity*feather*0.8;
    // High-energy ion stream and separate fine warm/cool orbital splines.
    float3 rings = float3(0);
    for(int j=0;j<5;j++) {
        float k=float(j);
        float dist = r-(0.53+0.166*k+0.039*sin(3*phi+1.4*t+k*0.93)+0.019*cos(5*phi+k+t));
        float head = 0.5+0.5*cos(phi-t*(1.6-0.16*k)+k*2.23);
        float amp = 0.08+0.95*powr(saturate(head),3.0);
        float3 tint = mix(k<2.0 ? ice:blue,sun,side);
        rings += amp*(tint*(cnBand(dist,0.028)*0.38+cnBand(dist,0.09)*0.12)
                  +mix(tint,float3(1),0.4)*cnBand(dist,0.0065)*0.88);
    }
    float3 disk = (lightDisk+rings)*silhouette;
    // Eclipsed center with a narrow, uneven backlit rim and secondary lensed arc.
    float back = smoothstep(-0.1,0.23,p.y);
    float arc = length(float2(p.x*0.88,p.y+0.092))-0.48;
    float gleam = 0.6+0.4*cos(angle+0.6*t);
    float3 edge = mix(palette,sun,0.32)*(0.75*exp(-abs(rim)*32.0)+0.30*exp(-abs(rim)*9.0));
    edge += mix(palette,float3(1),0.62)*cnBand(rim,0.007)*1.4;
    edge += mix(ice,honey,side)*(cnBand(arc,0.009)*0.49+cnBand(arc,0.06)*0.31)*back;
    edge *= (0.5+0.6*gleam);
    float flare = cnBand(p.y-0.035,0.003)*exp(-1.5*abs(p.x))*(0.24+0.17*sin(t*1.7));
    float3 rgb = disk+edge+flare*palette*smoothstep(0.27,0.4,d);
    float4 glow = light(rgb,fade);
    float core = (1.0-smoothstep(-0.037,0.006,rim))*0.72*fade;
    glow.a += core*(1-glow.a);
    return glow;
}

// The aurora uses twinkling stars and long diagonal meteors. For the eclipse
// use many short tangents to true 3D orbits, with radius-dependent velocity.
vertex Raster dustVertex(uint v [[vertex_id]],uint i [[instance_id]],
                         constant float4 &frame [[buffer(0)]],constant uint &mode [[buffer(2)]]) {
    float a=cnRand(i*7+1), b=cnRand(i*7+2), c=cnRand(i*7+3);
    float d=cnRand(i*7+4), e=cnRand(i*7+5), f=cnRand(i*7+6);
    float2 unit=cornerAt(v), p, axis=float2(1,0);
    float t=frame.z, width=1, radius=1, glow=cnEnvelope(t), kind=0;
    float3 color=float3(1.0);
    if ((mode==0 && i>=46) || (mode==1 && i<460)) {
        float z=0.32+0.68*c;
        p=float2(a,b)*frame.xy+float2(6*t*d,7.5*t)*z;
        float wave=0.5+0.5*sin(5.1*b+t*(1.4+3.1*a)+i);
        color=mix(float3(0.43,0.67,1),float3(1.0,0.93,0.76),d*d);
        width=max(0.45*frame.w,(0.39+1.61*powr(c,8.0))*z);
        radius=width;
        glow*=0.23+0.69*wave;
        if (mode==1) glow*=smoothstep(80.0,105.0,length(p-cnCenter(frame.xy,t)));
        kind=c>0.962 ? 2.0:0.0;
    } else if (mode==0) {
        float age=t-(0.13+6.65*(float(i)+d)/46.0);
        float life=0.56+0.81*b, u=age/life;
        if (u<=0 || u>=1) return hidden();
        float bright=i%6==0 ? 1.0:0.0;
        axis=normalize(float2(-1.0,-0.52-0.36*c));
        float2 origin=float2(0.1+a*1.18,0.64+0.51*e)*frame.xy;
        float speed=(0.52+0.45*f)*min(1000.0,frame.y);
        p=origin+axis*age*speed;
        width=(0.7+1.1*d)+bright*0.84;
        radius=min(25.0+140.0*b+bright*62.0,age*speed*0.79);
        glow*=smoothstep(0.0,0.15,u)*smoothstep(0.0,0.36,1-u)*(0.48+bright*0.72);
        color=mix(float3(0.48,0.96,1.0),float3(1.0,0.74,0.96),f);
        kind=1;
    } else {
        float tilt=cnTilt(t);
        float r=0.39+1.16*(a*a*0.82+0.18*d);
        float theta=6.283185*b+1.12*t*rsqrt(r*r*r);
        float fall=1+0.45*(1-smoothstep(0.18,2.1,t));
        float departure=smoothstep(5.8+0.55*d,8.0,t);
        r*=fall+departure*(0.7+f);
        float s=sin(theta), cs=cos(theta);
        float spread=(c-0.5)*(0.018+0.43*powr(e,4.0));
        float z=r*s*sqrt(1-tilt*tilt);
        float perspective=1/(1+0.15*z);
        float2 local=float2(r*cs,r*s*tilt+spread-0.024*sin(r*cs*4+t));
        float rot=cnRoll(t);
        float2 off=cnRotate(local,rot)*perspective;
        p=cnCenter(frame.xy,t)+off*266*cnScale(t);
        if (z>0 && length(off)<0.30) return hidden();
        axis=normalize(cnRotate(float2(-s,cs*tilt),rot));
        color=mix(float3(0.23,0.59,1.0),float3(1.0,0.61,0.22),smoothstep(-0.52,0.52,local.x));
        color=mix(color,float3(1.0),0.58*powr(f,4.0));
        width=max(0.39*frame.w,(0.37+1.18*powr(d,6.0))*perspective);
        radius=width;
        glow*=0.21+0.74*e*(0.65+0.35*sin(3.61*t+a*27.17));
        if (i%9==0) { radius=6+20*e; kind=1; }
        if (i%103==0) { kind=2; width*=2.05; radius=width; glow*=1.75; }
    }
    float2 q=unit*6.5;
    float2 offset=q*width;
    if(kind==1) {
        offset.x=(unit.x>0 ? width*6.5:-radius);
        q.x=offset.x/max(0.001,radius);
    }
    float2 delta=axis*offset.x+float2(-axis.y,axis.x)*offset.y;
    return Raster{clip(p+delta,frame.xy),q,float4(color,glow),float2(kind,radius/width)};
}
fragment float4 dustFragment(Raster in [[stage_in]]) {
    float2 q=abs(in.uv);
    float alpha=in.color.a;
    if (in.extra.x==1.0) {
        float d2=dot(float2(q.x*in.extra.y,q.y),float2(q.x*in.extra.y,q.y));
        float taper=powr(saturate(1.0-q.x),1.83);
        float trail=(0.62*exp(-1.8*q.y*q.y)+0.21*exp(-0.18*q.y*q.y))*taper;
        if (in.uv.x>0) trail*=exp(-1.3*d2);
        float v=1.35*exp(-1.35*d2)+0.54*exp(-0.18*d2);
        return light(mix(in.color.rgb,float3(1),saturate(v*0.64)),alpha*(v+trail));
    }
    float d2=dot(q,q);
    float pulse=1.4*exp(-1.43*d2)+0.29*exp(-0.25*d2);
    if (in.extra.x==2.0) pulse+=exp(-min(q.x,q.y)*4.6-max(q.x,q.y)*0.41)+0.21*exp(-0.086*d2);
    return light(in.color.rgb,alpha*pulse);
}
