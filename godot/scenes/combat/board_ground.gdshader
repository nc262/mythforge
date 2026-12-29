shader_type spatial;
// The battlefield's floor: the painted tiles, broken up so they stop repeating,
// with relief from their own light and dark, water that shines, and the grid and
// the squares you can walk to painted ON it, under everything that stands there.
uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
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

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 uv = (at.xz - area.xy) / area.zw;
	vec3 c = texture(paint, uv).rgb;
	vec4 w = texture(wet_map, uv);
	// The painting keeps its detail; how light and what colour the ground is comes from
	// the material. Some worlds painted blue planks and grey snow.
	vec3 t = texture(tint_map, uv).rgb;
	float usual = max(dot(textureLod(paint, uv, 7.0).rgb, vec3(0.33)), 0.02);
	float detail = pow(clamp(dot(c, vec3(0.33)) / usual, 0.2, 2.2), 0.8);
	c = mix(c, t * 0.5 * detail, 0.62);
	// Big soft patches of light and dark, warm and cool: a field, not a tile sheet.
	float big = fbm(at.xz * 0.33);
	float mid = fbm(at.xz * 1.3 + 9.0);
	c = mix(vec3(dot(c, vec3(0.33))), c, 0.86);
	c *= 0.72 + big * 0.5 + (mid - 0.5) * 0.28;
	c *= mix(vec3(0.95, 0.98, 1.06), vec3(1.06, 1.0, 0.92), big);
	// Relief from the painting's own shading.
	vec2 px = 1.6 / vec2(textureSize(paint, 0));
	float l0 = dot(texture(paint, uv).rgb, vec3(0.33));
	float lx = dot(texture(paint, uv + vec2(px.x, 0.0)).rgb, vec3(0.33));
	float lz = dot(texture(paint, uv + vec2(0.0, px.y)).rgb, vec3(0.33));
	vec3 n = normalize(vec3((l0 - lx) * 2.6, 1.0, (l0 - lz) * 2.6));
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
