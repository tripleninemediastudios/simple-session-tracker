"""Work out ShipTimes.lua from the game's own path data (the TaxiPathNode table).

A boat or zeppelin runs a fixed loop: along its path at 30 yards a second, speeding up and braking at 1 yard/s2 at
each dock, and waiting there. Its place in the loop is the server's clock in milliseconds (32 bits, so it starts
over every 49.7 days) modulo the length of the loop. A thousandth of a second in that length adds up to about 10
seconds by the end of the 49.7 days, so in game these times are estimates until you have ridden the boat once.

Export TaxiPathNode as CSV for each game version (any DB2 browser), then:
    py -3 tools\\ship-times.py 16001=live.csv [16002=next.csv ...]     (writes ShipTimes.lua)
The first file gives every route; each later one adds only the routes it changed.
Dev tool only: not packaged with the addon (.pkgmeta ignores tools/).
"""
import csv, math, os, sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'ShipTimes.lua')
SPEED, ACCEL = 30.0, 1.0
# (route, game version) -> loop length measured in game: how far off a ride was, spread over the loops since the clock
# last started over. The worked-out length can be a few thousandths of a second too long, 30 seconds after five weeks.
MEASURED = {
    ('menethil-theramore', '16001'): 329.31491,
    ('stormwind-auberdine', '16001'): 247.06851,
}
STEPS = 1000  # pieces per stretch of curve when measuring it
# path ID -> name of the route, kind, and its docks in the order the path visits them: (name, area ID)
ROUTES = {
    292: ('menethil-theramore', 'Boat', [('Menethil Harbor', 150), ('Theramore Isle', 513)]),
    11167: ('menethil-auberdine', 'Boat', [('Menethil Harbor', 150), ('Southshore', 271), ('Auberdine', 442)]),
    293: ('ruttheran-auberdine', 'Boat', [("Rut'theran Village", 702), ('Auberdine', 442)]),
    11616: ('stormwind-auberdine', 'Boat', [('Auberdine', 442), ('Stormwind Harbor', 17203)]),
    303: ('feathermoon', 'Boat', [('The Forgotten Coast', 1108), ('Feathermoon Stronghold', 1116)]),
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


def crossing(x):
    """Dock to dock over x yards: the time it takes, and when it has gone d yards."""
    ramp = min(SPEED * SPEED / ACCEL / 2, x / 2)  # yards to speed up; a short crossing never reaches full speed
    total = 2 * math.sqrt(2 * ramp / ACCEL) + (x - 2 * ramp) / SPEED

    def at(d):
        if d <= ramp:
            return math.sqrt(2 * d / ACCEL)
        if x - d <= ramp:
            return total - math.sqrt(2 * (x - d) / ACCEL)
        return math.sqrt(2 * ramp / ACCEL) + (d - ramp) / SPEED
    return total, at


def loop(nodes):
    """(length of the loop, [(arrives, node)]) in seconds."""
    legs, leg = [], []
    for i, n in enumerate(nodes):
        leg.append(n)
        jump = bool(n[3] & 1)  # jumps to the next point (on another map it always does)
        if i + 1 == len(nodes) or jump or nodes[i + 1][2] != n[2]:
            legs.append((leg, jump and i + 1 < len(nodes)))
            leg = []
    dist, stops = 0.0, []
    for leg, jump in legs:
        if len(leg) < 3:
            continue
        p = [n[1] for n in leg]  # the first and last point only shape the curve; before a jump the last one is sailed to
        run = leg[1:] if jump else leg[1:-1]
        if jump:
            p.append(p[-1])
        for i, n in enumerate(run):
            if i:
                dist += curve(p[i - 1:i + 3])
            if n[3] & 2:
                stops.append((dist, n))
    # the loop starts partway along the crossing from the last dock to the first
    before = dist - stops[-1][0]
    total, at = crossing(before + stops[0][0])
    t, out = total - at(before), []
    for i, (d, n) in enumerate(stops):
        out.append([t, n])
        t += n[4]
        if i + 1 < len(stops):
            t += crossing(stops[i + 1][0] - d)[0]
    t += at(before)
    # a dock the loop starts and ends at is one stop
    if len(out) > 1 and out[0][0] < 0.01 and math.dist(out[0][1][1], out[-1][1][1]) < 1:
        last = out.pop()
        n = out[0][1]
        out[0] = [last[0], n[:4] + (n[4] + last[1][4],)]
    return t, out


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
            real = MEASURED.get((key, version), period)
            assert abs(real - period) < 0.01, key
            period = real
            assert len(stops) == len(docks), key
            lines.append('    { id = "%s", since = %s, kind = "%s", period = %.5f, stops = {' % (key, version, kind, period))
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
