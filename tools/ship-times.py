"""Work out ShipTimes.lua from the game's own path data (the TaxiPathNode table).

A boat or zeppelin runs a fixed loop: along its path at 30 yards a second, speeding up and braking at 1 yard/s2 at
each dock, and waiting there. The path is cut into legs where the ship changes maps, and it crosses those at full
speed. The game times every stretch in
whole milliseconds, so a loop is a whole number of them. The ship's place in it is the server's clock in milliseconds
(32 bits, so it starts over every 49.7 days) modulo the length of the loop. Being off by one millisecond adds up to
17 seconds by the end of the 49.7 days, so this has to be exact. Checked: the eight classic routes with known loop
lengths come out right to the millisecond, and departures timed in game on two routes fit within about a second.

Export TaxiPathNode as CSV for each game version (any DB2 browser), then:
    py -3 tools\\ship-times.py 16001=live.csv [16002=next.csv ...]     (writes ShipTimes.lua)
The first file gives every route; each later one adds only the routes it changed.
Dev tool only: not packaged with the addon (.pkgmeta ignores tools/).
"""
import csv, math, os, sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'ShipTimes.lua')
SPEED, ACCEL = 30.0, 1.0
STEPS = 100  # straight pieces per stretch of curve when measuring it (90 to 400 give the same loops; 1000 is too fine)
# path ID -> name of the route, kind, and its docks in the order the path visits them: (name, area ID)
ROUTES = {
    292: ('menethil-theramore', 'Boat', [('Menethil Harbor', 150), ('Theramore Isle', 513)]),
    11167: ('menethil-auberdine', 'Boat', [('Menethil Harbor', 150), ('Southshore', 271), ('Auberdine', 442)]),
    293: ('ruttheran-auberdine', 'Boat', [("Rut'theran Village", 702), ('Auberdine', 442)]),
    11616: ('stormwind-auberdine', 'Boat', [('Auberdine', 442), ('Stormwind Harbor', 17203)]),
    303: ('feathermoon', 'Boat', [('Feathermoon Stronghold', 1116), ('The Forgotten Coast', 1108)]),
    241: ('ratchet-bootybay', 'Boat', [('Ratchet', 392), ('Booty Bay', 35)]),
    11391: ('steamwheedle-powderfuse', 'Boat', [('Steamwheedle Port', 977), ('Powderfuse Port', 16727)]),
    302: ('orgrimmar-undercity', 'Zeppelin', [('Orgrimmar', 1637), ('Undercity', 1497)]),
    285: ('gromgol-orgrimmar', 'Zeppelin', [("Grom'gol Base Camp", 117), ('Orgrimmar', 1637)]),
    301: ('gromgol-undercity', 'Zeppelin', [("Grom'gol Base Camp", 117), ('Undercity', 1497)]),
    11457: ('mulgore-zephras', 'Zeppelin', [('Skywatcher Plateau', 17045), ('Zephras Isle', 16593)]),
    11398: ('dalaran-zephras', 'Zeppelin', [('Dalaran', 279), ('Zephras Isle', 16593)]),
}


def load(name):
    paths = {}
    with open(name, encoding='utf-8-sig', newline='') as f:
        for r in csv.DictReader(f):
            if int(r['PathID']) in ROUTES:
                paths.setdefault(int(r['PathID']), []).append((int(r['NodeIndex']), tuple(float(r['Loc_%d' % i]) for i in range(3)),
                                                               int(r['ContinentID']), int(r['Flags']), int(r['Delay'])))
    for nodes in paths.values():
        nodes.sort()
    return paths


def curve(q):
    """Length of the Catmull-Rom curve from q[1] to q[2]."""
    length, prev = 0.0, q[1]
    for k in range(1, STEPS + 1):
        t = k / STEPS
        at = tuple(.5 * (2*b + (c - a)*t + (2*a - 5*b + 4*c - d)*t*t + (3*b - a - 3*c + d)*t**3) for a, b, c, d in zip(*q))
        length += math.dist(prev, at)
        prev = at
    return length


def stretch(x, from_dock, to_dock):
    """Milliseconds over x yards, from standstill and/or to standstill."""
    def ramp(d):  # one end at a dock
        full = SPEED * SPEED / ACCEL / 2  # yards to get up to speed
        return math.sqrt(2 * d / ACCEL) if d <= full else SPEED / ACCEL + (d - full) / SPEED
    t = 2 * ramp(x / 2) if from_dock and to_dock else ramp(x) if from_dock or to_dock else x / SPEED
    return int(t * 1000 + 0.5)


def loop(nodes):
    """(length of the loop, [(arrives, node)]) in seconds."""
    legs, leg = [], []
    for i, n in enumerate(nodes):
        leg.append(n)
        jump = bool(n[3] & 1)  # jumps to the next point (on another map it always does)
        if i + 1 == len(nodes) or jump or nodes[i + 1][2] != n[2]:
            if jump and i + 1 < len(nodes):
                leg.append(n)  # it's sailed to: the first and last point of a leg only shape the curve
            legs.append(leg)
            leg = []
    ms, out = 0, []
    for leg in legs:
        if len(leg) < 4:
            continue
        p, dist, since, docked = [n[1] for n in leg], 0.0, 0.0, False
        for i in range(1, len(leg) - 1):
            if i > 1:
                dist += curve(p[i - 2:i + 2])
            if leg[i][3] & 2:
                ms += stretch(dist - since, docked, True)
                out.append([ms / 1000, leg[i]])
                ms += leg[i][4] * 1000
                since, docked = dist, True
        ms += stretch(dist - since, docked, False)
    # a dock the loop starts and ends at is one stop
    if len(out) > 1 and out[0][0] < 0.01 and math.dist(out[0][1][1], out[-1][1][1]) < 1:
        last = out.pop()
        n = out[0][1]
        out[0] = [last[0], n[:4] + (n[4] + last[1][4],)]
    return ms / 1000, out


def main():
    files = [a.split('=', 1) for a in sys.argv[1:]]
    if not files or any(len(f) != 2 for f in files):
        sys.exit(__doc__)
    lines, first = [], None
    for version, name in files:
        paths = load(name)
        for path, (key, kind, docks) in ROUTES.items():
            nodes = paths[path]
            if first and first[path] == nodes:
                continue
            period, stops = loop(nodes)
            assert len(stops) == len(docks), key
            lines.append('    { id = "%s", since = %s, kind = "%s", period = %.3f, stops = {' % (key, version, kind, period))
            for (t, n), (dock, area) in zip(stops, docks):
                lines.append('        { map = %d, x = %.1f, y = %.1f, arrive = %.3f, stay = %d, area = %d, name = "%s" },'
                             % (n[2], n[1][0], n[1][1], t, n[4], area, dock))
            lines.append('    } },')
        first = first or paths
    text = ('-- Boats and zeppelins of WoW Forever: made by tools/ship-times.py from the game\'s path data, don\'t edit by hand.\n'
            '-- period = seconds for one loop; per dock where the ship stops (world map and yards), when in the loop it arrives and how\n'
            '-- long it stays, and the place\'s area ID (its name in the game\'s language). since = the game version it\'s for: a later\n'
            '-- entry with the same id replaces the earlier one from that version on.\n'
            'SimpleSessionTrackerShips = {\n' + '\n'.join(lines) + '\n}\n')
    with open(OUT, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    print('wrote', len(lines), 'lines')


main()
