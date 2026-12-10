"""An image-only PDF: three pages of text drawn into pixels, with no text layer (what a scan is)."""
import sys
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]
try:
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Times New Roman.ttf", 34)
    head = ImageFont.truetype("/System/Library/Fonts/Supplemental/Times New Roman.ttf", 56)
except OSError:
    font = head = ImageFont.load_default()
para = ("This page is a picture of text, not text. A scanner makes pages like it: "
        "the words are pixels, and there is no text layer for a reader to lay out. ")
pages = []
for n in range(1, 4):
    img = Image.new("L", (1275, 1650), 250)   # US Letter at 150 dpi
    d = ImageDraw.Draw(img)
    d.text((120, 120), f"A Scanned Book — Page {n}", font=head, fill=20)
    y, words, line = 240, (para * 6).split(), ""
    for w in words:
        if d.textlength(line + w, font=font) > 1035:
            d.text((120, y), line, font=font, fill=30); y += 46; line = ""
            if y > 1500: break
        line += w + " "
    pages.append(img.convert("RGB"))
pages[0].save(out, save_all=True, append_images=pages[1:], resolution=150,
              title="A Scanned Book", author="Test Fixture")
print(out)
