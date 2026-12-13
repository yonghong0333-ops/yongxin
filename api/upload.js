/* 最新消息圖片上傳到 GitHub 的 images 分支。Token 只放在 Vercel 環境變數 GITHUB_TOKEN，瀏覽器看不到 */
const REPO = "yonghong0333-ops/yongxin", BRANCH = "images";
const SB_URL = "https://vuffwrcaanoiaymibofm.supabase.co";
const SB_KEY = "sb_publishable_sg_pMhNDAhnDM4VJYIsbDw_0dzF00e-";

const gh = (path, method = "GET", body) => fetch(`https://api.github.com/repos/${REPO}/${path}`, {
  method, body: body && JSON.stringify(body),
  headers: {Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: "application/vnd.github+json", "User-Agent": "yongxin"}
});
async function ok(r){ const j = await r.json(); if(!r.ok) throw new Error(`GitHub ${r.status} ${j.message}`); return j; }

/* 第一次使用時建立獨立的圖片分支，並關掉它的自動部署 */
async function ensureBranch(){
  const r = await gh(`git/ref/heads/${BRANCH}`);
  if(r.ok) return;
  if(r.status !== 404) await ok(r);
  const tree = await ok(await gh("git/trees", "POST", {tree:[{path:"vercel.json", mode:"100644", type:"blob",
    content:'{"git":{"deploymentEnabled":false}}\n'}]}));
  const commit = await ok(await gh("git/commits", "POST", {message:"建立圖片分支", tree:tree.sha, parents:[]}));
  await ok(await gh("git/refs", "POST", {ref:`refs/heads/${BRANCH}`, sha:commit.sha}));
}

module.exports = async (req, res) => {
  const fail = (code, error) => res.status(code).json({error});
  if(req.method !== "POST") return fail(405, "只接受 POST");
  if(!process.env.GITHUB_TOKEN) return fail(500, "Vercel 還沒設定 GITHUB_TOKEN");
  try{
    /* 用登入者自己的權杖問資料庫：是不是管理員 */
    const who = await fetch(`${SB_URL}/rest/v1/rpc/is_admin`, {method:"POST", body:"{}",
      headers:{apikey:SB_KEY, Authorization:req.headers.authorization || "", "Content-Type":"application/json"}});
    if(!who.ok || await who.json() !== true) return fail(403, "只有管理員能上傳，請重新登入");

    const image = req.body && req.body.image;
    const buf = Buffer.from(typeof image === "string" ? image : "", "base64");
    if(buf.length < 4 || buf.length > 3145728 || buf[0] !== 0xff || buf[1] !== 0xd8) return fail(400, "圖片格式不對或太大");

    await ensureBranch();
    const name = `news/${Date.now().toString(36)}-${Math.random().toString(36).slice(2,8)}.jpg`;
    await ok(await gh(`contents/${name}`, "PUT", {message:"上傳最新消息圖片", branch:BRANCH, content:buf.toString("base64")}));
    res.status(200).json({url:`https://raw.githubusercontent.com/${REPO}/${BRANCH}/${name}`});
  }catch(e){ console.error(e); fail(502, e.message); }
};
