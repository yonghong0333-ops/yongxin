/* 油品頁與後台前台編輯區共用：預設商品、圖片檢查 */
const PRODUCTS_DEFAULT=[
  {id:"gear",detail:"齒輪油\n黏度：85W/140",name:"YEBAHVA 齒輪油",price:"",image:"assets/oil/yebahva-gear.jpg"},
  {id:"rh1040e",detail:"全合成機油（PAO & ESTER）\n黏度：10W40\n規格：API SN / JASO MA2",name:"藤森鐵罐合成 10W40",price:"",image:"assets/oil/redheat-10w40-ester.jpg"},
  {id:"rh550",detail:"全合成機油（PAO & ESTER）\n黏度：5W50\n規格：API SN / JASO MA2",name:"藤森鐵罐合成 5W50",price:"",image:"assets/oil/redheat-5w50.jpg"},
  {id:"rh1040",detail:"黏度：10W40\n規格：API SL / JASO MA2",name:"藤森合成 10W40",price:"",image:"assets/oil/redheat-10w40-sl.jpg"},
  {id:"m300",detail:"黏度：15W40\n規格：API SL / JASO MA2\n容量：0.8L",name:"三陽礦物機油 15W40",price:"",image:"assets/oil/sym-m300.jpg"},
  {id:"sym8200",detail:"合成機油\n黏度：5W40\n規格：JASO MA2\n容量：1L",name:"SYM 4F 8200+ 5W-40",price:"",image:"assets/oil/sym-8200.jpg"}
];
/* 只接受內建照片與自己儲存區的圖片 */
const productImage=v=>typeof v==="string"&&!/["'<>\s]|\.\./.test(v)&&/^(assets\/oil\/|https:\/\/raw\.githubusercontent\.com\/yonghong0333-ops\/yongxin\/images\/|https:\/\/vuffwrcaanoiaymibofm\.supabase\.co\/storage\/v1\/object\/public\/site-images\/)/.test(v)?v:"";
/* 只填數字就自動加上 $ */
const priceText=v=>{const p=String(v||"").trim();return !p?"價格請洽詢":/^[\d,]+$/.test(p)?"$"+p:p};
/* 舊資料沒有詳細內容欄位時，用內建的規格 */
const productDetail=x=>x.detail!==undefined?x.detail:((PRODUCTS_DEFAULT.find(p=>p.id===x.id)||{}).detail||"");
