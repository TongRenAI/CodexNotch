// Three pieces share one sculpted mesh. Each has its own camera blocking,
// velocity, bank, secondary motion and timing. All travel left to right.
struct Flight {
    float3 center;
    float roll, yaw, angle, size;
};
float diveX(float t,float w) {
    float lead=max(0.0,(2.86-t)/2.73);
    float exit=max(0.0,(t-4.62)/1.92);
    return w*((t-3.52)*.113+.011)-lead*lead*(.42*w+449)+exit*exit*exit*(.49*w+642);
}
float cloudTurn(float x,float w) {return clamp((x/w-.018)*5.42,-2.77,2.77);}
float cloudY(float x,float w) {return 83-204*cos(cloudTurn(x,w));}
float thunderDrop(float t) {return smoothstep(3.57,4.21,t);}
float thunderExit(float t) {return smoothstep(4.84,5.94,t);}
float jadeRelease(float t) {return smoothstep(4.93,5.83,t);}
Flight flying(float t,float2 screen,uint mode) {
    float w=screen.x;
    float fit=min(1.0,w/1052);
    if(mode==3) {
        // Follow the tangent of a sweeping dive. Roll off the edge of
        // the blade at the bottom of the valley, then climb through the mist.
        float x=diveX(t,w);
        float y=cloudY(x,w)+12*sin(2.1*t);
        float bank=sin(cloudTurn(x,w));
        float angle=atan(1106*bank/w);
        float close=smoothstep(.91,3.36,t)*(1-smoothstep(4.64,6.86,t));
        float roll=.76*bank-.07+.41*sin(t*2.62)-.74*(1-close);
        float yaw=.19*cos(t*1.15)+.36*(1-close);
        return Flight{float3(x,y,-226+302*close),roll,yaw,angle,fit*(.41+.596*close)};
    }
    if(mode==4) {
        // A suspended axis of symmetry. The sword arrives point first, rises
        // upright inside the array and only turns after the blades draw in.
        float arrival=smoothstep(.31,2.27,t);
        float turn=smoothstep(4.13,5.02,t);
        float away=jadeRelease(t);
        float x=-(1-arrival)*(.567*w+242)+away*(.612*w+651);
        float y=-126*(1-arrival)+11*sin(3.6*t-.71)+32*turn+57*away;
        float angle=.147+1.433*smoothstep(.74,2.36,t)-1.513*turn;
        float roll=.29*sin(2.64*t)-1.74*(1-arrival)-.91*turn*away;
        float yaw=.26*sin(t*2.03+.7);
        float scale=(.384+.226*arrival+.102*smoothstep(3.47,4.34,t))*(1+.44*turn);
        return Flight{float3(x,y,11+65*turn),roll,yaw,angle,fit*scale};
    }
    // Two abrupt, stepped displacements separated by a charged hold. The
    // return stroke follows the tip into the upper right after a change of bank.
    float enter=smoothstep(.36,1.83,t);
    float down=thunderDrop(t),run=thunderExit(t);
    float wind=smoothstep(1.44,3.73,t);
    float shiver=cnBand(t-3.17,.47)+cnBand(t-4.58,.31);
    float x=-(1-enter)*(.501*w+273)+w*(-.199+.083*wind+.191*down)+run*(.472*w+616);
    float y=-367+enter*381+12*sin(4*t)-102*down+961*run+3.36*shiver*sin(41*t);
    float angle=.64+.341*wind-1.58*smoothstep(3.2,3.85,t)
        +1.329*smoothstep(4.07,4.81,t)+.09*sin(3.51*t);
    float roll=-.336+.344*cos(t*2.01)-3.14*down+2.51*run;
    float yaw=.238*sin(2.67*t)+.374*(1-enter);
    float close=enter*(1-.691*run);
    float scale=fit*(.432+.423*close-.091*wind+.036*shiver);
    return Flight{float3(x,y,-76+166*close),roll,yaw,angle,scale};
}
float3 attitude(float3 local,Flight pose) {
    return rollZ(rollY(rollX(local,pose.roll),pose.yaw),pose.angle);
}
float3 flyingPoint(float3 local,Flight pose) {
    return pose.center+attitude(local-float3(199,0,0),pose)*pose.size;
}
float3 castColor(uint mode) {
    return mode==3 ? float3(.13,.686,1):(mode==4 ? float3(1,.689,.31):float3(1,.46,.087));
}
float3 flareColor(uint mode) {
    return mode==3 ? float3(.668,.982,1):(mode==4 ? float3(1,.931,.72):float3(1,.853,.464));
}
float3 nightColor(uint mode) {
    return mode==3 ? float3(.027,.184,.331):(mode==4 ? float3(.039,.091,.164):float3(.211,.069,.013));
}
float stormTime(float n) {
    return .79+.76*n+.17*sin(n*3.75);
}
float stormPulse(float t) {
    float value=0;
    for(int j=0;j<9;j++) {
        float age=t-stormTime(float(j));
        value+=cnBand(age-.15,.123)+.31*cnBand(age-.356,.14);
    }
    return value;
}
struct JewelVertex { float4 pos; float4 normal; float4 tint; };
struct JewelStage {
    float4 position [[position]];
    float3 normal;
    float4 tint;
    float3 local;
    float3 phase;
};
vertex JewelStage relicVertex(uint v [[vertex_id]],constant float4 &frame [[buffer(0)]],
                              const device JewelVertex *mesh [[buffer(1)]],constant uint &mode [[buffer(2)]]) {
    JewelVertex item=mesh[v];
    Flight pose=flying(frame.z,frame.xy,mode);
    float3 pt=flyingPoint(item.pos.xyz,pose);
    return JewelStage{magicProject(pt,frame.xy),attitude(item.normal.xyz,pose),item.tint,item.pos.xyz,
                      float3(frame.z,mode,mode==5 ? stormPulse(frame.z):0.0)};
}
fragment float4 relicFragment(JewelStage q [[stage_in]]) {
    float t=q.phase.x;
    uint mode=uint(q.phase.y+.5), kind=uint(q.tint.a+.5);
    float3 normal=normalize(q.normal);
    if(normal.z<0) normal=-normal;
    float x=q.local.x,y=q.local.y,z=q.local.z;
    float u=x*.00153;
    float3 cast=castColor(mode), high=flareColor(mode);
    float3 silvery=mode==3 ? float3(.551,.813,1.0):(mode==4 ? float3(.76,.91,.996):float3(.893,.724,.504));
    float3 grainColor=mode==5 ? float3(.79,.608,.413):float3(.467,.634,.741);
    float n=glintNoise(q.local.xy*float2(.33,3.2));
    float bristles=silkNoise(q.local.xy*float2(.024,2.22)+.17*z);
    float3 reflected=reflect(normalize(float3(.43*u,.013*y,-1)),normal);
    float up=reflected.y;
    float env=saturate(.47+.36*up+.086*sin(u*22+3.1*up-t*.93)+.177*sin(u*10-6.45*up-.77*t));
    float pool=cnBand(up-.52+.17*sin(7*u-1.8*t),.154);
    float spec=cnBand(up+.035+.29*cos(4*u-.707*t),.053)+.61*cnBand(up-.69,.091);
    float stripe=cnBand(u-.12*sin(t)-.52-.16*reflected.x,.054)+.36*cnBand(u+.115-.146*cos(3*t),.062);
    float gleam=cnBand(x-(-340+293*(t-1.34)),58)+cnBand(x-(-226+696*(t-4.36)),33);
    float brush=.071*(n-.49)+.115*(bristles-.51);
    float patina=sin(x*.177+y*.14+1.5*sin(x*.206))*sin(y*1.1+.76*sin(x*.49));
    float intensity=.114+env*.716+.34*pool+brush;
    float3 rgb;
    if(kind==0 || kind==8) {
        rgb=q.tint.rgb*(.24+1.18*env+brush+.17*patina)+float3(1,.807,.41)*(spec*.75+.39*pool);
        if(mode==3) rgb=mix(rgb,silvery*(.34+env+spec),.38);
    } else if(kind==1 || kind==6 || kind==7) {
        float mul=kind==6 ? .37:(kind==7 ? 1.56:1.05);
        rgb=mix(q.tint.rgb,silvery,.47)*intensity*mul+.092*grainColor;
        rgb+=float3(.923,.944,1)*(.57*spec+.348*stripe+gleam*.398);
        if(kind==7) rgb+=high*(.22+.14*sin(t*4+x*.022));
        if(kind==6 && x>37) {
            float lines=.56*sin(y*7.8+x*.016+.76*cos(x*.029))+.27*cos(x*.021+3.2*y);
            rgb+=.06*lines*silvery;
        }
    } else if(kind==2 || kind==5) {
        rgb=mix(cast,high,kind==2 ? .34:.59)*(.79+.46*env+gleam+.16*sin(x*.039-t*5));
    } else {
        rgb=mix(q.tint.rgb,grainColor,.085)*(.46+.81*env+.12*patina+.11*bristles);
        rgb+=silvery*(.43*spec+.14*pool+.08*stripe);
        if(kind==4) rgb*=.66+.14*sin(x*3.6-y);
    }
    rgb+=high*(.22*gleam+.228*q.phase.z);
    return wash(rgb,cnEnvelope(t));
}

// Backlit ridges, a corridor through clouds and light shafts. Ink, ice and
// amber have separate colour scripts; leave the edges of the desktop clear.
vertex Raster skyVertex(uint v [[vertex_id]],constant float4 &frame [[buffer(0)]],constant uint &mode [[buffer(2)]]) {
    float2 q=cornerAt(v);
    Flight pose=flying(frame.z,frame.xy,mode);
    float3 tip=flyingPoint(float3(637,0,0),pose);
    return Raster{float4(q,.96,1),q*frame.xy*.5,float4(frame.z,mode,tip.x,frame.x),
                  float2(pose.center.x,mode==5 ? stormPulse(frame.z):0.0)};
}
// Bronze inlay turns on two independently rotating disks. The twelve
// longer divisions and the eight diamond knots keep the spin readable.
float4 jadeDial(float2 p,float t,float w) {
    float grow=smoothstep(.37,2.23,t);
    float gather=smoothstep(3.63,4.93,t);
    float release=smoothstep(4.84,6.73,t);
    float scale=min(1.0,w/1052)*(.66+.34*grow-.133*gather+.35*release);
    float2 q=p/scale;
    float radial=length(q);
    float a=atan2(q.y,q.x);
    float pulse=cnBand(t-4.89,.27);
    float spiral=a+.349*t+.76*gather;
    float2 u=float2(cos(spiral),sin(spiral));
    float n=silkMist(q*.0041+u*.88+t*.137);
    float m=silkMist(float2(.0087*radial+1.2,6.2)+u*1.26+float2(t*.151,0));
    float haze=cnBand(radial-268,181);
    float turbulence=cnBand(radial-284-34*sin(3*spiral+radial*.018),84);
    float4 outColor=wash(float3(.013,.044,.08)+float3(.026,.158,.169)*n,
                         cnBand(radial,398)*(.313+.128*n));
    float3 teal=float3(.084,.929,.859),brass=float3(1,.688,.268);
    float3 gold=mix(brass,float3(1,.937,.657),saturate(.46*n+.23*sin(3*spiral)+pulse));
    float body=smoothstep(.279,.79,.45*n+.55*m);
    outColor=overWash(outColor,wash(teal,turbulence*body*.353+.096*haze*m));
    float light=cnBand(radial-237,56)+.416*cnBand(radial-132,50);
    outColor=overWash(outColor,wash(gold,light*(.161+.291*pulse)*(.32+body)));
    float mark=a+.223*t+.29*gather,inner=a-.327*t-.603*gather;
    float stroke=cnBand(radial-236,1.42)+.61*cnBand(radial-242,.941)
                +.51*cnBand(radial-222,.81)+.73*cnBand(radial-132,1.02);
    float notch=abs(fract(mark*96/magicTau+.5)-.5)*15.5;
    float longTick=pow(saturate(cos(12*mark)),16);
    float tick=cnBand(notch,.813)*cnBand(radial-230,4.68+16*longTick);
    float spoke=abs(fract(inner*8/magicTau+.5)-.5)*205;
    float diamond=cnBand(abs(radial-152)+spoke-19,1.6)+.47*cnBand(abs(radial-152)+spoke-12,.9);
    float edge=cnBand(radial-186-26*cos(8*inner),.93);
    float knot=cnBand(spoke,3.91)*cnBand(radial-152,6.4);
    float ring=cnBand(radial-322,1.1)*smoothstep(.17,.43,cos(6*mark));
    float trace=(.62*stroke+.78*tick+.67*diamond+.41*edge+.44*ring+.99*knot)
               *smoothstep(.44,1.93,t)*(1-smoothstep(4.92,5.93,t));
    outColor=overWash(outColor,wash(gold,trace));
    float nova=1-smoothstep(4.98,6.94,t);
    float impact=cnBand(radial-112-549*release,4+14*release);
    float core=cnBand(radial,106+169*pulse)*pulse;
    float wave=cnBand(p.y-32-p.x*.067,12+61*release)*smoothstep(4.87,5.19,t)*(1-smoothstep(5.38,7.37,t));
    outColor=overWash(outColor,wash(gold,.62*core+.528*wave+.672*impact*release*nova));
    outColor=overWash(outColor,wash(teal,cnBand(radial-48-497*release,12)*release*nova*.59));
    return outColor*(1-.344*release);
}
fragment float4 skyFragment(Raster in [[stage_in]]) {
    float2 p=in.uv;
    float t=in.color.x,tip=in.color.z,w=in.color.w;
    uint mode=uint(in.color.y+.5);
    float x=p.x,y=p.y;
    float fade=cnEnvelope(t)*(1-smoothstep(279.0,516.0,abs(y)));
    if(fade<.001) return float4(0);
    float3 cast=castColor(mode), pale=flareColor(mode);
    if(mode==4) return jadeDial(p,t,w)*fade;
    float wind=19*t+28*max(.0,t-4.82)*max(.0,t-4.82);
    float2 air=float2(x*.0057+wind*.004,y*.0083-.023*t);
    float d=y-cloudY(x,w)+21*cos(.004*x-1.48*t);
    if(mode==5) {
        air=float2(x*.0063+.31*t,y*.0045+.76*t);
        d=(x+.38*y)+32*sin(y*.014+2*t)+52*cos(3*t);
    }
    float n=silkMist(air);
    float fb=silkMist(air*2.19+float2(n*2.44,n*2.37+.178*t)+4.1);
    float smoke=n*.56+fb*.44;
    float under=1-smoothstep(tip-107,tip+29,x);
    float channel=smoothstep(.0,1.35,t)*under*(1-smoothstep(6.09,7.89,t));
    float turbulence=(n-.5)*103+76*(fb-.5);
    float sep=abs(d+turbulence);
    float edge=37+channel*(54+33*fb);
    float opening=smoothstep(edge-60,edge+58,sep);
    float near=cnBand(sep-edge,59);
    float cloud=cnBand(sep-edge-42,133)*smoothstep(.27,.667,smoke);
    float3 color=nightColor(mode);
    float flare=in.extra.y;
    float squash=cnBand(x,w*.476);
    float high=cnBand(x-in.extra.x,294);
    float sun=.477+.38*high+.15*flare;
    float backscatter=saturate((smoke-.38)*3.1)*near;
    float ground=cnBand(d,147)*squash;
    float4 sky=wash(float3(.011,.025,.055)+color*(smoke*.72),
                    .226*ground*(.66+.34*channel));
    float ray=cnBand(d-27-38*sin(.007*t+.002*x),169)*squash;
    float edgeLight=cnBand(sep-edge+14,13)*smoothstep(.33,.59,smoke);
    float3 pigment=color*(.06+.92*fb)+cast*near*(.21+.32*fb*sun)+pale*backscatter*.318;
    if(mode==5) {
        float bleed=cnBand(y-281,97)+cnBand(y+204,124);
        float sulphur=smoothstep(.23,.754,smoke)*bleed;
        sky=overWash(sky,wash(float3(.294,.125,.095)+cast*.51*flare,sulphur*.344));
        pigment*=.644+.526*flare;
    }
    float density=opening*(.087+.596*cloud)*cnBand(sep-edge-62,140)*(.35+.65*squash);
    sky=overWash(sky,wash(pigment*1.231,density));
    sky=overWash(sky,wash(pale,(.162+.39*flare)*edgeLight*sun*channel));
    float rift=cnBand(sep-38,76)*smoothstep(.27,.77,fb);
    sky=overWash(sky,wash(cast,rift*channel*(.185+.162*flare)));
    if(mode==3 && y<96) {
        float vapor=cnBand(y+134+31*sin(x*.009+.83*t)+turbulence,82);
        sky=overWash(sky,wash(mix(color,pale,.16+.741*fb),vapor*.412*(1-.676*channel)));
        for(int j=0;j<2;j++) {
            float k=float(j),u=x+t*(7.66+12*k);
            float top=ridge(u,5.32+1.63*k)-288-61*k+.15*abs(x)-51*cnBand(x+128,215);
            float h=y-top+6*fb+1.64*glintNoise(p);
            float f=(1-smoothstep(-1.2,2.1,h))*smoothstep(-89.0,-12.0,h);
            float3 tint=float3(.049,.171,.229);
            sky=overWash(sky,wash(tint*(1.27-.63*k+.42*n)+pale*.127*cnBand(h,4),f*(.217+.176*k)));
        }
    }
    float streak=cnBand(d,3.48)+.37*cnBand(d,24);
    float shimmer=cnBand(d,118)*ray*high;
    sky=overWash(sky,wash(cast,shimmer*.166+.064*streak*channel));
    return sky*fade*(mode==5 ? .791:1.0);
}

// The tassels follow delayed poses; the long wake follows historical tip
// positions. A separate family of pressure waves only appears at speed.
float3 flightWake(float u,uint i,float4 frame,uint mode) {
    float t=frame.z, r=cnRand(i*47+47), k=cnRand(97*i+8), f=cnRand(i*78+37);
    Flight current=flying(t,frame.xy,mode);
    if(i<6) {
        float phase=t*(4.68+r)+f*1.7+7.87*u*(1+.28*k);
        Flight past=flying(t-u*.19,frame.xy,mode);
        float3 cord=flyingPoint(float3(-221,0,0),past);
        float3 silk=float3(-u*(217+153*f),u*(48*sin(phase)+113*(k-.63)),u*(83*r-44)*cos(.52*phase));
        return cord+rollZ(silk,current.angle)*current.size;
    }
    float angle=current.angle;
    float flight=smoothstep(4.48,5.69,t);
    if(i<12) {
        float3 p=flyingPoint(float3(638-984*u,0,0),current);
        float side=i%2==0 ? 1.0:-1.0;
        float displacement=(18+29*k)*sin(3.14*u)*side;
        p+=rollZ(float3(23*u,displacement*(1+.27*sin(u*7+.68*t+17*r)),-36*sin(3.14*u)),angle)*current.size;
        return p;
    }
    if(i<48) {
        if(mode==4) {
            float shoot=smoothstep(4.84,5.29,t);
            float gather=smoothstep(3.41,4.87,t);
            float side=i%2==0 ? 1.0:-1.0;
            float orbit=(float(i)/18)*magicTau+side*(.39*t+u*1.67);
            float radius=(.52+.48*r)*(243+245*u)*(1-.89*gather);
            float3 path=float3(radius*cos(orbit),radius*sin(orbit),-39+32*sin(orbit*3));
            path.xy*=min(1.0,frame.x/1052);
            float3 beam=flyingPoint(float3(609-u*1967,(2*f-1)*(24+79*u),-29),current);
            return mix(path,beam,shoot);
        }
        if(mode==5) {
            float lag=u*(.28+.56*r);
            Flight past=flying(t-lag,frame.xy,5);
            float x=i%3==0 ? 628:642-871*f;
            float3 pos=flyingPoint(float3(x,0,0),past);
            float shake=2*silkNoise(float2(31*u+t*3,177*f))-.97;
            return pos+float3(-u*(121+382*k),u*(69*shake+121*(r-.5)),u*66-39);
        }
        float age=u*(.61+1.23*r);
        Flight past=flying(t-age,frame.xy,mode);
        float startX=(i<27 ? 627-27*f:212+378*f);
        float3 p=flyingPoint(float3(startX,0,0),past);
        float phase=(6.64+1.45*k)*u+1.53*t+float(i%3)*2.094+(.8*k-.4);
        float spread=(24+142*f)*pow(u,.628)*(.63+flight*.5);
        float swirl=spread*sin(phase);
        float drift=spread*.83*cos(phase);
        // The wake remembers the curve rather than stretching a straight
        // streak behind a rotating prop. Shear trails across the cloud top.
        float3 jet=float3(-(252+281*k)*u,swirl+u*(147*k-74),drift-19);
        p+=rollZ(jet,past.angle)*past.size;
        p.y=mix(p.y,cloudY(p.x,frame.x)+swirl,u*.67);
        return p;
    }
    float rift=fract((float(i-48)*.1)+t*.641);
    float theta=magicTau*u;
    float rad=22+rift*(253+74*flight);
    float3 ring=float3(633-1143*rift,rad*cos(theta),rad*sin(theta));
    return flyingPoint(ring,current);
}
vertex Raster ribbonsVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                             constant uint &mode [[buffer(2)]]) {
    float t=frame.z,u=float(v/2)/128,side=(v&1) ? 1.0:-1.0;
    float f=cnRand(i*78+37),k=cnRand(i*97+8),r=cnRand(i*47+47);
    float3 p=flightWake(u,i,frame,mode);
    float3 d=flightWake(u+.0014,i,frame,mode)-p;
    float2 normal=float2(-d.y,d.x)/max(.001,length(d.xy));
    float3 cast=castColor(mode),pale=flareColor(mode);
    float3 color=mix(cast,pale,f);
    float fade=cnEnvelope(t);
    float power,width,type;
    if(i<6) {
        // Thin folded silk with a highlight down one selvage.
        float turn=cos(10*u+2.96*t+r*3);
        width=(.47+abs(turn))*(1.22+4.6*f)*pow(1.0-u,.64)+.12;
        color=mode==3 ? mix(float3(.052,.351,.419),float3(.49,.943,.952),r)
                 :mix(float3(.731,.039,.017),float3(1,.401,.099),r);
        power=(.47+.36*abs(turn))*smoothstep(0.0,.08,u)*(1-smoothstep(.76,1.0,u));
        type=1;
    } else if(i<12) {
        width=i<8 ? 21.4:(i<10 ? 4.39:1.43);
        power=(i<8 ? .49:(i<10 ? .92:.75))*smoothstep(0.0,.063,u)*(1-smoothstep(.18,.89,u));
        color=i<8 ? cast:pale;
        type=2;
    } else if(i<48) {
        width=i%5==0 ? 12+12*r : .81+3.01*r;
        float surge=.76+.24*cos(11.4*u+4.0*t+r*5.21);
        power=(i%5==0 ? .158:.36+r*.33)*smoothstep(.0,.13,u)*(1-smoothstep(.24,.984,u))*surge;
        if(mode==4) {
            if(i%3==0) color=float3(.11,.932,.848);
            power*=(.271+.574*smoothstep(4.9,5.26,t))*smoothstep(.61,1.53,t);
        }
        if(mode==5) {
            float rush=cnBand(t-1.3,.45)+cnBand(t-4.04,.52)+cnBand(t-5.36,.619);
            power*=.072+1.27*rush;
            if(i%4==0) color=float3(1,.22,.049);
        }
        type=0;
    } else {
        float rift=fract((float(i-48)*.1)+t*.641);
        width=(1.06+1.72*k)*(.9+sin(u*6.283)*.39);
        float speed=1-smoothstep(.62,2.13,t)+smoothstep(4.48,5.23,t);
        power=pow(saturate(.37*cos(12.566*u+3.6*t+7*f)+.57),2.7);
        power*=mode==3 ? .61*speed*smoothstep(.0,.12,rift)*(1-smoothstep(.27,.96,rift)):0;
        type=0;
    }
    p.xy+=normal*side*width;
    return Raster{magicProject(p,frame.xy),float2(side,u),float4(color,power*fade),float2(type,t)};
}
fragment float4 ribbonsFragment(Raster in [[stage_in]]) {
    float d=in.uv.x,u=in.uv.y;
    float intensity=cnBand(d,.346)+.22*cnBand(d,.8);
    if(in.extra.x==1) {
        float edge=cnBand(d-.79,.128)+cnBand(d+.93,.17);
        intensity=.43+.31*edge+.12*sin(d*17+u*7);
    }
    if(in.extra.x==2) intensity=.71*cnBand(d,.29)+.34*cnBand(d,.763);
    return light(in.color.rgb,intensity*in.color.a);
}

vertex Raster burstVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]],
                           constant uint &mode [[buffer(2)]]) {
    float t=frame.z,r=cnRand(i*211+13),f=cnRand(i*41+6),k=cnRand(i*29+11),g=cnRand(i+153);
    float2 q=cornerAt(v);
    float3 p;
    float2 extent;
    float3 color=mix(castColor(mode),flareColor(mode),r*r);
    Flight pose=flying(t,frame.xy,mode);
    float power,angle=pose.angle,type=0;
    if(i<8) {
        float d=cnBand(t-3.26,.36)+1.26*cnBand(t-5.31,.31);
        if(i<4) {
            p=flyingPoint(float3(637,0,0),pose);
            extent=i==0 ? float2(127,89):(i==1 ? float2(239,5.19):(i==2 ? float2(42,1.47):float2(27,18)));
            power=i==0 ? .68:(i==1 ? .71:(i==2 ? .88:.9));
            power*=.62+.57*d;
            color=i==0 ? castColor(mode):flareColor(mode);
            if(i==2) angle+=1.57;
            if(i==1) angle=pose.angle;
        } else if(i<6) {
            p=flyingPoint(float3(-3,0,13),pose);
            extent=i==4 ? float2(82,53):float2(114,2.4);
            color=i==4 ? castColor(mode):flareColor(mode);
            power=.28+.12*d;
            angle=pose.angle-.043;
        } else {
            float reach=(t<4.12 ? -340+293*(t-1.34):-226+696*(t-4.36));
            p=flyingPoint(float3(reach,4,12),pose);
            extent=i==6 ? float2(49,26):float2(71,2.47);
            power=.74*smoothstep(-80.0,51.0,reach)*(1-smoothstep(568.0,644.0,reach));
            color=flareColor(mode); angle+=i==6 ? .0:1.12;
        }
        p.z+=24;
        type=1;
    } else if(mode==4) {
        float gather=smoothstep(3.61,4.86,t);
        float launch=smoothstep(4.77+g*.29,6.83,t);
        float orbit=k*magicTau+(.34+.61*f)*t+gather*1.365;
        float rad=(119+436*r)*(1-.923*gather)+launch*(176+916*r);
        p=float3(rad*cos(orbit),rad*sin(orbit),-142+303*f);
        p.x+=launch*248;
        p.xy*=min(1.0,frame.x/1052);
        extent=float2(1.82+6.92*k+launch*19,.86+2.18*g*g);
        angle=orbit+1.57*(1-gather);
        power=(.226+.719*f)*(.59+.41*cos(11.37*t+9.112*k))*smoothstep(.12,1.15,t);
        power*=.72+.26*launch;
        if(i%2==0) color=float3(.17,.936,.91);
    } else if(i<171) {
        float path=fract(f+t*(.042+.032*k));
        p=float3((.61-1.21*path)*frame.x,(r-.5)*745,-80+171*g);
        p.y+=26*sin(f*7+t)+t*14;
        p.y+=p.x*.14;
        extent=float2((1.8+6*k*k)*(1.0+.73*f),1.4+3*k);
        power=(.147+.38*g)*(.57+.43*sin(5.92*f+t*3.19))*(1-smoothstep(.29,.5,abs(path-.5)));
    } else {
        float birth=.31+f*6.06;
        float life=.63+1.47*k;
        float age=t-birth;
        if(age<0 || age>life) return hidden();
        float u=age/life;
        Flight past=flying(birth,frame.xy,mode);
        float origin=i%4==0 ? 625:(r*751-174);
        p=flyingPoint(float3(origin,0,0),past);
        float side=i%2==0 ? -1.0:1.0;
        float travel=1-exp(-age*1.42);
        float vy=side*(36+381*g*g)*travel;
        float vx=-(232+514*r)*travel;
        float arc=18*sin(5*age+32*g)*travel;
        p+=rollZ(float3(vx,vy+arc-44*age*age,travel*(271*k-142)),past.angle);
        angle=past.angle+atan2(-vy,-vx);
        extent=float2((2+18*k*k)*(1.24-u),.91+2.77*g);
        power=(.48+1.07*r)*smoothstep(.0,.052,u)*(1-smoothstep(.102,.99,u));
        if(mode==5) {
            power*=.42+.598*stormPulse(birth);
            if(birth>5.13) {
                float x=frame.x*(g-.5);
                p=float3(x+68*age,.721*x-137*age*age+93*r-26,122*k);
                angle=-1.16*travel;
                extent=float2(1.41+15*f*f,1.1+2.6*g);
            }
        }
    }
    p.xy+=cnRotate(extent*q,angle);
    return Raster{magicProject(p,frame.xy),q,float4(color,power*cnEnvelope(t)),float2(type,0)};
}
fragment float4 burstFragment(Raster in [[stage_in]]) {
    float d=dot(in.uv,in.uv);
    float a=in.extra.x>.5 ? .74*exp(-4.88*d)+.49*exp(-37*d):.44*exp(-4.61*d)+.85*exp(-24*d);
    return light(in.color.rgb,a*in.color.a);
}

// Four concentric ranks enter from the edges at different inclinations.
// Keep the tips pointed inwards while the formation turns and telescopes.
vertex Raster processionVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]]) {
    float t=frame.z,r=cnRand(i*83+19),k=cnRand(i*61+39);
    float index=i<21 ? 0:(i<57 ? 1:(i<97 ? 2:3));
    float rank=i<21 ? float(i)/21:(i<57 ? float(i-21)/36:(i<97 ? float(i-57)/40:float(i-97)/40));
    float phi=rank*magicTau;
    float delay=.113*index+.143*(.5+.5*cos(phi*3))+.037*k;
    float arrive=smoothstep(.13+.75*delay,1.481+.92*delay,t);
    float gather=smoothstep(3.33+delay,4.43+delay,t);
    float life=(1-smoothstep(.687,1.0,gather))*smoothstep(.11,.71,arrive);
    if(life<.002) return hidden();
    float handed=index==1 || index==3 ? -1.0:1.0;
    float angle=phi+handed*(.571*t+.266*arrive+.481*gather)*(1.127-.132*index);
    float bank=.619*sin(t*2.16+.61*index+angle*3);
    float focus=min(1.0,frame.x/1052.0);
    float ring=187+111*index+67*index*.42;
    float dist=focus*(ring+715*(1-arrive))*(1-gather);
    float incline=.021+.271*index*(1-.54*gather);
    float3 origin=rollX(float3(dist*cos(angle),dist*sin(angle),0),incline);
    origin.y+=11*sin(t*3.6-.71);
    origin.z+=-42-39*index+25*cos(angle*3+index)+53*gather;
    float a=atan2(-origin.y,-origin.x)-handed*(.173+.269*(1-gather));
    const float2 profile[16]={float2(-2.84,0),float2(-1.14,.035),float2(-.29,.016),
        float2(-.267,.027),float2(-.247,.014),float2(-.102,.016),float2(-.093,.04),
        float2(-.067,.055),float2(-.034,.091),float2(-.059,.028),float2(-.02,.034),
        float2(.098,.025),float2(.45,.019),float2(.674,.012),float2(.75,.00005),float2(.77,0)};
    float2 coord=profile[v/2];
    float s=(v&1) ? 1.0:-1.0;
    float zoom=(94+14*index+18*k)*focus*(.36+.64*life);
    float3 local=rollX(float3(coord.x,s*coord.y*1.163,0),bank);
    // Curve the fading trail with the changing flow of the group.
    local.y+=pow(max(0.0,-coord.x-.29),1.71)*.063*handed;
    if(local.x<-.29) local.x=-.29+.636*(local.x+.29);
    float3 world=origin+rollZ(local,a)*zoom;
    float alpha=life*cnEnvelope(t)*smoothstep(.13,1.21,t)*(.63+.31*r)*(.63+.37*smoothstep(-327.0,120.0,world.z));
    return Raster{magicProject(world,frame.xy),float2(coord.x,s),float4(k,bank,r,alpha),float2(t,index)};
}
fragment float4 processionFragment(Raster in [[stage_in]]) {
    float x=in.uv.x,y=in.uv.y,k=in.color.x,b=in.color.y;
    float3 blue=float3(.178,.918,.877),gold=float3(1,.648,.272);
    float3 sky=mix(blue,gold,smoothstep(.53,.79,k));
    float a=in.color.a;
    float3 color;
    if(x<-.285) {
        a*=.57*cnBand(y,.35)*smoothstep(-2.84,-.212,x);
        color=sky;
    } else if (x<-.03) {
        color=mix(sky*.4,float3(1,.841,.484),.35+.47*cnBand(x+.079,.042));
    } else {
        float d=.61+.29*sign(y)+.46*cnBand(y,.13)+.32*cnBand(abs(y)-.87,.144);
        color=mix(sky,float3(.96,.989,1),.583)*d+.16*sin(1.18*in.extra.x+b+x*6);
    }
    return wash(color,a);
}

// Branches have their own fixed endpoints and share the main channel's
// displacement at the fork. Noise is continuous for each individual flash.
float electricDetail(float u,float key) {
    float value=0,amplitude=1;
    float f=6.0;
    for(int j=0;j<6;j++) {
        float h=u*f;
        float a=glintNoise(float2(floor(h),key+3.41*f));
        float b=glintNoise(float2(floor(h)+1,key+3.41*f));
        value+=amplitude*(mix(a,b,fract(h))-.5);
        amplitude*=.619; f*=2.19;
    }
    return value;
}
float2 boltMain(float u,float2 start,float2 end,float seed,float spread) {
    float2 norm=normalize(float2(start.y-end.y,end.x-start.x)+float2(.01));
    float v=electricDetail(u,seed);
    return mix(start,end,u)+norm*spread*sqrt(max(.0,sin(3.14159265*u)))*v;
}
vertex Raster lightningVertex(uint v [[vertex_id]],uint i [[instance_id]],constant float4 &frame [[buffer(0)]]) {
    uint group=i/29,n=i%29;
    float t=frame.z;
    // The last discharge stays at its point of origin even after the
    // sword exits. Jagged veins fade from the lower left to the upper right.
    if(t>5.03 && group>=3) {
        float u=float(v/2)/192,side=(v&1) ? 1.0:-1.0;
        float offset=float(group-3);
        float seed=19.26+offset*6.7;
        float2 start=float2(-.38*frame.x,-416+56*offset);
        float2 end=float2(.64*frame.x,517-89*offset);
        float phase=t-5.03-.139*offset;
        float spread=103+16*offset;
        float2 point=boltMain(u,start,end,seed,spread);
        float width=n==0 ? 36:(n==1 ? 8.91:3.06);
        float arrival=u;
        if(n>2) {
            float branch=.07+.72*cnRand(i+87);
            float2 root=boltMain(branch,start,end,seed,spread);
            float sg=n%2==0 ? 1.0:-1.0;
            float length=71+183*cnRand(i+613);
            float2 tail=root+length*float2(.73*sg+.154,-sg);
            point=boltMain(u,root,tail,seed+3.6*float(n),length*.448);
            width=(1.87+1.22*cnRand(i+996))*(1-smoothstep(.21,1.0,u));
            arrival=branch+.23*u;
        }
        float fade=smoothstep(.01,.217,phase-.566*arrival)
             *(1-smoothstep(.63,1.821,phase-.766*arrival));
        float strength=fade*(n==0 ? .28:(n==2 ? 1.26:.69))*(1-.248*offset);
        float3 tint=n==2 ? float3(1,.872,.471):float3(1,.361,.058);
        point+=side*width*float2(-.649,.761);
        return Raster{float4(2*point/frame.xy,.63,1),float2(side,u),
            float4(tint,strength*cnEnvelope(t)),float2(n,phase)};
    }
    float seq=floor((t-.58)/.76);
    float cycle=seq-(group/3);
    float startT=stormTime(cycle);
    float age=t-startT;
    if(cycle<.0 || cycle>6 || age<.0 || age>1.11) return hidden();
    float seed=cycle*3.4+float(group%3)*7.144;
    float f=glintNoise(float2(seed,n+49)), k=glintNoise(float2(seed,n*3+7));
    float u=float(v/2)/192,side=(v&1) ? 1.0:-1.0;
    float delay=n>2 ? .098*f:.0;
    float lifetime=max(0.0,age-delay);
    float progress=smoothstep(.0,.163,lifetime);
    float visibility=smoothstep(.0,.105,lifetime)*(1-smoothstep(.303,.894,lifetime));
    visibility*=smoothstep(.608,1.35,t)*(1-smoothstep(5.56,6.16,t));
    if(visibility<.004) return hidden();
    Flight pose=flying(t,frame.xy,5);
    bool arc=group%3==1;
    bool reverse=group%3==2;
    float x=reverse ? 13+148*glintNoise(float2(seed,51)):271+355*glintNoise(float2(seed,51));
    float3 hit=flyingPoint(float3(x,0,0),pose);
    float2 touch=magicProject(hit,frame.xy).xy*.5*frame.xy;
    float2 origin=magicProject(flyingPoint(float3(-296,0,0),pose),frame.xy).xy*.5*frame.xy;
    float2 point=magicProject(flyingPoint(float3(639,0,0),pose),frame.xy).xy*.5*frame.xy;
    float fromX=(.52*glintNoise(float2(seed,2))+(reverse ? -.481:-.22))*frame.x;
    float2 start=arc ? origin:float2(fromX,reverse ? -516.0:513.0);
    float2 end=arc ? point:touch;
    float scale=arc ? 122+42*sin(t*3):138;
    float split=.19+.696*k;
    float2 p;
    float thickness;
    if(n<3) {
        p=boltMain(u,start,end,seed,scale);
        thickness=(n==0 ? 37.0:(n==1 ? 9.3:3.27))*(.942+.201*sin(u*72));
    } else {
        float2 base=boltMain(split,start,end,seed,scale);
        float magnitude=62+146*f*f;
        float s=n%2==0 ? 1.0:-1.0;
        float2 tip=base+magnitude*float2(s*(.26+.67*k),reverse ? .78:-.78);
        if(arc) tip=base+magnitude*float2(.79,s*.68);
        p=boltMain(u,base,tip,seed+float(n)*3.15,magnitude*.43);
        thickness=(2.61+1.34*f)*(1-smoothstep(.14,1.0,u));
    }
    float arrival=n<3 ? u:split+u*.22;
    float alpha=visibility*(1-smoothstep(progress-.14,progress+.03,arrival));
    if(n==0) alpha*=.407;
    if(n>2) alpha*=.76*(1-smoothstep(.26,.99,u));
    if(arc) alpha*=.88;
    if(reverse) alpha*=.81;
    alpha*=1-smoothstep(309.0,481.0,abs(p.y));
    alpha*=1-smoothstep(.411,.82,abs(touch.x/frame.x));
    float2 norm=normalize(float2(start.y-end.y,end.x-start.x)+float2(.01));
    p+=norm*side*thickness;
    float3 tint=n==2 ? float3(1,.98,.824):float3(1,.51+.24*f,.116);
    return Raster{float4(2*p/frame.xy,.61,1),float2(side,u),float4(tint,alpha*cnEnvelope(t)),float2(n,age)};
}
fragment float4 lightningFragment(Raster in [[stage_in]]) {
    float intensity=cnBand(in.uv.x,.45)+.241*cnBand(in.uv.x,.83);
    if(in.extra.x==2) intensity*=1.91;
    return light(in.color.rgb,in.color.a*intensity);
}
