// Map-code probe for script stand-ins. run-script-standins.py installs it in
// the fixture home's main folder, outside OpenCJ's mod folder, so the engine
// treats it as map code. Returns the number of failed checks.
run()
{
    failures = 0;

    // A script file that does not exist.
    fromMissingFile = maps\mp\standin_missing::fromMissingFile(1, 2);
    // A local function this file does not define.
    fromMissingLocal = missingLocal();
    if (isDefined(fromMissingFile) || isDefined(fromMissingLocal))
    {
        failures++;
        printf("SCRIPT STANDINS FAIL a stand-in returned a value\n");
    }

    // A function that standin_target, compiled after this file, lacks.
    maps\mp\standin_target::missingFar();
    // Compiled after standin_target and the missing file are known.
    maps\mp\standin_late::run();

    if (maps\mp\standin_target::existing() != 7)
    {
        failures++;
        printf("SCRIPT STANDINS FAIL a real function next to a stand-in stopped working\n");
    }
    return failures;
}
