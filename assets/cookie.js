/* 前台的 Cookie 同意卡牌：選過就不再出現（存在 yx_cookie：all＝允許、need＝僅必要） */
(()=>{
let saved; try{saved=localStorage.getItem("yx_cookie")}catch(e){}
if(saved) return;
document.head.insertAdjacentHTML("beforeend",`<style>
.ck{position:fixed;left:12px;right:12px;bottom:calc(12px + env(safe-area-inset-bottom));z-index:60;max-width:420px;margin:0 auto;padding:18px;background:#fff;color:#17181d;border:1px solid #d5d7de;border-top:4px solid #d70f1c;border-radius:18px;box-shadow:0 14px 40px rgba(0,0,0,.28);line-height:1.6;animation:ckin .35s ease-out}
.ck b{display:block;font-size:18px}
.ck p{margin:6px 0 14px;font-size:14px;color:#555a66}
.ck div{display:flex;gap:10px}
.ck button{flex:1;min-height:46px;border-radius:12px;border:2px solid #17181d;background:#fff;color:#17181d;font:700 16px/1 inherit;font-family:inherit;cursor:pointer}
.ck button[data-v=all]{background:#d70f1c;border-color:#d70f1c;color:#fff}
@keyframes ckin{from{opacity:0;transform:translateY(24px)}}
@media(min-width:900px){.ck{left:auto;right:24px;bottom:24px;margin:0}}
@media(prefers-reduced-motion:reduce){.ck{animation:none}}
</style>`);
const box=document.createElement("section");
box.className="ck"; box.setAttribute("aria-label","Cookie 使用同意");
box.innerHTML=`<b>🍪 允許使用 Cookie？</b><p>我們用 Cookie 與瀏覽器儲存功能來保持登入、讓網頁開得更快。</p><div><button type="button" data-v="need">僅必要</button><button type="button" data-v="all">允許</button></div>`;
box.addEventListener("click",e=>{
  const b=e.target.closest("button"); if(!b) return;
  try{localStorage.setItem("yx_cookie",b.dataset.v)}catch(e){}
  box.remove();
});
document.body.append(box);
})();
