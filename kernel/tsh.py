#!/usr/bin/env python3
"""tsh.py 'cmd' : run a shell command on the phone's initramfs telnetd (172.16.42.1) and print output."""
import socket, sys, time
cmd = sys.argv[1]; timeout = float(sys.argv[2]) if len(sys.argv) > 2 else 20
s = socket.create_connection(("172.16.42.1", 23), timeout=5)
def strip(b):  # drop telnet IAC sequences
    out = bytearray(); i = 0
    while i < len(b):
        if b[i] == 255 and i + 2 < len(b): i += 3; continue
        out.append(b[i]); i += 1
    return bytes(out)
time.sleep(0.5); s.recv(4096)
s.sendall(f"stty -echo 2>/dev/null; {cmd}; echo __EN''D__$?\n".encode())
buf = b""; s.settimeout(timeout); end = time.time() + timeout
while time.time() < end:
    try: d = s.recv(65536)
    except socket.timeout: break
    if not d: break
    buf += strip(d)
    if b"__END__" in buf: break
txt = buf.decode(errors="replace").replace("\r", "")
body, _, rc = txt.partition("__END__")
# drop the echoed command line(s): everything up to the last line containing the marker source
marker = "__EN''D__"
if marker in body: body = body[body.rindex(marker):].split("\n", 1)[-1]
print(body.strip("\n"))
sys.exit(int(rc.strip().split()[0]) if rc.strip() else 1)
