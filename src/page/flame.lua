--- The part of the pages which draws a tree of {n: name, v: value, c: children} and zooms into it.
---
--- options.growsUp: the root is at the bottom. options.describe(node, root): the HTML of the tooltip.
--- options.onZoom(depth): the user went into a frame or back.
return [==[
function list(x){return x&&x.length?x:[];}
function escapeHTML(s){return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;');}

var tip=document.getElementById('tt');
function hideTip(){tip.style.display='none';}
function showTip(e,html){
  tip.innerHTML=html;
  tip.style.display='block';
  tip.style.left=Math.max(0,Math.min(e.clientX+14,window.innerWidth-tip.offsetWidth-4))+'px';
  tip.style.top=Math.max(0,Math.min(e.clientY+14,window.innerHeight-tip.offsetHeight-4))+'px';
}
function fit(canvas){
  canvas.width=canvas.clientWidth;canvas.height=canvas.clientHeight;
  return canvas.getContext('2d');
}

function Flame(canvas,options){
  var ROW=22,context,root=null,focus=null,path=[],hovered=null;

  function color(name){
    var h=0;for(var i=0;i<name.length;i++)h=(h*31+name.charCodeAt(i))|0;
    return'hsl('+((h>>>0)%50+12)+',70%,42%)';
  }
  function kids(node){
    if(!node.isSorted){node.c=list(node.c).sort(function(a,b){return b.v-a.v;});node.isSorted=true;}
    return node.c;
  }
  function paint(node,x,row,width){
    var y=options.growsUp?canvas.height-(row+1)*ROW:row*ROW;
    if(width<0.5||y+ROW<0||y>canvas.height)return;
    context.fillStyle=node===hovered?'#ddd':node===focus?'#3a3a3a':color(node.n);
    context.fillRect(x,y,Math.max(0,width-1),ROW-1);
    if(width>24){
      context.fillStyle=node===hovered?'#111':'#fff';
      context.font='11px monospace';
      var max=Math.floor((width-6)/6.6);
      context.fillText(node.n.length>max?node.n.slice(0,Math.max(1,max-1))+'\u2026':node.n,x+3,y+ROW-7);
    }
    kids(node).forEach(function(child){
      var childWidth=width*child.v/node.v;
      paint(child,x,row+1,childWidth);
      x+=childWidth;
    });
  }
  function draw(){
    context=fit(canvas);
    if(focus&&focus.v)paint(focus,0,0,canvas.width);
  }
  function find(node,x,row,width,atX,atRow){
    if(width<0.5||atX<x||atX>=x+width)return null;
    if(row===atRow)return node;
    for(var i=0,children=kids(node);i<children.length;i++){
      var childWidth=width*children[i].v/node.v;
      var found=find(children[i],x,row+1,childWidth,atX,atRow);
      if(found)return found;
      x+=childWidth;
    }
    return null;
  }
  function nodeAt(e){
    if(!focus||!focus.v)return null;
    var row=options.growsUp?Math.ceil((canvas.height-e.offsetY)/ROW)-1:Math.floor(e.offsetY/ROW);
    return find(focus,0,0,canvas.width,e.offsetX,row);
  }
  function zoom(){hovered=null;hideTip();draw();if(options.onZoom)options.onZoom(path.length);}
  function back(){if(path.length)focus=path.pop();zoom();}

  canvas.addEventListener('mousemove',function(e){
    var node=nodeAt(e);
    if(node!==hovered){hovered=node;draw();}
    if(node)showTip(e,options.describe(node,root));else hideTip();
  });
  canvas.addEventListener('mouseleave',function(){hovered=null;hideTip();draw();});
  canvas.addEventListener('click',function(e){
    var node=nodeAt(e);
    if(!node)return;
    if(node===focus){back();return;}
    path.push(focus);focus=node;zoom();
  });
  document.addEventListener('keydown',function(e){if(e.key==='Escape'){focus=root;path=[];zoom();}});
  window.addEventListener('resize',draw);

  return{show:function(tree){root=focus=tree;path=[];zoom();},back:back};
}
]==]
