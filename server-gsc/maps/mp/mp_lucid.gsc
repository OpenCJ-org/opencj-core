// mp_lucid by Enter1337. OpenCJ cleanup of the original map script:
// - the credit boards at spawn are removed; each finish message names the creator
//   and thanks the helpers and testers instead;
// - finish messages reach only the finishing player (OpenCJ announces finishes);
// - teleports use the shared per-player helper.
main()
{
	maps\mp\_load::main();
	//maps\mp\_teleport::main();

	game["allies"] = "marines";
	game["axis"] = "opfor";
	game["attackers"] = "allies";
	game["defenders"] = "axis";
	game["allies_soldiertype"] = "desert";
	game["axis_soldiertype"] = "desert";

	setdvar( "r_specularcolorscale", "8" );

	thread easycong();
	thread intercong();
	thread funcong();
	thread hardcong();
	thread teleport();
}

//******************************************************************************
// teleport
//******************************************************************************
teleport()
{
    maps\mp\_opencj_map_players::teleports("enter", 0.1, false);
}

//******************************************************************************
// hardcong
//******************************************************************************

		hardcong() {
	t = getent("hardcong","targetname");
	while(1) {
		t waittill ("trigger", p);
        if (!maps\mp\_opencj_map::isPlayerActor(p))
        {
            continue;
        }
            if (!isdefined(p.finished_hard)) {
            p showFinishCredits("^1Hard");
            p.finished_hard = true;
            }
	}
}

//******************************************************************************
// intercong
//******************************************************************************

		intercong() {
	t = getent("intercong","targetname");
	while(1) {
		t waittill ("trigger", p);
        if (!maps\mp\_opencj_map::isPlayerActor(p))
        {
            continue;
        }
            if (!isdefined(p.finished_inter)) {
            p showFinishCredits("^4Inter");
            p.finished_inter = true;
            }
	}
}

//******************************************************************************
// funcong
//******************************************************************************

		funcong() {
	t = getent("funcong","targetname");
	while(1) {
		t waittill ("trigger", p);
        if (!maps\mp\_opencj_map::isPlayerActor(p))
        {
            continue;
        }
            if (!isdefined(p.finished_fun)) {
            p showFinishCredits("^6Fun");
            p.finished_fun = true;
            }
	}
}

//******************************************************************************
// easycong
//******************************************************************************

		easycong() {
	t = getent("easycong","targetname");
	while(1) {
		t waittill ("trigger", p);
        if (!maps\mp\_opencj_map::isPlayerActor(p))
        {
            continue;
        }
            if (!isdefined(p.finished_easy)) {
            p showFinishCredits("^2Easy");
            p.finished_easy = true;
            }
	}
}

// The map credited its creator and helpers on boards at spawn. OpenCJ shows the
// credits at the finish instead, to the finishing player only; OpenCJ itself
// announces the finish to everyone.
showFinishCredits(routeName)
{
    self iPrintLnBold("^7You finished " + routeName + "^7! Map by ^7Enter1337");
    self iPrintLn("^7Thanks to Funk, Noob, AlterEgo and Boat for Radiant and mapping help, and to all who tested");
}
