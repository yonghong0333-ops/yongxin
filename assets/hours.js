/* 把後台填的營業時間文字（一行一組，例：週一至週五 09:00–20:00、週日 公休）算成每天的時段 */
const HOURS_DEFAULT="週一至週五 09:00–20:00\n週六 09:00–18:00\n週日 公休";
const DAY_NAMES=["週日","週一","週二","週三","週四","週五","週六"];
const DAY_NO={日:0,天:0,一:1,二:2,三:3,四:4,五:5,六:6};
/* 回傳 7 格（0＝週日）：[[開,關],…] 以分鐘計；[] 是公休；null 是沒寫到或看不懂 */
function parseHours(text){
  const week=Array(7).fill(null);
  const lines=String(text||"").normalize("NFKC").replace(/<br\s*\/?>/gi,"\n").split(/\n|;/);
  for(const line of lines){
    const s=line.replace(/星期|禮拜|周/g,"週").replace(/[–—−‐~〜]|至|到/g,"-").trim();
    const cut=s.search(/\d{1,2}:\d{2}|公休|店休|休息|休/);
    if(cut<0) continue;
    const head=s.slice(0,cut), tail=s.slice(cut), days=new Set();
    if(/每天|每日|全年/.test(head)) for(let d=0;d<7;d++) days.add(d);
    const rest=head.replace(/週?([一二三四五六日天])\s*-\s*週?([一二三四五六日天])/g,(_,a,b)=>{
      for(let d=DAY_NO[a],i=0;i<7;i++,d=(d+1)%7){days.add(d);if(d===DAY_NO[b])break}
      return " ";
    });
    for(const c of rest.match(/[一二三四五六日天]/g)||[]) days.add(DAY_NO[c]);
    const spans=[...tail.matchAll(/(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})/g)]
      .map(m=>[+m[1]*60+ +m[2], +m[3]*60+ +m[4]]).filter(([a,b])=>b>a);
    if(!spans.length&&!/休/.test(tail)) continue;
    for(const d of days) week[d]=spans;
  }
  return week;
}
const hhmm=m=>String(Math.floor(m/60)).padStart(2,"0")+":"+String(m%60).padStart(2,"0");
const spanText=spans=>spans.length?spans.map(([a,b])=>hhmm(a)+"–"+hhmm(b)).join("、"):"公休";
/* 以台灣時間判斷現在有沒有營業；今天的時間看不懂就回 null，不亂猜 */
function shopStatus(week,now=Date.now()){
  const t=new Date(now+8*3600e3), day=t.getUTCDay(), min=t.getUTCHours()*60+t.getUTCMinutes();
  const today=week[day];
  if(!today) return null;
  const cur=today.find(([a,b])=>min>=a&&min<b);
  if(cur) return {open:true,day,note:"今天營業到 "+hhmm(cur[1])};
  for(let i=0;i<8;i++){
    const d=(day+i)%7, spans=week[d];
    if(!spans) break;
    const next=spans.find(([a])=>i>0||a>min);
    if(next) return {open:false,day,note:(i===0?"今天 ":i===1?"明天 ":DAY_NAMES[d]+" ")+hhmm(next[0])+" 開始營業"};
  }
  return {open:false,day,note:""};
}
