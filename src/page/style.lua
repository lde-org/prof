--- What both pages look like. They follow the light or dark setting of the system.
return [==[
:root{color-scheme:dark;--bg:#0b0d14;--panel:#12151f;--line:#232838;--text:#d6daea;--strong:#fff;--weak:#8188a3;--accent:#7c8cff;
  --frame-saturation:38%;--frame-light:33%;--frame-text:#fff;--frame-plain:#2a3044;--area:#7c8cff30}
@media (prefers-color-scheme:light){:root{color-scheme:light;--bg:#fff;--panel:#f6f7fb;--line:#dfe2ec;--text:#2b3044;--strong:#000;
  --weak:#666d85;--accent:#3a4be0;--frame-saturation:62%;--frame-light:82%;--frame-text:#141726;--frame-plain:#dfe2ec;--area:#3a4be022}}
*{box-sizing:border-box;margin:0;padding:0}
body{background:var(--bg);color:var(--text);font:13px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
header{display:flex;flex-wrap:wrap;gap:4px 28px;align-items:baseline;padding:14px 20px}
h1{font-size:16px;font-weight:600;color:var(--strong);margin-right:auto}
h2{font-size:13px;font-weight:600;color:var(--strong)}
.fact{color:var(--weak)}
.fact b{color:var(--strong);font-weight:600;font-variant-numeric:tabular-nums}
.bar{display:flex;flex-wrap:wrap;gap:8px 14px;align-items:center;padding:8px 20px}
.note{color:var(--weak);font-size:12px}
input,button{font:inherit;color:var(--text);background:var(--panel);border:1px solid var(--line);border-radius:5px;padding:4px 10px}
input{width:240px}
button{cursor:pointer}
button:hover,button[aria-pressed=true]{border-color:var(--accent);color:var(--strong)}
button:disabled{opacity:.4;cursor:default;border-color:var(--line)}
:focus-visible{outline:2px solid var(--accent);outline-offset:1px}
canvas{display:block}
.graph{margin:0 20px;overflow:auto;border:1px solid var(--line);border-radius:6px;background:var(--panel)}
.graph canvas{cursor:pointer}
.table{margin:0 20px;overflow:auto;border:1px solid var(--line);border-radius:6px}
table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums}
th{position:sticky;top:0;background:var(--panel);text-align:left;font-weight:600;font-size:12px;color:var(--weak);cursor:pointer;white-space:nowrap}
th[aria-sort]{color:var(--strong)}
th,td{padding:4px 12px;border-bottom:1px solid var(--line)}
td{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12px}
tr:last-child td{border-bottom:0}
tbody tr{cursor:pointer}
tbody tr:hover,tbody tr:focus{background:var(--panel)}
.number{text-align:right;white-space:nowrap;width:1%}
.share{display:block;height:8px;border-radius:2px;background:var(--accent);vertical-align:0;min-width:1px}
.swatch{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:8px;vertical-align:-1px}
#tip{position:fixed;z-index:9;display:none;pointer-events:none;max-width:70vw;padding:8px 12px;border:1px solid var(--line);
  border-radius:6px;background:var(--bg);box-shadow:0 4px 18px #0006;overflow-wrap:anywhere}
#tip b{color:var(--strong);font-weight:600}
]==]
