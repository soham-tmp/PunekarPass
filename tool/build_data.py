#!/usr/bin/env python3
"""Builds assets/data/network.json for PunekarPass.

Inputs  : tool/osm_raw/*.json  (OpenStreetMap extracts via Overpass, (c) OSM contributors, ODbL)
          + curated demo data defined in this file.
Network : router.project-osrm.org is called once per demo route to get road geometry
          (cached in tool/osm_raw/osrm_cache.json so re-runs are offline).

Run:  python3 -I tool/build_data.py
"""
import json, math, os, sys, time, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, 'tool', 'osm_raw')
OUT = os.path.join(ROOT, 'assets', 'data', 'network.json')


def load(name):
    with open(os.path.join(RAW, name)) as f:
        return json.load(f)


def hav(a, b):
    R = 6371000.0
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * R * math.asin(math.sqrt(h))


def simplify(pts, tol=8.0):
    """Douglas-Peucker in metres (equirectangular approx)."""
    if len(pts) < 3:
        return pts
    lat0 = math.radians(pts[0][0])
    xy = [(p[1] * 111320 * math.cos(lat0), p[0] * 110540) for p in pts]

    def rec(i, j, keep):
        (x1, y1), (x2, y2) = xy[i], xy[j]
        dx, dy = x2 - x1, y2 - y1
        L = math.hypot(dx, dy) or 1e-9
        best, idx = 0, -1
        for k in range(i + 1, j):
            x0, y0 = xy[k]
            d = abs(dy * x0 - dx * y0 + x2 * y1 - y2 * x1) / L
            if d > best:
                best, idx = d, k
        if best > tol:
            rec(i, idx, keep)
            keep.add(idx)
            rec(idx, j, keep)

    keep = {0, len(pts) - 1}
    rec(0, len(pts) - 1, keep)
    return [pts[i] for i in sorted(keep)]


def r5(p):
    return [round(p[0], 5), round(p[1], 5)]


def stitch(ways):
    """Join OSM way geometries (ordered as in relation) into one polyline."""
    line = []
    for w in ways:
        g = [(p['lat'], p['lon']) for p in w.get('geometry', []) if p]
        if not g:
            continue
        if not line:
            line = g
            continue
        end = line[-1]
        if hav(end, g[0]) <= hav(end, g[-1]):
            seg = g
        else:
            seg = g[::-1]
        # first way may itself be reversed
        if len(line) == len(ways[0].get('geometry', [])) and hav(line[0], seg[0]) < hav(line[-1], seg[0]):
            line = line[::-1]
        line.extend(seg[1:] if hav(line[-1], seg[0]) < 5 else seg)
    return line


# ----------------------------------------------------------------------------- OSRM
_cache_path = os.path.join(RAW, 'osrm_cache.json')
_cache = json.load(open(_cache_path)) if os.path.exists(_cache_path) else {}


def osrm(points):
    key = ';'.join(f'{p[1]:.5f},{p[0]:.5f}' for p in points)
    if key in _cache:
        return _cache[key]
    url = f'https://router.project-osrm.org/route/v1/driving/{key}?overview=full&geometries=geojson'
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'PunekarPass-hackathon/0.1'})
        with urllib.request.urlopen(req, timeout=30) as r:
            d = json.load(r)
        coords = [[c[1], c[0]] for c in d['routes'][0]['geometry']['coordinates']]
        res = {'shape': [r5(p) for p in simplify(coords, 10)], 'distance': d['routes'][0]['distance']}
        time.sleep(1.1)
    except Exception as e:  # offline fallback: straight segments
        print('  OSRM failed, using straight line:', e, file=sys.stderr)
        res = {'shape': [r5(p) for p in points], 'distance': sum(hav(points[i], points[i + 1]) for i in range(len(points) - 1)) * 1.3}
    _cache[key] = res
    with open(_cache_path, 'w') as f:
        json.dump(_cache, f)
    return res


# ----------------------------------------------------------------------------- METRO
metro_nodes = [e for e in load('metro.json')['elements'] if e['type'] == 'node']
lines_raw = {r['id']: r for r in load('lines.json')['elements']}

LINE_DEFS = [
    dict(id='purple', rel=13917123, name='Purple Line', short='Line 1', color='#7B2D8E', operator='Maha Metro',
         names=['PCMC', 'Sant Tukaram Nagar', 'Nashik Phata', 'Kasarwadi', 'Phugewadi', 'Dapodi', 'Bopodi', 'Khadki',
                'Shivaji Nagar', 'District Court', 'Kasba Peth', 'Mahatma Phule Mandai', 'Swargate'],
         peak=7, off=10),
    dict(id='aqua', rel=13916710, name='Aqua Line', short='Line 2', color='#00A9CE', operator='Maha Metro',
         names=['Vanaz', 'Anand Nagar', 'Paud Phata', 'SNDT College', 'Garware College', 'Deccan Gymkhana',
                'Chhatrapati Sambhaji Udyan', 'PMC', 'District Court', 'Mangalwar Peth (RTO)', 'Pune Railway Station',
                'Ruby Hall Clinic', 'Bund Garden', 'Yerwada', 'Kalyani Nagar', 'Ramwadi'],
         peak=7, off=10),
    dict(id='pink', rel=21872220, name='Pink Line', short='Line 3', color='#F91C91', operator='Pune IT City Metro (Line 3)',
         names=['Maan', 'Maan MIDC Circle Phase 2', 'Maan Bus Depot', 'Hinjawadi Phase 2 Circle 2',
                'Hinjawadi Phase 2 Circle 1', 'Padmabhushan Chowk', 'Shivaji Maharaj Chowk Hinjawadi', 'Hinjawadi Phase 1',
                'Wakad Chowk', 'Mahalunge Sports Complex', 'Mitcon Balewadi', 'R K Laxman Museum Balewadi',
                'Balewadi High Street', 'Balewadi Phata', 'Aundh', 'Sakal Nagar', 'Savitribai Phule Pune University',
                'Agriculture College', 'District Court'],
         peak=8, off=12),
]
MR_OVERRIDE = {
    'Mangalwar Peth (RTO)': 'मंगळवार पेठ (आरटीओ)', 'Pune Railway Station': 'पुणे रेल्वे स्थानक', 'Khadki': 'खडकी',
    'PCMC': 'पिंपरी-चिंचवड मनपा', 'Mahatma Phule Mandai': 'महात्मा फुले मंडई', 'District Court': 'जिल्हा न्यायालय',
    'Kasba Peth': 'कसबा पेठ', 'Shivaji Nagar': 'शिवाजी नगर', 'PMC': 'पुणे मनपा', 'Anand Nagar': 'आनंदनगर',
    'Mahalunge Sports Complex': 'महाळुंगे क्रीडा संकुल', 'Shivaji Maharaj Chowk Hinjawadi': 'शिवाजी महाराज चौक हिंजवडी',
    'Savitribai Phule Pune University': 'सावित्रीबाई फुले पुणे विद्यापीठ',
}

stations, metro_lines = [], []
for L in LINE_DEFS:
    rel = lines_raw[L['rel']]
    stops = [m for m in rel['members'] if m['type'] == 'node' and m['role'].startswith('stop')]
    assert len(stops) == len(L['names']), (L['id'], len(stops), len(L['names']))
    ways = [m for m in rel['members'] if m['type'] == 'way' and m['role'] in ('', 'forward', 'backward')]
    shape = [r5(p) for p in simplify(stitch(ways), 6)]
    ids = []
    for i, (m, nm) in enumerate(zip(stops, L['names'])):
        p = (m['lat'], m['lon'])
        near = sorted((hav(p, (n['lat'], n['lon'])), n) for n in metro_nodes if n['tags'].get('name:mr'))
        mr = MR_OVERRIDE.get(nm) or (near[0][1]['tags']['name:mr'] if near and near[0][0] < 450 else nm)
        sid = f"{L['id'][:2].upper()}{i + 1:02d}"
        ids.append(sid)
        stations.append(dict(id=sid, name=nm, mr=mr, lat=round(p[0], 5), lng=round(p[1], 5), line=L['id']))
    metro_lines.append(dict(id=L['id'], name=L['name'], short=L['short'], color=L['color'], operator=L['operator'],
                            stations=ids, shape=shape, headwayPeak=L['peak'], headwayOff=L['off'],
                            firstTrain='06:00', lastTrain='23:00'))

st_by_name = {}
for s in stations:
    st_by_name.setdefault(s['name'], []).append(s['id'])
transfers = []
for nm, ids in st_by_name.items():
    for a in ids:
        for b in ids:
            if a < b:
                pink = a.startswith('PI') or b.startswith('PI')
                transfers.append(dict(a=a, b=b, minutes=7 if pink else 4,
                                      note='Skywalk to Pink Line concourse' if pink else 'Same station, change level'))

# ----------------------------------------------------------------------------- BUS (OSM real routes)
bus_el = load('busroutes.json')['elements']
node_tags = {e['id']: e.get('tags', {}) for e in bus_el if e['type'] == 'node'}
bus_rels = {e['id']: e for e in bus_el if e['type'] == 'relation'}

OSM_BUS = [  # rel id, route id, headway(min), first, last
    (20029594, '114', 20, '06:00', '22:30'),
    (2891803, '256', 25, '06:10', '22:00'),
    (9954855, '115', 30, '06:30', '21:30'),
    (9954856, '333', 30, '06:00', '22:00'),
    (20273378, '124', 20, '06:15', '22:15'),
    (21034964, '5', 10, '05:45', '23:00'),
    (21089355, '100C', 20, '06:00', '22:00'),
]

bus_routes = []


def add_route(rid, name, stops, shape, headway, first, last, source):
    bus_routes.append(dict(id=rid, name=name, from_=stops[0]['name'], to=stops[-1]['name'], stops=stops, shape=shape,
                           headway=headway, first=first, last=last, source=source))


for rel_id, rid, hw, first, last in OSM_BUS:
    rel = bus_rels[rel_id]
    st = []
    for m in rel['members']:
        if m['type'] == 'node' and (m['role'].startswith('platform') or m['role'].startswith('stop')):
            nm = node_tags.get(m['ref'], {}).get('name')
            if not nm:
                continue
            p = (m['lat'], m['lon'])
            if st and (st[-1]['name'] == nm or hav(p, (st[-1]['lat'], st[-1]['lng'])) < 60):
                continue
            st.append(dict(name=nm.strip(), mr=node_tags.get(m['ref'], {}).get('name:mr'), lat=round(p[0], 5), lng=round(p[1], 5)))
    ways = [m for m in rel['members'] if m['type'] == 'way' and m['role'] in ('', 'forward', 'backward')]
    shape = [r5(p) for p in simplify(stitch(ways), 10)] if ways else [[s['lat'], s['lng']] for s in st]
    nm = rel['tags'].get('name', '').split(':', 1)[-1].strip().replace('=>', '→')
    add_route(rid, nm, st, shape, hw, first, last, 'OpenStreetMap')

# ----------------------------------------------------------------------------- BUS (demo routes, east Pune)
east = load('east.json')['elements']
east_stop = {}
for e in east:
    t = e.get('tags', {})
    if t.get('highway') == 'bus_stop' and t.get('name'):
        east_stop.setdefault(t['name'], (e['lat'], e['lon']))


def S(name, lat=None, lng=None, osm_name=None):
    if osm_name and osm_name in east_stop:
        lat, lng = east_stop[osm_name]
    return dict(name=name, mr=None, lat=round(lat, 5), lng=round(lng, 5))


DEMO_BUS = [
    ('148', 15, '06:00', '22:30', [
        S('Pune Station', 18.52905, 73.87452), S('Ruby Hall Clinic', 18.53320, 73.87800),
        S('Bund Garden', 18.53980, 73.88290), S('Shastri Nagar (Nagar Road)', 18.5480, 73.8930, 'Shastri Nagar Nagar Road'),
        S('Ramwadi Jakat Naka', 18.5577, 73.9080, 'Ramwadi Jakat Naka'), S('Wadgaon Sheri Phata', 18.5600, 73.9200, 'Wadgaon Sheri Phata Bus Stop'),
        S('Kharadi Bypass', 18.56240, 73.93780), S('Kharadi Gaon', 18.55080, 73.93800), S('EON IT Park', 18.55030, 73.95000)]),
    ('167', 20, '06:15', '22:00', [
        S('Ramwadi Jakat Naka', 18.5577, 73.9080, 'Ramwadi Jakat Naka'), S('Wadgaon Sheri Phata', 18.5600, 73.9200, 'Wadgaon Sheri Phata Bus Stop'),
        S('Kharadi Bypass', 18.56240, 73.93780), S('Mundhwa Chowk', 18.53300, 73.93250),
        S('Magarpatta City Main Gate', 18.51469, 73.93216), S('Hadapsar Gadital', 18.50035, 73.93927)]),
    ('160', 12, '05:45', '23:00', [
        S('Swargate', 18.50180, 73.86360), S('Seven Loves Chowk', 18.50146, 73.86962), S('Pune Cantonment', 18.50276, 73.87837),
        S('Race Course', 18.50646, 73.88939), S('Fatima Nagar', 18.50655, 73.90053), S('Ramtekadi', 18.50631, 73.91163),
        S('Hadapsar', 18.50367, 73.92277), S('Hadapsar Gadital', 18.50035, 73.93927)]),
    ('187', 20, '06:00', '22:00', [
        S('Pune Station', 18.52905, 73.87452), S('Yerwada', 18.54900, 73.88850),
        S('Gunjan Corner', 18.5520, 73.8960, 'Gunjan Corner Bus Stop'), S('Kalyani Nagar', 18.54700, 73.90200),
        S('Ramwadi Gaon', 18.5570, 73.9120, 'Ramwadi Gaon'), S('Wadgaon Sheri Last Stop', 18.5520, 73.9250, 'Wadgaon Sheri Last Stop')]),
]
for rid, hw, first, last, st in DEMO_BUS:
    g = osrm([(s['lat'], s['lng']) for s in st])
    add_route(rid, f"{st[0]['name']} → {st[-1]['name']}", st, g['shape'], hw, first, last, 'Demo (pending PMPML feed)')

for r in bus_routes:  # JSON key fix
    r['from'] = r.pop('from_')

# ----------------------------------------------------------------------------- SHARED AUTO HUBS
def st_id(name, line):
    return next(s['id'] for s in stations if s['name'] == name and s['line'] == line)


def D(name, lat, lng):
    return dict(name=name, lat=lat, lng=lng)


HUBS = [
    dict(id='hinjewadi', name='Hinjewadi Phase 1 Metro', corridor='Hinjewadi', station=st_id('Hinjawadi Phase 1', 'pink'), routes=[
        dict(id='HJ1', name='Rajiv Gandhi Infotech Park Loop', fare=25, drops=[
            D('Infosys Phase 1 Gate', 18.58781, 73.73508), D('Persistent Systems', 18.58201, 73.73560),
            D('Blue Ridge SEZ', 18.57761, 73.73876), D('Rajiv Gandhi Infotech Park', 18.58106, 73.74078)]),
        dict(id='HJ2', name='Phase 2 Offices', fare=30, drops=[
            D('Wipro Circle', 18.59693, 73.71866), D('Infosys Phase 2', 18.59743, 73.71128)])]),
    dict(id='baner', name='Balewadi High Street Metro', corridor='Baner–Balewadi', station=st_id('Balewadi High Street', 'pink'), routes=[
        dict(id='BB1', name='Balewadi Business District', fare=20, drops=[
            D('Amar Tech Park', 18.57611, 73.76517), D('Balewadi High Street (offices)', 18.57222, 73.77484)]),
        dict(id='BB2', name='Baner Road Offices', fare=25, drops=[
            D('Baner Gaon', 18.55920, 73.79060), D('Baner Pashan Link Road', 18.55496, 73.79767)])]),
    dict(id='kalyaninagar', name='Kalyani Nagar Metro', corridor='Yerawada–Kalyani Nagar', station=st_id('Kalyani Nagar', 'aqua'), routes=[
        dict(id='KN1', name='Yerawada IT Belt', fare=25, drops=[
            D('Business Bay', 18.55130, 73.89043), D('Commerzone Yerawada', 18.56163, 73.88393)]),
        dict(id='KN2', name='Viman Nagar Offices', fare=25, drops=[
            D('Weikfield IT Park', 18.56003, 73.91101), D('Panchshil Business Park', 18.56433, 73.91605),
            D('Phoenix Marketcity', 18.56204, 73.91666)])]),
    dict(id='kharadi', name='Ramwadi Metro (Kharadi hub)', corridor='Kharadi', station=st_id('Ramwadi', 'aqua'), routes=[
        dict(id='KH1', name='Kharadi IT Corridor', fare=35, drops=[
            D('Kharadi Bypass', 18.56240, 73.93780), D('Panchshil Towers, Kharadi', 18.55800, 73.94550),
            D('World Trade Center Pune', 18.55293, 73.94932), D('EON Free Zone', 18.55141, 73.95085)]),
        dict(id='KH2', name='Viman Nagar Link', fare=20, drops=[
            D('Weikfield IT Park', 18.56003, 73.91101), D('Phoenix Marketcity', 18.56204, 73.91666)])]),
    dict(id='hadapsar', name='Hadapsar Gadital PMPML Hub', corridor='Hadapsar', station=None,
         lat=18.50035, lng=73.93927, routes=[
        dict(id='HD1', name='Magarpatta Cybercity', fare=20, drops=[
            D('Magarpatta City Main Gate', 18.51469, 73.93216), D('Seasons Mall', 18.51926, 73.93127)]),
        dict(id='HD2', name='Amanora Offices', fare=25, drops=[
            D('Amanora Mall', 18.51864, 73.93523), D('Amanora Future Towers', 18.51693, 73.94687)])]),
]
st_lookup = {s['id']: s for s in stations}
for h in HUBS:
    if h['station']:
        s = st_lookup[h['station']]
        h['lat'], h['lng'] = s['lat'], s['lng']
    for r in h['routes']:
        g = osrm([(h['lat'], h['lng'])] + [(d['lat'], d['lng']) for d in r['drops']])
        r['shape'] = g['shape']
        r['distanceM'] = round(g['distance'])

# ----------------------------------------------------------------------------- PLACES
PLACES = [
    ('Panchshil Towers, Kharadi', 18.55800, 73.94550, 'residential', ['panchshil towers', 'panchsheel towers', 'पंचशील टॉवर्स']),
    ('EON IT Park, Kharadi', 18.55141, 73.95085, 'office', ['eon free zone', 'eon', 'इऑन']),
    ('World Trade Center, Kharadi', 18.55293, 73.94932, 'office', ['wtc', 'world trade center']),
    ('Phoenix Marketcity, Viman Nagar', 18.56204, 73.91666, 'mall', ['phoenix mall', 'phoenix', 'फिनिक्स']),
    ('Panchshil Business Park, Viman Nagar', 18.56433, 73.91605, 'office', []),
    ('Weikfield IT Park', 18.56003, 73.91101, 'office', []),
    ('Commerzone, Yerawada', 18.56163, 73.88393, 'office', ['commerzone']),
    ('Business Bay, Yerawada', 18.55130, 73.89043, 'office', []),
    ('Magarpatta City', 18.51469, 73.93216, 'office', ['magarpatta', 'मगरपट्टा']),
    ('Seasons Mall, Magarpatta', 18.51926, 73.93127, 'mall', []),
    ('Amanora Mall, Hadapsar', 18.51864, 73.93523, 'mall', ['amanora']),
    ('Hadapsar Gadital Bus Stand', 18.50035, 73.93927, 'transit', ['hadapsar', 'हडपसर']),
    ('Infosys Phase 1, Hinjewadi', 18.58781, 73.73508, 'office', ['infosys']),
    ('Infosys Phase 2, Hinjewadi', 18.59743, 73.71128, 'office', []),
    ('Wipro Hinjewadi Phase 2', 18.59972, 73.71829, 'office', ['wipro']),
    ('Persistent Systems, Hinjewadi', 18.58201, 73.73560, 'office', ['persistent']),
    ('Blue Ridge SEZ, Hinjewadi', 18.57761, 73.73876, 'office', ['blue ridge']),
    ('Rajiv Gandhi Infotech Park', 18.58106, 73.74078, 'office', ['hinjewadi it park', 'hinjawadi', 'हिंजवडी']),
    ('TCS Sahyadri Park, Hinjewadi Phase 3', 18.58125, 73.68443, 'office', ['tcs']),
    ('Embassy Quadron (Cognizant), Hinjewadi', 18.58717, 73.69646, 'office', ['cognizant', 'quadron']),
    ('Amar Tech Park, Balewadi', 18.57611, 73.76517, 'office', []),
    ('Balewadi High Street', 18.57222, 73.77484, 'leisure', ['high street']),
    ('Pune Railway Station', 18.52905, 73.87452, 'transit', ['pune station', 'railway station', 'पुणे स्टेशन']),
    ('Swargate Bus Stand', 18.50180, 73.86360, 'transit', ['swargate', 'स्वारगेट']),
    ('Shaniwar Wada', 18.51953, 73.85529, 'landmark', ['shaniwarwada', 'शनिवारवाडा']),
    ('Dagdusheth Halwai Ganpati Temple', 18.51642, 73.85606, 'landmark', ['dagdusheth', 'दगडूशेठ']),
    ('FC Road (Fergusson College Road)', 18.52360, 73.84100, 'leisure', ['fc road', 'fergusson college']),
    ('Koregaon Park', 18.53620, 73.89400, 'leisure', ['kp', 'koregaon park']),
    ('Aga Khan Palace', 18.55240, 73.90150, 'landmark', ['aga khan']),
    ('Pune Airport', 18.57930, 73.90890, 'transit', ['airport', 'लोहगाव']),
    ('Savitribai Phule Pune University', 18.54235, 73.82717, 'education', ['pune university', 'sppu']),
    ('Kalyani Nagar', 18.54700, 73.90200, 'area', []),
    ('Viman Nagar', 18.56750, 73.91420, 'area', []),
    ('Kothrud', 18.50740, 73.80770, 'area', ['कोथरूड']),
    ('Aundh', 18.55900, 73.80750, 'area', ['औंध']),
    ('Wakad', 18.59900, 73.76000, 'area', ['वाकड']),
    ('Baner', 18.55920, 73.78680, 'area', ['बाणेर']),
    ('Balewadi Phata, Baner', 18.56180, 73.77760, 'area', ['balewadi phata', 'बालेवाडी फाटा']),
    ('Deccan Gymkhana', 18.51645, 73.84445, 'area', ['deccan']),
    ('Pimpri-Chinchwad (PCMC)', 18.62932, 73.80329, 'area', ['pcmc', 'pimpri']),
    ('Bund Garden', 18.54060, 73.88340, 'leisure', []),
]
places = [dict(name=n, lat=a, lng=b, type=t, aliases=al) for n, a, b, t, al in PLACES]

# ----------------------------------------------------------------------------- SHOPS
# In-station kiosks: illustrative demo listings (Maha Metro tenant data would replace these).
IN_STATION = {
    'District Court': [('Kaapi Katta', 'coffee', 'Concourse L1, near Gate B', 4.5, 6), ('Chai Sutta Junction', 'coffee', 'Pink Line skywalk', 4.2, 4),
                       ('Bhet Gift Studio', 'gift', 'Concourse L1, Gate A', 4.4, 10), ('Puneri Misal Express', 'food', 'Concourse L1', 4.6, 12),
                       ('Pustak Kiosk', 'books', 'Interchange corridor', 4.1, 5)],
    'Balewadi High Street': [('Brew Station', 'coffee', 'Concourse, Exit 1', 4.4, 6), ('The Gift Box', 'gift', 'Exit 2', 4.3, 10)],
    'Balewadi Phata': [('Amruttulya Express', 'coffee', 'Exit 1 (Baner side)', 4.3, 4)],
    'Shivaji Nagar': [('Metro Cafe', 'coffee', 'Concourse', 4.0, 6), ('Gift Galli', 'gift', 'Exit to Shivajinagar ST', 4.2, 10)],
    'Pune Railway Station': [('Station Roast', 'coffee', 'Concourse, Exit A', 4.1, 6), ('Pune Souvenirs', 'gift', 'Exit B', 4.0, 10),
                             ('Vada Pav Junction', 'food', 'Exit A', 4.5, 8)],
    'Ramwadi': [('Nagar Road Brews', 'coffee', 'Concourse', 4.2, 6), ('Kharadi Gifts & Flowers', 'gift', 'Exit 2', 4.1, 10)],
    'Kalyani Nagar': [('KN Coffee Co.', 'coffee', 'Exit 1', 4.4, 6)],
    'Swargate': [('Swargate Chai Point', 'coffee', 'Concourse', 4.0, 4), ('Mandai Gift House', 'gift', 'Exit to ST stand', 4.2, 10)],
    'Hinjawadi Phase 1': [('Infotech Coffee Bar', 'coffee', 'Concourse', 4.3, 6), ('Desk Gifts', 'gift', 'Exit 2', 4.0, 10)],
    'Savitribai Phule Pune University': [('Campus Kaapi', 'coffee', 'Exit 1', 4.4, 5), ('Book Nook', 'books', 'Concourse', 4.5, 8)],
    'Deccan Gymkhana': [('Deccan Filter Coffee', 'coffee', 'Exit 1', 4.6, 5)],
    'PCMC': [('PCMC Express Cafe', 'coffee', 'Concourse', 4.0, 5)],
    'Yerwada': [('Bund Brew', 'coffee', 'Concourse', 4.1, 5)],
}
shops = []
for s in stations:
    for nm, cat, loc, rating, mins in IN_STATION.get(s['name'], []):
        if any(x['name'] == nm and x['stationName'] == s['name'] for x in shops):
            continue
        shops.append(dict(name=nm, category=cat, stationId=s['id'], stationName=s['name'], location=loc, rating=rating,
                          serviceMin=mins, inStation=True, lat=s['lat'], lng=s['lng']))

CAT = {'cafe': 'coffee', 'restaurant': 'food', 'fast_food': 'food', 'ice_cream': 'food', 'bakery': 'food', 'gift': 'gift',
       'confectionery': 'gift', 'chocolate': 'gift', 'florist': 'gift', 'books': 'books'}
seen = set()
for e in load('pois.json')['elements']:
    t = e['tags']
    cat = CAT.get(t.get('amenity') or t.get('shop'))
    if not cat or (t['name'], round(e['lat'], 3)) in seen:
        continue
    seen.add((t['name'], round(e['lat'], 3)))
    shops.append(dict(name=t['name'], category=cat, stationId=None, stationName=None, location=t.get('addr:street') or '',
                      rating=None, serviceMin=8 if cat == 'coffee' else 12, inStation=False, lat=round(e['lat'], 5),
                      lng=round(e['lon'], 5), cuisine=t.get('cuisine')))

# ----------------------------------------------------------------------------- AI-DETECTED SERVICE CHANGES (simulated output)
r114 = next(r for r in bus_routes if r['id'] == '114')
skip_stop = r114['stops'][len(r114['stops']) // 3]['name']
r256 = next(r for r in bus_routes if r['id'] == '256')
skip_256 = r256['stops'][len(r256['stops']) // 2]['name']
alerts = [
    dict(id='A1', type='stop_not_served', routeId='114', stopName=skip_stop, since='2026-12-01', confidence=0.94,
         evidence='46 crew-tracked trips over 5 days: 0 halts here (was 91% before 1 Dec) + 7 commuter reports',
         title=f'Route 114 is no longer stopping at {skip_stop}',
         advice='Board at the next stop instead. Trip plans already avoid this stop.'),
    dict(id='A2', type='frequency_change', routeId='148', from_=15, to=30, since='2026-12-02', confidence=0.89,
         evidence='Observed headway median 31 min across 38 trips (published: 15 min)',
         title='Route 148 frequency reduced: every 15 → 30 min',
         advice='Expect longer waits on Nagar Road. Shared auto from Ramwadi Metro is usually faster to Kharadi.'),
    dict(id='A3', type='stop_not_served', routeId='256', stopName=skip_256, since='2026-11-28', confidence=0.81,
         evidence='Buses pass without dwelling on 22 of 24 tracked trips',
         title=f'Route 256 skipping {skip_256}', advice='Use the previous or next stop.'),
    dict(id='A4', type='diversion', routeId='167', since='2026-12-03', confidence=0.77, delayMin=8,
         evidence='GPS traces deviate from Kharadi Bypass for 1.2 km on 15 trips (metro construction)',
         title='Route 167 diverted near Kharadi Bypass (+8 min)', advice='Allow extra time.'),
]
for a in alerts:
    if 'from_' in a:
        a['from'] = a.pop('from_')

net = dict(
    generated=time.strftime('%Y-%m-%d'),
    attribution='Map data © OpenStreetMap contributors (ODbL). Demo listings & schedules are illustrative.',
    stations=stations, metroLines=metro_lines, transfers=transfers, busRoutes=bus_routes, autoHubs=HUBS,
    places=places, shops=shops, alerts=alerts,
)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, 'w') as f:
    json.dump(net, f, ensure_ascii=False, separators=(',', ':'))
print(f'wrote {OUT}: {os.path.getsize(OUT) // 1024} KB | stations {len(stations)} | bus routes {len(bus_routes)} | '
      f'hubs {len(HUBS)} | places {len(places)} | shops {len(shops)} | alerts {len(alerts)}')
for r in bus_routes:
    print(f"  bus {r['id']:5} {len(r['stops']):2} stops  shape {len(r['shape']):4} pts  {r['name'][:60]}")
for L in metro_lines:
    print(f"  metro {L['id']:6} {len(L['stations'])} stations, shape {len(L['shape'])} pts")
