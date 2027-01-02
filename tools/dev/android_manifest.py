#!/usr/bin/env python3
"""Stop Android from killing the game when a system setting changes (OIN-123).

    android_manifest.py patch <template.apk> <out.apk>   write a patched export template
    android_manifest.py check <game.apk>                 fail unless the APK has the fix

Android restarts an app's activity on every configuration change the manifest doesn't list
in `configChanges`. Godot 4 can't survive that: it shuts the engine down and then kills its
own process, so the game vanishes. Godot 4.7's template leaves out font size, bold text and
wallpaper colours, among others, and only the much slower Gradle build lets a project change
the manifest. Godot's exporter already rewrites values inside the template's compiled
manifest. This does the same to one more value. tools/dev/android.sh runs it.
"""
import struct
import sys
import zipfile

MANIFEST = "AndroidManifest.xml"
ACTIVITY = "com.godot.game.GodotApp"
ATTR_NAME = 0x01010003  # android:name
ATTR_CONFIG_CHANGES = 0x0101001F  # android:configChanges

# android.content.pm.ActivityInfo.CONFIG_*. Older Android versions ignore bits they don't know.
HANDLED = {
    "mcc": 0x0001,
    "mnc": 0x0002,
    "touchscreen": 0x0008,
    "colorMode": 0x4000,
    "grammaticalGender": 0x8000,
    "fontWeightAdjustment": 0x10000000,  # bold text
    "fontScale": 0x40000000,  # font size
    "assetsPaths": 0x80000000,  # wallpaper colours, themes, cutout overlays
}
WANTED = sum(HANDLED.values())

CHUNK_STRINGS, CHUNK_RESOURCE_MAP, CHUNK_START_ELEMENT = 0x0001, 0x0180, 0x0102
# Res_value.dataType for a plain integer (decimal or hex). Anything else, such as a reference
# to a resource, can't be patched by OR-ing in bits (OIN-133).
TYPE_INT_DEC, TYPE_INT_HEX = 0x10, 0x11


def fail(msg):
    sys.exit("android_manifest.py: " + msg)


def read_strings(data, pos):
    """The string pool chunk at pos (ResStringPool_header in Android's ResourceTypes.h)."""
    count, _styles, flags, start = struct.unpack_from("<4I", data, pos + 8)
    out = []
    for i in range(count):
        p = pos + start + struct.unpack_from("<I", data, pos + 28 + 4 * i)[0]
        if flags & 0x100:  # UTF-8: length in characters, then in bytes
            p += 2 if data[p] & 0x80 else 1
            n = data[p]
            p += 1
            if n & 0x80:
                n = (n & 0x7F) << 8 | data[p]
                p += 1
            out.append(data[p : p + n].decode("utf-8", "replace"))
        else:
            n = struct.unpack_from("<H", data, p)[0]
            p += 2
            if n & 0x8000:
                n = (n & 0x7FFF) << 16 | struct.unpack_from("<H", data, p)[0]
                p += 2
            out.append(data[p : p + 2 * n].decode("utf-16-le", "replace"))
    return out


def find_config_changes(data):
    """Offset of the 32-bit configChanges value on the game's activity. Fails unless it is an integer."""
    strings, ids = [], ()
    pos = struct.unpack_from("<H", data, 2)[0]
    while pos < len(data):
        kind, header, size = struct.unpack_from("<HHI", data, pos)
        if size < 8:
            fail("this manifest is not laid out as expected")
        if kind == CHUNK_STRINGS:
            strings = read_strings(data, pos)
        elif kind == CHUNK_RESOURCE_MAP:
            ids = struct.unpack_from("<%dI" % ((size - header) // 4), data, pos + header)
        elif kind == CHUNK_START_ELEMENT:
            ext = pos + header
            tag = strings[struct.unpack_from("<I", data, ext + 4)[0]]
            first, each, count = struct.unpack_from("<3H", data, ext + 8)
            attrs = {}
            for i in range(count):
                at = ext + first + i * each
                name = struct.unpack_from("<I", data, at + 4)[0]
                if name < len(ids):
                    attrs[ids[name]] = at + 16
            if tag == "activity" and ATTR_NAME in attrs and ATTR_CONFIG_CHANGES in attrs:
                if strings[struct.unpack_from("<I", data, attrs[ATTR_NAME])[0]] == ACTIVITY:
                    at = attrs[ATTR_CONFIG_CHANGES]
                    if data[at - 1] not in (TYPE_INT_DEC, TYPE_INT_HEX):  # dataType is the byte before
                        fail("configChanges on %s is not an integer (type 0x%02x). Did a Godot upgrade change the template?"
                             % (ACTIVITY, data[at - 1]))
                    return at
        pos += size
    fail("no configChanges on %s. Did a Godot upgrade change the template?" % ACTIVITY)


def patch(src, dst):
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w") as zout:
        for item in zin.infolist():
            data = zin.read(item)
            if item.filename == MANIFEST:
                data = bytearray(data)
                at = find_config_changes(data)
                old = struct.unpack_from("<I", data, at)[0]
                struct.pack_into("<I", data, at, old | WANTED)
                data = bytes(data)
            zout.writestr(item, data, compress_type=item.compress_type)
    check(dst)


def check(apk):
    with zipfile.ZipFile(apk) as z:
        data = z.read(MANIFEST)
    value = struct.unpack_from("<I", data, find_config_changes(data))[0]
    missing = [name for name, bit in HANDLED.items() if not value & bit]
    if missing:
        fail("%s would be killed by these setting changes: %s" % (apk, ", ".join(missing)))


if __name__ == "__main__":
    if len(sys.argv) == 4 and sys.argv[1] == "patch":
        patch(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 3 and sys.argv[1] == "check":
        check(sys.argv[2])
    else:
        sys.exit(__doc__)
