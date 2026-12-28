shader_type spatial;
// A hero is painted and sculpted in key colours (scripts/paint_foe.py): blue where the
// skin is, green where the hair is. Here they become this hero's own.
uniform sampler2D skin_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : filter_linear_mipmap;
uniform vec3 skin : source_color = vec3(0.80, 0.58, 0.46);
uniform vec3 hair : source_color = vec3(0.29, 0.18, 0.11);

void fragment() {
	vec3 c = texture(skin_tex, UV).rgb;
	vec3 s = pow(c, vec3(1.0 / 2.2));
	// How much colder than red it is, as a share of how bright; then which of the two.
	float bright = max(max(s.r, s.g), s.b) + 0.001;
	float flesh = smoothstep(0.22, 0.42, (max(s.g, s.b) - s.r) / bright);
	float locks = smoothstep(-0.12, 0.02, (s.g - s.b) / bright);
	c = mix(c, mix(skin * pow(bright / 0.92, 1.4), hair * pow(bright / 0.66, 1.4), locks), flesh);
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = c;
	ROUGHNESS = mix(orm.g, 0.62, flesh);
	METALLIC = orm.b * (1.0 - flesh);
}
