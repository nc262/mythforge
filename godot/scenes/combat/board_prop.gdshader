shader_type spatial;
// Takes the toy brightness out of a flat-coloured model and gives it a worn surface.
uniform sampler2D paint : source_color, filter_linear_mipmap, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
varying vec3 at;

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec4 t = texture(paint, UV) * tint;
	vec3 c = t.rgb;
	c = mix(vec3(dot(c, vec3(0.3, 0.55, 0.15))), c, 0.6);
	// Their wood is orange, and orange drained of colour turns pink. Push it to brown.
	c *= mix(vec3(1.0), vec3(0.60, 0.58, 0.46), smoothstep(0.0, 0.1, c.r - c.b));
	float worn = noise(at * 5.0) * 0.6 + noise(at * 17.0) * 0.4;
	ALBEDO = c * (0.42 + worn * 0.36);
	ROUGHNESS = 0.88;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
