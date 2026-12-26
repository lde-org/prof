--- The parts of the script which both pages have: small helpers, a flamegraph, and a table.
return [==[
const byId=id=>document.getElementById(id);
const list=x=>x&&x.length?x:[];
const escapeHTML=text=>String(text).replace(/&/g,'&amp;').replace(/</g,'&lt;');
const theme=name=>getComputedStyle(document.documentElement).getPropertyValue(name).trim();
const percent=share=>(share*100).toFixed(share<0.0995?2:1)+'%';

const redraws=[];
const redrawAll=()=>redraws.forEach(draw=>draw());
window.addEventListener('resize',redrawAll);
matchMedia('(prefers-color-scheme:light)').addEventListener('change',redrawAll);

function hideTip(){byId('tip').style.display='none';}
function showTip(event,html){
  const tip=byId('tip');
  tip.innerHTML=html;
  tip.style.display='block';
  tip.style.left=Math.max(4,Math.min(event.clientX+14,innerWidth-tip.offsetWidth-4))+'px';
  tip.style.top=Math.max(4,Math.min(event.clientY+16,innerHeight-tip.offsetHeight-4))+'px';
}

// A canvas has pixels of its own, and a sharp one has as many as the screen.
function prepare(canvas,width,height){
  const scale=devicePixelRatio||1;
  canvas.width=Math.round(width*scale);canvas.height=Math.round(height*scale);
  canvas.style.width=width+'px';canvas.style.height=height+'px';
  const context=canvas.getContext('2d');
  context.scale(scale,scale);
  context.font='12px ui-monospace,SFMono-Regular,Menlo,Consolas,monospace';
  context.textBaseline='middle';
  return context;
}

// The same function has the same color everywhere, also in the next profile.
function hueOf(name){
  let hash=0;
  for(const letter of name.replace(/ \S+:\d+$/,''))hash=(hash*31+letter.charCodeAt(0))|0;
  return (Math.imul(hash,2654435761)>>>0)/4294967296*360;
}

// Draws a tree of {n: name, v: value, c: children}, the caller above what it calls.
function Flame(canvas,options){
  const ROW=21;
  let root=null,focus=null,hovered=null,term='',boxes=[];

  function adopt(node,parent){
    node.parent=parent;
    node.c=list(node.c).sort((a,b)=>b.v-a.v);
    node.c.forEach(child=>adopt(child,node));
  }
  const matches=node=>term!==''&&node.n.toLowerCase().includes(term);
  function place(node,x,row,width){
    if(width<0.4)return;
    boxes.push({node,x,row,width});
    for(const child of node.c){
      const childWidth=width*child.v/node.v;
      place(child,x,row+1,childWidth);
      x+=childWidth;
    }
  }
  // What the matching functions and all they call take together.
  function matched(node){return matches(node)?node.v:node.c.reduce((sum,child)=>sum+matched(child),0);}

  function draw(){
    if(!root)return;
    boxes=[];
    const above=[];
    for(let node=focus.parent;node;node=node.parent)above.unshift(node);
    const width=canvas.parentElement.clientWidth;
    above.forEach((node,row)=>boxes.push({node,x:0,row,width,isAbove:true}));
    if(focus.v)place(focus,0,above.length,width);
    const rows=boxes.reduce((most,box)=>Math.max(most,box.row+1),1);
    const context=prepare(canvas,width,rows*ROW);
    const plain=theme('--frame-plain'),text=theme('--frame-text'),weak=theme('--weak'),strong=theme('--strong');
    const tone=theme('--frame-saturation')+' '+theme('--frame-light');
    for(const {node,x,row,width:size,isAbove} of boxes){
      const isPlain=isAbove||node===root||term!==''&&!matches(node);
      context.fillStyle=isPlain?plain:'hsl('+hueOf(node.n)+' '+tone+')';
      context.fillRect(x,row*ROW,Math.max(0.6,size-1),ROW-1);
      if(node===hovered){context.strokeStyle=strong;context.strokeRect(x+0.5,row*ROW+0.5,Math.max(1,size-2),ROW-2);}
      const letters=Math.floor((size-10)/7.25);
      if(letters<2)continue;
      context.fillStyle=isPlain&&node!==root?weak:text;
      context.fillText(node.n.length>letters?node.n.slice(0,letters-1)+'\u2026':node.n,x+5,row*ROW+ROW/2);
    }
  }
  function boxAt(event){
    const row=Math.floor(event.offsetY/ROW);
    return boxes.find(box=>box.row===row&&event.offsetX>=box.x&&event.offsetX<box.x+box.width);
  }
  function zoom(node){
    focus=node;hovered=null;hideTip();draw();
    if(options.onZoom)options.onZoom(node!==root);
  }

  canvas.addEventListener('mousemove',event=>{
    const node=boxAt(event)?.node||null;
    if(node!==hovered){hovered=node;draw();}
    if(node)showTip(event,options.describe(node,root));else hideTip();
  });
  canvas.addEventListener('mouseleave',()=>{hovered=null;hideTip();draw();});
  canvas.addEventListener('click',event=>{const box=boxAt(event);if(box)zoom(box.node===focus&&focus.parent||box.node);});
  document.addEventListener('keydown',event=>{if(event.key==='Escape'&&root)zoom(root);});
  redraws.push(draw);

  return{
    show(tree){root=tree;adopt(root,null);zoom(root);},
    reset(){zoom(root);},
    // Returns the share of all that matches.
    search(text){term=text.trim().toLowerCase();draw();return term&&root.v?matched(root)/root.v:null;},
  };
}

// Rows which are sorted by a click on a column. columns: {title, value(row), html(row), isNumber}
function Table(element,columns,onPick){
  const LIMIT=300;
  let rows=[],sorted=columns.findIndex(column=>column.isNumber),isDown=true,term='';
  element.innerHTML='<table><thead><tr></tr></thead><tbody></tbody></table>';
  const head=element.querySelector('tr'),body=element.querySelector('tbody');

  function draw(){
    const {value}=columns[sorted];
    const shown=rows.filter(row=>row.name.toLowerCase().includes(term))
      .sort((a,b)=>{const x=value(a),y=value(b);return (x<y?-1:x>y?1:0)*(isDown?-1:1);}).slice(0,LIMIT);
    [...head.children].forEach((cell,index)=>{
      if(index===sorted)cell.setAttribute('aria-sort',isDown?'descending':'ascending');else cell.removeAttribute('aria-sort');
    });
    body.innerHTML=shown.map(row=>'<tr tabindex="0">'+columns.map(column=>
      '<td'+(column.isNumber||!column.title?' class="number"':'')+'>'+column.html(row)+'</td>').join('')+'</tr>').join('')
      ||'<tr><td colspan="'+columns.length+'">Nothing found</td></tr>';
    if(!shown.length)return;
    [...body.children].forEach((line,index)=>{
      line.onclick=()=>onPick(shown[index]);
      line.onkeydown=event=>{if(event.key==='Enter')onPick(shown[index]);};
    });
  }
  columns.forEach((column,index)=>{
    const cell=document.createElement('th');
    cell.textContent=column.title;
    if(column.isNumber)cell.className='number';
    cell.onclick=()=>{isDown=index===sorted?!isDown:!!column.isNumber;sorted=index;draw();};
    head.append(cell);
  });
  return{
    show(values){rows=values;draw();},
    search(text){term=text.trim().toLowerCase();draw();},
  };
}
]==]
