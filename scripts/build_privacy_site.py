#!/usr/bin/env python3
"""Render PRIVACY_POLICY.md into a static GitHub Pages site in _site/."""

import os
import shutil
import markdown

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "_site")
POLICY_MD = os.path.join(ROOT, "PRIVACY_POLICY.md")
LOGO_SVG = os.path.join(ROOT, "still_app", "assets", "logo", "car_noise_logo.svg")
FAVICON_SVG = os.path.join(ROOT, "still_app", "web", "favicon.svg")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)

    with open(POLICY_MD, "r", encoding="utf-8") as f:
        md_text = f.read()

    body_html = markdown.markdown(md_text, extensions=["extra", "sane_lists"])

    if os.path.exists(LOGO_SVG):
        shutil.copyfile(LOGO_SVG, os.path.join(OUT_DIR, "logo.svg"))
    if os.path.exists(FAVICON_SVG):
        shutil.copyfile(FAVICON_SVG, os.path.join(OUT_DIR, "favicon.svg"))

    html = f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Privacy Policy — Car Noise</title>
  <meta name="description" content="Privacy Policy for the Car Noise mobile app (net.wedjaa.car_noise).">
  <link rel="icon" type="image/svg+xml" href="favicon.svg">
  <style>
    :root {{
      --canvas: #F6F4EF;
      --surface: #FDFCFA;
      --hairline: #DDD9CE;
      --ink: #171715;
      --ink-secondary: #5B5952;
      --accent: #C25838;
    }}
    @media (prefers-color-scheme: dark) {{
      :root {{
        --canvas: #141412;
        --surface: #1D1D1A;
        --hairline: #2F2E2A;
        --ink: #F6F4EF;
        --ink-secondary: #B5B1A6;
        --accent: #D96B47;
      }}
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      background: var(--canvas);
      color: var(--ink);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Inter, sans-serif;
      line-height: 1.65;
      padding: 2rem 1rem 4rem;
    }}
    .wrap {{
      max-width: 740px;
      margin: 0 auto;
    }}
    header {{
      display: flex;
      align-items: center;
      gap: 0.9rem;
      margin-bottom: 1.5rem;
    }}
    header img {{
      width: 48px;
      height: 48px;
      border-radius: 12px;
      border: 1px solid var(--hairline);
    }}
    header .brand {{
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.85rem;
      font-weight: 700;
      letter-spacing: 0.12em;
      text-transform: uppercase;
    }}
    header .sub {{
      font-size: 0.8rem;
      color: var(--ink-secondary);
    }}
    main {{
      background: var(--surface);
      border: 1px solid var(--hairline);
      border-radius: 16px;
      padding: 2rem 2.25rem;
    }}
    h1 {{
      margin-top: 0;
      font-size: 1.75rem;
      letter-spacing: -0.02em;
    }}
    h2 {{
      margin-top: 1.8rem;
      font-size: 1.15rem;
      border-bottom: 1px solid var(--hairline);
      padding-bottom: 0.35rem;
    }}
    h3 {{
      margin-top: 1.2rem;
      font-size: 1rem;
      color: var(--accent);
    }}
    hr {{
      border: 0;
      border-top: 1px solid var(--hairline);
      margin: 1.5rem 0;
    }}
    code {{
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 0.9em;
      background: var(--canvas);
      padding: 0.12rem 0.35rem;
      border-radius: 4px;
    }}
    a {{ color: var(--accent); }}
    footer {{
      margin-top: 1.5rem;
      text-align: center;
      font-size: 0.82rem;
      color: var(--ink-secondary);
    }}
    @media (max-width: 600px) {{
      main {{ padding: 1.35rem 1.25rem; }}
    }}
  </style>
</head>
<body>
  <div class="wrap">
    <header>
      <img src="logo.svg" alt="Car Noise logo">
      <div>
        <div class="brand">CAR NOISE</div>
        <div class="sub">Cabin Acoustics · Privacy Policy</div>
      </div>
    </header>
    <main>
      {body_html}
    </main>
    <footer>
      &copy; 2026 Wedjaa · Car Noise
    </footer>
  </div>
</body>
</html>
"""

    for name in ("index.html", "privacy-policy.html"):
        with open(os.path.join(OUT_DIR, name), "w", encoding="utf-8") as f:
            f.write(html)


if __name__ == "__main__":
    main()
