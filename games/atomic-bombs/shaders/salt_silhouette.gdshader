shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
void fragment(){
	vec3 n=normalize(NORMAL);
	float edge=pow(1.-abs(dot(n,VIEW)),3.);
	float high=.5+.5*n.y;
	ALBEDO=vec3(.006,.009,.014)+vec3(.012,.017,.024)*high*high+edge*vec3(.105,.108,.099)*high;
}
