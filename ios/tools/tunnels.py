"""Build the CAR tunnel overlay from an Austrian OpenStreetMap extract.

python3 ios/tools/tunnels.py [downloaded-overpass-response.json]
No user locations or routes are used in this build-time query.
"""
import json
from pathlib import Path
import sys
import urllib.parse
import urllib.request

QUERY = '[out:json][timeout:90];area["ISO3166-1"="AT"]["admin_level"="2"]->.at;way(area.at)["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road)(_link)?$"]["tunnel"="yes"];out tags geom;'
URL = 'https://overpass-api.de/api/interpreter?'
TARGET = Path(__file__).resolve().parents[1] / 'Resources' / 'austria.tunnels.json'


def extract(response):
    if response.get('remark'):
        raise ValueError(response['remark'])
    date = response['osm3s']['timestamp_osm_base'][:10]
    rows = []
    for way in response['elements']:
        tags = way['tags']
        if (way['type'] != 'way' or tags.get('tunnel') != 'yes'
                or tags.get('area') == 'yes' or tags.get('service') == 'parking_aisle'):
            continue
        if any(tags.get(k) in ('no', 'private') for k in ('motorcar', 'motor_vehicle', 'vehicle', 'access')):
            continue
        one = tags.get('oneway', 'yes' if tags['highway'] == 'motorway' else 'no')
        points = way['geometry']
        if one == '-1':
            points = points[::-1]
        row = [way['id'], int(one in ('yes', 'true', '1', '-1'))]
        for point in points:
            lat, lon = point['lat'], point['lon']
            if not (45 < lat < 51 and 8 < lon < 19):
                raise ValueError('Unexpected coordinate')
            pair = [round(lat * 1e6), round(lon * 1e6)]
            if row[-2:] != pair:
                row.extend(pair)
        if len(row) >= 6:
            rows.append(row)
    if len(rows) < 1000 or len({row[0] for row in rows}) != len(rows):
        raise ValueError('Incomplete extract')
    rows.sort()
    return date, rows


def main():
    if len(sys.argv) > 1:
        data = Path(sys.argv[1]).read_bytes()
    else:
        request = urllib.request.Request(URL + urllib.parse.urlencode({'data': QUERY}),
                                         headers={'User-Agent': 'Spurfalke-CAR-Offline-Index/1.0'})
        with urllib.request.urlopen(request, timeout=120) as stream:
            data = stream.read(30_000_000)
    date, rows = extract(json.loads(data))
    metadata = {'source': '© OpenStreetMap contributors via Overpass API',
                'license': 'ODbL 1.0 · https://www.openstreetmap.org/copyright',
                'date': date, 'format': 'way id, one-way, lat E6, lon E6, ...'}
    lines = [json.dumps(row, separators=(',', ':')) for row in rows]
    text = json.dumps(metadata, ensure_ascii=False)[:-1] + ', "ways":[\n' + ',\n'.join(lines) + '\n]}\n'
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_bytes(text.encode('utf-8'))
    print(date, len(rows), 'ways', sum(len(row)//2 - 2 for row in rows), 'segments')


if __name__ == '__main__':
    main()
