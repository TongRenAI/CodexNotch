// A travelling ink wash and a passing rain shower. No captured desktop pixels.
// Paint and weather share a camera, but have separate time and depth models.
vertex Raster panoramaVertex(uint v [[vertex_id]],constant float4 &frame [[buffer(0)]],constant uint &mode [[buffer(2)]]) {
    float2 corner=cornerAt(v);
    return Raster{float4(corner,.982,1),corner*frame.xy*.5,frame,float2(mode,0)};
}
float sheetScale(float2 size) { return clamp(size.x/1120.0,.72,1.13); }
float brushSweep(float2 p,float t,float w,float age) {
    float dry=silkNoise(float2(p.x*.009,p.y*.19))-.5;
    float wet=silkNoise(float2(p.x*.0037,p.y*.033)+12.6)-.5;
    float frontier=(smoothstep(-.29,2.79,t-age)-.5)*(w+139);
    float washOut=(smoothstep(6.04,8.32,t+.31*age)-.5)*(w+130);
    float edge=p.x+48*dry+147*wet+23*sin(p.y*.0192)+.037*p.y;
    return (1-smoothstep(frontier-57,frontier+47,edge))*smoothstep(washOut-104,washOut+112,edge);
}
float mountainTop(float x,float k,float t) {
    float u=x+5*k*sin(.47*t+.521*k)-t*(k*4+2);
    float a=u*.0067+8*k;
    float rough=ridge(u*1.26,2.9+13.126*k)-83;
    float region=abs(cos(a*.42+3*k+.31))*.7+.21*silkNoise(float2(a*2.2,k*19));
    // Stagger groups of steep peaks and leave a winding open valley.
    if(k<.5) return 62+rough*1.19+84*region-115*cnBand(u-107,142);
    if(k<1.5) {
        float tower=234*cnBand(u+193,69)+88*cnBand(u+304,69)+74*cnBand(u-376,157);
        return -22+rough*1.38+tower-81*cnBand(u-121,256);
    }
    if(k<2.5) return -92+rough*1.25+180*cnBand(u-403,94)+125*cnBand(u+434,99)-48*cnBand(u+10,211);
    if(k<3.5) return -158+rough*.79+127*cnBand(u+397,145)+57*cnBand(u-312,104);
    return -264+rough*.618+137*cnBand(u+532,151)+151*cnBand(u-504,142);
}
// The height of each ridge varies only with x. Evaluate a column once and
// reuse it through the full height of the native-resolution render target.
struct InkRidges { float peaks[5]; };
kernel void terrainColumns(uint column [[thread_position_in_grid]],
                           constant float4 &frame [[buffer(0)]],
                           device InkRidges *terrain [[buffer(1)]]) {
    float x=((float(column)+.5)*frame.w-frame.x*.5)/sheetScale(frame.xy);
    for(int j=0;j<5;j++) terrain[column].peaks[j]=mountainTop(x,float(j),frame.z);
}
float4 mountainInk(float2 p,float k,float peak,float grain,float fiber,float mist) {
    float x=p.x, y=p.y;
    float h=peak-y;
    float depth=(4-k)*.25;
    float bank=-173-18*k+.021*abs(x)+7.5*sin(.027*x+k*4);
    if(h < -14 || y<bank-19 || peak<bank) return float4(0);
    float twine=(silkNoise(float2(x*.021,y*.006)+k)-.5)*26;
    float f=x+twine+sin(x*.036+.009*y)*14+.14*y;
    float fold=silkNoise(float2(f*.067+5*k,y*.013))+silkNoise(float2(f*.244,y*.028))*.38;
    float pigment=clamp((fold-.28)*.83+grain*.133+.083*fiber,.0,1.0);
    float stroke=1-smoothstep(.22,.51,abs(fract(f*.29+y*.035)-.5));
    float peakEdge=h+1.66*grain+3.3*(fiber-.45);
    float alpha=smoothstep(-1.2,1.17,peakEdge)*smoothstep(-3.2,8.0,y-bank+fiber*11);
    float haze=1-smoothstep(42.0,211.0,h+mist*68-41);
    float fog=cnBand(y+41+117*(1-depth)+22*sin(x*.015+k*3),38);
    float ridgeInk=exp(-.094*abs(peakEdge));
    float contour=.117*stroke*(1-pigment)*smoothstep(4.0,58.0,h);
    float3 stone=mix(float3(.032,.119,.141),float3(.538,.654,.654),pow(depth,1.32));
    float3 chalk=mix(float3(.294,.432,.426),float3(.904,.887,.784),depth);
    float3 c=mix(stone, chalk,saturate(pigment*.893+.21*(1-haze)-contour));
    c-=ridgeInk*float3(.072,.081,.096)+.028*grain;
    c+=float3(.25,.221,.138)*cnBand(pigment-.823,.132)*.41;
    alpha*=saturate((.206+.085*k+.186*ridgeInk+.062*stroke)*(.22+.78*haze)*(.99-.67*fog*mist));
    return wash(c,alpha);
}
float4 landscapePaint(float2 p,float t,float w,device const InkRidges &heights) {
    if(abs(p.y)>385) return float4(0);
    float envelope=cnEnvelope(t);
    float reveal=brushSweep(p,t,w,0);
    if(reveal<.001) return float4(0);
    float x=p.x,y=p.y;
    float grain=glintNoise(floor(1.73*p)+7);
    float fiber=silkNoise(float2(x*.029,y*.55));
    float n=silkMist(float2(x*.0048+3.6,y*.0092+6.43));
    float2 atmo=float2(x*.0036-t*.081,y*.0142-.011*t);
    float mist=silkMist(atmo+n*.79);
    float body=1-smoothstep(.57,1.08,length(float2((x+22)/(w*.617),(y-7)/354.0))
                                    +(n-.52)*.357+.039*(fiber-.5));
    float edge=(1-smoothstep(263.0,355.0,abs(y-11)+61*(n-.56)+22*(fiber-.5)));
    float3 linen=float3(.969,.907,.766)*(.89+.089*grain+.09*n);
    float4 painting=wash(linen,body*(.084+.122*n));
    float2 sun=p-float2(201,142+7.6*t);
    float radius=55.3;
    float d=length(sun)+.56*grain+.87*fiber;
    float sunset=1-smoothstep(radius-1.8,radius+1,d);
    float3 ochre=mix(float3(.906,.206,.083),float3(1,.694,.287),saturate(sun.y/101+.5));
    painting=overWash(painting,wash(float3(1,.699,.294),cnBand(d,135)*.229));
    painting=overWash(painting,wash(ochre+.045*grain,sunset*(.94-.083*n)));
    float veil=cnBand(sun.y+21+3*sin(.014*x),24)*cnBand(sun.x,151);
    painting=overWash(painting,wash(linen,veil*.78*smoothstep(.291,.719,mist)));
    if(y > -265) {
        for(int j=0;j<5;j++) {
            float k=float(j);
            float4 layer=mountainInk(p,k,heights.peaks[j],grain,fiber,mist);
            float drawIn=smoothstep(.18+.171*k,1.78+.21*k,t+.0014*(w*.5-x));
            // Alternating ink and mist leave the foreground dark but soft.
            painting=overWash(painting,layer*drawIn);
            if(j==1 || j==3) {
                float wisp=cnBand(y+3+48*k+18*sin(.009*x+t*.32),36)*smoothstep(.217,.859,mist);
                painting=overWash(painting,wash(linen,.54*wisp*body));
            }
        }
    }
    // Cloud gaps, fine scratches of gold in the river and dry brush at the foot.
    if(y < -118) {
        float depth=-y-131;
        float water=cnBand(depth-76,82)*(1-smoothstep(207.0,528.0,abs(x-19)));
        float stripe=silkNoise(float2(x*.04,y*.57+t*.36));
        float sliver=cnBand(x-169+21*sin(y*.07),35+.21*abs(depth));
        float glare=cnBand(y+203,71)*sliver*smoothstep(.532,.861,stripe);
        float wave=silkNoise(float2(x*.021-.27*t,y*1.27+sin(.012*x+t)*.285));
        float level=water*(.071+.513*pow(wave,3.4))*smoothstep(-23.0,9.0,depth);
        painting=overWash(painting,wash(float3(.656,.795,.749),level));
        painting=overWash(painting,wash(float3(1,.757,.347),glare*.94));
        float patch=cnBand(y+229-17*sin(.018*x),35)*smoothstep(.38,.765,n+.3*grain);
        float dash=patch*pow(silkNoise(float2(x*.019,y*1.88+t*.57)),5.82);
        painting=overWash(painting,wash(float3(.93,.944,.826),dash*.79));
    }
    float fade=1-smoothstep(.324*w,.534*w,abs(x)+19*(n-.5));
    return painting*reveal*envelope*edge*fade;
}

// A few recognizable brush marks give a scale to the valley. Objects stay
// attached to their moving mountain and are occluded by the travelling wash.
vertex Raster vignetteVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]]) {
    float2 q=cornerAt(v),origin=0,area=0;
    float t=frame.z,scale=sheetScale(frame.xy),w=frame.x/scale;
    float a=cnRand(i*171+149),b=cnRand(i*81+131),c=cnRand(i*31+294);
    float kind=0,opacity=1,phase=1;
    if(i<138) {
        float bank=float(i%4+1);
        float x=mix(-552.0,543.0,a)+t*(bank*4+2);
        if(abs(x)<117 || abs(x+193-t*6)<39 || abs(x-179)<40) return hidden();
        float y=mountainTop(x,bank,t);
        if(y < -159-bank*13 || y>183) return hidden();
        float h=(5+bank*4.6)*(.61+1.86*b*b);
        area=h*float2(.61,.62);
        origin=float2(x,y+.36*h);
        opacity=(.16+.137*bank)*(.65+.35*c);
        phase=bank*.17;
    } else if(i<146) {
        kind=1;
        float order=float(i-138);
        float x=-80+68*t-42*order;
        origin=float2(x,100+18*sin(.87*t+order*.64)+order*11+23*b);
        area=float2(18,12)*(.55+.86*c);
        opacity=.78;
    } else if(i==146) {
        kind=2;
        origin=float2(-178+45*t,-195+1.93*sin(t*3.4));
        area=float2(142,90);
    } else if(i==147) {
        kind=3;
        float x=-195+6*t;
        origin=float2(x,mountainTop(x,1,t)+28);
        area=float2(34,48);
        phase=.46;
        opacity=.93;
    } else {
        kind=4;
        origin=float2(-339+511*a+24*t,-189-71*b+2.1*sin(t*4+c*8));
        area=float2(19,1.45)*(.37+.93*c);
        opacity=.21+.54*pow(.5+.5*sin(4*t+139*c),2.0);
    }
    opacity*=cnEnvelope(t)*brushSweep(origin,t,w,phase);
    if(opacity<.001) return hidden();
    float2 screen=origin+q*area;
    return Raster{float4(screen*scale*2/frame.xy,.61,1),q,float4(kind,c,t,opacity),float2(a,b)};
}
float inkLine(float2 p,float2 a,float2 b,float size) {
    float2 ab=b-a;
    float d=length(p-a-ab*saturate(dot(p-a,ab)/max(.00001,dot(ab,ab))));
    return 1-smoothstep(size*.58,size*1.29,d);
}
fragment float4 vignetteFragment(Raster r [[stage_in]]) {
    float2 p=r.uv;
    float x=p.x,y=p.y,t=r.color.z,c=r.color.y;
    float ink=0,gold=0;
    float3 dark=float3(.026,.079,.098),warm=float3(.998,.768,.366);
    int kind=int(.5+r.color.x);
    if(kind==0) {
        float g=silkNoise(p*float2(9,17)+c*51);
        x+=.142*sin(3*y+c*7)+.23*y*(r.extra.x-.5);
        float h=1-smoothstep(.64,.8,y);
        ink=cnBand(x,.026+.041*(1-y))*h;
        for(int j=0;j<5;j++) {
            float s=float(j);
            float mid=.63-.26*s;
            float k=.21+.115*s;
            float dx=x-.12*sin(s*17+c*26);
            float dy=y-mid-.34*dx*dx-.15*dx*cos(27*c);
            float v=length(float2(dx/k,dy/.189))+.92*(.5-g);
            ink=max(ink,(1-smoothstep(.55,1.17,v))*(.52+.61*g));
        }
        ink*=1-smoothstep(.72,.977,abs(y));
        dark+=.085*g;
    } else if(kind==1) {
        float wing=sin(t*6.1+4*c);
        float arc=.26+.23*wing;
        float idea=x<0?.99:.86;
        ink=cnBand(y-.032*x-arc*sin(3.13*abs(x))-.355*wing*abs(x),.073+.026*abs(x));
        ink*=1-smoothstep(.4,idea,abs(x));
        ink=max(ink,cnBand(x,.105)*cnBand(y+.074,.152));
    } else if(kind==2) {
        // Junk rig, battens, stern and the moving reflection of the sail.
        p*=float2(142,90);
        float dim=1, surface=-22+2.1*sin(t*2.4);
        p.y-=surface;
        if(p.y<0) {
            float sheet=silkNoise(float2(p.x*.1,p.y*1.49+.72*t));
            p=float2(p.x+19*sheet-9,-1.37*p.y);
            dim=.59*smoothstep(.22,.87,sheet)*exp(-.018*p.y);
        }
        p.x+=p.y*.036*sin(t*2.13);
        x=p.x;y=p.y;
        float u=x/63;
        float h=11*u*u;
        float hull=1-smoothstep(.86,1.03,abs(u));
        ink=hull*smoothstep(h-2,h+1,y)*(1-smoothstep(h+7,h+10,y));
        ink=max(ink,inkLine(p,float2(-4,6),float2(-6,88),.95));
        ink=max(ink,inkLine(p,float2(53,13),float2(-6,79),.41));
        float sail=smoothstep(15.0,16.9,y)*(1-smoothstep(78.0,80.6,y));
        float left=-13-.074*(y-16)+5*cnBand(y-77,9);
        float right=31-.57*(y-15)+6*sin((y-16)*.058);
        sail*=smoothstep(left-1,left+1,x)*(1-smoothstep(right-.75,right+.75,x));
        float rib=abs(fract((y+.12*x)/9)-.5);
        ink=max(ink,sail*(.23+.61*smoothstep(.366,.49,rib)));
        ink=max(ink,(1-smoothstep(.9,1.04,length(float2((x+29)/15,(y-7)/11))))*smoothstep(4.0,10.0,y));
        gold=max(cnBand(y-h-8,.74)*hull,sail*(1-.872*ink));
        warm=mix(float3(.84,.277,.095),float3(1,.892,.592),saturate((x+14)*.027));
        return overWash(wash(dark,ink),wash(warm,gold))*dim*r.color.w;
    } else if(kind==3) {
        float ax=abs(x);
        for(int k=0;k<4;k++) {
            float j=float(k),u=.74-.111*j,dy=y+.416-.241*j;
            float roof=dy-.18*ax*ax/(u*u)+.186*ax/u;
            float shape=smoothstep(-.028,.014,roof)*(1-smoothstep(.151,.229,roof+.219*ax));
            float wall=smoothstep(-.289,-.21,dy)*(1-smoothstep(.0,.039,dy))*(1-smoothstep(.551,.637,ax/u));
            ink=max(ink,max(shape*(1-smoothstep(.834,1.17,ax/u)),wall));
            gold+=wall*cnBand(dy+.091,.05)*smoothstep(.56,.72,cos(38*x));
        }
        ink=max(ink,cnBand(x,.031)*cnBand(y-.484,.288));
    } else {
        gold=cnBand(x,.54)*cnBand(y,.543);
    }
    return overWash(wash(dark,ink),wash(warm,gold))*r.color.w;
}

// A primary bow, fainter reversed secondary bow, and a broken reflection.
// Radial position sets wavelength; the moving front controls the angular reveal.
float3 prism(float u) {
    float3 warm=float3(1,.155,.205),yellow=float3(1,.958,.29);
    float3 color=mix(warm,float3(1,.537,.157),smoothstep(.015,.19,u));
    color=mix(color,yellow,smoothstep(.13,.327,u));
    color=mix(color,float3(.243,1,.516),smoothstep(.293,.52,u));
    color=mix(color,float3(.144,.768,1),smoothstep(.475,.648,u));
    color=mix(color,float3(.247,.333,1),smoothstep(.634,.78,u));
    return mix(color,float3(.767,.331,1),smoothstep(.73,.965,u));
}
float4 rainArc(float2 p,float t,float n) {
    float2 v=p-float2(19,-199);
    float distance=length(v);
    float red=419.0+13*smoothstep(3.9,6.81,t);
    float u=(red-distance)/57;
    float path=atan2(max(0.0,v.y),-v.x)/M_PI_F;
    float start=smoothstep(4.09,6.25,t);
    float show=smoothstep(-.021,.19,start*1.22-path-.035)*smoothstep(-21.0,110.0,v.y);
    float mist=saturate(.541+.667*n);
    float3 primary=prism(u);
    float soft=.32*cnBand(u-.492,.78);
    float optics=smoothstep(-.175,.135,u)*(1-smoothstep(.797,1.202,u));
    float4 glow=wash(mix(primary,float3(1),.31),soft);
    float4 result=overWash(glow,wash(mix(primary,float3(1),.211),.71*optics*mist));
    float secondary=1+(red+89-distance)/78;
    float outer=smoothstep(.11,.46,t-4.42)*cnBand(secondary-.5,.45);
    result=overWash(result,wash(prism(1-secondary),outer*.217));
    float tip=cnBand(u-.62,.61)*cnBand(path-.91*start,.135)*.16;
    return overWash(result,wash(float3(1,.969,.832),tip))*show;
}
float4 rainSky(float2 p,float t,float w) {
    float x=p.x,y=p.y;
    if(abs(y)>457) return float4(0);
    float clearing=smoothstep(2.82,5.02,t);
    float sun=smoothstep(3.144,5.841,t);
    float edge=(1-smoothstep(268.0,401.0,abs(y)))*(1-smoothstep(.36*w,.546*w,abs(x)));
    float2 lightPos=float2(-243,44+158*sun);
    float2 d=p-lightPos;
    float2 u=float2(x*.0031-.166*t,y*.0065-.045*t)+float2(6,8);
    float n=silkMist(u+silkNoise(u*.66));
    float f=silkMist(u*2.44+.232*n+4);
    float h=y-174+129*(n-.45)+71*(f-.5);
    float high=cnBand(h-72-103*clearing,136)*smoothstep(.025,.648,n+.39*f-.236);
    float valley=.38+.62*smoothstep(58.0,492.0,abs(x));
    float low=cnBand(h+106+57*sin(x*.014),74)*smoothstep(.16,.76,n*.82+f*.46);
    float radius=length(d);
    float rift=cnBand(radius,257)*clearing;
    float mass=(high+low*(.68-.35*clearing)*valley)*(1-.791*rift);
    float3 storm=mix(float3(.038,.088,.181),float3(.319,.485,.638),saturate(.33+1.41*(n-.44)));
    float3 azure=mix(float3(.763,.905,.978),float3(.104,.489,.873),smoothstep(-256.0,381.0,y));
    float horizon=cnBand(y+161,193);
    float4 sky=wash(mix(storm,azure,clearing),(.031+.073*horizon)*(.79+.29*n));
    float3 rim=mix(float3(.432,.761,1),float3(1,.774,.441),sun);
    float3 cloud=mix(storm,float3(1,.957,.931),.122+.728*clearing);
    cloud+=.31*(f-.43)+.21*rift;
    float shadow=smoothstep(.48,.88,f+n*.17);
    sky=overWash(sky,wash(cloud,mass*(.438+.15*shadow)));
    // Rays move as the cloud over the sun splits.
    float phase=atan2(d.x,-d.y);
    float ray=silkNoise(float2(phase*17+.114*t,4.9));
    ray=ray*.7+silkNoise(float2(phase*52-.13*t,2.89))*.3;
    float shaft=(.128+.217*ray*ray)*cnBand(radius,281)*(.7+.42*ray)*sun;
    float flare=sun*(.79*cnBand(radius,45)+.42*cnBand(radius,118));
    float shine=cnBand(d.y,1.71)*cnBand(d.x,153)*.42*sun;
    sky=overWash(sky,wash(rim,shaft+flare));
    sky=overWash(sky,wash(float3(1,.968,.844),sun*(1-smoothstep(21.6,25.6,radius))+shine+.42*flare));
    if(t>4.09) {
        sky=overWash(sky,rainArc(p,t,n)*(1-.28*mass));
        float haze=cnBand(y+48+32*sin(.017*x+1.7),67)*smoothstep(.361,.764,f);
        sky=overWash(sky,wash(mix(azure,float3(1,.937,.85),.71),haze*.36*valley*sun));
    }
    float level=-167;
    if(y<56 && y>level-1) {
        for(int j=0;j<3;j++) {
            float k=float(j);
            float peak=level+ridge(x*(1.08+.22*k),2.23+10*k)-45*k+22*cos(x*.013+3*k);
            peak+=43*sin(x*.008+k*136)-39*cnBand(x,208);
            float depth=peak-y;
            float geom=smoothstep(-1.0,1.81,depth);
            float3 mountain=mix(float3(.047,.162,.262),float3(.256,.512,.582),clearing);
            mountain*=1.06-.246*k;
            mountain+=.149*cnBand(depth-17,31)*(n+.21);
            mountain+=rim*.122*sun*cnBand(x+210,138);
            sky=overWash(sky,wash(mountain,geom*(.277+.146*k)*(.45+.55*cnBand(depth,91))));
        }
    }
    if(y<level) {
        float z=level-y;
        float wave=silkNoise(float2(.023*x+.1*t,y*.712-.544*t));
        float flicker=silkNoise(float2(.064*x-.336*t,y*1.31+wave*.809));
        float reflection=cnBand(x-lightPos.x+31*(wave-.5),49+.53*z);
        float4 pool=wash(mix(float3(.072,.189,.347),float3(.21,.626,.867),clearing),.065+.176*wave*wave);
        float sparkle=pow(saturate(.66*wave+.55*flicker),5);
        if(t>4.09) {
            float2 mirror=float2(x+(wave-.5)*(47+z*.33),level+z*2.47+62*(flicker-.52));
            pool=overWash(pool,rainArc(mirror,t,n)*(.14+.76*sparkle));
        }
        pool=overWash(pool,wash(rim,.395*sun*reflection*(.263+1.69*sparkle)));
        pool=overWash(pool,wash(float3(1,.985,.914),(.206+.747*sun*reflection)*sparkle));
        sky=mix(sky,pool,smoothstep(0.0,31.0,z));
    }
    return sky*cnEnvelope(t)*edge;
}
fragment float4 panoramaFragment(Raster r [[stage_in]],device const InkRidges *terrain [[buffer(1)]]) {
    float s=sheetScale(r.color.xy),w=r.color.x/s;
    if(r.extra.x<6.5) return landscapePaint(r.uv/s,r.color.z,w,terrain[uint(r.position.x)]);
    return rainSky(r.uv/s,r.color.z,w);
}

// The drop and splash passes sample the same deterministic landing schedule.
// Perspective increases streak width and ripple eccentricity towards the camera.
struct Shower {
    float2 ground;
    float depth;
    float touchdown;
    float speed;
    float wind;
};
Shower fallingWater(uint i,float t,float w,bool last) {
    float a=cnRand(i*29+85),b=cnRand(i*58+131);
    float z=a*a;
    float cadence=.932+.447*b;
    float next=floor(t/cadence+cnRand(i*101)+ (last?0.0:1.0))-cnRand(i*101);
    float at=cadence*next;
    uint drop=i*837+uint(next+5)*543;
    float x=(cnRand(drop+37)-.48)*w*1.22;
    float y=-172-191*z;
    float rate=(937+673*z)*(.746+.347*b);
    float wind=(.196+.088*sin(1.94*at)+.045*b)*rate;
    return Shower{float2(x,y),z,at,rate,wind};
}
float rainDensity(float at,uint i) {
    float stop=3.17+.92*cnRand(i*892+5);
    return smoothstep(.01,.68,at)*(1-smoothstep(stop-.23,stop,at));
}
vertex Raster rainVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]]) {
    float t=frame.z, scale=sheetScale(frame.xy);
    if(t>=4.09) return hidden();
    Shower s=fallingWater(i,t,frame.x/scale,false);
    float until=s.touchdown-t;
    float incidence=rainDensity(s.touchdown,i)*cnEnvelope(t);
    if(incidence<.001 || until>1.18) return hidden();
    float a=cnRand(i*163+12);
    float y=until*(s.speed-109*until);
    float2 pos=s.ground+float2(s.wind*until,y);
    incidence*=1-smoothstep(306.0,439.0,pos.y);
    if(incidence<.001) return hidden();
    float2 axis=normalize(float2(s.wind,s.speed-218*until));
    float2 q=cornerAt(v);
    float radius=max(.61*frame.w,.32+1.27*s.depth);
    float len=8+9*a+18*s.depth;
    pos+=axis*len*(q.y+1)+float2(-axis.y,axis.x)*q.x*radius;
    float3 mist=mix(float3(.421,.714,.948),float3(.906,.981,1),a);
    float opacity=(.39+.39*s.depth)*(.631+.39*a);
    return Raster{float4(pos*2*scale/frame.xy,.42,1),q,float4(mist,incidence*opacity),float2(s.depth,0)};
}
fragment float4 rainFragment(Raster r [[stage_in]]) {
    float2 p=r.uv;
    float streak=cnBand(p.x,.72)*smoothstep(-1.0,-.791,p.y)*(1-smoothstep(-.67,1.0,p.y));
    return wash(r.color.rgb,r.color.w*streak)+wash(float3(.87,.962,1),cnBand(p.x,.46)*cnBand(p.y+.843,.133)*r.color.w*.38);
}
vertex Raster rippleVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]]) {
    float t=frame.z,scale=sheetScale(frame.xy);
    Shower s=fallingWater(i,t,frame.x/scale,true);
    float dt=t-s.touchdown;
    float power=rainDensity(s.touchdown,i)*cnEnvelope(t);
    if(dt>.83 || power<.001) return hidden();
    float2 q=cornerAt(v);
    float2 pos=s.ground+q*float2(49,17)*(.38+.62*s.depth);
    power*=.5+.5*s.depth;
    return Raster{float4(pos*2*scale/frame.xy,.57,1),q,float4(dt,s.depth,cnRand(i),power),float2(0)};
}
fragment float4 rippleFragment(Raster r [[stage_in]]) {
    float t=r.color.x;
    float a=1-smoothstep(.05,.821,t);
    float2 q=r.uv;
    float d=length(q*float2(1,1.54+.933*(1-r.color.y)));
    float rim=cnBand(d-t*1.13,.037)+.44*cnBand(d-t*.69,.026);
    float jet=.0;
    if(t<.265) {
        float y=10.7*t-43*t*t;
        jet=cnBand(abs(q.x)-t*.712,.032)*cnBand(q.y-y,.097);
    }
    float spec=.5+.5*sin(q.x*15+r.color.z*53);
    return light(float3(.614,.838,1),r.color.w*a*(.89*jet+(.19+.33*spec)*rim));
}
