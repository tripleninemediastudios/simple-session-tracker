-- Boats and zeppelins of WoW Forever: made by tools/ship-times.py from the game's path data, don't edit by hand.
-- period = seconds for one loop; per dock where the ship stops (world map and yards), when in the loop it arrives and how
-- long it stays, and the place's area ID (its name in the game's language). since = the game version it's for: a later
-- entry with the same id replaces the earlier one from that version on.
SimpleSessionTrackerShips = {
    { id = "menethil-theramore", since = 16001, kind = "Boat", period = 329.315, stops = {
        { map = 0, x = -3905.2, y = -585.8, arrive = 54.308, stay = 60, area = 150, name = "Menethil Harbor" },
        { map = 1, x = -4016.4, y = -4740.6, arrive = 217.994, stay = 60, area = 513, name = "Theramore Isle" },
    } },
    { id = "menethil-auberdine", since = 16001, kind = "Boat", period = 486.207, stops = {
        { map = 0, x = -3709.5, y = -575.1, arrive = 43.527, stay = 60, area = 150, name = "Menethil Harbor" },
        { map = 0, x = -1102.6, y = -554.7, arrive = 245.670, stay = 60, area = 271, name = "Southshore" },
        { map = 1, x = 6406.2, y = 823.1, arrive = 390.273, stay = 60, area = 442, name = "Auberdine" },
    } },
    { id = "ruttheran-auberdine", since = 16001, kind = "Boat", period = 316.103, stops = {
        { map = 1, x = 8532.0, y = 1023.7, arrive = 42.034, stay = 60, area = 702, name = "Rut'theran Village" },
        { map = 1, x = 6594.4, y = 759.8, arrive = 206.289, stay = 60, area = 442, name = "Auberdine" },
    } },
    { id = "stormwind-auberdine", since = 16001, kind = "Boat", period = 246.635, stops = {
        { map = 1, x = 6548.3, y = 942.2, arrive = 34.395, stay = 60, area = 442, name = "Auberdine" },
        { map = 0, x = -8654.5, y = 1344.4, arrive = 161.664, stay = 60, area = 17203, name = "Stormwind Harbor" },
    } },
    { id = "feathermoon", since = 16001, kind = "Boat", period = 317.044, stops = {
        { map = 1, x = -4197.3, y = 3286.6, arrive = 287.044, stay = 60, area = 1116, name = "Feathermoon Stronghold" },
        { map = 1, x = -4347.8, y = 2444.4, arrive = 90.109, stay = 60, area = 1108, name = "The Forgotten Coast" },
    } },
    { id = "ratchet-bootybay", since = 16001, kind = "Boat", period = 350.822, stops = {
        { map = 1, x = -1005.6, y = -3841.6, arrive = 66.859, stay = 60, area = 392, name = "Ratchet" },
        { map = 0, x = -14277.7, y = 582.9, arrive = 233.734, stay = 60, area = 35, name = "Booty Bay" },
    } },
    { id = "steamwheedle-powderfuse", since = 16001, kind = "Boat", period = 271.035, stops = {
        { map = 1, x = -6932.6, y = -4950.8, arrive = 37.910, stay = 60, area = 977, name = "Steamwheedle Port" },
        { map = 0, x = -8232.3, y = -5800.8, arrive = 174.384, stay = 60, area = 16727, name = "Powderfuse Port" },
    } },
    { id = "orgrimmar-undercity", since = 16001, kind = "Zeppelin", period = 356.287, stops = {
        { map = 1, x = 1318.1, y = -4658.0, arrive = 49.776, stay = 60, area = 1637, name = "Orgrimmar" },
        { map = 0, x = 2062.4, y = 293.0, arrive = 240.698, stay = 60, area = 1497, name = "Undercity" },
    } },
    { id = "gromgol-orgrimmar", since = 16001, kind = "Zeppelin", period = 303.466, stops = {
        { map = 0, x = -12464.0, y = 231.6, arrive = 38.560, stay = 60, area = 117, name = "Grom'gol Base Camp" },
        { map = 1, x = 1360.9, y = -4631.3, arrive = 203.583, stay = 60, area = 1637, name = "Orgrimmar" },
    } },
    { id = "gromgol-undercity", since = 16001, kind = "Zeppelin", period = 335.297, stops = {
        { map = 0, x = -12406.9, y = 211.8, arrive = 53.878, stay = 60, area = 117, name = "Grom'gol Base Camp" },
        { map = 0, x = 2062.6, y = 235.3, arrive = 233.158, stay = 60, area = 1497, name = "Undercity" },
    } },
    { id = "mulgore-zephras", since = 16001, kind = "Zeppelin", period = 378.673, stops = {
        { map = 1, x = -802.0, y = 366.5, arrive = 78.522, stay = 60, area = 17045, name = "Skywatcher Plateau" },
        { map = 2991, x = 1952.1, y = 1017.1, arrive = 241.840, stay = 60, area = 16593, name = "Zephras Isle" },
    } },
    { id = "dalaran-zephras", since = 16001, kind = "Zeppelin", period = 358.816, stops = {
        { map = 0, x = 544.8, y = 424.2, arrive = 85.157, stay = 60, area = 279, name = "Dalaran" },
        { map = 2991, x = 1848.3, y = 569.1, arrive = 252.774, stay = 60, area = 16593, name = "Zephras Isle" },
    } },
    { id = "ruttheran-auberdine", since = 16002, kind = "Boat", period = 317.696, stops = {
        { map = 1, x = 8533.9, y = 1018.2, arrive = 42.223, stay = 60, area = 702, name = "Rut'theran Village" },
        { map = 1, x = 6594.6, y = 768.4, arrive = 207.620, stay = 60, area = 442, name = "Auberdine" },
    } },
    { id = "stormwind-auberdine", since = 16002, kind = "Boat", period = 247.514, stops = {
        { map = 1, x = 6542.3, y = 941.6, arrive = 34.647, stay = 60, area = 442, name = "Auberdine" },
        { map = 0, x = -8646.8, y = 1345.7, arrive = 162.494, stay = 60, area = 17203, name = "Stormwind Harbor" },
    } },
}
