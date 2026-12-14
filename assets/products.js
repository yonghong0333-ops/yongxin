/* 油品頁與後台前台編輯區共用：預設商品、圖片檢查 */
const PRODUCTS_DEFAULT=[
  {id:"gear",name:"YEBAHVA 齒輪油",price:"",image:"assets/oil/yebahva-gear.jpg"},
  {id:"rh1040e",name:"藤森鐵罐合成 10W40",price:"",image:"assets/oil/redheat-10w40-ester.jpg"},
  {id:"rh550",name:"藤森鐵罐合成 5W50",price:"",image:"assets/oil/redheat-5w50.jpg"},
  {id:"rh1040",name:"藤森合成 10W40",price:"",image:"assets/oil/redheat-10w40-sl.jpg"},
  {id:"m300",name:"三陽礦物機油 15W40",price:"",image:"assets/oil/sym-m300.jpg"},
  {id:"sym8200",name:"SYM 4F 8200+ 5W-40",price:"",image:"assets/oil/sym-8200.jpg"}
];
/* 只接受內建照片與自己儲存區的圖片 */
const productImage=v=>typeof v==="string"&&!/["'<>\s]|\.\./.test(v)&&/^(assets\/oil\/|https:\/\/raw\.githubusercontent\.com\/yonghong0333-ops\/yongxin\/images\/|https:\/\/vuffwrcaanoiaymibofm\.supabase\.co\/storage\/v1\/object\/public\/site-images\/)/.test(v)?v:"";
/* 只填數字就自動加上 $ */
const priceText=v=>{const p=String(v||"").trim();return !p?"價格請洽詢":/^[\d,]+$/.test(p)?"$"+p:p};
