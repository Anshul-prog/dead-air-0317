shader_type spatial;
render_mode unshaded, cull_back;
// Emissive MultiMesh props (LEDs, screens): per-instance colour is the glow colour.
uniform float energy = 2.0;

void fragment() {
	ALBEDO = COLOR.rgb * energy;
}
