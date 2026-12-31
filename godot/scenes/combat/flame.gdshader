shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// One flame on one card that turns to face you: a candle's, or with `wild` at 1 a tongue of a fire.
instance uniform vec4 ink : source_color = vec4(1.0, 0.64, 0.31, 1.0);
instance uniform float wild = 0.0;
varying flat float seed;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.0) * 0.3 + noise(p * 4.3 + 3.0) * 0.15; }

void vertex() {
	vec3 mid = MODEL_MATRIX[3].xyz;
	seed = fract(dot(mid, vec3(0.137, 0.311, 0.217))) * 50.0;
	vec3 to = normalize((INV_VIEW_MATRIX[3].xyz - mid) * vec3(1.0, 0.0, 1.0) + vec3(0.0001));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), to));
	// Seen from above it leans back, or it would be a line.
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[1].xyz, 0.35));
	vec2 big = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	vec3 at = mid + side * VERTEX.x * big.x + up * (VERTEX.y + 0.5) * big.y;
	MODELVIEW_MATRIX = VIEW_MATRIX;
	VERTEX = at;
}

void fragment() {
	float y = 1.0 - UV.y;
	float x = UV.x * 2.0 - 1.0;
	float t = TIME + seed;
	float sway = (noise(vec2(t * 1.1, seed)) - 0.5) * 0.35 + (noise(vec2(t * 4.0 - y * 2.0, seed + 9.0)) - 0.5) * 0.3;
	x += sway * y * y * (1.0 + wild);
	x += (fbm(vec2(x * 2.0 + seed, y * 2.6 - t * 2.4)) - 0.5) * wild * 1.3 * y;
	float tall = 0.86 + 0.14 * noise(vec2(t * 3.0, seed + 3.0)) - wild * 0.35 * noise(vec2(t * 2.2, seed + 5.0));
	float h = y / tall;
	float wide = 1.55 * pow(max(h, 0.0), 0.5) * pow(max(1.0 - h, 0.0), mix(0.95, 0.75, wild)) * mix(0.62, 0.9, wild);
	float in_it = 1.0 - smoothstep(0.35, 1.0, abs(x) / max(wide, 0.001));
	in_it *= step(h, 1.0);
	if (wild > 0.0) { in_it *= mix(1.0, smoothstep(0.25, 0.62, fbm(vec2(x * 2.4 + seed, y * 2.2 - t * 1.7)) + (1.0 - h) * 0.35), wild); }
	float core = in_it * in_it * (1.0 - h * 0.6);
	vec3 col = mix(ink.rgb * vec3(1.0, 0.62, 0.42), mix(ink.rgb, vec3(1.0, 0.93, 0.74), 0.6), core);
	col = mix(vec3(0.12, 0.25, 0.9) * 0.5, col, smoothstep(0.02, 0.22, h + wild));      // blue at the wick
	ALBEDO = col * mix(4.2, 0.75, wild);
	ALPHA = in_it * mix(1.0, 0.75, wild);
}
