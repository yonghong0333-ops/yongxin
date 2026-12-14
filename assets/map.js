/* 導航連結：依「設定」裡的導航地圖偏好（localStorage yx_map）決定用 Apple Maps、Google Maps 或 Waze
   auto＝蘋果裝置用 Apple Maps、其他用 Google Maps；非蘋果裝置沒有 Apple Maps */
let yxAddr="";
function yxMapHref(address){
  yxAddr=address;
  const apple=/iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
  let p="auto"; try{p=localStorage.getItem("yx_map")||"auto"}catch(e){}
  if(p==="apple"&&!apple) p="auto";
  if(p==="auto") p=apple?"apple":"google";
  const q=encodeURIComponent(address);
  if(p==="waze") return "https://waze.com/ul?q="+q+"&navigate=yes";
  return p==="apple"?"https://maps.apple.com/?daddr="+q+"&dirflg=d":"https://www.google.com/maps/dir/?api=1&destination="+q;
}
/* 改完設定按「返回」時，瀏覽器可能沿用舊畫面，重新套一次導航連結 */
addEventListener("pageshow",e=>{if(e.persisted&&yxAddr)document.querySelectorAll("[data-map]").forEach(a=>a.href=yxMapHref(yxAddr))});
