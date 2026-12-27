"""Builds the app icon SVGs (icon.svg and icon_foreground.svg).

Render each to a 1024px PNG with any headless browser, for example Edge:
  msedge --headless=new --default-background-color=00000000 --window-size=1024,1024 \
         --screenshot=icon.png file:///full/path/to/icon.svg
then run `dart run flutter_launcher_icons` from the repo root.
"""
import pathlib

HERE = pathlib.Path(__file__).parent
INK = "#2A2366"

def friend(cx, color, blush, arm_dir, legs):
    hx = cx + arm_dir * 28
    return f'''
<path d="M{cx + arm_dir*16} 136 L{hx} 100" stroke="{color}" stroke-width="11" stroke-linecap="round"/>
<circle cx="{hx}" cy="97" r="8" fill="{color}"/>
<ellipse cx="{cx}" cy="152" rx="28" ry="40" fill="{color}"/>{legs and f'<rect x="{cx-28}" y="152" width="56" height="120" fill="{color}"/>' or ""}
<circle cx="{cx-7}" cy="140" r="3.3" fill="{INK}"/><circle cx="{cx+7}" cy="140" r="3.3" fill="{INK}"/>
<circle cx="{cx-14}" cy="148" r="3.2" fill="{blush}"/><circle cx="{cx+14}" cy="148" r="3.2" fill="{blush}"/>
<path d="M{cx-6} 150 q6 6 12 0" fill="none" stroke="{INK}" stroke-width="3" stroke-linecap="round"/>'''

def sparkle(x, y, s):
    return (f'<path d="M{x} {y-s} L{x+s*0.3} {y-s*0.3} L{x+s} {y} L{x+s*0.3} {y+s*0.3} '
            f'L{x} {y+s} L{x-s*0.3} {y+s*0.3} L{x-s} {y} L{x-s*0.3} {y-s*0.3} Z" fill="#FFD166"/>')

def art(legs=False):
    """legs=True runs the bodies far past the bottom, for layers a launcher may show more of."""
    return f'''
<circle cx="90" cy="96" r="68" fill="#6A5FE8"/>
{sparkle(30, 52, 8)}{sparkle(152, 44, 9)}{sparkle(146, 74, 5)}
{friend(44, "#FF8A7A", "#F2685A", -1, legs)}
{friend(136, "#6EE7B7", "#3FC796", 1, legs)}
<ellipse cx="90" cy="142" rx="35" ry="48" fill="#FFFFFF"/>{legs and '<rect x="55" y="142" width="70" height="130" fill="#FFFFFF"/>' or ""}
<circle cx="80" cy="126" r="3.9" fill="{INK}"/><circle cx="100" cy="126" r="3.9" fill="{INK}"/>
<circle cx="70" cy="136" r="4.2" fill="#FFC9C2"/><circle cx="110" cy="136" r="4.2" fill="#FFC9C2"/>
<path d="M78 138 q12 11 24 0" fill="none" stroke="{INK}" stroke-width="3.6" stroke-linecap="round"/>
<path d="M67 100 L62 68 L78 81 L90 58 L102 81 L118 68 L113 100 Z" fill="#FFD166" stroke="#FFD166" stroke-width="4" stroke-linejoin="round"/>
<circle cx="62" cy="67" r="4.5" fill="#FFD166"/><circle cx="90" cy="56" r="4.5" fill="#FFD166"/><circle cx="118" cy="67" r="4.5" fill="#FFD166"/>
<circle cx="90" cy="88" r="5" fill="#FF8A7A"/>
'''

def svg(body):
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 180 180">'
            f'{body}</svg>\n')

# Full icon: square background (iOS, web, desktop round or mask it themselves).
(HERE / "icon.svg").write_text(svg(f'<rect width="180" height="180" fill="#5B4FE0"/>{art()}'))
# Android adaptive foreground: transparent. Launchers crop it to a circle or squircle of their
# choice, so the art is scaled to sit inside that and the bodies run on past the bottom of the layer.
s = 0.8
(HERE / "icon_foreground.svg").write_text(
    svg(f'<g transform="translate({90 - 90*s} {90 - 90*s - 3}) scale({s})">{art(legs=True)}</g>'))
