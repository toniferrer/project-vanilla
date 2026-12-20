import { readFileSync, writeFileSync } from 'node:fs';
import { deflateSync, inflateSync } from 'node:zlib';

const worldSize = 14;
const pixelsPerUnit = 4;
const tile = worldSize * pixelsPerUnit;
const columns = 9;
const width = tile * columns;
const height = tile * 3;
const pixels = Buffer.alloc((width * 4 + 1) * height);
const outline = [41, 55, 70];
const accents = [[140, 210, 205], [243, 207, 128], [188, 169, 233]];
const sprite = readSprite(new URL('../inhabitants/pedestrian_sprite_v2.png', import.meta.url));

function readSprite(url) {
	const png = readFileSync(url);
	const width = png.readUInt32BE(16);
	const height = png.readUInt32BE(20);
	if (!png.subarray(24, 29).equals(Buffer.from([8, 6, 0, 0, 0]))) {
		throw new Error('El sprite debe ser un PNG RGBA de 8 bits sin entrelazado.');
	}
	const chunks = [];
	for (let offset = 8; offset < png.length;) {
		const size = png.readUInt32BE(offset);
		if (png.toString('ascii', offset + 4, offset + 8) === 'IDAT') {
			chunks.push(png.subarray(offset + 8, offset + 8 + size));
		}
		offset += size + 12;
	}
	const data = inflateSync(Buffer.concat(chunks));
	const stride = width * 4;
	const rgba = Buffer.alloc(stride * height);
	let left = width, top = height, right = 0, bottom = 0;
	for (let y = 0; y < height; y++) {
		const row = y * (stride + 1);
		const filter = data[row];
		for (let x = 0; x < stride; x++) {
			const index = y * stride + x;
			const a = x >= 4 ? rgba[index - 4] : 0;
			const b = y > 0 ? rgba[index - stride] : 0;
			const c = y > 0 && x >= 4 ? rgba[index - stride - 4] : 0;
			let predictor = 0;
			switch (filter) {
				case 1: predictor = a; break;
				case 2: predictor = b; break;
				case 3: predictor = (a + b) >> 1; break;
				case 4: predictor = paeth(a, b, c); break;
			}
			rgba[index] = data[row + 1 + x] + predictor;
			if (x % 4 === 3 && rgba[index] >= 128) {
				const column = x >> 2;
				left = Math.min(left, column);
				right = Math.max(right, column);
				top = Math.min(top, y);
				bottom = Math.max(bottom, y);
			}
		}
	}
	if (left > right || top > bottom) throw new Error('El sprite está vacío.');
	return { rgba, stride, width, height, left, top, right, bottom };
}

function paeth(left, above, diagonal) {
	const prediction = left + above - diagonal;
	const a = Math.abs(prediction - left);
	const b = Math.abs(prediction - above);
	const c = Math.abs(prediction - diagonal);
	if (a <= b && a <= c) return left;
	return b <= c ? above : diagonal;
}

function sampleSprite(x, y) {
	const sx = Math.floor(sprite.left + (x + 2.6) / 5.2 * (sprite.right - sprite.left + 1));
	const sy = Math.floor(sprite.top + (y + 4.5) / 7.3 * (sprite.bottom - sprite.top + 1));
	if (sx < 0 || sx >= sprite.width || sy < 0 || sy >= sprite.height) return [0, 0, 0, 0];
	const offset = sy * sprite.stride + sx * 4;
	return sprite.rgba.subarray(offset, offset + 4);
}

function circle(x, y, radius) {
	return (px, py) => (px - x) ** 2 + (py - y) ** 2 <= radius ** 2;
}

function line(ax, ay, bx, by, width) {
	const dx = bx - ax;
	const dy = by - ay;
	const lengthSquared = dx * dx + dy * dy;
	const halfWidthTimesLength = width * Math.sqrt(lengthSquared) / 2;
	return (x, y) => {
		const px = x - ax;
		const py = y - ay;
		const along = px * dx + py * dy;
		return along >= 0 && along <= lengthSquared
			&& Math.abs(px * dy - py * dx) <= halfWidthTimesLength;
	};
}

const shadow = line(-1.7, 3, 1.7, 3, 1.5);

function accessories(kind, accent) {
	if (kind === 0) {
		return [
			[circle(0, -3.65, 1.25), accent],
			[line(-1.25, -3.35, 1.5, -3.35, 0.65), accent.map(channel => channel * 0.77)],
		];
	}
	if (kind === 1) {
		return [
			[line(-1.25, -0.85, 1.3, 0.9, 0.75), outline],
			[circle(1.35, 0.95, 1), outline],
			[circle(1.35, 0.95, 0.7), accent],
		];
	}
	return [
		[line(-1.25, -1.25, 1.15, -1.15, 0.8), accent],
		[line(0.65, -1.05, 1.1, 0.1, 0.7), accent],
	];
}

function setPixel(x, y, channels) {
	const offset = y * (width * 4 + 1) + 1 + x * 4;
	for (let channel = 0; channel < 4; channel++) {
		pixels[offset + channel] = Math.round(channels[channel]);
	}
}

for (let variant = 0; variant < columns; variant++) {
	const layers = accessories(Math.floor(variant / 3), accents[variant % 3]).reverse();
	for (let y = 0; y < tile; y++) {
		for (let x = 0; x < tile; x++) {
			const base = [0, 0, 0, 0];
			let mask = 0;
			let shadowCoverage = 0;
			for (let sy = 0; sy < 4; sy++) {
				for (let sx = 0; sx < 4; sx++) {
					const px = (x + (sx + 0.5) / 4) / pixelsPerUnit - worldSize / 2;
					const py = (y + (sy + 0.5) / 4) / pixelsPerUnit - worldSize / 2;
					const top = layers.find(([inside]) => inside(px, py));
					const [r, g, b, alpha] = top ? [...top[1], 255] : sampleSprite(px, py);
					const coverage = alpha / (255 * 16);
					base[3] += alpha / 16;
					if (!top && (py > -1.05 || (py > -2.2 && b > r))) {
						// La luz del tejido modula el color de ropa asignado por el juego.
						const light = (r + 2 * g + b) / 4;
						mask += Math.min(255, light * 2.3) * coverage;
						const highlight = Math.max(0, light - 100) * coverage;
						for (let c = 0; c < 3; c++) base[c] += highlight;
					} else {
						base[0] += r * coverage;
						base[1] += g * coverage;
						base[2] += b * coverage;
					}
					if (variant === 0 && shadow(px, py)) shadowCoverage += 0.25 / 16;
				}
			}
			setPixel(variant * tile + x, y, base);
			setPixel(variant * tile + x, y + tile, [mask, 0, 0, 255]);
			if (variant === 0) {
				setPixel(x, y + tile * 2, [25.5, 40.8, 56.1, 255].map(channel => channel * shadowCoverage));
			}
		}
	}
}

// PNG RGBA sin dependencias externas.
function chunk(type, data) {
	const name = Buffer.from(type, 'ascii');
	const payload = Buffer.concat([name, data]);
	let crc = 0xffffffff;
	for (const byte of payload) {
		crc ^= byte;
		for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
	}
	const header = Buffer.alloc(4);
	const checksum = Buffer.alloc(4);
	header.writeUInt32BE(data.length);
	checksum.writeUInt32BE((crc ^ 0xffffffff) >>> 0);
	return Buffer.concat([header, payload, checksum]);
}

const header = Buffer.alloc(13);
header.writeUInt32BE(width, 0);
header.writeUInt32BE(height, 4);
header[8] = 8;
header[9] = 6;
writeFileSync(new URL('../inhabitants/pedestrian_atlas.png', import.meta.url), Buffer.concat([
	Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
	chunk('IHDR', header),
	chunk('IDAT', deflateSync(pixels)),
	chunk('IEND', Buffer.alloc(0)),
]));
