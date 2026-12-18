// Matte painterly toon/wrap shading for the 3D daylight diorama (CLAUDE.md section 2).
// - Wrap lighting with a soft 2-band ramp: gentle, toy-like falloff, no hard terminator.
// - Shadowed side gets a cool sky tint instead of going gray (painterly look).
// - No specular glare.
// - Optional wind sway (foliage) and vertex/instance colors (merged MeshBatch meshes, MultiMesh).
shader_type spatial;
render_mode specular_disabled;

uniform vec4 albedo : source_color = vec4(1.0);
uniform vec4 shade_tint : source_color = vec4(0.56, 0.64, 0.86, 1.0);
uniform float wrap : hint_range(0.0, 1.0) = 0.45;
uniform float band_softness : hint_range(0.01, 1.0) = 0.4;
uniform float shade_floor : hint_range(0.0, 1.0) = 0.3;
uniform float wind_strength = 0.0;
uniform float wind_speed = 1.3;
uniform bool use_vertex_color = false;
// Hit flash (per-wizard material copies only).
uniform vec4 flash_color : source_color = vec4(1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
// LAN lobby: greyscale until the rival joins, then colour sweeps up from the
// feet. Pixels below color_height (world y) are in colour, above are grey,
// with a soft band of color_band. gray_amount 0 = off (every other prop).
uniform float gray_amount : hint_range(0.0, 1.0) = 0.0;
uniform float color_height = -1000.0;
uniform float color_band = 0.25;

varying float world_y;

void vertex() {
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	if (wind_strength > 0.0) {
		vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float height = max(VERTEX.y + 0.5, 0.0);
		float phase = TIME * wind_speed + world_pos.x * 0.7 + world_pos.z * 0.5;
		VERTEX.x += sin(phase) * wind_strength * height;
		VERTEX.z += cos(phase * 0.8) * wind_strength * 0.5 * height;
	}
}

void fragment() {
	vec3 base = albedo.rgb;
	if (use_vertex_color) {
		// Vertex/instance colors hold sRGB palette values; light in linear space.
		vec3 c = COLOR.rgb;
		base *= mix(pow((c + vec3(0.055)) / vec3(1.055), vec3(2.4)), c / vec3(12.92), lessThan(c, vec3(0.04045)));
	}
	if (gray_amount > 0.0) {
		float luma = dot(base, vec3(0.299, 0.587, 0.114));
		float grey = gray_amount * smoothstep(color_height - color_band, color_height + color_band, world_y);
		base = mix(base, vec3(luma), grey);
	}
	ALBEDO = mix(base, flash_color.rgb, flash_amount);
	EMISSION = flash_color.rgb * flash_amount * 0.6;
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrapped = clamp((ndl + wrap) / (1.0 + wrap), 0.0, 1.0);
	float band = smoothstep(0.5 - band_softness * 0.5, 0.5 + band_softness * 0.5, wrapped);
	float lit = band * ATTENUATION;
	vec3 response = mix(shade_tint.rgb * shade_floor, vec3(1.0), lit);
	DIFFUSE_LIGHT += response * LIGHT_COLOR / PI;
}
