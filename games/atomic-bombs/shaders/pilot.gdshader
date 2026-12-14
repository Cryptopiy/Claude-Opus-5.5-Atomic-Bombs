// Convex amber and red tell-tales. The lit core is behind ribbed coloured glass.
shader_type spatial;
render_mode specular_schlick_ggx, ambient_light_disabled;
uniform vec3 hue : source_color;
uniform float watt = 0.;
void fragment() {
	float facing = max(dot(VIEW, NORMAL), .0);
	float ribs = .82+.18*cos((UV.x + .21*UV.y)*2570.);
	ALBEDO = hue * .061;
	ROUGHNESS = .18;
	METALLIC = .05;
	SPECULAR = .71;
	EMISSION = (hue * (.22 + 1.34*pow(facing,4.)) * ribs
		+ vec3(1.,.51,.121)*pow(facing, 22.)*.61) * watt;
}
