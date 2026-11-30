#[vertex]
#version 450
void main() {
    vec2 p = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
#[fragment]
#version 450
layout(location = 0) out vec4 reflection_light;
layout(set = 0, binding = 0) uniform sampler2D scene_color;
layout(set = 0, binding = 1) uniform sampler2D scene_depth;
layout(set = 0, binding = 2) uniform sampler2D material_mask;
layout(push_constant, std430) uniform Settings {
    mat4 inverse_projection;
    vec4 projection_terms;
    vec4 params; // strength, ray distance, thickness, step count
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

vec2 screen_position(vec3 p) {
    vec2 clip = p.xy * settings.projection_terms.xy / max(-p.z, 0.001);
    return clip * 0.5 + 0.5;
}

vec2 decode_srgb(vec2 value) {
    return mix(value / 12.92, pow((value + 0.055) / 1.055, vec2(2.4)), step(vec2(0.04045), value));
}

void main() {
    vec2 uv = (floor(gl_FragCoord.xy / settings.viewport.zw * settings.viewport.xy) + 0.5) / settings.viewport.xy;
    reflection_light = vec4(0.0);
    float depth = texture(scene_depth, uv).r;
    if (depth <= 0.00001) return;
    vec2 mask = decode_srgb(texture(material_mask, uv).rg);
    if (mask.y <= 0.00001) return;
    vec3 center = view_position(uv, depth);
    vec3 mask_position = view_position(uv, mask.y);
    if (abs(mask_position.z - center.z) > max(0.3, -center.z * 0.025)) return;
    float roughness = clamp(mask.x, 0.0, 1.0);
    // Native SSR rejects rough surfaces before ray marching.
    if (roughness >= 0.7) return;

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
    vec3 incident = normalize(center);
    vec3 direction = normalize(reflect(incident, normal));
    if (dot(direction, normal) < 0.0) direction = normalize(reflect(direction, normal));
    int steps = clamp(int(settings.params.w), 1, 48);
    float step_length = settings.params.y / float(steps);
    float previous_gap = -1.0;
    for (int i = 1; i <= steps; i++) {
        vec3 ray = center + normal * 0.08 + direction * step_length * float(i);
        if (ray.z >= -0.05) break;
        vec2 hit_uv = screen_position(ray);
        if (any(lessThanEqual(hit_uv, vec2(0.005))) || any(greaterThanEqual(hit_uv, vec2(0.995)))) break;
        float hit_depth = texture(scene_depth, hit_uv).r;
        if (hit_depth <= 0.00001) continue;
        vec3 hit = view_position(hit_uv, hit_depth);
        float gap = hit.z - ray.z;
        if (i > 1 && previous_gap < 0.0 && gap >= 0.0 && gap < settings.params.z) {
            float confidence = 1.0 - smoothstep(0.0, settings.params.z, gap);
            confidence *= confidence;
            float edge = smoothstep(0.0, 0.08, min(min(hit_uv.x, hit_uv.y), min(1.0 - hit_uv.x, 1.0 - hit_uv.y)));
            float distance_fade = 1.0 - float(i - 1) / float(steps);
            float fresnel = 0.08 + 0.92 * pow(1.0 - max(dot(-incident, normal), 0.0), 5.0);
            vec3 sampled = texture(scene_color, hit_uv).rgb;
            sampled /= 1.0 + dot(sampled, vec3(0.2126, 0.7152, 0.0722));
            reflection_light = vec4(min(sampled * settings.params.x * (1.0 - roughness) * confidence * edge * distance_fade * fresnel, vec3(0.3)), 1.0);
            break;
        }
        previous_gap = gap;
    }
}
