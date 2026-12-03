#!/usr/bin/python3
"""chromatix-regs: dump the register write lists of a CamX sensor module file
(com.qti.sensormodule.*.bin, "Parameter Parser V2.0.0").

Layout, found by matching the HI846 file against the mainline hi846 driver:
each write is an 80-byte record of ten little-endian u64 fields
    id, 0, id+1, registerAddr, dataCount, id+2, addrType, dataType, operation, 1
(the first write of a list has its header in place of the leading id)
(addrType/dataType 1 = byte, 2 = word; operation 0 = write), records of one
list are contiguous, and the list's data values follow, one 16-byte entry (x, value) per write, x being
the pool's id in the first entry and 0 in the others.
Prints one block per list: offset, count, then "addr value width" lines.
"""
import struct, sys

def u64(d, o):
    return struct.unpack_from('<Q', d, o)[0]

def is_rec(d, o):
    if o + 80 > len(d):
        return False
    f = struct.unpack_from('<10Q', d, o)
    # f[0] is the previous id, or the list's header for its first write
    return (f[1] == 0 and f[3] < 0x10000 and f[4] == 1 and
            f[5] == f[2] + 1 and f[6] in (1, 2, 3, 4) and f[7] in (1, 2, 3, 4) and f[8] <= 3)

def lists(d):
    o = 0
    while o < len(d) - 80:
        if not is_rec(d, o):
            o += 8
            continue
        start, recs = o, []
        while is_rec(d, o):
            f = struct.unpack_from('<10Q', d, o)
            recs.append((f[3], f[6], f[7], f[8]))
            o += 80
        # the values follow, one 16-byte entry (x, value) per write; x is the
        # pool's id in the first entry and 0 in the others
        vals = []
        for i in range(len(recs)):
            x, v = struct.unpack_from('<QQ', d, o + 16 * i)
            if i and x:
                vals = None
                break
            vals.append(v)
        if vals:
            o += 16 * len(recs)
        yield start, recs, vals

if __name__ == '__main__':
    d = open(sys.argv[1], 'rb').read()
    for start, recs, vals in lists(d):
        print(f'# list at 0x{start:x}: {len(recs)} writes' + ('' if vals else ' (values not found)'))
        for i, (a, at, dt, op) in enumerate(recs):
            v = vals[i] if vals else None
            print(f'0x{a:04x} ' + (f'0x{v:0{2 * dt}x}' if v is not None else '?') + f' w{dt}' + (f' op{op}' if op else ''))
