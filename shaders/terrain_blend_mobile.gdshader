shader_type spatial;
render_mode cull_back, depth_draw_opaque;

uniform sampler2D grass_albedo : source_color, repeat_enable;
uniform sampler2D soil_albedo : source_color, repeat_enable;
uniform sampler2D leaf_mud_albedo : source_color, repeat_enable;
uniform sampler2D rock_albedo : source_color, repeat_enable;
uniform sampler2D grass_normal : hint_normal, repeat_enable;
uniform sampler2D rock_normal : hint_normal, repeat_enable;

uniform float texture_scale = 0.075;
varying vec3 world_position;
varying vec3 world_normal;
varying vec4 terrain_weights;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);

	// Evaluate the low-frequency blend masks once per terrain vertex instead
	// of sampling them for every mobile fragment. The terrain grid is dense
	// enough to interpolate these broad masks without visible blockiness.
	vec2 uv = world_position.xz * texture_scale;
	float soil_variation = textureLod(soil_albedo, uv * 0.23, 0.0).r;
	float leaf_variation = textureLod(leaf_mud_albedo, uv * 0.37, 0.0).g;
	float slope = clamp(1.0 - normalize(world_normal).y, 0.0, 1.0);
	float rock_weight = smoothstep(0.24, 0.68, slope);
	float mud_weight = clamp(0.08 + soil_variation * 0.55 + leaf_variation * 0.12, 0.0, 0.62);
	mud_weight *= 1.0 - rock_weight;
	float leaf_weight = clamp((leaf_variation - 0.26) * 0.23, 0.0, 0.18);
	leaf_weight *= 1.0 - rock_weight;
	float grass_weight = max(0.02, 1.0 - rock_weight - mud_weight - leaf_weight);
	float weight_sum = max(0.001, grass_weight + mud_weight + leaf_weight + rock_weight);
	terrain_weights = vec4(grass_weight, mud_weight, leaf_weight, rock_weight) / weight_sum;
}

float hash_noise(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 blend = fract(p);
	blend = blend * blend * (3.0 - 2.0 * blend);
	float a = hash_noise(cell);
	float b = hash_noise(cell + vec2(1.0, 0.0));
	float c = hash_noise(cell + vec2(0.0, 1.0));
	float d = hash_noise(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, blend.x), mix(c, d, blend.x), blend.y);
}

void fragment() {
	vec2 uv = world_position.xz * texture_scale;
	// Keep the same four-layer color blend as desktop while removing twelve
	// per-pixel normal/roughness/AO texture reads from the mobile path.
	vec3 grass_color = texture(grass_albedo, uv).rgb;
	vec3 soil_color = texture(soil_albedo, uv).rgb;
	vec3 leaf_mud_color = texture(leaf_mud_albedo, uv).rgb;
	vec3 rock_color = texture(rock_albedo, uv).rgb;

	// Blend weights are interpolated from the vertex stage. This removes
	// two low-frequency texture fetches from every mobile fragment.
	float grass_weight = terrain_weights.x;
	float mud_weight = terrain_weights.y;
	float leaf_weight = terrain_weights.z;
	float rock_weight = terrain_weights.w;

	vec3 blended_color = grass_color * grass_weight
		+ soil_color * mud_weight
		+ leaf_mud_color * leaf_weight
		+ rock_color * rock_weight;

	// Broad, smooth world-space variation breaks up the repeated 1K material
	// tiles without another texture lookup or visible procedural noise pattern.
	float macro_variation = value_noise(world_position.xz * 0.035);
	float fine_variation = value_noise(world_position.xz * 0.21);
	float color_variation = 0.91 + macro_variation * 0.10 + fine_variation * 0.035;
	ALBEDO = blended_color * color_variation;

	// Two selective normal reads recover real surface relief on grass and rock
	// while avoiding the twelve per-pixel PBR reads of the desktop four-layer path.
	vec3 grass_normal_sample = texture(grass_normal, uv).rgb * 2.0 - 1.0;
	vec3 rock_normal_sample = texture(rock_normal, uv).rgb * 2.0 - 1.0;
	vec3 blended_normal = normalize(mix(grass_normal_sample, rock_normal_sample, rock_weight));
	NORMAL_MAP = blended_normal * 0.5 + 0.5;
	ROUGHNESS = mix(0.93, 0.80, rock_weight);
	SPECULAR = 0.16;
}
