extends Node
## Screenshot helper: godot --path . res://scenes/game/shot_check.tscn -- out=DIR [game=eight] [angle=..] [power=..]
## Loads the game, optionally sets an aim and plays a shot, saving screenshots along the way.
var g: Node3D
var args := {}
var step := 0
var t := 0.0
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	g = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	if args.has("game") or args.has("mode"):
		g.new_game.call_deferred(args.get("game", "eight"), args.get("mode", "practice"), args.get("level", "medium"), args.get("breaker", "human"))
func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [args.out, name])
	print("saved ", name)
func _process(dt: float) -> void:
	t += dt
	if step == 0 and t > 0.8:
		step = 1
		if args.has("angle"):
			g.angle = float(args.angle)
			g._schedule()
	elif step == 1 and t > 1.6 and args.get("breaker") == "cpu":
		step = 4
		t = 0.0
	elif step == 1 and t > 1.6:
		step = 2
		await _snap("aim")
		if args.has("power"):
			g.power = float(args.power)
			g._execute_shot()
		else:
			get_tree().quit()
	elif step == 2 and t > 2.6:
		step = 3
		await _snap("mid")
	elif step == 3 and not g.playing and t > 3.0:
		step = 4
		await get_tree().create_timer(1.0).timeout
		await _snap("after")
		if args.get("mode") != "cpu":
			get_tree().quit()
		t = 0.0
	elif step == 4:
		# Quick Play: catch the computer thinking, aiming, mid-shot, and the table after its shot.
		if g.thinking and not args.has("_think"):
			args._think = 1
			await _snap("cpu-think")
		elif g.charging and g.cpu_anim != null and not args.has("_pull"):
			args._pull = 1
			await _snap("cpu-pull")
		elif g.playing and not args.has("_play"):
			args._play = 1
		elif args.has("_play") and not g.playing:
			step = 5
			await get_tree().create_timer(1.0).timeout
			await _snap("cpu-after")
			print("turn now: ", g.match_state.get("turn"), " | ", g.match_state.get("message"))
			get_tree().quit()
		elif t > 40:
			print("timeout; thinking=", g.thinking)
			get_tree().quit()
