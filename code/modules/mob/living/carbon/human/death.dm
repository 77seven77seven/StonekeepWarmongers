/mob/living/carbon/human/gib_animation()
	var/obj/effect/temp_visual/gib_animation/GA = new(loc, "gibbed-h")
	animate(GA, transform = matrix()*2, alpha = 0, time = 10)

/mob/living/carbon/human/dust_animation()
	new /obj/effect/temp_visual/dust_animation(loc, "dust-h")
	
/mob/living/carbon/human/spawn_gibs(with_bodyparts)
	if(with_bodyparts)
		new /obj/effect/gibspawner/human(drop_location(), src, get_static_viruses())
	else
		new /obj/effect/gibspawner/human/bodypartless(drop_location(), src, get_static_viruses())

/mob/living/carbon/human/spawn_dust(just_ash = FALSE)
	if(just_ash)
		for(var/i in 1 to 5)
			new /obj/item/ash(loc)
	else
		new /obj/effect/decal/remains/human(loc)

/proc/rogueviewers(range, object)
	. = list(viewers(range, object))
	if(isliving(object))
		var/mob/living/LI = object
		for(var/mob/living/L in .)
			if(!L.can_see_cone(LI))
				. -= L
			if(HAS_TRAIT(L, TRAIT_BLIND))
				. -= L

/mob/living/carbon/human/death(gibbed)
	if(stat == DEAD)
		return

	if(mind && SSwarmongers.warfare_ready_to_die)
		SSticker.deaths++
		switch(warfare_faction)
			if(RED_WARTEAM)
				SSticker.unionist_deaths++
			if(BLUE_WARTEAM)
				SSticker.regime_deaths++

	if(HAS_TRAIT(src, TRAIT_JESTER))
		if(aspect_chosen(/datum/round_aspect/halo))
			playsound(src, 'sound/vo/halo/omg.mp3', 75, FALSE, 2)
		else
			playsound(src, 'sound/foley/honk.ogg', 75, FALSE, 2)
	
	if(HAS_TRAIT(src, TRAIT_NINJA))
		new /obj/effect/particle_effect/smoke(get_turf(src))

	for(var/obj/W in get_step(src, turn(dir, 180)))
		if(istype(W, /obj/structure/roguewindow))
			var/turf/turfa = get_ranged_target_turf(src, turn(dir, 180), 2)
			W.obj_break()
			throw_at(turfa, 4, 1, null, TRUE)
	if(istype(get_step(src, turn(dir, 180)), /turf/open/transparent/openspace))
		var/turf/turfa = get_ranged_target_turf(src, turn(dir, 180), 1)
		throw_at(turfa, 4, 1, null, TRUE)

	for(var/obj/item/clothing/head/roguetown/warmongers/WC in src)
		to_chat(world, "<span class='info'>\The [WC] has been dropped.</span>")
		doUnEquip(WC, FALSE, get_turf(src))

	var/obj/item/IT = get_item_by_slot(ITEM_SLOT_BACK_L)
	if(istype(IT, /obj/item/rogue/musicpack))
		var/obj/item/rogue/musicpack/MP = IT
		MP.soundloop.stop()

	remove_coldbreath()
	if(istype(SSticker.mode, /datum/game_mode/warmongers))
		var/datum/game_mode/warmongers/C = SSticker.mode
		C.on_soldier_died(src) // before the flag gets dropped below
		if(istype(C.warmode, /datum/warmode/noreturn))
			var/datum/warmode/noreturn/NR = C.warmode
			if(NR.blu_flag == src)
				NR.blu_flag = null
				filters = list()
				for(var/client/unio in C.unionists)
					to_chat(unio, "<span class='warning'>The enemy flag has returned to their base.</span>")
				for(var/client/reg in C.regimians)
					to_chat(reg, "<span class='info'>Our flag has returned to our base.</span>")
				if(aspect_chosen(/datum/round_aspect/halo))
					SEND_SOUND(world, 'sound/vo/halo/flag_drop.mp3')
			if(NR.red_flag == src)
				NR.red_flag = null
				filters = list()
				for(var/client/reg in C.regimians)
					to_chat(reg, "<span class='warning'>The enemy flag has returned to their base.</span>")
				for(var/client/unio in C.unionists)
					to_chat(unio, "<span class='info'>Our flag has returned to our base.</span>")
				if(aspect_chosen(/datum/round_aspect/halo))
					SEND_SOUND(world, 'sound/vo/halo/flag_drop.mp3')

		if(istype(SSjob.GetJob(job),/datum/job/roguetown/warmongers/red/lord))
			testing("Red lord is dead!")
			for(var/client/X in C.unionists)
				var/mob/living/carbon/human/V = X.mob
				to_chat(V, "<span class='red'>OUR OFFICIAL IS DEAD! WE ARE DOOMED! DOOMED!</span>")
				if(aspect_chosen(/datum/round_aspect/halo))
					V.playsound_local(get_turf(V), 'sound/vo/halo/blowmeaway.mp3', 20, FALSE, pressure_affected = FALSE)
				else
					V.playsound_local(get_turf(V), 'sound/music/faceoff.ogg', 20, FALSE, pressure_affected = FALSE)
				V.add_stress(/datum/stressevent/deadlord)
		if(istype(SSjob.GetJob(job),/datum/job/roguetown/warmongers/blu/lord))
			testing("Blue lord is dead!")
			for(var/client/X in C.regimians)
				var/mob/living/carbon/human/V = X.mob
				to_chat(V, "<span class='red'>OUR LORD IS DEAD! WE ARE DOOMED! DOOMED!</span>")
				if(aspect_chosen(/datum/round_aspect/halo))
					V.playsound_local(get_turf(V), 'sound/vo/halo/blowmeaway.mp3', 20, FALSE, pressure_affected = FALSE)
				else
					V.playsound_local(get_turf(V), 'sound/music/faceoff.ogg', 20, FALSE, pressure_affected = FALSE)
				V.add_stress(/datum/stressevent/deadlord)

	stop_sound_channel(CHANNEL_HEARTBEAT)
	var/obj/item/organ/heart/HE = getorganslot(ORGAN_SLOT_HEART)
	if(HE)
		HE.beat = BEAT_NONE

	if(!gibbed)
		for(var/mob/living/carbon/human/HU in viewers(7, src))
			if(HU != src && !HAS_TRAIT(HU, TRAIT_BLIND))
				if(!HAS_TRAIT(HU, TRAIT_VILLAIN))
					HU.add_stress(/datum/stressevent/viewdeath)
				if(client?.hasPerk(/datum/warperk/saint))
					HU.apply_status_effect(/datum/status_effect/buff/saint)
					HU.playsound_local(get_turf(HU), 'sound/misc/notice.ogg')
					to_chat(HU, "<span class='info'>A SAINT HAS DIED.</span>")

	. = ..()

	var/lastattackerckey_g = lastattackerckey
	var/lastattacker_g = lastattacker

	dizziness = 0
	jitteriness = 0

	if(ismecha(loc))
		var/obj/mecha/M = loc
		if(M.occupant == src)
			M.go_out()

	dna.species.spec_death(gibbed, src)

	if(aspect_chosen(/datum/round_aspect/exploding))
		gib(TRUE)
	
	if(aspect_chosen(/datum/round_aspect/whatthefuck))
		new /mob/living/carbon/human/species/goblin/npc(src)
		spawn(1 SECONDS)
			gib(TRUE)

	if(aspect_chosen(/datum/round_aspect/attackofdead))
		mind.add_antag_datum(/datum/antagonist/zombie)
		spawn(10)
			var/datum/antagonist/zombie/Z = mind.has_antag_datum(/datum/antagonist/zombie)
			if(Z)
				Z.wake_zombie()
	else
		var/mob/dead/observer/rogue/G = ghostize()

		if(G?.client)
			G << sound(null) // Stop all sounds
			SSdroning.kill_droning(G.client)
			SSdroning.kill_loop(G.client)
			SSdroning.kill_rain(G.client)
			G.playsound_local(src, 'sound/misc/deth.ogg', 75)
			if(aspect_chosen(/datum/round_aspect/halo) && prob(45))
				G.playsound_local(src, 'sound/vo/halo/copedie.mp3', 100)

			if(lastattackerckey_g && G.client)
				var/mob/living/carbon/human/ATK = get_mob_by_ckey(lastattackerckey_g)
				if(istype(ATK) && ATK.real_name == lastattacker_g)
					if(ATK.warfare_faction != warfare_faction)
						var/datum/game_mode/warmongers/W = SSticker.mode
						spawn(5)// sometimes it shows up before the injury text
							to_chat(ATK, "\n<font color='pink'>1 FRAG(s) gained.</font>")
							if(istype(W))
								W.on_enemy_killed(ATK, src)
						SStriumphs.frag_adjust(1, lastattackerckey_g)
						SStriumphs.adjust_fragboard(ATK.key)
					else
						spawn()
							var/message = "\n<font color='pink'>Friendly fire will not be tolerated!</font>"
							var/forgive = browser_alert(G, "You were team-killed by [ATK.real_name]! Do you forgive them?", "WARMONGERS", list("FORGIVE","PUNISH"))
							if(forgive == "FORGIVE")
								message = "\n<font color='pink'>[pick("Your crimes were forgiven.","There is peace, and perhaps more waiting for you. You were forgiven.","It's okay. I forgive you.","I forgive you. Don't do it again though, okay?")]</font>"
							else
								SStriumphs.frag_adjust(-1, lastattackerckey_g)
							spawn(5)// same here
								to_chat(get_mob_by_ckey(lastattacker_g), message)

			var/atom/movable/screen/gameover/hog/H = new()
			var/list/iconstato = list(
				"mong"=99,
				"ashbaby"=1 // warmongers is a serious game about the horrors of war
			)
			var/chosen = pickweight(iconstato)
			H.icon_state = chosen
			H.layer = SPLASHSCREEN_LAYER+0.5
			H.alpha = 255
			G.client.screen += H
			G.client.showtext("CLICK SKULL TO RESPAWN.")
			mob_timers["lastdied"] = world.time
			addtimer(CALLBACK(H, TYPE_PROC_REF(/atom/movable/screen/gameover, Fade), TRUE), 30)
			G.add_client_colour(/datum/client_colour/monochrome)

	if(SSticker.HasRoundStarted())
		SSblackbox.ReportDeath(src)
		log_message("has died (BRUTE: [src.getBruteLoss()], BURN: [src.getFireLoss()], TOX: [src.getToxLoss()], OXY: [src.getOxyLoss()], CLONE: [src.getCloneLoss()])", LOG_ATTACK)

/mob/living/carbon/human/proc/zombie_check()
	if(!mind)
		return
	if(mind.has_antag_datum(/datum/antagonist/vampirelord))
		return
	if(mind.has_antag_datum(/datum/antagonist/werewolf))
		return
	if(mind.has_antag_datum(/datum/antagonist/zombie))
		return
	if(mind.has_antag_datum(/datum/antagonist/skeleton))
		return
	if(HAS_TRAIT(src, TRAIT_ZOMBIE_IMMUNE))
		return
	return mind.add_antag_datum(/datum/antagonist/zombie)

/mob/living/carbon/human/gib(no_brain, no_organs, no_bodyparts, safe_gib = FALSE)
	for(var/mob/living/carbon/human/CA in viewers(7, src))
		if(CA != src && !HAS_TRAIT(CA, TRAIT_BLIND))
			if(HAS_TRAIT(CA, TRAIT_STEELHEARTED))
				continue
			if(CA.marriedto == src)
				CA.adjust_triumphs(-1)
			var/mob/living/carbon/V = CA
			if(V.has_flaw(/datum/charflaw/addiction/maniac))
				V.add_stress(/datum/stressevent/viewgibmaniac)
				V.sate_addiction()
				continue
			V.add_stress(/datum/stressevent/viewgib)
	. = ..()

/mob/living/carbon/human/proc/makeSkeleton()
	ADD_TRAIT(src, TRAIT_DISFIGURED, TRAIT_GENERIC)
	set_species(/datum/species/skeleton)
	return TRUE

/mob/living/carbon/proc/Drain()
	become_husk(CHANGELING_DRAIN)
	ADD_TRAIT(src, TRAIT_BADDNA, CHANGELING_DRAIN)
	blood_volume = 0
	return TRUE

/mob/living/carbon/proc/makeUncloneable()
	ADD_TRAIT(src, TRAIT_BADDNA, MADE_UNCLONEABLE)
	blood_volume = 0
	return TRUE
