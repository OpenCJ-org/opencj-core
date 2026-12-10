# Loading screen backgrounds

Five shard collages shown between the map loading screen's header and its route records; the
server picks one at random for each map load and each player joining. A dark window in the upper
middle keeps the game's own title text (gametype, map name, mod) readable. Each is built from the
maps' own loading images, cropped so their titles and credits do not show. Every map appears in
exactly one background.

`source/build_loading_backgrounds.py` rebuilds them and adds new maps; its docstring shows how.
It checks each source against the SHA-256 recorded in `source/loading_backgrounds.json`, so a
changed map package stops the build instead of silently changing the artwork. The previews here
are review copies; the game uses `cod4/images/opencj_loading_<n>.iwi`. This file is generated.

The images belong to the maps' authors. Credit for each map stays with that map; the maps used
are listed below.

## Background 1 (47 maps)

organic_future, wtf, boxes_v2, canyon, fussaids_v1, mody_v4, jump_camp, remain, eb_merkzz, digital, shade, cjmg2, windsor_p, phoenix, teliport_v4, pigi, atlantis, jumpzone, grey, ev, testart, rocket, polar, eb_unknown, tower, invjump, mosaic, rbliam_v2, bouncebuilder, planets, prison_jump, talent, stalker, brainwash, pj_airstrip, pcbank, neophyte, gap_training, mads_hospital_v1, advanced_jump, mega, cj_sky_bounce, testart_2, mad_v1, more_backlot_fun, office, vrikery

## Background 2 (47 maps)

eb_jump, factory, heaven_v3, monster, mars, rbliamv3, styx_jump, levels, osg_worlds, mystic_v3, skyline, ae_dazv2, tunnel, wireframe_r4, to_the_sky, jumpsensation, meadow, trix, eb_adrenaline, rift, insane, devilsyard, rayman, mystic, eb_crazy, rooftops, on_the_sky, oerba, inspiration, prisonbreak, dependence_v2, narcotic, bouncer_training, cleopatra, spectrum, penton, uriq, mountainbase, dawn_v2, architektur, stairs, ramp, khaos, brainwash_3, mystic_v2, devine, up_high

## Background 3 (46 maps)

ko_jump, black_gold, shockwave, cjmg1, empyreal, hurgile, thought_v1, brocode, dragonball, qube_v3, palm_v3, cjmg3, city_125, race, piece, eb_3kx1, wazaaaa, tunnel_v2, pj_intelligence, pfx_evacuate, the_extreme_v2, eb_cliffjump_v2, lucid, bridge, chloe, into_the_blue, skybound, lol, mountain_jump, jumper_1, space, heaven, destroyed, raymanadventure, sierra, territory, achromatic, greenery, lockup, oldschool, b2, rotant, edge, climbing, dream, combo

## Background 4 (46 maps)

peds_propel, 12, spirits, natural_jump, brainwash_rpg, adventur_jump, strafe_jumps, troll, galaxy, strafers, vs_gaps_v4, two, eb_lavajump, windsor_bay, mix_v2, cheops, mads_curve, brainwash_5, fortress, meh, zone, jumpzor, swirl, mushroom, brainwash_4, funny, iridescent, gravy, jump_team_2, luxi, stars, lawless_v3, nevada, vertigo, lawless_v2, colour, hazard, boxes_v3, skypia_v1, blue2, lighthouse, islands_v2, ostrov, skipper, event, boxes

## Background 5 (46 maps)

craft_v1, sb10, evacuate_v2, lost_world, man, to_the_moon, descent_v2, s1ckbounce, artillery, the_island_v2, splinter, three, eb_explicitbouncers, think, tetrapack, hybrid, apollo18, herba, dawn, aether, reizen, qube_v2, house_jump_beta, lucky, nowville, crade, trauma, lost_parts, descent, islands, gamejump, jumpure, jumperpro_125, infinite, freakjump_ext, cave, explicit, woodland, rbliam, trial, blue, go_home_v2, breeze_v2, to_the_moon_v2, au_race, descent_v3
