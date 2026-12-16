// Stand-in for stock maps\mp\_flashgrenades, for old map scripts (see ocj\map).
// A flash in a map is a scare effect; it fades the player's screen to black and back
// instead of a white flash.

applyFlash(duration, rumbleDuration)
{
    self ocj\map::ocjFade(duration);
}
