# OG image generator

Playwright-based renderer for the repository social preview.

- `og.html` - standalone 1280x640 composition.
- `generate.mjs` - renders `docs/og-image.png`.

## Usage

```bash
npm install
npx playwright install chromium
npm run og-image
```

Output:

| File | Size | Purpose |
|---|---|---|
| `docs/og-image.png` | 1920x960 (1.5x) | GitHub social preview and README hero |

Upload `docs/og-image.png` in **GitHub -> Settings -> General -> Social preview**
after changing the composition.

`og.html` opens directly in a browser, so the layout can be edited without
running the generator.
