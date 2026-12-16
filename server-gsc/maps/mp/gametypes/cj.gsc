main()
{
    if (getCodVersion() == 4)
    {
        level.script = toLower(getcvar("mapname"));
    }
    // OpenCJ's own level fields are private to its scripts; map scripts get the stock
    // game-mode fields from the mapper API module.
    ocj\map::provideStockLevelFields();

    // Stock CoD4 game modes keep every joined player in level.players, and map
    // scripts loop over it. Stock creates it empty at game start, just after the
    // map's main(); creating it here also covers map code that runs in main().
    // OpenCJ's connect and disconnect handlers keep it current. Maps can overwrite
    // it, so OpenCJ only maintains it and never relies on its contents.
    level.players = [];
}

onStartGameType()
{
	allowed[0] = "sd";
	allowed[1] = "bombzone";
	allowed[2] = "blocker";
	maps\mp\gametypes\_gameobjects::main(allowed);
}