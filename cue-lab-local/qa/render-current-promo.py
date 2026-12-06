"""Marketing reels: verified gameplay at 1.5x, natural-paced male narration."""
from pathlib import Path
import json,subprocess,os,wave,sys
root=Path(__file__).resolve().parents[2];w=root/'cue-lab-local/tutorial-work/current';ff=root/'tools/cuelab-media/root/usr/bin/ffmpeg';env={**os.environ,'LD_LIBRARY_PATH':str(root/'tools/cuelab-media/root/usr/lib/x86_64-linux-gnu')}
font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';bold='/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
chap={};frames=[]
for section in ['pool','bank','snooker','snooker-bank','menus']:
 d=json.loads((w/f'{section}-capture.json').read_text());assert not d['errors']
 for c in d['chapters']:chap[c['name']]={**c,'frames':d['frames']}
edit=[]
def add(name,start=0,end=None,title='',voice='',hold=0):
 c=chap[name];begin=c['start']+start;end=c['end'] if end is None else min(c['start']+end,c['end']);fs=[f for f in c['frames'] if begin<=f['t']<end];prior=[f for f in c['frames'] if f['t']<=begin]
 if prior:fs.insert(0,{**max(prior,key=lambda f:f['t']),'t':begin})
 assert fs,name
 edit.append({'name':name,'begin':begin,'end':end,'title':title,'voice':voice,'frames':fs,'length':(end-begin)/1.5+hold,'hold':hold})
add('launch',0,None,'Curious about cue-ball control?','Curious how cue-ball control works? Cue Lab has you covered. Practise pool and snooker, one shot at a time.',hold=5)
for name,title,voice in [('follow-centre','Follow. Set up the next pot.','Use the cue panel to add follow. Watch the finish spot, then turn that position into your next pot.'),('draw-centre','Draw back into position','Draw brings white back. Control your finish, keep the next ball clear, and finish the second shot.')]:
 c=chap[name];add(name,0,5,title,voice);add(name,c['beats'][2]['at'],None,title)
add('bank',0,None,'BANK on. See the route.','Tricky angle? Turn BANK on. See the cushion route and power range, then put the shot to the test.')
add('tcp',0,None,'TCP · Learn the contact','TCP helps you choose the contact point. Try it, review the miss, and use the correction to find the pot.')
add('snooker-bank',0,None,'BANK works in snooker, too','Turn BANK on in snooker, too. Read the route, match the power, and pot the red.')
add('snooker',0,None,'Red. Colour. Clearance.','Take on snooker, too. Red first, then black here for seven points. Keep position and clear the colours in order.')
add('competition',0,7,'Pool and snooker. Your choice.','Explore eight-ball, UK pool, nine-ball and snooker. Build confidence through practice, then take on a match.',hold=5)
add('launch',3,6,'Coming soon to Google Play','Cue Lab. Coming soon to Google Play. The iPhone version is in development. Follow for launch news.',hold=8)
# Assign narration room across adjacent clips of the same feature.
lines='';elapsed=0;voice=[]
for i,c in enumerate(edit):
 c['at']=elapsed
 for k,f in enumerate(c['frames']):
  duration=((c['frames'][k+1]['t'] if k+1<len(c['frames']) else c['end'])-(c['begin'] if k==0 else f['t']))/1.5
  if k+1==len(c['frames']):duration+=c['hold']
  lines+=f"file '{f['path']}'\nduration {max(.001,duration)}\n"
 if c['voice']:voice.append((elapsed,c['voice']))
 elapsed+=c['length']
sn=next(c for c in edit if c['name']=='snooker');panel_at=sn['at']+(chap['snooker']['beats'][6]['at']-7.5)/1.5
voice.append((panel_at,'Open the cue panel. Add draw, watch the finish spot, and leave a clear shot at black.'));voice.sort()
lines+=f"file '{edit[-1]['frames'][-1]['path']}'\n"
(w/'promo-frames.txt').write_text(lines);(w/'promo-edit.json').write_text(json.dumps([{k:v for k,v in c.items() if k!='frames'} for c in edit],indent=2));(w/'promo-voice.json').write_text(json.dumps(voice))
jobs=[{'text':text,'path':str(w/f'promo-voice-{i}.wav')} for i,(at,text) in enumerate(voice)];(w/'voice-jobs.json').write_text(json.dumps(jobs))
print('Timeline',round(elapsed,2),'seconds; gameplay 1.5x; natural narration',flush=True)
if len(sys.argv)>1 and sys.argv[1]=='prepare':sys.exit(0)
filters=['[0:v]fps=30,scale=1920:960,pad=1920:1080:0:60:color=0x10251e,setsar=1[v0]'];last='v0'
for i,c in enumerate(edit):
 p=w/f'promo-title-{i}.txt';p.write_text(c['title']);n=f'v{i+1}';filters.append(f"[{last}]drawtext=fontfile={bold}:textfile={p}:fontsize=36:fontcolor=0xe5d2a0:x=(w-text_w)/2:y=10:enable='gte(t,{c['at']})*lt(t,{c['at']+c['length']})'[{n}]");last=n
filters.append(f"[{last}]drawtext=fontfile={font}:text='CUE LAB':fontsize=28:fontcolor=0xe5d2a0:x=(w-text_w)/2:y=1035[v]")
args=[ff,'-y','-f','concat','-safe','0','-i',w/'promo-frames.txt']
for i,(at,text) in enumerate(voice):
 p=w/f'promo-voice-{i}.wav';assert Path(str(p)+'.txt').read_text()==text;args+=['-i',p]
 with wave.open(str(p)) as wav:dur=wav.getnframes()/wav.getframerate()
 next_at=voice[i+1][0] if i+1<len(voice) else elapsed
 if at+dur>next_at-.1:raise ValueError(f'Narration overlap: {text}: {dur:.2f}s available {next_at-at:.2f}')
 filters.append(f'[{i+1}:a]adelay={int(at*1000)}:all=1[a{i}]')
filters.append(''.join(f'[a{i}]' for i in range(len(voice)))+f'amix=inputs={len(voice)}:normalize=0,loudnorm=I=-16:TP=-1.5:LRA=7,apad[a]')
def run(args):
 with (w/'promo-render.log').open('a') as log:subprocess.run([str(a) for a in args],env=env,check=True,stdout=log,stderr=log)
# Platform names are filenames only; metadata and visible titles contain Cue Lab branding.
run(args+['-filter_complex_threads','2','-filter_complex',';'.join(filters),'-map','[v]','-map','[a]','-t',elapsed,'-map_metadata','-1','-metadata','title=Cue Lab','-c:v','libx264','-threads','4','-preset','fast','-crf','20','-pix_fmt','yuv420p','-c:a','aac','-ar','48000','-ac','2','-movflags','+faststart',w/'YouTube Reel.mp4'])
f='crop=1920:960:0:60,scale=1080:540,pad=1080:1920:0:620:color=0x10251e'
f+=f",drawtext=fontfile={bold}:text='CUE LAB':fontsize=74:fontcolor=0xe5d2a0:x=(w-text_w)/2:y=265"
f+=f",drawtext=fontfile={font}:text='See the shot. Plan the next.':fontsize=35:fontcolor=white:x=(w-text_w)/2:y=390"
for i,c in enumerate(edit):
 p=w/f'promo-title-{i}.txt';f+=f",drawtext=fontfile={bold}:textfile={p}:fontsize=42:fontcolor=0xe5d2a0:x=(w-text_w)/2:y=1250:enable='gte(t,{c['at']})*lt(t,{c['at']+c['length']})'"
f+=f",drawtext=fontfile={font}:text='iPhone version in development':fontsize=34:fontcolor=white:x=(w-text_w)/2:y=1530:enable='gte(t,{edit[-1]['at']})'"
run([ff,'-y','-i',w/'YouTube Reel.mp4','-vf',f,'-map_metadata','-1','-metadata','title=Cue Lab','-c:v','libx264','-threads','4','-preset','fast','-crf','20','-pix_fmt','yuv420p','-c:a','copy','-movflags','+faststart',w/'Facebook Ads Reel.mp4'])
print('Both marketing exports ready',flush=True)
