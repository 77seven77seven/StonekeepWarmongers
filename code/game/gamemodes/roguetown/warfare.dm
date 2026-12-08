/datum/game_mode/warmongers
	name = "warmongers"
	config_tag = "warmongers"
	report_type = "warmongers"
	false_report_weight = 0
	required_players = 0
	required_enemies = 0
	recommended_enemies = 0
	enemy_minimum_age = 0

	var/whowon = null // use RED_WARTEAM and BLUE_WARTEAM
	var/reinforcementwave = 1 // max 5

	var/mob/redlord
	var/obj/item/clothing/head/roguetown/warmongers/crownred/redcrown
	var/red_bonus = 12 // reinforcement points

	var/mob/blulord
	var/obj/item/clothing/head/roguetown/warmongers/crownblu/blucrown
	var/blu_bonus = 12 // reinforcement points

	var/list/unionists = list() // clients
	var/list/regimians = list()

	var/warfare_start_time = 5 // in minutes
	var/warfare_reinforcement_time = 5 // in minutes
	
	var/stalematecooldown // a cooldown before another stalemate can be held
	var/forcestartcooldown
	var/datum/warmode/warmode = null
	var/list/class_points = list()
	var/list/class_damage_progress = list()

	announce_span = "danger"
	announce_text = "The"

/datum/game_mode/warmongers/proc/get_class_points(mob/living/carbon/human/H)
	if(!H?.client || !H.ckey)
		return 0
	if(isnull(class_points[H.ckey]))
		class_points[H.ckey] = 2
	return class_points[H.ckey]

/datum/game_mode/warmongers/proc/get_class_points_leader()
	if(!length(class_points))
		return "No class points recorded"
	var/leader_ckey
	var/highest_points = -1
	for(var/player_ckey in class_points)
		if(class_points[player_ckey] > highest_points)
			leader_ckey = player_ckey
			highest_points = class_points[player_ckey]
	var/client/leader_client = GLOB.directory[leader_ckey]
	var/leader_name = leader_client ? leader_client.key : leader_ckey
	return "[leader_name] ([highest_points] points)"

/datum/game_mode/warmongers/proc/award_class_points(mob/living/carbon/human/H, amount, reason, silent = FALSE)
	if(!SSwarmongers.warfare_ready_to_die || !H?.client || !H.warfare_faction || amount <= 0)
		return FALSE
	var/current_points = get_class_points(H)
	class_points[H.ckey] = current_points + amount
	if(!silent)
		to_chat(H, "<span class='notice'>[amount] class point[amount == 1 ? "" : "s"] earned ([reason]). Balance: [class_points[H.ckey]].</span>")
	return TRUE

/datum/game_mode/warmongers/proc/try_spend_class_points(mob/living/carbon/human/H, amount)
	if(!H?.client || !H.ckey || amount < 0)
		return FALSE
	var/current_points = get_class_points(H)
	if(current_points < amount)
		return FALSE
	class_points[H.ckey] = current_points - amount
	return TRUE

/datum/game_mode/warmongers/proc/award_damage_class_points(mob/living/carbon/human/H, damage)
	if(!SSwarmongers.warfare_ready_to_die || !H?.lastattackerckey || world.time > H.lastattacker_time + 2)
		return
	var/mob/living/carbon/human/attacker = get_mob_by_ckey(H.lastattackerckey)
	if(!attacker?.client || attacker.stat == DEAD || attacker.warfare_faction == H.warfare_faction)
		return
	var/progress = class_damage_progress[attacker.ckey]
	if(isnull(progress))
		progress = 0
	progress += damage
	var/points_earned = 0
	while(progress >= 50)
		progress -= 50
		points_earned++
	class_damage_progress[attacker.ckey] = progress
	if(points_earned)
		award_class_points(attacker, points_earned, "damaging enemies", TRUE)

/datum/game_mode/warmongers/post_setup(report)
	begin_countDown()
	SSwarmongers.fuckthisshit.setup()
	return ..()

/datum/game_mode/warmongers/proc/award_triumphs()
	if(whowon == BLUE_WARTEAM)
		for(var/client/C in regimians)
			if(ishuman(C.mob))
				var/mob/living/carbon/human/H = C.mob
				if(H.client?.equippedPerk.type == /datum/warperk) // extra triumph
					H.adjust_triumphs(1)
				H.adjust_triumphs(1)
	if(whowon == RED_WARTEAM)
		for(var/client/C in unionists)
			if(ishuman(C.mob))
				var/mob/living/carbon/human/H = C.mob
				if(H.client?.equippedPerk.type == /datum/warperk) // extra triumph
					H.adjust_triumphs(1)
				H.adjust_triumphs(1)

/datum/game_mode/warmongers/proc/do_war_end(var/mob/living/carbon/human/crownguy = null, var/team = null) // if you call this with zero arguments, its a stalemate.
	whowon = team
	SSticker.force_ending = TRUE
	if(crownguy)
		warmode.winner = crownguy
		warmode.winner.adjust_triumphs(5)

		if(HAS_TRAIT(warmode.winner, TRAIT_NOBLE)) // assume this guy is a lord
			warmode.winner.unlock_achievement(new /datum/achievement/respected_captain())

/datum/game_mode/warmongers/proc/supplies()
	set waitfor = 0
	while(1)
		CHECK_TICK
		if((reinforcementwave >= 5))
			break
		sleep(warfare_reinforcement_time MINUTES)
		testing("Sending reinforcement loop works")
		SSwarmongers.SendSupplies()

/datum/game_mode/warmongers/proc/begin_countDown()
	set waitfor = 0
	while(1)
		sleep(5 SECONDS)
		CHECK_TICK
		if(SSwarmongers.warfare_ready_to_die)
			break
		if(!redlord)
			continue
		CHECK_TICK
		if(!blulord)
			continue
		CHECK_TICK
		to_chat(world, "Both sides are present. We will begin in [warfare_start_time] minutes.")
		sleep(warfare_start_time MINUTES)
		SSwarmongers.ReadyToDie()
		CHECK_TICK

/datum/game_mode/warmongers/proc/HandleNoLords()
	if(!istype(warmode, /datum/warmode/lords)) // Not required.
		return

	var/obj/effect/landmark/blureinforcement/blu = locate(/obj/effect/landmark/blureinforcement) in GLOB.landmarks_list
	var/obj/effect/landmark/redreinforcement/red = locate(/obj/effect/landmark/redreinforcement) in GLOB.landmarks_list

	if(isnull(redlord) || isnull(redcrown)) // You brought this upon yourself, nobody plays lord, no fancy shop and no fancy buffs! DIE!
		var/datum/job/J = SSjob.GetJobType(/datum/job/roguetown/warmongers/red/lord)
		J.total_positions = 0
		J.spawn_positions = 0

		new /obj/effect/telefog(red.loc)
		new /obj/item/clothing/head/roguetown/warmongers/crownred(red.loc)

	if(isnull(blulord) || isnull(blucrown))
		var/datum/job/J = SSjob.GetJobType(/datum/job/roguetown/warmongers/blu/lord)
		J.total_positions = 0
		J.spawn_positions = 0

		new /obj/effect/telefog(blu.loc)
		new /obj/item/clothing/head/roguetown/warmongers/crownblu(blu.loc)