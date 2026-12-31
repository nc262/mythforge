shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// What is on the other side of the battle room's windows, and on its screens. Drawn far away:
// it slides behind the frame as you walk round the table. `kind` is VIEWS in room_sets.gd.
uniform int kind = 0;
uniform vec3 ink : source_color = vec3(0.09, 0.16, 0.29);   // the sky the player chose
uniform vec2 size = vec2(15.0, 46.0);
uniform float across = 0.0;      // where this window stands in the row of them, in inches
uniform float bright = 1.0;
varying vec3 here;
varying vec3 eye;

// Not the usual one with a sine: that is a little different on each side of a cell, and it shows.
float hash(vec2 p) {
	vec3 q = fract(p.xyx * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; }
	return v;
}
float inside(float edge, float x) { return smoothstep(edge + 0.004, edge - 0.004, x); }

// A row of roofs: x is how high the one here is, y where in it we are, z which one.
vec3 roofs(float u, float wide, float low, float high, float seed) {
	float c = floor(u / wide);
	return vec3(low + (high - low) * hash(vec2(c, seed)), fract(u / wide), c);
}
// Lit windows on a wall: 1 where one is lit.
float lit(vec2 p, vec2 cell, float seed, float share) {
	vec2 c = floor(p / cell);
	vec2 f = fract(p / cell);
	float on = step(1.0 - share, hash(c + seed)) * step(0.02, hash(c + seed + floor(TIME * 0.05)));
	return on * step(0.25, f.x) * step(f.x, 0.75) * step(0.25, f.y) * step(f.y, 0.72);
}
float rain(vec2 p) {
	vec2 q = vec2(p.x * 190.0 + p.y * 9.0, p.y * 5.0 + TIME * 5.0);
	return step(0.93, hash(floor(vec2(q.x, q.y + hash(vec2(floor(q.x), 3.0)) * 9.0)))) * 0.13;
}

vec3 night(vec2 p) { return mix(ink * 1.7, ink * 0.25, clamp(p.y, 0.0, 1.0)); }
vec3 moon(vec2 p, vec2 at, vec3 col) {
	float d = length(p - at);
	return col * (smoothstep(0.075, 0.068, d) * (0.75 + 0.35 * noise(p * 30.0)) + 0.16 * exp(-d * 7.0));
}

vec3 hills(vec2 p) {
	vec3 c = night(p) + moon(p, vec2(0.28, 0.78), vec3(1.0, 0.95, 0.8));
	float cloud = smoothstep(0.5, 0.85, fbm(p * vec2(2.2, 5.0) + vec2(TIME * 0.012, 0.0)));
	c = mix(c, ink * 2.4, cloud * 0.5);
	c = mix(c, ink * 0.85, inside(0.36 + 0.13 * noise(vec2(p.x * 3.0, 1.0)), p.y));
	float keep = 0.0;
	for (int i = 0; i < 5; i++) {
		float x = -0.42 + float(i) * 0.075;
		float h = 0.5 + 0.13 * hash(vec2(float(i), 5.0));
		float w = 0.02 + 0.012 * hash(vec2(float(i), 8.0));
		keep = max(keep, step(abs(p.x - x), w) * step(p.y, h));
		keep = max(keep, step(abs(p.x - x), (h + 0.09 - p.y) * 0.35) * step(h, p.y));
	}
	keep = max(keep, step(abs(p.x + 0.27), 0.17) * step(p.y, 0.46));
	c = mix(c, ink * 0.3, keep);
	c += keep * lit(p, vec2(0.03, 0.045), 4.0, 0.3) * vec3(1.0, 0.6, 0.2) * step(p.y, 0.55);
	return mix(c, ink * 0.22, inside(0.2 + 0.14 * fbm(vec2(p.x * 5.0, 9.0)), p.y));
}

vec3 city(vec2 p) {
	vec3 c = mix(ink * 1.2 + vec3(0.25, 0.03, 0.2), ink * 0.3, clamp(p.y * 1.1, 0.0, 1.0));
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		vec3 r = roofs(p.x + f * 3.7, 0.24 - f * 0.02 + 0.03 * f * f, 0.55 - f * 0.17, 0.98 - f * 0.27, f + 2.0);
		if (p.y < r.x) {
			float near = 0.35 + f * 0.3;
			c = mix(c, vec3(0.012, 0.016, 0.03), near);
			vec3 tint = mix(vec3(0.2, 0.8, 1.0), vec3(1.0, 0.55, 0.25), step(0.55, hash(vec2(r.z, f))));
			c += lit(p + vec2(f * 3.7, 0.0), vec2(0.026, 0.03) * (1.0 + f * 0.35), f * 7.0, 0.34) * tint * near;
			float sign_ = step(0.62, hash(vec2(r.z, f + 5.0))) * step(abs(r.y - 0.8), 0.055) * step(r.x - 0.32, p.y) * step(p.y, r.x - 0.06);
			vec3 neon = mix(vec3(1.0, 0.1, 0.55), vec3(0.1, 0.95, 1.0), step(0.5, hash(vec2(r.z, f + 9.0))));
			float hum = step(0.06, hash(vec2(floor(TIME * 9.0), r.z))) * (0.55 + 0.45 * step(0.35, fract(p.y * 26.0)));
			c += sign_ * neon * 1.6 * hum * near;
			c += step(r.x - 0.006, p.y) * neon * 0.5 * near;
		}
	}
	for (int i = 0; i < 4; i++) {      // cars between the towers
		float f = float(i);
		float way = mod(f, 2.0) * 2.0 - 1.0;
		vec2 q = p - vec2(fract(TIME * (0.05 + 0.02 * f) + f * 0.31) * 3.0 * way - 1.5 * way, 0.46 + 0.1 * f + 0.01 * sin(TIME + f));
		c += (way > 0.0 ? vec3(1.0, 0.25, 0.2) : vec3(0.8, 0.95, 1.0)) * exp(-dot(q * vec2(40.0, 120.0), q * vec2(40.0, 120.0))) * 2.5;
	}
	return c + rain(p) * vec3(0.5, 0.75, 1.0);
}

vec3 stars(vec2 p) {
	vec2 q = p + vec2(TIME * 0.004, 0.0);
	vec3 c = vec3(0.004, 0.006, 0.014) + ink * 0.5 * pow(fbm(q * 3.0), 3.0) * 4.0;
	for (int i = 0; i < 3; i++) {
		vec2 g = q * (22.0 + 17.0 * float(i));
		vec2 id = floor(g);
		float d = length(fract(g) - 0.5 - 0.3 * (vec2(hash(id), hash(id + 3.0)) - 0.5));
		c += step(0.86, hash(id + float(i))) * smoothstep(0.12, 0.0, d) * (0.6 + 0.4 * sin(TIME * 2.0 + hash(id) * 40.0));
	}
	vec2 o = (p - vec2(0.48, 0.3)) / 0.33;
	float r = length(o);
	c += vec3(0.25, 0.6, 1.0) * 0.5 * exp(-max(r - 1.0, 0.0) * 14.0) * step(1.0, r);
	if (r < 1.0) {
		vec3 n = vec3(o, sqrt(1.0 - r * r));
		float land = fbm(vec2(n.x / (0.4 + n.z) * 1.6 + TIME * 0.012, n.y * 3.0));
		vec3 g = mix(vec3(0.03, 0.16, 0.34), vec3(0.35, 0.27, 0.16), smoothstep(0.5, 0.56, land));
		g = mix(g, vec3(0.8), smoothstep(0.52, 0.75, fbm(vec2(n.x * 3.0 + TIME * 0.02, n.y * 7.0))) * 0.8);
		c = g * smoothstep(-0.15, 0.7, dot(n, normalize(vec3(-0.6, 0.55, 0.5)))) * 1.3 + vec3(0.2, 0.5, 1.0) * pow(r, 7.0) * 0.35;
	}
	return c;
}

vec3 chimneys(vec2 p) {
	vec3 c = mix(ink + vec3(0.32, 0.15, 0.05), ink * 0.45, clamp(p.y, 0.0, 1.0));
	vec2 a = p - vec2(fract(TIME * 0.006) * 3.4 - 1.7, 0.8 + 0.012 * sin(TIME * 0.5));      // an airship
	float hull = step(length(a * vec2(1.0, 3.2)), 0.17);
	float car = step(abs(a.x), 0.05) * step(abs(a.y + 0.068), 0.014);
	c = mix(c, vec3(0.07, 0.045, 0.035) + 0.12 * vec3(1.0, 0.6, 0.3) * smoothstep(0.05, -0.05, a.y), max(hull, car));
	c += car * step(0.5, fract(a.x * 60.0)) * vec3(1.0, 0.7, 0.3);
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		vec3 r = roofs(p.x + f * 2.3, 0.3 + 0.05 * f, 0.4 - f * 0.12, 0.6 - f * 0.13, f + 21.0);
		float stack = step(abs(r.y - 0.72), 0.075 - 0.03 * (p.y - r.x)) * step(p.y, r.x + 0.2);
		float near = 0.45 + 0.27 * f;
		float puff = fbm(vec2(p.x * 7.0 - TIME * 0.05, p.y * 5.0 - TIME * 0.16) + f * 5.0);
		float plume = smoothstep(0.34, 0.8, puff) * smoothstep(0.22, 0.0, abs(r.y - 0.72 - (p.y - r.x - 0.2) * 0.9) * 0.5) * smoothstep(r.x + 0.19, r.x + 0.26, p.y);
		c = mix(c, vec3(0.24, 0.17, 0.13), plume * 0.6);
		if (p.y < r.x || stack > 0.5) { c = mix(c, vec3(0.03, 0.02, 0.018), near); }
		if (p.y < r.x) { c += lit(p + vec2(f * 2.3, 0.0), vec2(0.036, 0.05), f * 3.0 + 1.0, 0.4) * vec3(1.0, 0.58, 0.2) * near; }
	}
	return c;
}

vec3 sea(vec2 p) {
	float roll = sin(TIME * 0.55) * 0.02;
	p = vec2(p.x + p.y * roll, p.y + 0.03 * sin(TIME * 0.7) + p.x * roll * 1.5);      // it is we who rock
	float line = 0.46;
	vec3 c = night(vec2(p.x, (p.y - line) * 1.6)) + moon(p, vec2(0.05, 0.8), vec3(1.0, 0.93, 0.78));
	c = mix(c, ink * 2.2, smoothstep(0.5, 0.8, fbm(p * vec2(1.6, 6.0) + vec2(TIME * 0.01, 0.0))) * 0.5);
	c = mix(c, ink * 0.5, inside(line + 0.05 * noise(vec2(p.x * 6.0, 2.0)) * smoothstep(0.1, 0.5, p.x), p.y));      // a coast
	if (p.y < line) {
		float far = 0.02 / (line - p.y + 0.02);
		vec2 w = vec2(p.x * 14.0 * (0.25 + far), 1.6 / (line - p.y + 0.035));
		float swell = fbm(vec2(w.x + TIME * 0.12, w.y + TIME * 0.5));
		c = mix(ink * 0.35, ink * 1.5, swell);
		float path = exp(-abs(p.x - 0.05) * mix(5.0, 16.0, far));
		c += vec3(1.0, 0.88, 0.65) * path * smoothstep(0.5, 0.8, swell) * 0.9;
		c += vec3(0.16, 0.19, 0.22) * smoothstep(0.7, 0.9, swell) * (1.0 - far);
	}
	return c;
}

vec3 street(vec2 p) {
	vec3 c = mix(ink * 1.6 + vec3(0.18, 0.09, 0.05), ink * 0.6, clamp(p.y, 0.0, 1.0));
	for (int i = 0; i < 2; i++) {
		float f = float(i);
		float wide = 0.44 + 0.2 * f;
		vec3 r = roofs(p.x + 0.17 + f * 1.3, wide, 0.42 - f * 0.12, 0.5 - f * 0.12, f + 31.0);
		float gable = r.x + 0.2 * (0.5 - abs(r.y - 0.5)) * (1.0 + 0.2 * f);
		float tree = inside(0.36 - 0.1 * f + 0.17 * fbm(vec2(p.x * 9.0 + f * 4.0, 3.0)), p.y);
		if (r.y > 0.08 && r.y < 0.92 && p.y < gable) {
			vec3 wall = mix(vec3(0.11, 0.09, 0.1), vec3(0.09, 0.1, 0.13), hash(vec2(r.z, 4.0))) * (0.6 + 0.4 * f);
			c = p.y > r.x ? vec3(0.03, 0.026, 0.034) : wall;
			vec2 q = vec2(r.y * wide, p.y - r.x + 0.3);
			c += lit(q, vec2(wide * 0.23, 0.13), r.z + 3.0, 0.62) * vec3(1.0, 0.72, 0.38) * step(p.y, r.x - 0.02) * 0.95;
		} else {
			c = mix(c, vec3(0.012, 0.02, 0.016), tree);
		}
	}
	float road = inside(0.13, p.y);
	c = mix(c, vec3(0.03, 0.03, 0.036), road);
	float post = step(abs(p.x - 0.36), 0.005) * step(p.y, 0.62) * step(0.1, p.y);
	c = mix(c, vec3(0.02), post);
	float d = length((p - vec2(0.36, 0.62)) * vec2(1.0, 1.0));
	c += vec3(1.0, 0.76, 0.42) * (step(d, 0.018) + 0.3 * exp(-d * 9.0) + road * 0.25 * exp(-abs(p.x - 0.36) * 7.0));
	float go = fract(TIME * 0.045) * 5.0 - 2.5;      // now and then, a car
	vec2 q = p - vec2(go, 0.12);
	c = mix(c, vec3(0.02, 0.025, 0.05), step(abs(q.x), 0.1) * step(abs(q.y - 0.012), 0.022) + step(abs(q.x), 0.055) * step(abs(q.y - 0.045), 0.018));
	c += vec3(1.0, 0.92, 0.7) * exp(-length(q - vec2(0.105, 0.008)) * 22.0) + vec3(0.9, 0.08, 0.05) * exp(-length(q + vec2(0.1, -0.008)) * 45.0);
	return c;
}

vec3 fjord(vec2 p) {
	vec3 c = night(p) * 0.8;
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		float wave = 0.66 + 0.07 * f + 0.07 * sin(p.x * (3.0 + f) + TIME * (0.11 + 0.03 * f)) + 0.05 * noise(vec2(p.x * 6.0 + TIME * 0.1, f));
		float up = p.y - wave;
		float ray = 0.55 + 0.45 * noise(vec2(p.x * 40.0 + f * 9.0, TIME * 0.35));
		c += mix(vec3(0.1, 0.95, 0.5), vec3(0.45, 0.2, 0.9), clamp(up * 4.0, 0.0, 1.0)) * ray * exp(-max(up, 0.0) * 9.0) * smoothstep(-0.02, 0.01, up) * 0.55;
	}
	c += step(0.994, hash(floor(p * 160.0))) * 0.7 * step(0.5, p.y);
	float top = 0.36 + 0.26 * abs(noise(vec2(p.x * 4.5, 6.0)) - 0.5) * 2.0 + 0.05 * fbm(vec2(p.x * 22.0, 1.0));
	if (p.y < top) {
		float snow = smoothstep(0.1, 0.0, top - p.y + 0.07 * (fbm(p * 34.0) - 0.5));
		c = mix(ink * 0.35, vec3(0.42, 0.52, 0.62) * 0.6, snow);
	}
	c = mix(c, vec3(0.01, 0.018, 0.02), inside(0.2 + 0.07 * abs(fract(p.x * 13.0) - 0.5) * 2.0 * hash(vec2(floor(p.x * 13.0), 2.0)) + 0.03, p.y));
	for (int i = 0; i < 3; i++) {      // snow
		vec2 g = p * (13.0 + 8.0 * float(i)) + vec2(sin(TIME * 0.4 + float(i)) * 0.6, TIME * (0.9 + 0.4 * float(i)));
		c += smoothstep(0.1, 0.03, length(fract(g) - 0.3 - 0.4 * vec2(hash(floor(g)), hash(floor(g) + 5.0)))) * step(0.72, hash(floor(g) + 9.0)) * 0.55;
	}
	return c;
}

vec3 moor(vec2 p) {
	float beat = floor(TIME * 0.17);
	float t = fract(TIME * 0.17) * 6.0;
	float flash = step(0.45, hash(vec2(beat, 1.0))) * (exp(-t * 7.0) + 0.7 * exp(-abs(t - 0.45) * 12.0));      // a storm, some way off
	vec3 c = night(p) * 0.6 + vec3(0.03, 0.05, 0.04);
	float cloud = fbm(p * vec2(2.0, 4.0) + vec2(TIME * 0.03, 0.0));
	c = mix(c, vec3(0.09, 0.11, 0.1), cloud) + vec3(0.62, 0.7, 0.9) * flash * cloud * 1.3;
	c += moon(p, vec2(0.22, 0.76), vec3(0.8, 0.9, 0.62)) * (1.0 - cloud);
	float wood = 0.0;
	for (int i = 0; i < 6; i++) {      // bare trees
		float f = float(i);
		float x = -0.62 + f * 0.25 + 0.08 * hash(vec2(f, 1.0));
		float bend = 0.035 * sin(p.y * 9.0 + f * 2.0) + 0.004 * sin(TIME * 1.3 + f) * p.y;
		wood = max(wood, step(abs(p.x - x - bend), 0.014 * (0.95 - p.y)) * step(p.y, 0.86));
		for (int j = 0; j < 5; j++) {
			float g = float(j);
			float y = 0.34 + 0.1 * g + 0.03 * hash(vec2(f, g));
			float way = mod(g + f, 2.0) * 2.0 - 1.0;
			float run = (p.x - x - bend) * way;
			wood = max(wood, step(0.0, run) * step(run, 0.13 - 0.016 * g) * step(abs(p.y - y - run * 0.8 - 0.02 * sin(run * 50.0)), 0.005));
		}
	}
	c = mix(c, vec3(0.006), wood);
	float graves = roofs(p.x, 0.13, 0.12, 0.26, 41.0).x * step(abs(fract(p.x / 0.13) - 0.5), 0.26);
	c = mix(c, vec3(0.008), max(inside(0.13 + 0.04 * noise(vec2(p.x * 8.0, 3.0)), p.y), step(p.y, graves)));
	c += vec3(0.15, 0.19, 0.15) * smoothstep(0.35, 0.0, p.y) * fbm(vec2(p.x * 3.0 - TIME * 0.05, p.y * 6.0));      // mist
	return c + rain(p * 0.8) * vec3(0.4, 0.45, 0.5);
}

// Somebody left the game on.
vec3 telly(vec2 p) {
	vec2 q = floor(vec2(p.x + 0.88, p.y) * 72.0);
	float at = floor(TIME * 14.0);
	vec3 c = mix(vec3(0.36, 0.7, 0.98), vec3(0.16, 0.38, 0.85), q.y / 72.0);
	c = mix(c, vec3(1.0), step(0.6, noise(vec2((q.x + at * 0.25) * 0.09, q.y * 0.2))) * step(46.0, q.y) * 0.85);
	c = mix(c, vec3(0.2, 0.55, 0.42), step(q.y, 24.0 + 12.0 * noise(vec2((q.x + at * 0.5) * 0.06, 2.0))));
	float x = q.x + at;
	float gap = step(0.13, hash(vec2(floor(x / 16.0), 7.0)));
	float ground = 12.0;
	c = mix(c, q.y > ground - 3.0 ? vec3(0.3, 0.8, 0.25) : vec3(0.5, 0.28, 0.13) * (0.8 + 0.2 * step(0.5, fract(x / 8.0 + floor(q.y / 4.0) * 0.5))), step(q.y, ground) * gap);
	float box_ = step(0.6, hash(vec2(floor(x / 8.0), 5.0))) * step(28.0, q.y) * step(q.y, 34.0);
	c = mix(c, vec3(0.95, 0.7, 0.15) * (0.8 + 0.2 * step(2.0, mod(x, 8.0))), box_);
	float hop = abs(sin(TIME * 2.6)) * 15.0;
	vec2 h = q - vec2(38.0, ground + 1.0 + floor(hop));
	c = mix(c, vec3(0.85, 0.12, 0.12), step(0.0, h.x) * step(h.x, 6.0) * step(0.0, h.y) * step(h.y, 9.0));
	c = mix(c, vec3(1.0, 0.8, 0.6), step(1.0, h.x) * step(h.x, 6.0) * step(5.0, h.y) * step(h.y, 7.0));
	c = mix(c, vec3(0.9, 0.1, 0.15), step(66.0, q.y) * step(q.y, 68.0) * step(4.0, q.x) * step(q.x, 30.0));
	return c * 0.8;
}

// A dish going round, and what it finds.
vec3 radar(vec2 p) {
	vec2 q = vec2(p.x, p.y - 0.5) * 2.1;
	float r = length(q);
	float a = atan(q.y, q.x);
	float sweep = fract((a - TIME * 0.9) / TAU);
	float rings = smoothstep(0.02, 0.0, abs(fract(r * 4.0) - 0.5) / 4.0) * 0.5;
	float cross_ = smoothstep(0.006, 0.0, min(abs(q.x), abs(q.y))) * 0.4;
	float blip = 0.0;
	for (int i = 0; i < 5; i++) {
		float f = float(i);
		vec2 b = 0.8 * vec2(hash(vec2(f, 1.0)) - 0.5, hash(vec2(f, 2.0)) - 0.5) + 0.04 * sin(TIME * 0.2 + f);
		blip += smoothstep(0.035, 0.01, length(q - b * 1.6)) * pow(fract((atan(b.y, b.x) - TIME * 0.9) / TAU), 1.5);
	}
	vec3 c = vec3(0.004, 0.02, 0.03) + vec3(0.15, 0.85, 1.0) * (rings + cross_ + pow(sweep, 9.0) * 0.7) * step(r, 0.98) + vec3(1.0, 0.45, 0.15) * blip * 1.6;
	return c + vec3(0.1, 0.5, 0.6) * lit(p + 9.0, vec2(0.03, 0.02), floor(TIME * 2.0), 0.4) * step(1.0, r) * 0.6;
}

void vertex() {
	here = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

void fragment() {
	vec3 way = here - eye;
	vec2 slant = clamp(way.xy * size / max(abs(way.z), 1.0), vec2(-1.5), vec2(1.5));
	vec2 p = vec2((here.x * size.x + across) / size.y, here.y + 0.5);
	if (kind < 8) { p = vec2(p.x + slant.x * 0.45, p.y + (slant.y + 0.25) * 0.22); }
	vec3 c = vec3(0.0);
	switch (kind) {
		case 0: c = hills(p); break;
		case 1: c = city(p); break;
		case 2: {      // by the way you look, so that one sky goes round all the windows
			vec3 w = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
			c = stars(vec2(atan(w.x, -w.z), w.y / max(length(w.xz), 0.2) + 0.25));
			break;
		}
		case 3: c = chimneys(p); break;
		case 4: c = sea(p); break;
		case 5: c = street(p); break;
		case 6: c = fjord(p); break;
		case 7: c = moor(p); break;
		case 8: c = telly(p); break;
		case 9: c = radar(p); break;
	}
	if (kind < 8) { c = pow(max(c, vec3(0.0)), vec3(1.35)); }      // night: what is dark stays dark
	ALBEDO = c * bright;
}
