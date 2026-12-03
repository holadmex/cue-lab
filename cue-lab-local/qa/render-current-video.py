"""Render one guide and two social edits from verified current-game recordings."""
from pathlib import Path
import json,subprocess,os,wave,textwrap,sys
from PIL import Image,ImageDraw,ImageFont
base=Path(__file__).resolve().parents[2];work=base/'cue-lab-local/tutorial-work/current'
ff=base/'tools/cuelab-media/root/usr/bin/ffmpeg';env={**os.environ,'LD_LIBRARY_PATH':str(base/'tools/cuelab-media/root/usr/lib/x86_64-linux-gnu')}
font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';bold='/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
def run(args):
 with (work/'render.log').open('a') as log:subprocess.run([str(a) for a in args],env=env,stdout=log,stderr=log,check=True)
def wav_duration(p):
 with wave.open(str(p)) as w:return w.getnframes()/w.getframerate()
def title_image(title,caption,path):
 im=Image.new('RGB',(1920,1080),'#10251e');d=ImageDraw.Draw(im)
 d.text((96,28),title,font=ImageFont.truetype(bold,34),fill='#e5d2a0')
 d.text((1824,35),'CUE LAB',anchor='ra',font=ImageFont.truetype(bold,25),fill='#e5d2a0')
 lines=textwrap.wrap(caption,104)
 for i,line in enumerate(lines):d.text((960,976+i*38),line,anchor='ma',font=ImageFont.truetype(font,29),fill='#f5f5ef')
 assert len(lines)<=2
 im.save(path)
def prepare():
 allchap=[];allframes=[]
 for section in ['pool','bank','snooker','menus']:
  data=json.loads((work/f'{section}-capture.json').read_text());assert not data['errors'];offset=(max([c['end'] for c in allchap],default=0)+1)
  for c in data['chapters']:c['start']+=offset;c['end']+=offset
  for f in data['frames']:f['t']+=offset
  allchap+=data['chapters'];allframes+=data['frames']
 (work/'capture.json').write_text(json.dumps({'chapters':allchap,'frames':allframes},indent=2))
 jobs=[]
 for c in allchap:
  for i,b in enumerate(c['beats']):jobs.append({'text':b['text'],'path':str(work/f"{c['name']}-{i}.wav")})
 (work/'voice-jobs.json').write_text(json.dumps(jobs))
 print('Prepared',len(allchap),'chapters',len(jobs),'voice lines',flush=True)
def render(only=None):
 data=json.loads((work/'capture.json').read_text());audit=[]
 previous={c['name']:c for c in json.loads((work/'audit.json').read_text())} if only else {}
 for c in data['chapters']:
  if only and c['name']!=only:
   audit.append(previous[c['name']]);continue
  name=c['name'];fc='';bc='';audio=[];offset=0;beats=[]
  for j,b in enumerate(c['beats']):
   begin=c['start']+b['at'];end=c['start']+c['beats'][j+1]['at'] if j+1<len(c['beats']) else c['end'];vd=wav_duration(work/f'{name}-{j}.wav');length=max(end-begin,vd+1.0)
   frames=[f for f in data['frames'] if begin<=f['t']<end]
   if not frames:frames=[max((f for f in data['frames'] if f['t']<=begin),key=lambda x:x['t'])]
   for k,f in enumerate(frames):
    t=(frames[k+1]['t'] if k+1<len(frames) else end)-(begin if k==0 else f['t']);t+=length-(end-begin) if k+1==len(frames) else 0
    fc+=f"file '{f['path']}'\nduration {max(.001,t)}\n"
   bg=work/f'{name}-{j}.png';title_image(c['title'],b['text'],bg);bc+=f"file '{bg}'\nduration {length}\n";audio.append((work/f'{name}-{j}.wav',offset));beats.append({'at':offset,'duration':length,'voiceDuration':vd,'text':b['text']});offset+=length
  fc+=f"file '{frames[-1]['path']}'\n";bc+=f"file '{bg}'\n";(work/f'{name}-frames.txt').write_text(fc);(work/f'{name}-bg.txt').write_text(bc)
  filt='[0:v]fps=30,scale=1728:864[v];[1:v]fps=30[b];[b][v]overlay=96:96,setsar=1,format=yuv420p[out];'
  for j,(v,t) in enumerate(audio):filt+=f'[{j+2}:a]adelay={int((t+.15)*1000)}:all=1[a{j}];'
  filt+=''.join(f'[a{j}]' for j in range(len(audio)))+f'amix=inputs={len(audio)}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=7,apad[a]'
  args=[ff,'-y','-threads','4','-f','concat','-safe','0','-i',work/f'{name}-frames.txt','-f','concat','-safe','0','-i',work/f'{name}-bg.txt']
  for v,t in audio:args+=['-i',v]
  run(args+['-filter_complex_threads','2','-filter_complex',filt,'-map','[out]','-map','[a]','-t',offset,'-c:v','libx264','-threads','4','-preset','fast','-crf','22','-c:a','aac','-ar','48000','-ac','2','-movflags','+faststart',work/f'{name}.mp4'])
  audit.append({**c,'duration':offset,'beats':beats});(work/'audit.json').write_text(json.dumps(audit,indent=2));print('Rendered',name,round(offset,1),flush=True)
 (work/'audit.json').write_text(json.dumps(audit,indent=2))
 paths=[work/f"{c['name']}.mp4" for c in audit];lst=work/'guide-clips.txt';lst.write_text(''.join(f"file '{p}'\n" for p in paths))
 run([ff,'-y','-f','concat','-safe','0','-i',lst,'-c','copy','-movflags','+faststart',work/'guide.mp4'])
 print('Guide ready',flush=True)
if sys.argv[1]=='prepare':prepare()
elif sys.argv[1]=='render':render(sys.argv[2] if len(sys.argv)>2 else None)
