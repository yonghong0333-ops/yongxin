/* 前台 Cookie 同意。紀錄在 localStorage 的 cookie_consent：
   all＝允許（可記住偏好、載入統計）、essential＝僅基本功能 */
(()=>{
const KEY="cookie_consent", PREFS=["yx_pick"];   /* 非必要的偏好紀錄 */
let value=null; try{value=localStorage.getItem(KEY)}catch(e){}
if(value!=="all"&&value!=="essential") value=null;

/* 統計腳本掛載點：之後的分析工具只放在這裡，按「允許」的人才會載入 */
let statsLoaded=false;
function loadStats(){
  if(statsLoaded) return; statsLoaded=true;
  /* Vercel Web Analytics（要在 Vercel 專案的 Analytics 頁按 Enable 才會有資料） */
  window.va=window.va||function(){(window.vaq=window.vaq||[]).push(arguments)};
  const s=document.createElement("script"); s.defer=true; s.src="/_vercel/insights/script.js"; document.head.append(s);
}
function apply(){
  if(value==="all") loadStats();
  if(value==="essential") PREFS.forEach(k=>{try{localStorage.removeItem(k);sessionStorage.removeItem(k)}catch(e){}});
  document.dispatchEvent(new CustomEvent("yx:consent",{detail:value}));
}
/* 其他頁面用：yxConsent.all() 為 true 才記偏好 */
window.yxConsent={all:()=>value==="all"};

document.head.insertAdjacentHTML("beforeend",`<style>
.ck{position:fixed;left:12px;right:12px;bottom:calc(12px + env(safe-area-inset-bottom));z-index:60;max-width:420px;margin:0 auto;padding:18px;background:#fff;color:#17181d;border:1px solid #d5d7de;border-top:4px solid #d70f1c;border-radius:18px;box-shadow:0 14px 40px rgba(0,0,0,.28);line-height:1.6;text-align:left;animation:ckin .35s ease-out}
.ck b{display:block;font-size:18px}
.ck p{margin:6px 0 14px;font-size:14px;color:#555a66}
.ck div{display:flex;gap:10px}
.ck button{flex:1;min-height:46px;border-radius:12px;border:2px solid #17181d;background:#fff;color:#17181d;font-size:16px;font-weight:700;font-family:inherit;cursor:pointer;transition:transform .15s,filter .15s}
.ck button:active,.ck button.on{transform:scale(.94);filter:brightness(.9)}
.ck.out{pointer-events:none;animation:ckout .4s .12s cubic-bezier(.4,0,1,1) forwards}
.ck button[data-v=all]{background:#d70f1c;border-color:#d70f1c;color:#fff}
.ckset{display:block;margin:6px auto 0;padding:6px 10px;border:0;background:none;color:#8a8f9c;font-size:12px;font-family:inherit;text-decoration:underline;cursor:pointer}
@keyframes ckin{from{opacity:0;transform:translateY(24px)}}
@keyframes ckout{to{opacity:0;transform:translateY(calc(100% + 32px)) scale(.96)}}
@media(min-width:900px){.ck{left:auto;right:24px;bottom:24px;margin:0}}
@media(prefers-reduced-motion:reduce){.ck,.ck.out{animation:none}.ck.out{opacity:0}}
</style>`);

let box=null;
function open(){
  if(box) return;
  box=document.createElement("section");
  box.className="ck"; box.setAttribute("aria-label","Cookie 使用同意");
  box.innerHTML=`<b>允許使用 Cookie？</b><p>網站使用 Cookie 與瀏覽器儲存功能以優化瀏覽體驗與載入速度。</p><div><button type="button" data-v="essential">僅必要</button><button type="button" data-v="all">允許</button></div>`;
  box.addEventListener("click",e=>{
    const b=e.target.closest("button"); if(!b) return;
    value=b.dataset.v;
    try{localStorage.setItem(KEY,value)}catch(e){}
    const card=box; box=null; apply();
    /* 按下後：按鈕縮一下，卡牌往下滑出淡掉，再移除 */
    b.classList.add("on"); card.classList.add("out");
    setTimeout(()=>card.remove(),550);
  });
  document.body.append(box);
}

/* 頁尾的「Cookie 設定」：清掉紀錄、重新詢問 */
const copy=document.querySelector("footer .copy");
if(copy){
  const link=document.createElement("button");
  link.type="button"; link.className="ckset"; link.textContent="Cookie 設定";
  link.onclick=()=>{value=null;try{localStorage.removeItem(KEY)}catch(e){}open()};
  copy.after(link);
}
try{localStorage.removeItem("yx_cookie")}catch(e){}   /* 舊版紀錄 */
if(value) apply(); else open();
})();
