extends Node
## The ad plugins (Android Java, iPhone Swift) keep a failed ad load's retry when the app goes to the
## background: the retry that was waiting, or a failure that arrives while away, reloads on return.
## Native code does not run in CI, so this reads the plugin sources for those exact steps.

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _body(src: String, start: String) -> String:
	var i := src.find(start)
	if i < 0:
		return ""
	var depth := 0
	var j := src.find("{", i)
	while j < src.length():
		var c := src[j]
		if c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0:
				return src.substr(i, j - i + 1)
		j += 1
	return ""

func _ready() -> void:
	var java := FileAccess.get_file_as_string("res://android-plugin/src/main/java/com/cuelab/store/CueLabStore.java")
	var swift := FileAccess.get_file_as_string("res://ios-plugin/CueLabStore.swift")
	check(java != "" and swift != "", "both plugin sources read")
	for k in [["Interstitial", "interstitial"], ["Rewarded", "rewarded"]]:
		var sched := _body(java, "private void schedule%sRetry()" % k[0])
		var p := sched.find("if (paused) { pending%sPreload = true; return; }" % k[0])
		check(p > 0 and p > sched.find("MAX_AUTO_RETRIES"), "Android: a %s load that fails while paused reloads on resume" % k[1])
		var pause := _body(java, "public void onMainPause()")
		var keep_line := "if (%sRetryWaiting && %s == null && !%sLoading) pending%sPreload = true;" % [k[1], k[1], k[1], k[0]]
		check(pause.find("\n        " + keep_line) > 0 and pause.find(keep_line) < pause.find("%sRetryWaiting = false;" % k[1]) and pause.find("%sRetryWaiting = false;" % k[1]) < pause.find("super.onMainPause()"),
			"Android: a waiting %s retry dropped by pause reloads on resume" % k[1])
		# only a retry that is really queued counts as waiting (not one whose tries are used up)
		var w1 := sched.find("%sRetryWaiting = true;" % k[1])
		check(w1 > sched.find("MAX_AUTO_RETRIES") and w1 < sched.find("main.postDelayed(retry%sTask" % k[0]), "Android: a %s retry is marked waiting only when it is queued" % k[1])
		check(java.find("retry%sTask = () -> { %sRetryWaiting = false; load%s(); };" % [k[0], k[1], k[0]]) > 0, "Android: a %s retry that runs is no longer waiting" % k[1])
		var resume := _body(java, "public void onMainResume()")
		check(resume.find("if (pending%sPreload)" % k[0]) > 0, "Android: resume loads a pending %s" % k[1])
		var bg := _body(swift, "forName: UIApplication.didEnterBackgroundNotification")
		var keep := bg.find("if self.%sRetryWork != nil { self.pending%sPreload = true }" % [k[1], k[0]])
		check(keep > 0 and keep < bg.find("self.%sRetryWork?.cancel()" % k[1]), "iPhone: a waiting %s retry cancelled in the background reloads on return" % k[1])
		check(swift.find("if self.inBackground && self.%sRetry < Self.maxAutoRetries { self.pending%sPreload = true }" % [k[1], k[0]]) > 0,
			"iPhone: a %s load that fails in the background reloads on return" % k[1])
		var fg := _body(swift, "forName: UIApplication.willEnterForegroundNotification")
		check(fg.find("if self.pending%sPreload {" % k[0]) > 0, "iPhone: return to the foreground loads a pending %s" % k[1])
	print("ads_retry_resume: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
