"""Measures frame interpolation, motion blur and cut detection without a phone."""
import sys, moderngl, numpy as np, pathlib, subprocess
from PIL import Image, ImageDraw, ImageFilter
R=pathlib.Path(__file__).resolve().parent.parent/'mobile/android/app/src/main/assets/shaders'
c=moderngl.create_standalone_context(backend='egl')
pl=np.eye(4,dtype='f4');pl[0,0]=pl[1,1]=2
PS=[c.program(vertex_shader=(R/'quad.vert').read_text(),fragment_shader=(R/'motion.frag').read_text().replace('#version 300 es','#version 300 es\n#define MODE %d'%m)) for m in range(6)]
for p in PS:
    for n,v in (('place',pl),('texMatrix',np.eye(4,dtype='f4'))):
        if n in p: p[n].write(v.tobytes())
VS=[c.vertex_array(p,[(c.buffer(np.array([0,0,1,0,0,1,1,1],'f4').tobytes()),'2f','corner')]) for p in PS]
def S(k,v):
    if k in p: p[k].value=v
def tex(w,h,d=None):
    t=c.texture((w,h),4,d);t.repeat_x=t.repeat_y=False;return t
def run(out,mode,**k):
    global p
    p=PS[mode]
    c.framebuffer([out]).use()
    for n,v in k.items():
        if v is None: v=CUT
        if n in('a','b','prior','cut'): v.use({'a':0,'b':1,'prior':2,'cut':3}[n]);S(n,{'a':0,'b':1,'prior':2,'cut':3}[n])
        else:S(n,v)
    VS[mode].render(moderngl.TRIANGLE_STRIP)
def flow(A,B,f):
    W,H=A.size;L=max(W,H);prev=None
    for side in SIDES:
        w,h=max(8,W*side//L),max(8,H*side//L)
        sa,sb=tex(w,h),tex(w,h)
        for s,t in((A,sa),(B,sb)): run(t,mode=0,a=s,b=s,prior=s,texel=(1/w,1/h))
        if side==32:
            global CUT; CUT=tex(1,1); run(CUT,mode=4,a=sa,b=sb,prior=sa); print('cut value',CUT.read()[0]/255)
        o=tex(w,h);run(o,mode=1,a=sa,b=sb,prior=prev or sa,texel=(1/w,1/h),f=f,first=0. if prev else 1.);prev=o
    return prev
def up(im): return tex(*im.size,im.convert('RGBA').transpose(Image.FLIP_TOP_BOTTOM).tobytes())
def down(t): return Image.frombytes('RGBA',t.size,t.read()).transpose(Image.FLIP_TOP_BOTTOM).convert('RGB')
rng=np.random.default_rng(3)
SIDES=(32,64,128,256)
W,H=960,540
def noise(w,h,s):
    im=Image.fromarray(rng.integers(0,255,(h//s,w//s,3),dtype='u1')).resize((w,h),Image.BICUBIC);return im.filter(ImageFilter.GaussianBlur(3))
bg=noise(W+400,H+200,40);ball=noise(260,260,24)
m=Image.new('L',(260,260));ImageDraw.Draw(m).ellipse((4,4,256,256),fill=255)
def scene(t,cam=20,move=90):
    im=bg.crop((int(100+cam*t),50,int(100+cam*t)+W,50+H)).copy();im.paste(ball,(int(200+move*t),int(130+30*t)),m);return im
A,B=scene(0),scene(1)
psnr=lambda x,y:-10*np.log10(np.mean((np.asarray(x,float)-np.asarray(y,float))**2)/255**2)
ta,tb=up(A),up(B);sheet=Image.new('RGB',(W*2,H*3))
for i,f in enumerate((.25,.5,.75)):
    fl=flow(ta,tb,f);o=tex(W,H);run(o,mode=2,cut=None,a=ta,b=tb,prior=fl,f=f);r=down(o);T=scene(f)
    near=A if f<.5 else B; mixd=Image.blend(A,B,f)
    print(f,'interpolated %.1f dB, repeat frame %.1f, blend %.1f'%(psnr(r,T),psnr(near,T),psnr(mixd,T)))
    if f==.5: sheet.paste(r,(0,0));sheet.paste(T,(W,0));sheet.paste(mixd,(0,H))
fl=flow(ta,tb,0.);o=tex(W,H);run(o,mode=3,cut=None,a=ta,b=tb,prior=fl,amount=1.);sheet.paste(down(o),(W,H))
# a cut must not be mixed
C=noise(W,H,60);tc=up(C)
for f in(.3,.7):
    fl=flow(ta,tc,f);o=tex(W,H);run(o,mode=2,cut=None,a=ta,b=tc,prior=fl,f=f);r=down(o);print('cut',f,'to A %.1f to C %.1f'%(psnr(r,A),psnr(r,C)))
    if f==.3: sheet.paste(r,(0,2*H))
# unchanged pictures stay unchanged
fl=flow(ta,ta,.5);o=tex(W,H);run(o,mode=2,cut=None,a=ta,b=ta,prior=fl,f=.5);print('still',psnr(down(o),A));sheet.paste(A,(W,2*H))
fl=flow(ta,ta,0.);o2=tex(W,H);run(o2,mode=3,cut=None,a=ta,b=ta,prior=fl,amount=1.);print('still blur',psnr(down(o2),A))
sheet.resize((W,H*3//2)).save(sys.argv[1])
