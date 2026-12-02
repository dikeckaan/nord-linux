#!/usr/bin/env python3
"""Reboot a Qualcomm phone that sits in Sahara crashdump / EDL mode (05c6:900e or 05c6:9008).

Speaks only the Sahara handshake and its RESET command, through libusb via ctypes (no extra
packages): read HELLO, answer HELLO_RESP, send RESET, wait for RESET_RESP. Nothing is read
from or written to the phone's memory or storage.
"""
import ctypes
import ctypes.util
import struct
import sys

VID, PIDS = 0x05C6, (0x900E, 0x9008)
SAHARA_HELLO, SAHARA_HELLO_RESP, SAHARA_RESET, SAHARA_RESET_RESP = 0x01, 0x02, 0x07, 0x08

lib = ctypes.CDLL(ctypes.util.find_library("usb-1.0") or "/opt/homebrew/lib/libusb-1.0.dylib")
lib.libusb_open_device_with_vid_pid.restype = ctypes.c_void_p
lib.libusb_open_device_with_vid_pid.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_uint16]
lib.libusb_claim_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
lib.libusb_release_interface.argtypes = [ctypes.c_void_p, ctypes.c_int]
lib.libusb_close.argtypes = [ctypes.c_void_p]
lib.libusb_get_device.restype = ctypes.c_void_p
lib.libusb_get_device.argtypes = [ctypes.c_void_p]
lib.libusb_get_active_config_descriptor.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
lib.libusb_free_config_descriptor.argtypes = [ctypes.c_void_p]
lib.libusb_bulk_transfer.argtypes = [ctypes.c_void_p, ctypes.c_ubyte, ctypes.c_char_p, ctypes.c_int,
                                     ctypes.POINTER(ctypes.c_int), ctypes.c_uint]


class EndpointDesc(ctypes.Structure):
    _fields_ = [("bLength", ctypes.c_uint8), ("bDescriptorType", ctypes.c_uint8),
                ("bEndpointAddress", ctypes.c_uint8), ("bmAttributes", ctypes.c_uint8),
                ("wMaxPacketSize", ctypes.c_uint16), ("bInterval", ctypes.c_uint8),
                ("bRefresh", ctypes.c_uint8), ("bSynchAddress", ctypes.c_uint8),
                ("extra", ctypes.c_void_p), ("extra_length", ctypes.c_int)]


class InterfaceDesc(ctypes.Structure):
    _fields_ = [("bLength", ctypes.c_uint8), ("bDescriptorType", ctypes.c_uint8),
                ("bInterfaceNumber", ctypes.c_uint8), ("bAlternateSetting", ctypes.c_uint8),
                ("bNumEndpoints", ctypes.c_uint8), ("bInterfaceClass", ctypes.c_uint8),
                ("bInterfaceSubClass", ctypes.c_uint8), ("bInterfaceProtocol", ctypes.c_uint8),
                ("iInterface", ctypes.c_uint8), ("endpoint", ctypes.POINTER(EndpointDesc)),
                ("extra", ctypes.c_void_p), ("extra_length", ctypes.c_int)]


class Interface(ctypes.Structure):
    _fields_ = [("altsetting", ctypes.POINTER(InterfaceDesc)), ("num_altsetting", ctypes.c_int)]


class ConfigDesc(ctypes.Structure):
    _fields_ = [("bLength", ctypes.c_uint8), ("bDescriptorType", ctypes.c_uint8),
                ("wTotalLength", ctypes.c_uint16), ("bNumInterfaces", ctypes.c_uint8),
                ("bConfigurationValue", ctypes.c_uint8), ("iConfiguration", ctypes.c_uint8),
                ("bmAttributes", ctypes.c_uint8), ("MaxPower", ctypes.c_uint8),
                ("interface", ctypes.POINTER(Interface)), ("extra", ctypes.c_void_p),
                ("extra_length", ctypes.c_int)]


def main():
    if lib.libusb_init(None) != 0:
        sys.exit("libusb_init failed")
    h = None
    for pid in PIDS:
        h = lib.libusb_open_device_with_vid_pid(None, VID, pid)
        if h:
            print(f"found {VID:04x}:{pid:04x}")
            break
    if not h:
        sys.exit("no Qualcomm Sahara device (05c6:900e/9008) found or it cannot be opened")

    cfg = ctypes.c_void_p()
    lib.libusb_get_active_config_descriptor(lib.libusb_get_device(h), ctypes.byref(cfg))
    c = ctypes.cast(cfg, ctypes.POINTER(ConfigDesc)).contents
    alt = c.interface[0].altsetting[0]
    ep_in = ep_out = None
    for i in range(alt.bNumEndpoints):
        a = alt.endpoint[i].bEndpointAddress
        if (alt.endpoint[i].bmAttributes & 3) == 2:
            if a & 0x80:
                ep_in = a
            else:
                ep_out = a
    iface = alt.bInterfaceNumber
    lib.libusb_free_config_descriptor(cfg)
    print(f"interface {iface}, bulk in {ep_in:#x}, out {ep_out:#x}")
    if lib.libusb_claim_interface(h, iface) != 0:
        sys.exit("cannot claim the interface")

    def read(timeout=3000):
        buf = ctypes.create_string_buffer(4096)
        n = ctypes.c_int()
        r = lib.libusb_bulk_transfer(h, ep_in, buf, 4096, ctypes.byref(n), timeout)
        return buf.raw[:n.value] if r == 0 else None

    def write(data):
        n = ctypes.c_int()
        return lib.libusb_bulk_transfer(h, ep_out, data, len(data), ctypes.byref(n), 3000)

    try:
        pkt = read()
        if pkt and len(pkt) >= 8:
            cmd, ln = struct.unpack_from("<II", pkt)
            print(f"got sahara cmd {cmd:#x} len {ln}")
            if cmd == SAHARA_HELLO:
                _, _, version, compat, _maxlen, mode = struct.unpack_from("<IIIIII", pkt)
                # answer with the same mode the device announced (memory debug in crashdump)
                resp = struct.pack("<IIIIII6I", SAHARA_HELLO_RESP, 0x30, version, compat, 0, mode,
                                   0, 0, 0, 0, 0, 0)
                write(resp)
                nxt = read()
                if nxt:
                    print(f"after hello: cmd {struct.unpack_from('<I', nxt)[0]:#x}")
        else:
            print("no HELLO (already past the handshake?), sending RESET anyway")
        write(struct.pack("<II", SAHARA_RESET, 8))
        r = read()
        if r and struct.unpack_from("<I", r)[0] == SAHARA_RESET_RESP:
            print("RESET acknowledged, the phone should reboot now")
        else:
            print("RESET sent (no RESET_RESP seen)")
    finally:
        lib.libusb_release_interface(h, iface)
        lib.libusb_close(h)


if __name__ == "__main__":
    main()
