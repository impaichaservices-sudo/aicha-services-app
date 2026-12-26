"""Ajoute à web/index.html : aperçu WhatsApp/Google et écran de chargement."""
import re
import sys

path, domain = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else "")
site = f"https://{domain}" if domain else ""
html = open(path, encoding="utf-8").read()
if "id=\"aicha-splash\"" in html:
    sys.exit(0)  # déjà fait

title = "Aïcha Services Market"
desc = ("Impression, personnalisation, sérigraphie et formation à Djidian-Kéniéba. "
        "Commandez en ligne, suivez votre commande et discutez avec la boutique.")
img = f"{site}/icon.png" if site else "icon.png"
head = f"""
  <script>if(location.protocol==='http:'&&location.hostname!=='localhost'){{location.replace('https:'+location.href.substring(5));}}</script>
  <meta http-equiv="Content-Security-Policy" content="upgrade-insecure-requests">
  <link rel="preconnect" href="https://www.gstatic.com" crossorigin>
  <link rel="preconnect" href="https://firestore.googleapis.com" crossorigin>
  <link rel="preconnect" href="https://identitytoolkit.googleapis.com" crossorigin>
  <link rel="preload" href="main.dart.js" as="script">
  <link rel="preload" href="icon.png" as="image">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#1E8B09">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="{title}">
  <meta property="og:title" content="{title}">
  <meta property="og:description" content="{desc}">
  <meta property="og:image" content="{img}">
  {f'<meta property="og:url" content="{site}/">' if site else ''}
  <meta name="twitter:card" content="summary">
  <style>
    #aicha-splash{{position:fixed;inset:0;z-index:9;display:flex;flex-direction:column;
      align-items:center;justify-content:center;background:#fff;
      font-family:system-ui,-apple-system,Roboto,Arial,sans-serif;text-align:center;padding:24px}}
    #aicha-splash img{{width:96px;height:96px;border-radius:22px}}
    #aicha-splash b{{margin-top:14px;font-size:21px;color:#1E8B09;letter-spacing:.5px}}
    #aicha-splash .s{{width:38px;height:38px;margin-top:22px;border:4px solid #d6ecd2;
      border-top-color:#1E8B09;border-radius:50%;animation:aicha-r 1s linear infinite}}
    #aicha-splash p{{color:#666;font-size:14px;margin:16px 0 0}}
    #aicha-splash a{{margin-top:22px;color:#1E8B09;font-weight:700;text-decoration:none;
      border:2px solid #1E8B09;border-radius:12px;padding:10px 16px}}
    @keyframes aicha-r{{to{{transform:rotate(360deg)}}}}
  </style>
"""
body = """
  <div id="aicha-splash">
    <img src="icon.png" alt="">
    <b>AÏCHA SERVICES</b>
    <div class="s"></div>
    <p id="aicha-splash-msg">Chargement de la boutique…</p>
    <a href="/telecharger.html">📲 Télécharger l'application Android</a>
  </div>
  <noscript>
    <h1>Aïcha Services Market</h1>
    <p>Impression, personnalisation, sérigraphie et formation à Djidian-Kéniéba (Mali).</p>
    <p><a href="/telecharger.html">Télécharger l'application</a> • Tél. / WhatsApp : +223 85 47 14 12</p>
  </noscript>
  <script>
    (function () {
      function hide() { var s = document.getElementById('aicha-splash'); if (s) s.remove(); }
      window.addEventListener('flutter-first-frame', hide);
      setTimeout(function () {
        var m = document.getElementById('aicha-splash-msg');
        if (m) m.textContent = 'Connexion lente… merci de patienter.';
      }, 8000);
      setTimeout(hide, 45000); // sécurité : ne jamais rester bloqué sur cet écran
    })();
  </script>
"""
html = re.sub(r'<meta name="viewport"[^>]*>\s*', "", html)
html = html.replace("</head>", head + "</head>", 1)
html = html.replace("<body>", "<body>" + body, 1)
open(path, "w", encoding="utf-8").write(html)
print("index.html : aperçu et écran de chargement ajoutés")
