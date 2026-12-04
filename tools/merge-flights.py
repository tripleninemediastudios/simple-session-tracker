"""Merge your own timed flights into FlightTimes.lua.

Reads the flight log from your SimpleSessionTracker SavedVariables (written in game when you land; it never
leaves your PC), then:
  - adds routes FlightTimes.lua doesn't have yet
  - replaces a built-in time with your measured one when they differ
Times in the log are at normal flight speed: SST undoes the Frequent Flier speed-up before logging, so the
list stays right for everyone. Older short-name times (saved before the log) are only used where a built-in time
shows their speed, and Frequent Flier ones are slowed back to normal.
Run it with WoW closed or after a /reload (SavedVariables are written on logout and /reload):
    py -3 tools\\merge-flights.py            (shows what would change)
    py -3 tools\\merge-flights.py --write    (changes FlightTimes.lua)
Dev tool only: not packaged with the addon (.pkgmeta ignores tools/).
"""
import glob, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
FT = os.path.join(HERE, '..', 'FlightTimes.lua')
WTF = r'C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account'


def lua_table(text, key):
    """the body of ["key"] = { ... } (one level, string keys, number values)"""
    m = re.search(r'\["%s"\]\s*=\s*\{' % re.escape(key), text)
    if not m:
        return {}
    depth, i = 1, m.end()
    while depth:
        depth += {'{': 1, '}': -1}.get(text[i], 0)
        i += 1
    body = text[m.end():i - 1]
    return {k.replace('\\"', '"'): int(round(float(v))) for k, v in re.findall(r'\["((?:[^"\\]|\\.)*)"\]\s*=\s*([\d.]+)', body)}


def parse(text):
    out = {}
    for fac in re.findall(r'^    \["(\w+)"\] = \{', text, re.M):
        b = text[text.index('    ["%s"] = {' % fac):]
        b = b[:b.index('\n    },')]
        out[fac] = {k: int(v) for k, v in re.findall(r'\["([^"]*)"\] = (\d+),', b)}
    return out


def block(name, data):
    lines = [name + ' = {']
    for fac in sorted(data):
        lines.append('    ["%s"] = {' % fac)
        for k in sorted(data[fac]):
            lines.append('        ["%s"] = %d,' % (k, data[fac][k]))
        lines.append('    },')
    lines.append('}')
    return '\n'.join(lines)


def read_ft():
    """the file: comment head, the flight times, then the estimates section (with its own comment lines)"""
    s = open(FT, encoding='utf8').read()
    i = s.index('SimpleSessionTrackerFlightTimes')
    main_end = s.index('\n}\n', i) + 3
    e = s.find('SimpleSessionTrackerFlightEstimates')
    if e < 0:
        return s[:i], parse(s[i:main_end]), '', {}
    return s[:i], parse(s[i:main_end]), s[main_end:e], parse(s[e:])


def write_ft(head, data, mid, est):
    # a route you've timed is no longer an estimate
    for fac in est:
        for k in list(est[fac]):
            if k in data.get(fac, {}):
                del est[fac][k]
    text = head + block('SimpleSessionTrackerFlightTimes', data) + '\n'
    if est:
        text += mid + block('SimpleSessionTrackerFlightEstimates', est) + '\n'
    open(FT, 'w', encoding='utf8', newline='\n').write(text)


def main():
    write = '--write' in sys.argv
    head, data, mid, est = read_ft()
    # short name ("Aerie Peak") -> full names per faction, from the names already in the file
    full = {}
    for fac, routes in data.items():
        for r in routes:
            for n in r.split(' > '):
                full.setdefault(fac, {}).setdefault(n.split(',')[0].strip(), set()).add(n)
    mine = {}  # (fac, full route) -> seconds
    for sv in glob.glob(os.path.join(WTF, '*', 'SavedVariables', 'SimpleSessionTracker.lua')):
        text = open(sv, encoding='utf8', errors='replace').read()
        for k, v in lua_table(text, 'flightLog').items():
            fac, _, route = k.partition('|')
            if fac in data and ' > ' in route:
                mine[(fac, route)] = v
        # older saved times: short names, no faction; use them only where the names match one route exactly
        for k, v in lua_table(text, 'flights').items():
            a, _, c = k.partition(' > ')
            hits = []
            for fac in data:
                fa, fc = full.get(fac, {}).get(a, set()), full.get(fac, {}).get(c, set())
                if len(fa) == 1 and len(fc) == 1:
                    hits.append((fac, next(iter(fa)) + ' > ' + next(iter(fc))))
            # shared flight masters (Gadgetzan, Ratchet...) exist for both factions, but each faction flies its own
            # path: give the time only to the faction whose built-in time it's closest to
            if len(hits) > 1:
                known = [h for h in hits if h[1] in data[h[0]]]
                hits = [min(known, key=lambda h: abs(data[h[0]][h[1]] - v))] if known else []
            for h in hits:
                if h in mine:
                    continue
                # these older times may be at Frequent Flier speed (20% faster), and nothing says which:
                # only use one if a built-in time shows its speed. About 0.83 of it: perk, so slow it back down.
                built = data[h[0]].get(h[1])
                if not built:
                    continue
                r = v / built
                if 0.77 < r < 0.90:
                    v = round(v * 1.2)
                elif not 0.90 <= r <= 1.15:
                    continue
                mine[h] = v
    added = changed = same = 0
    for (fac, route), v in sorted(mine.items()):
        old = data[fac].get(route)
        if old is None:
            added += 1
            print('  + %-8s %-70s %ds' % (fac, route, v))
        elif old != v:
            changed += 1
            print('  ~ %-8s %-70s %ds -> %ds' % (fac, route, old, v))
        else:
            same += 1
        data[fac][route] = v
    print('your flights: %d  (new %d, changed %d, same %d)' % (len(mine), added, changed, same))
    if write and (added or changed):
        write_ft(head, data, mid, est)
        print('FlightTimes.lua updated.')
    elif added or changed:
        print('Run again with --write to update FlightTimes.lua.')


main()
