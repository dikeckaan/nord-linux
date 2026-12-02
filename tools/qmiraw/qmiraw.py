#!/usr/bin/python3
# qmiraw SERVICE MSGID [TLV=HEX ...] [-- MSGID [TLV=HEX ...]]...: send QMI requests to a modem service
# over QRTR from one socket. Over QRTR a QMI "client" is the socket itself, so a Bind and the requests
# that depend on it must come from the same process (qmicli forgets the binding when it exits).
# Example: qmiraw 33 0x33 10=00000000 -- 0x20   (IMSA: bind to subscription 0, get IMS registration)
import socket, struct, subprocess, sys

AF_QIPCRTR = 42


def lookup(svc):
    out = subprocess.run(['qrtr-lookup'], capture_output=True, text=True).stdout
    for line in out.splitlines():
        f = line.split()
        if len(f) >= 5 and f[0] == str(svc):
            return int(f[3]), int(f[4])
    sys.exit(f'service {svc} not on QRTR')


def tlvs(blob):
    i = 0
    while i + 3 <= len(blob):
        t, l = struct.unpack_from('<BH', blob, i)
        yield t, blob[i + 3:i + 3 + l]
        i += 3 + l


def main():
    svc = int(sys.argv[1], 0)
    reqs, cur = [], None
    for a in sys.argv[2:]:
        if a == '--':
            cur = None
        elif cur is None:
            cur = [int(a, 0), []]
            reqs.append(cur)
        else:
            t, v = a.split('=')
            cur[1].append((int(t, 16), bytes.fromhex(v)))
    node, port = lookup(svc)
    s = socket.socket(AF_QIPCRTR, socket.SOCK_DGRAM)
    s.settimeout(5)
    for txn, (msg, tl) in enumerate(reqs, 1):
        body = b''.join(struct.pack('<BH', t, len(v)) + v for t, v in tl)
        s.sendto(struct.pack('<BHHH', 0, txn, msg, len(body)) + body, (node, port))
        while True:
            data = s.recv(65536)
            typ, rtxn, rmsg, ln = struct.unpack_from('<BHHH', data)
            if typ == 4:  # indication
                print(f'ind 0x{rmsg:04x}: ' + ' '.join(f'{t:02x}={v.hex()}' for t, v in tlvs(data[7:7 + ln])))
                continue
            if rtxn == txn:
                break
        res = dict(tlvs(data[7:7 + ln]))
        r = res.pop(2, b'\0\0\0\0')
        result, err = struct.unpack('<HH', r[:4])
        print(f'msg 0x{msg:04x}: ' + ('ok' if result == 0 else f'error {err}') +
              ''.join(f' {t:02x}={v.hex()}' for t, v in sorted(res.items())))


main()
