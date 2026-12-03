# Print the extents of the logical partitions in an Android super partition (liblp format), read-only.
import struct, sys
dev = sys.argv[1]
f = open(dev, 'rb')
f.seek(4096)
g = f.read(4096)
magic, ssize = struct.unpack_from('<II', g, 0)
assert magic == 0x616c4467, hex(magic)
max_size, slots, lbs = struct.unpack_from('<III', g, 40)
f.seek(4096 + 4096 * 2)  # geometry + backup geometry, then metadata slot 0
h = f.read(max_size)
magic, major, minor, hsize = struct.unpack_from('<IHHI', h, 0)
assert magic == 0x414C5030, hex(magic)
tables_size, = struct.unpack_from('<I', h, 44)
def desc(off):
    return struct.unpack_from('<III', h, off)
p_off, p_n, p_sz = desc(80)
e_off, e_n, e_sz = desc(92)
t = h[hsize:hsize + tables_size]
exts = [struct.unpack_from('<QIQI', t, e_off + i * e_sz) for i in range(e_n)]
for i in range(p_n):
    o = p_off + i * p_sz
    name = t[o:o + 36].split(b'\0')[0].decode()
    attr, first, num, grp = struct.unpack_from('<IIII', t, o + 36)
    segs = [(exts[first + j][0], exts[first + j][2]) for j in range(num)]
    print(name, ' '.join(f'{n}@{s}' for n, s in segs))
