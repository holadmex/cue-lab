// Godot binding for the native physics: class CueSim (RefCounted).
// simulate(opts: Dictionary) -> Dictionary returns the same shape as core/physics.gd simulate().
// table(game: String) -> Dictionary gives the table geometry for drawing.
#include "physics_core.h"
#include "coach_nn.h"
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

using namespace godot;
using namespace cuelab;

static double num(const Dictionary &d, const char *k, double def) {
	Variant v = d.get(k, Variant());
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) return (double)v;
	return def;
}

static Variant nullable(double v, bool on) { return on ? Variant(v) : Variant(); }

class CueSim : public RefCounted {
	GDCLASS(CueSim, RefCounted)
	Sim sim;

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("simulate", "opts"), &CueSim::simulate);
		ClassDB::bind_method(D_METHOD("table", "game"), &CueSim::table);
		ClassDB::bind_method(D_METHOD("eval_position", "opts"), &CueSim::eval_position);
		ClassDB::bind_static_method("CueSim", D_METHOD("power_to_speed", "p"), &CueSim::power_to_speed);
	}

public:
	static double power_to_speed(double p) { return Sim::powerToSpeed(p); }

	static Ball fromDict(const Dictionary &d, int id, int src) {
		Ball b;
		b.id = id; b.src = src;
		b.x = num(d, "x", 0); b.y = num(d, "y", 0);
		b.rollX = num(d, "rollX", 0); b.rollY = num(d, "rollY", 0); b.twist = num(d, "twist", 0);
		Variant q = d.get("q", Variant());
		if (q.get_type() == Variant::ARRAY && ((Array)q).size() == 4) { Array a = q; for (int i = 0; i < 4; i++) b.q[i] = (double)a[i]; }
		else if (q.get_type() == Variant::PACKED_FLOAT64_ARRAY && ((PackedFloat64Array)q).size() == 4) { PackedFloat64Array a = q; for (int i = 0; i < 4; i++) b.q[i] = a[i]; }
		return b;
	}

	static Array quat(const Ball &b) { Array a; for (int i = 0; i < 4; i++) a.push_back(b.q[i]); return a; }

	static Dictionary snap(const Ball &b) {
		Dictionary d;
		d["x"] = b.x; d["y"] = b.y; d["active"] = b.active; d["id"] = b.id; d["rollX"] = b.rollX; d["rollY"] = b.rollY; d["twist"] = b.twist;
		d["q"] = quat(b); d["potTime"] = nullable(b.potTime, b.potTime >= 0); d["pocket"] = nullable(b.pocket, b.pocket >= 0);
		return d;
	}

	Dictionary simulate(const Dictionary &opts) {
		ShotInput in;
		in.game = String(opts.get("game", "eight")).utf8().get_data();
		in.angle = num(opts, "angle", 0); in.power = num(opts, "power", 40); in.top = num(opts, "top", 0); in.side = num(opts, "side", 0);
		in.record = (bool)opts.get("record", true); in.fine = (bool)opts.get("fine", false); in.track = (bool)opts.get("track", false);
		Variant u = opts.get("until", Variant());
		if (u.get_type() == Variant::DICTIONARY) {
			Dictionary ud = u; String kind = ud.get("kind", "");
			if (kind == "aimRef") in.until.kind = Until::AIM_REF;
			else if (kind == "coachPot") { in.until.kind = Until::COACH_POT; in.until.pot = (int)num(ud, "pot", -1); in.until.bank = (bool)ud.get("bank", false); }
			else if (kind == "firstHit") in.until.kind = Until::FIRST_HIT;
			else if (kind == "guide") { in.until.kind = Until::GUIDE; in.until.objLen = num(ud, "obj", 0); in.until.whiteLen = num(ud, "white", 0); in.until.bank = (bool)ud.get("bank", false); }
		}
		Dictionary cueD = opts.get("cue", Dictionary());
		std::vector<Ball> balls;
		balls.push_back(fromDict(cueD, 0, -1));
		Array objs;
		Variant ov = opts.get("objects", Variant());
		if (ov.get_type() == Variant::ARRAY) objs = ov; else objs.push_back(opts.get("ball", Dictionary()));
		for (int i = 0; i < objs.size(); i++) {
			Dictionary o = objs[i];
			Variant idv = o.get("id", Variant());
			Ball b = fromDict(o, idv.get_type() == Variant::NIL ? i + 1 : (int)idv, i);
			Variant act = o.get("active", true);
			b.active = !(act.get_type() == Variant::BOOL && !(bool)act);
			balls.push_back(b);
		}
		ShotResult r = sim.simulate(in, balls);

		Dictionary out;
		out["startCue"] = cueD.duplicate();
		out["angle"] = in.angle; out["power"] = std::isfinite(in.power) ? std::max(0.0, std::min(100.0, in.power)) : 0.0;
		// packed: frames as flat arrays (Dictionary per ball per frame costs ~10 ms per aim on desktop).
		// frameTimes[i]; frameIds[k] (ball order); frameData[(i * n + k) * 8 + j] = x, y, active, potTime(-1), q0..q3.
		if ((bool)opts.get("packed", false)) {
			PackedFloat64Array times, fdata; PackedInt32Array ids;
			size_t n = r.frames.empty() ? 0 : r.frames[0].balls.size();
			if (n) for (auto &b : r.frames[0].balls) ids.push_back(b.id);
			times.resize((int64_t)r.frames.size()); fdata.resize((int64_t)(r.frames.size() * n * 8));
			double *fd = fdata.ptrw(); double *tp = times.ptrw();
			for (size_t i = 0; i < r.frames.size(); i++) {
				tp[i] = r.frames[i].t;
				for (size_t k = 0; k < n && k < r.frames[i].balls.size(); k++) {
					const Ball &b = r.frames[i].balls[k]; double *o = fd + (i * n + k) * 8;
					o[0] = b.x; o[1] = b.y; o[2] = b.active ? 1 : 0; o[3] = b.potTime >= 0 ? b.potTime : -1;
					o[4] = b.q[0]; o[5] = b.q[1]; o[6] = b.q[2]; o[7] = b.q[3];
				}
			}
			out["frameTimes"] = times; out["frameIds"] = ids; out["frameData"] = fdata; out["frames"] = Array();
		} else {
			Array frames;
			for (auto &f : r.frames) { Dictionary fd; fd["t"] = f.t; Array bs; for (auto &b : f.balls) bs.push_back(snap(b)); fd["balls"] = bs; frames.push_back(fd); }
			out["frames"] = frames;
		}
		Array paths;
		for (auto &p : r.paths) { Array pa; for (auto &v : p) pa.push_back(Vector2(v.x, v.y)); paths.push_back(pa); }
		out["paths"] = paths;
		Array events;
		for (auto &e : r.events) {
			Dictionary d;
			d["t"] = e.t;
			switch (e.type) {
				case EV_CUE: d["type"] = "cue"; d["ball"] = 0; d["speed"] = e.speed; break;
				case EV_CONTACT: {
					d["type"] = "contact"; Array bs; bs.push_back(e.ball); bs.push_back(e.ball2); d["balls"] = bs; d["speed"] = e.speed; d["x"] = e.x; d["y"] = e.y;
					Dictionary pos, vel; Array a1, a2, v1, v2;
					a1.push_back(e.p1[0]); a1.push_back(e.p1[1]); a2.push_back(e.p2[0]); a2.push_back(e.p2[1]);
					v1.push_back(e.v1[0]); v1.push_back(e.v1[1]); v2.push_back(e.v2[0]); v2.push_back(e.v2[1]);
					pos[e.ball] = a1; pos[e.ball2] = a2; vel[e.ball] = v1; vel[e.ball2] = v2; d["pos"] = pos; d["v"] = vel; break;
				}
				case EV_RAIL:
					d["type"] = "rail"; d["ball"] = e.ball; d["bx"] = e.bx; d["by"] = e.by; d["vx"] = e.vx; d["vy"] = e.vy;
					d["x"] = e.x; d["y"] = e.y; d["nx"] = e.nx; d["ny"] = e.ny; d["speed"] = e.speed; d["jaw"] = e.jaw; break;
				case EV_POT: case EV_SCRATCH:
					d["type"] = e.type == EV_POT ? "pot" : "scratch"; d["ball"] = e.ball; d["pocket"] = e.pocket; d["speed"] = e.speed; d["bx"] = e.bx; d["by"] = e.by; break;
			}
			events.push_back(d);
		}
		out["events"] = events;
		out["distance"] = r.distance;
		if (in.track) { Array tr; for (auto &t : r.tracks) { PackedFloat64Array p; p.resize((int64_t)t.size()); for (size_t i = 0; i < t.size(); i++) p.set((int64_t)i, t[i]); tr.push_back(p); } out["tracks"] = tr; }
		else out["tracks"] = Variant();
		Array end;
		for (auto &b : r.end) {
			Dictionary d = b.src >= 0 ? ((Dictionary)objs[b.src]).duplicate() : cueD.duplicate();
			d["id"] = b.id; d["x"] = b.x; d["y"] = b.y; d["vx"] = b.vx; d["vy"] = b.vy; d["ux"] = b.ux; d["uy"] = b.uy; d["side"] = b.side; d["active"] = b.active;
			d["potTime"] = nullable(b.potTime, b.potTime >= 0); d["pocket"] = nullable(b.pocket, b.pocket >= 0);
			d["rollX"] = b.rollX; d["rollY"] = b.rollY; d["twist"] = b.twist; d["q"] = quat(b);
			end.push_back(d);
		}
		out["end"] = end;
		out["duration"] = r.duration; out["limited"] = r.duration >= 30; out["partial"] = r.partial;
		return out;
	}

	Dictionary table(const String &game) {
		sim.table.setProfile(game.utf8().get_data());
		const Table &t = sim.table;
		Dictionary d;
		d["W"] = t.W; d["H"] = t.H; d["R"] = t.R; d["pocketScale"] = t.pocketScale;
		Array pk; for (auto &p : t.pockets) pk.push_back(Vector2(p.x, p.y)); d["pockets"] = pk;
		PackedFloat64Array cu; cu.resize((int64_t)t.cushions.size()); for (size_t i = 0; i < t.cushions.size(); i++) cu.set((int64_t)i, t.cushions[i]); d["cushions"] = cu;
		Array jo; for (auto &j : t.jawOutlines) { Dictionary jd; jd["pocket"] = j.pocket; Array pts; for (auto &p : j.points) pts.push_back(Vector2(p.x, p.y)); jd["points"] = pts; jo.push_back(jd); }
		d["jawOutlines"] = jo;
		Dictionary shape; shape["cornerMouth"] = t.cornerMouth; shape["cornerBack"] = t.cornerBack; shape["cornerDepth"] = t.cornerDepth; shape["sideHalf"] = t.sideHalf; shape["sideBack"] = t.sideBack; shape["sideDepth"] = t.sideDepth;
		d["pocketShape"] = shape;
		Dictionary hole; hole["corner"] = t.holeCorner; hole["side"] = t.holeSide; d["holeSize"] = hole;
		Dictionary ch; ch["offset"] = t.cornerOffset(); ch["draw"] = t.holeCorner; ch["radius"] = t.cornerRadius(); d["cornerHole"] = ch;
		Dictionary sh; sh["depth"] = t.sideDepthHole(); sh["draw"] = t.holeSide; d["sideHole"] = sh;
		return d;
	}

	Dictionary eval_position(const Dictionary &opts) {
		std::string g = String(opts.get("game", "eight")).utf8().get_data();
		sim.table.setProfile(g);
		Dictionary cueD = opts.get("cue", Dictionary());
		Ball cue = fromDict(cueD, 0, -1);
		cue.active = bool(cueD.get("active", true));
		Array objs = opts.get("objects", Array());
		std::vector<Ball> balls;
		balls.reserve((size_t)objs.size());
		for (int i = 0; i < objs.size(); i++) {
			Dictionary o = objs[i];
			if (!bool(o.get("active", true))) continue;
			Ball b = fromDict(o, int(o.get("id", i + 1)), i);
			b.active = true;
			balls.push_back(b);
		}
		auto to_ints = [](const Variant &v) {
			std::vector<int> out;
			if (v.get_type() == Variant::ARRAY) {
				Array a = v;
				out.reserve((size_t)a.size());
				for (int i = 0; i < a.size(); i++) out.push_back(int(a[i]));
			}
			return out;
		};
		std::vector<int> legal = to_ints(opts.get("legal", Array()));
		std::vector<int> opp = to_ints(opts.get("opp", Array()));
		int money = int(opts.get("money", -1));
		CoachNNResult r = CoachNN::evaluate(sim.table, cue, balls, legal, opp, money);
		Dictionary out;
		out["leave"] = r.leave_value;
		out["safety"] = r.safety_value;
		out["best_next_id"] = r.best_next_id;
		out["best_next_pocket"] = r.best_next_pocket;
		out["best_next_cut"] = r.best_next_cut;
		out["key_ball_id"] = r.key_ball_id;
		out["tied_count"] = r.tied_count;
		out["opp_snookered_count"] = r.opp_snookered_count;
		out["natural_angle"] = r.natural_angle;
		out["key_ball_ready"] = r.key_ball_ready;
		out["snooker_hook"] = r.snooker_hook;
		out["baulk_safe"] = r.baulk_safe;
		out["scoring_zone"] = r.scoring_zone;
		out["open_backup"] = r.open_backup;
		return out;
	}
};

void register_cue_keychain(); // keychain.cpp: the iPhone Keychain (iOS only; nothing elsewhere)

void initialize_cuesim(godot::ModuleInitializationLevel p_level) {
	if (p_level != godot::MODULE_INITIALIZATION_LEVEL_SCENE) return;
	GDREGISTER_CLASS(CueSim);
	register_cue_keychain();
}
