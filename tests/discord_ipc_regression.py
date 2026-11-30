"""Local fake Discord socket: verifies actual wire payloads without contacting Discord."""
import json, os, pathlib, socket, struct, subprocess, tempfile, threading
ROOT = pathlib.Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT', 'godot')
with tempfile.TemporaryDirectory(prefix='sg64-discord-ipc-') as directory:
    server = socket.socket(socket.AF_UNIX)
    server.bind(directory + '/discord-ipc-0')
    server.listen(1)
    server.settimeout(15)
    activities, errors = [], []
    def serve():
        try:
            conn, _ = server.accept()
            conn.settimeout(10)
            def read(n):
                out = b''
                while len(out) < n:
                    part = conn.recv(n-len(out))
                    if not part: raise EOFError()
                    out += part
                return out
            op, n = struct.unpack('<II', read(8))
            handshake = json.loads(read(n))
            assert op == 0 and handshake == {'v': 1, 'client_id': '123456789'}
            body = json.dumps({'cmd':'DISPATCH','evt':'READY','data':{}}).encode()
            packet = struct.pack('<II',1,len(body))+body
            # Exercise partial frame buffering.
            conn.sendall(packet[:5]); conn.sendall(packet[5:])
            ping = b'keepalive'
            conn.sendall(struct.pack('<II',3,len(ping))+ping)
            pong = False
            while len(activities)<4 or not pong:
                op,n = struct.unpack('<II',read(8)); body=read(n)
                if op == 4:
                    assert body == ping; pong=True; continue
                message=json.loads(body)
                assert op==1 and message['cmd']=='SET_ACTIVITY'
                activity = message['args']['activity']
                # Match the live Discord validator that rejected empty small_image.
                assert all(value for value in activity.get('assets', {}).values())
                assert 'small_image' not in activity.get('assets', {})
                assert 'small_text' not in activity.get('assets', {})
                activities.append(activity)
                ack=json.dumps({'cmd':'SET_ACTIVITY','evt':None,'nonce':message['nonce'],'data':{}}).encode()
                conn.sendall(struct.pack('<II',1,len(ack))+ack)
            assert [a['status_display_type'] for a in activities[:3]] == [0,1,2]
            assert all(a['state']=='Stable status' and a['details']=='Stable details' for a in activities[:3])
            assert activities[3] == {'type':0,'status_display_type':2}
            conn.close()
        except Exception as exc: errors.append(repr(exc))
    thread=threading.Thread(target=serve); thread.start()
    env=os.environ | {'XDG_RUNTIME_DIR':directory,'XDG_DATA_HOME':directory+'/data'}
    run=subprocess.run([GODOT,'--headless','--path',str(ROOT),'--script','res://tests/discord_ipc_regression.gd'],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=20)
    thread.join(timeout=15); server.close()
    print(run.stdout)
    assert run.returncode == 0, run.returncode
    assert not errors and len(activities)==4, (errors,activities)
    print('Discord IPC wire regression passed: READY, fragmented input, ping/pong, fixed card lines, status types 0/1/2, blank field omission, acknowledgement.')
