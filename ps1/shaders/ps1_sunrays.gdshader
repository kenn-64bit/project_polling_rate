// Home screen: subtle crepuscular rays radiating from the sun's on-screen position.
// Put on a full-rect ColorRect in a CanvasLayer INSIDE the low-res 3D SubViewport (so it gets the same chunky pixels).
// Port of the "crepuscular rays" pass in reference/prototype.html, plus a sun disc at the rays' origin.
shader_type canvas_item;
render_mode blend_add, unshaded;

uniform vec2 sun_uv = vec2(0.8, 0.85); // sun position in 0..1 viewport space, Y UP (1 = top)
uniform float aspect = 0.45;           // viewport width / height
uniform float sun_radius = 0.026;      // visible sun disc (height units): the rays start at the sun itself

global uniform float ps1_dither;

float b2(vec2 a) { a = floor(a); return fract(dot(a, vec2(0.5, a.y * 0.75))); }
float b4(vec2 a) { return b2(0.5 * a) * 0.25 + b2(a); }

void fragment() {
	vec2 uv = vec2(UV.x, 1.0 - UV.y);
	vec2 d = (uv - sun_uv) * vec2(aspect, 1.0);
	float r = length(d);
	float an = atan(d.y, d.x);
	float t = TIME * 0.06;
	float n = 0.5 + 0.18 * sin(an * 13.0 + t * 3.0) + 0.16 * sin(an * 23.0 - t * 2.0) + 0.12 * sin(an * 37.0 + 1.3 + t) + 0.08 * sin(an * 61.0 - t * 4.0);
	float ray = smoothstep(0.52, 0.85, n);
	float a = ray * exp(-r * 1.8) * 0.13 * smoothstep(0.0, 0.08, r) + exp(-r * 8.0) * 0.07;
	// the sun: a bright disc with a tight halo, so the rays have a source
	float disc = 1.0 - smoothstep(sun_radius * 0.85, sun_radius, r);
	a += disc * 0.9 + exp(-r / sun_radius * 1.6) * 0.45;
	if (ps1_dither > 0.5) {
		a = floor(a * 30.0 + b4(FRAGCOORD.xy)) / 30.0;
	}
	COLOR = vec4(1.0, 0.88, 0.62, a);
}
