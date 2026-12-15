"""Derive both social previews from the title and one set of preview fields."""
from pathlib import Path
import html
import re

path = Path('docs/index.html')
doc = path.read_text()
url = re.search(r'<link rel="canonical" href="([^"]+)"', doc)[1]
fields = {
    "title": re.search(r"<title>(.*?)</title>", doc)[1],
    "description": "Listen on your EPOS headset while the Scarlett keeps feeding your recording apps. Try the silent switch and copy Ethan’s setup.",
    "image": url + "social.png",
    "image:alt": "Scarlett to Headset Relay with a stereo headset icon and a green level meter.",
}
tags = [f'<meta name="description" content="{fields["description"]}">',
        '<meta property="og:type" content="website">', f'<meta property="og:url" content="{url}">',
        '<meta property="og:image:width" content="1200">','<meta property="og:image:height" content="630">',
        '<meta name="twitter:card" content="summary_large_image">']
for k, v in fields.items():
    for prefix in ('property="og', 'name="twitter'):
        tags.append(f'<meta {prefix}:{k}" content="{html.escape(v)}">')
path.write_text(re.sub(r'<!-- preview -->.*?\n</head>', '<!-- preview -->\n'+'\n'.join(tags)+'\n</head>', doc, flags=re.S))
