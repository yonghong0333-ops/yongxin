/* 最新消息內文：後台編輯器和消息內頁共用（需先載入 news.js） */
const RICH_FONTS=[["黑體","'PingFang TC', 'Microsoft JhengHei', sans-serif"],["明體","'Noto Serif TC', serif"],["楷體","'LXGW WenKai TC', serif"],["圓體","Huninn, sans-serif"]];
document.head.insertAdjacentHTML("beforeend",'<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Huninn&family=LXGW+WenKai+TC:wght@400;700&family=Noto+Serif+TC:wght@400;700&display=swap">');
const RICH_SIZES=["13px","15px","17px","20px","24px","30px","36px"];   /* 對應 <font size=1～7> */
const RICH_STYLES=["font-family","font-size","font-weight","font-style","text-decoration-line","color","text-align"];
/* 只留下排版需要的標籤和樣式，圖片只接受自己上傳的 */
function richClean(html){
  const src=new DOMParser().parseFromString(String(html||""),"text/html"), out=document.implementation.createHTMLDocument("");
  const walk=(from,to)=>{
    for(const n of from.childNodes){
      if(n.nodeType===3){ to.append(out.createTextNode(n.nodeValue)); continue; }
      if(n.nodeType!==1||/^(SCRIPT|STYLE|TEMPLATE|IFRAME|OBJECT|SVG|TITLE)$/i.test(n.nodeName)) continue;
      const tag=n.nodeName;
      if(tag==="IMG"){
        const url=n.getAttribute("src");
        if(ownImage({image:url})){ const i=out.createElement("img"); i.setAttribute("src",url); i.setAttribute("alt",""); to.append(i); }
        continue;
      }
      if(!/^(P|DIV|BR|B|STRONG|I|EM|U|S|STRIKE|SPAN|FONT|UL|OL|LI|H1|H2|H3)$/.test(tag)){ walk(n,to); continue; }
      const e=out.createElement(tag==="FONT"?"span":/^H/.test(tag)?"h3":tag.toLowerCase());
      for(const k of RICH_STYLES){
        const v=n.style.getPropertyValue(k);
        if(v&&!/url|expression|var\(/i.test(v)) e.style.setProperty(k,v);
      }
      if(tag==="FONT"){
        if(n.getAttribute("face")) e.style.fontFamily=n.getAttribute("face");
        if(n.getAttribute("color")) e.style.color=n.getAttribute("color");
        if(n.getAttribute("size")) e.style.fontSize=RICH_SIZES[n.getAttribute("size")-1]||"";
      }
      if(n.getAttribute("align")) e.style.textAlign=n.getAttribute("align");
      walk(n,e); to.append(e);
    }
  };
  walk(src.body,out.body);
  return out.body.innerHTML;
}
/* 舊消息只有純文字 */
const richFromText=t=>String(t||"").replace(/[&<>]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;"}[c])).replace(/\n/g,"<br>");
const richHtml=x=>x.html?richClean(x.html):richFromText(x.detail);
