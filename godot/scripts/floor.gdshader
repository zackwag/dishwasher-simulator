shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never;

// The kitchen seen from below the floor. A mirrored camera sees the same things upside down.
uniform sampler2D mirror : filter_linear, repeat_disable;
uniform float strength = 0.22;

void fragment() {
	vec2 spot = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y);
	vec2 texel = 1.5 / vec2(textureSize(mirror, 0));
	// A little blur reads as polished stone; none reads as a mirror.
	vec3 sum = vec3(0.0);
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			sum += min(texture(mirror, spot + vec2(float(x), float(y)) * texel).rgb, vec3(1.0));
		}
	}
	ALBEDO = sum / 25.0;
	ALPHA = strength;
}
