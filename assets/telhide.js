/* 不在營業時間就把「電話」按鈕藏起來（營業時間看後台設定；讀不到就不藏） */
(()=>{
  let data=null;
  const run=()=>{
    const st=data&&window.YXHours?YXHours.status(data):null;
    document.querySelectorAll("[data-tel],[data-tel-row]").forEach(a=>{a.style.display=st&&!st.open?"none":""});
  };
  window.yxTelRun=run;
  const start=()=>{
    try{data=JSON.parse(localStorage.getItem("yx_site"))||{}}catch(e){data={}}
    run(); setInterval(run,30000);
    if(typeof loadSite==="function") loadSite().then(d=>{if(d){data=d;run()}},()=>{});
  };
  if(window.YXHours) return start();
  const s=document.createElement("script"); s.src="/assets/hours.js"; s.onload=start; document.head.append(s);
})();
