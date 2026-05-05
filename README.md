# Page de téléchargement Crafter

Cette page (`index.html`) est prête à être hébergée gratuitement, n'importe où.

## 1. Choisis où héberger le `.exe`

Le `Crafter-Setup-1.8.2.exe` fait ~84 Mo. Ne le mets pas dans un repo Git classique. Choisis l'une de ces options gratuites :

### Option A — GitHub Releases (recommandé)
1. Crée un repo public sur GitHub (ex : `crafter`)
2. Va dans **Releases → Draft a new release**
3. Glisse `dist/Crafter-Setup-1.8.2.exe` dedans, donne un tag (ex `v1.8.2`)
4. Publie la release. Tu obtiens un lien direct du type :
   ```
   https://github.com/<ton-pseudo>/crafter/releases/download/v1.8.2/Crafter-Setup-1.8.2.exe
   ```

### Option B — Catbox.moe (sans compte)
1. Va sur https://catbox.moe/
2. Upload le `.exe`, copie le lien
3. Pas de limite de durée, mais moins "pro"

### Option C — Drive / OneDrive
Lien de partage public direct. Marche aussi mais réseau social montre une preview moins propre.

## 2. Mets à jour le lien dans `index.html`

Ouvre `index.html`, cherche :

```html
href="REPLACE_WITH_YOUR_DOWNLOAD_URL"
```

Remplace par ton lien direct vers le `.exe`.

## 3. Héberge la page (gratuit)

### GitHub Pages (le plus simple)
1. Mets `index.html` à la racine du repo, branche `main`
2. **Settings → Pages → Source : Deploy from a branch → main → /(root)**
3. Ton lien : `https://<ton-pseudo>.github.io/crafter/`

### Netlify Drop (zéro config)
1. Va sur https://app.netlify.com/drop
2. Glisse le dossier `web/`
3. Tu obtiens un lien immédiatement (ex : `https://magnific-cat-123.netlify.app/`)
4. Tu peux personnaliser le sous-domaine dans les paramètres

### Cloudflare Pages
1. Connecte ton repo GitHub
2. Build command : *(laisser vide)*
3. Output directory : `web`
4. Domaine custom possible si tu en possèdes un

## 4. Donne le lien

Tu envoies juste l'URL de la page (pas le `.exe` direct) :
- Tes amis voient une vraie page, comprennent ce qu'ils téléchargent
- Tu mets à jour la page sans changer le lien quand tu sors une nouvelle version
- Au passage, ils voient les fonctionnalités → conversions

## Mettre à jour pour une nouvelle version

À chaque release :
1. Build : `npm run build:win`
2. Upload le nouveau `.exe` dans une nouvelle GitHub Release (ou écrase le lien Catbox)
3. Modifie 2 lignes dans `index.html` :
   - `href="..."` → nouveau lien
   - `Crafter-Setup-1.8.2.exe` → nouvelle version (apparaît 2 fois)
4. Push / re-drop sur Netlify

C'est tout.
