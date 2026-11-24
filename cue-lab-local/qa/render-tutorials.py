from pathlib import Path
import json,subprocess,os,wave,math,time,textwrap,sys
from PIL import Image,ImageDraw,ImageFont
os.environ["LD_LIBRARY_PATH"]="/home/dmex/reverse-engineer-anything/tools/cuelab-media/root/usr/lib/x86_64-linux-gnu"
root=Path(__file__).resolve().parents[1];d=root/'tutorial-work';ff="/home/dmex/reverse-engineer-anything/tools/cuelab-media/root/usr/bin/ffmpeg";font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';bold='/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf';clips={'position':[],'controls':[]};audit=[]
def run(args):
 with (d/'render.log').open('a') as log:subprocess.run([str(x) for x in args],check=True,stdout=log,stderr=log)
def duration(p):
 with wave.open(str(p)) as w:return w.getnframes()/w.getframerate()
def background(c,text,path):
 im=Image.new('RGB',(1920,1080),'#0c1520');dr=ImageDraw.Draw(im)
 dr.text((96,28),c['title'].capitalize(),font=ImageFont.truetype(bold,34),fill='#f2d18b')
 dr.text((1824,36),'CUE LAB',anchor='ra',font=ImageFont.truetype(bold,24),fill='#bbcfdf')
 lines=textwrap.wrap(text,108);assert len(lines)<=2
 for j,line in enumerate(lines):dr.text((960,977+j*38),line,anchor='ma',font=ImageFont.truetype(font,28),fill='white')
 im.save(path)
only=sys.argv[1] if len(sys.argv)>1 else None
# Kokoro 'bm_lewis' (chosen by the owner): natural British male narration, ~170 wpm. Set CUELAB_VOICE to a
# Piper .onnx path or 'kokoro:<voice>' to change it.
VOICE=os.environ.get('CUELAB_VOICE','kokoro:bm_lewis')
if only:audit=json.loads((d/'audit.json').read_text())
for index in range(len(json.loads((d/'capture.json').read_text())['chapters'])):
 if only and audit[index]['name']!=only:continue
 while True:
  try:data=json.loads((d/'capture.json').read_text())
  except (FileNotFoundError,json.JSONDecodeError):time.sleep(2);continue
  if len(data['chapters'])>index and 'end' in data['chapters'][index]:break
  time.sleep(2)
 assert not data['errors'],data['errors'];c=data['chapters'][index];name=c['name'];allframes=[f for f in data['frames'] if c['start']<=f['t']<c['end']];frameconcat='';bgconcat='';audio=[];offset=0;beats=[]
 for j,b in enumerate(c['beats']):
  voice=d/f'{name}-{j}-john-render.wav';text=d/f'{name}-{j}.txt';text.write_text(b['text'])
  if True:
   with text.open() as inp,(d/'speech.log').open('a') as log:subprocess.run(['/home/dmex/reverse-engineer-anything/tools/cuelab-voice/kokoro-venv/bin/python','/home/dmex/reverse-engineer-anything/tools/cuelab-voice/kokoro_tts.py',VOICE[7:],'1.0',str(voice)] if VOICE.startswith('kokoro:') else ['/home/dmex/reverse-engineer-anything/tools/cuelab-voice/venv/bin/piper','--model',VOICE,'--length-scale','1.0','--sentence-silence','0.25','--output_file',str(voice)],stdin=inp,stdout=log,stderr=log,check=True,env={k:v for k,v in os.environ.items() if k!='LD_LIBRARY_PATH'})
  # Natural speaking pace: never slow or time-stretch the voice (stretching
  # smears speech). Pauses come from the footage, not from stretching.
  vd=duration(voice)
  begin=c['start']+(0 if j==0 else b['at']);end=c['start']+c['beats'][j+1]['at'] if j+1<len(c['beats']) else c['end'];recorded=end-begin;length=max(recorded,vd+1.2)
  frames=[f for f in allframes if begin<=f['t']<end]
  if not frames:frames=[max((f for f in allframes if f['t']<=begin),key=lambda f:f['t'])]
  for k,f in enumerate(frames):
   seconds=(frames[k+1]['t'] if k+1<len(frames) else end)-(begin if k==0 else f['t']);seconds+=length-recorded if k==len(frames)-1 else 0
   frameconcat+=f"file '{f['path']}'\nduration {max(.001,seconds)}\n"
  bg=d/f'{name}-caption{j}.png';background(c,b['text'],bg);bgconcat+=f"file '{bg}'\nduration {length}\n";audio.append((voice,offset));beats.append({'at':offset,'duration':length,'voiceDuration':vd,'words':len(b['text'].split()),'text':b['text']});offset+=length
 frameconcat+=f"file '{frames[-1]['path']}'\n";bgconcat+=f"file '{bg}'\n";fc=d/f'{name}-frames.txt';fc.write_text(frameconcat);bc=d/f'{name}-backgrounds.txt';bc.write_text(bgconcat)
 filters='[0:v]fps=30,scale=1728:864[v];[1:v]fps=30[b];[b][v]overlay=96:96,format=yuv420p[out];'
 for j,(v,t) in enumerate(audio):filters+=f'[{j+2}:a]adelay={int((t+.25)*1000)}:all=1[a{j}];'
 filters+=''.join(f'[a{j}]' for j in range(len(audio)))+f'amix=inputs={len(audio)}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=7,apad[a]'
 out=d/f'{name}.mp4';args=[ff,'-y','-f','concat','-safe','0','-i',fc,'-f','concat','-safe','0','-i',bc]
 for v,t in audio:args+=['-i',v]
 run(args+['-filter_complex',filters,'-map','[out]','-map','[a]','-t',offset,'-c:v','libx264','-preset','fast','-crf','21','-c:a','aac','-ar','48000','-ac','2',out]);clips[c['video']].append(out);entry={'name':name,'title':c['title'],'video':c['video'],'duration':offset,'recorded':c['end']-c['start'],'beats':beats,'verified':c.get('verified')};audit[index:index+1]=[entry];(d/'audit.json').write_text(json.dumps(audit,indent=2));print('Rendered',name,round(offset),flush=True)
if only:sys.exit(0)
(root/'dist/tutorials').mkdir(exist_ok=True)
# One guide video: the spin shots first, then controls and game modes.
paths=clips['position']+clips['controls']
concat=d/'guide-clips.txt';concat.write_text(''.join(f"file '{p}'\n" for p in paths));out=root/'dist/tutorials/guide.mp4';run([ff,'-y','-f','concat','-safe','0','-i',concat,'-c','copy','-movflags','+faststart',out]);print('DONE guide',out.stat().st_size,flush=True)
for old in ('position','controls'):(root/f'dist/tutorials/{old}.mp4').unlink(missing_ok=True)
