"""Build a static tuned Monaspace instance with baked coding ligatures."""

import os
import sys

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

src, out_dir, family, postscript, version, wght, wdth, slnt = sys.argv[1:9]

font = TTFont(src)
instance = instantiateVariableFont(
    font,
    {"wght": float(wght), "wdth": float(wdth), "slnt": float(slnt)},
    inplace=False,
    updateFontNames=False,
)

# Bake the coding-ligature stylistic sets into the default calt feature so
# apps that cannot set OpenType features still get the full ligature set.
gsub = instance["GSUB"].table
extra_lookups = []
for record in gsub.FeatureList.FeatureRecord:
    if record.FeatureTag in {f"ss{i:02d}" for i in range(1, 11)}:
        for lookup_index in record.Feature.LookupListIndex:
            if lookup_index not in extra_lookups:
                extra_lookups.append(lookup_index)

for record in gsub.FeatureList.FeatureRecord:
    if record.FeatureTag == "calt":
        for lookup_index in extra_lookups:
            if lookup_index not in record.Feature.LookupListIndex:
                record.Feature.LookupListIndex.append(lookup_index)

replacements = {
    1: family,
    2: "Regular",
    3: f"{family} Regular {version}",
    4: f"{family} Regular",
    5: f"Version {version} ({family})",
    6: postscript,
    16: family,
    17: "Regular",
    18: f"{family} Regular",
    19: f'printf("Hello, {family}!")',
    21: family,
    22: "Regular",
}
for record in instance["name"].names:
    value = replacements.get(record.nameID)
    if value is not None:
        record.string = value.encode(record.getEncoding())

for name_id in (1, 2, 3, 4, 5, 6, 16, 17, 19):
    value = replacements[name_id]
    instance["name"].setName(value, name_id, 3, 1, 0x409)
    instance["name"].setName(value, name_id, 1, 0, 0)

instance["name"].removeNames(nameID=25)

os.makedirs(out_dir, exist_ok=True)
out = os.path.join(out_dir, postscript + ".ttf")
instance.save(out)
print(out)
