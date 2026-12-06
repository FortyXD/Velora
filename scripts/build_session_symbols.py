#!/usr/bin/env python3
"""Bake the menu's quantized icon states; no font processing is needed at runtime.

Developer-only dependencies: fonttools==4.69.1, skia-pathops==0.9.2.
Pass the original MaterialSymbolsRounded variable font, not an installed substitute.
"""
import argparse
from copy import deepcopy
from hashlib import sha256
from io import BytesIO
from pathlib import Path

from fontTools import subset
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.removeOverlaps import removeOverlaps
from fontTools.varLib.instancer import instantiateVariableFont

SOURCE_SHA256 = '7e74e36533ccee12c2b81e75bfcf3ccf123d3bb7e7e46d65d94445f23db0c97c'
SOURCE_COMMIT = '10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7'
ICONS = ('lock', 'dark_mode', 'logout', 'restart_alt', 'power_settings_new')
FAMILY = 'Velora Session Symbols'
OUTPUT = Path(__file__).resolve().parents[1] / 'dots/.config/quickshell/ii/assets/fonts/velora-session-symbols.ttf'


def shaped_glyph(font, name):
    # Instancing resolves GSUB FeatureVariations. Apply its required substitutions:
    # at FILL=1 the base construction must be replaced by the dedicated .fill glyph.
    table = font['GSUB'].table
    for feature in table.FeatureList.FeatureRecord:
        if feature.FeatureTag == 'rclt':
            for index in feature.Feature.LookupListIndex:
                for subtable in table.LookupList.Lookup[index].SubTable:
                    name = subtable.mapping.get(name, name)
    return name


def build(source, output):
    data = Path(source).read_bytes()
    if sha256(data).hexdigest() != SOURCE_SHA256:
        raise ValueError('Unexpected source font; review its axes/substitutions before regenerating')
    original = TTFont(BytesIO(data), recalcTimestamp=False)
    # Keep the required .fill substitutions while reducing instancing work.
    options = subset.Options()
    options.glyph_names = True
    sub = subset.Subsetter(options=options)
    sub.populate(glyphs=ICONS)
    sub.subset(original)
    template = BytesIO()
    original.save(template)
    glyphs, metrics, cmap = {}, {}, {}
    order = ['.notdef']
    for char in sorted(set(''.join(ICONS))):
        name = f'char{ord(char):04x}'
        order.append(name)
        cmap[ord(char)] = name
    for step in range(11):
        font = TTFont(BytesIO(template.getvalue()), recalcTimestamp=False)
        instantiateVariableFont(font, {'FILL': step / 10, 'GRAD': 0, 'opsz': 40,
                                      'wght': 400 + 20 * step}, inplace=True)
        selected = [shaped_glyph(font, icon) for icon in ICONS]
        if step == 10 and any(not name.endswith('.fill') for name in selected[:2]):
            raise ValueError('Filled lock/moon substitutions were not resolved')
        # Resolve degeneracies and overlaps only AFTER instancing; variable topology
        # must remain intact until all axes and shaping substitutions are resolved.
        removeOverlaps(font, glyphNames=selected, removeHinting=True)
        for index, (icon, selected_name) in enumerate(zip(ICONS, selected)):
            name = f'{icon}.state{step}'
            order.append(name)
            glyphs[name] = deepcopy(font['glyf'][selected_name])
            metrics[name] = font['hmtx'][selected_name]
            cmap[0xE000 + index * 11 + step] = name
    for name in order:
        if name not in glyphs:
            glyphs[name] = TTGlyphPen(None).glyph()
            metrics[name] = (960, 0)
    builder = FontBuilder(960, isTTF=True)
    builder.setupGlyphOrder(order)
    builder.setupCharacterMap(cmap)
    builder.setupGlyf(glyphs)
    builder.setupHorizontalMetrics(metrics)
    builder.setupHorizontalHeader(ascent=1056, descent=-96, lineGap=0)
    builder.setupNameTable({
        'familyName': FAMILY, 'styleName': 'Regular', 'fullName': FAMILY,
        'uniqueFontIdentifier': FAMILY + ' 1.0', 'psName': 'VeloraSessionSymbols-Regular',
        'version': 'Version 1.0',
        'copyright': 'Copyright 2026 Google LLC. All Rights Reserved.',
        'description': 'Modified for Velora: five icons, 11 static states, resolved shaping and normalized contours.',
        'licenseDescription': 'Apache License, Version 2.0; see accompanying LICENSE and NOTICE.md.',
        'licenseInfoURL': 'https://www.apache.org/licenses/LICENSE-2.0',
    })
    builder.setupOS2(version=4, sTypoAscender=1056, sTypoDescender=-96, sTypoLineGap=0,
                    usWinAscent=1062, usWinDescent=96, usWeightClass=400, fsSelection=192)
    builder.setupPost(keepGlyphNames=True)
    builder.setupMaxp()
    features = ['languagesystem DFLT dflt;', 'languagesystem latn dflt;', 'feature liga {']
    for icon in ICONS:
        chars = ' '.join(f'char{ord(char):04x}' for char in icon)
        features.append(f'  sub {chars} by {icon}.state0;')
    features.append('} liga;\nfeature salt {')
    for icon in ICONS:
        states = ' '.join(f'{icon}.state{step}' for step in range(1, 11))
        features.append(f'  sub {icon}.state0 from [{states}];')
    features.append('} salt;')
    addOpenTypeFeaturesFromString(builder.font, '\n'.join(features))
    # Reproducible artifact, independent of build time.
    builder.font['head'].created = builder.font['head'].modified = 3875285151
    builder.font.recalcTimestamp = False
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    builder.save(output)
    print(f'{output}: {output.stat().st_size} bytes, sha256 {sha256(output.read_bytes()).hexdigest()}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--output', type=Path, default=OUTPUT)
    args = parser.parse_args()
    build(args.source, args.output)
