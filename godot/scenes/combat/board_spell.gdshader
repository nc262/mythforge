shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// One lick of flame, or one watching spirit, on a card that faces the reader. Nothing
// moves: the table is one picture until something on it changes.
varying flat vec4 own;       // r = seed, g = 1 for a spirit

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return noise(p) * 0.55 + noise(p * 2.3) * 0.3 + noise(p * 4.9) * 0.15; }

void vertex() { own = INSTANCE_CUSTOM; }

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float y = 1.0 - UV.y;
	float s = own.r * 90.0;
	if (own.g < 0.5) {
		float n = fbm(vec2(x * 2.2 + s, y * 1.7 - s));
		float lick = x + (n - 0.5) * 1.5 * y;                                  // the higher, the further it is blown
		float tip = 0.55 + 0.45 * noise(vec2(lick * 2.6 + s, s));                 // some tongues reach further than others
		float heat = (1.0 - y / tip) * 1.25 - lick * lick * 1.3 + (n - 0.5) * 0.7;
		heat *= smoothstep(0.0, 0.08, y + 0.03) * smoothstep(1.0, 0.75, abs(x));
		vec3 c = mix(vec3(0.62, 0.07, 0.01), vec3(1.0, 0.33, 0.03), smoothstep(0.1, 0.4, heat));
		c = mix(c, vec3(1.0, 0.72, 0.2), smoothstep(0.4, 0.75, heat));
		c = mix(c, vec3(1.0, 0.95, 0.7), smoothstep(0.8, 1.15, heat));
		ALBEDO = c * 1.15;
		ALPHA = smoothstep(0.06, 0.3, heat) * 0.9;
	} else {
		float sway = (fbm(vec2(y * 2.5 + s, s)) - 0.5) * 0.7 * (1.0 - y);          // the hem trails off
		float bx = abs(x + sway);
		float head = length(vec2(x * 0.62, y - 0.8)) - 0.105;
		float wide = mix(0.42, 0.2, smoothstep(0.05, 0.7, y)) + 0.12 * smoothstep(0.5, 0.62, y);
		float body = max(bx * 0.62 - wide * 0.62, y - 0.7 + bx * 0.22);
		float d = min(head, body);
		float hem = smoothstep(0.0, 0.45, y + (noise(vec2(x * 5.0 + s, s)) - 0.5) * 0.3);
		float inside = smoothstep(0.015, -0.015, d);
		float edge = smoothstep(0.06, 0.0, abs(d));
		float halo = smoothstep(0.16, 0.0, d);
		float eyes = smoothstep(0.03, 0.012, length(vec2(abs(x) * 0.62 - 0.04, y - 0.8)));
		ALBEDO = mix(vec3(1.0, 0.78, 0.36), vec3(1.0, 0.96, 0.82), clamp(edge + eyes, 0.0, 1.0)) * 1.1;
		ALPHA = clamp(inside * (0.42 + 0.2 * fbm(vec2(x * 3.0 + s, y * 4.0))) + edge * 0.5 + halo * 0.22 + eyes * inside * 0.6, 0.0, 0.95) * hem;
	}
}
