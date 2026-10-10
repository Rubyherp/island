"""Real framed native-host transport; requires permission to its user cache."""
import json, os, pathlib, select, struct, subprocess, sys, time
root = pathlib.Path.home() / 'Library/Caches/local.island.desktop/Firefox'
before = set(root.glob('*.json'))
p = subprocess.Popen([sys.argv[1], 'manifest.json', 'firefox@island.local'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
try:
    payload = json.dumps({'id': 'abcdefghijk', 'tab': 42, 'title': 'Test', 'playing': True}).encode()
    frame = struct.pack('<I', len(payload)) + payload
    # Deliberately fragment both header and JSON.
    for part in (frame[:2], frame[2:7], frame[7:]):
        p.stdin.write(part); p.stdin.flush(); time.sleep(.05)
    deadline = time.time() + 3
    files = []
    while time.time() < deadline:
        files = list(set(root.glob('*.json')) - before)
        if files: break
        time.sleep(.05)
    assert len(files) == 1
    state = files[0]
    assert json.loads(state.read_text())['tab'] == 42
    assert (root.stat().st_mode & 0o777) == 0o700
    command = state.with_suffix('') / 'test.json'
    command.write_text(json.dumps({'action': 'toggle', 'tab': 42, 'id': 'abcdefghijk', 'deadline': time.time()+3}))
    assert select.select([p.stdout], [], [], 3)[0], 'No command received'
    size = struct.unpack('<I', p.stdout.read(4))[0]
    assert json.loads(p.stdout.read(size))['action'] == 'toggle'
    p.stdin.close(); p.wait(timeout=3)
    assert not state.exists()
    assert not state.with_suffix('').exists()
    print('PASS: fragmented native frames, private IPC directory, command return channel, disconnect cleanup')
finally:
    if p.poll() is None: p.kill(); p.wait()
