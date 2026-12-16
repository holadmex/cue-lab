// Pure C++17 tactical feature extractor and compact 2-head neural evaluator for AI Coach.
// Shared identically between the offline self-play trainer and live CueSim inference.
#pragma once
#include "physics_core.h"
#include <array>
#include <vector>
#include <string>

namespace cuelab {

struct CoachNNResult {
	double leave_value = 0.0;   // 0..1 expected multi-shot continuation / position quality
	double safety_value = 0.0;  // 0..1 defensive safety / opponent difficulty quality
	int best_next_id = -1;
	int best_next_pocket = -1;
	double best_next_cut = 90.0;
	int key_ball_id = -1;
	int tied_count = 0;
	int opp_snookered_count = 0;
	// Tactical reason tags (copyright-free generic cue-sports geometry)
	bool natural_angle = false;
	bool key_ball_ready = false;
	bool snooker_hook = false;
	bool baulk_safe = false;
	bool scoring_zone = false;
	bool open_backup = false;
};

class CoachNN {
public:
	static constexpr int FEAT_DIM = 24;
	static constexpr int H1 = 64;
	static constexpr int H2 = 48;
	static constexpr int OUT_DIM = 2;

	// Extract 24 normalized tactical features from any resting table layout.
	// legal_ids: balls legal for the active shooter; opp_ids: balls legal for the opponent.
	// money_id: 8 for eight/uk, 9 for nine, -1 for snooker/free-table.
	static void extract_features(
		const Table &table,
		const Ball &cue,
		const std::vector<Ball> &objects,
		const std::vector<int> &legal_ids,
		const std::vector<int> &opp_ids,
		int money_id,
		std::array<float, FEAT_DIM> &feat,
		CoachNNResult *meta = nullptr
	);

	// Run compact neural inference (24 -> 64 -> 48 -> 2) using embedded trained weights.
	static CoachNNResult evaluate(
		const Table &table,
		const Ball &cue,
		const std::vector<Ball> &objects,
		const std::vector<int> &legal_ids,
		const std::vector<int> &opp_ids,
		int money_id
	);

	// Direct forward pass on pre-extracted features (returns {leave_value, safety_value}).
	static std::array<float, OUT_DIM> forward(const std::array<float, FEAT_DIM> &feat);
};

} // namespace cuelab
