"""Hace assets/fonts/AppsTele.otf con los logos de las apps de la tele: Simple Icons (CC0) y Custom Brand Icons (MIT).
Uso: python3 tool/logos.py <carpeta icons de simple-icons> <icons.json de @iconify-json/cbi>"""
import json, re, sys
from fontTools.fontBuilder import FontBuilder
from fontTools.misc.transform import Transform
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.recordingPen import DecomposingRecordingPen, RecordingPen
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path

NOMBRES = ['spotify', 'netflix', 'youtube', 'youtubemusic', 'hbomax', 'dazn', 'movistar', 'appletv', 'twitch', 'plex']
CBI = ['prime-video', 'disney-plus', 'mediaset-infinity', 'atres-player', 'sky-showtime', 'plutotv']
cbi = json.load(open(sys.argv[2]))['icons']
E = 1000 / 24
glifos = {'.notdef': T2CharStringPen(1000, None).getCharString()}
mapa = {}
for i, n in enumerate(NOMBRES + CBI):
    svg = cbi[n]['body'] if n in CBI else open(f'{sys.argv[1]}/{n}.svg').read()
    assert 'evenodd' not in svg and 'transform' not in svg, n
    rec = RecordingPen()
    for d in re.findall(r'\sd="([^"]+)"', svg):
        parse_path(d, rec)
    b = BoundsPen(None); rec.replay(b)
    cx, cy = (b.bounds[0] + b.bounds[2]) / 2, (b.bounds[1] + b.bounds[3]) / 2
    p = T2CharStringPen(1000, None)
    # Centrado por su dibujo y con la vertical hacia arriba, como piden las fuentes.
    rec.replay(TransformPen(p, Transform(E, 0, 0, -E, 500 - cx * E, 500 + cy * E)))
    glifos[n] = p.getCharString()
    mapa[0xE900 + i] = n
    print(hex(0xE900 + i), n, [round(v, 1) for v in b.bounds])
f = FontBuilder(1000, isTTF=False)
f.setupGlyphOrder(list(glifos))
f.setupCharacterMap(mapa)
f.setupCFF('AppsTele', {'FullName': 'AppsTele'}, glifos, {})
f.setupHorizontalMetrics({g: (1000, 0) for g in glifos})
f.setupHorizontalHeader(ascent=1000, descent=0)
f.setupNameTable({'familyName': 'AppsTele', 'styleName': 'Regular'})
f.setupOS2(sTypoAscender=1000, sTypoDescender=0, sTypoLineGap=0, usWinAscent=1000, usWinDescent=0)
f.setupPost()
f.save('assets/fonts/AppsTele.otf')
