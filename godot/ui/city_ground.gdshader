shader_type canvas_item;
// THE CITY'S GROUND: lit streets under the blocks, black water beyond the quay.
// Same height field as every other chart, so the harbour is where the engine
// thinks it is.

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform float sea_level = 0.5;
uniform float aspect = 1.6;
uniform float block = 0.046;   // one dock, in map heights
uniform float night = 1.0;
uniform vec4 street : source_color = vec4(0.8, 0.78, 0.72, 1.0);
uniform vec4 water : source_color = vec4(0.5, 0.7, 0.8, 1.0);
uniform vec4 lamp[8] : source_color;
uniform float lit[8];
uniform vec2 heart[32];
uniform int owner[32];
uniform int hearts = 0;

float hash21(vec2 p) {
	p = fract(p * vec2(233.34, 851.73));
	p += dot(p, p + 23.45);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float h_smooth(vec2 uv) {
	vec2 ts = vec2(textureSize(height_tex, 0));
	vec2 t = uv * ts - 0.5;
	vec2 i = floor(t);
	vec2 f = fract(t);
	f = f * f * (3.0 - 2.0 * f);
	return texture(height_tex, (i + 0.5 + f) / ts).r;
}

void fragment() {
	vec2 q = UV * vec2(aspect, 1.0);
	int best = 0;
	float bd = 1e9;
	for (int i = 0; i < 32; i++) {
		if (i >= hearts) { break; }
		float dd = distance(q, heart[i] * vec2(aspect, 1.0));
		if (dd < bd) { bd = dd; best = owner[i]; }
	}
	vec3 glow = lamp[best].rgb;
	float on = mix(0.10, 1.0, lit[best]);
	// QUAYS, NOT COASTS. The field is read once per dock-sized cell along the two
	// street directions, so water in a city has straight edges and square basins.
	vec2 iso = vec2(q.x / 0.894 + q.y / 0.447, q.y / 0.447 - q.x / 0.894) * 0.5;
	vec2 cell = floor(iso / block);
	vec2 mid = (cell + 0.5) * block;
	vec2 at = vec2((mid.x - mid.y) * 0.894, (mid.x + mid.y) * 0.447);
	float wet = step(h_smooth(at / vec2(aspect, 1.0)), sea_level);
	vec3 col = vec3(0.020, 0.028, 0.055);
	if (wet < 0.5) {
		col += glow * (0.13 + 0.17 * vnoise(q * 7.0)) * on;
	} else {
		col = vec3(0.018, 0.050, 0.092);
		// Black water, broken horizontal ripples of the shore's light.
		float rip = vnoise(vec2(q.x * 26.0, q.y * 210.0 + TIME * 0.35));
		col += glow * smoothstep(0.62, 0.95, rip) * 0.30 * on;
	}
	if (night < 0.5) {
		float stir = vnoise(vec2(q.x * 22.0, q.y * 150.0 + TIME * 0.25));
		col = wet > 0.5 ? water.rgb * (0.92 + 0.20 * smoothstep(0.55, 0.95, stir))
			: street.rgb * (0.93 + 0.12 * vnoise(q * 9.0));
	}
	COLOR = vec4(col, 1.0);
}
