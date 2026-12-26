const buildTree = require("luaprof.page.tree")
const page = require("luaprof.page")

const TEMPLATE = [==[<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>Flamegraph · __TITLE__</title>
<style>
__STYLE__
#info{color:#666;font-size:12px}
#back{visibility:hidden;font:inherit;font-size:12px;cursor:pointer;background:none;padding:0 6px;border:1px solid #444;border-radius:3px;color:#aaa}
#back:hover{background:#2a2a2a}
</style>
</head>
<body>
<div id="bar">
  <h1>__TITLE__</h1>
  <span id="info"></span>
  <button id="back">&#8592; back</button>
</div>
<canvas id="fg"></canvas>
<div id="tt"></div>
<script>
__FLAME__
var D=__DATA__;
function time(count){var ms=count*D.intervalMs;return ms<1000?'~'+ms+'ms':'~'+(ms/1000).toFixed(1)+'s';}

var back=document.getElementById('back');
var flame=Flame(document.getElementById('fg'),{
  growsUp:true,
  describe:function(node,root){
    return'<b>'+escapeHTML(node.n)+'</b>  '+(node.v/root.v*100).toFixed(1)+'%  '+time(node.v)
      +'  <span style="color:#666">'+node.v+' samples</span>';
  },
  onZoom:function(depth){back.style.visibility=depth?'visible':'hidden';}
});
back.addEventListener('click',flame.back);
document.getElementById('info').textContent=D.tree.v+' samples · '+time(D.tree.v);
flame.show(D.tree);
</script>
</body>
</html>]==]

---@param profile luaprof.Profile
---@param title string?
---@return string? html
---@return string? err
local function flamegraph(profile, title)
	const cpu = profile.cpu
	if not cpu then return nil, "the CPU was not profiled" end
	if not next(cpu.stacks) then return nil, "no stack data collected" end
	return page.render(TEMPLATE, title or "profile", {
		intervalMs = profile.intervalMs,
		tree = buildTree(cpu.stacks, title or "root"),
	})
end

return flamegraph
