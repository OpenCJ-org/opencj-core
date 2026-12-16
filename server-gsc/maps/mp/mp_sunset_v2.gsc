// mp_sunset_v2 by Toxic. OpenCJ cleanup of the original map script:
// - the welcome and special-thanks notices after every spawn are gone; the credit and
//   the thanks now follow each finish message instead;
// - finish and roof messages reach only the player who reached them, once per connection;
// - teleports only move the player who touches them.
main()
{
	maps\mp\_load::main();

	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "axis";
	game["defenders"] = "allies";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	thread finishMessage("remake_end", "finished ^3Remake^7!");
	thread finishMessage("hard_end", "finished ^1Hard^7!");
	thread finishMessage("hardplus_end", "finished ^1Hard+^7!");
	thread finishMessage("int_end", "finished ^4Inter^7!");
	thread finishMessage("int+_end", "finished ^4Inter+^7!");
	thread finishMessage("ez_end", "finished ^2Easy^7!");
	thread finishMessage("adv_end", "finished ^6Advanced!!");
	thread finishMessage("beamed_end", "finished ^6Beamed!!");
	thread finishMessage("beamedplus_end", "finished ^6Beamed+");
	thread finishMessage("bonuseasy_end", "finished ^2Bonus Easy^7!");
	thread finishMessage("bonusinter_end", "finished ^4Bonus Inter^7!");
	thread finishMessage("bonushard_end", "finished ^1Bonus Hard^7!");

	thread roofMessage("adv_roof", "landed ^6Advanced Roof!!");
	thread roofMessage("beamed_roof", "landed ^6Beamed Roof!!");
	thread roofMessage("bonuseasy_roof", "landed ^2Bonus Easy Roof^7!");
	thread roofMessage("bonuseasy_rooftop", "landed ^2Bonus Easy Roof Top^7!");
	thread roofMessage("bonusinter_roof", "landed ^4Bonus Inter Roof^7!");
	thread roofMessage("bonushard_roof", "landed ^1Bonus Hard Roof^7!");

	// The original waited 0.1 seconds after each teleport.
	teleportCooldownSeconds = 0.1;
	maps\mp\_opencj_map_players::teleports("teleport", teleportCooldownSeconds, false);
}

// OpenCJ announces every finish itself; this is the map's own line and credit.
finishMessage(targetName, achievement)
{
	trigger = getEnt(targetName, "targetname");
	if (!isDefined(trigger))
	{
		return;
	}
	for (;;)
	{
		trigger waittill("trigger", player);
		if (player isFirstVisit(targetName))
		{
			player iPrintLnBold("You " + achievement + " ^7Map by ^2Toxic");
			player iPrintLn("^7Special thanks to: ^1Sycotic, Sep, toXijeE, Skazy, Treaxer, Straub, Funk^7");
		}
	}
}

roofMessage(targetName, achievement)
{
	trigger = getEnt(targetName, "targetname");
	if (!isDefined(trigger))
	{
		return;
	}
	for (;;)
	{
		trigger waittill("trigger", player);
		if (player isFirstVisit(targetName))
		{
			player iPrintLnBold("You " + achievement);
		}
	}
}

// Each message is shown once per connection; the original repeated it to everyone
// at most every three minutes.
isFirstVisit(targetName)
{
	if (!maps\mp\_opencj_map_players::canActivate(self))
	{
		return false;
	}
	if (!isDefined(self.sunsetReached))
	{
		self.sunsetReached = [];
	}
	if (isDefined(self.sunsetReached[targetName]))
	{
		return false;
	}
	self.sunsetReached[targetName] = true;
	return true;
}

