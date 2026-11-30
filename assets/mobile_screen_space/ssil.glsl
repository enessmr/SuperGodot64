#[vertex]
#version 450
void main() {
    vec2 p = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
#[fragment]
#version 450
layout(location = 0) out vec4 indirect_light;
layout(set = 0, binding = 0) uniform sampler2D scene_color;
layout(set = 0, binding = 1) uniform sampler2D scene_depth;
layout(push_constant, std430) uniform Settings {
    mat4 inverse_projection;
    vec4 projection_terms;
    vec4 params; // strength, radius, maximum added light, tap count
    vec4 viewport;
} settings;

vec3 view_position(vec2 uv, float depth) {
    // Nearest depth belongs to a full-resolution texel center, not the
    // subpixel position of a low-resolution effect sample.
    uv = (floor(clamp(uv, vec2(0.0), vec2(0.999999)) * settings.viewport.xy) + 0.5) / settings.viewport.xy;
    vec4 p = settings.inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
    return p.xyz / p.w;
}

vec3 position_at(vec2 uv) {
    return view_position(uv, texture(scene_depth, uv).r);
}

void main() {
    vec2 uv = (floor(gl_FragCoord.xy / settings.viewport.zw * settings.viewport.xy) + 0.5) / settings.viewport.xy;
    float depth = texture(scene_depth, uv).r;
    indirect_light = vec4(0.0);
    if (depth <= 0.00001) return;
    vec3 center = view_position(uv, depth);
    vec2 texel = 1.0 / settings.viewport.xy;
    vec3 left = position_at(clamp(uv - vec2(texel.x, 0.0), texel, 1.0 - texel));
    vec3 right = position_at(clamp(uv + vec2(texel.x, 0.0), texel, 1.0 - texel));
    vec3 up = position_at(clamp(uv - vec2(0.0, texel.y), texel, 1.0 - texel));
    vec3 down = position_at(clamp(uv + vec2(0.0, texel.y), texel, 1.0 - texel));
    vec3 dx = length(right - center) < length(center - left) ? right - center : center - left;
    vec3 dy = length(down - center) < length(center - up) ? down - center : center - up;
    vec3 crossed = cross(dy, dx);
    if (dot(crossed, crossed) < 1e-16) return;
    vec3 normal = normalize(crossed);
    if (dot(normal, -normalize(center)) < 0.0) normal = -normal;

    float radius = max(settings.params.y, 0.001);
    float screen_radius = clamp(radius * settings.projection_terms.x * settings.viewport.x / max(-center.z, 0.1) * 0.5, 2.0, 28.0);
    int taps = clamp(int(settings.params.w), 1, 24);
    vec3 bounce = vec3(0.0);
    for (int i = 0; i < taps; i++) {
        float fraction = (float(i) + 0.5) / float(taps);
        float angle = float(i) * 2.39996323;
        vec2 sample_uv = uv + vec2(cos(angle), sin(angle)) * screen_radius * sqrt(fraction) * texel;
        if (any(lessThanEqual(sample_uv, vec2(0.0))) || any(greaterThanEqual(sample_uv, vec2(1.0)))) continue;
        float sample_depth = texture(scene_depth, sample_uv).r;
        if (sample_depth <= 0.00001) continue;
        vec3 delta = view_position(sample_uv, sample_depth) - center;
        float distance_to_sample = length(delta);
        float influence = max(dot(normal, delta / max(distance_to_sample, 0.001)) - 0.1, 0.0)
            * max(1.0 - distance_to_sample / radius, 0.0);
        if (influence <= 0.0) continue;
        // A foreground character must not paint its silhouette onto the wall
        // or floor behind it. Native SSIL rejects emitters facing away from
        // the receiver; reconstruct that emitter normal from nearby depth.
        vec2 right_uv = clamp(sample_uv + vec2(texel.x, 0.0), texel, 1.0 - texel);
        vec2 down_uv = clamp(sample_uv + vec2(0.0, texel.y), texel, 1.0 - texel);
        float right_depth = texture(scene_depth, right_uv).r;
        float down_depth = texture(scene_depth, down_uv).r;
        if (right_depth <= 0.00001 || down_depth <= 0.00001) continue;
        vec3 sample_position = center + delta;
        vec3 tangent_x = view_position(right_uv, right_depth) - sample_position;
        vec3 tangent_y = view_position(down_uv, down_depth) - sample_position;
        if (abs(tangent_x.z) > radius * 0.25 || abs(tangent_y.z) > radius * 0.25) continue;
        vec3 sample_normal = normalize(cross(tangent_y, tangent_x));
        if (dot(sample_normal, -normalize(sample_position)) < 0.0) sample_normal = -sample_normal;
        influence *= smoothstep(0.02, 0.25, dot(sample_normal, -delta / max(distance_to_sample, 0.001)));
        if (influence <= 0.0) continue;
        vec3 sample_color = texture(scene_color, sample_uv).rgb;
        // Rendered radiance contains direct sunlight and material emission.
        // Black emission adds nothing; a sunlit non-emissive surface still bounces light.
        sample_color /= 1.0 + dot(sample_color, vec3(0.299, 0.587, 0.114));
        bounce += sample_color * influence / float(taps);
    }
    indirect_light = vec4(min(bounce * settings.params.x,
        vec3(settings.params.z)), 1.0);
}
