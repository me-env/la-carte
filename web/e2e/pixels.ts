import type { Page } from "@playwright/test";
import { inflateSync } from "node:zlib";

// Pixel reads on Playwright screenshots (spec 057 QA: edge fades, feather depth). A minimal PNG decoder (8-bit RGB /
// RGBA, non-interlaced: what Chromium and WebKit screenshots are), so no image dependency is needed.

export type Pixels = { width: number; height: number; scale: number; at: (x: number, y: number) => number[] };

function decode(png: Buffer): { width: number; height: number; channels: number; data: Buffer } {
  let pos = 8;
  let width = 0;
  let height = 0;
  let channels = 0;
  const idat: Buffer[] = [];
  while (pos < png.length) {
    const len = png.readUInt32BE(pos);
    const type = png.toString("ascii", pos + 4, pos + 8);
    const body = png.subarray(pos + 8, pos + 8 + len);
    if (type === "IHDR") {
      width = body.readUInt32BE(0);
      height = body.readUInt32BE(4);
      const depth = body[8];
      const colour = body[9];
      if (depth !== 8 || body[12] !== 0 || (colour !== 2 && colour !== 6))
        throw new Error(`unsupported PNG (depth ${depth}, colour ${colour}, interlace ${body[12]})`);
      channels = colour === 6 ? 4 : 3;
    } else if (type === "IDAT") idat.push(body);
    else if (type === "IEND") break;
    pos += 12 + len;
  }
  const raw = inflateSync(Buffer.concat(idat));
  const stride = width * channels;
  const data = Buffer.alloc(stride * height);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)]!;
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    for (let x = 0; x < stride; x++) {
      const a = x >= channels ? data[y * stride + x - channels]! : 0;
      const b = y > 0 ? data[(y - 1) * stride + x]! : 0;
      const c = x >= channels && y > 0 ? data[(y - 1) * stride + x - channels]! : 0;
      let v = line[x]!;
      if (filter === 1) v += a;
      else if (filter === 2) v += b;
      else if (filter === 3) v += (a + b) >> 1;
      else if (filter === 4) {
        const p = a + b - c;
        const pa = Math.abs(p - a);
        const pb = Math.abs(p - b);
        const pc = Math.abs(p - c);
        v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
      data[y * stride + x] = v & 255;
    }
  }
  return { width, height, channels, data };
}

/** A screenshot of `clip` (CSS px); `at(x, y)` reads RGB at CSS coordinates relative to the clip (device-pixel exact:
 *  pass fractional coordinates to address a device pixel). */
export async function grab(page: Page, clip: { x: number; y: number; width: number; height: number }) {
  const png = await page.screenshot({ clip, caret: "initial" });
  const img = decode(png);
  const scale = img.width / clip.width;
  return {
    width: img.width,
    height: img.height,
    scale,
    at: (x: number, y: number) => {
      const px = Math.min(img.width - 1, Math.max(0, Math.floor(x * scale)));
      const py = Math.min(img.height - 1, Math.max(0, Math.floor(y * scale)));
      const i = (py * img.width + px) * img.channels;
      return [img.data[i]!, img.data[i + 1]!, img.data[i + 2]!];
    },
  } satisfies Pixels;
}

/** "rgb(249, 250, 245)" → [249, 250, 245]. */
export const rgbOf = (css: string) => css.match(/\d+/g)!.slice(0, 3).map(Number);

/** Largest channel difference. */
export const delta = (a: number[], b: number[]) => Math.max(...a.map((v, i) => Math.abs(v - b[i]!)));
