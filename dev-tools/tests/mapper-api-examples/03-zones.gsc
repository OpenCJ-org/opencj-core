// Title: No-save zones, load zones and hints
// Players cannot save on the lava platforms, touching the lava loads their last save,
// and a hint shows near the hard jump.
#include ocj\map;

main()
{
    maps\mp\_load::main();
    ocjNoSaveZones("lava_platforms");
    ocjLoadZones("lava");
    ocjMessageZones("hard_jump_hint", "Strafe left before the jump");
}
