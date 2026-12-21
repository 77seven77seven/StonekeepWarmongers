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

	var/warfare_start_time = 3 // in minutes
	var/lord_wait_time = 3 // in minutes, how long to wait for missing lords before starting without them
	var/warfare_reinforcement_time = 5 // in minutes
	
	var/stalematecooldown // a cooldown before another stalemate can be held
	var/forcestartcooldown
	var/datum/warmode/warmode = null
	var/list/class_points = list()
	var/list/class_damage_progress = list()
	var/list/contribution = list() // ckey = class points earned this round, doesn't go down when they're spent
	var/contribution_for_triumph = 5 // losers who earned at least this much still get a triumph
	var/list/sandbag_block_progress = list() // ckey = enemy shots their sandbags have soaked up

	// Class point economy. Everything is per round and keyed by ckey, a new life keeps the balance.
	var/starting_class_points = 3
	var/max_class_points = 12 // can't bank more than this, spend it. Stops the winning side sitting on a pile of cavalry
	var/damage_per_class_point = 50
	var/wage_interval = 5 MINUTES // everyone gets paid on this timer all round, kills or not
	var/wage_amount = 1
	var/underdog_wage = 1 // extra on top of the wage for the side that's losing
	var/underdog_discount = 1 // and their paid classes cost this much less
	var/underdog_death_margin = 5 // a side needs at least this many more deaths than the other to count as losing...
	var/underdog_death_ratio = 0.15 // ...and this share of all deaths, so it scales up in big rounds
	var/spawn_camp_radius = 10 // kills and wounds this close to the victim's own spawn pay no class points
	var/early_death_window = 60 SECONDS // die this soon after landing, without a kill, and half the class cost comes back
	var/streak_for_bounty = 3 // kills in one life before there's a price on your head
	var/streak_announce = 5 // kills in one life before the enemy team gets told about you
	var/max_bounty = 4
	var/lord_kill_bonus = 3
	var/flag_carrier_kill_bonus = 2
	var/objective_kill_bonus = 1
	var/sandbag_blocks_per_point = 4

	announce_span = "danger"
	announce_text = "The"

/mob/living/carbon/human
	var/warfare_class_paid = 0 // class points spent on this life
	var/warfare_deployed_at = 0 // world.time this life hit the battlefield
	var/warfare_life_kills = 0 // kills this life, for streaks and bounties
	var/warfare_was_flag_carrier = FALSE // set on death, the flag is dropped before the kill is credited
	var/warfare_died_near_spawn = FALSE // set on death, for spawn camping checks

/datum/game_mode/warmongers/proc/get_class_points_ckey(ckey)
	if(!ckey)
		return 0
	if(isnull(class_points[ckey]))
		class_points[ckey] = starting_class_points
	return class_points[ckey]

/datum/game_mode/warmongers/proc/get_class_points(mob/living/carbon/human/H)
	if(!H?.client || !H.ckey)
		return 0
	return get_class_points_ckey(H.ckey)

// Who earned the most over the whole round. Spending doesn't count against you.
/datum/game_mode/warmongers/proc/get_class_points_leader()
	if(!length(contribution))
		return "No class points recorded"
	var/leader_ckey
	var/highest_points = -1
	for(var/player_ckey in contribution)
		if(contribution[player_ckey] > highest_points)
			leader_ckey = player_ckey
			highest_points = contribution[player_ckey]
	var/client/leader_client = GLOB.directory[leader_ckey]
	var/leader_name = leader_client ? leader_client.key : leader_ckey
	return "[leader_name] ([highest_points] points earned)"

// The core of it. Works off a ckey so the dead waiting on the airship can be paid too.
// earned = TRUE counts toward contribution (the leaderboard and the losing side's triumph), handouts don't.
/datum/game_mode/warmongers/proc/add_class_points(ckey, amount, reason, earned = TRUE, silent = FALSE)
	if(!ckey || amount <= 0)
		return FALSE
	var/before = get_class_points_ckey(ckey)
	class_points[ckey] = clamp(before + amount, before, max(before, max_class_points)) // the cap never takes points away
	if(earned)
		contribution[ckey] += amount // the leaderboard still sees everything you earned
	if(!silent && reason)
		var/client/C = GLOB.directory[ckey]
		if(C)
			var/capped = class_points[ckey] >= max_class_points ? " That's as many as I can carry, time to spend some." : ""
			to_chat(C, "<span class='notice'>[amount] class point[amount == 1 ? "" : "s"] [earned ? "earned" : "granted"] ([reason]). Balance: [class_points[ckey]].[capped]</span>")
	return TRUE

// Which side is getting beaten, or null if it's close. Assault is lopsided on purpose, so nobody counts as losing there.
/datum/game_mode/warmongers/proc/get_underdog_team()
	if(!SSwarmongers.warfare_ready_to_die || istype(warmode, /datum/warmode/assault))
		return null
	if(istype(warmode, /datum/warmode/noreturn))
		var/datum/warmode/noreturn/NR = warmode
		if(NR.red_captures > NR.blu_captures)
			return BLUE_WARTEAM
		if(NR.blu_captures > NR.red_captures)
			return RED_WARTEAM
	var/red_deaths = SSticker.unionist_deaths
	var/blu_deaths = SSticker.regime_deaths
	var/margin = max(underdog_death_margin, round((red_deaths + blu_deaths) * underdog_death_ratio))
	if(red_deaths >= blu_deaths + margin)
		return RED_WARTEAM
	if(blu_deaths >= red_deaths + margin)
		return BLUE_WARTEAM
	return null

// Price of a class for this soldier. The losing side gets a discount on anything that isn't already free.
/datum/game_mode/warmongers/proc/get_class_cost(datum/advclass/A, mob/living/carbon/human/H)
	var/cost = A.get_warfare_class_cost()
	if(cost > 0 && H?.warfare_faction && H.warfare_faction == get_underdog_team())
		cost = max(cost - underdog_discount, 0)
	return cost

// Is this human standing near the spot their own side spawns at?
/datum/game_mode/warmongers/proc/is_near_own_spawn(mob/living/carbon/human/H)
	if(!H?.mind || !H.warfare_faction)
		return FALSE
	var/area/rogue/assault/point = get_area(H)
	if(istype(point) && point.capturable) // some final points sit right on the defenders' spawn, fighting there is the whole game
		return FALSE
	var/turf/spawn_turf = SSwarmongers.get_respawn_point(H)
	var/turf/here = get_turf(H)
	if(!spawn_turf || !here || spawn_turf.z != here.z)
		return FALSE
	return get_dist(here, spawn_turf) <= spawn_camp_radius

/datum/game_mode/warmongers/proc/award_class_points(mob/living/carbon/human/H, amount, reason, silent = FALSE)
	if(!SSwarmongers.warfare_ready_to_die || !H?.client || !H.warfare_faction)
		return FALSE
	return add_class_points(H.ckey, amount, reason, TRUE, silent)

/datum/game_mode/warmongers/proc/get_team_clients(team)
	switch(team)
		if(RED_WARTEAM)
			return unionists
		if(BLUE_WARTEAM)
			return regimians
	return list()

/datum/game_mode/warmongers/proc/grant_team_class_points(team, amount, reason)
	for(var/client/C in get_team_clients(team))
		add_class_points(C.ckey, amount, reason, FALSE)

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
	if(!istype(attacker) || !attacker.client || attacker.stat == DEAD || attacker.warfare_faction == H.warfare_faction)
		return
	var/progress = class_damage_progress[attacker.ckey]
	if(isnull(progress))
		progress = 0
	progress += damage
	var/points_earned = 0
	while(progress >= damage_per_class_point)
		progress -= damage_per_class_point
		points_earned++
	class_damage_progress[attacker.ckey] = progress
	if(points_earned && !is_near_own_spawn(H)) // only checked when a point is actually due, finding the spawn isn't free
		award_class_points(attacker, points_earned, "damaging enemies", TRUE)

// Wages on a timer for the whole round, so nobody is stuck on the free class just because they can't get kills.
/datum/game_mode/warmongers/proc/pay_wages()
	set waitfor = FALSE
	while(SSticker.mode == src)
		sleep(wage_interval)
		if(SSticker.force_ending)
			return
		grant_team_class_points(RED_WARTEAM, wage_amount, "wages")
		grant_team_class_points(BLUE_WARTEAM, wage_amount, "wages")
		var/underdog = get_underdog_team()
		if(underdog)
			grant_team_class_points(underdog, underdog_wage, "the war is going badly, command is desperate")
			for(var/client/C in get_team_clients(underdog))
				to_chat(C, "<span class='info'>We're losing. Paid classes cost [underdog_discount] less for us until we turn this around.</span>")

// Called from human death() while the victim still has their ckey.
/datum/game_mode/warmongers/proc/on_soldier_died(mob/living/carbon/human/victim)
	if(!SSwarmongers.warfare_ready_to_die || !victim?.warfare_faction)
		return
	if(istype(warmode, /datum/warmode/noreturn))
		var/datum/warmode/noreturn/NR = warmode
		if(NR.red_flag == victim || NR.blu_flag == victim)
			victim.warfare_was_flag_carrier = TRUE
	// Worked out now, the kill gets credited after the victim has ghosted
	victim.warfare_died_near_spawn = is_near_own_spawn(victim)

	// Spawn-killed, mortared on landing, whatever. Getting nothing for your points feels awful.
	if(!victim.ckey || victim.warfare_class_paid <= 0 || !victim.warfare_deployed_at || victim.warfare_life_kills)
		return
	if(world.time > victim.warfare_deployed_at + early_death_window)
		return
	var/refund = round((victim.warfare_class_paid + 1) / 2)
	victim.warfare_class_paid = 0
	add_class_points(victim.ckey, refund, "refund for an untimely end", FALSE)

// Called when attacker gets the frag for victim.
/datum/game_mode/warmongers/proc/on_enemy_killed(mob/living/carbon/human/attacker, mob/living/carbon/human/victim)
	if(!SSwarmongers.warfare_ready_to_die || !attacker?.client || !victim)
		return
	// Camping the enemy spawn pays nothing and doesn't build a streak. The Lord and a flag carrier running home are fair game.
	if(victim.warfare_died_near_spawn && !victim.warfare_was_flag_carrier && victim != redlord && victim != blulord)
		to_chat(attacker, "<span class='warning'>No glory in butchering them as they land. No class points for spawn kills.</span>")
		return
	var/points = 1
	var/list/reasons = list("eliminating an enemy")

	if(victim.warfare_life_kills >= streak_for_bounty)
		points += min(round(victim.warfare_life_kills / streak_for_bounty), max_bounty)
		reasons += "ending a killing spree"
		if(victim.warfare_life_kills >= streak_announce)
			to_chat(world, "<span class='danger'>[attacker.real_name] has put an end to [victim.real_name]'s rampage of [victim.warfare_life_kills] kills!</span>")

	if(victim == redlord || victim == blulord)
		points += lord_kill_bonus
		reasons += "slaying the enemy Lord"

	if(victim.warfare_was_flag_carrier)
		points += flag_carrier_kill_bonus
		reasons += "felling the flag carrier"
	else if(istype(warmode, /datum/warmode/assault))
		var/area/rogue/assault/victim_area = get_area(victim)
		var/area/rogue/assault/attacker_area = get_area(attacker)
		if((istype(victim_area) && victim_area.capturable) || (istype(attacker_area) && attacker_area.capturable))
			points += objective_kill_bonus
			reasons += "fighting on the objective"

	award_class_points(attacker, points, english_list(reasons))

	attacker.warfare_life_kills++
	var/streak = attacker.warfare_life_kills
	if(streak == streak_for_bounty)
		to_chat(attacker, "<span class='userdanger'>KILLING SPREE! There's a price on my head now.</span>")
	else if(streak == streak_announce)
		to_chat(attacker, "<span class='userdanger'>RAMPAGE! The whole enemy line knows my name.</span>")
		var/enemy_team = attacker.warfare_faction == RED_WARTEAM ? BLUE_WARTEAM : RED_WARTEAM
		for(var/client/C in get_team_clients(enemy_team))
			to_chat(C, "<span class='danger'>[attacker.real_name] is butchering our lads! Whoever brings them down claims the bounty.</span>")

// A sandbag soaked up an enemy shot. Sappers get paid for keeping the lads alive.
/datum/game_mode/warmongers/proc/credit_sandbag_block(deployer_ckey)
	if(!SSwarmongers.warfare_ready_to_die || !deployer_ckey)
		return
	sandbag_block_progress[deployer_ckey] += 1
	if(sandbag_block_progress[deployer_ckey] >= sandbag_blocks_per_point)
		sandbag_block_progress[deployer_ckey] = 0
		add_class_points(deployer_ckey, 1, "your sandbags are eating enemy fire")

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
		award_losing_triumphs(unionists)
	if(whowon == RED_WARTEAM)
		for(var/client/C in unionists)
			if(ishuman(C.mob))
				var/mob/living/carbon/human/H = C.mob
				if(H.client?.equippedPerk.type == /datum/warperk) // extra triumph
					H.adjust_triumphs(1)
				H.adjust_triumphs(1)
		award_losing_triumphs(regimians)

// The losers may well be dead by now, so this goes through their client and not their mob
/datum/game_mode/warmongers/proc/award_losing_triumphs(list/losers)
	for(var/client/C in losers)
		if(contribution[C.ckey] < contribution_for_triumph)
			continue
		to_chat(C, "<span class='info'>We lost, but I fought well.</span>")
		C.adjust_triumphs(1)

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
	var/lord_deadline = world.time + (lord_wait_time MINUTES)
	while(1)
		sleep(5 SECONDS)
		CHECK_TICK
		if(SSwarmongers.warfare_ready_to_die)
			break
		if(redlord && blulord)
			to_chat(world, "Both sides are present. We will begin in [warfare_start_time] minutes.")
		else if(world.time >= lord_deadline && both_sides_have_soldiers())
			to_chat(world, "We are short of Lords, but the war waits for nobody. We will begin in [warfare_start_time] minutes.")
		else
			continue
		sleep(warfare_start_time MINUTES)
		SSwarmongers.ReadyToDie()
		CHECK_TICK

/datum/game_mode/warmongers/proc/both_sides_have_soldiers()
	var/red = FALSE
	var/blu = FALSE
	for(var/mob/living/carbon/human/H in GLOB.player_list)
		if(H.stat == DEAD)
			continue
		switch(H.warfare_faction)
			if(RED_WARTEAM)
				red = TRUE
			if(BLUE_WARTEAM)
				blu = TRUE
	return red && blu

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