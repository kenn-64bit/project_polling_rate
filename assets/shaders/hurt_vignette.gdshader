// Inner red vignette when the player is hit: like CSS
// `box-shadow: inset 0 0 <blur>px <spread>px <color>` on the whole screen.
// rect_size, spread and blur are in pixels; strength fades the effect.
shader_type canvas_item;

uniform vec2 rect_size = vec2(720.0, 1280.0);
uniform float spread = 33.0;
uniform float blur = 110.0;
uniform vec4 tint : source_color = vec4(0.86, 0.24, 0.12, 0.55);
uniform float strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 p = UV * rect_size;
	float edge = min(min(p.x, rect_size.x - p.x), min(p.y, rect_size.y - p.y));
	// Solid inside the spread, then a soft (blurred) falloff.
	float a = 1.0 - smoothstep(spread, spread + blur, edge);
	COLOR = vec4(tint.rgb, tint.a * a * strength);
}
