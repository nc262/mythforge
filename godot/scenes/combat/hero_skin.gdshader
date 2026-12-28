shader_type spatial;
// A hero is painted and sculpted in key colours (scripts/paint_foe.py): blue where the
// skin is, green where the hair is. Here they become this hero's own.
uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : filter_linear_mipmap;
uniform vec3 skin : source_color = vec3(0.80, 0.58, 0.46);
uniform float sleeve = 1.0;      // chainmail only: how high up the arm it begins, of a height of 1
uniform vec3 hair : source_color = vec3(0.29, 0.18, 0.11);

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec3 c = texture(skin_tex, UV).rgb;
	vec3 s = pow(c, vec3(1.0 / 2.2));
	// How much colder than red it is, as a share of how bright; then which of the two.
	float bright = max(max(s.r, s.g), s.b) + 0.001;
	// Measured over eight bodies: skin and hair are past 0.6, chainmail stops at 0.4.
	float cold = (max(s.g, s.b) - s.r) / bright;
	vec3 orm = texture(orm_tex, UV).rgb;
	float flesh = smoothstep(0.38, 0.56, cold);
	// Some links came out as blue as skin, so mail also goes by place: between the arms and
	// above the sleeve, up to the neck. (The metal map cannot tell: it calls skin metal.)
	float arm = smoothstep(0.085, 0.10, abs(at.x)) * (1.0 - smoothstep(sleeve, sleeve + 0.01, at.y));
	flesh *= max(max(arm, smoothstep(0.79, 0.81, at.y)), step(1.0, sleeve));
	float locks = smoothstep(-0.34, -0.18, (s.g - s.b) / bright);
	// The top of a head is hair, whatever colour the sculptor smeared on it.
	float crown = smoothstep(0.93, 0.94, at.y) * (1.0 - flesh * (1.0 - locks));
	c = mix(c, vec3(dot(c, vec3(0.3, 0.5, 0.2))), smoothstep(0.08, 0.30, cold) * (1.0 - flesh));      // a reflection of it
	flesh = max(flesh, crown);
	locks = max(locks, crown);
	c = mix(c, mix(skin * pow(bright / 0.92, 1.4), hair * pow(bright / 0.66, 1.4), locks), flesh);
	ALBEDO = c;
	ROUGHNESS = mix(max(orm.g, 0.34), 0.62, flesh);
	METALLIC = orm.b * (1.0 - flesh);
}
