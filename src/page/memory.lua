const frames = require("luaprof.frames")
const page = require("luaprof.page")

const TEMPLATE = [==[<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>Memory · __TITLE__</title>
<style>
__STYLE__
#bar b{color:#eee;font-weight:normal}
#sel{color:#6a9fd8}
.label{padding:8px 14px 2px;color:#999;font-size:12px;user-select:none}
.label span{color:#555}
#heap,#alloc{cursor:crosshair}
#legend{display:flex;flex-wrap:wrap;gap:2px 16px;padding:4px 14px;font-size:12px;color:#aaa}
#legend i{display:inline-block;width:10px;height:10px;margin-right:6px;vertical-align:-1px}
</style>
</head>
<body>
<div id="bar">
  <h1>__TITLE__</h1>
  <span>peak <b id="peak"></b></span>
  <span>retained after exit <b id="ret"></b></span>
  <span>sampled growth <b id="grow"></b></span>
  <span id="sel"></span>
</div>
<div class="label">Heap size <span>· guest bytes over profiled CPU time · green dots: reachable bytes at heap snapshots · drag to select a range, double-click to clear</span></div>
<canvas id="heap" style="height:170px"></canvas>
<div class="label">Allocations <span>· memory that grew between samples, by allocation site</span></div>
<canvas id="alloc" style="height:110px"></canvas>
<div id="legend"></div>
<div class="label">Allocation flamegraph <span id="fgl"></span></div>
<canvas id="fg"></canvas>
<div id="tt"></div>
<script>
__FLAME__
var D=__DATA__;
var B=list(D.buckets),S=list(D.sites),SN=list(D.snapshots);
var COLORS=['#e4572e','#f3a712','#4f9d69','#669bbc','#c06c84','#a8c686','#8d6a9f','#d9a066'];
var tMax=B.length?B[B.length-1].t+D.bucketMs:1;
var SEL=null,DRAG=null;

function fmtB(n){var a=Math.abs(n);if(a<1024)return Math.round(n)+' B';if(a<1048576)return(n/1024).toFixed(1)+' KiB';
  if(a<1073741824)return(n/1048576).toFixed(1)+' MiB';return(n/1073741824).toFixed(2)+' GiB';}
function fmtT(ms){return ms<1000?Math.round(ms)+'ms':(ms/1000).toFixed(2)+'s';}

var flame=Flame(document.getElementById('fg'),{describe:function(node,root){
  return'<b>'+escapeHTML(node.n)+'</b><br>'+fmtB(node.v)+' \u00b7 '+(root.v?(node.v/root.v*100).toFixed(1):0)+'%';
}});

var totals={},TOP=[];
B.forEach(function(b){list(b.s).forEach(function(p){totals[p[0]]=(totals[p[0]]||0)+p[1];});});
TOP=Object.keys(totals).map(Number).sort(function(a,b){return totals[b]-totals[a];}).slice(0,COLORS.length);
function colorOf(id){var i=TOP.indexOf(id);return i<0?'#555':COLORS[i];}

function xOf(t,w){return t/tMax*w;}
function tOf(x,w){return Math.max(0,Math.min(tMax,x/w*tMax));}
function inSel(b){return !SEL||(b.t+D.bucketMs>SEL[0]&&b.t<SEL[1]);}

function drawSel(c,w,h){
  if(!SEL)return;
  var x0=xOf(SEL[0],w),x1=xOf(SEL[1],w);
  c.fillStyle='rgba(106,159,216,0.15)';c.fillRect(x0,0,x1-x0,h);
  c.strokeStyle='#6a9fd8';c.strokeRect(x0+0.5,0.5,x1-x0,h-1);
}
function axis(c,w,h,max){
  c.fillStyle='#666';c.font='11px monospace';
  c.fillText(fmtB(max),4,12);
  for(var i=1;i<=4;i++){var t=tMax*i/5;c.fillText(fmtT(t),xOf(t,w)-14,h-4);}
}

function drawHeap(){
  var cv=document.getElementById('heap'),c=fit(cv),w=cv.width,h=cv.height-16,max=1;
  B.forEach(function(b){max=Math.max(max,b.p);});
  SN.forEach(function(s){max=Math.max(max,s.bytes);});
  max*=1.08;
  var bw=Math.max(1,xOf(D.bucketMs,w));
  c.fillStyle='#2b3a4a';
  B.forEach(function(b){var y=h-b.p/max*h;c.fillRect(xOf(b.t,w),y,bw,h-y);});
  c.strokeStyle='#6a9fd8';c.lineWidth=1.5;c.beginPath();
  B.forEach(function(b,i){var x=xOf(b.t,w)+bw/2,y=h-b.b/max*h;if(i)c.lineTo(x,y);else c.moveTo(x,y);});
  c.stroke();
  c.fillStyle='#4f9d69';
  SN.forEach(function(s){c.beginPath();c.arc(xOf(s.t,w),h-s.bytes/max*h,3.5,0,7);c.fill();});
  axis(c,w,cv.height,max);drawSel(c,w,cv.height);
}

function drawAlloc(){
  var cv=document.getElementById('alloc'),c=fit(cv),w=cv.width,h=cv.height-16,max=1;
  B.forEach(function(b){max=Math.max(max,b.a);});
  var bw=Math.max(1,xOf(D.bucketMs,w)-(xOf(D.bucketMs,w)>3?1:0));
  B.forEach(function(b){
    var x=xOf(b.t,w),y=h,other=b.a;
    TOP.forEach(function(id){
      list(b.s).forEach(function(p){if(p[0]===id){var hh=p[1]/max*h;y-=hh;other-=p[1];c.fillStyle=colorOf(id);c.fillRect(x,y,bw,hh);}});
    });
    if(other>0){var hh=other/max*h;c.fillStyle='#555';c.fillRect(x,y-hh,bw,hh);}
  });
  axis(c,w,cv.height,max);drawSel(c,w,cv.height);
}

function legend(){
  var el=document.getElementById('legend'),html='';
  TOP.forEach(function(id){html+='<span><i style="background:'+colorOf(id)+'"></i>'+escapeHTML(S[id].label)
    +' <span style="color:#666">'+fmtB(totals[id])+'</span></span>';});
  if(Object.keys(totals).length>TOP.length)html+='<span><i style="background:#555"></i>other sites</span>';
  el.innerHTML=html;
}

function buildTree(){
  var root={n:'all allocations',v:0,c:[],m:Object.create(null)};
  B.forEach(function(b){
    if(!inSel(b))return;
    list(b.s).forEach(function(p){
      var node=root;root.v+=p[1];
      list(S[p[0]].frames).forEach(function(f){
        var k=node.m[f];
        if(!k){k={n:f,v:0,c:[],m:Object.create(null)};node.m[f]=k;node.c.push(k);}
        k.v+=p[1];node=k;
      });
    });
  });
  flame.show(root);
  document.getElementById('fgl').textContent=(SEL?'· '+fmtT(SEL[0])+' → '+fmtT(SEL[1]):'· whole run')
    +' · '+fmtB(root.v)+' · outermost caller at the top · click to zoom, Esc to reset';
  document.getElementById('sel').textContent=SEL?'selected '+fmtT(SEL[0])+' → '+fmtT(SEL[1]):'';
}

function drawTime(){drawHeap();drawAlloc();}

function bucketAt(x,w){var t=tOf(x,w);for(var i=0;i<B.length;i++)if(t>=B[i].t&&t<B[i].t+D.bucketMs)return B[i];return null;}

['heap','alloc'].forEach(function(id){
  var cv=document.getElementById(id);
  cv.addEventListener('mousedown',function(e){DRAG=tOf(e.offsetX,cv.width);});
  cv.addEventListener('mousemove',function(e){
    if(DRAG!==null){var t=tOf(e.offsetX,cv.width);SEL=[Math.min(DRAG,t),Math.max(DRAG,t)];drawTime();return;}
    var b=bucketAt(e.offsetX,cv.width);if(!b){hideTip();return;}
    var top=list(b.s).slice().sort(function(p,q){return q[1]-p[1];}).slice(0,3).map(function(p){
      return '<br><span style="color:'+colorOf(p[0])+'">\u25A0</span> '+escapeHTML(S[p[0]].label)+'  '+fmtB(p[1]);}).join('');
    showTip(e,'<b>'+fmtT(b.t)+' \u2013 '+fmtT(b.t+D.bucketMs)+'</b><br>heap '+fmtB(b.b)+' \u00b7 peak '+fmtB(b.p)
      +'<br>grew '+fmtB(b.a)+top);
  });
  cv.addEventListener('mouseleave',function(){hideTip();});
  cv.addEventListener('dblclick',function(){SEL=null;buildTree();drawTime();});
});
window.addEventListener('mouseup',function(){
  if(DRAG===null)return;DRAG=null;
  if(SEL&&SEL[1]-SEL[0]<D.bucketMs/2)SEL=null;
  buildTree();drawTime();
});

window.addEventListener('resize',drawTime);

document.getElementById('peak').textContent=fmtB(D.peak);
document.getElementById('ret').textContent=fmtB(D.retained);
document.getElementById('grow').textContent=fmtB(D.allocated);
legend();buildTree();drawTime();
</script>
</body>
</html>]==]

--- The frames of a site are listed outermost first, so that the flamegraph reads from the entry point down to
--- the allocating line.
---@param memory luaprof.MemoryProfile
---@param locate fun(location: string): string
---@return table<string, unknown>[] buckets
---@return { label: string, frames: string[] }[] sites
local function collectBuckets(memory, locate)
	---@type table<string, integer>
	const siteIds = {}
	const sites = {}
	---@param stack string
	local function siteId(stack)
		const known = siteIds[stack]
		if known then return known end
		const parsed = frames.parse(stack, locate)
		const labels = {}
		for i = #parsed, 1, -1 do labels[#labels + 1] = frames.label(parsed[i]) end
		const id = #sites
		sites[id + 1] = { label = labels[#labels] or stack, frames = labels }
		siteIds[stack] = id
		return id
	end

	const buckets = {}
	for i, bucket in ipairs(memory.timeline) do
		const entries = {}
		for stack, bytes in pairs(bucket.sites) do entries[#entries + 1] = { siteId(stack), bytes } end
		buckets[i] = { t = bucket.atMs, b = bucket.bytes, p = bucket.peak, a = bucket.allocated, s = entries }
	end
	return buckets, sites
end

---@param profile luaprof.Profile
---@param title string?
---@param shorten (fun(location: string): string)?
---@return string? html
---@return string? err
local function memoryGraph(profile, title, shorten)
	const memory = profile.memory
	if not memory then return nil, "the memory was not profiled" end
	const buckets, sites = collectBuckets(memory, frames.locator(profile.cwd, shorten))
	const snapshots = {}
	for i, snapshot in ipairs(memory.snapshots) do
		snapshots[i] = { t = snapshot.atMs, bytes = snapshot.attributed }
	end
	return page.render(TEMPLATE, title or "memory", {
		bucketMs = memory.bucketMs,
		peak = memory.peak,
		retained = memory.retained,
		allocated = memory.allocated,
		buckets = buckets,
		sites = sites,
		snapshots = snapshots,
	})
end

return memoryGraph
