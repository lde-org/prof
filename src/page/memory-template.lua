--- The page about the memory: how large the heap was over time, who allocated, and what kept growing.
return [==[<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>Memory · __TITLE__</title>
<style>
__STYLE__
body{padding-bottom:20px}
.time canvas{cursor:crosshair}
.table{max-height:300px}
</style>
</head>
<body>
<header>
  <h1>__TITLE__</h1>
  <span class="fact">Peak <b id="peak"></b></span>
  <span class="fact">Still there at the end <b id="retained"></b></span>
  <span class="fact">Allocated <b id="allocated"></b></span>
</header>
<div class="bar"><h2>Heap</h2><span class="note">The dots are what could still be reached. Drag over a part of the time to look at only that.</span></div>
<div class="graph time"><canvas id="heap"></canvas></div>
<div class="bar"><h2>Allocations</h2><span class="note" id="range"></span><button id="all" disabled>Whole run</button></div>
<div class="graph time"><canvas id="growth"></canvas></div>
<div class="bar"><h2>Kept growing</h2><span class="note" id="leak-note">Between the first and the last dot, by the variable or field that holds it.</span></div>
<div class="table" id="leaks"></div>
<div class="bar"><h2>Who allocated</h2><input id="search" type="search" placeholder="Search functions" aria-label="Search functions">
  <button id="reset" disabled>All callers</button><span class="note">Includes what was collected later. Click a function to zoom in, Escape to go back.</span></div>
<div class="graph"><canvas id="flame"></canvas></div>
<div class="bar"></div>
<div class="table" id="sites"></div>
<div id="tip"></div>
<script>
__SCRIPT__
var D=__DATA__;
const buckets=list(D.buckets),sites=list(D.sites),snapshots=list(D.snapshots);
const COLORS=['#5b8def','#e0803a','#45a676','#c65b8a','#c9a227','#8a6fd6','#3fa7b5','#b0604a'],OTHER='#7b8197';
const end=buckets.length?buckets[buckets.length-1].t+D.bucketMs:1;
let range=null,dragFrom=null;

function bytes(count){
  const size=Math.abs(count);
  if(size<1024)return Math.round(count)+' B';
  if(size<1048576)return (count/1024).toFixed(1)+' KiB';
  if(size<1073741824)return (count/1048576).toFixed(1)+' MiB';
  return (count/1073741824).toFixed(2)+' GiB';
}
const time=ms=>ms<1000?Math.round(ms)+' ms':(ms/1000).toFixed(2)+' s';

const totals=sites.map(()=>0);
buckets.forEach(bucket=>list(bucket.s).forEach(([site,count])=>{totals[site]+=count;}));
const largest=totals.map((_,site)=>site).sort((a,b)=>totals[b]-totals[a]).slice(0,COLORS.length);
const colorOf=site=>COLORS[largest.indexOf(site)]||OTHER;
const isInRange=bucket=>!range||bucket.t+D.bucketMs>range[0]&&bucket.t<range[1];

// Draws the axes and returns what a graph over the time needs.
function chart(id,height,most){
  const FOOT=20,canvas=byId(id),width=canvas.parentElement.clientWidth,context=prepare(canvas,width,height);
  const max=most*1.12||1,bottom=height-FOOT;
  const x=t=>t/end*width,y=value=>bottom-value/max*bottom;
  const LINES=[0.27,0.54,0.81];
  context.strokeStyle=theme('--line');context.fillStyle=theme('--weak');
  for(const part of LINES){
    context.beginPath();context.moveTo(0,Math.round(y(max*part))+0.5);context.lineTo(width,Math.round(y(max*part))+0.5);context.stroke();
  }
  for(let part=1;part<6;part++)context.fillText(time(end*part/6),x(end*part/6)-18,height-FOOT/2);
  return{context,bottom,x,y,finish(){
    for(const part of LINES){
      const label=bytes(max*part),middle=y(max*part)-9;
      context.fillStyle=theme('--panel');context.globalAlpha=0.8;context.fillRect(3,middle-7,context.measureText(label).width+6,14);
      context.fillStyle=theme('--weak');context.globalAlpha=1;context.fillText(label,6,middle);
    }
    if(!range)return;
    context.fillStyle=theme('--bg');context.globalAlpha=0.65;
    context.fillRect(0,0,x(range[0]),height);context.fillRect(x(range[1]),0,width,height);
    context.globalAlpha=1;
  }};
}
function drawHeap(){
  const most=Math.max(...buckets.map(bucket=>bucket.p),...snapshots.map(snapshot=>snapshot.bytes),1);
  const {context,bottom,x,y,finish}=chart('heap',190,most);
  context.beginPath();context.moveTo(0,bottom);
  buckets.forEach(bucket=>{context.lineTo(x(bucket.t),y(bucket.p));context.lineTo(x(bucket.t+D.bucketMs),y(bucket.p));});
  context.lineTo(x(end),bottom);
  context.fillStyle=theme('--area');context.fill();
  context.beginPath();
  buckets.forEach(bucket=>context.lineTo(x(bucket.t+D.bucketMs/2),y(bucket.b)));
  context.strokeStyle=theme('--accent');context.lineWidth=1.5;context.stroke();
  context.fillStyle='#43a878';
  snapshots.forEach(snapshot=>{context.beginPath();context.arc(x(snapshot.t),y(snapshot.bytes),4,0,7);context.fill();});
  finish();
}
function drawGrowth(){
  const {context,bottom,x,y,finish}=chart('growth',130,Math.max(...buckets.map(bucket=>bucket.a),1));
  const width=Math.max(1.5,x(D.bucketMs)-1);
  buckets.forEach(bucket=>{
    let below=0;
    const parts=list(bucket.s).slice().sort((a,b)=>totals[b[0]]-totals[a[0]]);
    for(const [site,count] of parts){
      context.fillStyle=colorOf(site);
      context.fillRect(x(bucket.t),y(below+count),width,y(below)-y(below+count));
      below+=count;
    }
  });
  finish();
}
function drawTime(){drawHeap();drawGrowth();}
redraws.push(drawTime);

const flame=Flame(byId('flame'),{
  describe:(node,root)=>'<b>'+escapeHTML(node.n)+'</b><br>'+bytes(node.v)+' \u00b7 '+percent(node.v/(root.v||1)),
  onZoom(isIn){byId('reset').disabled=!isIn;},
});
const share=(value,most)=>'<span class="share" style="width:'+(most?value/most*90:0)+'px"></span>';
function search(text){flame.search(text);siteTable.search(text);}
const siteTable=Table(byId('sites'),[
  {title:'Allocated',isNumber:true,value:row=>row.bytes,html:row=>bytes(row.bytes)+' \u00a0'+percent(row.bytes/(row.all||1))},
  {title:'',value:row=>row.bytes,html:row=>share(row.bytes,row.all)},
  {title:'Function and line',value:row=>row.name,html:row=>'<i class="swatch" style="background:'+colorOf(row.site)+'"></i>'+escapeHTML(row.name)},
],row=>{byId('search').value=row.name;search(row.name);});

function spark(series){
  const most=Math.max(...series,1),step=70/Math.max(1,series.length-1);
  return '<svg width="72" height="16" fill="none" stroke="var(--accent)" stroke-width="1.5"><polyline points="'
    +series.map((value,index)=>(1+index*step).toFixed(1)+','+(15-value/most*14).toFixed(1)).join(' ')+'"/></svg>';
}
const leakTable=Table(byId('leaks'),[
  {title:'Growth',isNumber:true,value:row=>row.growth,html:row=>'+'+bytes(row.growth)},
  {title:'Items',isNumber:true,value:row=>row.items,html:row=>row.items>0?'+'+row.items:''},
  {title:'',value:row=>row.growth,html:row=>spark(list(row.series))},
  {title:'Where it is kept',value:row=>row.name,html:row=>escapeHTML(row.name)},
],()=>{});

// The callers of everything that was allocated in the chosen time.
function drawRange(){
  const root={n:'all allocations',v:0,c:[],byName:new Map()},chosen=sites.map(()=>0);
  buckets.filter(isInRange).forEach(bucket=>list(bucket.s).forEach(([site,count])=>{
    let node=root;
    root.v+=count;chosen[site]+=count;
    for(const name of list(sites[site].frames)){
      let child=node.byName.get(name);
      if(!child){child={n:name,v:0,c:[],byName:new Map()};node.byName.set(name,child);node.c.push(child);}
      child.v+=count;node=child;
    }
  }));
  flame.show(root);
  siteTable.show(sites.map((site,index)=>({name:site.label,site:index,bytes:chosen[index],all:root.v})).filter(row=>row.bytes>0));
  byId('range').textContent=(range?time(range[0])+' to '+time(range[1]):'The whole run')+': '+bytes(root.v);
  byId('all').disabled=!range;
  drawTime();
}

for(const id of ['heap','growth']){
  const canvas=byId(id);
  const timeAt=event=>Math.max(0,Math.min(end,event.offsetX/canvas.clientWidth*end));
  canvas.addEventListener('mousedown',event=>{dragFrom=timeAt(event);hideTip();});
  canvas.addEventListener('mousemove',event=>{
    const t=timeAt(event);
    if(dragFrom!==null){range=[Math.min(dragFrom,t),Math.max(dragFrom,t)];drawTime();return;}
    const bucket=buckets.find(each=>t>=each.t&&t<each.t+D.bucketMs);
    if(!bucket){hideTip();return;}
    const top=list(bucket.s).slice().sort((a,b)=>b[1]-a[1]).slice(0,3).map(([site,count])=>
      '<br><i class="swatch" style="background:'+colorOf(site)+'"></i>'+bytes(count)+' '+escapeHTML(sites[site].label)).join('');
    showTip(event,'<b>'+time(bucket.t)+'</b><br>Heap '+bytes(bucket.b)+', at most '+bytes(bucket.p)+'<br>Allocated '+bytes(bucket.a)+top);
  });
  canvas.addEventListener('mouseleave',hideTip);
}
window.addEventListener('mouseup',()=>{
  if(dragFrom===null)return;
  dragFrom=null;
  if(range&&range[1]-range[0]<D.bucketMs)range=null;
  drawRange();
});
byId('all').onclick=()=>{range=null;drawRange();};
byId('reset').onclick=()=>flame.reset();
byId('search').oninput=event=>search(event.target.value);
byId('peak').textContent=bytes(D.peak);
byId('retained').textContent=bytes(D.retained);
byId('allocated').textContent=bytes(D.allocated);

if(!list(D.leaks).length){
  byId('leaks').hidden=true;
  byId('leak-note').textContent=snapshots.length<2?'The run was too short to tell.':'Nothing kept growing.';
}
leakTable.show(list(D.leaks));
drawRange();
</script>
</body>
</html>]==]
