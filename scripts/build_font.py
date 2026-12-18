"""Rebuild the optional Kitty symbols with Python 3 and fonttools."""

import re
from pathlib import Path

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
# Three pixel glyphs for Codex, Gemini, and Moon Desk.
art={'\uea90':[
'000001100000','000001100000','011111111110','011111111110',
'110000000011','110110011011','110110011011','110000000011',
'011111111110','001111111100','001100001100','000000000000'],
'\uea91':[
'000000100000','000000100010','000001100111','000011110010',
'000011110000','001111111100','111111111111','001111111100',
'000011110000','000011110000','000001100000','000001100000'],
'\uea92':['000011110000','001111000000','011110000010','011110000111','111100000010','111100000000','111110000001','011111000011','011111111111','001111111110','000111111100','000011110000']}
glyphs={};metrics={}
for char,grid in [(' ',art['\uea90'])]+list(art.items()):
 name='.notdef' if char==' ' else 'uni%04X'%ord(char)
 pen=TTGlyphPen(None);size=72
 for j,row in enumerate(grid):
  for span in re.finditer('1+',row):
   x=span.start()*size+72;right=span.end()*size+72
   y=820-(j+1)*size
   pen.moveTo((x,y));pen.lineTo((x,y+size));pen.lineTo((right,y+size));pen.lineTo((right,y));pen.closePath()
 glyphs[name]=pen.glyph();metrics[name]=(1008,72)
fb=FontBuilder(1024,isTTF=True)
fb.setupGlyphOrder(list(glyphs));fb.setupCharacterMap({ord(c):'uni%04X'%ord(c) for c in art})
fb.setupGlyf(glyphs);fb.setupHorizontalMetrics(metrics);fb.setupHorizontalHeader(ascent=896,descent=-128)
fb.setupNameTable({'familyName':'Moon Desk Pixels','styleName':'Regular','uniqueFontIdentifier':'MoonDeskPixels 1.0','fullName':'Moon Desk Pixels','psName':'MoonDeskPixels-Regular','version':'Version 1.000'})
fb.setupOS2(sTypoAscender=896,sTypoDescender=-128,usWinAscent=896,usWinDescent=128,sCapHeight=820,sxHeight=600)
fb.setupPost();fb.setupMaxp()
out = Path(__file__).resolve().parents[1] / 'assets' / 'MoonDeskPixels.ttf'
out.parent.mkdir(exist_ok=True)
fb.save(out)
with TTFont(out) as font:
    assert set(font.getBestCmap()) == {ord(char) for char in art}
