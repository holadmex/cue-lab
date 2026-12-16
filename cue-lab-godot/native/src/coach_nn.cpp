// Pure C++17 tactical feature extractor and neural evaluator for AI Coach.
#include "coach_nn.h"
#include "coach_nn_weights.h"
#include <algorithm>
#include <cmath>

namespace cuelab {

namespace {

inline double clampd(double v, double lo, double hi) {
	return v < lo ? lo : (v > hi ? hi : v);
}

inline double dist2(double ax, double ay, double bx, double by) {
	double dx = bx - ax, dy = by - ay;
	return std::sqrt(dx * dx + dy * dy);
}

inline bool line_clear(double ax, double ay, double bx, double by,
	const std::vector<Ball> &objs, double R, int skip1, int skip2 = -1) {
	double dx = bx - ax, dy = by - ay;
	double l2 = dx * dx + dy * dy;
	if (l2 < 1e-9) return true;
	double clearance = 2.0 * R + 0.12;
	double c2 = clearance * clearance;
	for (const auto &o : objs) {
		if (!o.active || o.id == 0 || o.id == skip1 || o.id == skip2) continue;
		double t = ((o.x - ax) * dx + (o.y - ay) * dy) / l2;
		if (t <= 0.0 || t >= 1.0) continue;
		double px = ax + dx * t - o.x;
		double py = ay + dy * t - o.y;
		if (px * px + py * py < c2) return false;
	}
	return true;
}

inline bool ball_in_list(int id, const std::vector<int> &list) {
	for (int x : list) if (x == id) return true;
	return false;
}

struct PotCandidate {
	int id = -1;
	int pocket = -1;
	double ease = 0.0;
	double cut_deg = 90.0;
	double d1 = 100.0;
	double d2 = 100.0;
	double gx = 0.0, gy = 0.0; // ghost ball center
	double ux = 1.0, uy = 0.0; // object-to-pocket unit vector
};

static double snooker_val(int id) {
	switch (id) {
		case 16: return 2.0;
		case 17: return 3.0;
		case 18: return 4.0;
		case 19: return 5.0;
		case 20: return 6.0;
		case 21: return 7.0;
		default: return 1.0;
	}
}

static void find_pots(
	const Table &table,
	const Ball &cue,
	const std::vector<Ball> &objects,
	const std::vector<int> &target_ids,
	bool is_snooker,
	std::vector<PotCandidate> &out_best_per_ball,
	int &out_tied,
	int &out_snookered
) {
	out_best_per_ball.clear();
	out_tied = 0;
	out_snookered = 0;
	double R = table.R;
	double diag = std::sqrt(table.W * table.W + table.H * table.H);
	constexpr double RAD_TO_DEG = 180.0 / 3.14159265358979323846;

	for (const auto &b : objects) {
		if (!b.active || b.id == 0 || !ball_in_list(b.id, target_ids)) continue;

		// Check if any direct line from cue to ball exists (true geometric snooker check)
		bool direct_hit = line_clear(cue.x, cue.y, b.x, b.y, objects, R * 0.96, b.id);
		if (!direct_hit) out_snookered++;

		bool has_open_pocket = false;
		PotCandidate best;
		best.id = b.id;

		for (int p = 0; p < 6; p++) {
			double px = table.pockets[p].x, py = table.pockets[p].y;
			double d2 = dist2(b.x, b.y, px, py);
			if (d2 < 1e-6) continue;
			double ux = (px - b.x) / d2, uy = (py - b.y) / d2;
			// Side pockets reject very shallow approach angles
			if ((p == 1 || p == 4) && std::abs(uy) < 0.50) continue;

			double gx = b.x - ux * 2.0 * R;
			double gy = b.y - uy * 2.0 * R;
			if (gx < R || gx > table.W - R || gy < R || gy > table.H - R) continue;

			// Ghost ball must not overlap another object ball
			bool ghost_blocked = false;
			for (const auto &o : objects) {
				if (!o.active || o.id == 0 || o.id == b.id) continue;
				if (dist2(o.x, o.y, gx, gy) < 2.0 * R - 0.15) { ghost_blocked = true; break; }
			}
			if (ghost_blocked) continue;
			if (!line_clear(b.x, b.y, px, py, objects, R, b.id)) continue;
			has_open_pocket = true;

			if (!line_clear(cue.x, cue.y, gx, gy, objects, R, b.id)) continue;
			double d1 = dist2(cue.x, cue.y, gx, gy);
			if (d1 < 1e-6) continue;
			double cux = (gx - cue.x) / d1, cuy = (gy - cue.y) / d1;
			double dot = clampd(cux * ux + cuy * uy, -1.0, 1.0);
			if (dot <= 0.08) continue;
			double cut = std::acos(dot) * RAD_TO_DEG;
			double max_cut = (d2 < 10.0 * R) ? 72.0 : ((d2 < 25.0 * R) ? 66.0 : 60.0);
			if (cut > max_cut) continue;

			// Geometric pot ease
			double e = (1.0 - 0.55 * (cut / max_cut)) *
			           (1.0 - 0.35 * clampd(d1 / (diag * 0.85), 0.0, 1.0)) *
			           (1.0 - 0.35 * clampd(d2 / (diag * 0.85), 0.0, 1.0));
			if (p == 1 || p == 4) e *= 0.86 + 0.14 * std::abs(uy);
			if (is_snooker && b.id >= 16) e *= 0.65 + 0.35 * (snooker_val(b.id) / 7.0);
			e = clampd(e, 0.0, 1.0);
			if (e > best.ease) {
				best.ease = e;
				best.pocket = p;
				best.cut_deg = cut;
				best.d1 = d1;
				best.d2 = d2;
				best.gx = gx;
				best.gy = gy;
				best.ux = ux;
				best.uy = uy;
			}
		}
		if (!has_open_pocket) out_tied++;
		if (best.ease > 0.0) out_best_per_ball.push_back(best);
	}

	std::sort(out_best_per_ball.begin(), out_best_per_ball.end(),
		[](const PotCandidate &a, const PotCandidate &b) { return a.ease > b.ease; });
}

inline float silu(float x) {
	return x / (1.0f + std::exp(-x));
}

inline float sigmoid(float x) {
	return 1.0f / (1.0f + std::exp(-x));
}

} // namespace

void CoachNN::extract_features(
	const Table &table,
	const Ball &cue,
	const std::vector<Ball> &objects,
	const std::vector<int> &legal_ids,
	const std::vector<int> &opp_ids,
	int money_id,
	std::array<float, FEAT_DIM> &feat,
	CoachNNResult *meta
) {
	feat.fill(0.0f);
	const bool is_snooker = (table.game == "snooker");
	const double W = table.W, H = table.H, R = table.R;
	const double diag = std::sqrt(W * W + H * H);

	feat[0] = (table.game == "eight") ? 1.0f : 0.0f;
	feat[1] = (table.game == "uk") ? 1.0f : 0.0f;
	feat[2] = (table.game == "nine") ? 1.0f : 0.0f;
	feat[3] = is_snooker ? 1.0f : 0.0f;

	std::vector<PotCandidate> my_pots, opp_pots;
	int my_tied = 0, my_snook = 0;
	int opp_tied = 0, opp_snook = 0;
	find_pots(table, cue, objects, legal_ids, is_snooker, my_pots, my_tied, my_snook);
	find_pots(table, cue, objects, opp_ids, is_snooker, opp_pots, opp_tied, opp_snook);

	int n_legal_live = 0, n_opp_live = 0;
	for (const auto &b : objects) {
		if (!b.active || b.id == 0) continue;
		if (ball_in_list(b.id, legal_ids)) n_legal_live++;
		if (ball_in_list(b.id, opp_ids)) n_opp_live++;
	}

	// Best & 2nd-best legal pot features
	double best_ease = my_pots.empty() ? 0.0 : my_pots[0].ease;
	double best_cut = my_pots.empty() ? 90.0 : my_pots[0].cut_deg;
	double best_d1 = my_pots.empty() ? diag : my_pots[0].d1;
	double second_ease = (my_pots.size() >= 2) ? my_pots[1].ease : 0.0;

	// Natural position-angle band (peaks around 22 deg: allows smooth cue-ball drift without heavy spin)
	double angle_band = 0.0;
	if (!my_pots.empty()) {
		double diff = (best_cut - 22.0) / 16.0;
		angle_band = std::exp(-0.5 * diff * diff) * best_ease;
	}

	feat[4] = (float)clampd(best_ease, 0.0, 1.0);
	feat[5] = (float)clampd(best_cut / 90.0, 0.0, 1.0);
	feat[6] = (float)clampd(angle_band, 0.0, 1.0);
	feat[7] = (float)clampd(best_d1 / diag, 0.0, 1.0);
	feat[8] = (float)clampd(second_ease, 0.0, 1.0);

	// Pattern, cluster & openness features
	double clear_ratio = (n_legal_live > 0) ? (double)my_pots.size() / (double)n_legal_live : 0.0;
	double tied_ratio = (n_legal_live > 0) ? (double)my_tied / (double)n_legal_live : 0.0;
	feat[9] = (float)clampd(clear_ratio, 0.0, 1.0);
	feat[10] = (float)clampd(tied_ratio, 0.0, 1.0);

	// Key-ball / break-zone score
	double key_score = 0.0;
	int key_id = -1;
	if (!is_snooker && money_id > 0) {
		const Ball *money = nullptr;
		for (const auto &b : objects) if (b.active && b.id == money_id) { money = &b; break; }
		if (money != nullptr) {
			// Best connector ball among legal_ids (other than money_id) whose ghost ball leaves a clean shot on money_id
			for (const auto &cand : my_pots) {
				if (cand.id == money_id) {
					key_score = std::max(key_score, cand.ease);
					key_id = money_id;
					continue;
				}
				Ball approx_cue = cue;
				approx_cue.x = cand.gx;
				approx_cue.y = cand.gy;
				std::vector<PotCandidate> m_pots;
				int mt = 0, ms = 0;
				find_pots(table, approx_cue, objects, {money_id}, false, m_pots, mt, ms);
				if (!m_pots.empty()) {
					double sc = 0.55 * m_pots[0].ease + 0.45 * cand.ease;
					if (sc > key_score) { key_score = sc; key_id = cand.id; }
				}
			}
		}
	} else if (is_snooker) {
		// Scoring zone: proximity to black/pink/blue region + open reds/colours
		double zone_x = W * 0.78, zone_y = H * 0.50;
		double dz = dist2(cue.x, cue.y, zone_x, zone_y) / (W * 0.55);
		key_score = clampd((1.0 - dz) * (0.4 + 0.6 * best_ease), 0.0, 1.0);
	}
	feat[11] = (float)clampd(key_score, 0.0, 1.0);

	// 2-shot tangent-line natural drift compatibility (does potting ball #1 send the cue ball near ball #2?)
	double drift_score = 0.0;
	if (my_pots.size() >= 2) {
		const auto &p1 = my_pots[0];
		// Two possible tangent perpendiculars at contact (90 deg to object-to-pocket line)
		double tx = -p1.uy, ty = p1.ux;
		double d1x = p1.gx - cue.x, d1y = p1.gy - cue.y;
		if (tx * d1x + ty * d1y < 0.0) { tx = -tx; ty = -ty; }
		// Natural 30-deg roll blends tangent with forward line
		double l1 = std::max(1e-6, std::sqrt(d1x * d1x + d1y * d1y));
		double rx = 0.65 * tx + 0.35 * (d1x / l1);
		double ry = 0.65 * ty + 0.35 * (d1y / l1);
		double rl = std::max(1e-6, std::sqrt(rx * rx + ry * ry));
		rx /= rl; ry /= rl;

		for (size_t i = 1; i < std::min<size_t>(my_pots.size(), 4); i++) {
			const auto &p2 = my_pots[i];
			double vx = p2.gx - p1.gx, vy = p2.gy - p1.gy;
			double vl = std::max(1e-6, std::sqrt(vx * vx + vy * vy));
			double align = (rx * vx + ry * vy) / vl;
			if (align > 0.2) {
				double s = clampd(align * p2.ease * (1.0 - 0.3 * clampd(vl / diag, 0.0, 1.0)), 0.0, 1.0);
				if (s > drift_score) drift_score = s;
			}
		}
	} else if (my_pots.size() == 1 && n_legal_live == 1) {
		drift_score = best_ease;
	}
	feat[12] = (float)clampd(drift_score, 0.0, 1.0);

	// Mean openness of legal targets (distance to nearest neighbor ball)
	double open_sum = 0.0;
	if (n_legal_live > 0) {
		for (const auto &b : objects) {
			if (!b.active || b.id == 0 || !ball_in_list(b.id, legal_ids)) continue;
			double mn = diag;
			for (const auto &o : objects) {
				if (!o.active || o.id == 0 || o.id == b.id) continue;
				mn = std::min(mn, dist2(b.x, b.y, o.x, o.y));
			}
			open_sum += clampd((mn - 2.0 * R) / (8.0 * R), 0.0, 1.0);
		}
		open_sum /= (double)n_legal_live;
	}
	feat[13] = (float)clampd(open_sum, 0.0, 1.0);
	feat[14] = (float)clampd((double)n_legal_live / (is_snooker ? 15.0 : 8.0), 0.0, 1.0);

	// Cue ball rail margin, zone control, and baulk cover
	double rail_d = std::min({cue.x - R, W - R - cue.x, cue.y - R, H - R - cue.y});
	feat[15] = (float)clampd(rail_d / (6.0 * R), 0.0, 1.0);
	double cx = is_snooker ? W * 0.72 : W * 0.50;
	double cy = H * 0.50;
	double z_dist = dist2(cue.x, cue.y, cx, cy) / (diag * 0.55);
	feat[16] = (float)clampd(1.0 - z_dist, 0.0, 1.0);
	// Baulk/head cushion cover (close to x=0 rail, away from pockets)
	double baulk_x = clampd(1.0 - (cue.x - R) / (W * 0.25), 0.0, 1.0);
	double away_corners = clampd(std::min(cue.y, H - cue.y) / (H * 0.30), 0.0, 1.0);
	feat[17] = (float)clampd(baulk_x * away_corners, 0.0, 1.0);

	// Opponent threat & snooker hook features
	double snook_ratio = (n_opp_live > 0) ? (double)opp_snook / (double)n_opp_live : 0.0;
	double opp_best = opp_pots.empty() ? 0.0 : opp_pots[0].ease;
	double opp_clear_ratio = (n_opp_live > 0) ? (double)opp_pots.size() / (double)n_opp_live : 0.0;
	double opp_min_cut = opp_pots.empty() ? 90.0 : opp_pots[0].cut_deg;
	for (const auto &op : opp_pots) opp_min_cut = std::min(opp_min_cut, op.cut_deg);
	double opp_dist_sum = 0.0;
	if (n_opp_live > 0) {
		for (const auto &b : objects) {
			if (!b.active || b.id == 0 || !ball_in_list(b.id, opp_ids)) continue;
			opp_dist_sum += dist2(cue.x, cue.y, b.x, b.y) / diag;
		}
		opp_dist_sum /= (double)n_opp_live;
	}
	double opp_tied_ratio = (n_opp_live > 0) ? (double)opp_tied / (double)n_opp_live : 0.0;

	feat[18] = (float)clampd(snook_ratio, 0.0, 1.0);
	feat[19] = (float)clampd(opp_best, 0.0, 1.0);
	feat[20] = (float)clampd(opp_clear_ratio, 0.0, 1.0);
	feat[21] = (float)clampd(opp_min_cut / 90.0, 0.0, 1.0);
	feat[22] = (float)clampd(opp_dist_sum, 0.0, 1.0);
	feat[23] = (float)clampd(opp_tied_ratio, 0.0, 1.0);

	if (meta != nullptr) {
		meta->best_next_id = my_pots.empty() ? -1 : my_pots[0].id;
		meta->best_next_pocket = my_pots.empty() ? -1 : my_pots[0].pocket;
		meta->best_next_cut = best_cut;
		meta->key_ball_id = key_id;
		meta->tied_count = my_tied;
		meta->opp_snookered_count = opp_snook;
		meta->natural_angle = (!my_pots.empty() && best_cut >= 12.0 && best_cut <= 34.0 && best_ease >= 0.45);
		meta->key_ball_ready = (key_score >= 0.55 && key_id > 0);
		meta->snooker_hook = (snook_ratio >= 0.75 && opp_best < 0.15);
		meta->baulk_safe = (feat[17] >= 0.55 && opp_best < 0.25);
		meta->scoring_zone = (is_snooker && feat[16] >= 0.55 && best_ease >= 0.40);
		meta->open_backup = (second_ease >= 0.42);
	}
}

std::array<float, CoachNN::OUT_DIM> CoachNN::forward(const std::array<float, FEAT_DIM> &feat) {
	if (!coach_nn_weights::TRAINED) {
		// Clean fallback before weights are generated
		float lv = std::clamp(0.45f * feat[4] + 0.18f * feat[6] + 0.15f * feat[11] + 0.12f * feat[12] + 0.10f * feat[8] - 0.12f * feat[10], 0.0f, 1.0f);
		float sv = std::clamp(0.45f * (1.0f - feat[19]) + 0.25f * feat[18] + 0.15f * feat[22] + 0.15f * feat[17], 0.0f, 1.0f);
		return {lv, sv};
	}
	float h1[H1];
	for (int j = 0; j < H1; j++) {
		float s = coach_nn_weights::B1[j];
		const float *row = &coach_nn_weights::W1[j * FEAT_DIM];
		for (int i = 0; i < FEAT_DIM; i++) s += row[i] * feat[i];
		h1[j] = silu(s);
	}
	float h2[H2];
	for (int j = 0; j < H2; j++) {
		float s = coach_nn_weights::B2[j];
		const float *row = &coach_nn_weights::W2[j * H1];
		for (int i = 0; i < H1; i++) s += row[i] * h1[i];
		h2[j] = silu(s);
	}
	std::array<float, OUT_DIM> out{};
	for (int k = 0; k < OUT_DIM; k++) {
		float s = coach_nn_weights::B3[k];
		const float *row = &coach_nn_weights::W3[k * H2];
		for (int j = 0; j < H2; j++) s += row[j] * h2[j];
		out[k] = sigmoid(s);
	}
	return out;
}

CoachNNResult CoachNN::evaluate(
	const Table &table,
	const Ball &cue,
	const std::vector<Ball> &objects,
	const std::vector<int> &legal_ids,
	const std::vector<int> &opp_ids,
	int money_id
) {
	std::array<float, FEAT_DIM> feat{};
	CoachNNResult res;
	extract_features(table, cue, objects, legal_ids, opp_ids, money_id, feat, &res);
	auto out = forward(feat);
	res.leave_value = out[0];
	res.safety_value = out[1];
	return res;
}

} // namespace cuelab
