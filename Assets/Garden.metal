// Three studies of a brief bloom. A perspective camera faces -Z. A short
// edge measures 800 units, and every moving object uses the same eight seconds.
constant float magicTau = 6.28318530718;
float3 rollX(float3 p,float a) { return float3(p.x,cnRotate(p.yz,a)); }
float3 rollY(float3 p,float a) { float2 xz=cnRotate(p.xz,a);return float3(xz.x,p.y,xz.y); }
float3 rollZ(float3 p,float a) { return float3(cnRotate(p.xy,a),p.z); }
float4 magicProject(float3 p,float2 screen) {
    float scale=1420.0/max(560.0,1420.0-p.z);
    return float4(2.0*scale*p.xy/screen,0.5-p.z/1800.0,1.0);
}
float4 gardenLens(float3 p,float2 screen,uint mode) {
    float4 lens=magicProject(p,screen);
    // A tighter group on upright displays keeps both side flowers in view.
    if(mode==1) lens.xy*=min(1.0,screen.x/1080.0);
    return lens;
}
float glintNoise(float2 p) {
    float3 v=fract(p.xyx*float3(0.1031,0.103,0.0973));
    v+=dot(v,v.yzx+33.33);
    return fract((v.x+v.y)*v.z);
}
float silkNoise(float2 p) {
    float2 a=floor(p), b=fract(p);
    b=b*b*(3.0-2.0*b);
    return mix(mix(glintNoise(a),glintNoise(a+float2(1,0)),b.x),
               mix(glintNoise(a+float2(0,1)),glintNoise(a+1),b.x),b.y);
}
float silkMist(float2 p) {
    float n=0;
    float amp=.534;
    for(int j=0;j<4;j++) {
        n+=silkNoise(p)*amp;
        p=float2(p.x*1.86+p.y*1.113,p.y*1.86-p.x*1.113)+4.731;
        amp*=.488;
    }
    return n;
}
float4 wash(float3 color,float opacity) { return float4(saturate(color),1)*saturate(opacity); }
float4 overWash(float4 under,float4 paint) { return under*(1.0-paint.a)+paint; }
float3 bezier(float3 a,float3 b,float3 c,float3 d,float s) {
    float r=1-s;
    return (a*r+3*b*s)*r*r+(3*c*r+d*s)*s*s;
}

// Wind carries the last embers towards the changing rim of the eclipse.
float2 eclipseCenter(float w,float t) {
    return float2(min(1500.0,w)*.161*(1-smoothstep(3.57,6.73,t)),53+79*smoothstep(.21,3.6,t)+59*smoothstep(4.32,7.25,t));
}
float eclipseRadius(float t) {
    return 91+67*smoothstep(.1,3.04,t)-52*smoothstep(4.21,6.7,t)+14*cnBand(t-6.44,.258);
}
// Water, eclipse and ink on paper use different spatial rhythms.
// Retain the unpainted parts of the screen as negative space.
vertex Raster veilVertex(uint v [[vertex_id]],constant float4 &frame [[buffer(0)]],constant uint &mode [[buffer(2)]]) {
    float2 q=cornerAt(v);
    return Raster{float4(q,0.95,1),q*frame.xy*.5,frame,float2(float(mode),0)};
}
float ridge(float x,float shift) {
    float u=x*.0057+shift;
    return 98*silkNoise(float2(u,shift))+45*silkNoise(float2(2.48*u,41+shift))
          +23*silkNoise(float2(6.7*u,23+shift))+11*silkNoise(float2(16*u,2+shift))
          +5*silkNoise(float2(39*u,9.1+shift))+3*silkNoise(float2(88*u,.1+shift));
}
fragment float4 veilFragment(Raster r [[stage_in]], texture2d<float> moon [[texture(0)]]) {
    float2 p=r.uv, s=r.color.xy;
    float t=r.color.z, w=min(1500.0,s.x);
    float fade=cnEnvelope(t), x=p.x, y=p.y;
    uint mode=uint(r.extra.x+.5);
    if(abs(y)>517 && mode!=2) return float4(0);
    fade*=1-smoothstep(363.0,516.0,abs(y));
    if (mode==0) {
        float2 m=p-float2(w*.239,196+4*t);
        float d=length(m), softness=cnBand(d,129);
        float2 a=p*float2(.005,.014)-float2(t*.097,2.37);
        float mist=silkMist(a);
        float dist=length((p+float2(65,3))*float2(.83,1.04));
        float veil=.39*(1-smoothstep(125.0,416.0,dist))*(.35+mist);
        float ray=1.0+sin((m.x-m.y*.73)*.057+1.5*sin(.021*m.x-.32*t))*.15;
        float c=cnBand(y-97-x*.34,164)*ray;
        float4 outColor=wash(float3(.03,.095,.163)+float3(.12,.28,.42)*(mist*mist+.27*c),veil);
        outColor=overWash(outColor,wash(float3(.39,.72,.97),softness*(.34+.15*mist)));
        if (d<71) {
            constexpr sampler tex(coord::normalized, address::clamp_to_zero, filter::linear);
            float4 l=moon.sample(tex,.5+m*float2(1,-1)/132.0);
            float3 luma=mix(float3(.57,.77,.87),float3(1.02,1.07,1.1),l.rgb);
            outColor=overWash(outColor,wash(luma,l.a*.95));
        }
        float snow=cnBand(m.y+18+13*sin(.008*x),37)*cnBand(m.x,230);
        outColor=overWash(outColor,wash(float3(.31,.51,.68),snow*smoothstep(.37,.77,mist)*.84));
        if (y < -160) {
            float2 wp=p+float2(83,270);
            float perspective=wp.y*5.3;
            float water=silkNoise(float2(x*.052+t*.34,y*1.71));
            float radius=length(float2(wp.x,perspective))+5*water;
            float wave=0;
            for(int j=0;j<5;j++) {
                float k=float(j);
                float h=radius-57-k*48.5-31*t+sin(.017*x+k*2)*13;
                wave+=cnBand(h,2.0+k*.27)+.24*cnBand(h-7,5);
            }
            float flicker=cnBand(m.x+93,51+.58*abs(wp.y))*cnBand(wp.y+8,86);
            float shimmer=smoothstep(.56,.93,water)*flicker;
            float line=wave*cnBand(radius,351)*(.093+.68*water)*(.67+.47*sin(.028*x+.79*t));
            float pool=cnBand(wp.y,56)*cnBand(wp.x,w*.43);
            // Faint reflections and uneven contact rings soften the water line.
            float2 drop=wp+float2(2,-1);
            float contact=length(float2(drop.x,drop.y*5.4))+2.22*water;
            float around=cnBand(contact-34-3*sin(2.4*t),3.6)+.66*cnBand(contact-12-2*sin(3*t),2.9);
            float reflection=cnBand(wp.x+7*sin(wp.y*.09)+14*(water-.5),9+abs(wp.y)*.19)
                            *cnBand(wp.y+13,51)*smoothstep(0.0,2.0,-wp.y);
            shimmer+=(around*water*.43+reflection*(.07+.31*water))*(1-smoothstep(5.9,7.3,t));
            outColor=overWash(outColor,wash(float3(.19,.41,.52),pool*(.05+water*.14)));
            outColor=overWash(outColor,wash(float3(.59,.86,1),line+.73*shimmer));
        }
        return outColor*fade;
    }
    if (mode==1) {
        float2 m=p-eclipseCenter(w,t);
        float d=length(m), a=atan2(m.y,m.x);
        float dark=cnBand(length((p+float2(24,22))*float2(.68,1)),246);
        float cloud=silkMist(p*float2(.007,.014)-float2(.18*t,.064*t)+4);
        float fire=silkMist(float2(.023*d-t*.23,a*8)+cloud);
        float radius=eclipseRadius(t);
        float field=d-radius;
        float glo=exp(-.020*abs(field));
        float corona=(1-smoothstep(0.0,47.0,abs(field)))*fire;
        float line=cnBand(field,.93+2*fire);
        float4 sky=wash(float3(.074,.014,.044),dark*(.16+.57*cloud));
        sky=overWash(sky,wash(float3(.98,.071,.032)+float3(0,.17,.054)*fire,
                (glo*.51+.75*corona)*(.21+cloud)*smoothstep(-4.0,1.0,field)));
        sky=overWash(sky,wash(float3(.065,.009,.028)+.046*cloud, (1-smoothstep(-2.0,1.0,field))*.784));
        sky=overWash(sky,wash(float3(1,.364,.145)+.32*fire,line*(.47+fire*.38)));
        float haze=smoothstep(.35,.88,cloud)*cnBand(y+126-43*sin(.01*x),74)*cnBand(x,470);
        sky=overWash(sky,wash(float3(.72,.066,.058),.57*haze));
        float energy=smoothstep(4.11,6.44,t)*(1-smoothstep(6.68,7.97,t));
        float ring=cnBand(field-17*fire,14+54*fire)*(.38+.62*cloud);
        float surge=cnBand(field-48-296*smoothstep(6.43,7.86,t),13)*smoothstep(6.39,6.61,t);
        float3 heat=mix(float3(.989,.063,.009),float3(1,.831,.356),fire);
        sky=overWash(sky,wash(heat,energy*(ring*.568+surge*.413)));
        return sky*fade;
    }
    // Rose paper and a single open circle painted with a split brush.
    // The angular coordinate writes the stroke; the radius splits it into
    // irregular dry bristles, dark lacquer and gold leaf on the broken edges.
    float grain=glintNoise(floor(p*1.8));
    float blot=silkNoise(p*.043+8.4);
    float mist=silkMist(p*float2(.006,.012)+float2(.056*t,6.37));
    float falloff=length((p-float2(43,28))/float2(w*.609,352));
    float paper=1-smoothstep(.43,1.164,falloff+(mist-.51)*.286+blot*.031);
    float3 rose=mix(float3(.886,.497,.531),float3(1,.917,.812),mist);
    float4 ink=wash(rose+.086*(grain-.5),paper*(.101+.243*mist));
    float2 o=p-float2(.181*w,-42);
    float radius=min(208.0,.181*w);
    float d=length(o);
    float a=fract(.436-atan2(o.y,o.x)/magicTau);
    float flow=smoothstep(.42,3.37,t);
    float drawn=smoothstep(-.041,.013,flow-a)*(1-smoothstep(.883,.987,a));
    float pressure=smoothstep(.0,.043,a)*pow(1-a,.479);
    float offset=d-radius+9*sin(17*a)+11*sin(7*a+4.1);
    float feather=silkNoise(float2(offset*.39,a*14))*.69+silkNoise(float2(offset*.941,62*a))*.31;
    float width=(51+11*sin(a*46))*pressure+6.1;
    float brush=abs(offset)+(feather-.46)*47+3.2*grain+6.13*(blot-.49);
    float stroke=1-smoothstep(width-14,width+3,brush);
    float shine=cnBand(offset-8-21*pressure,11)+.721*cnBand(offset+17*pressure,2.16);
    float bronze=smoothstep(.32,.711,feather+.213*blot);
    float3 gold=mix(float3(.749,.318,.087),float3(.999,.923,.613),saturate(1.23*feather+.35*grain));
    float3 lacquer=mix(float3(.044,.019,.046),float3(.291,.087,.142),mist);
    float halo=cnBand(d-radius,68)*(.261+.313*blot);
    ink=overWash(ink,wash(rose,halo*drawn));
    ink=overWash(ink,wash(lacquer,stroke*drawn*(.63+.31*blot)));
    ink=overWash(ink,wash(gold,drawn*(.839*shine*(.42+bronze)+.61*bronze*stroke*grain)));
    float fiber=silkNoise(float2(offset*1.21,a*43));
    float split=cnBand(offset+width+11*fiber,2.39)+.716*cnBand(offset+width+13.3,1.191);
    ink=overWash(ink,wash(gold,drawn*split*.71));
    float atTip=cnBand(offset,width+6)*cnBand(a-flow,.021)*smoothstep(.61,1.19,t);
    ink=overWash(ink,wash(float3(1,.846,.473),atTip*.724));
    // Thin bands of drifting ink below the bough.
    float h=y+161-44*sin(5*x/w-.49*t)-.094*x;
    float cloud=silkNoise(float2(.013*x-.068*t,h*.079+mist));
    float sweep=cnBand(h+53*(mist-.51),87)*cnBand(x+86,426);
    ink=overWash(ink,wash(lacquer,sweep*(.146+.531*cloud*cloud)));
    float dust=smoothstep(.841,.998,grain)*smoothstep(.429,.697,blot);
    ink=overWash(ink,wash(gold,dust*(sweep+drawn*halo)*.674));
    return ink*fade;
}

// Root, opening and perspective are shared by a flower and all of its filaments.
float3 queenRoot(float t) {
    return float3(-93+15*sin(t*.88),-45-112*(1-smoothstep(.1,2.94,t))-48*smoothstep(5.6,7.9,t),33+11*t);
}
float3 queenAxis(float3 q,float t) {
    return rollZ(rollX(rollZ(q,t*.119),-1.24+.13*sin(t*.69)),-.245+.079*cos(1.25*t));
}
float lilyDelay(uint plant) {return plant==1 ? .0:(plant==0 ? .419:1.058);}
float3 lilyRoot(uint plant,float t) {
    float3 origin=plant==0 ? float3(-39,-68,84) : (plant==1 ? float3(-452,-164,-202) : float3(387,-216,-96));
    float s=plant==0 ? 1.0:(plant==1 ? .63:.53);
    float grow=smoothstep(.071,1.59,t-lilyDelay(plant));
    return origin+s*float3(15*sin(t*1.67+plant*2),-203*(1-grow),0);
}
float lilyScale(uint plant) { return plant==0 ? 1.0:(plant==1 ? .66:.52); }
float3 umbel(float3 q,uint floret,float t) {
    uint plant=floret/6;
    float time=t-lilyDelay(plant);
    float turn=1.73*smoothstep(.0,2.68,time)+1.74*smoothstep(3.27,5.74,time);
    float angle=float(floret%6)*magicTau/6+.22+.14*sin(.62*t)+(plant==1 ? -turn:turn);
    float tilt=.54+.497*cnRand(floret*5+178);
    float emergence=smoothstep(.34,1.89,time);
    float3 p=rollY(q,-.13);
    p=rollX(p,-tilt+.07*sin(t*2+float(floret)));
    p+=float3(0,79+21*cnRand(51+floret),34)*emergence;
    p=rollZ(p,angle);
    p=rollZ(rollX(p,-1.23),.205*cos(2.83*plant+1)+.06*sin(t*1.5));
    return lilyRoot(plant,t)+lilyScale(plant)*p;
}
float pastAsh(float t,uint floret) {
    return max(0.0,t-3.617-.601*cnRand(floret*475+73)-.912*lilyDelay(floret/6));
}

// A main ink stroke, six lateral branches and eighteen fine sprays. Nodes on
// the same Bezier path also anchor the growing buds. No screen-space sprites.
float3 sakuraBough(float f,float2 screen,float t) {
    float w=screen.x;
    float3 p=bezier(float3(-.56*w,95,-62),float3(-.30*w,-21,65),
                    float3(-.167*w,252,6),float3(.204*w,249,-11),f);
    p.y+=16*sin(f*17.5)+6.4*sin(42*f+1.2)+1.4*sin(138*f)+3*f*sin(.99*t+f*5);
    p.x+=4*sin(54*f+4);
    return p;
}
float3 sakuraArm(uint j,float f,float2 screen,float t) {
    float u=.14+float(j)*.136;
    float3 b=sakuraBough(u,screen,t);
    float dir=j==1 || j==3 ? 1.0:-1.0;
    float3 d=float3(min(221.0,.178*screen.x),dir*(141+58*cnRand(j+17)),148*cnRand(j*23+1)-47);
    if (j==0) d.xy=float2(156,-192);
    if (j==1) d.xy=float2(63,161);
    if (j==4) d.xy=float2(186,-215);
    if (j==3) d.xy=float2(128,117);
    if (j==5) d.xy=float2(223,-99);
    float3 p=bezier(b,b+d*float3(.17,.71,.17),b+d*float3(.65,.59,.73),b+d,f);
    p.y+=f*(14*sin(f*6+j)+4*sin(20*f)+4*sin(1.61*t+j));
    p.x+=f*(6*sin(11*f+3*j)+2*sin(35*f));
    return p;
}
float3 sakuraTwig(uint i,float f,float2 s,float t) {
    if(i==0) return sakuraBough(f,s,t);
    if(i<=6) return sakuraArm(i-1,f,s,t);
    uint n=i-7;
    float3 b=sakuraArm(n/3,.27+.291*(n%3),s,t);
    float a=1.2+cnRand(i*81+24)*1.2;
    if(n%2==0) a=-a+.47;
    float3 d=float3(cos(a),sin(a),cnRand(i*413)-.34)*(56+cnRand(i*381+73)*62);
    d.x+=32;
    return b+d*f+float3(13*sin(f*4.7),8*sin(f*2.87)+3*f*sin(1.82*t+i),0);
}
float boughBirth(uint i) {
    if (i==0) return 0;
    if (i<=6) return .14+.146*float(i-1);
    return .37+.146*float((i-7)/3)+.167*float((i-7)%3);
}
float3 bloomNode(uint n,float2 s,float t) {
    uint i=1+n/3;
    return sakuraTwig(i,.51+.231*float(n%3),s,t);
}
float3 stemCurve(uint mode,uint plant,float u,float2 screen,float t) {
    if (mode==2) return sakuraTwig(plant,u,screen,t);
    if (mode==0) {
        float3 b=queenRoot(t);
        return bezier(float3(-84,-269,0),float3(-76,-235,1),b+float3(-53,-96,-19),b,u);
    }
    if (plant>=3) {
        uint n=plant-3;
        return mix(lilyRoot(n/6,t),umbel(float3(0),n,t),u);
    }
    float3 b=lilyRoot(plant,t);
    float k=float(plant)*2.93;
    return bezier(float3(b.x+80*cos(k),-471,b.z-42),b+float3(24,-198,-22),
                    b+float3(-27*cos(k+t*.46),-149,5),b,u);
}
vertex Raster branchVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                           constant uint &mode [[buffer(2)]]) {
    float t=frame.z,u=float(v/2)/96,side=(v&1) ? 1.0:-1.0;
    float age=t-boughBirth(i);
    if(mode==2) u*=smoothstep(0.0,i==0 ? 1.01:.58,age);
    float3 p=stemCurve(mode,i,u,frame.xy,t), p1=stemCurve(mode,i,u+.002,frame.xy,t);
    float2 tangent=p1.xy-p.xy;
    float2 norm=float2(-tangent.y,tangent.x)/max(.001,length(tangent));
    float rad=mode==0 ? 6+7*u*u : (i<3 ? 3.22*lilyScale(i) : 1.67*lilyScale((i-3)/6));
    if(mode==2) {
        rad=i==0 ? 20.8*pow(1.018-u,1.27):((i<7 ? 6.49:2.31)*(1.02-u));
        rad=(rad+.48)*(1+.15*sin(19*u+float(i))+.30*cnBand(fract(7*u)-.5,.102))+.26*sin(121*u);
    }
    p.xy+=norm*side*rad;
    float f=cnEnvelope(t);
    if (mode==0) f*=(1-smoothstep(5.54,7.18,t))*smoothstep(.0,.11,u);
    if (mode==1) {
        f*=1-smoothstep(5.26,7.33,t);
        if(i<3) f*=smoothstep(.0,.37,u);
    }
    if (mode==2) f*=smoothstep(0.0,.31,age)*(1-smoothstep(5.72,7.21,t));
    return Raster{gardenLens(p,frame.xy,mode),float2(side,u),float4(float(mode),i,rad,f),p.xy};
}
fragment float4 branchFragment(Raster q [[stage_in]]) {
    float x=q.uv.x, u=q.uv.y;
    uint mode=uint(q.color.x+.5);
    float ridgeLight=cnBand(x+.66,.27)+.28*cnBand(x-.87,.138);
    float alpha=q.color.w;
    if(mode==2) {
        float fiber=silkNoise(float2(x*11,u*38))+glintNoise(q.extra*1.2)*.35;
        alpha*=1-smoothstep(.87,1.12,abs(x)+.125*(fiber-.8));
        return wash(float3(.029,.033,.053)+.107*ridgeLight+.089*(fiber-.71),alpha);
    }
    float3 tint=mode==0 ? float3(.037,.122,.158):float3(.226,.016,.035);
    float3 edge=mode==0 ? float3(.215,.372,.414):float3(.55,.099,.065);
    return wash(tint*(1+.112*sin(39*x))+edge*ridgeLight,alpha);
}

struct PetalSample {
    float4 position [[position]];
    float3 world;
    float2 uv;
    float4 material; // flower, whorl or light bias, random seed, opacity
    float2 phase;
    float3 shadingNormal;
};
// Petal and pool share both the impact time and the projected contact
// point. The outer whorls fall first, the upright center is last to let go.
float queenStart(uint i) {
    float tier=i<12 ? 0:(i<28 ? 1:(i<44 ? 2:3));
    return 3.67+.362*tier+.855*cnRand(i*19+4);
}
float queenDescent(uint i) {return 1.112+.749*cnRand(i*51+3);}
float3 queenPool(uint i,float w) {
    float a=cnRand(i*642+11),b=cnRand(i*41+9);
    float z=381*b-169;
    float x=(a-.549)*min(w*.741,852.0);
    return float3(float2(x,-262-.154*z-18*sin(5.1*a))*(1-z/1420),z);
}
PetalSample queenPetal(float u,float h,uint i,float4 frame) {
    float t=frame.z;
    uint ring=i<12 ? 0:(i<28 ? 1:(i<44 ? 2:3));
    float tier=float(ring), n=float(i);
    float r=cnRand(i*194+337), f=cnRand(i*19+4), z=cnRand(i+108);
    float a=magicTau*(n+.28*r)/((ring==0 || ring==3) ? 12.0:16.0)+tier*2.39996;
    float open=smoothstep(.1+tier*.32+.45*r,2.58+.37*tier+.58*z,t);
    float start=queenStart(i),duration=queenDescent(i);
    float age=max(0.0,t-start);
    float drop=saturate(age/duration);
    float rest=max(.0,age-duration);
    float release=smoothstep(.0,1.0,drop);
    float lengthP=(ring==0 ? 305:(ring==1 ? 271:(ring==2 ? 232:184)))*(.774+.317*f);
    float width=(ring==0 ? 7.1:(ring==1 ? 28.6:(ring==2 ? 38.0:31.0)))*(.713+.433*z);
    float w=pow(max(0.0,sin(3.14159265*h)),.816)*(.69+.66*h);
    float offset=u*width*w;
    float3 A=float3(10,0,-13), B=float3(75,0,53), C=float3(57,0,.77*lengthP),D=float3(2,0,lengthP*.86);
    if(ring==0) {
        B=float3(71,0,18); C=float3(183,0,-18+64*r); D=float3(lengthP,0,-58+124*z);
    } else if(ring==1) {
        B=float3(58,0,38); C=float3(173,0,163+59*f); D=float3(lengthP,0,26+105*z);
    } else if(ring==2) {
        B=float3(48,0,44); C=float3(111,0,193+48*r); D=float3(lengthP*.84,0,126+67*z);
    } else {
        B=float3(11,0,27); C=float3(52,0,189); D=float3(91+30*r,0,lengthP);
    }
    float3 bud=bezier(A,float3(32,0,54),float3(56-tier*8,0,152),float3(7,0,203-tier*12),h);
    float3 p=mix(bud,bezier(A,B,C,D,h),open);
    float ruffle=.053*width*sin(h*26+r*33+u*1.7)+3.4*sin(h*14+8.5*f+2*u);
    float fold=width*w*(.31*u*u+.074*cos(u*7+z*3))+(u*u)*w*ruffle;
    float twist=((f-.5)*1.598+(z-.5)*1.42*h+.31*sin(9*h+r*33))*h+age*(.37+r);
    float angle=.92+.18*tier-open*h*(ring==0 ? 1.44:1.035)+.11*sin(h*9+33*z);
    float3 side=rollY(rollX(float3(0,offset,fold),twist),angle);
    p+=side;
    p.y+=h*h*((r-.5)*68+14*sin(5*h+t*.89+n*3)+5.4*sin(9*h+n));
    p.z+=h*h*open*(3*sin(h*7.1+12*z+t)+12*(r-.5));
    p=rollZ(p,a);
    float3 grow=queenAxis(p,t-age);
    float3 mid=queenAxis(rollZ((B+C)*.444+D*.12,a),t-age);
    float3 local=rollY(rollX(grow-mid,age*(1.7*f-1.05)),age*1.62);
    local=rollZ(local,age*(2.69*z-1.56))*(1-.725*release);
    float3 root=queenRoot(t-age)+mid;
    float3 landing=queenPool(i,frame.x);
    float3 center=mix(root,landing,release);
    float arc=sin(drop*M_PI_F);
    center.x+=arc*(63*sin(6*drop+17*z)+93*(r-.5));
    center.y=mix(root.y,landing.y,drop*drop)+arc*(31+37*r+19*sin(6*drop+n));
    center.z+=107*arc*sin(drop*4.18+21*f);
    float flat=smoothstep(.77,1.0,drop);
    local.y*=1-.873*flat;
    local.z*=1-.472*flat;
    center.xy+=float2(rest*14,1.3*sin(rest*7.2));
    float3 world=center+local;
    float alpha=cnEnvelope(t)*(1-smoothstep(.23,1.033,rest));
    return PetalSample{magicProject(world,frame.xy),world,float2(u,h),float4(0,tier,r,alpha),float2(t,age),float3(0)};
}

PetalSample lilyPetal(float u,float h,uint i,float4 frame) {
    uint n=i/6, k=i%6;
    float t=frame.z,f=cnRand(i+44),r=cnRand(i*151+3), seed=cnRand(n*414+2);
    float a=float(k)*magicTau/6+4.7*seed+.21*f;
    float opening=smoothstep(.37+.74*seed,2.21+.83*f,t-lilyDelay(n/6));
    float age=pastAsh(t,n);
    float curl=opening*(2.69+.74*f)+.09*sin(2.4*t+i);
    float len=(119+36*r)*(1-.37*smoothstep(.1,2.3,age));
    float l=h*len;
    float angle=h*curl;
    float radial=4+l*(1-cos(angle))/max(.03,angle);
    float z=l*sin(angle)/max(.03,angle);
    if(angle<.03) {radial=4+.5*l*angle; z=l;}
    float w=pow(max(.0,sin(h*3.14159)),.74)*(7.2+6.12*r)*(1+.115*sin(h*39+f*5));
    float3 p=float3(radial,7*sin(h*6.4+23*r)*h,z);
    float3 fringe=float3((.22*u*u+.19*u*u*sin(h*39+f*8+u*2))*w,u*w,0);
    p+=rollY(rollZ(fringe,.67*sin(h*6.13+t*.6+f*13)+h*(r-.5)), -angle);
    p=rollZ(p,a);
    float3 world=umbel(p,n,t);
    float alpha=cnEnvelope(t)*smoothstep(.16,.91,t-lilyDelay(n/6))*(1-smoothstep(1.67,2.13,age));
    return PetalSample{gardenLens(world,frame.xy,1),world,float2(u,h),float4(1,float(n/6),r,alpha),float2(t,age),float3(0)};
}

float3 sakuraPose(float3 p,uint n,float t) {
    float tilt=cnRand(778*n+27)*2.3-1.03;
    float yaw=cnRand(82*n+1)*2.6-1.29;
    return rollZ(rollY(rollX(p,tilt+.13*sin(t*.63+n)),yaw),float(n)*2.39996);
}
float budOrder(uint n) {
    uint j=n/3;
    return (j<6 ? float(j) : float((j-6)/3))*.196+.113*(n%3);
}
float cherryBirth(uint n) {return .391+.541*boughBirth(1+n/3)+budOrder(n)+.35*cnRand(n*3+43);}
float cherryFall(uint n) {return 3.21+1.01*budOrder(n)+.977*cnRand(n*23+17);}
// A descending crosswind curls up around the painted ring. The first
// and last points of the loop share a tangent with the two long sweeps.
float3 inkWind(float path,float w,float r,float z,float seed) {
    float radius=min(208.0,.181*w),scale=1+.472*(r-.5);
    float2 o=float2(.181*w,-42);
    float3 rim=float3(o.x,o.y-scale*radius,-141+286*z);
    float3 flow;
    if(path<.381) {
        float u=path/.381;
        flow=bezier(float3(-w*.62,167,66),float3(-w*.21,176,-31),
                    rim+float3(-.335*w,31,-72),rim,u);
    } else if(path<.89) {
        float h=(path-.381)/.509;
        float theta=magicTau*h;
        flow=rim+float3(scale*radius*sin(theta),scale*radius*(1-cos(theta)),145*sin(theta));
    } else {
        float u=(path-.89)*4.009;
        flow=rim+float3(w*.682*u,306*u*u,166*u);
    }
    float turbulence=path*19.6+13.1*seed;
    flow.x+=19*sin(turbulence+21*z);
    flow.y+=34*cos(turbulence)+(.5-z)*77;
    flow.z=clamp(flow.z,-425.0,421.0);
    return flow;
}
float cherrySize(uint n) { return 9.5+20.8*cnRand(n*19+326); }
PetalSample cherryPetal(float u,float h,uint i,float4 frame) {
    float t=frame.z;
    bool gust=i>=360;
    uint n=i/5;
    float r=cnRand(i*37+146),f=cnRand(i*13+41),z=cnRand(i+689);
    float age=max(0.0,t-cherryFall(n)-f*.69);
    float birth=cherryBirth(n), unfold=smoothstep(birth,birth+.73+f*.22,t);
    float radius=gust ? 4+24*r*r:cherrySize(n)*(.256+.744*unfold);
    float curve=sin(h*3.14159265);
    float w=pow(max(.0,curve),.566)*(.32+.413*h);
    float notch=h-.144*smoothstep(.63,1.0,h)*exp(-abs(u)*5.83);
    float3 p=float3(.074+notch, w*u,.42*notch*notch+.138*curve*u*u-.17*curve);
    p=rollX(p,(r-.52)*.92+.17);
    p=rollY(p,1.02*(1-unfold)+.14*f);
    p=rollZ(p,1.256637*(i%5)+f*.12)*radius;
    float3 world;
    float fader=1;
    if(gust) {
        float drift=(t-1.714-(f-.23)*2.91)/4.28;
        float spin=z*8+t*(1.34+2.38*r);
        float3 center=inkWind(clamp(drift,-.1,1.31),frame.x,r,z,f);
        world=center+rollZ(rollY(rollX(p,spin*1.44),t+r),spin*.812);
        fader=smoothstep(.0,.133,drift)*(1-smoothstep(1.113,1.31,drift))*(.537+.463*r);
    } else {
        float3 b=bloomNode(n,frame.xy,t)+float3(0,0,6);
        float3 d=sakuraPose(p,n,t);
        float path=.026+.322*(.53+b.x/frame.x)+age*(.243+.072*z);
        float3 to=inkWind(min(1.37,path),frame.x,r,z,f);
        float3 center=mix(b,to,smoothstep(.0,.911+.44*r,age));
        world=center+rollZ(rollX(d,age*(4.13*r-1)),age*(1+2*z))*(1-.394*smoothstep(.0,.916,age));
        world.y+=31*sin(age*4.7+z*17)*smoothstep(.0,.51,age);
        fader=smoothstep(birth-.12,birth+.18,t)*(1-smoothstep(1.09,1.27,path));
    }
    float alpha=cnEnvelope(t)*fader;
    return PetalSample{magicProject(world,frame.xy),world,float2(u,h),float4(2,cnRand(n*763+91),r,alpha),float2(t,age),float3(0)};
}
vertex PetalSample petalVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                               constant uint &mode [[buffer(2)]]) {
    float u=float(v%13)/6-1,h=float(v/13)/32;
    if(mode==0) {
        // Smooth curved normals survive grazing views and the tumbling phase.
        PetalSample p=queenPetal(u,h,i,frame);
        float h0=clamp(h,.013,.987);
        float3 du=queenPetal(u+.009,h0,i,frame).world-queenPetal(u-.009,h0,i,frame).world;
        float3 dv=queenPetal(u,h0+.007,i,frame).world-queenPetal(u,h0-.007,i,frame).world;
        p.shadingNormal=normalize(cross(du,dv));
        return p;
    }
    if(mode==1) return lilyPetal(u,h,i,frame);
    return cherryPetal(u,h,i,frame);
}

fragment float4 petalFragment(PetalSample q [[stage_in]]) {
    float3 normal=normalize(cross(dfdx(q.world),dfdy(q.world)));
    if(q.material.x<.5) normal=normalize(q.shadingNormal);
    if(normal.z<0) normal=-normal;
    float u=q.uv.x,h=q.uv.y,r=q.material.z,t=q.phase.x,age=q.phase.y;
    float alpha=q.material.w;
    float edge=pow(abs(u),7.3), rim=pow(1-abs(normal.z),2.26);
    float y=dot(normal,normalize(float3(.43,.74,.57)));
    float v=u+.027*sin(6*h+r*4)+.11*h*h*u;
    float vein=.17*cos(v*56+6*r)+.51*cos(v*25+.3*sin(49*v))+.32*sin(v*103);
    float fiber=.057*sin(174*v+r*9+sin(8*h))+.029*sin(334*v+4*h);
    float3 rgb;
    if(q.material.x<.5) {
        float tier=q.material.y;
        float back=saturate(dot(normal,normalize(float3(-.78,.37,.59))));
        float lightness=saturate(.058+.413*h+.191*y+.107*r+.074*back+.183*rim+.038*tier);
        float mid=cnBand(u,.049);
        float bands=.25*silkNoise(float2(13*v+11*r,3*h))+.103*vein+.24*fiber;
        lightness+=.254*(bands-.132)+.081*mid+.081*edge+.062*sin(5*h+3*u+r*4);
        float side=saturate(.32+.29*back+.24*abs(y)+.14*tier);
        float3 shade=mix(float3(.049,.101,.174),float3(.079,.284,.37),r);
        float3 blue=mix(float3(.279,.496,.703),float3(.48,.684,.83),side);
        float3 ivory=float3(.963,.986,.992);
        rgb=mix(shade,blue,smoothstep(.04,.673,lightness));
        rgb=mix(rgb,ivory,smoothstep(.368,.924,lightness));
        float translucency=(.022+.044*side)*cnBand(h-.88,.24)+.057*edge+.053*rim;
        rgb+=float3(.76,.94,1)*(translucency+fiber*.32);
        rgb+=float3(.4,.22,.018)*cnBand(h-.119,.17)*smoothstep(1.07,3.0,tier);
        if(tier<.5) rgb=mix(float3(.019,.081,.155),float3(.418,.716,.772),saturate(.12+.31*h+.18*y+.26*edge+.18*mid+.3*rim));
        alpha*=.863-.057*edge;
    } else if(q.material.x<1.5) {
        float k=q.material.y;
        float v=saturate(.14+.2*r+.24*sin(h*3.02)+.24*y+.23*rim+.32*edge+.077*vein);
        rgb=mix(float3(.135,.002,.028),float3(.871,.011,.041),smoothstep(.11,.69,v));
        rgb+=float3(.78,.259,.138)*(.56*edge+.25*rim+.21*cnBand(u,.087)+.58*smoothstep(.634,1.0,v));
        rgb*=1-.19*k;
        float ash=age*.71+h-1.21+.31*silkNoise(float2(u*2,h*16+81*r));
        rgb+=float3(1,.55,.149)*cnBand(ash,.079)*smoothstep(.03,.38,age);
        alpha*=1-smoothstep(-.014,.12,ash);
    } else {
        float lightness=saturate(.44*h+.119*rim+.22*y+.21*r+.218*q.material.y+.12*edge+.12);
        rgb=mix(float3(.606,.106,.174),float3(1,.693,.734),smoothstep(.016,.59,lightness));
        rgb=mix(rgb,float3(.986,.968,.903),smoothstep(.423,1.03,lightness));
        rgb+=.019*vein+.039*edge;
        alpha*=.966;
    }
    if(alpha<.005) discard_fragment();
    return wash(rgb,alpha);
}

float3 filament(uint mode,uint i,float h,float4 frame) {
    float t=frame.z, f=cnRand(i*18+33),r=cnRand(i+443);
    float a=float(i)*2.39996323;
    if(mode==0) {
        float k=sqrt(float(i%132)/132);
        float open=smoothstep(1.53,3.45,t);
        float3 p=bezier(float3(0,0,12),float3(0,0,68),float3(32*k,0,118),
                        float3((27+62*f)*k,0,161-39*k+23*r),h);
        p.x*=open;
        p=rollZ(p,a);
        p.z*=.51+.49*open;
        p.y+=36*h*h*h;
        if(i<11) {
            float end=smoothstep(.816,1.0,h);
            p=float3(0,26*h*h,193*h)+rollZ(float3(24,0,-14)*end,a);
        }
        p.xy+=float2(2*sin(2*t+a),2*cos(1.71*t+a))*h;
        return queenRoot(t)+queenAxis(p,t);
    }
    if(mode==1) {
        uint n=i/7;
        float open=smoothstep(.361+cnRand(n*481)*.713,2.36+.64*r,t-lilyDelay(n/6));
        float reach=(i%7==0 ? 209.0:138+69*r)*open;
        float height=126+79*f;
        float3 p=bezier(float3(0,0,11),float3(-.068*reach,0,142),float3(.41*reach,0,height*1.25),float3(reach*.82,0,height*.83),h);
        p.xy=cnRotate(p.xy,a);
        p.z*=.27+.73*open;
        p.y+=sin(t*2+3*r)*h*h*8;
        p.y+=pow(h,1.75)*(78-41*f);
        float3 world=umbel(p,n,t);
        world.y+=lilyScale(n/6)*h*h*(133-61*r);
        return world;
    }
    uint n=i/9;
    float s=cherrySize(n)*smoothstep(cherryBirth(n),cherryBirth(n)+.61,t);
    float3 p=rollZ(float3(.34*h,0,.59*h)*s,a);
    return bloomNode(n,frame.xy,t)+float3(0,0,6)+sakuraPose(p,n,t);
}
vertex Raster stamenVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                           constant uint &mode [[buffer(2)]]) {
    float h=float(v/2)/40, side=(v&1) ? 1.0:-1.0,t=frame.z;
    float f=cnRand(i*88+24),r=cnRand(i+65);
    float3 p=filament(mode,i,h,frame), d=filament(mode,i,h+.002,frame)-p;
    float width=mode==1 ? .72:.55;
    float tip=smoothstep(.948,.977,h)*(1-smoothstep(.977,1.01,h));
    float a=cnEnvelope(t);
    if(mode==0) {
        width=(i<11 ? .67:.444)+tip*(.53+.727*r);
        a*=smoothstep(1.47,2.78,t)*(1-smoothstep(4.84+f*.71,5.92+.42*r,t));
    }
    if(mode==1) {
        width=(.62+.17*f+tip*1.52)*lilyScale(i/42);
        float u=pastAsh(t,i/7);
        a*=smoothstep(.32,1.017,t-lilyDelay(i/42))*(1-smoothstep(.0,.14,u*.627+h-1.09-r*.19));
    }
    if(mode==2) {
        width=.31+tip*.82;
        a*=smoothstep(cherryBirth(i/9),cherryBirth(i/9)+.61,t)*(1-smoothstep(cherryFall(i/9),cherryFall(i/9)+.72,t));
    }
    float2 norm=float2(-d.y,d.x)/max(.001,length(d.xy));
    p.xy+=norm*side*width;
    return Raster{gardenLens(p,frame.xy,mode),float2(side,h),float4(mode,f,tip,a),float2(0)};
}
fragment float4 stamenFragment(Raster q [[stage_in]]) {
    float h=q.uv.y, a=q.color.w, r=q.color.y;
    float3 body=mix(float3(.74,.618,.272),float3(1,.987,.869),h);
    float3 tip=float3(1,.781,.391);
    if(q.color.x>.5) {
        body=mix(float3(.506,.003,.018),float3(1,.128,.084),smoothstep(.03,.76,h));
        body+=float3(.09,.19,.057)*r*pow(h,1.17);
        if(q.color.x>1.5) body=float3(.766,.219,.298);
    }
    if(a<.002) discard_fragment();
    return wash(mix(body,tip,smoothstep(.03,.84,q.color.z)),a);
}

float3 ashDrift(float3 origin,float age,float t,float w,float g,float f,float k) {
    float orbit=smoothstep(.04,1.617+.39*k,age);
    float lift=smoothstep(.06,2.44,age);
    float theta=7.43*f+age*(1.35+.87*k)+1.713*orbit;
    float radius=eclipseRadius(t)+26*(g-.33)+14*sin(4*age+11*k);
    float2 destination=eclipseCenter(w,t)+radius*float2(cos(theta),sin(theta));
    float z=mix(origin.z,143*cos(theta)+97*g,lift);
    float2 point=destination*((1-z/1420)/min(1.0,w/1080));
    float3 center=mix(origin,float3(point,z),orbit);
    float free=1-orbit;
    center.x+=free*((f-.5)*146*age+46*age*sin(6*age+19*k));
    center.y+=free*(125+124*g)*age;
    float plume=smoothstep(1.86,3.19,age);
    center.y+=plume*(136+157*f);
    center.x+=plume*76*(g-.5);
    return center;
}
vertex Raster motesVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                          constant uint &mode [[buffer(2)]]) {
    float t=frame.z, r=cnRand(i*4+7),f=cnRand(i*29+17),g=cnRand(i*27+862),k=cnRand(i*7+84);
    float2 q=cornerAt(v);
    float3 p=float3((f-.5)*frame.x,(r-.56)*774,-211+g*412);
    float w=1.6+7.8*g*g;
    float power=.22+.68*pow(.5+.5*sin(9*f+2.6*t+30*g),3.0);
    float3 tint=float3(.69,.873,1);
    float2 size=float2(w);
    float heading=.583;
    p.x+=18*sin(4*g+t*.72);
    p.y+=8*t+15*cos(7*g+t);
    if(mode==0 && i<56) {
        float arrival=t-queenStart(i)-queenDescent(i);
        if(arrival<0 || arrival>1.63) return hidden();
        float3 hit=queenPool(i,frame.x);
        float2 span=float2(151,34)*(.597+.51*f);
        float4 coord=magicProject(hit,frame.xy);
        coord.xy+=2*q*span/frame.xy;
        // The contact glint starts where each petal flattens onto the pool.
        coord.z+=.007;
        float a=cnEnvelope(t)*(.486+.451*g)*smoothstep(.0,.061,arrival)*(1-smoothstep(.103,1.63,arrival));
        return Raster{coord,q,float4(.554,.823,1,a),float2(1,arrival)};
    }
    if(mode==0 && i<141) {
        float age=t-2.03-2.47*f;
        if(age<0) return hidden();
        p=filament(0,i-36,.976,frame);
        p+=float3(g*148-49,61+56*k,119*r-41)*age;
        p.x+=36*age*age+32*sin(3*age)*k;
        p.y+=12*sin(age*4.1+37*r)-29*age*age;
        power=(.42+.63*k)*smoothstep(0.0,.24,age)*(1-smoothstep(1.04,2.53,age));
        size=float2(3.61+4*r);
        tint=float3(1,.869,.536);
    }
    if(mode==1) {
        tint=float3(1,.23+.477*k,.034+.196*g);
        if(i<882) {
            uint n=i%126;
            float start=pastAsh(t,n/7);
            float h=.97-.87*r;
            float age=start-(1.09+.19*cnRand(n+65)-h)/.627;
            if(age<.0 || age>3.18) return hidden();
            float4 born=frame;
            born.z-=age;
            float3 origin=filament(1,n,h,born);
            p=ashDrift(origin,age,t,frame.x,g,f,k);
            float2 velocity=ashDrift(origin,age+.013,t+.013,frame.x,g,f,k).xy-p.xy;
            heading=atan2(velocity.y,velocity.x);
            power=(.57+.96*g)*smoothstep(.0,.139,age)*(1-smoothstep(2.12,3.16,age));
            power*=.762+.238*cos(17*age+33*f);
            size=float2(w*.87+2.18*length(velocity),w*.77);
        } else p.y+=17*t;
    } else if(mode==2) { power*=.36; tint=float3(1,.789,.662); }
    p.xy+=cnRotate(q*size,heading);
    return Raster{gardenLens(p,frame.xy,mode),q,float4(tint,cnEnvelope(t)*power),float2(0)};
}
fragment float4 motesFragment(Raster q [[stage_in]]) {
    float d=dot(q.uv,q.uv);
    if(q.extra.x>.5) {
        float age=q.extra.y;
        float radius=sqrt(d)+.017*sin(97*q.uv.y+5.14*age);
        float wave=cnBand(radius-.586*age,.019)+.533*cnBand(radius-.394*age,.017);
        float contact=cnBand(radius,.17)*cnBand(age-.086,.117);
        float shine=.396+.583*pow(abs(sin(8*q.uv.x+5*age)),2.0);
        return light(q.color.rgb,(wave*shine+contact)*q.color.w);
    }
    return light(q.color.rgb,(.23*exp(-4.6*d)+1.17*exp(-62*d))*q.color.a);
}
