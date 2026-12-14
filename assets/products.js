/* 油品頁與後台前台編輯區共用：預設商品、圖片檢查 */
const PRODUCTS_DEFAULT=[
  {id:"gear",detail:"齒輪油該換就換，傳動更安心。\n\n85W/140 高黏度配方，幫後齒輪箱做好潤滑保護。尖嘴軟管包裝，換油乾淨俐落。\n\n換機油時順便換一條，愛車後段也要顧！",name:"YEBAHVA 齒輪油",price:"",image:"assets/oil/yebahva-gear.jpg"},
  {id:"rh1040e",detail:"熱血上路，就用全合成。\n\nPAO 加酯類配方，10W40 黏度，通過 API SN、JASO MA2 規格。日常通勤、假日跑山都適合。\n\n鐵罐包裝，質感十足。歡迎到店更換！",name:"藤森鐵罐合成 10W40",price:"",image:"assets/oil/redheat-10w40-ester.jpg"},
  {id:"rh550",detail:"給愛車更寬廣的保護。\n\nPAO 加酯類全合成配方，5W50 黏度，兼顧冷車啟動與高溫保護，通過 API SN、JASO MA2 規格。\n\n常跑長途、重視引擎手感的您，值得試試！",name:"藤森鐵罐合成 5W50",price:"",image:"assets/oil/redheat-5w50.jpg"},
  {id:"rh1040",detail:"通勤代步的實在好選擇。\n\n10W40 黏度，API SL、JASO MA2 規格，每天上下班、接送買菜都好用。\n\n定期換油，引擎順順跑！",name:"藤森合成 10W40",price:"",image:"assets/oil/redheat-10w40-sl.jpg"},
  {id:"m300",detail:"三陽車主的日常保養好夥伴。\n\nSYM OIL M300，15W40 黏度，API SL、JASO MA2 規格，0.8L 小包裝，速克達換油剛剛好。\n\n價格親民，定期保養沒負擔！",name:"三陽礦物機油 15W40",price:"",image:"assets/oil/sym-m300.jpg"},
  {id:"sym8200",detail:"升級合成機油，騎起來更有感。\n\nSYM OIL 4F 8200+，5W40 黏度、JASO MA2 規格，1L 鐵罐裝。冷車好啟動，高溫有保護。\n\n想給愛車好一點，就選它！",name:"SYM 4F 8200+ 5W-40",price:"",image:"assets/oil/sym-8200.jpg"}
];
/* 只接受內建照片與自己儲存區的圖片 */
const productImage=v=>typeof v==="string"&&!/["'<>\s]|\.\./.test(v)&&/^(assets\/oil\/|https:\/\/raw\.githubusercontent\.com\/yonghong0333-ops\/yongxin\/images\/|https:\/\/vuffwrcaanoiaymibofm\.supabase\.co\/storage\/v1\/object\/public\/site-images\/)/.test(v)?v:"";
/* 只填數字就自動加上 $ */
const priceText=v=>{const p=String(v||"").trim();return !p?"價格請洽詢":/^[\d,]+$/.test(p)?"$"+p:p};
/* 舊資料沒有詳細內容欄位時，用內建的規格 */
const productDetail=x=>x.detail!==undefined?x.detail:((PRODUCTS_DEFAULT.find(p=>p.id===x.id)||{}).detail||"");
