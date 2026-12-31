shader_type spatial;
// The battle room's own surfaces: photographed stone, wood and cloth, with their bumps, shine
// and shade. As on the board, a vertex colour says what colour a thing is and its alpha what it
// is made of: Props.MATS, of which the ones from 24 up are the sheets in assets3d/room.
uniform sampler2DArray mats : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray arm : filter_linear_mipmap_anisotropic, repeat_enable;
const int REAL = 24;
const int METAL = 39;
const int STEEL = 16;
// How many inches one picture covers, how far it takes the colour asked for, and how polished it is.
const float WIDE[15] = { 44.0, 50.0, 62.0, 46.0, 46.0, 62.0, 74.0, 74.0, 15.0, 46.0, 30.0, 78.0, 40.0, 40.0, 58.0 };
const float DYED[15] = { 0.25, 0.3, 0.2, 0.3, 0.55, 0.5, 0.4, 0.75, 0.95, 0.8, 0.9, 0.7, 0.45, 0.45, 0.3 };
const float ROUGH[15] = { 1.0, 1.0, 1.0, 1.0, 0.62, 0.85, 0.7, 1.0, 1.0, 1.0, 0.6, 0.9, 0.9, 0.7, 1.0 };
varying vec3 at;
varying vec3 flat_n;
varying flat vec4 ink;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	flat_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	ink = COLOR;
}

void fragment() {
	vec3 col = pow(ink.rgb, vec3(2.2));
	int kind = int(round(ink.a * 64.0));
	vec3 n = normalize(flat_n);
	vec3 a = abs(n);
	vec3 t = vec3(1.0, 0.0, 0.0);
	vec3 b = vec3(0.0, -1.0, 0.0);
	if (a.y >= a.x && a.y >= a.z * 0.9) { b = vec3(0.0, 0.0, 1.0); }
	else if (a.x > a.z) { t = vec3(0.0, 0.0, 1.0); }
	vec2 p = vec2(dot(at, t), dot(at, b));
	ALBEDO = col;
	ROUGHNESS = 0.8;
	SPECULAR = 0.4;
	if (kind == METAL) {
		METALLIC = 1.0;
		ROUGHNESS = 0.26;
		ALBEDO = min(col * 1.5, vec3(1.0));
	} else if (kind == STEEL) {      // brushed plate, a yard to a side, worn where hands go
		vec2 e = abs(fract(p / 36.0) - 0.5) * 36.0;
		float seam = smoothstep(17.75, 17.9, max(e.x, e.y));
		float brushed = texture(arm, vec3(p.x / 300.0, p.y / 7.0, 5.0)).g;
		float worn = texture(arm, vec3(p / 90.0, 7.0)).g;
		ALBEDO = col * mix(0.75, 1.15, brushed) * (1.0 - 0.75 * seam);
		METALLIC = 0.4;
		ROUGHNESS = clamp(0.18 + 0.3 * brushed + 0.25 * worn + 0.4 * seam, 0.0, 1.0);
	} else if (kind >= REAL && kind < METAL) {
		int k = kind - REAL;
		vec3 uv = vec3(p / WIDE[k], float(k));
		vec3 s = texture(diff, uv).rgb;
		vec3 usual = max(textureLod(diff, vec3(0.5, 0.5, float(k)), 10.0).rgb, vec3(0.02));
		ALBEDO = mix(s, min(col * s / usual, vec3(1.0)), DYED[k]);
		vec2 bump = texture(nor, uv).rg * 2.0 - 1.0;
		vec3 w = normalize(t * bump.x - b * bump.y + n * sqrt(max(0.05, 1.0 - dot(bump, bump))));
		NORMAL = normalize((VIEW_MATRIX * vec4(w, 0.0)).xyz);
		vec3 m = texture(arm, uv).rgb;
		AO = m.r;
		AO_LIGHT_AFFECT = 0.35;
		ROUGHNESS = m.g * ROUGH[k];
		METALLIC = m.b;
	} else if (kind < REAL) {
		vec3 q = vec3(p * 0.11, float(kind));
		vec3 s = texture(mats, q).rgb;
		vec3 usual = max(textureLod(mats, vec3(0.5, 0.5, q.z), 9.0).rgb, vec3(0.03));
		ALBEDO = mix(col * s / usual, s, 0.45 * smoothstep(0.0, 0.1, dot(col, vec3(0.33))));
		ROUGHNESS = clamp(1.05 - dot(s, vec3(0.33)) * 0.5, 0.45, 1.0);
	}
}
