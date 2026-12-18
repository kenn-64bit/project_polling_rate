// Page-transition paper roll band. Draw on a ColorRect (full width x band height) inside the LOW-RES scroll SubViewport.
// 1:1 port of the roll loop in drawScroll() in reference/prototype.html.
shader_type canvas_item;

uniform float quantize = 1.0; // 1 when PS1 mode is on (16 levels + Bayer), 0 = smooth

const float BAY[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

vec3 roll_col(float t) {
	// stops: 0 #966c3a, .14 #d6b882, .34 #f5e4c0, .44 #fff5e0, .60 #ead2a0, .80 #c2985c, .96 #86592a, 1 #784e24
	float s[8] = float[8](0.0, 0.14, 0.34, 0.44, 0.60, 0.80, 0.96, 1.0);
	vec3 c[8] = vec3[8](vec3(150.0, 108.0, 58.0), vec3(214.0, 184.0, 130.0), vec3(245.0, 228.0, 192.0), vec3(255.0, 245.0, 224.0),
		vec3(234.0, 210.0, 160.0), vec3(194.0, 152.0, 92.0), vec3(134.0, 89.0, 42.0), vec3(120.0, 78.0, 36.0));
	for (int i = 1; i < 8; i++) {
		if (t <= s[i]) {
			return mix(c[i - 1], c[i], (t - s[i - 1]) / (s[i] - s[i - 1]));
		}
	}
	return c[7];
}

void fragment() {
	vec2 px = floor(FRAGCOORD.xy);
	vec3 c = roll_col(UV.y);
	float n = fract(sin(px.x * 12.9898 + px.y * 78.233) * 43758.5453) * 14.0;
	if (quantize > 0.5) {
		float st = 255.0 / 15.0;
		int bi = (int(px.x) & 3) + ((int(px.y) & 3) << 2);
		float dt = (BAY[bi] / 16.0 - 0.47) * st;
		c = floor((c + n + dt) / st + 0.5) * st;
	} else {
		c += n;
	}
	COLOR = vec4(clamp(c / 255.0, 0.0, 1.0), 1.0);
}
