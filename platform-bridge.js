(() => {
  document.documentElement.style.visibility = "hidden";
  const keys = () => Object.keys(localStorage).filter(k => /mathe|lineare|quadr|function|system/i.test(k));
  const path = location.pathname.replace(/^.*\/motemotika\//, "");
  const goLogin = () => {
    const root = new URL("../index.html", location.href);
    root.searchParams.set("next", path);
    location.replace(root.href);
  };
  const mergeState = (local, remote) => {
    const a = local || {}, b = remote || {};
    const out = {...b, ...a};
    for (const field of ["done","lexProgress"]) out[field] = {...(b[field]||{}), ...(a[field]||{})};
    if (a.attempts || b.attempts) {
      out.attempts = {...(b.attempts||{})};
      for (const [id,n] of Object.entries(a.attempts||{})) out.attempts[id] = Math.max(Number(n)||0, Number(out.attempts[id])||0);
    }
    return out;
  };
  async function start() {
    if (!window.WU_SUPABASE?.url || !window.WU_SUPABASE?.anonKey || !window.supabase) { goLogin(); return; }
    const client = window.supabase.createClient(WU_SUPABASE.url, WU_SUPABASE.anonKey);
    const {data:{session}} = await client.auth.getSession();
    if (!session) { goLogin(); return; }
    const {data:profile} = await client.from("profiles").select("role").eq("user_id", session.user.id).single();
    if (!profile || profile.role !== "student") { location.replace("../index.html"); return; }
    const {data:remote} = await client.from("legacy_snapshots").select("storage_key,state").eq("user_id", session.user.id);
    for (const row of remote||[]) {
      let local = {};
      try { local = JSON.parse(localStorage.getItem(row.storage_key)||"{}"); } catch {}
      localStorage.setItem(row.storage_key, JSON.stringify(mergeState(local,row.state)));
    }
    const original = Storage.prototype.setItem;
    let timer;
    Storage.prototype.setItem = function(key, value) {
      original.call(this, key, value);
      if (this !== localStorage || !/mathe|lineare|quadr|function|system/i.test(key)) return;
      clearTimeout(timer);
      timer = setTimeout(async () => {
        try {
          const state = JSON.parse(localStorage.getItem(key)||"{}");
          await client.from("legacy_snapshots").upsert(
            {user_id:session.user.id,storage_key:key,state,updated_at:new Date().toISOString()},
            {onConflict:"user_id,storage_key"}
          );
        } catch {}
      }, 350);
    };
    document.documentElement.style.visibility = "visible";
  }
  start().catch(goLogin);
})();
