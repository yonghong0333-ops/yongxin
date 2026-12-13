/* 首頁、消息內頁共用：最新消息預設值與讀取 */
const SB_URL="https://vuffwrcaanoiaymibofm.supabase.co";
const SB_KEY="sb_publishable_sg_pMhNDAhnDM4VJYIsbDw_0dzF00e-";
const NEWS_DEFAULT=[
  {id:"winter",title:"機車冬季健檢活動",text:"即日起至 12/31，享免費檢查服務！",detail:"活動期間到店享免費檢查，建議先打電話約時間。",until:"2026-12-31"},
  {id:"care",title:"定期保養別忘了",text:"機油、煞車、輪胎一起檢查",detail:"依里程與車況，提醒您該做的項目。",until:""},
  {id:"start",title:"車子發不動？",text:"先打電話給我們",detail:"打電話或用 LINE 跟我們說明狀況。",until:""}
];
/* 只接受自己儲存區的圖片 */
const IMAGE_BASES=[SB_URL+"/storage/v1/object/public/site-images/", /* 以前上傳的 */
  "https://raw.githubusercontent.com/yonghong0333-ops/yongxin/images/"];
const ownImage=x=>typeof x.image==="string"&&IMAGE_BASES.some(b=>x.image.startsWith(b))&&!/["'<>\s]/.test(x.image);
const newsImage=x=>ownImage(x)?x.image:"assets/news.jpg";
/* 上下架時間（台灣時間）。舊資料只有日期：上架算 00:00:00，下架算 23:59:59 */
const at=(v,end)=>Date.parse((v.length===10?v+(end?"T23:59:59":"T00:00:00"):v)+"+08:00");
const notYet=v=>!!v&&Date.now()<at(v);
const ended=v=>!!v&&Date.now()>=at(v,true)+1000;
/* 讀後台存的內容；連不上時用上次的快取 */
function loadSite(){
  const cached=()=>{try{return JSON.parse(localStorage.getItem("yx_site"))}catch(e){return null}};
  return fetch(SB_URL+"/rest/v1/site_content?select=data&id=eq.1",{headers:{apikey:SB_KEY}})
    .then(r=>{if(!r.ok) throw 0;return r.json()})
    .then(r=>{const d=r[0]?r[0].data:null;try{d?localStorage.setItem("yx_site",JSON.stringify(d)):localStorage.removeItem("yx_site")}catch(e){}return d})
    .catch(cached);
}
