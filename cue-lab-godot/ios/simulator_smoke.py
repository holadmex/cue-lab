"""Launch the Godot iPhone build on the Mac's iPhone simulator, let it run, and save screenshots,
the game's console and system log and a short video into build/artifacts. Fails if the game quits early or
the console shows a script error."""
import json, pathlib, signal, subprocess, sys, time

app = pathlib.Path(sys.argv[1]).resolve()
out = pathlib.Path(__file__).resolve().parents[1] / 'build' / 'artifacts'
out.mkdir(parents=True, exist_ok=True)
BUNDLE = 'com.holadmex.cuelab'


def run(*args):
    return subprocess.check_output(args, text=True).strip()


devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'available', '--json'))['devices']
phones = [d for rt, items in devices.items() if 'iOS' in rt for d in items if d['name'].startswith('iPhone')]
if not phones:
    raise SystemExit('No iPhone simulator runtime on this Mac')
phone = next((d for d in phones if d['name'] == 'iPhone 16'), phones[0])
udid = phone['udid']
if phone['state'] != 'Booted':
    run('xcrun', 'simctl', 'boot', udid)
run('xcrun', 'simctl', 'bootstatus', udid, '-b')
(out / 'simulator.json').write_text(json.dumps(phone, indent=2))
run('xcrun', 'simctl', 'install', udid, str(app))

video = subprocess.Popen(['xcrun', 'simctl', 'io', udid, 'recordVideo', '--force', str(out / 'iPhone-simulator.mp4')],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
console = open(out / 'console.log', 'w')
game = subprocess.Popen(['xcrun', 'simctl', 'launch', '--console-pty', '--terminate-running-process', udid, BUNDLE],
                        stdout=console, stderr=subprocess.STDOUT)
quit_early = None
try:
    for i, wait in enumerate([8, 12, 20]):
        time.sleep(wait)
        run('xcrun', 'simctl', 'io', udid, 'screenshot', str(out / f'iPhone-screen-{i + 1}.png'))
        if game.poll() is not None:
            quit_early = game.returncode
            break
finally:
    video.send_signal(signal.SIGINT)
    try:
        video.wait(timeout=20)
    except subprocess.TimeoutExpired:
        video.terminate()
    if game.poll() is None:
        game.terminate()
    console.close()
    # Godot's print() on iPhone goes to the system log (os_log), not the launch console: collect it too
    with open(out / 'system.log', 'w') as f:
        subprocess.run(['xcrun', 'simctl', 'spawn', udid, 'log', 'show', '--last', '5m', '--info', '--debug', '--style', 'compact',
                        '--predicate', 'process == "CueLab"'], stdout=f, stderr=subprocess.STDOUT, check=False)
    # the game's own boot status file (core/physics.gd) from its data container
    boot = ''
    try:
        data = pathlib.Path(run('xcrun', 'simctl', 'get_app_container', udid, BUNDLE, 'data'))
        for f in data.rglob('cuelab_boot.txt'):
            boot = f.read_text(errors='replace')
    except Exception as e:
        boot = f'(no boot file: {e})'
    (out / 'boot.txt').write_text(boot)
    subprocess.run(['xcrun', 'simctl', 'shutdown', udid], check=False)

log = '\n'.join((out / n).read_text(errors='replace') for n in ['console.log', 'system.log', 'boot.txt'])
errors = [l for l in log.splitlines() if 'SCRIPT ERROR' in l or 'Parse Error' in l]
status = {'quitEarly': quit_early, 'scriptErrors': errors[:20], 'nativePhysics': 'CUELAB_NATIVE_SIM true' in log}
(out / 'smoke.json').write_text(json.dumps(status, indent=2))
print(json.dumps(status, indent=2))
if quit_early is not None:
    raise SystemExit(f'The game quit after launch (code {quit_early}); see console.log')
if errors:
    raise SystemExit('Script errors on iPhone; see console.log')
if not status['nativePhysics']:
    # recorded in smoke.json, not fatal: the game falls back to the GDScript physics, and a simulator-only
    # problem must not block the device build going to TestFlight
    print('WARNING: native physics not confirmed on the simulator; see boot.txt')
