// Point sprites: fireflies / dust motes / water glitter / soft glows.
// 1:1 port of PVS/PFS in reference/prototype.html. Mesh = PRIMITIVE_POINTS, CUSTOM0.x = per-point seed.
uniform float mode = 0.0;      // 0 static glow, 2 drifting + twinkling motes, 3 sparkle (on/off)
uniform float size = 0.1;      // world-space size; converted to pixels with ps1_point_scale
uniform vec3 color = vec3(1.0); // display-space colour
uniform float glow = 0.0;      // 1 = soft round falloff (lamp / sun glows)

global uniform float ps1_point_scale; // low-res viewport height / (2 * tan(fov/2))
global uniform float ps1_linear_out;

varying float v_a;

void vertex() {
	vec3 p = VERTEX;
	float seed = CUSTOM0.x;
	if (mode > 1.5 && mode < 2.5) {
		p += vec3(sin(TIME * 0.35 + seed * 30.0), sin(TIME * 0.5 + seed * 17.0) * 0.6, cos(TIME * 0.3 + seed * 11.0)) * 1.1;
	}
	vec4 mv = MODELVIEW_MATRIX * vec4(p, 1.0);
	POSITION = PROJECTION_MATRIX * mv;
	POINT_SIZE = clamp(size * ps1_point_scale / max(-mv.z, 0.1), 1.0, 512.0); // GLES3-safe (audit #6)
	v_a = mode > 2.5 ? step(0.55, sin(TIME * 3.0 + seed * 60.0)) : (mode > 1.5 ? 0.45 + 0.55 * sin(TIME * 2.0 + seed * 40.0) : 1.0);
}

void fragment() {
	float a = clamp(v_a, 0.0, 1.0);
	if (glow > 0.5) {
		float d = length(POINT_COORD - 0.5) * 2.0;
		a *= pow(max(0.0, 1.0 - d), 2.0);
	}
	vec3 c = color;
	ALBEDO = ps1_linear_out > 0.5 ? mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)) : c;
	ALPHA = a;
}
