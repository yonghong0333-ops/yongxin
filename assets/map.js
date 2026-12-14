/* 導航連結：依「設定」裡的導航地圖偏好（localStorage yx_map）決定用 Apple Maps 或 Google Maps
   auto＝蘋果裝置用 Apple Maps、其他用 Google Maps；非蘋果裝置沒有 Apple Maps */
function yxMapHref(address){
  const apple=/iPhone|iPad|iPod|Macintosh/.test(navigator.userAgent)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
  let p="auto"; try{p=localStorage.getItem("yx_map")||"auto"}catch(e){}
  if(p==="apple"&&!apple) p="auto";
  if(p==="auto") p=apple?"apple":"google";
  const q=encodeURIComponent(address);
  return p==="apple"?"https://maps.apple.com/?daddr="+q+"&dirflg=d":"https://www.google.com/maps/dir/?api=1&destination="+q;
}
