#!/usr/bin/env python3
import argparse
import os
import struct
import sys

FAT_MAGIC = 0xCAFEBABE
FAT_CIGAM = 0xBEBAFECA
MH_MAGIC_64 = 0xFEEDFACF
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x18


def align(value, amount):
    return (value + amount - 1) & ~(amount - 1)


def slice_offsets(data):
    magic_be = struct.unpack_from(">I", data, 0)[0]
    if magic_be == FAT_MAGIC:
        nfat = struct.unpack_from(">I", data, 4)[0]
        offsets = []
        pos = 8
        for _ in range(nfat):
            _cputype, _cpusubtype, offset, size, _align = struct.unpack_from(">IIIII", data, pos)
            offsets.append((offset, size))
            pos += 20
        return offsets

    magic_le = struct.unpack_from("<I", data, 0)[0]
    if magic_le == MH_MAGIC_64:
        return [(0, len(data))]

    raise SystemExit("unsupported Mach-O file")


def command_path(cmd, blob):
    if cmd not in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB):
        return None
    name_offset = struct.unpack_from("<I", blob, 8)[0]
    if name_offset >= len(blob):
        return None
    end = blob.find(b"\0", name_offset)
    if end == -1:
        end = len(blob)
    return blob[name_offset:end].decode("utf-8", "replace")


def patch_slice(data, offset, load_path):
    magic = struct.unpack_from("<I", data, offset)[0]
    if magic != MH_MAGIC_64:
        raise SystemExit(f"slice at {offset} is not 64-bit Mach-O")

    header = list(struct.unpack_from("<IiiIIIII", data, offset))
    ncmds = header[4]
    sizeofcmds = header[5]
    commands_start = offset + 32
    commands_end = commands_start + sizeofcmds

    pos = commands_start
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, pos)
        blob = data[pos:pos + cmdsize]
        if command_path(cmd, blob) == load_path:
            return False
        pos += cmdsize

    path_bytes = load_path.encode("utf-8") + b"\0"
    cmdsize = align(24 + len(path_bytes), 8)
    first_section_offset = offset + min(
        value
        for value in find_section_offsets(data, commands_start, ncmds)
        if value > 0
    )
    available = first_section_offset - commands_end
    if available < cmdsize:
        raise SystemExit(f"not enough load-command padding: need {cmdsize}, have {available}")

    new_command = bytearray(cmdsize)
    struct.pack_into("<II", new_command, 0, LC_LOAD_DYLIB, cmdsize)
    struct.pack_into("<IIII", new_command, 8, 24, 0, 0, 0)
    new_command[24:24 + len(path_bytes)] = path_bytes

    data[commands_end:commands_end + cmdsize] = new_command
    header[4] = ncmds + 1
    header[5] = sizeofcmds + cmdsize
    struct.pack_into("<IiiIIIII", data, offset, *header)
    return True


def find_section_offsets(data, commands_start, ncmds):
    pos = commands_start
    offsets = []
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, pos)
        if cmd == 0x19:  # LC_SEGMENT_64
            nsects = struct.unpack_from("<I", data, pos + 64)[0]
            section_pos = pos + 72
            for _ in range(nsects):
                sect_offset = struct.unpack_from("<I", data, section_pos + 48)[0]
                offsets.append(sect_offset)
                section_pos += 80
        pos += cmdsize
    return offsets


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("load_path")
    args = parser.parse_args()

    with open(args.binary, "rb") as f:
        data = bytearray(f.read())

    changed = False
    for offset, _size in slice_offsets(data):
        changed = patch_slice(data, offset, args.load_path) or changed

    if changed:
        tmp = args.binary + ".tmp"
        with open(tmp, "wb") as f:
            f.write(data)
        os.chmod(tmp, os.stat(args.binary).st_mode)
        os.replace(tmp, args.binary)
        print(f"added {args.load_path}")
    else:
        print(f"{args.load_path} already present")


if __name__ == "__main__":
    main()
