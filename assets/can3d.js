/* rh550 鐵罐模型：底圖用正面照（瓶蓋、罐頂、罐底），瓶身貼上 4 張照片拼成的一圈標籤，可 360° 轉。
   用 WebGL 畫：轉動時只改一個角度，手機上不會卡；不支援 WebGL 就保留原本的照片 */
async function mountCan(box){
  const load=src=>{const i=new Image(); i.src=src; return i.decode().then(()=>i)};
  const [base,wrap]=await Promise.all([load("assets/oil/rh550-spec-front.webp"),load("assets/oil/rh550-wrap.jpg?v=4")]);
  const cv=document.createElement("canvas");
  cv.width=720; cv.height=1140;
  const gl=cv.getContext("webgl",{premultipliedAlpha:true,antialias:false});
  if(!gl) throw new Error("no webgl");
  cv.tabIndex=0; cv.setAttribute("role","slider"); cv.setAttribute("aria-label","左右轉動瓶身");
  cv.setAttribute("aria-valuemin","0"); cv.setAttribute("aria-valuemax","359");
  /* 標籤在底圖上的位置（720×1140）：左右邊隨高度收窄，上下緣是橢圓弧 */
  const VS="attribute vec2 p;varying vec2 q;void main(){q=vec2(p.x*.5+.5,.5-p.y*.5)*vec2(720.,1140.);gl_Position=vec4(p,0.,1.);}";
  const FS=`precision highp float;
varying vec2 q; uniform sampler2D base,wrap; uniform float a;
void main(){
  vec4 col=texture2D(base,q/vec2(720.,1140.));
  float l=59.9+.0156*q.y, r=657.7-.0129*q.y, h=(r-l)*.5, u=(q.x-l-h)/h;
  if(abs(u)<1.){
    float c=sqrt(1.-u*u), top=197.5+.06*u+61.3*c, bot=1016.2+9.8*u+65.5*c;
    float m=clamp(q.y-top+.5,0.,1.)*clamp(bot-q.y+.5,0.,1.)*clamp((1.-abs(u))*h+.5,0.,1.);
    if(m>0.){
      vec3 t=texture2D(wrap,vec2(fract(a+asin(u)/6.2831853),clamp((q.y-top)/(bot-top),0.,1.))).rgb;
      float x=u*.5+.5, shade=1.-.55*(1.-smoothstep(0.,.14,x))-.5*smoothstep(.76,1.,x);
      t=t*shade+.07*smoothstep(.14,.24,x)*(1.-smoothstep(.24,.34,x));
      col=mix(col,vec4(t,1.),m);
    }
  }
  gl_FragColor=col;
}`;
  const setup=()=>{
    const prog=gl.createProgram();
    [[gl.VERTEX_SHADER,VS],[gl.FRAGMENT_SHADER,FS]].forEach(([type,src])=>{const s=gl.createShader(type); gl.shaderSource(s,src); gl.compileShader(s); gl.attachShader(prog,s)});
    gl.linkProgram(prog);
    if(!gl.getProgramParameter(prog,gl.LINK_STATUS)) return null;
    gl.useProgram(prog);
    gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());
    gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,1,-1,-1,1,1,1]),gl.STATIC_DRAW);
    const p=gl.getAttribLocation(prog,"p"); gl.enableVertexAttribArray(p); gl.vertexAttribPointer(p,2,gl.FLOAT,false,0,0);
    [["base",base],["wrap",wrap]].forEach(([name,img],n)=>{
      gl.activeTexture(gl.TEXTURE0+n); gl.bindTexture(gl.TEXTURE_2D,gl.createTexture());
      gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,true);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,img);
      [gl.TEXTURE_WRAP_S,gl.TEXTURE_WRAP_T].forEach(k=>gl.texParameteri(gl.TEXTURE_2D,k,gl.CLAMP_TO_EDGE));
      [gl.TEXTURE_MIN_FILTER,gl.TEXTURE_MAG_FILTER].forEach(k=>gl.texParameteri(gl.TEXTURE_2D,k,gl.LINEAR));
      gl.uniform1i(gl.getUniformLocation(prog,name),n);
    });
    return gl.getUniformLocation(prog,"a");
  };
  let ua=setup();
  if(!ua) throw new Error("webgl setup failed");
  let a=0, raf=0, frame=0;
  const paint=()=>{
    frame=0;
    const deg=(a%360+360)%360;
    gl.uniform1f(ua,deg/360); gl.drawArrays(gl.TRIANGLE_STRIP,0,4);
    cv.setAttribute("aria-valuenow",Math.round(deg)%360);
  };
  /* 手指移動很密集：一個畫面更新只畫一次 */
  const draw=()=>{if(!frame) frame=requestAnimationFrame(paint)};
  cv.addEventListener("webglcontextlost",e=>e.preventDefault());
  cv.addEventListener("webglcontextrestored",()=>{ua=setup(); draw()});
  const stop=()=>cancelAnimationFrame(raf);
  const turnTo=deg=>{   // 走最短的方向轉過去
    stop(); const from=a, d=((deg-a)%360+540)%360-180, t0=performance.now();
    if(matchMedia("(prefers-reduced-motion:reduce)").matches){a=deg; draw(); return}
    const step=t=>{const p=Math.min(1,Math.max(0,(t-t0)/700)); a=from+d*(1-(1-p)**3); draw(); if(p<1) raf=requestAnimationFrame(step)};
    raf=requestAnimationFrame(step);
  };
  let last=null;
  cv.onpointerdown=e=>{stop(); last=e.clientX; cv.setPointerCapture(e.pointerId)};
  cv.onpointermove=e=>{if(last===null) return; a-=(e.clientX-last)*.7; last=e.clientX; draw()};
  cv.onpointerup=cv.onpointercancel=()=>{last=null};
  cv.onkeydown=e=>{const d={ArrowLeft:15,ArrowRight:-15}[e.key]; if(d){e.preventDefault(); stop(); a+=d; draw()}};
  paint();
  box.replaceChildren(cv);
  return {turnTo,draw};
}
