// All three commands execute within onOpen, before another menu or input frame.
// Restoring after setu also marks the newly registered userinfo field as changed.
#define OPENCJ_REGISTER_FPS(RUN) \
    RUN "setfromdvar opencj_fps_saved com_maxfps"; \
    RUN "setu com_maxfps 999"; \
    RUN "setfromdvar com_maxfps opencj_fps_saved";

// The Auto FPS assist raises cl_maxpackets while the server sets the FPS, so FPS changes
// reach the server sooner, and gives the player's own value back afterwards. Same
// steps as for com_maxfps; any temporary value works, the restore sets the real one.
#define OPENCJ_REGISTER_MAXPACKETS(RUN) \
    RUN "setfromdvar opencj_maxpackets_saved cl_maxpackets"; \
    RUN "setu cl_maxpackets 15"; \
    RUN "setfromdvar cl_maxpackets opencj_maxpackets_saved";

// The FPS wheel strip spans the player's horizontal field of view, which needs cg_fov (players
// may change it, 65-80), the server-set cg_fovScale and the screen shape. cg_fov becomes a
// userinfo field like com_maxfps, so later changes reach the server too. The screen settings are
// copied into new userinfo fields instead, because a temporary r_mode would be latched for the
// next vid_restart; the copies refresh at every connection and when HUD settings open.
#define OPENCJ_REGISTER_VIEW(RUN) \
    RUN "setfromdvar opencj_fov_saved cg_fov"; \
    RUN "setu cg_fov 80"; \
    RUN "setfromdvar cg_fov opencj_fov_saved"; \
    OPENCJ_REPORT_SCREEN(RUN)

#define OPENCJ_REPORT_SCREEN(RUN) \
    RUN "setu opencj_screen_mode 0"; \
    RUN "setfromdvar opencj_screen_mode r_mode"; \
    RUN "setu opencj_screen_aspect 0"; \
    RUN "setfromdvar opencj_screen_aspect r_aspectRatio";
