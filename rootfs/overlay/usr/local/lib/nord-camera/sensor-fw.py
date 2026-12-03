#!/usr/bin/python3
"""sensor-fw: build a sensor register firmware file from the phone's own CamX module file.

  sensor-fw.py MODULE.bin EXCK_HZ PIXEL_PIPES WxH@FPS[,...] OUT.bin

The Sony sensor drivers of nord-linux carry no register settings: they load them from this file
(request_firmware), which every user makes from their own vendor partition (nord-camera-fw does
it on the phone). The module file's init list is the longest register list; each mode is the
first list whose output size (0x034c/0x034e) and frame rate match WxH@FPS. Frame rate, pixel rate
and link frequency come from the PLL registers:

  pixel rate  = EXCK / 0x0305 * 0x0306/7 / 0x0301 * PIXEL_PIPES      (line length in these pixels)
  link freq   = EXCK / 0x030d * 0x030e/f / 0x030b / 2   D-PHY (0x0111 = 2): half the bit rate
              = EXCK / 0x030d * 0x030e/f / 0x030b       C-PHY (0x0111 = 3): the symbol rate

File layout, little endian:
  "NSRF" u32 version=1 u32 exck u32 n_init u32 n_modes
  n_init x (u16 addr, u8 value, u8 0)
  n_modes x (u32 width, height, line length, frame length; u64 link freq, pixel rate;
             u32 n_regs; n_regs x (u16 addr, u8 value, u8 0))
"""
import importlib.util, os, struct, sys

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('cr', os.path.join(here, 'chromatix-regs.py'))
cr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cr)


def regmap(recs, vals):
    m = {}
    for (a, at, dt, op), v in zip(recs, vals):
        if op != 0:
            raise SystemExit(f'operation {op} at 0x{a:04x} is not a plain write')
        if dt == 1:
            m[a] = v
        else:
            for i in range(dt):
                m[a + i] = (v >> (8 * (dt - 1 - i))) & 0xff
    return m


def pairs(recs, vals):
    out = []
    for (a, at, dt, op), v in zip(recs, vals):
        for i in range(dt):
            out.append((a + i, (v >> (8 * (dt - 1 - i))) & 0xff))
    return out


def main():
    path, exck, pipes, want, outp = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5]
    d = open(path, 'rb').read()
    lists = [(recs, vals) for _, recs, vals in cr.lists(d) if vals]
    init = max(lists, key=lambda l: len(l[0]))
    im = regmap(*init)
    if (im.get(0x0136, 0) << 8 | im.get(0x0137, 0)) != exck * 256 // 1000000 and im.get(0x0136) != exck // 1000000:
        raise SystemExit(f'init list expects EXCK 0x{im.get(0x0136, 0):02x}{im.get(0x0137, 0):02x}, not {exck} Hz')
    cphy = im.get(0x0111) == 3

    modes = []
    for spec_ in want.split(','):
        size, fps = spec_.split('@')
        w, h = map(int, size.split('x'))
        fps = float(fps)
        for recs, vals in lists:
            if any(r[3] for r in recs):
                continue        # not a plain write list (delays, polls)
            m = regmap(recs, vals)
            w16 = lambda r: m[r] << 8 | m[r + 1]
            try:
                if (w16(0x034c), w16(0x034e)) != (w, h):
                    continue
                llp, fll = w16(0x0342), w16(0x0340)
                pix = exck * w16(0x0306) // m[0x0305] // m[0x0301] * pipes
                rate = exck * w16(0x030e) // m[0x030d] // m[0x030b]
            except KeyError:
                continue
            if abs(pix / (llp * fll) - fps) > 0.5:
                continue
            link = rate if cphy else rate // 2
            modes.append((w, h, llp, fll, link, pix, pairs(recs, vals)))
            print(f'{w}x{h}@{pix / (llp * fll):.2f}: {len(recs)} writes, link {link} Hz, '
                  f'pixel rate {pix} Hz, {"C-PHY" if cphy else "D-PHY"}', file=sys.stderr)
            break
        else:
            raise SystemExit(f'no mode {spec_} in {path}')

    ip = pairs(*init)
    blob = struct.pack('<4sIIII', b'NSRF', 1, exck, len(ip), len(modes))
    blob += b''.join(struct.pack('<HBB', a, v, 0) for a, v in ip)
    for w, h, llp, fll, link, pix, regs in modes:
        blob += struct.pack('<IIIIQQI', w, h, llp, fll, link, pix, len(regs))
        blob += b''.join(struct.pack('<HBB', a, v, 0) for a, v in regs)
    open(outp, 'wb').write(blob)
    print(f'{outp}: {len(ip)} init writes, {len(modes)} modes', file=sys.stderr)


main()
