shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D grass_albedo : source_color, repeat_enable;
uniform sampler2D soil_albedo : source_color, repeat_enable;
uniform sampler2D leaf_mud_albedo : source_color, repeat_enable;
uniform sampler2D rock_albedo : source_color, repeat_enable;

uniform sampler2D grass_normal : hint_normal, repeat_enable;
uniform sampler2D soil_normal : hint_normal, repeat_enable;
uniform sampler2D leaf_mud_normal : hint_normal, repeat_enable;
uniform sampler2D rock_normal : hint_normal, repeat_enable;

uniform sampler2D grass_roughness : repeat_enable;
uniform sampler2D soil_roughness : repeat_enable;
uniform sampler2D leaf_mud_roughness : repeat_enable;
uniform sampler2D rock_roughness : repeat_enable;

uniform sampler2D grass_ao : repeat_enable;
uniform sampler2D soil_ao : repeat_enable;
uniform sampler2D leaf_mud_ao : repeat_enable;
uniform sampler2D rock_ao : repeat_enable;

uniform float texture_scale = 0.075;
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = world_position.xz * texture_scale;
	vec3 grass_color = texture(grass_albedo, uv).rgb;
	vec3 soil_color = texture(soil_albedo, uv).rgb;
	vec3 leaf_mud_color = texture(leaf_mud_albedo, uv).rgb;
	vec3 rock_color = texture(rock_albedo, uv).rgb;

	float slope = clamp(1.0 - normalize(world_normal).y, 0.0, 1.0);
	float soil_variation = texture(soil_albedo, uv * 0.23).r;
	float leaf_variation = texture(leaf_mud_albedo, uv * 0.37).g;

	float rock_weight = smoothstep(0.24, 0.68, slope);
	float mud_weight = clamp(0.08 + soil_variation * 0.55 + leaf_variation * 0.12, 0.0, 0.62);
	mud_weight *= 1.0 - rock_weight;
	float leaf_weight = clamp((leaf_variation - 0.26) * 0.23, 0.0, 0.18);
	leaf_weight *= 1.0 - rock_weight;
	float grass_weight = max(0.02, 1.0 - rock_weight - mud_weight - leaf_weight);
	float weight_sum = max(0.001, grass_weight + mud_weight + leaf_weight + rock_weight);

	grass_weight /= weight_sum;
	mud_weight /= weight_sum;
	leaf_weight /= weight_sum;
	rock_weight /= weight_sum;

	ALBEDO = grass_color * grass_weight
		+ soil_color * mud_weight
		+ leaf_mud_color * leaf_weight
		+ rock_color * rock_weight;

	vec3 grass_n = texture(grass_normal, uv).rgb * 2.0 - 1.0;
	vec3 soil_n = texture(soil_normal, uv).rgb * 2.0 - 1.0;
	vec3 leaf_n = texture(leaf_mud_normal, uv).rgb * 2.0 - 1.0;
	vec3 rock_n = texture(rock_normal, uv).rgb * 2.0 - 1.0;
	vec3 blended_normal = normalize(
		grass_n * grass_weight
		+ soil_n * mud_weight
		+ leaf_n * leaf_weight
		+ rock_n * rock_weight
	);
	NORMAL_MAP = blended_normal * 0.5 + 0.5;
	ROUGHNESS = texture(grass_roughness, uv).r * grass_weight
		+ texture(soil_roughness, uv).r * mud_weight
		+ texture(leaf_mud_roughness, uv).r * leaf_weight
		+ texture(rock_roughness, uv).r * rock_weight;
	AO = texture(grass_ao, uv).r * grass_weight
		+ texture(soil_ao, uv).r * mud_weight
		+ texture(leaf_mud_ao, uv).r * leaf_weight
		+ texture(rock_ao, uv).r * rock_weight;
	SPECULAR = 0.22;
}
