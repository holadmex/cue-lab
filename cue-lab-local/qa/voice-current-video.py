from pathlib import Path
import json,soundfile as sf
from kokoro_onnx import Kokoro
root=Path(__file__).resolve().parents[2];model=root/'tools/cuelab-voice/kokoro-model';work=root/'cue-lab-local/tutorial-work/current'
k=Kokoro(str(model/'kokoro-v1.0.onnx'),str(model/'voices-v1.0.bin'))
for job in json.loads((work/'voice-jobs.json').read_text()):
 if Path(job['path']).exists() and Path(job['path']+'.txt').exists() and Path(job['path']+'.txt').read_text()==job['text']:continue
 audio,rate=k.create(job['text'],voice='bm_lewis',speed=(.80 if Path(job['path']).stem in ['snooker-6','competition-2','rewards-1','settings-2'] else .94),lang='en-gb');sf.write(job['path'],audio,rate);Path(job['path']+'.txt').write_text(job['text']);print(Path(job['path']).name,flush=True)
