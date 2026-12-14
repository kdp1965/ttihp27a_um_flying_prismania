#!/usr/bin/env python3
"""Build ref/harness.html from the original page.

The harness is the original drawing code, untouched, with its interactive tail
replaced by a small dispatcher that renders what the URL asks for and writes the
raw bytes into the document as base64, so a headless browser can dump them:

  ?mode=frame&t=1.5,2.0   RGB222 index bytes (one per pixel) of the dithered frame
  ?mode=rgb&t=1.5         24-bit RGB of the frame before quantization
  ?mode=sky               24-bit RGB of the baked nebula
  ?mode=wing&phase=0.3&scale=0.5&w=48&h=56&ox=-4&oy=36   RGBA of one wing pose
                         (&rot=0.5 also turns it about its shoulder by that many radians)
  ?mode=info              JSON: the flock and the looped event list
"""
import pathlib, sys
here = pathlib.Path(__file__).parent
src = (here / "Flying-Prisms-RGB222.html").read_text()

def swap(text, old, new):
    assert text.count(old) == 1, old
    return text.replace(old, new)

src = swap(src, "c=canvas.getContext('2d',{alpha:false})",
                "c=canvas.getContext('2d',{alpha:!!canvas.wantAlpha})")
src = swap(src, "return {draw,fire,reduce(v){soft=v},events}",
                "return {draw,fire,reduce(v){soft=v},events,c,wing,crystal,space,flock,position,drawBird}")
head, tail = src.split("sizeScene();idle();requestAnimationFrame(frame);")
tail_new = r"""
const q=new URLSearchParams(location.search), mode=q.get('mode')||'frame';
const num=(k,d)=>q.has(k)?parseFloat(q.get(k)):d;
function b64(u8){let s='';for(let i=0;i<u8.length;i+=0x8000)s+=String.fromCharCode.apply(null,u8.subarray(i,i+0x8000));return btoa(s)}
function rgbOnly(d){const o=new Uint8Array(d.length/4*3);for(let i=0,j=0;i<d.length;i+=4){o[j++]=d[i];o[j++]=d[i+1];o[j++]=d[i+2]}return o}
const lines=[];
width=640;height=480;
if(mode==='wing'){
  const w=num('w',64),h=num('h',64),cv=makeSurface(w,h);cv.wantAlpha=true;
  const api=flyingPrisms(cv,makeSurface,w,h,true),c=api.c,s=num('scale',1);
  for(const ph of (q.get('phase')||'0').split(',')){
    c.setTransform(1,0,0,1,0,0);c.clearRect(0,0,w,h);
    c.setTransform(s,0,0,s,num('ox',0),num('oy',0));c.lineJoin='round';
    c.translate(20,3);c.rotate(num('rot',0));c.translate(-20,-3);   // turn it about its shoulder
    api.wing(1,parseFloat(ph),num('wscale',1.05));
    lines.push(b64(c.getImageData(0,0,w,h).data));
  }
}else{
  scene=makeSurface(640,480);
  stage=scene.getContext('2d',{alpha:false,willReadFrequently:true});
  animation=flyingPrisms(scene,makeSurface,640,480,true);
  pixels=rgb222(640,480);
  if(mode==='sky'){
    lines.push(b64(rgbOnly(animation.space.getContext('2d').getImageData(0,0,640,480).data)));
  }else if(mode==='info'){
    const flock=animation.flock;
    lines.push(JSON.stringify({flock,events:animation.events.map(e=>Object.assign({},e,{who:flock.indexOf(e.who)}))}));
  }else for(const ts of (q.get('t')||'0').split(',')){
    animation.draw(parseFloat(ts));
    const f=stage.getImageData(0,0,640,480);
    if(mode==='rgb')lines.push(b64(rgbOnly(f.data)));
    else lines.push(b64(pixels.pack(f.data,q.get('dither')!=='0')));
  }
}
document.body.innerHTML='<pre id="dump">'+lines.join('\n')+'</pre>';
"""
(here / "harness.html").write_text(head + tail_new + tail)
