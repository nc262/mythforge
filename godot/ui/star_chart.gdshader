shader_type canvas_item;
// SPACE HAS NO GROUND. A region is a cloud of its own colour, the rest is dark
// with stars in it, and range rings say this is a chart and not a window.
// Takes the same uniforms as the city's ground.

uniform float aspect = 1.6;
uniform vec4 lamp[8] : source_color;
uniform float lit[8];
uniform vec2 heart[32];
uniform int owner[32];
uniform int hearts = 0;

float h21(vec2 p) { p = fract(p * vec2(233.34, 851.73)); p += dot(p, p + 23.45); return fract(p.x * p.y); }
float vn(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * vn(p); p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p; a *= 0.5; }
	return v;
}
float stars(vec2 q, float n, float rate, float size) {
	vec2 g = q * n, id = floor(g);
	float h = h21(id + n);
	vec2 at = vec2(h21(id + 3.7), h21(id + 9.1)) * 0.7 + 0.15;
	return step(1.0 - rate, h) * smoothstep(size, 0.0, distance(fract(g), at)) * (0.4 + 0.6 * fract(h * 57.0));
}

void fragment() {
	vec2 q = UV * vec2(aspect, 1.0);
	vec2 bend = vec2(fbm(q * 3.0), fbm(q * 3.0 + 17.0)) - 0.47;
	vec3 col = vec3(0.018, 0.026, 0.055);
	float cloud = fbm(q * 3.4 + bend * 1.6);
	for (int i = 0; i < 32; i++) {
		if (i >= hearts) { break; }
		float d = distance(q + bend * 0.45, heart[i] * vec2(aspect, 1.0));
		float near = exp(-d * d * 13.0);
		col += lamp[owner[i]].rgb * near * smoothstep(0.30, 0.80, cloud) * 0.42 * lit[owner[i]];
	}
	col *= 1.0 - 0.45 * smoothstep(0.50, 0.75, fbm(q * 5.0 + 40.0));       // dust lanes
	col += vec3(0.85, 0.92, 1.0) * (stars(q, 95.0, 0.16, 0.13) * 0.55 + stars(q, 34.0, 0.10, 0.075));
	vec2 c = q - vec2(aspect * 0.5, 0.5);
	float ring = abs(fract(length(c) / 0.16) - 0.5);
	float rw = fwidth(length(c) / 0.16);
	col += vec3(0.22, 0.42, 0.55) * 0.20 * (1.0 - smoothstep(rw * 0.5, rw * 1.5, 0.5 - ring));
	float spoke = abs(fract(atan(c.y, c.x) / 6.2831853 * 12.0 + 0.5) - 0.5) / 12.0 * 6.2831853 * length(c);
	col += vec3(0.22, 0.42, 0.55) * 0.13 * (1.0 - smoothstep(0.0, fwidth(q.x) * 1.4, spoke)) * step(0.08, length(c));
	COLOR = vec4(col, 1.0);
}
