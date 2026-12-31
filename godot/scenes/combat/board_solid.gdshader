shader_type spatial;
// Everything the board builds itself: walls, roofs, rocks, posts. A vertex colour says what
// colour a shape is, and its alpha which of the painted materials (Props.MATS) it is made of.
uniform sampler2DArray mats : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grain = 0.52;                      // pictures to a square; a table's planks are wider than a cottage's
varying vec3 at;
varying flat vec4 ink;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ink = COLOR;
}

void fragment() {
	vec3 col = pow(ink.rgb, vec3(2.2));
	int kind = int(round(ink.a * 64.0));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 c = col;
	ROUGHNESS = 0.85;
	if (kind < 60) {
		// The face it is nearest to: these shapes are boxes and flat facets.
		vec3 a = abs(n);
		vec3 t = vec3(1.0, 0.0, 0.0);
		vec3 b = vec3(0.0, -1.0, 0.0);
		if (a.y >= a.x && a.y >= a.z * 0.9) { b = vec3(0.0, 0.0, 1.0); }
		else if (a.x > a.z) { t = vec3(0.0, 0.0, 1.0); }
		vec2 p = vec2(dot(at, t), dot(at, b)) * grain;
		vec2 dx = dFdx(p);
		vec2 dy = dFdy(p);
		// Each strip of boards, or course of bricks, starts somewhere else along its length.
		if (kind == 14 || kind == 21) { p.y += floor(p.x) * 0.37; } else { p.x += floor(p.y) * 0.37; }
		float layer = float(kind);
		vec3 s = textureGrad(mats, vec3(p, layer), dx, dy).rgb;
		vec3 usual = max(textureLod(mats, vec3(0.5, 0.5, layer), 9.0).rgb, vec3(0.03));
		// The painting's grain in the world's own colour, and some of the painting's; what is
		// meant to be dark stays dark.
		c = mix(col * s / usual, s, 0.45 * smoothstep(0.0, 0.1, dot(col, vec3(0.33))));
		float e = 0.006;
		vec3 lum = vec3(0.33);
		float h = dot(s, lum);
		float hx = dot(textureGrad(mats, vec3(p + vec2(e, 0.0), layer), dx, dy).rgb, lum);
		float hy = dot(textureGrad(mats, vec3(p + vec2(0.0, e), layer), dx, dy).rgb, lum);
		n = normalize(n - (t * (hx - h) + b * (hy - h)) * 2.2);
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
		ROUGHNESS = clamp(1.05 - h * 0.5, 0.45, 1.0);
	}
	ALBEDO = c;
	SPECULAR = 0.35;
}
