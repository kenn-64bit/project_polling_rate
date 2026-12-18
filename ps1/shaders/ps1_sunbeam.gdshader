// Jungle-clearing light shafts (open cones). 1:1 port of RVS/RFS in reference/prototype.html.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec3 color = vec3(1.0, 0.93, 0.62);
uniform float intensity = 0.1;   // uI
uniform float seed = 0.0;        // uSeed

global uniform float ps1_snap;
global uniform float ps1_dither;
global uniform vec2 ps1_snap_res;
global uniform float ps1_linear_out;

varying vec2 v_uv;

float b2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float b4(vec2 a) { return b2(0.5 * a) * 0.25 + b2(a); }

void vertex() {
	v_uv = UV; // three.js convention: v = 1 at the sky end, 0 on the ground
	vec4 cp = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	if (ps1_snap > 0.5 && cp.w > 0.0) {
		vec2 g = ps1_snap_res * 0.5;
		cp.xy = floor(cp.xy / cp.w * g + 0.5) / g * cp.w;
	}
	POSITION = cp;
}

void fragment() {
	float vf = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float a = pow(vf, 2.2) * smoothstep(0.0, 0.3, v_uv.y) * (1.0 - smoothstep(0.75, 1.0, v_uv.y));
	a *= intensity * (0.85 + 0.15 * sin(TIME * 0.6 + seed + v_uv.y * 4.0));
	if (ps1_dither > 0.5) {
		vec2 fc = vec2(FRAGCOORD.x, ps1_snap_res.y - FRAGCOORD.y);
		a = floor(a * 12.0 + b4(fc)) / 12.0;
	}
	vec3 c = color;
	ALBEDO = ps1_linear_out > 0.5 ? mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)) : c;
	ALPHA = a;
}
