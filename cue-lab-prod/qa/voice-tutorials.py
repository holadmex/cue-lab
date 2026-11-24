from pathlib import Path
import json,subprocess,os,wave,time
root=Path(__file__).resolve().parents[1];d=root/'tutorial-work';ff='/home/dmex/reverse-engineer-anything/tools/cuelab-media/root/usr/bin/ffmpeg';env=dict(os.environ,LD_LIBRARY_PATH='/home/dmex/reverse-engineer-anything/tools/cuelab-media/root/usr/lib/x86_64-linux-gnu')
def run(args):
 with (d/'voice-final.log').open('a') as log:subprocess.run([str(x) for x in args],env=env,check=True,stdout=log,stderr=log)
def duration(path):
 with wave.open(str(path)) as w:return w.getnframes()/w.getframerate()
while not (Path('/home/dmex/reverse-engineer-anything/tools/cuelab-voice/en_US-john-medium.onnx.json')).exists():time.sleep(2)
newaudit=[]
for index in range(15):
 while True:
  try:audit=json.loads((d/'audit.json').read_text())
  except (FileNotFoundError,json.JSONDecodeError):time.sleep(2);continue
  if len(audit)>index:break
  time.sleep(2)
 a=audit[index];name=a['name'];audio=[]
 for j,b in enumerate(a['beats']):
  raw=d/f'{name}-{j}-john.wav';text=d/f'{name}-{j}-john.txt';cached=raw.exists() and text.exists() and text.read_text()==b['text'];text.write_text(b['text'])
  if not cached:
   with text.open() as inp,(d/'john-speech.log').open('a') as log:subprocess.run(['/home/dmex/reverse-engineer-anything/tools/cuelab-voice/venv/bin/piper','--model','/home/dmex/reverse-engineer-anything/tools/cuelab-voice/en_US-john-medium.onnx','--length-scale','1.1','--sentence-silence','0.4','--output_file',str(raw)],stdin=inp,stdout=log,stderr=log,check=True)
  dur=duration(raw);target=max(b['words']/125*60,min(dur,b['duration']-1));out=d/f'{name}-{j}-john-paced.wav';run([ff,'-y','-i',raw,'-af',f'atempo={dur/target}',out]);actual=duration(out);assert actual+.25<b['duration'];assert b['words']/actual*60<138;audio.append((out,b['at']));b['voiceDuration']=actual
 filters=''
 for j,(v,t) in enumerate(audio):filters+=f'[{j+1}:a]adelay={int((t+.25)*1000)}:all=1[a{j}];'
 filters+=''.join(f'[a{j}]' for j in range(len(audio)))+f'amix=inputs={len(audio)}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=7,apad[a]'
 args=[ff,'-y','-i',d/f'{name}.mp4']
 for v,t in audio:args+=['-i',v]
 run(args+['-filter_complex',filters,'-map','0:v','-map','[a]','-t',a['duration'],'-c:v','copy','-c:a','aac','-ar','48000','-ac','2',d/f'{name}-john.mp4']);newaudit.append(a);print('Male narration ready',name,flush=True)
# Renderer may still be concatenating its first-pass files. Only replace final videos once it has finished.
while not (root/'dist/tutorials/controls.mp4').exists():time.sleep(2)
for kind in ['position','controls']:
 chapters=[a for a in newaudit if a['video']==kind];concat=d/f'{kind}-john-clips.txt';concat.write_text(''.join(f"file '{d/(a['name']+'-john.mp4')}'\n" for a in chapters));out=d/f'{kind}-john-final.mp4';run([ff,'-y','-f','concat','-safe','0','-i',concat,'-c','copy','-movflags','+faststart',out]);out.replace(root/f'dist/tutorials/{kind}.mp4')
(d/'audit.json').write_text(json.dumps(newaudit,indent=2));print('DONE final male voice: John, public-domain source recordings',flush=True)
