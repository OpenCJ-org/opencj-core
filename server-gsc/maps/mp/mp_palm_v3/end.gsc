main()
{
	ends = GetEntArray("end", "targetname");
    for(i = 0; i < ends.size; i++)
    {
        ends[i] thread checkEnd();
    }
}

checkEnd()
{
	while(true) {
		self waittill("trigger", player);
        if (!maps\mp\_opencj_map::isPlayerActor(player))
        {
            continue;
        }

		route = self.script_noteworthy;
        if (!isDefined(route) || !isDefined(level.routes[route]))
        {
            continue;
        }

		if (!isDefined(player.finishedRoutes))
        {
            player.finishedRoutes = [];
        }
        if (!IsDefined(player.finishedRoutes[route])) {
			player.finishedRoutes[route] = true;
			iPrintLnBold("^3" + player.name + "^7 finished ^2" + level.routes[route] + "^7!");
			player iPrintLn("You have finished " + player.finishedRoutes.size + " of " + level.routes.size + " routes!");
		}

        // Finish flags are per player; keep listening for other players.
	}
}
