"""Relay test on one Linux machine: python3 relay_test.py ./hbbr  -> exit 0 when the first packet is split and all data is intact.
hbbr treats loopback as its command line, so the test connects through this machine's own address."""
import hashlib, os, socket, subprocess, sys, tempfile, threading, time, uuid
PORT = 31117

def pb(n, b):
    t, o = (n << 3) | 2, b''
    while t > 127:
        o, t = o + bytes([t & 127 | 128]), t >> 7
    return o + bytes([t, len(b)]) + b

def frame(b):
    return (bytes([len(b) << 2]) if len(b) < 64 else ((len(b) << 2) | 1).to_bytes(2, 'little')) + b

def join(host, u, key):
    s = socket.create_connection((host, PORT), 5)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    s.sendall(frame(pb(18, pb(2, u.encode()) + pb(6, key.encode()))))
    s.settimeout(10)
    return s

def read(s, n):
    out = b''
    while len(out) < n:
        d = s.recv(1 << 20)
        assert d, 'relay closed early'
        out += d
    return out

def own_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.connect(('192.0.2.1', 9)); return s.getsockname()[0]

exe, host, d = os.path.abspath(sys.argv[1]), own_ip(), tempfile.mkdtemp()
p = subprocess.Popen([exe, '-k', '_', '-p', str(PORT)], cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
fails = []
def check(name, ok, info=''):
    print('ok  ' if ok else 'FAIL', name, info)
    if not ok: fails.append(name)
try:
    time.sleep(2)
    key = open(d + '/id_ed25519.pub').read().strip()
    for r in range(3):
        u = str(uuid.uuid4())
        dev = join(host, u, key); hello = os.urandom(117); dev.sendall(hello); time.sleep(.3)
        tech = join(host, u, key)
        t0 = time.time(); a = tech.recv(4096); b = a if len(a) == 117 else a + read(tech, 117 - len(a))
        check('hello intact', b == hello); check('first packet to technician split', len(a) == 1, f'{len(a)} bytes')
        reply = os.urandom(90); tech.sendall(reply)
        a = dev.recv(4096); b = a if len(a) == 90 else a + read(dev, 90 - len(a))
        check('reply intact', b == reply); check('first packet to device split', len(a) == 1, f'{len(a)} bytes')
        check('start delay below 0.5 s', time.time() - t0 < .5, f'{time.time() - t0:.2f}')
        big = os.urandom(20_000_000)
        for x, y, n in ((dev, tech, 'screen'), (tech, dev, 'file')):
            t = threading.Thread(target=x.sendall, args=(big,)); t0 = time.time(); t.start(); got = read(y, len(big)); t.join()
            check(f'20 MB {n} intact', hashlib.sha256(got).digest() == hashlib.sha256(big).digest(), f'{20 / (time.time() - t0):.0f} MB/s')
        tech.close(); dev.settimeout(3)
        try: closed = dev.recv(1) == b''
        except ConnectionError: closed = True
        except socket.timeout: closed = False
        check('close reaches the device', closed)
    bad = join(host, str(uuid.uuid4()), 'wrong-key'); check('wrong key refused', bad.recv(1) == b'')
finally:
    p.kill()
print('RESULT', 'FAILED ' + str(len(fails)) if fails else 'OK'); sys.exit(bool(fails))
