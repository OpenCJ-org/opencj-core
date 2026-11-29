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

	thread txt1();
	thread txt2();
	thread txt3();
	thread txt4();
	thread txt5();
	thread easycong();
	thread intercong();
	thread funcong();
	thread hardcong();
	thread teleport();
}

//******************************************************************************
// txt1
//******************************************************************************

txt1()
{
    maps\mp\_opencj_map_players::messageTriggers("txt1", "^0Thx to ^6Funk, ^5Noob, ^1AlterEgo, and ^4Boat ^0for Radiant help!", 5);
}

//******************************************************************************
// txt2
//******************************************************************************

txt2()
{
    maps\mp\_opencj_map_players::messageTriggers("txt2", "^0Thx to ^6Funk, ^5Noob, and ^4Boat ^0for mapping help!", 5);
}

//******************************************************************************
// txt3
//******************************************************************************

txt3()
{
    maps\mp\_opencj_map_players::messageTriggers("txt3", "^0Thx to all who tested", 5);
}

//******************************************************************************
// txt4
//******************************************************************************

txt4()
{
    maps\mp\_opencj_map_players::messageTriggers("txt4", "^3Unique Funk Noob AlterEgo Tuatara Treaxer Viruz GBR_ Megan FraMe Pawnz Drizzjeh NoobAim Alex_Yar Fee4ka", 5);
}

//******************************************************************************
// txt5
//******************************************************************************

txt5()
{
    maps\mp\_opencj_map_players::messageTriggers("txt5", "^0Map By ^7Enter1337", 5);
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
            iprintln ("^5" + p.name + " ^7finished ^1Hard!");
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
            iprintln ("^5" + p.name + " ^7finished ^4Inter!");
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
            iprintln ("^5" + p.name + " ^7finished ^6Fun!");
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
            iprintln ("^5" + p.name + " ^7finished ^2Easy!");
            p.finished_easy = true;
            }
	}
}
