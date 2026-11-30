/* Normal Mario, normal gravity. References: Petari MarioJump.cpp
 * trySpinJump/procJump/doAirWalk, MarioMagic.cpp, MarioConst.cpp.
 * One SM64 tick executes two SMG frames, including collision at each frame.
 * Positions share the existing centimetre scale. Exported velocities are
 * converted back to SM64 units/30-Hz-tick before returning to the host.
 */
#include <math.h>
#include "../../libsm64.h"
#include "../include/sm64.h"
#include "../include/mario_animation_ids.h"
#include "../include/mario_geo_switch_case_ids.h"
#include "../engine/math_util.h"
#include "mario.h"
#include "mario_step.h"
#include "camera.h"
#include "mario_petari_spin.h"
extern s32 lava_boost_on_wall(struct MarioState *m);

static float clampf_spin(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static void spin_input(struct MarioState *m, float *x, float *z) {
    /* Use the raw linear stick: intendedMag has SM64's squared response. */
    float magnitude = clampf_spin(m->controller->stickMag / 64.0f, 0, 1);
    *x = sins(m->intendedYaw) * magnitude;
    *z = coss(m->intendedYaw) * magnitude;
}

static void spin_animation(struct MarioState *m) {
    set_mario_animation(m, MARIO_ANIM_TWIRL);
    m->twirlYaw += 0x3000;
    m->marioObj->header.gfx.angle[1] = m->faceAngle[1] + m->twirlYaw;
    m->marioBodyState->handState = MARIO_HAND_FISTS;
}

static void export_velocity(struct MarioState *m, float x, float y, float z) {
    m->vel[0] = m->slideVelX = 2.0f * x;
    m->vel[1] = 2.0f * y;
    m->vel[2] = m->slideVelZ = 2.0f * z;
    m->forwardVel = m->vel[0] * sins(m->faceAngle[1]) + m->vel[2] * coss(m->faceAngle[1]);
}

static int finish_air(struct MarioState *m, unsigned int action, float x, float y, float z) {
    /* SM64 freefall stores planar speed along facing. Preserve the actual
     * resulting trajectory when handing control back to that action. */
    float speed = sqrtf(x*x + z*z);
    if (speed > 0.001f) m->faceAngle[1] = atan2s(z, x);
    export_velocity(m, x, y, z);
    m->forwardVel = speed * 2.0f;
    set_mario_action(m, action, 0);
    return FALSE;
}

int act_petari_spin_air(struct MarioState *m) {
    float x = m->vel[0] * 0.5f, y = m->vel[1] * 0.5f, z = m->vel[2] * 0.5f;
    float input_x, input_z;
    if (m->actionTimer == 0) {
        /* SM64 has no normalized mWalkSpeed. Adapt its incoming forward
         * speed to Petari's 13 units/frame walk speed, then apply the actual
         * mJumpTornadoSpeed=5 launch. This is the only locomotion bridge. */
        float walk = sqrtf(clampf_spin(m->forwardVel / 26.0f, 0.0f, 4.0f));
        x = sins(m->faceAngle[1]) * walk * 5.0f;
        z = coss(m->faceAngle[1]) * walk * 5.0f;
        y = 12.0f; /* replaces vertical speed, not max(old, boost) */
        m->twirlYaw = 0;
    }
    if (m->input & INPUT_Z_PRESSED) {
        finish_air(m, ACT_GROUND_POUND, x, y, z);
        return FALSE;
    }
    spin_input(m, &input_x, &input_z);
    for (int substep = 0; substep < 2; ++substep) {
        /* procJump queues mJumpVec before gravity; doAirWalk then adds a
         * separate descending displacement and updates the next jump vector.
         * Spin bypasses front reduction, backward braking, and speed killer. */
        float next_y = fmaxf(-35.0f, y - (y > 0.0f ? 0.25f : 0.0625f));
        float extra = next_y <= 0.0f ? 13.0f * 0.15f : 0.0f;
        m->vel[0] = x + input_x * extra;
        m->vel[1] = y;
        m->vel[2] = z + input_z * extra;
        int result = perform_air_step(m, 0);
        if (result == AIR_STEP_LANDED)
            return finish_air(m, ACT_FREEFALL_LAND, x, 0, z);
        if (result == AIR_STEP_HIT_LAVA_WALL) {
            export_velocity(m, x, y, z);
            lava_boost_on_wall(m);
            return FALSE;
        }
        if (m->vel[1] == 0.0f && y > 0.0f) next_y = 0.0f;
        x += input_x * (13.0f * 5.0f / 300.0f);
        z += input_z * (13.0f * 5.0f / 300.0f);
        float speed = sqrtf(x*x + z*z);
        if (speed > 6.0f) { x *= 6.0f / speed; z *= 6.0f / speed; }
        if (result == AIR_STEP_HIT_WALL && m->wall) {
            float inward = x*m->wall->normal.x + z*m->wall->normal.z;
            if (inward < 0) {
                x -= inward*m->wall->normal.x;
                z -= inward*m->wall->normal.z;
            }
        }
        y = next_y;
        if (++m->actionTimer >= 24)
            return finish_air(m, ACT_FREEFALL, x, y, z);
    }
    export_velocity(m, x, y, z);
    spin_animation(m);
    return FALSE;
}

int act_petari_spin_ground(struct MarioState *m) {
    float input_x, input_z;
    float walk = sqrtf(clampf_spin(m->forwardVel / 26.0f, 0, 4));
    if (m->input & INPUT_A_PRESSED) return set_mario_action(m, ACT_JUMP, 0);
    if (m->input & INPUT_Z_PRESSED) return set_mario_action(m, ACT_CROUCHING, 0);
    spin_input(m, &input_x, &input_z);
    /* MarioMagic calls mainMove/updateWalkSpeed: it does NOT launch a jump
     * or apply the air spin's launch reduction on the ground. */
    float target = sqrtf(input_x*input_x + input_z*input_z);
    const float thresholds[] = {0.15f, 0.3f, 0.45f, 0.6f, 0.7f, 0.85f, 0.99f};
    const float targets[] = {0, 0.15f, 0.25f, 0.4f, 0.5f, 0.6f, 0.8f, 1};
    int index = 0;
    while (index < 7 && target >= thresholds[index]) ++index;
    target = targets[index];
    for (int substep = 0; substep < 2; ++substep) {
        if (target > 0) {
            float turn = walk <= 0.1f ? 0.9f : (index < 5 ? 0.04f : 0.15f);
            s16 difference = (s16)(m->intendedYaw - m->faceAngle[1]);
            m->faceAngle[1] += (s16)clampf_spin(difference * turn, -0x1000, 0x1000);
        }
        /* mainMove uses mWalkSpeed squared for planar displacement. */
        float x = sins(m->faceAngle[1]) * walk * walk * 13.0f;
        float z = coss(m->faceAngle[1]) * walk * walk * 13.0f;
        m->vel[0] = x; m->vel[1] = 0; m->vel[2] = z;
        int result = perform_ground_step(m);
        if (result == GROUND_STEP_LEFT_GROUND)
            return finish_air(m, ACT_FREEFALL, x, 0, z);
        float inertia = walk > 1.0f ? 0.8f : (0.94f - 0.04f * walk);
        if (target == 0) inertia = 0.85f;
        walk = walk * inertia + target * (1.0f - inertia);
        if (result == GROUND_STEP_HIT_WALL) walk = 0;
        ++m->actionTimer;
        if (m->actionTimer >= 25) {
            export_velocity(m, sins(m->faceAngle[1])*walk*walk*13.0f, 0,
                coss(m->faceAngle[1])*walk*walk*13.0f);
            set_mario_action(m, target > 0 ? ACT_WALKING : ACT_IDLE, 0);
            return FALSE;
        }
    }
    export_velocity(m, sins(m->faceAngle[1])*walk*walk*13.0f, 0, coss(m->faceAngle[1])*walk*walk*13.0f);
    /* MarioMagic normally exits on animation end. With the requested SM64
     * twirl animation, its 25-frame light effect sets the exit boundary. */
    spin_animation(m);
    return FALSE;
}

/* MarioFoo.cpp jet acceleration, hover, steering inertia, and release boost.
 * Keep SM64's signed pitch convention for Wing Cap controls and Lakitu.
 * forwardVel stores twice the 60 Hz speed; angleVel retains filtered sticks.
 */
static int finish_flight(struct MarioState *m, unsigned int action, float x, float y, float z) {
    m->faceAngle[0] = m->faceAngle[2] = 0;
    m->angleVel[0] = m->angleVel[1] = 0;
    if (m->area->camera->mode == CAMERA_MODE_BEHIND_MARIO)
        set_camera_mode(m->area->camera, m->area->camera->defMode, 1);
    return finish_air(m, action, x, y, z);
}

int act_petari_fly(struct MarioState *m) {
    if (m->actionTimer == 0) {
        float planar = sqrtf(m->vel[0]*m->vel[0] + m->vel[2]*m->vel[2]);
        float pitch = atan2f(m->vel[1], planar);
        float incoming_speed = sqrtf(planar*planar + m->vel[1]*m->vel[1]) * 0.5f;
        if (planar > 0.001f) m->faceAngle[1] = atan2s(m->vel[2], m->vel[0]);
        m->faceAngle[0] = (s16)(clampf_spin(pitch, -1.04719755f, 1.04719755f) * (32768.0f/3.14159265f));
        m->angleVel[0] = m->angleVel[1] = 0;
        m->forwardVel = fmaxf(incoming_speed, 6.0f) * 2.0f;
        m->actionState = (m->controller->buttonDown & A_BUTTON) != 0;
        m->actionArg = (24 << 8); /* one entry barrel roll; retain momentum */
        m->twirlYaw = 0;
        if (m->area->camera->mode != CAMERA_MODE_BEHIND_MARIO)
            set_camera_mode(m->area->camera, CAMERA_MODE_BEHIND_MARIO, 1);
    }
    if (!(m->flags & MARIO_WING_CAP) || (m->input & INPUT_Z_PRESSED)) {
        return finish_flight(m, ACT_FREEFALL, m->vel[0]*0.5f, m->vel[1]*0.5f, m->vel[2]*0.5f);
    }
    float speed = m->forwardVel * 0.5f;
    float pitch = m->faceAngle[0] * (3.14159265f / 32768.0f);
    float pitch_stick = m->angleVel[0] / 16384.0f;
    float yaw_stick = m->angleVel[1] / 16384.0f;
    float x = 0, y = 0, z = 0;
    unsigned int boost = m->actionArg & 0xFF, spin_frames = m->actionArg >> 8;
    if (!(m->controller->buttonDown & A_BUTTON)) m->actionState = 0;
    const int braking = (m->controller->buttonDown & A_BUTTON) && !m->actionState;
    for (int step = 0; step < 2; ++step) {
        float target_speed = 18.0f, accelerate = 1.02f, decelerate = 0.98f;
        if (braking) {
            target_speed = 0;
            decelerate = 0.9f;
            boost = 20;
        } else if (boost) {
            --boost;
            target_speed *= 2.0f;
            accelerate = 1.2f;
        }
        if (speed < target_speed) speed = fmaxf(speed, 1.0f) * accelerate;
        else if (speed > target_speed) speed *= decelerate;
        /* A holds a hover; releasing A gives the 20-frame jet boost. */
        if (braking && speed < 0.01f) speed = 0;

        pitch_stick = pitch_stick*0.5f + (m->controller->stickY/64.0f)*0.5f;
        yaw_stick = yaw_stick*0.6f + (m->controller->stickX/64.0f)*0.4f;
        float speed_ratio = 1.0f - clampf_spin(speed / 11.5f, 0, 1);
        /* Same input direction as update_flying_pitch: pull back to climb.
         * Petari's filtered sticks remain, while neutral holds the trajectory
         * instead of driving the polar angle toward a vertical dive. */
        pitch = clampf_spin(pitch + pitch_stick * (braking ? 0.02f : 0.04f),
            -1.04719755f, 1.04719755f);
        m->faceAngle[1] += (s16)((speed_ratio + 2.0f) * yaw_stick * 0.012f * (32768.0f/3.14159265f));
        x = sins(m->faceAngle[1])*cosf(pitch)*speed;
        y = sinf(pitch)*speed;
        z = coss(m->faceAngle[1])*cosf(pitch)*speed;
        m->vel[0] = x; m->vel[1] = y; m->vel[2] = z;
        int result = perform_air_step(m, 0);
        if (result == AIR_STEP_LANDED) {
            return finish_flight(m, ACT_FREEFALL_LAND, x, 0, z);
        }
        if (result == AIR_STEP_HIT_LAVA_WALL) {
            m->faceAngle[0] = 0;
            export_velocity(m,x,y,z);
            return lava_boost_on_wall(m);
        }
        if (result == AIR_STEP_HIT_WALL) {
            return finish_flight(m, ACT_FREEFALL, 0, fminf(y,0), 0);
        }
        if (m->vel[1] == 0 && y > 0) {
            speed *= 0.9f;
            pitch = fminf(pitch, 0.0f);
        }
        ++m->actionTimer;
        if (spin_frames) --spin_frames;
    }
    export_velocity(m,x,y,z);
    m->forwardVel = speed*2.0f;
    m->faceAngle[0] = (s16)(pitch * (32768.0f/3.14159265f));
    m->angleVel[0] = (s16)(pitch_stick*16384);
    m->angleVel[1] = (s16)(yaw_stick*16384);
    m->actionArg = boost | (spin_frames << 8);
    set_mario_animation(m, MARIO_ANIM_WING_CAP_FLY);
    m->marioBodyState->handState = MARIO_HAND_OPEN;
    m->marioObj->header.gfx.angle[0] = -m->faceAngle[0];
    m->marioObj->header.gfx.angle[2] = (s16)(-yaw_stick * 6553.6f);
    if (spin_frames) {
        m->marioObj->header.gfx.angle[2] += (s16)(((24 - spin_frames) * 65536u) / 24);
    }
    return FALSE;
}
