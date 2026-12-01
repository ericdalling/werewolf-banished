"""Generate Apple asset catalogs from the approved branding originals."""
from pathlib import Path
import json
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
BRANDING = ROOT / "Assets/Branding"
ICON = BRANDING / "werewolf-banished-storybook-icon.png"
COUNCIL = BRANDING / "lantern-council-under-the-wolf-moon.png"
BACKGROUND = (24, 18, 15)
INFO = {"author": "xcode", "version": 1}

def metadata(folder, **entries):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(
        json.dumps({**entries, "info": INFO}, indent=2) + "\n", encoding="utf-8"
    )

with Image.open(ICON) as source:
    icon_art = source.convert("RGB")
with Image.open(COUNCIL) as source:
    council = source.convert("RGB")

def place(art, size):
    fitted = ImageOps.contain(art, size, Image.Resampling.LANCZOS)
    offset = tuple((outer - inner) // 2 for outer, inner in zip(size, fitted.size))
    return fitted, offset

def composite(art, size):
    canvas = Image.new("RGB", size, BACKGROUND)
    fitted, offset = place(art, size)
    canvas.paste(fitted, offset, fitted if fitted.mode == "RGBA" else None)
    return canvas

# The shared landing image is bundled in both native targets.
shared = ROOT / "Apps/Shared/Branding.xcassets"
metadata(shared)
landing = shared / "LanternCouncil.imageset"
metadata(landing, images=[{"filename": "LanternCouncil.png", "idiom": "universal"}])
council.save(landing / "LanternCouncil.png")

ios = ROOT / "Apps/Controller/Branding.xcassets"
metadata(ios)
icon = ios / "AppIcon.appiconset"
metadata(icon, images=[{"filename": "AppIcon.png", "idiom": "universal",
                       "platform": "ios", "size": "1024x1024"}])
composite(icon_art, (1024, 1024)).save(icon / "AppIcon.png")

tv = ROOT / "Apps/TV/Branding.xcassets"
metadata(tv)
brand = tv / "BrandAssets.brandassets"
assets = []

def layers(width, height):
    size = (width, height)
    background = Image.new("RGB", size, (31, 22, 70))
    foreground = Image.new("RGBA", size)
    art, offset = place(icon_art, (width, round(height * 0.90)))
    x, y = offset
    foreground.paste(art, (x, y + (height - round(height * 0.90)) // 2))
    return background, foreground

def stack(name, width, height, scales):
    folder = brand / (name + ".imagestack")
    names = ["Front", "Back"]
    metadata(folder, layers=[{"filename": n + ".imagestacklayer"} for n in names])
    for index, layer in enumerate(names):
        parent = folder / (layer + ".imagestacklayer")
        metadata(parent)
        images = parent / "Content.imageset"
        entries = []
        for scale in scales:
            back, front = layers(width*scale, height*scale)
            filename = f"{layer}@{scale}x.png"
            images.mkdir(parents=True, exist_ok=True)
            (front if index == 0 else back).save(images / filename)
            entries.append({"filename": filename, "idiom": "tv", "scale": f"{scale}x"})
        metadata(images, images=entries)
    assets.append({"filename": folder.name, "idiom": "tv",
                   "role": "primary-app-icon", "size": f"{width}x{height}"})

def shelf(name, width, height, role):
    folder = brand / (name + ".imageset")
    entries = []
    for scale in (1, 2):
        filename = f"Shelf@{scale}x.png"
        folder.mkdir(parents=True, exist_ok=True)
        composite(council, (width * scale, height * scale)).save(folder / filename)
        entries.append({"filename": filename, "idiom": "tv", "scale": f"{scale}x"})
    metadata(folder, images=entries)
    assets.append({"filename": folder.name, "idiom": "tv", "role": role,
                   "size": f"{width}x{height}"})

stack("App Icon", 400, 240, (1, 2))
stack("App Icon - App Store", 1280, 768, (1,))
shelf("Top Shelf Image", 1920, 720, "top-shelf-image")
shelf("Top Shelf Image Wide", 2320, 720, "top-shelf-image-wide")
metadata(brand, assets=assets)
print("Generated iOS and tvOS branding catalogs")
