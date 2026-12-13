/* 營業時間：首頁後台與營業時間頁共用。
   資料：week＝每週固定（0＝週日）[{open,from,to}]，special＝特定日期 [{date,open,from,to}]，hours＝舊的文字寫法 */
window.YXHours=(()=>{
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
const mins=v=>+v.slice(0,2)*60 + +v.slice(3,5);
const spansOf=x=>x.open&&x.from&&x.to?[[mins(x.from),mins(x.to)]]:[];
const weekOf=d=>Array.isArray(d.week)&&d.week.length===7?d.week.map(spansOf):parseHours(d.hours||HOURS_DEFAULT);
/* 台灣時間的今天起第 i 天 */
const twDate=(i=0,now=Date.now())=>new Date(now+8*3600e3+i*864e5).toISOString().slice(0,10);
const dow=date=>new Date(date+"T00:00:00Z").getUTCDay();
/* 特定日期優先，其次每週固定 */
function dayHours(d,date){
  const sp=(d.special||[]).find(x=>x.date===date);
  return sp?{spans:spansOf(sp),special:true}:{spans:weekOf(d)[dow(date)],special:false};
}
/* 現在有沒有營業；今天的時間看不懂就回 null，不亂猜 */
function status(d,now=Date.now()){
  const t=new Date(now+8*3600e3), min=t.getUTCHours()*60+t.getUTCMinutes();
  const today=dayHours(d,twDate(0,now)).spans;
  if(!today) return null;
  const cur=today.find(([a,b])=>min>=a&&min<b);
  if(cur) return {open:true,note:"今天營業到 "+hhmm(cur[1])};
  for(let i=0;i<60;i++){
    const date=twDate(i,now), spans=dayHours(d,date).spans;
    if(!spans) break;
    const next=spans.find(([a])=>i>0||a>min);
    if(next){
      const when=i===0?"今天":i===1?"明天":i<7?DAY_NAMES[dow(date)]:+date.slice(5,7)+"/"+ +date.slice(8);
      return {open:false,note:when+" "+hhmm(next[0])+" 開始營業"};
    }
  }
  return {open:false,note:""};
}
/* 舊文字 → 後台的 7 格 */
const weekForm=d=>Array.isArray(d.week)&&d.week.length===7?d.week:parseHours(d.hours||HOURS_DEFAULT)
  .map(s=>s&&s.length?{open:true,from:hhmm(s[0][0]),to:hhmm(s[s.length-1][1])}:{open:false,from:"09:00",to:"18:00"});
/* 7 格 → 首頁「聯絡我們」顯示的文字（相同時段的連續日子併成一行） */
function weekText(week){
  const lines=[];
  for(const d of [1,2,3,4,5,6,0]){
    const t=week[d].open?week[d].from+"–"+week[d].to:"公休", last=lines[lines.length-1];
    if(last&&last.t===t) last.b=d; else lines.push({a:d,b:d,t});
  }
  return lines.map(l=>DAY_NAMES[l.a]+(l.a===l.b?"":"至"+DAY_NAMES[l.b])+" "+l.t).join("\n");
}
return {HOURS_DEFAULT,DAY_NAMES,parseHours,spanText,twDate,dow,dayHours,status,weekForm,weekText};
})();
