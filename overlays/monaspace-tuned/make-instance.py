import os
import sys

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

src, out_dir, family, postscript, wght, wdth, slnt = sys.argv[1:8]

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

for record in instance["name"].names:
    if record.nameID == 1:
        record.string = family.encode(record.getEncoding())
    elif record.nameID == 2:
        record.string = "Regular".encode(record.getEncoding())
    elif record.nameID == 3:
        record.string = f"{family} Regular 1.000".encode(record.getEncoding())
    elif record.nameID == 4:
        record.string = f"{family} Regular".encode(record.getEncoding())
    elif record.nameID == 6:
        record.string = postscript.encode(record.getEncoding())
    elif record.nameID == 16:
        record.string = family.encode(record.getEncoding())
    elif record.nameID == 17:
        record.string = "Regular".encode(record.getEncoding())

for name_id, value in {
    1: family,
    2: "Regular",
    3: f"{family} Regular 1.000",
    4: f"{family} Regular",
    6: postscript,
    16: family,
    17: "Regular",
}.items():
    instance["name"].setName(value, name_id, 3, 1, 0x409)
    instance["name"].setName(value, name_id, 1, 0, 0)

os.makedirs(out_dir, exist_ok=True)
out = os.path.join(out_dir, postscript + ".ttf")
instance.save(out)
print(out)
