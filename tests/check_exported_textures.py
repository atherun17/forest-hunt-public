"""Check Borg-slice texture mipmaps in a Godot Android export ZIP or APK."""

import argparse
import hashlib
from pathlib import Path
import re
import struct
import zipfile


TEXTURES = (
    "assets/models/yejun_Yejun_BaseColor_R2.png",
    "assets/models/valen_atlas.png",
    "assets/models/valen-shield_shield-atlas.png",
    "assets/models/valen-sword_sword-atlas.png",
    "assets/models/lina_atlas.png",
    "assets/models/lina-dagger_paint.png",
    "assets/models/lina-sheath_paint.png",
    "assets/models/kyle_kyle_albedo.jpg",
    "assets/models/sera_sera_albedo.jpg",
    "assets/terrain/dirt_strokes.webp",
    "assets/terrain/grass_strokes.webp",
)

# Godot 4.7.2 CompressedTexture2D: fixed header followed by the image header.
# https://github.com/godotengine/godot/blob/4.7.2-stable/scene/resources/compressed_texture.cpp
CTEX_HEADER = struct.Struct("<4sIIII20xHHI")
HAS_MIPMAPS = 1 << 23
REMAP = re.compile(r'^path="res://(\.godot/imported/[^"]+\.ctex)"$', re.MULTILINE)


def inspect_export(path):
    prefix = "assets/" if path.suffix.lower() == ".apk" else ""
    textures = {}
    with zipfile.ZipFile(path) as archive:
        for source in TEXTURES:
            try:
                remap = archive.read(f"{prefix}{source}.import").decode("utf-8")
                target = REMAP.search(remap)
                if target is None:
                    raise ValueError("no platform-independent CTEX remap")
                data = archive.read(prefix + target.group(1))
                magic, version, _, _, flags, width, height, mipmaps = CTEX_HEADER.unpack_from(data)
                if magic != b"GST2" or version != 1 or not width or not height:
                    raise ValueError("invalid or unsupported CTEX header")
                if not flags & HAS_MIPMAPS or not mipmaps:
                    raise ValueError(f"{width}x{height} CTEX has no mipmap chain")
            except (KeyError, ValueError, struct.error, zipfile.BadZipFile) as error:
                raise ValueError(f"{source}: {error}") from error
            textures[source] = (width, height, mipmaps, len(data), hashlib.sha256(data).hexdigest())
    return textures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("compare", type=Path, nargs="?", help="second export to compare byte for byte")
    args = parser.parse_args()

    manifests = []
    for path in filter(None, (args.archive, args.compare)):
        try:
            textures = inspect_export(path)
        except (OSError, ValueError, zipfile.BadZipFile) as error:
            parser.exit(1, f"FAIL {path}: {error}\n")
        print(path)
        for source, (width, height, mipmaps, size, sha256) in textures.items():
            print(f"  {source}: {width}x{height}, {mipmaps} mipmaps, {size} bytes, SHA-256 {sha256}")
        manifests.append(textures)

    if args.compare:
        different = [source for source in TEXTURES if manifests[0][source] != manifests[1][source]]
        if different:
            parser.exit(1, f"FAIL differing exported textures: {', '.join(different)}\n")
        print(f"PASS {len(TEXTURES)} exported textures match byte for byte")
    else:
        print(f"PASS {len(TEXTURES)} exported textures have mipmaps")


if __name__ == "__main__":
    main()
