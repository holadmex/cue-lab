extends Node
## Fix brief 24 Dec §1 and §2: one ad in flight across both kinds, and pacing only for an ad that really showed.
## A fake plugin (numbers its ads like CueLabStore.java / .swift, refuses a second while one is up) drives the real
## Shop code with the plugin's own events. Times are real waits, so the time rules run as they do on a phone.
##   A rewarded, 5.2 s later a rewarded B is refused, A watched: A's reward, once, and no free fallback.
##   A rewarded, an interstitial B is refused, A watched: A's reward (it was lost before).
##   A failure to show at 0.1 s or 1.7 s says the ad couldn't play; a real early close says watch to the end.
##   Duplicate and late reports, a lost close report, and full-screen pacing on a confirmed display only.

var fails := 0

class FakeAds:
	var seq := 0
	var showing := false
	var ready := true
	var shows := 0
	var preloads := 0
	var numbered := true
	func showAd(_kind: String) -> bool:
		if showing or not ready:
			return false
		showing = true
		seq += 1
		shows += 1
		return true
	func preloadAd(_kind: String) -> void:
		preloads += 1
	func adSeq() -> int:
		return seq if numbered else -1
	func adBusy() -> bool:
		return showing

class Probe:
	var rewards := 0
	var notes: Array = []
	var no_ads := 0
	var nexts := 0
	func reward() -> void:
		rewards += 1
	func note(m: String) -> void:
		notes.append(m)
	func no_ad() -> void:
		no_ads += 1
	func next() -> void:
		nexts += 1

var fake: FakeAds

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ev(kind: String, seq: int, result: String, ad_kind := "rewarded") -> void:
	Shop._on_native(kind, JSON.stringify({"kind": ad_kind, "seq": seq, "result": result}))

## The plugin's real end of an ad: shown (unless it failed), earned when watched, then the one close report.
func _end(seq: int, result: String, ad_kind := "rewarded") -> void:
	if result != "failed":
		_ev("ad_shown", seq, "shown", ad_kind)
	if result == "earned":
		_ev("ad_earned", seq, "earned", ad_kind)
	fake.showing = false
	_ev("ad_finished", seq, result, ad_kind)

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _ask(p: Probe, with_fallback := true) -> void:
	Shop.rewarded_ad(p.reward, p.note, p.no_ad if with_fallback else Callable())

func _due_interstitial() -> void:
	Shop.wallet.matchesPlayed = 30
	Shop.wallet.matchesSinceAd = 12
	Shop.wallet.lastAdAt = 0

func _ready() -> void:
	var keep_native = Shop.native
	var keep_enabled: bool = Shop.enabled
	var keep_wallet: Dictionary = Shop.wallet.duplicate(true)
	Shop.enabled = true
	fake = FakeAds.new()
	Shop.native = fake

	# --- 1. rewarded A, 5.2 s, rewarded B refused, A watched
	var a := Probe.new()
	var b := Probe.new()
	_ask(a)
	var seq_a := fake.seq
	await _wait(5.2)
	_ask(b)
	check(fake.shows == 1 and b.rewards == 0 and b.no_ads == 0 and b.notes.is_empty(), "A up 5.2 s: a second rewarded tap B is refused, no free fallback, no note (shows %d, B fallback %d, notes %s)" % [fake.shows, b.no_ads, b.notes])
	check(Shop.ad_up(), "while A is up the shot clock is held (ad_up)")
	_end(seq_a, "earned")
	check(a.rewards == 1 and a.no_ads == 0 and b.rewards == 0 and b.no_ads == 0, "A watched to the end: A's reward once, B nothing (A %d, B %d/%d)" % [a.rewards, b.rewards, b.no_ads])
	check(not Shop.ad_up(), "A closed: the clock runs again")
	_ev("ad_earned", seq_a, "earned")
	_ev("ad_finished", seq_a, "earned")
	Shop._on_native("ad_finished", "true")
	check(a.rewards == 1 and b.rewards == 0, "duplicate reward reports after the close pay nothing more (A %d)" % a.rewards)

	# --- 2. rewarded A, interstitial B refused, A watched
	a = Probe.new()
	var nx := Probe.new()
	_due_interstitial()
	_ask(a)
	seq_a = fake.seq
	Shop.between_games("match", nx.next)
	check(fake.shows == 2 and nx.nexts == 1, "an interstitial asked for while A is up is refused and the next screen comes at once (shows %d, next %d)" % [fake.shows, nx.nexts])
	check(int(Shop.wallet.matchesSinceAd) == 12, "the refused interstitial moves no pacing (%d since ad)" % int(Shop.wallet.matchesSinceAd))
	_end(seq_a, "earned")
	check(a.rewards == 1 and nx.nexts == 1, "A watched: A's reward arrives (rewards %d, next %d)" % [a.rewards, nx.nexts])

	# --- 3. failures to show at 0.1 s and 1.7 s, and genuine early closes on both sides of the old 1.5 s guess
	for t in [0.1, 1.7]:
		var f := Probe.new()
		_ask(f, false)
		var s := fake.seq
		await _wait(t)
		_end(s, "failed")
		check(f.rewards == 0 and f.notes == [Shop.AD_FAILED_NOTE], "failed to show at %.1f s: \"%s\" (notes %s)" % [t, Shop.AD_FAILED_NOTE, f.notes])
		var fb := Probe.new()
		_ask(fb, true)
		s = fake.seq
		await _wait(t)
		_end(s, "failed")
		check(fb.no_ads == 1 and fb.notes.is_empty() and fb.rewards == 0, "failed to show at %.1f s with a no-ad fallback (COACH): the fallback, once (%d)" % [t, fb.no_ads])
		var c := Probe.new()
		_ask(c, true)
		s = fake.seq
		await _wait(t)
		_end(s, "closed")
		check(c.no_ads == 0 and c.rewards == 0 and c.notes == [Shop.AD_UNEARNED_NOTE], "shown, closed early at %.1f s: watch to the end, no fallback (notes %s, fallback %d)" % [t, c.notes, c.no_ads])

	# --- 4. no ad ready: the fallback or the usual note, nothing in flight
	fake.ready = false
	var u := Probe.new()
	_ask(u, true)
	var u2 := Probe.new()
	_ask(u2, false)
	check(u.no_ads == 1 and u2.notes == ["No ad is ready yet. Try again in a moment."] and not Shop.ad_up(), "no ad ready: fallback %d, note %s" % [u.no_ads, u2.notes])
	fake.ready = true

	# --- 5. a lost close report: the plugin shows nothing any more, the next tap works; A's late reward still pays A
	var la := Probe.new()
	_ask(la)
	var seq_la := fake.seq
	fake.showing = false   # the ad ended; its reports have not arrived
	var lb := Probe.new()
	_ask(lb)
	check(fake.shows == seq_la and lb.no_ads == 0, "right after it ended, the reports get a moment: B is refused (shows %d)" % fake.shows)
	await _wait(1.7)
	_ask(lb)
	var seq_lb := fake.seq
	check(seq_lb == seq_la + 1 and la.rewards == 0 and la.no_ads == 0 and lb.no_ads == 0, "then B opens; the lost A gets no reward and no free fallback (seq %d, A %d/%d)" % [seq_lb, la.rewards, la.no_ads])
	_ev("ad_earned", seq_la, "earned")
	_ev("ad_finished", seq_la, "earned")
	check(la.rewards == 1 and lb.rewards == 0 and Shop.ad_up(), "A's late reward goes to A, once, and B is still up (A %d, B %d)" % [la.rewards, lb.rewards])
	_end(seq_lb, "closed")
	check(lb.notes == [Shop.AD_UNEARNED_NOTE] and la.rewards == 1, "B closed early: B's own note (%s)" % [lb.notes])
	_ev("ad_finished", seq_la, "earned")
	check(la.rewards == 1, "and another late report from A pays nothing more (%d)" % la.rewards)

	# --- 6. a reward told before a close that never comes: the close is the usual payer; when it is lost and the
	#        plugin shows nothing, the recorded reward is paid as the attempt is settled
	var ea := Probe.new()
	_ask(ea)
	var seq_ea := fake.seq
	_ev("ad_shown", seq_ea, "shown")
	_ev("ad_earned", seq_ea, "earned")
	check(ea.rewards == 0, "earned is recorded, the reward waits for the close")
	fake.showing = false
	await _wait(1.7)
	var eb := Probe.new()
	_ask(eb)
	check(ea.rewards == 1 and eb.rewards == 0, "its close report lost: the earned reward is still paid, once, to A (A %d)" % ea.rewards)
	_end(fake.seq, "closed")
	_ev("ad_finished", seq_ea, "earned")
	check(ea.rewards == 1, "a late close from A pays nothing more (%d)" % ea.rewards)

	# --- 7. a plugin that shows the ad for a long time is never cut off by a timer
	var ta := Probe.new()
	_ask(ta)
	var seq_ta := fake.seq
	Shop._ad_req.at = Time.get_ticks_msec() - 200000   # 200 s on screen, still showing
	var tb := Probe.new()
	_ask(tb)
	check(fake.seq == seq_ta and tb.no_ads == 0, "an ad still on screen after 200 s keeps its place (B refused)")
	_end(seq_ta, "earned")
	check(ta.rewards == 1, "and pays when watched (%d)" % ta.rewards)

	# --- 8. full-screen pacing moves on a confirmed display only, the next screen comes once
	_due_interstitial()
	var n1 := Probe.new()
	Shop.between_games("match", n1.next)
	var si := fake.seq
	check(fake.showing and int(Shop.wallet.matchesSinceAd) == 12 and n1.nexts == 0, "an interstitial queued: no pacing yet, the next screen waits (since %d)" % int(Shop.wallet.matchesSinceAd))
	_ev("ad_shown", si, "shown", "interstitial")
	check(int(Shop.wallet.matchesSinceAd) == 0 and int(Shop.wallet.lastAdAt) > 0, "shown: pacing resets (since %d)" % int(Shop.wallet.matchesSinceAd))
	_end(si, "closed", "interstitial")
	_ev("ad_finished", si, "closed", "interstitial")
	check(n1.nexts == 1, "closed (and closed again): the next screen once (%d)" % n1.nexts)
	_due_interstitial()
	var n2 := Probe.new()
	Shop.between_games("match", n2.next)
	si = fake.seq
	_end(si, "failed", "interstitial")
	check(n2.nexts == 1 and int(Shop.wallet.matchesSinceAd) == 12 and int(Shop.wallet.lastAdAt) == 0, "failed to show: next once, the player keeps their place in the count (since %d)" % int(Shop.wallet.matchesSinceAd))
	var n3 := Probe.new()
	var before := fake.shows
	Shop.between_games("match", n3.next)
	check(n3.nexts == 1 and fake.shows == before, "straight after a failure: no second try (no ad loop), next at once")
	fake.ready = false
	Shop._inter_fail_at = -Shop.AD_FAIL_BACKOFF_MS * 2
	var n4 := Probe.new()
	Shop.between_games("match", n4.next)
	check(n4.nexts == 1 and int(Shop.wallet.matchesSinceAd) == 12, "no fill: next once, no pacing (since %d)" % int(Shop.wallet.matchesSinceAd))
	fake.ready = true
	# the tournament final's ad: the same rules
	var n5 := Probe.new()
	check(Shop.interstitial(n5.next, "final"), "the final's ad starts")
	_end(fake.seq, "closed", "interstitial")
	check(n5.nexts == 1 and int(Shop.wallet.matchesSinceAd) == 0, "final: shown and closed, the final starts once and pacing moves (%d)" % n5.nexts)
	# an older plugin's bare true/false close (no shown report) is still read: an interstitial close counts
	_due_interstitial()
	fake.numbered = false
	var n6 := Probe.new()
	Shop.between_games("match", n6.next)
	fake.showing = false
	Shop._on_native("ad_finished", "false")
	check(n6.nexts == 1 and int(Shop.wallet.matchesSinceAd) == 0, "older plugin (its interstitial close was always false): counted as shown, next once (%d)" % n6.nexts)
	fake.numbered = true

	# --- 10. review R62: a reward told after the close pays once; a lost interstitial close still opens the next
	#         screen with no tap; a failed ad is remembered for COACH's no-ad note
	var la2 := Probe.new()
	_ask(la2)
	var s_la2 := fake.seq
	_ev("ad_shown", s_la2, "shown")
	fake.showing = false
	_ev("ad_finished", s_la2, "closed")
	check(la2.notes == [Shop.AD_UNEARNED_NOTE] and la2.rewards == 0, "closed with no reward yet: watch to the end (%s)" % [la2.notes])
	_ev("ad_earned", s_la2, "earned")
	_ev("ad_earned", s_la2, "earned")
	check(la2.rewards == 1, "the SDK's reward after its close is paid, once (%d)" % la2.rewards)
	_due_interstitial()
	var n7 := Probe.new()
	Shop.between_games("match", n7.next)
	_ev("ad_shown", fake.seq, "shown", "interstitial")
	fake.showing = false   # it closed; the close report is lost and the player taps nothing
	await _wait(3.0)
	check(n7.nexts == 1 and not Shop.ad_up(), "a lost interstitial close: the next screen still comes on its own (%d)" % n7.nexts)
	var lf := Probe.new()
	_ask(lf, false)
	_end(fake.seq, "failed")
	check(Shop.last_outcome == "failed", "a failed ad is remembered (COACH says it couldn't play): %s" % Shop.last_outcome)
	fake.ready = false
	_ask(Probe.new(), false)
	fake.ready = true
	check(Shop.last_outcome == "", "a later tap with no ad ready forgets it (\"No ad is ready yet\", second review F62-2): %s" % Shop.last_outcome)

	# --- 9. the local log counts each step (no identifiers)
	for k in ["attempt:rewarded", "displayed:rewarded", "earned:rewarded", "granted:rewarded", "end_failed:rewarded", "end_closed:rewarded", "busy:rewarded", "unavailable:rewarded", "granted_late:rewarded", "end_lost:rewarded", "displayed:interstitial", "end_failed:interstitial", "end_earned:rewarded"]:
		check(int(Shop.ad_stats.get(k, 0)) > 0, "diagnostics count %s (%d)" % [k, int(Shop.ad_stats.get(k, 0))])

	Shop.native = keep_native
	Shop.enabled = keep_enabled
	Shop.wallet = keep_wallet
	print("ad_flight: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
