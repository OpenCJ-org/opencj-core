// All connection-time menu work shares one request. The engine replaces unsent
// openMenu commands, so independent FPS/graphics/scoreboard requests lose work.
onConnected()
{
    self endon("disconnect");
    level endon("game_ended");
    if(getCodVersion() != 4)
    {
        return;
    }

    self.clientInitPending = true;
    self.clientInitAcknowledged = false;
    self.clientInitReady = false;
    self openCJ\fpsRegistration::begin();
    // Set once per connection, never once per retry: late duplicates must not
    // recapture graphics after saved settings apply or reset a held scoreboard.
    self setClientCvar("opencj_init_once", 1);
    self setClientCvar("opencj_init_fps", int(self.fpsRegistrationRequested));
    self thread watchAcknowledgement();

    // Retry about once per second, stopping early when the client acknowledges.
    maximumAttempts = 3;
    acknowledgementPollsPerAttempt = 20;
    acknowledgementPollSeconds = 0.05;
    for(attempt = 0; attempt < maximumAttempts; attempt++)
    {
        self openMenu("opencj_client_init");
        for(poll = 0; poll < acknowledgementPollsPerAttempt; poll++)
        {
            wait acknowledgementPollSeconds;
            if(self acknowledged())
            {
                break;
            }
        }
        if(self acknowledged())
        {
            break;
        }
        // The menu closes itself after its immediate work. Server closeMenu
        // would cancel a request that the client has deferred behind another UI.
    }

    self.clientInitReady = self acknowledged();
    self.clientInitPending = false;
    self notify("client_init_finished");
    self openCJ\fpsRegistration::finish();
    if(!self.clientInitReady)
    {
        printf("Client startup: client did not acknowledge initialization.\n");
    }
}

acknowledged()
{
    if(!self.clientInitAcknowledged)
    {
        return false;
    }
    if(!self.fpsRegistrationRequested)
    {
        return true;
    }
    return openCJ\fpsRegistration::hasRestoredFPS(self getUserInfo("com_maxfps"));
}

watchAcknowledgement()
{
    self endon("disconnect");
    self endon("client_init_finished");
    level endon("game_ended");
    for(;;)
    {
        self waittill("menuresponse", menu, response);
        // A response to this connection's request, not a persisted ready cvar.
        if(menu == "opencj_client_init" && response == "ready")
        {
            self.clientInitAcknowledged = true;
        }
    }
}

// Wait until this client has acknowledged all but a few of the reliable commands
// sent to it. The engine drops a client with more than 128 unacknowledged ones
// ("Server command overflow"), and a client acknowledges them only with its next
// packet: without this, a player with a high ping, or whose first frames after
// loading take long, is sent all of the connection's commands before answering.
// For a playing client the wait ends within a round trip. It has no deadline of
// its own: a client that stops sending packets is dropped by the engine's timeout.
// Test clients never have reliable commands queued. Callers own disconnect/map
// cancellation.
waitForReliableCommandRoom()
{
    // One connection step sends about 20 commands; 16 pending leaves room for the
    // next step and for replies that arrive meanwhile, such as saved settings.
    maximumPendingCommands = 16;
    pollSeconds = 0.05;
    while(self getQueuedReliableMessages() > maximumPendingCommands)
    {
        wait pollSeconds;
    }
}

// The coordinator clears pending after bounded retries. Callers own disconnect/map cancellation.
waitUntilFinished()
{
    completionPollSeconds = 0.05;
    while(isDefined(self.clientInitPending) && self.clientInitPending)
    {
        wait completionPollSeconds;
    }
}
