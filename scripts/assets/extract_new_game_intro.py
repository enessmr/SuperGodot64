#!/usr/bin/env python3
"""Extract US intro actors, animation tracks and camera splines from a local decomp."""
from pathlib import Path
import re, json, subprocess, shutil, sys
from PIL import Image
src=Path(sys.argv[1]); out=Path(__file__).resolve().parents[2]/'assets/new_game_intro';out.mkdir(exist_ok=True)
def us(text):
 text=re.sub(r'#include <[^>]+>','',text)
 text=re.sub(r'#include "([^"]+)"',r'SOURCE_TEXTURE("\1")',text)
 return subprocess.check_output(['cpp','-P','-DVERSION_US','-'],input=text,text=True)
def nums(text): return [int(x,0) for x in re.findall(r'-?0x[0-9a-fA-F]+|-?\d+',text)]
def export(actor,geo_name, animated=True):
 text=us((src/f'actors/{actor}/model.inc.c').read_text()); geo=us((src/f'actors/{actor}/geo.inc.c').read_text())
 arrays={}; textures={}; lists={}; lights={}
 for name,body in re.findall(r'(?:static\s+)?const\s+Vtx\s+(\w+)\[\]\s*=\s*\{(.*?)\n\};',text,re.S):
  arrays[name]=[nums(line) for line in body.splitlines() if '{{{' in line]
 for name,path in re.findall(r'(\w+)\[\]\s*=\s*\{\s*SOURCE_TEXTURE\("([^"]+)"\)',text):
  path=path.replace('.inc.c','.png'); im=Image.open(src/path).convert('RGBA'); target=Path(path).name
  if actor=='warp_pipe':
   intensity=Image.frombytes('L',im.size,bytes(max(px[0],px[1],px[2]) for px in im.getdata()))
   im=Image.merge('LA',(intensity,im.getchannel('A')));target=Path(path).stem+'.ia16.png'
  im.save(out/target);textures[name]=[target,*im.size]
 for name,args in re.findall(r'Lights1\s+(\w+)\s*=\s*gdSPDefLights1\((.*?)\)',text,re.S): lights[name]={'ambient':nums(args)[:3],'diffuse':nums(args)[3:6],'direction':nums(args)[6:9]}
 for name,body in re.findall(r'(?:static\s+)?const\s+Gfx\s+(\w+)\[\]\s*=\s*\{(.*?)\n\};',text,re.S): lists[name]=body
 def dl(name):
  cache={}; state={'texture':'','on':False,'color':[255,255,255],'ambient':[127,127,127],'direction':[40,40,40],'wrap_s':False,'wrap_t':False,'scale_s':1.0,'scale_t':1.0,'shift_s':0,'shift_t':0,'origin_s':0.0,'origin_t':0.0}; surfaces={}
  def run(key):
   if key not in lists: raise ValueError(key)
   for command,args in re.findall(r'(gs\w+)\((.*?)\)',lists[key],re.S):
    args=[a.strip() for a in args.split(',')]
    if command in ['gsSPDisplayList','gsSPBranchList']: run(args[0])
    elif command=='gsDPSetTextureImage': state['texture']=args[-1]
    elif command=='gsSPTexture':
     state['on']=args[-1]=='G_ON'
     state['scale_s']=int(args[0],0)/65536.0;state['scale_t']=int(args[1],0)/65536.0
    elif command=='gsDPSetTile' and args[4]=='G_TX_RENDERTILE':
     state['wrap_s']='G_TX_CLAMP' not in args[9];state['wrap_t']='G_TX_CLAMP' not in args[6]
     state['shift_s']=int(args[11],0) if args[11]!='G_TX_NOLOD' else 0
     state['shift_t']=int(args[8],0) if args[8]!='G_TX_NOLOD' else 0
    elif command=='gsDPSetTileSize' and args[0]=='0':
     state['origin_s']=int(args[1],0)/4.0;state['origin_t']=int(args[2],0)/4.0
    elif command=='gsSPLight':
     match=re.search(r'&(\w+)\.l',args[0])
     if match:
      light=lights[match[1]]
      state['color']=light['diffuse'];state['ambient']=light['ambient'];state['direction']=light['direction']
    elif command=='gsSPVertex':
     match=re.match(r'(\w+)(?:\s*\+\s*(\d+))?',args[0]); offset=int(match[2] or 0);v=arrays[match[1]]
     for i in range(int(args[1])): cache[int(args[2])+i]=v[offset+i]
    elif command in ['gsSP1Triangle','gsSP2Triangles']:
     indices=[int(a,0) for a in args]; triangles=[indices[:3]] + ([indices[4:7]] if command=='gsSP2Triangles' else [])
     texture=textures.get(state['texture']) if state['on'] else None
     skey=(texture[0] if texture else '',tuple(state['color']),tuple(state['ambient']),state['wrap_s'],state['wrap_t'])
     surface=surfaces.setdefault(skey,{'texture':texture[0] if texture else '', 'color':state['color'][:], 'ambient':state['ambient'][:], 'light_direction':state['direction'][:], 'wrap_s':state['wrap_s'] and actor!='lakitu_cameraman', 'wrap_t':state['wrap_t'] and actor!='lakitu_cameraman', 'vertices':[]})
     for tri in triangles:
      for index in tri:
       v=cache[index]; n=[x-256 if x>127 else x for x in v[6:9]]
       uv=[]
       for axis,raw in [('s',v[4]),('t',v[5])]:
        shift=state['shift_'+axis];factor=2**(-shift if shift<=10 else 16-shift)
        pixel=raw/32.0*state['scale_'+axis]*factor-state['origin_'+axis]+0.5
        uv.append(pixel/texture[1 if axis=='s' else 2] if texture else 0)
       surface['vertices'].append(v[:3]+n+uv)
  run(name); return list(surfaces.values())
 body=re.search(r'\b'+geo_name+r'\[\].*?\{(.*?)\n\};',geo,re.S)[1]
 stack=[-1];last=-1;nodes=[];switches=[];switch_pending=False;meshes={}
 for cmd,args in re.findall(r'(GEO_\w+)\((.*?)\)',body,re.S):
  args=[a.strip() for a in args.split(',')]
  if cmd=='GEO_OPEN_NODE':
   stack.append(last)
   if switch_pending: switches.append([len(stack),False]);switch_pending=False
  elif cmd=='GEO_CLOSE_NODE':
   if switches and switches[-1][0]==len(stack): switches.pop()
   stack.pop();last=stack[-1]
  elif cmd=='GEO_SWITCH_CASE': switch_pending=True
  elif cmd=='GEO_ANIMATED_PART':
   last=len(nodes);node={'parent':stack[-1],'offset':[int(a,0) for a in args[1:4]],'meshes':[]};nodes.append(node)
   if args[4]!='NULL': node['meshes'].append(args[4])
  elif cmd=='GEO_DISPLAY_LIST':
   if switches:
    if switches[-1][1]: continue
    switches[-1][1]=True
   if stack[-1]>=0: nodes[stack[-1]]['meshes'].append(args[1])
 for node in nodes:
  for name in node['meshes']:
   if name not in meshes: meshes[name]=dl(name)
 if animated:
  table=(src/f'actors/{actor}/anims/table.inc.c').read_text();anim=re.search(r'&(\w+)',table)[1]
  animtext=next(p.read_text() for p in (src/f'actors/{actor}/anims').glob('anim*inc.c') if re.search(r'\b'+anim+r'\s*=',p.read_text()))
  values={name:nums(body) for name,body in re.findall(r'(\w+)\[\]\s*=\s*\{(.*?)\n\};',animtext,re.S)}
  abody=re.search(r'\b'+anim+r'\s*=\s*\{(.*?)\};',animtext,re.S)[1]
  refs=re.findall(r'\b\w*(?:animvalue|animindex)\w*\b',abody)
  av=values[refs[-2]];av=[v-65536 if v>=32768 else v for v in av];ai=values[refs[-1]]
  framecount=nums(abody.split('ANIMINDEX')[0])[4]
 else:
  # A static display-list root shares the actor renderer, with zero channels.
  nodes=[{'parent':-1,'offset':[0,0,0],'meshes':re.findall(r'GEO_DISPLAY_LIST\([^,]+,\s*(\w+)\)',body)}]
  meshes={name:dl(name) for name in nodes[0]['meshes']}
  av=[0];ai=[1,0]*6;framecount=1
 result={'nodes':nodes,'meshes':meshes,'values':av,'indices':ai,'frames':framecount,'loop':actor!='peach','scale':0.25 if animated else 1.0}
 (out/(actor+'.json')).write_text(json.dumps(result,separators=(',',':')))
 print(actor,len(nodes),'joints',len(meshes),'meshes',framecount,'frames')
export('peach','peach_geo_000098'); export('lakitu_cameraman','lakitu_geo'); export('warp_pipe','warp_pipe_geo', False)
# Native spline data, keeping US timing and duplicated endpoints intact.
camera=us((src/'src/game/camera.c').read_text())
curves={}
for name,body in re.findall(r'struct CutsceneSplinePoint\s+(\w+)\[\]\s*=\s*\{(.*?)\};',camera,re.S):
 if name.startswith(('sIntro','gIntroLakitu')):
  curves[name]=[nums(m) for m in re.findall(r'\{\s*-?\d+\s*,\s*\d+\s*,\s*\{[^}]+\}\s*\}',body)]
(out/'splines.json').write_text(json.dumps(curves,separators=(',',':')))
# The parchment uses the original two 32x64 texture halves.
letter=us((src/'levels/castle_grounds/areas/1/12/model.inc.c').read_text())
print('letter textures', re.findall(r'SOURCE_TEXTURE\("([^"]+)"\)',letter))
for name,path in [('letter_left','levels/castle_grounds/3.rgba16.png'),('letter_right','levels/castle_grounds/4.rgba16.png'),('signature','levels/castle_grounds/5.ia8.png'),('mist','actors/mist/mist.ia16.png')]:
 im=Image.open(src/path).convert('RGBA'); im.save(out/(name+'.png'))
