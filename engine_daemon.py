import socket, os, sys, json, time, select
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import route
import engine

SOCK = Path.home()/'Library/Application Support/Matr1X Voice Lab/engine.sock'
IDLE_TIMEOUT = int(os.environ.get('LAB_IDLE_TIMEOUT', '600'))  # 空闲 N 秒自动退出，默认 10 分钟

def handle(conn):
    f = conn.makefile('rb')
    line = f.readline(65537)
    if not line or not line.endswith(b'\n') or len(line) > 65536:
        raise ValueError
    req = json.loads(line)
    op = req.get('op', 'transcribe')
    if op == 'ping':
        conn.sendall(b'{"ready":true}\n')
        return
    n = req.get('n', 0)
    if not isinstance(n, int) or not 0 < n <= 24000000:
        raise ValueError
    blob = f.read(n)
    if len(blob) != n:
        raise ValueError
    result = route.process_blob(blob)  # 完整链路：转写→标点→规则→纠错，含诊断
    conn.sendall(json.dumps(result, ensure_ascii=False).encode() + b'\n')

def serve():
    SOCK.parent.mkdir(parents=True, exist_ok=True)
    if SOCK.exists():
        SOCK.unlink()
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(str(SOCK))
    srv.listen(4)
    last = time.monotonic()
    try:
        while True:
            r, _, _ = select.select([srv], [], [], 5)
            if not r:
                if time.monotonic() - last > IDLE_TIMEOUT:
                    break
                continue
            conn, _ = srv.accept()
            try:
                handle(conn)
            except Exception:
                try:
                    conn.sendall(b'{"error":"\xe5\xa4\x84\xe7\x90\x86\xe5\xa4\xb1\xe8\xb4\xa5"}\n')
                except Exception:
                    pass
            finally:
                conn.close()
            last = time.monotonic()
    finally:
        srv.close()
        SOCK.unlink(missing_ok=True)
        try:
            engine.cleanup()
        except Exception:
            pass

if __name__ == '__main__':
    serve()
