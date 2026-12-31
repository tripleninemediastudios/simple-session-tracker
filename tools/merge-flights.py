"""Merge your own timed flights into FlightTimes.lua.

Reads the flight log from your SimpleSessionTracker SavedVariables (written in game when you land; it never
leaves your PC), then:
  - adds routes FlightTimes.lua doesn't have yet
  - replaces a built-in time with your measured one when they differ
A time far shorter than the one in the file is left out: most likely a flight that landed early.
Times in the log are at normal flight speed, and only from characters whose speed SST is sure of (the
Frequent Flier buff shows, or several flights agree), so the list stays right for everyone. Times saved
before the log existed are left out: their speed is unknown.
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
    return {unq(k): int(round(float(v))) for k, v in re.findall(r'\["((?:[^"\\]|\\.)*)"\]\s*=\s*([\d.]+)', body)}


def parse(text):
    out = {}
    for fac in re.findall(r'^    \["(\w+)"\] = \{', text, re.M):
        b = text[text.index('    ["%s"] = {' % fac):]
        b = b[:b.index('\n    },')]
        out[fac] = {unq(k): int(v) for k, v in re.findall(r'\["((?:[^"\\]|\\.)*)"\] = (\d+),', b)}
    return out


def unq(k):
    return re.sub(r'\\(.)', r'\1', k)


def q(k):
    """a route name as a Lua string (a quote or backslash in a name would otherwise break the file)"""
    return k.replace('\\', '\\\\').replace('"', '\\"')


def block(name, data):
    lines = [name + ' = {']
    for fac in sorted(data):
        lines.append('    ["%s"] = {' % fac)
        for k in sorted(data[fac]):
            lines.append('        ["%s"] = %d,' % (q(k), data[fac][k]))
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
    seen = {}  # (fac, full route) -> every account's time
    for sv in sorted(glob.glob(os.path.join(WTF, '*', 'SavedVariables', 'SimpleSessionTracker.lua'))):
        text = open(sv, encoding='utf8', errors='replace').read()
        for k, v in lua_table(text, 'flightLog').items():
            fac, _, route = k.partition('|')
            if fac in data and ' > ' in route:
                seen.setdefault((fac, route), []).append(v)
    # several accounts on this PC can disagree: take the middle time, so no file just wins by being read last
    # (the lower middle with an even count: a laggy flight runs long, never short)
    mine = {k: sorted(v)[(len(v) - 1) // 2] for k, v in seen.items()}
    added = changed = same = 0
    for (fac, route), v in sorted(mine.items()):
        old = data[fac].get(route)
        ref = old or est.get(fac, {}).get(route)
        if ref and v < ref * 0.75:
            print('  ? %-8s %-70s %ds, not %ds: too short, left out (landed early?)' % (fac, route, ref, v))
            continue
        if old and v > old * 1.3:
            print('  ? %-8s %-70s %ds, not %ds: too long, left out (flown another way?)' % (fac, route, old, v))
            continue
        if old is None:
            added += 1
            print('  + %-8s %-70s %ds' % (fac, route, v))
        elif abs(old - v) > max(3, old * 0.02):
            changed += 1
            print('  ~ %-8s %-70s %ds -> %ds' % (fac, route, old, v))
        else:
            same += 1  # within a few seconds: flights vary that much anyway, so leave the list alone
            continue
        data[fac][route] = v
    print('your flights: %d  (new %d, changed %d, same %d)' % (len(mine), added, changed, same))
    if write and (added or changed):
        write_ft(head, data, mid, est)
        print('FlightTimes.lua updated.')
    elif added or changed:
        print('Run again with --write to update FlightTimes.lua.')


main()
