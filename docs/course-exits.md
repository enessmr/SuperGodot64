# Straight-down star exits

THI (13), PSS (19), TOTWC (21) and VCUTM (22) use falling star returns.
`CustomGlobals.star_exit_falls_straight()` selects these courses for the shared
PowerStar return; VCUTM's scene path is also recognized when launched directly.
TOTWC's dedicated `return_after_star()` explicitly marks its return as falling.

A successful return with `falling_exit` starts the native
`ACT_FALLING_EXIT_AIRBORNE` at the return marker with zero velocity. This action
keeps horizontal speed at zero throughout the fall, then uses the existing star
exit landing completion. The ordinary `ACT_EXIT_AIRBORNE` action would inject
backward speed after 16 ticks regardless of its initial forward velocity.

Course entrances retain their earlier behavior, including TOTWC's Wing Cap flight.
`tests/totwc_regression.tscn` checks the full star return, verifies zero horizontal
drift and no upward launch on every return tick, and confirms normal movement
resumes after landing.

Successful star returns convert the marker's Godot -Z forward to Mario's native
-X axis before starting the return. Mario therefore faces the marker direction
after landing without changing the native movement convention.
