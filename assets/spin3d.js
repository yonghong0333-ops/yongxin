/* 用四面照片做立體瓶身：外形取自照片輪廓，任何角度都能連續轉（WebGL，不用外部套件） */
async function mountSpin3D(box,url){
  const cfg=await (await fetch(url)).json();
  const tex=new Image(); tex.src=cfg.tex; await tex.decode();
  const cv=document.createElement("canvas"), gl=cv.getContext("webgl",{antialias:true,premultipliedAlpha:false});
  if(!gl) return null;
  const [F,L,B,R]=cfg.views, rows=F.length, SEG=128, mid=cfg.w/2, H=cfg.height;
  const data=[], idx=[];
  for(let i=0;i<rows;i++){
    /* 這一層的寬（正、背面）和深（兩側）。背面與握把側的左右方向相反 */
    const x0=(F[i][0]-mid + mid-B[i][1])/2, x1=(F[i][1]-mid + mid-B[i][0])/2;
    const z0=(L[i][0]-mid + mid-R[i][1])/2, z1=(L[i][1]-mid + mid-R[i][0])/2;
    const cx=(x0+x1)/2, cz=(z0+z1)/2, a=(x1-x0)/2, b=(z1-z0)/2;
    const round=i<rows*.17&&Math.abs(a-b)/Math.max(a,b,1)<.25, p=round?2:4;   // 瓶蓋是圓的，瓶身是圓角方形
    const y=H/2-i*H/(rows-1), v=(cfg.top+i*H/(rows-1))/cfg.h;
    for(let j=0;j<=SEG;j++){
      const t=j/SEG*Math.PI*2, c=Math.cos(t), s=Math.sin(t);
      const sx=Math.sign(c)*Math.abs(c)**(2/p), sz=Math.sign(s)*Math.abs(s)**(2/p);
      let nx=Math.sign(c)*Math.abs(c)**(2-2/p)/(a||1), nz=Math.sign(s)*Math.abs(s)**(2-2/p)/(b||1);
      const n=Math.hypot(nx,nz)||1; nx/=n; nz/=n;
      const fx=(sx+1)/2, fz=(sz+1)/2, at=(V,f,k)=>(V[i][0]+(V[i][1]-V[i][0])*f+k*cfg.w)/(cfg.w*4);
      data.push(cx+a*sx,y,cz+b*sz, nx,nz, at(F,fx,0),at(L,fz,1),at(B,1-fx,2),at(R,1-fz,3), v, round?1:0, at(F,0,0),at(F,1,0), sx,sz);
    }
  }
  for(let i=0;i<rows-1;i++)for(let j=0;j<SEG;j++){const p=i*(SEG+1)+j,q=p+SEG+1;idx.push(p,q,p+1,p+1,q,q+1)}
  const sh=(type,src)=>{const s=gl.createShader(type);gl.shaderSource(s,src);gl.compileShader(s);return s};
  const pr=gl.createProgram();
  gl.attachShader(pr,sh(gl.VERTEX_SHADER,`attribute vec3 p;attribute vec2 n;attribute vec4 u;attribute float v;uniform float a;uniform vec2 s;varying vec2 N;varying vec4 U;varying float V;attribute float o;attribute vec2 e,l;varying float O,C;
    void main(){float c=cos(a),q=sin(a);float x=c*p.x+q*p.z,z=-q*p.x+c*p.z;gl_Position=vec4(x*s.x,p.y*s.y,-z/2000.,1.);N=n;U=u;V=v;O=o;C=mix(e.x,e.y,(c*l.x+q*l.y+1.)/2.);}`));
  gl.attachShader(pr,sh(gl.FRAGMENT_SHADER,`precision mediump float;uniform sampler2D t;varying vec2 N;varying vec4 U;varying float V;varying float O,C;
    void main(){vec2 n=normalize(N);vec4 w=vec4(max(n.y,0.),max(-n.x,0.),max(-n.y,0.),max(n.x,0.));w*=w;w*=w;w*=w;w/=dot(w,vec4(1.));
    gl_FragColor=texture2D(t,vec2(U.x,V))*w.x+texture2D(t,vec2(U.y,V))*w.y+texture2D(t,vec2(U.z,V))*w.z+texture2D(t,vec2(U.w,V))*w.w;
    gl_FragColor=mix(gl_FragColor,texture2D(t,vec2(C,V)),step(.5,O));}`));   // 瓶蓋各角度都一樣，固定用正面照
  gl.linkProgram(pr); if(!gl.getProgramParameter(pr,gl.LINK_STATUS)) return null; gl.useProgram(pr);
  gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(data),gl.STATIC_DRAW);
  [["p",3,0],["n",2,3],["u",4,5],["v",1,9],["o",1,10],["e",2,11],["l",2,13]].forEach(([name,size,off])=>{const l=gl.getAttribLocation(pr,name);gl.enableVertexAttribArray(l);gl.vertexAttribPointer(l,size,gl.FLOAT,false,60,off*4)});
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer()); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint16Array(idx),gl.STATIC_DRAW);
  gl.bindTexture(gl.TEXTURE_2D,gl.createTexture()); gl.texImage2D(gl.TEXTURE_2D,0,gl.RGB,gl.RGB,gl.UNSIGNED_BYTE,tex);
  [[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE],[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR]].forEach(([k,v])=>gl.texParameteri(gl.TEXTURE_2D,k,v));
  gl.enable(gl.DEPTH_TEST);
  const ua=gl.getUniformLocation(pr,"a"), us=gl.getUniformLocation(pr,"s");
  cv.style.cssText="display:block;width:100%;height:100%;pointer-events:none";
  let angle=0;
  const draw=deg=>{
    angle=deg;
    const d=Math.min(devicePixelRatio||1,2), w=Math.round(box.clientWidth*d), h=Math.round(box.clientHeight*d);
    if(cv.width!==w||cv.height!==h){cv.width=w;cv.height=h;gl.viewport(0,0,w,h)}
    const k=(box.clientHeight-46)/H;   // 上 20、下 26 的留白，和原本照片一樣
    gl.uniform2f(us,2*k/box.clientWidth,2*k/box.clientHeight);
    gl.uniform1f(ua,deg*Math.PI/180);
    gl.clearColor(1,1,1,1); gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
    gl.drawElements(gl.TRIANGLES,idx.length,gl.UNSIGNED_SHORT,0);
  };
  box.prepend(cv); addEventListener("resize",()=>draw(angle));
  return {draw};
}
