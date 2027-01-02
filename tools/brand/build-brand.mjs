/**
 * Repeatable NovaDrop brand asset generator (Node 20+, ESM).
 *
 * Reads master SVGs from docs/brand/svg/ and produces:
 *   A) Windows app_icon.ico + setup.ico (16, 20, 24, 32, 40, 48, 64, 128, 256)
 *   B) Flutter brand assets in app/assets/brand/
 *   C) System tray light/dark ICO + 32px PNG in app/assets/tray/
 *   D) Browser extension full-color + greyscale-off PNG icons in extension/icons/
 *   E) 24-bit BMP installer wizard images in tools/installer/assets/
 *   F) README & web assets + 1280x640 social-preview.png in docs/images/
 *   G) Contact sheet docs/brand/preview.png (16..256 on light/dark/checkerboard)
 *
 * Usage: node tools/brand/build-brand.mjs
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";
import pngToIco from "png-to-ico";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "../..");
const svgDir = path.join(repoRoot, "docs/brand/svg");

const APP_ICON_SIZES = [16, 20, 24, 32, 40, 48, 64, 128, 256];
const LINUX_ICON_SIZES = [16, 24, 32, 48, 64, 128, 256, 512];
const LINUX_APP_ID = "io.github.abirsiddiky.NovaDrop";
const TRAY_ICO_SIZES = [16, 24, 32];
const EXT_ICON_SIZES = [16, 32, 48, 128];
const PREVIEW_SIZES = [16, 24, 32, 48, 64, 128, 256];

const writtenFiles = [];

function ensureDir(filePath) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
}

function recordFile(filePath, spec) {
  const rel = path.relative(repoRoot, filePath).replaceAll("\\", "/");
  const bytes = fs.statSync(filePath).size;
  writtenFiles.push({ file: rel, spec, bytes });
}

function readSvg(name) {
  return fs.readFileSync(path.join(svgDir, name), "utf8");
}

function renderSvgToRgba(svgString, fitTo) {
  const resvg = new Resvg(svgString, {
    fitTo,
    font: { loadSystemFonts: false },
  });
  const rendered = resvg.render();
  return {
    width: rendered.width,
    height: rendered.height,
    pixels: rendered.pixels, // RGBA Uint8Array
    png: rendered.asPng(),
  };
}

function renderSquare(svgString, size) {
  return renderSvgToRgba(svgString, { mode: "width", value: size });
}

function renderByHeight(svgString, height) {
  return renderSvgToRgba(svgString, { mode: "height", value: height });
}

/**
 * Encodes an opaque RGBA pixel buffer (flattened against bgRgb) into a
 * standard Windows 24-bit bottom-up uncompressed BMP (BI_RGB).
 */
function encodeBmp24(width, height, rgba, bgRgb = [255, 255, 255]) {
  const rowBytes = width * 3;
  const rowStride = (rowBytes + 3) & ~3;
  const pixelDataSize = rowStride * height;
  const fileSize = 14 + 40 + pixelDataSize;
  const buf = Buffer.alloc(fileSize);

  // BITMAPFILEHEADER (14 bytes)
  buf.write("BM", 0, 2, "ascii");
  buf.writeUInt32LE(fileSize, 2);
  buf.writeUInt32LE(0, 6);
  buf.writeUInt32LE(54, 10);

  // BITMAPINFOHEADER (40 bytes)
  buf.writeUInt32LE(40, 14);
  buf.writeInt32LE(width, 18);
  buf.writeInt32LE(height, 22); // positive = bottom-up
  buf.writeUInt16LE(1, 26); // planes
  buf.writeUInt16LE(24, 28); // 24-bit RGB
  buf.writeUInt32LE(0, 30); // BI_RGB (uncompressed)
  buf.writeUInt32LE(pixelDataSize, 34);
  buf.writeInt32LE(2835, 38); // 72 DPI
  buf.writeInt32LE(2835, 42);
  buf.writeUInt32LE(0, 46);
  buf.writeUInt32LE(0, 50);

  for (let y = 0; y < height; y++) {
    const srcRow = (height - 1 - y) * width * 4;
    const dstRow = 54 + y * rowStride;
    for (let x = 0; x < width; x++) {
      const si = srcRow + x * 4;
      const a = rgba[si + 3] / 255;
      const r = Math.round(rgba[si] * a + bgRgb[0] * (1 - a));
      const g = Math.round(rgba[si + 1] * a + bgRgb[1] * (1 - a));
      const b = Math.round(rgba[si + 2] * a + bgRgb[2] * (1 - a));
      const di = dstRow + x * 3;
      buf[di] = b;
      buf[di + 1] = g;
      buf[di + 2] = r;
    }
  }
  return buf;
}

function makeMutedGreyVariant(svgString) {
  return svgString
    .replaceAll("#1D5FD6", "#6B7280")
    .replaceAll("#133E94", "#4B5563")
    .replaceAll("#F59E0B", "#D1D5DB");
}

function recolorMono(monoSvg, hexColor) {
  return monoSvg.replaceAll("#000000", hexColor);
}

function buildWizardLargeSvg(stackedSvg, width, height) {
  // Recolor stacked wordmark to crisp white on a deep cobalt gradient backdrop.
  const whiteStacked = stackedSvg
    .replaceAll('fill="#14171F"', 'fill="#FFFFFF"')
    .replaceAll('fill="#1D5FD6"', 'fill="#93C5FD"')
    .replace(/<svg[^>]*>/, "")
    .replace(/<\/svg>\s*$/, "")
    .replace(/<title[^>]*>[\s\S]*?<\/title>/, "")
    .replace(/<defs>[\s\S]*?<\/defs>/, "");

  // Center the 640x760 stacked logo cleanly in the upper-middle optical third.
  const targetLogoW = width * 0.78;
  const scale = targetLogoW / 640;
  const logoH = 760 * scale;
  const offsetX = (width - targetLogoW) / 2;
  const offsetY = (height - logoH) * 0.36;

  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" width="${width}" height="${height}">
  <defs>
    <linearGradient id="wiz-bg" x1="0" y1="0" x2="${width}" y2="${height}" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#133E94"/>
      <stop offset="100%" stop-color="#0C2459"/>
    </linearGradient>
    <linearGradient id="novadrop-bg" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="${width}" height="${height}" fill="url(#wiz-bg)"/>
  <rect x="0" y="${height - Math.max(4, Math.round(height * 0.018))}" width="${width}" height="${Math.max(4, Math.round(height * 0.018))}" fill="#F59E0B"/>
  <g transform="translate(${offsetX.toFixed(2)} ${offsetY.toFixed(2)}) scale(${scale.toFixed(6)})">
    ${whiteStacked}
  </g>
</svg>`;
}

function buildWizardSmallSvg(markSvg, size) {
  const inner = markSvg
    .replace(/<svg[^>]*>/, "")
    .replace(/<\/svg>\s*$/, "")
    .replace(/<title[^>]*>[\s\S]*?<\/title>/, "")
    .replace(/<defs>[\s\S]*?<\/defs>/, "");
  const pad = size * 0.05;
  const scale = (size - pad * 2) / 1024;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" width="${size}" height="${size}">
  <defs>
    <linearGradient id="novadrop-bg" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
  </defs>
  <rect x="0" y="0" width="${size}" height="${size}" fill="#FFFFFF"/>
  <g transform="translate(${pad.toFixed(2)} ${pad.toFixed(2)}) scale(${scale.toFixed(6)})">
    ${inner}
  </g>
</svg>`;
}

function buildContactSheetSvg(markFullSvg, markSmallSvg, horizLightSvg, horizDarkSvg) {
  const extractBody = (s, gradId) =>
    s
      .replace(/<svg[^>]*>/, "")
      .replace(/<\/svg>\s*$/, "")
      .replace(/<title[^>]*>[\s\S]*?<\/title>/, "")
      .replace(/<defs>[\s\S]*?<\/defs>/, "")
      .replaceAll("url(#novadrop-bg)", `url(#${gradId})`);

  const fullBody = extractBody(markFullSvg, "cs-grad");
  const smallBody = extractBody(markSmallSvg, "cs-grad");
  const lightBody = extractBody(horizLightSvg, "cs-grad");
  const darkBody = extractBody(horizDarkSvg, "cs-grad");

  const sheetW = 1120;
  const rowH = 310;
  const lockupH = 156;
  const sheetH = rowH * 3 + lockupH;

  const drawRowMarks = (rowY) => {
    let x = 44;
    const parts = [];
    for (const sz of PREVIEW_SIZES) {
      const body = sz <= 32 ? smallBody : fullBody;
      const scale = sz / 1024;
      const y = rowY + (rowH - sz) / 2;
      parts.push(
        `<g transform="translate(${x} ${y.toFixed(2)}) scale(${scale.toFixed(6)})">${body}</g>`,
      );
      x += sz + 44;
    }
    return parts.join("\n");
  };

  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${sheetW} ${sheetH}" width="${sheetW}" height="${sheetH}">
  <defs>
    <linearGradient id="cs-grad" x1="512" y1="0" x2="512" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#1D5FD6"/>
      <stop offset="100%" stop-color="#133E94"/>
    </linearGradient>
    <pattern id="checker" width="24" height="24" patternUnits="userSpaceOnUse">
      <rect width="24" height="24" fill="#FFFFFF"/>
      <rect width="12" height="12" fill="#E5E7EB"/>
      <rect x="12" y="12" width="12" height="12" fill="#E5E7EB"/>
    </pattern>
  </defs>
  <!-- Row 1: Light background -->
  <rect x="0" y="0" width="${sheetW}" height="${rowH}" fill="#FAFAFB"/>
  ${drawRowMarks(0)}
  <!-- Row 2: Dark background -->
  <rect x="0" y="${rowH}" width="${sheetW}" height="${rowH}" fill="#14161A"/>
  ${drawRowMarks(rowH)}
  <!-- Row 3: Checkerboard background -->
  <rect x="0" y="${rowH * 2}" width="${sheetW}" height="${rowH}" fill="url(#checker)"/>
  ${drawRowMarks(rowH * 2)}
  <!-- Row 4: Horizontal lockups (light left, dark right) -->
  <rect x="0" y="${rowH * 3}" width="${sheetW / 2}" height="${lockupH}" fill="#FAFAFB"/>
  <rect x="${sheetW / 2}" y="${rowH * 3}" width="${sheetW / 2}" height="${lockupH}" fill="#14161A"/>
  <g transform="translate(54 ${rowH * 3 + 26}) scale(0.41)">${lightBody}</g>
  <g transform="translate(${sheetW / 2 + 54} ${rowH * 3 + 26}) scale(0.41)">${darkBody}</g>
</svg>`;
}

// --- Binary header validators (Step 5.2) ---

function parseIcoSizes(buf) {
  const reserved = buf.readUInt16LE(0);
  const type = buf.readUInt16LE(2);
  const count = buf.readUInt16LE(4);
  if (reserved !== 0 || type !== 1) {
    throw new Error(`Invalid ICO header (reserved=${reserved}, type=${type})`);
  }
  const sizes = [];
  for (let i = 0; i < count; i++) {
    const off = 6 + i * 16;
    const w = buf.readUInt8(off) || 256;
    const h = buf.readUInt8(off + 1) || 256;
    sizes.push(`${w}x${h}`);
  }
  return sizes;
}

function validateBmp24(buf, expectedW, expectedH, label) {
  const sig = buf.toString("ascii", 0, 2);
  const w = buf.readInt32LE(18);
  const h = buf.readInt32LE(22);
  const bpp = buf.readUInt16LE(28);
  if (sig !== "BM" || bpp !== 24 || w !== expectedW || Math.abs(h) !== expectedH) {
    throw new Error(
      `BMP validation failed for ${label}: sig=${sig} bpp=${bpp} size=${w}x${h} (expected 24-bit ${expectedW}x${expectedH})`,
    );
  }
}

function validatePngSize(buf, expectedW, expectedH, label) {
  const sig = buf.subarray(0, 8).toString("hex");
  if (sig !== "89504e470d0a1a0a") {
    throw new Error(`Invalid PNG signature for ${label}`);
  }
  const w = buf.readUInt32BE(16);
  const h = buf.readUInt32BE(20);
  if (w !== expectedW || h !== expectedH) {
    throw new Error(
      `PNG size mismatch for ${label}: got ${w}x${h}, expected ${expectedW}x${expectedH}`,
    );
  }
}

function writeAndRecord(filePath, data, spec) {
  ensureDir(filePath);
  fs.writeFileSync(filePath, data);
  recordFile(filePath, spec);
}

async function main() {
  const markFull = readSvg("novadrop-mark.svg");
  const markSmall = readSvg("novadrop-mark-small.svg");
  const markMono = readSvg("novadrop-mark-mono.svg");
  const horizLight = readSvg("novadrop-logo-horizontal-light.svg");
  const horizDark = readSvg("novadrop-logo-horizontal-dark.svg");
  const stacked = readSvg("novadrop-logo-stacked.svg");
  const socialSvg = readSvg("social-preview.svg");

  // A) Windows app_icon.ico + setup.ico (16, 20, 24, 32, 40, 48, 64, 128, 256)
  const appIconPngs = APP_ICON_SIZES.map((sz) =>
    renderSquare(sz <= 32 ? markSmall : markFull, sz).png,
  );
  const appIcoBuf = await pngToIco(appIconPngs);
  const parsedAppSizes = parseIcoSizes(appIcoBuf);
  const expectedAppSizes = APP_ICON_SIZES.map((s) => `${s}x${s}`);
  if (parsedAppSizes.join(",") !== expectedAppSizes.join(",")) {
    throw new Error(
      `app_icon.ico sizes mismatch: got [${parsedAppSizes.join(", ")}], want [${expectedAppSizes.join(", ")}]`,
    );
  }

  writeAndRecord(
    path.join(repoRoot, "app/windows/runner/resources/app_icon.ico"),
    appIcoBuf,
    `ICO [${parsedAppSizes.join(", ")}]`,
  );
  writeAndRecord(
    path.join(repoRoot, "tools/installer/assets/setup.ico"),
    appIcoBuf,
    `ICO [${parsedAppSizes.join(", ")}]`,
  );

  // B) Flutter brand assets
  const mark512 = renderSquare(markFull, 512);
  validatePngSize(mark512.png, 512, 512, "logo-mark-512.png");
  writeAndRecord(
    path.join(repoRoot, "app/assets/brand/logo-mark-512.png"),
    mark512.png,
    `${mark512.width}x${mark512.height} PNG`,
  );

  const hl128 = renderByHeight(horizLight, 128);
  writeAndRecord(
    path.join(repoRoot, "app/assets/brand/logo-horizontal-light.png"),
    hl128.png,
    `${hl128.width}x${hl128.height} PNG`,
  );

  const hd128 = renderByHeight(horizDark, 128);
  writeAndRecord(
    path.join(repoRoot, "app/assets/brand/logo-horizontal-dark.png"),
    hd128.png,
    `${hd128.width}x${hd128.height} PNG`,
  );

  // C) Tray icons (light taskbar = near-black #14171F; dark taskbar = near-white #F3F4F6)
  const monoLightTaskbar = recolorMono(markMono, "#14171F");
  const monoDarkTaskbar = recolorMono(markMono, "#F3F4F6");

  for (const [name, svgSrc] of [
    ["tray_light", monoLightTaskbar],
    ["tray_dark", monoDarkTaskbar],
  ]) {
    const pngs = TRAY_ICO_SIZES.map((sz) => renderSquare(svgSrc, sz).png);
    const ico = await pngToIco(pngs);
    const sizes = parseIcoSizes(ico);
    if (sizes.join(",") !== TRAY_ICO_SIZES.map((s) => `${s}x${s}`).join(",")) {
      throw new Error(`${name}.ico sizes mismatch: ${sizes.join(", ")}`);
    }
    writeAndRecord(
      path.join(repoRoot, `app/assets/tray/${name}.ico`),
      ico,
      `ICO [${sizes.join(", ")}]`,
    );
    const png32 = renderSquare(svgSrc, 32);
    validatePngSize(png32.png, 32, 32, `${name}.png`);
    writeAndRecord(
      path.join(repoRoot, `app/assets/tray/${name}.png`),
      png32.png,
      "32x32 PNG",
    );
  }

  // D) Browser extension icons (full color + greyscale off)
  const markSmallOff = makeMutedGreyVariant(markSmall);
  const markFullOff = makeMutedGreyVariant(markFull);
  for (const sz of EXT_ICON_SIZES) {
    const onPng = renderSquare(sz <= 32 ? markSmall : markFull, sz).png;
    validatePngSize(onPng, sz, sz, `icon-${sz}.png`);
    writeAndRecord(
      path.join(repoRoot, `extension/icons/icon-${sz}.png`),
      onPng,
      `${sz}x${sz} PNG`,
    );

    const offPng = renderSquare(sz <= 32 ? markSmallOff : markFullOff, sz).png;
    validatePngSize(offPng, sz, sz, `icon-off-${sz}.png`);
    writeAndRecord(
      path.join(repoRoot, `extension/icons/icon-off-${sz}.png`),
      offPng,
      `${sz}x${sz} PNG`,
    );
  }

  // E) Installer 24-bit BMP images
  for (const [file, w, h] of [
    ["wizard-large.bmp", 164, 314],
    ["wizard-large@2x.bmp", 328, 628],
  ]) {
    const wizSvg = buildWizardLargeSvg(stacked, w, h);
    const rendered = renderSvgToRgba(wizSvg, { mode: "width", value: w });
    const bmp = encodeBmp24(rendered.width, rendered.height, rendered.pixels, [19, 62, 148]);
    validateBmp24(bmp, w, h, file);
    writeAndRecord(
      path.join(repoRoot, `tools/installer/assets/${file}`),
      bmp,
      `${w}x${h} 24-bit BMP`,
    );
  }

  for (const [file, sz] of [
    ["wizard-small.bmp", 55],
    ["wizard-small@2x.bmp", 110],
  ]) {
    const wizSvg = buildWizardSmallSvg(sz <= 55 ? markSmall : markFull, sz);
    const rendered = renderSquare(wizSvg, sz);
    const bmp = encodeBmp24(rendered.width, rendered.height, rendered.pixels, [255, 255, 255]);
    validateBmp24(bmp, sz, sz, file);
    writeAndRecord(
      path.join(repoRoot, `tools/installer/assets/${file}`),
      bmp,
      `${sz}x${sz} 24-bit BMP`,
    );
  }

  // F) README and web images in docs/images/
  writeAndRecord(path.join(repoRoot, "docs/images/logo.svg"), markFull, "1024x1024 SVG");
  writeAndRecord(
    path.join(repoRoot, "docs/images/logo-horizontal-light.svg"),
    horizLight,
    "horizontal SVG (light)",
  );
  writeAndRecord(
    path.join(repoRoot, "docs/images/logo-horizontal-dark.svg"),
    horizDark,
    "horizontal SVG (dark)",
  );
  writeAndRecord(
    path.join(repoRoot, "docs/images/logo-512.png"),
    mark512.png,
    "512x512 PNG",
  );

  const socialRendered = renderSvgToRgba(socialSvg, { mode: "width", value: 1280 });
  validatePngSize(socialRendered.png, 1280, 640, "social-preview.png");
  writeAndRecord(
    path.join(repoRoot, "docs/images/social-preview.png"),
    socialRendered.png,
    "1280x640 PNG",
  );

  // G) Contact sheet docs/brand/preview.png
  const contactSvg = buildContactSheetSvg(markFull, markSmall, horizLight, horizDark);
  const contactRendered = renderSvgToRgba(contactSvg, { mode: "width", value: 1120 });
  writeAndRecord(
    path.join(repoRoot, "docs/brand/preview.png"),
    contactRendered.png,
    `${contactRendered.width}x${contactRendered.height} PNG (contact sheet)`,
  );

  // H) Linux hicolor icon theme set (16..512 PNG + scalable SVG)
  for (const sz of LINUX_ICON_SIZES) {
    const iconPng = renderSquare(sz <= 32 ? markSmall : markFull, sz).png;
    validatePngSize(iconPng, sz, sz, `linux-hicolor-${sz}.png`);
    writeAndRecord(
      path.join(
        repoRoot,
        `packaging/linux/icons/hicolor/${sz}x${sz}/apps/${LINUX_APP_ID}.png`,
      ),
      iconPng,
      `${sz}x${sz} PNG (hicolor)`,
    );
  }
  writeAndRecord(
    path.join(
      repoRoot,
      `packaging/linux/icons/hicolor/scalable/apps/${LINUX_APP_ID}.svg`,
    ),
    markFull,
    "scalable SVG (hicolor)",
  );

  // Print clean summary table
  const col1 = Math.max(4, ...writtenFiles.map((r) => r.file.length));
  const col2 = Math.max(4, ...writtenFiles.map((r) => r.spec.length));
  console.log(`\n${"FILE".padEnd(col1)}  ${"SIZE / FORMAT".padEnd(col2)}  BYTES`);
  console.log(`${"-".repeat(col1)}  ${"-".repeat(col2)}  -------`);
  for (const r of writtenFiles) {
    console.log(
      `${r.file.padEnd(col1)}  ${r.spec.padEnd(col2)}  ${String(r.bytes).padStart(7)}`,
    );
  }
  console.log(`\nAll ${writtenFiles.length} brand assets generated and validated successfully.`);
}

main().catch((err) => {
  console.error("build-brand failed:", err);
  process.exit(1);
});
