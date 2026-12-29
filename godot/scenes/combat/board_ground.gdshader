shader_type spatial;
// The battlefield's floor: the painted materials at their full sharpness, each kind of
// ground growing into the next one where nobody built it, with relief from their own light and dark, water that shines, and the grid and
// the squares you can walk to painted ON it, under everything that stands there.
uniform sampler2DArray mats : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kinds : filter_nearest, repeat_disable;      // which of them each square is
uniform sampler2D tint_map : source_color, filter_linear, repeat_disable;   // the colour each kind of ground should be
uniform sampler2D wet_map : filter_linear, repeat_disable;      // r = water, g = a hole
uniform sampler2D reach : filter_nearest, hint_default_black;
uniform sampler2D zone : source_color, filter_nearest, hint_default_transparent;   // a spell that stays, in its own colour
uniform vec4 area;                               // x, z, width, depth of the painted floor
uniform vec2 field;                              // the squares that count
uniform vec3 line : source_color;
uniform float fill = 0.09;                       // how strongly the squares inside it are tinted
uniform float low = 1.0;                         // how lit the lowest ground is, where some is higher
uniform vec3 lamp : source_color;
varying vec3 at;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return noise(p) * 0.5 + noise(p * 2.1) * 0.3 + noise(p * 4.3) * 0.2; }

// How many squares each picture covers, so a leaf is leaf-sized and a flagstone is not a tile.
const float SPAN[24] = float[24](2.4, 3.0, 3.2, 3.4, 2.6, 2.2, 3.0, 5.0, 5.0, 2.4, 2.6, 4.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 4.0, 2.0, 2.0, 2.0, 5.0, 4.0);

int kind_at(ivec2 q) { return int(round(texelFetch(kinds, clamp(q, ivec2(0), ivec2(area.zw) - 1), 0).r * 255.0)); }

// Laid by hand: planks, flagstones, cobbles, decks, asphalt, old tiles. They stop at a line.
bool built(int k) { return k == 2 || k == 3 || k == 4 || k == 11 || k == 22 || k == 23; }

vec3 sheet(int k, vec2 p, vec2 dx, vec2 dy) {
	p /= SPAN[k];
	dx /= SPAN[k];
	dy /= SPAN[k];
	// Each strip of boards, or course of stone, starts somewhere else along its length.
	if (k == 2) { p.y += floor(p.x) * 0.37; } else if (built(k)) { p.x += floor(p.y) * 0.37; }
	if (built(k)) { return textureGrad(mats, vec3(p, float(k)), dx, dy).rgb; }
	// What grew there never repeats: patches of the same picture, each from another corner of it.
	float w = noise(p * 1.3 + float(k)) * 8.0;
	float i = floor(w);
	float f = w - i;
	vec3 a = textureGrad(mats, vec3(p + sin(vec2(3.0, 7.0) * i), float(k)), dx, dy).rgb;
	vec3 b = textureGrad(mats, vec3(p + sin(vec2(3.0, 7.0) * (i + 1.0)), float(k)), dx, dy).rgb;
	return mix(a, b, smoothstep(0.2, 0.8, f - 0.1 * dot(a - b, vec3(1.0))));
}

// The colour of the ground at `p`, and how high it stands there, 0..1.
vec3 ground(vec2 p, out float high) {
	vec2 dx = dFdx(at.xz);
	vec2 dy = dFdy(at.xz);
	vec2 q = p - area.xy;
	int own = kind_at(ivec2(floor(q)));
	if (built(own)) {
		vec3 one = sheet(own, p, dx, dy);
		high = dot(one, vec3(0.33));
		return one;
	}
	q += (vec2(fbm(p * 1.7), fbm(p * 1.7 + 31.0)) - 0.5) * 0.9 - 0.5;
	ivec2 base = ivec2(floor(q));
	vec2 f = fract(q);
	vec3 sum = vec3(0.0);
	float all = 0.0;
	high = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 d = ivec2(i % 2, i / 2);
		int k = kind_at(base + d);
		if (built(k)) { k = own; }
		float share = mix(1.0 - f.x, f.x, float(d.x)) * mix(1.0 - f.y, f.y, float(d.y));
		vec3 one = sheet(k, p, dx, dy);
		float up = dot(one, vec3(0.33));
		float say = pow(share * (0.4 + up), 4.0) + 1e-5;      // what stands higher shows through first
		sum += one * say;
		high += up * say;
		all += say;
	}
	high /= all;
	return sum / all;
}

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 uv = (at.xz - area.xy) / area.zw;
	vec4 w = texture(wet_map, uv);
	float h0;
	vec3 c = ground(at.xz, h0);
	// The colour each world gives its ground, over the painting's own.
	vec3 t = texture(tint_map, uv).rgb;
	c = mix(c, t * dot(c, vec3(0.33)) * 1.7, 0.3);
	// Big soft patches of light and dark, warm and cool: a field, not a tile sheet.
	float big = fbm(at.xz * 0.33);
	float mid = fbm(at.xz * 1.3 + 9.0);
	c = mix(vec3(dot(c, vec3(0.33))), c, 0.86);
	c *= 0.72 + big * 0.5 + (mid - 0.5) * 0.28;
	c *= mix(vec3(0.95, 0.98, 1.06), vec3(1.06, 1.0, 0.92), big);
	// Relief from the painting's own shading.
	float hx;
	float hz;
	ground(at.xz + vec2(0.016, 0.0), hx);
	ground(at.xz + vec2(0.0, 0.016), hz);
	vec3 n = normalize(vec3((h0 - hx) * 3.0, 1.0, (h0 - hz) * 3.0));
	float rough = 0.93;
	if (w.r > 0.05) {
		float a = noise(at.xz * vec2(2.2, 5.0)) - 0.5;
		float b = noise(at.zx * vec2(4.0, 2.0) + 4.0) - 0.5;
		n = normalize(mix(n, vec3(a * 0.7, 1.0, b * 0.7), min(1.0, w.r * 1.6)));
		c = mix(c, vec3(0.05, 0.17, 0.24) + c * 0.25, w.r * 0.8);
		c += vec3(0.5, 0.62, 0.66) * smoothstep(0.24, 0.42, a + b) * w.r * 0.5;
		rough = mix(rough, 0.12, w.r);
	}
	c *= 1.0 - w.g * 0.92;
	c *= low + at.y * 0.42;                      // the higher, the lighter: the eye reads that first
	// The world goes on past the field, but quietly.
	vec2 past = max(max(-at.xz, at.xz - field), vec2(0.0));
	float out_by = max(past.x, past.y);
	c *= 1.0 - smoothstep(0.0, 2.6, out_by) * 0.75;
	vec3 own = vec3(0.0);
	if (out_by <= 0.0) {
		vec2 g = fract(at.xz);
		vec2 edge = min(g, 1.0 - g);
		vec2 fw = fwidth(at.xz);
		float grid = 1.0 - min(smoothstep(0.0, fw.x * 1.4, edge.x), smoothstep(0.0, fw.y * 1.4, edge.y));
		c = mix(c, c * 0.45, grid * 0.5);
		vec4 z = texture(zone, at.xz / field);
		if (z.a > 0.5) {
			float lit = fbm(at.xz * 2.4);
			c = mix(c, z.rgb, 0.12 + 0.22 * lit);
			own = z.rgb * 0.2 * lit * lit;
		}
		// Where you can walk: a faint wash, and one line round the outside of it.
		if (texture(reach, at.xz / field).r > 0.5) {
			vec2 to = sign(g - 0.5);
			float side_x = texture(reach, (at.xz + vec2(to.x, 0.0)) / field).r * step(0.0, at.x + to.x) * step(at.x + to.x, field.x);
			float side_z = texture(reach, (at.xz + vec2(0.0, to.y)) / field).r * step(0.0, at.z + to.y) * step(at.z + to.y, field.y);
			float rim = max((1.0 - side_x) * (1.0 - smoothstep(0.05, 0.08, edge.x)), (1.0 - side_z) * (1.0 - smoothstep(0.05, 0.08, edge.y)));
			c = mix(c, line, fill + rim * 0.6);
			own += line * (fill * 0.25 + rim * 0.25);
		}
	}
	ALBEDO = c;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	EMISSION = own;
}
