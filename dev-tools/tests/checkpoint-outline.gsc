// Delete live geometry during the real outline renderer's yielding batches.
main()
{
    if(getCvarInt("opencj_isolated_demo_test") != 1)
    {
        return;
    }
    level.outlineChecks = 0;
    level.outlineFailures = 0;
    wait 2;
    editor = addTestClient();
    wait 0.2;
    check(isDefined(editor), "isolated editor is available");
    if(!isDefined(editor))
    {
        reportCompletion();
        return;
    }
    editor.sessionTeam = "allies";
    editor.sessionState = "playing";
    editor spawn((0, 0, 1000), (0, 0, 0));
    editor freezeControls(true);
    editor prepareDraft(1);
    editor checkDeletionWhileDrawing(1);
    editor prepareDraft(7);
    editor checkDeletionWhileDrawing(7);
    reportCompletion();
}

prepareDraft(alternativeCount)
{
    self.cpc = spawnStruct();
    self.cpc.route = "outline_test";
    self.cpc.routeHex = "#00ff00";
    self.cpc.routeColor = (0, 1, 0);
    self.cpc.path = "outline_test";
    self.cpc.revision = 0;
    self.cpc.history = [];
    self.cpc.rows = [];
    self.cpc.selected = 0;
    self.cpc.testing = false;
    self.cpc.viewers = [];
    self.cpc.drawCommands = 0;
    self.cpc.draft = openCJ\checkpointCreation::_empty();
    self.cpc.draft.points = octagon(0);
    self.cpc.draft.double = true;
    for(i = 0; i < alternativeCount; i++)
    {
        self.cpc.draft.alternatives[i] = octagon((i + 1) * 200);
    }
    self.cpc.rows[0] = openCJ\checkpointCreation::_encode(self.cpc.draft);
}

checkDeletionWhileDrawing(alternativeCount)
{
    preview = self openCJ\checkpointCreation::previewSelection();
    self.fixtureDrawingDone = false;
    self thread drawPreview(preview);
    // Eight corners emit 32 commands per area. At 12 commands per 50 ms,
    // the renderer is inside its first alternative between 150 and 200 ms.
    wait 0.15;
    check(!self.fixtureDrawingDone, "deletion overlaps a suspended outline batch");
    for(i = 0; i < alternativeCount; i++)
    {
        self openCJ\checkpointCreation::_action("deletearea");
        wait 0.05;
    }
    check(self.cpc.draft.alternatives.size == 0 && self.cpc.draft.double,
          "live deletion removes alternatives and preserves requirements");
    check(preview.checkpoint.alternatives.size == alternativeCount,
          "in-progress preview retains all of its original areas");
    deadlineMs = getTime() + 4000;
    while(!self.fixtureDrawingDone && getTime() < deadlineMs)
    {
        wait 0.05;
    }
    check(self.fixtureDrawingDone, "outline completes after concurrent area deletion");
    confirmed = openCJ\checkpointCreation::_decode(self.cpc.rows[0]);
    check(confirmed.alternatives.size == alternativeCount,
          "area deletion leaves confirmed geometry intact until Apply");
    self openCJ\checkpointCreation::_action("undo");
    check(self.cpc.draft.alternatives.size == 1,
          "Undo restores the most recently deleted area");
}

drawPreview(preview)
{
    self openCJ\checkpointCreation::drawSelectionNeighborhood(preview);
    self.fixtureDrawingDone = true;
}

octagon(x)
{
    points = [];
    points[0] = (x + 32, 0, 0);
    points[1] = (x + 96, 0, 0);
    points[2] = (x + 128, 32, 0);
    points[3] = (x + 128, 96, 0);
    points[4] = (x + 96, 128, 0);
    points[5] = (x + 32, 128, 0);
    points[6] = (x, 96, 0);
    points[7] = (x, 32, 0);
    return points;
}

check(passed, label)
{
    level.outlineChecks++;
    if(isDefined(passed) && passed)
    {
        printf("CPC OUTLINE PASS " + label + "\n");
    }
    else
    {
        level.outlineFailures++;
        printf("CPC OUTLINE FAIL " + label + "\n");
    }
}

reportCompletion()
{
    printf("CPC OUTLINE COMPLETE failures=" + level.outlineFailures + " checks=" + level.outlineChecks + "\n");
}
