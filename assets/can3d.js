/* rh550 鐵罐模型：底圖用正面照（瓶蓋、罐頂、罐底），瓶身貼上 4 張照片拼成的一圈標籤，可 360° 轉 */
async function mountCan(box){
  const load=src=>{const i=new Image(); i.src=src; return i.decode().then(()=>i)};
  const [base,wrap]=await Promise.all([load("assets/oil/rh550-spec-front.webp"),load("assets/oil/rh550-wrap.jpg")]);
  const cv=document.createElement("canvas"), g=cv.getContext("2d");
  cv.width=720; cv.height=1140;
  cv.tabIndex=0; cv.setAttribute("role","slider"); cv.setAttribute("aria-label","左右轉動瓶身");
  cv.setAttribute("aria-valuemin","0"); cv.setAttribute("aria-valuemax","359");
  /* 標籤在底圖上的位置：左右邊、上下緣兩側與中央的高度 */
  const CX=361, R=292, TS=212, TC=256, BS=996, BC=1103;
  let a=0, raf=0;
  const draw=()=>{
    g.clearRect(0,0,720,1140); g.drawImage(base,0,0);
    g.save(); g.beginPath();
    for(let x=-R;x<=R;x+=4){const c=Math.sqrt(1-(x/R)**2); g.lineTo(CX+x,TS+(TC-TS)*c)}
    for(let x=R;x>=-R;x-=4){const c=Math.sqrt(1-(x/R)**2); g.lineTo(CX+x,BS+(BC-BS)*c)}
    g.closePath(); g.clip();
    for(let x=-R;x<R;x++){
      const u=(x+.5)/R, c=Math.sqrt(1-u*u), deg=((a+Math.asin(u)*180/Math.PI)%360+360)%360;
      const top=TS+(TC-TS)*c, bottom=BS+(BC-BS)*c;
      g.drawImage(wrap,Math.min(wrap.width-2,deg/360*wrap.width),0,2,wrap.height,CX+x,top,1.6,bottom-top);
    }
    /* 圓柱的明暗與反光 */
    const s=g.createLinearGradient(CX-R,0,CX+R,0);
    [[0,"rgba(0,0,0,.6)"],[.14,"rgba(0,0,0,.12)"],[.24,"rgba(255,255,255,.1)"],[.34,"rgba(0,0,0,0)"],[.78,"rgba(0,0,0,.05)"],[1,"rgba(0,0,0,.62)"]].forEach(p=>s.addColorStop(...p));
    g.fillStyle=s; g.fillRect(CX-R,TS,R*2,BC-TS); g.restore();
    cv.setAttribute("aria-valuenow",Math.round((a%360+360)%360));
  };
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
  draw();
  box.replaceChildren(cv);
  return {turnTo,draw};
}
