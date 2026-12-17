// "Your helpers" (opencj_helpers.menu) turns the client's FPS counter (cg_drawfps) and
// lagometer (cg_drawLagometer) off while it is open. Their values are kept in the archived
// opencj_helpers_drawfps and opencj_helpers_lagometer while opencj_helpers_saved is 1, and
// put back when the menu closes, or by main.menu and opencj_ingame when a disconnect or crash
// skipped that.
//
// cg_drawfps is a list dvar (Off, Simple, SimpleRanges, Verbose; setting 0 to 3 picks one):
// neither setfromdvar nor an int test reads it (both gave Off for Simple and SimpleRanges,
// headless client tests 2026-12-17), so it is saved by its name and restored by its
// number, one line per value. The names stay unquoted: the menu compiler joins two quoted
// strings in a row into one. The lagometer is a plain 0 or 1. A menu script cannot test two dvars in one
// line, so a restore first copies the kept values into opencj_helpers_restore_* only when
// opencj_helpers_saved is 1, and sets the settings from those.

#define HELPERS_HUD_RESTORE \
            execnow "set opencj_helpers_restore_fps -1"; \
            execnow "set opencj_helpers_restore_lag -1"; \
            execnowondvarintvalue opencj_helpers_saved 1 "setfromdvar opencj_helpers_restore_fps opencj_helpers_drawfps"; \
            execnowondvarintvalue opencj_helpers_saved 1 "setfromdvar opencj_helpers_restore_lag opencj_helpers_lagometer"; \
            execnowondvarintvalue opencj_helpers_restore_fps 0 "set cg_drawfps 0"; \
            execnowondvarintvalue opencj_helpers_restore_fps 1 "set cg_drawfps 1"; \
            execnowondvarintvalue opencj_helpers_restore_fps 2 "set cg_drawfps 2"; \
            execnowondvarintvalue opencj_helpers_restore_fps 3 "set cg_drawfps 3"; \
            execnowondvarintvalue opencj_helpers_restore_lag 0 "set cg_drawLagometer 0"; \
            execnowondvarintvalue opencj_helpers_restore_lag 1 "set cg_drawLagometer 1"; \
            execnow "seta opencj_helpers_saved 0";

// Puts back any values kept before (a second open would otherwise keep the 0 set here),
// then keeps the current ones and turns both off.
#define HELPERS_HUD_SAVE \
            HELPERS_HUD_RESTORE \
            execnow "seta opencj_helpers_drawfps 0"; \
            execnowondvarstringvalue cg_drawfps Simple "seta opencj_helpers_drawfps 1"; \
            execnowondvarstringvalue cg_drawfps SimpleRanges "seta opencj_helpers_drawfps 2"; \
            execnowondvarstringvalue cg_drawfps Verbose "seta opencj_helpers_drawfps 3"; \
            execnowondvarintvalue cg_drawLagometer 0 "seta opencj_helpers_lagometer 0"; \
            execnowondvarintvalue cg_drawLagometer 1 "seta opencj_helpers_lagometer 1"; \
            execnow "seta opencj_helpers_saved 1"; \
            execnow "set cg_drawfps 0"; \
            execnow "set cg_drawLagometer 0";
