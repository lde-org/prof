--- The page about the CPU: a flamegraph, and below it the functions and the lines which took the time.
const buildTree = require("luaprof.page.tree")
const frames = require("luaprof.frames")
const page = require("luaprof.page")

const TEMPLATE = [==[<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>Flamegraph · __TITLE__</title>
<style>
__STYLE__
body{display:flex;flex-direction:column;height:100vh}
.graph{flex:1 1 55%;min-height:130px}
.table{flex:1 1 45%;min-height:130px;margin-bottom:20px}
#states{display:flex;height:6px;margin:0 20px 6px;border-radius:3px;overflow:hidden;background:var(--line)}
</style>
</head>
<body>
<header><h1>__TITLE__</h1><span class="fact" id="facts"></span></header>
<div id="states"></div>
<div class="bar"><span id="legend" class="note"></span></div>
<div class="bar">
  <input id="search" type="search" placeholder="Search functions" aria-label="Search functions">
  <button id="reset" disabled>Whole program</button>
  <span class="note" id="found">Click a function to zoom in, Escape to go back.</span>
</div>
<div class="graph"><canvas id="flame"></canvas></div>
<div class="bar">
  <button id="functions" aria-pressed="true">Functions</button>
  <button id="lines" aria-pressed="false">Lines</button>
  <span class="note" id="about"></span>
</div>
<div class="table" id="table-functions"></div>
<div class="table" id="table-lines" hidden></div>
<div id="tip"></div>
<script>
__SCRIPT__
var D=__DATA__;
const time=count=>{const ms=count*D.intervalMs;return ms<1000?ms+' ms':(ms/1000).toFixed(2)+' s';};
const total=D.tree.v||1;

const STATES=[['N','JIT compiled','#43a878'],['I','Interpreted','#d9a03f'],['C','C code','#4f8fd6'],['G','Garbage collector','#d5566a'],['J','JIT compiler','#a56bd6']];
const states=STATES.filter(state=>D.vmstates[state[0]]);
const ofStates=states.reduce((sum,state)=>sum+D.vmstates[state[0]],0)||1;
byId('states').innerHTML=states.map(state=>'<i style="flex:'+D.vmstates[state[0]]+';background:'+state[2]+'"></i>').join('');
byId('legend').innerHTML=states.map(state=>'<span style="margin-right:18px"><i class="swatch" style="background:'+state[2]+'"></i>'
  +state[1]+' '+percent(D.vmstates[state[0]]/ofStates)+'</span>').join('');
byId('facts').innerHTML='<b>'+time(D.tree.v)+'</b> in <b>'+D.tree.v+'</b> samples';

const flame=Flame(byId('flame'),{
  describe(node,root){
    const own=node.v-node.c.reduce((sum,child)=>sum+child.v,0);
    return '<b>'+escapeHTML(node.n)+'</b><br>'+time(node.v)+' \u00b7 '+percent(node.v/(root.v||1))
      +(node.c.length?'<br>'+time(own)+' of that in itself':'');
  },
  onZoom(isIn){byId('reset').disabled=!isIn;},
});

// A function which calls itself must not count twice.
const functions=new Map();
(function walk(node,open){
  let entry=functions.get(node.n);
  if(!entry){entry={name:node.n,self:0,total:0};functions.set(node.n,entry);}
  const isOuter=!open.has(node.n);
  if(isOuter){entry.total+=node.v;open.add(node.n);}
  entry.self+=node.v-list(node.c).reduce((sum,child)=>sum+child.v,0);
  list(node.c).forEach(child=>walk(child,open));
  if(isOuter)open.delete(node.n);
})({n:'',v:D.tree.v,c:D.tree.c},new Set());
functions.delete('');

function search(text){
  const share=flame.search(text);
  functionTable.search(text);lineTable.search(text);
  byId('found').textContent=share===null?'Click a function to zoom in, Escape to go back.':percent(share)+' of the time is in what was found.';
}
const pick=row=>{byId('search').value=row.label||row.name;search(byId('search').value);};
const bar=value=>'<span class="share" style="width:'+(value/total*90)+'px"></span>';
const amount=(title,key)=>({title,isNumber:true,value:row=>row[key],html:row=>time(row[key])+' \u00a0'+percent(row[key]/total)});
const functionTable=Table(byId('table-functions'),[
  amount('Self','self'),amount('Total','total'),
  {title:'',value:row=>row.self,html:row=>bar(row.self)},
  {title:'Function',value:row=>row.name,html:row=>escapeHTML(row.name)},
],pick);
const lineTable=Table(byId('table-lines'),[
  amount('Time','count'),
  {title:'',value:row=>row.count,html:row=>bar(row.count)},
  {title:'Line',value:row=>row.name,html:row=>escapeHTML(row.name)},
  {title:'Function',value:row=>row.label,html:row=>escapeHTML(row.label)},
],pick);

const ABOUT={functions:'Self is the time in the function, total includes what it calls.',lines:'The lines which ran when a sample was taken.'};
function choose(name){
  for(const other of ['functions','lines']){
    byId('table-'+other).hidden=other!==name;
    byId(other).setAttribute('aria-pressed',other===name);
  }
  byId('about').textContent=ABOUT[name];
}
byId('functions').onclick=()=>choose('functions');
byId('lines').onclick=()=>choose('lines');
byId('search').oninput=event=>search(event.target.value);
byId('reset').onclick=()=>flame.reset();

choose('functions');
functionTable.show([...functions.values()]);
lineTable.show(list(D.lines));
flame.show(D.tree);
</script>
</body>
</html>]==]

---@param profile luaprof.Profile
---@param title string?
---@param shorten (fun(location: string): string)?
---@return string? html
---@return string? err
local function flamegraph(profile, title, shorten)
	const cpu = profile.cpu
	if not cpu then return nil, "the CPU was not profiled" end
	if not next(cpu.stacks) then return nil, "no stack data collected" end

	const locate = frames.locator(profile.cwd, shorten)
	const lines = {}
	for index, hotspot in ipairs(cpu.hotspots) do
		lines[index] = { name = locate(hotspot.loc), label = hotspot.label or "", count = hotspot.count }
	end
	return page.render(TEMPLATE, title or "profile", {
		intervalMs = profile.intervalMs,
		vmstates = cpu.vmstates,
		lines = lines,
		tree = buildTree(cpu.stacks, title or "root"),
	})
end

return flamegraph
