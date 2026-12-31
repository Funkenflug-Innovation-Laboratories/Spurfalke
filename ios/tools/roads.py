"""Build the CAR street-name companion for an existing Austrian SFL1 index.

python3 ios/tools/roads.py /path/to/austria-latest.osm.pbf
python3 ios/tools/roads.py --check
Generation requires pyosmium. The check uses only the standard library.
Reads the OSM extract and the Android asset without changing either.
Source: OpenStreetMap contributors, ODbL 1.0. No user data.
"""
import argparse
from collections import defaultdict
from pathlib import Path
import struct
import zlib

IOS = Path(__file__).resolve().parents[1]
LIMITS = IOS.parent / "app/src/main/assets/austria.limits"
TARGET = IOS / "Resources/austria.roads.bin"
HIGHWAYS = set("motorway trunk primary secondary tertiary unclassified residential living_street service road".split())
HIGHWAYS |= {name + "_link" for name in HIGHWAYS}
HEADER = struct.Struct(">4s10s10sI")
ENTRY = struct.Struct(">hhII")
SEGMENT = struct.Struct(">hhhhI")
ROAD = struct.Struct(">hhhhBB")


def split(a, b):
    # Same integer bisection and tile scale as tools/limits.py.
    if max(abs(a[0] - b[0]), abs(a[1] - b[1])) > 9000:
        mid = ((a[0] + b[0]) // 2, (a[1] + b[1]) // 2)
        yield from split(a, mid)
        yield from split(mid, b)
    else:
        yield a, b


def add_segment(tiles, a, b, ident):
    # Both orientations may be needed after a way was reversed in OSM.
    for p, q in split(a, b):
        i, j = p[0] // 10000, p[1] // 10000
        k, l = q[0] // 10000, q[1] // 10000
        tiles[i, j].extend(SEGMENT.pack(p[0] - i * 10000, p[1] - j * 10000,
                                        q[0] - i * 10000, q[1] - j * 10000, ident))
        if (k, l) != (i, j):
            tiles[k, l].extend(SEGMENT.pack(q[0] - k * 10000, q[1] - l * 10000,
                                            p[0] - k * 10000, p[1] - l * 10000, ident))


def ways(source):
    import osmium as osm

    stream = osm.FileProcessor(str(source), osm.osm.NODE | osm.osm.WAY)
    stamp = stream.header.get("osmosis_replication_timestamp")[:10]
    if len(stamp) != 10:
        raise ValueError("Missing OSM timestamp")
    stream.with_locations("sparse_file_array")
    stream.with_filter(osm.filter.EntityFilter(osm.osm.WAY)).with_filter(osm.filter.KeyFilter("highway"))
    tiles = defaultdict(bytearray)
    names = {"": 0}
    for way in stream:
        tags = way.tags
        if tags["highway"] not in HIGHWAYS or tags.get("area") == "yes":
            continue
        name = " ".join((tags.get("name") or tags.get("ref") or "").split())
        if len(name.encode("utf-8")) > 256 or not name.isprintable():
            name = ""
        ident = names.setdefault(name, len(names))
        previous = None
        for node in way.nodes:
            loc = node.location
            point = (loc.y // 10, loc.x // 10) if loc.valid() else None
            if previous and point and point != previous:
                add_segment(tiles, previous, point, ident)
            previous = point
    return stamp.encode("ascii"), tiles, list(names)


def encode_tile(roads, segments, names):
    # Use exact segment endpoints only. Nearest-address matching would label
    # unnamed and parallel streets incorrectly. Conflicting matches stay blank.
    by_segment = {}
    for y, x, v, u, ident in SEGMENT.iter_unpack(segments):
        key = min((y, x, v, u), (v, u, y, x))
        if by_segment.setdefault(key, ident) != ident:
            by_segment[key] = 0

    local = {0: 0}
    matched = labelled = 0
    payload = bytearray(struct.pack(">I", zlib.crc32(roads)))
    for y, x, v, u, _, _ in ROAD.iter_unpack(roads):
        key = min((y, x, v, u), (v, u, y, x))
        ident = by_segment.get(key)
        matched += ident is not None
        labelled += bool(ident)
        payload.extend(struct.pack(">H", local.setdefault(ident or 0, len(local))))
    payload.extend(b"\0".join(names[i].encode("utf-8") for i in local if i))
    if len(payload) > 524288:
        raise ValueError("Tile exceeds iOS decoder capacity")
    return zlib.compress(payload, 7) if labelled else b"", matched, labelled


def write(source, output, stamp, tiles, names):
    old = source.read_bytes()
    magic, roads_date, count = struct.unpack_from(">4s10sI", old)
    if magic != b"SFL1" or not 1000 <= count <= (len(old) - 18) // ENTRY.size:
        raise ValueError("Invalid Austrian road index")
    directory = bytearray()
    total = matched = labelled = 0
    with output.open("xb") as stream:
        stream.write(HEADER.pack(b"SFN1", roads_date, stamp, count))
        stream.seek(HEADER.size + count * ENTRY.size)
        for index in range(count):
            i, j, start, size = ENTRY.unpack_from(old, 18 + index * ENTRY.size)
            roads = zlib.decompress(old[start:start + size])
            blob, matches, labels = encode_tile(roads, tiles.get((i, j), b""), names)
            total += len(roads) // ROAD.size
            matched += matches
            labelled += labels
            directory.extend(ENTRY.pack(i, j, stream.tell(), len(blob)))
            stream.write(blob)
        stream.seek(HEADER.size)
        stream.write(directory)
    print("SFL1", roads_date, "OSM", stamp, "tiles", count, "segments", total,
          "exact", matched, "named", labelled, "bytes", output.stat().st_size)
    if total < 1000000 or matched < total * 0.95 or labelled < total * 0.2:
        raise ValueError("Incomplete or incompatible extract")


def verify(source, labels):
    """Validate all tile references, geometry checksums, UTF-8 and row IDs."""
    roads, names = source.read_bytes(), labels.read_bytes()
    kind, stamp, count = struct.unpack_from(">4s10sI", roads)
    magic, ref, date, entries = HEADER.unpack_from(names)
    if kind != b"SFL1" or magic != b"SFN1" or count != entries or stamp != ref:
        raise ValueError("Incompatible index")
    offset = HEADER.size + count * ENTRY.size
    named = sections = total = 0
    previous = None
    for k in range(count):
        i, j, begin, n = ENTRY.unpack_from(roads, 18 + k * ENTRY.size)
        y, x, start, size = ENTRY.unpack_from(names, HEADER.size + k * ENTRY.size)
        if (i, j) != (y, x) or start != offset or start + size > len(names):
            raise ValueError(f"Bad segment offset in tile {k}")
        if previous is not None and (i, j) <= previous:
            raise ValueError(f"Bad tile order at {k}")
        previous = i, j
        offset += size
        raw = zlib.decompress(roads[begin:begin + n])
        rows = len(raw) // ROAD.size
        if not rows or rows * ROAD.size != len(raw) or len(raw) > 262144:
            raise ValueError(f"Bad geometry in tile {k}")
        total += rows
        if not size:
            continue
        body = zlib.decompress(names[start:start + size])
        if not 4 + 2 * rows < len(body) <= 524288 or struct.unpack_from(">I", body)[0] != zlib.crc32(raw):
            raise ValueError(f"Roads changed in tile {k}")
        words = body[4 + rows * 2:].split(b"\0")
        if len(words) > rows or any(not 1 <= len(s) <= 256 or not s.decode("utf-8").isprintable() for s in words):
            raise ValueError(f"Bad name in tile {k}")
        ids = struct.unpack_from(f">{rows}H", body, 4)
        if set(ids) - {0} != set(range(1, len(words) + 1)):
            raise ValueError(f"Bad row ID in tile {k}")
        named += rows - ids.count(0)
        sections += 1
    if offset != len(names) or named == 0:
        raise ValueError("Incomplete name data")
    print("Verified", date, count, "tiles,", sections, "tiles with names,", named, "of", total, "segments")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.check:
        verify(LIMITS, TARGET)
        return
    if args.source is None:
        parser.error("Provide an OSM extract or --check")
    stamp, tiles, names = ways(args.source)
    print("OSM input", stamp, "tiles", len(tiles), "names", len(names) - 1, flush=True)
    temporary = TARGET.with_suffix(".bin.partial")
    if temporary.exists():
        raise FileExistsError(temporary)
    try:
        write(LIMITS, temporary, stamp, tiles, names)
        verify(LIMITS, temporary)
        temporary.replace(TARGET)
    finally:
        temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
