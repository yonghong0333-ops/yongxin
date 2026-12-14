/* 油品頁與後台前台編輯區共用：預設商品、圖片檢查 */
const PRODUCTS_DEFAULT=[
  {id:"gear",points:"85W/140：高黏度齒輪油，幫齒輪箱做好潤滑保護\n尖嘴軟管：直接擠入齒輪箱，換油乾淨俐落\n一條搞定：換機油時順手一起換",detail:"齒輪油該換就換，傳動更安心。\n\n85W/140 高黏度配方，幫後齒輪箱做好潤滑保護。尖嘴軟管包裝，換油乾淨俐落。\n\n換機油時順便換一條，愛車後段也要顧！",name:"YEBAHVA 齒輪油",price:"",image:"assets/oil/yebahva-gear.jpg"},
  {id:"rh1040e",points:"全合成：PAO 加酯類基礎油配方\n10W40：通勤、跑山都好用的黏度\nAPI SN：汽油引擎機油服務等級\nJASO MA2：機車四行程機油規格",detail:"熱血上路，就用全合成。\n\nPAO 加酯類配方，10W40 黏度，通過 API SN、JASO MA2 規格。日常通勤、假日跑山都適合。\n\n鐵罐包裝，質感十足。歡迎到店更換！",name:"藤森鐵罐合成 10W40",price:"",image:"assets/oil/redheat-10w40-ester.jpg"},
  {id:"rh550",points:"全合成：PAO 加酯類基礎油配方\n5W50：寬黏度，冷車與高溫都照顧\nAPI SN：汽油引擎機油服務等級\nJASO MA2：機車四行程機油規格",detail:"給愛車更寬廣的保護。\n\nPAO 加酯類全合成配方，5W50 黏度，兼顧冷車啟動與高溫保護，通過 API SN、JASO MA2 規格。\n\n常跑長途、重視引擎手感的您，值得試試！",name:"藤森鐵罐合成 5W50",price:"",image:"assets/oil/redheat-5w50.jpg"},
  {id:"rh1040",points:"10W40：日常代步常用黏度\nAPI SL：汽油引擎機油服務等級\nJASO MA2：機車四行程機油規格",detail:"通勤代步的實在好選擇。\n\n10W40 黏度，API SL、JASO MA2 規格，每天上下班、接送買菜都好用。\n\n定期換油，引擎順順跑！",name:"藤森合成 10W40",price:"",image:"assets/oil/redheat-10w40-sl.jpg"},
  {id:"m300",points:"SYM OIL：三陽品牌機油\n15W40：礦物機油，日常保養實在\n0.8L：小包裝，換油剛剛好\nJASO MA2：機車四行程機油規格，API SL",detail:"三陽車主的日常保養好夥伴。\n\nSYM OIL M300，15W40 黏度，API SL、JASO MA2 規格，0.8L 小包裝，速克達換油剛剛好。\n\n價格親民，定期保養沒負擔！",name:"三陽礦物機油 15W40",price:"",image:"assets/oil/sym-m300.jpg"},
  {id:"sym8200",points:"合成機油：SYM OIL 4F 8200+\n5W40：冷車啟動與高溫運轉兼顧\n1L：鐵罐包裝\nJASO MA2：機車四行程機油規格",detail:"升級合成機油，騎起來更有感。\n\nSYM OIL 4F 8200+，5W40 黏度、JASO MA2 規格，1L 鐵罐裝。冷車好啟動，高溫有保護。\n\n想給愛車好一點，就選它！",name:"SYM 4F 8200+ 5W-40",price:"",image:"assets/oil/sym-8200.jpg"},
  {id:"sym8200-08",points:"全合成：SYM OIL 4F 8200+\n5W40：冷車啟動與高溫運轉兼顧\n0.8L：鐵罐包裝\nJASO MA2：機車四行程機油規格",detail:"全新上架，全合成機油騎起來更有感。\n\nSYM OIL 4F 8200+，5W40 黏度、JASO MA2 規格，0.8L 鐵罐裝，全合成配方。冷車好啟動，高溫有保護。\n\n想給愛車好一點，就選它！",name:"SYM 4F 8200+ 5W-40 0.8L",price:"",image:"assets/oil/sym-8200-08.jpg"}
];
/* 新上架的內建商品：後台已存過清單、清單裡還沒有它時，自動補在最後（後台按儲存後就變成正式資料，之後可在後台改價格、刪除） */
const NEW_IDS=["sym8200-08"];
const withNew=l=>Array.isArray(l)?l.concat(PRODUCTS_DEFAULT.filter(p=>NEW_IDS.includes(p.id)&&!l.some(x=>x&&x.id===p.id))):l;
/* 有四面照片的商品可以整圈轉（順序：正面、刻度側、背面、握把側）；後台換掉主圖就不套用 */
const SPIN_FRAMES={
  "assets/oil/sym-m300.jpg":["assets/oil/sym-m300.jpg","assets/oil/sym-m300-side.jpg","assets/oil/sym-m300-back.jpg","assets/oil/sym-m300-grip.jpg"]
};
/* 有立體瓶身資料的商品：連續轉動不跳格；載入失敗就用上面的四張照片 */
const SPIN_3D={"assets/oil/sym-m300.jpg":"assets/oil/sym-m300-3d.json"};
/* 只接受內建照片與自己儲存區的圖片 */
const productImage=v=>typeof v==="string"&&!/["'<>\s]|\.\./.test(v)&&/^(assets\/oil\/|https:\/\/raw\.githubusercontent\.com\/yonghong0333-ops\/yongxin\/images\/|https:\/\/vuffwrcaanoiaymibofm\.supabase\.co\/storage\/v1\/object\/public\/site-images\/)/.test(v)?v:"";
/* 價格一律不顯示（含工資字樣一起隱藏）；要恢復顯示，把下面改成 true */
const SHOW_PRICE=false;
/* 只填數字就自動加上 $ */
const priceText=v=>{if(!SHOW_PRICE) return "";const p=String(v||"").trim();return !p?"價格請洽詢":/^[\d,]+$/.test(p)?"$"+p:p};
/* 有設定改價日期的話，台灣時間到了那天起改用新價格 */
const priceDue=x=>!!(x.price2&&x.from2&&new Date(Date.now()+8*3600e3).toISOString().slice(0,10)>=x.from2);
const livePrice=x=>priceDue(x)?x.price2:x.price;
/* 舊資料沒有詳細內容欄位時，用內建的規格 */
const productDetail=x=>x.detail!==undefined?x.detail:((PRODUCTS_DEFAULT.find(p=>p.id===x.id)||{}).detail||"");
const productPoints=x=>x.points!==undefined?x.points:((PRODUCTS_DEFAULT.find(p=>p.id===x.id)||{}).points||"");
