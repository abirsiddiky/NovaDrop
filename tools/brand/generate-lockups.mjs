/**
 * Generates outlined-path master SVG lockups (horizontal light/dark, stacked,
 * and social-preview template) using opentype.js + SIL OFL Noto Sans so zero
 * <text> elements exist in any final SVG.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import opentype from "opentype.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "../..");
const svgDir = path.join(repoRoot, "docs/brand/svg");
const fontsDir = path.join(__dirname, "fonts");

const boldFont = opentype.loadSync(path.join(fontsDir, "NotoSans-Bold.ttf"));
const mediumFont = opentype.loadSync(path.join(fontsDir, "NotoSans-Medium.ttf"));

function outlineString(font, text, x, y, fontSize, letterSpacing = 0) {
  const glyphs = font.stringToGlyphs(text);
  const scale = fontSize / font.unitsPerEm;
  const parts = [];
  let cursorX = x;

  for (let i = 0; i < glyphs.length; i++) {
    const g = glyphs[i];
    const p = g.getPath(cursorX, y, fontSize);
    const d = p.toPathData(2);
    if (d && d.length > 0) {
      parts.push(d);
    }
    let adv = (g.advanceWidth || 0) * scale;
    if (i + 1 < glyphs.length) {
      adv += font.getKerningValue(g, glyphs[i + 1]) * scale;
    }
    cursorX += adv + letterSpacing;
  }

  return {
    d: parts.join(" "),
    width: cursorX - x - (glyphs.length > 0 ? letterSpacing : 0),
  };
}

function measureString(font, text, fontSize, letterSpacing = 0) {
  return outlineString(font, text, 0, 0, fontSize, letterSpacing).width;
}

// Reusable embedded symbol geometry (scaled cleanly via transform).
const markShapes = `
    <rect x="0" y="0" width="1024" height="1024" rx="225" fill="url(#novadrop-bg)"/>
    <path fill="#FFFFFF" d="M220 318 C220 286 246 260 278 260 C310 260 336 286 336 318 V508 L454 626 V398 C454 366 480 340 512 340 C544 340 570 366 570 398 V626 L688 508 V318 C688 286 714 260 746 260 C778 260 804 286 804 318 V508 C804 532 796 552 780 568 L512 836 L244 568 C228 552 220 532 220 508 Z"/>
    <path fill="#F59E0B" d="M512 126 C524 194 548 218 616 230 C548 242 524 266 512 334 C500 266 476 242 408 230 C476 218 500 194 512 126 Z"/>`;

// 1. Horizontal lockups (light & dark): viewBox 0 0 1080 256
{
  const fontSize = 148;
  const tracking = -2.5;
  const startX = 280;
  const baselineY = 180;

  const nova = outlineString(boldFont, "Nova", startX, baselineY, fontSize, tracking);
  const drop = outlineString(boldFont, "Drop", startX + nova.width + tracking, baselineY, fontSize, tracking);
  const totalWidth = Math.ceil(startX + nova.width + tracking + drop.width + 20);

  const makeHorizontal = (title, novaFill, dropFill) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${totalWidth} 256" width="${totalWidth}" height="256" role="img" aria-labelledby="title">
  <title id="title">${title}</title>
  <defs>
    <linearGradient id="novadrop-bg" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
  </defs>
  <g id="symbol" transform="translate(16 16) scale(0.21875)">${markShapes}
  </g>
  <g id="wordmark">
    <path fill="${novaFill}" d="${nova.d}"/>
    <path fill="${dropFill}" d="${drop.d}"/>
  </g>
</svg>
`;

  fs.writeFileSync(
    path.join(svgDir, "novadrop-logo-horizontal-light.svg"),
    makeHorizontal("NovaDrop Logo (Light Background)", "#14171F", "#1D5FD6"),
    "utf8",
  );
  fs.writeFileSync(
    path.join(svgDir, "novadrop-logo-horizontal-dark.svg"),
    makeHorizontal("NovaDrop Logo (Dark Background)", "#EEF1F6", "#5A95F8"),
    "utf8",
  );
  console.log(`Generated horizontal lockups: ${totalWidth}x256`);
}

// 2. Stacked lockup: viewBox 0 0 640 760
{
  const fontSize = 112;
  const tracking = -2;
  const wNova = measureString(boldFont, "Nova", fontSize, tracking);
  const wDrop = measureString(boldFont, "Drop", fontSize, tracking);
  const wordW = wNova + tracking + wDrop;
  const startX = (640 - wordW) / 2;
  const baselineY = 668;

  const nova = outlineString(boldFont, "Nova", startX, baselineY, fontSize, tracking);
  const drop = outlineString(boldFont, "Drop", startX + nova.width + tracking, baselineY, fontSize, tracking);

  const stackedSvg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 760" width="640" height="760" role="img" aria-labelledby="title">
  <title id="title">NovaDrop Stacked Logo</title>
  <defs>
    <linearGradient id="novadrop-bg" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
  </defs>
  <g id="symbol" transform="translate(104 48) scale(0.421875)">${markShapes}
  </g>
  <g id="wordmark">
    <path fill="#14171F" d="${nova.d}"/>
    <path fill="#1D5FD6" d="${drop.d}"/>
  </g>
</svg>
`;
  fs.writeFileSync(path.join(svgDir, "novadrop-logo-stacked.svg"), stackedSvg, "utf8");
  console.log("Generated stacked lockup: 640x760");
}

// 3. Social preview master SVG (1280x640, pure paths, zero <text>)
{
  const titleSize = 128;
  const titleTracking = -2.5;
  const titleX = 486;
  const titleY = 310;
  const nova = outlineString(boldFont, "Nova", titleX, titleY, titleSize, titleTracking);
  const drop = outlineString(boldFont, "Drop", titleX + nova.width + titleTracking, titleY, titleSize, titleTracking);

  const tagSize = 46;
  const tagTracking = 0.5;
  const tag = outlineString(mediumFont, "Fast. Free. Open source.", titleX + 4, 404, tagSize, tagTracking);

  const socialSvg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1280 640" width="1280" height="640" role="img" aria-labelledby="title">
  <title id="title">NovaDrop — Fast. Free. Open source.</title>
  <defs>
    <linearGradient id="social-canvas" x1="0" y1="0" x2="1280" y2="640" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#14161A"/>
      <stop offset="100%" stop-color="#11254D"/>
    </linearGradient>
    <linearGradient id="novadrop-bg" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="1280" height="640" fill="url(#social-canvas)"/>
  <!-- Subtle architectural accent stripe -->
  <rect x="0" y="628" width="1280" height="12" fill="#1D5FD6"/>
  <rect x="0" y="628" width="220" height="12" fill="#F59E0B"/>
  <g id="symbol" transform="translate(120 160) scale(0.3125)">${markShapes}
  </g>
  <g id="wordmark">
    <path fill="#EEF1F6" d="${nova.d}"/>
    <path fill="#5A95F8" d="${drop.d}"/>
  </g>
  <g id="tagline">
    <path fill="#B4BCC9" d="${tag.d}"/>
  </g>
</svg>
`;
  fs.writeFileSync(path.join(svgDir, "social-preview.svg"), socialSvg, "utf8");
  console.log("Generated social-preview.svg: 1280x640");
}
