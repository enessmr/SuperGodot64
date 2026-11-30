#ifndef MARIO_PETARI_SPIN_H
#define MARIO_PETARI_SPIN_H
/* Dedicated actions: animation is SM64's, movement is not ACT_TWIRLING. */
#define ACT_PETARI_SPIN_GROUND 0x0000047F
#define ACT_PETARI_SPIN_AIR    0x000008BF
#define PETARI_SPIN_GROUND_ARG 0x534D4701
#define PETARI_SPIN_AIR_ARG    0x534D4702
#define ACT_PETARI_FLY        0x000008BC
#define PETARI_FLY_ARG        0x534D4703
struct MarioState;
int act_petari_spin_ground(struct MarioState *m);
int act_petari_spin_air(struct MarioState *m);
int act_petari_fly(struct MarioState *m);
#endif
