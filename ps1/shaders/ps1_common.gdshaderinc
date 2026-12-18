// PS1 world material — shared body for every ps1_*.gdshader variant.
// 1:1 port of VS/FS in reference/prototype.html (search "const VS=" / "const FS=").
//
// Mesh contract (built by ps1_scene_loader.gd):
//   VERTEX  = position in the node's local space
//   UV      = three.js-convention UV (v = 1 at the TOP of the texture) — flipped at sampling time
//   CUSTOM0 = (baked light r, g, b, alpha-cut threshold)  [ARRAY_CUSTOM_RGBA_FLOAT]
//             light values are raw multipliers in display (gamma) space and may exceed 1.0 (up to ~2.3)

uniform sampler2D tex : filter_nearest, repeat_enable;   // NO source_color: we work in display space like the prototype
uniform float fog_amount = 1.0;   // uUseFog
uniform float sway = 0.0;         // uSway  (foliage / banners)
uniform vec2  flow = vec2(0.0);   // uFlow  (scrolling water)
uniform float wave = 0.0;         // uWave  (water surface bob)
uniform vec3  mul = vec3(1.0);    // uMul   (reflection darkening)
uniform float alpha = 1.0;        // uAlpha (transparent variants only)
// Game-only additions (not in the prototype), all OFF by default so the maps render 1:1.
// Set only on the duel wizards' own material copies (Wizard.use_ps1_body):
uniform float gray_amount = 0.0;  // LAN lobby: greyscale below/above color_height (Wizard.sweep_to_color)
uniform float color_height = -1000.0;
uniform vec3 flash_color = vec3(1.0);
uniform float flash_amount = 0.0; // hit flash

global uniform float ps1_snap;       // 1 = vertex snapping ("wobble")
global uniform float ps1_affine;     // 1 = affine texture mapping ("warp")
global uniform float ps1_dither;     // 1 = 15-bit colour + 4x4 Bayer dither
global uniform vec2  ps1_snap_res;   // size of the low-res 3D SubViewport in pixels
global uniform vec3  ps1_fog_color;  // display-space colour
global uniform float ps1_fog_near;
global uniform float ps1_fog_far;
global uniform float ps1_linear_out; // 1 if the renderer expects linear ALBEDO (see calibration step in the guide)

varying vec3 v_col;
varying vec2 v_uv;
varying float v_w;
varying float v_fog;
varying float v_cut;
varying float v_wy;

float ps1_b2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float ps1_b4(vec2 a) { return ps1_b2(0.5 * a) * 0.25 + ps1_b2(a); }
vec3 ps1_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	vec3 p = VERTEX;
	float sw = sway * UV.y;
	p.x += sin(TIME * 1.3 + p.x * 0.4 + p.z * 0.3) * 0.12 * sw;
	p.z += cos(TIME * 1.1 + p.x * 0.3) * 0.08 * sw;
	p.y += wave * (sin(TIME * 1.1 + p.x * 0.35) * 0.07 + cos(TIME * 0.8 + p.z * 0.3) * 0.06);
	vec4 mv = MODELVIEW_MATRIX * vec4(p, 1.0);
	vec4 cp = PROJECTION_MATRIX * mv;
	if (ps1_snap > 0.5 && cp.w > 0.0) {
		vec2 g = ps1_snap_res * 0.5;
		cp.xy = floor(cp.xy / cp.w * g + 0.5) / g * cp.w;
	}
	POSITION = cp;
	float w = mix(1.0, cp.w, ps1_affine);
	v_uv = (UV + flow * TIME) * w;
	v_w = w;
	v_col = CUSTOM0.rgb;
	v_cut = CUSTOM0.a;
	v_wy = (MODEL_MATRIX * vec4(p, 1.0)).y;
	v_fog = fog_amount * clamp((-mv.z - ps1_fog_near) / (ps1_fog_far - ps1_fog_near), 0.0, 1.0);
}

void fragment() {
	vec2 uv = v_uv / max(v_w, 0.0001); // guard near the clip plane (audit #6)
	uv.y = 1.0 - uv.y;                       // three.js UV -> Godot image rows
	vec4 t = texture(tex, uv);
	if (t.a < v_cut) {
		discard;
	}
	vec3 c = t.rgb * v_col * mul;
	if (gray_amount > 0.0) {
		float g = gray_amount * smoothstep(color_height - 0.25, color_height + 0.25, v_wy);
		c = mix(c, vec3(dot(c, vec3(0.299, 0.587, 0.114))), g);
	}
	c = mix(c, flash_color, flash_amount);
	c = mix(c, ps1_fog_color, v_fog);
	if (ps1_dither > 0.5) {
		vec2 fc = vec2(FRAGCOORD.x, ps1_snap_res.y - FRAGCOORD.y); // WebGL's origin is bottom-left
		c += (ps1_b4(fc) - 0.375) / 31.0;
		c = floor(c * 31.0 + 0.5) / 31.0;
	}
	c = clamp(c, 0.0, 1.0);
	ALBEDO = ps1_linear_out > 0.5 ? ps1_srgb_to_linear(c) : c;
#ifdef PS1_TRANSPARENT
	ALPHA = alpha;
#endif
}
