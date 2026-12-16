#include openCJ\util;

onInit()
{
    precacheShader("white");
    precacheShader("black");
    maps\mp\gametypes\_hud::init();
    maps\mp\gametypes\_hud_message::init();
}