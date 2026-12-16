// Compiled after standin_target: calls a function nobody named before, the
// already stood-in missingFar() again, and a new name in the missing file.
run()
{
    maps\mp\standin_target::missingLate();
    maps\mp\standin_target::missingFar();
    maps\mp\standin_missing::fromLateFile();
}
