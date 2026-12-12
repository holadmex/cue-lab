// Cue Lab table physics, native core. Same maths, same order as dist/physics.mjs and
// core/physics.gd (the GDScript reference). Units: cm, seconds. Plain C++, no Godot types,
// so the AI planner and tests can call it directly.
#pragma once
#include <vector>
#include <cmath>
#include <string>

namespace cuelab {

struct Vec2 { double x = 0, y = 0; };

struct Table {
	std::string game;
	double W = 224, H = 112, R = 3.1;
	Vec2 pockets[6];
	double cornerMouth = 7.1, cornerBack = 2.4, cornerDepth = 4.7, sideHalf = 5.8, sideBack = 7.0, sideDepth = 4.0;
	double pocketScale = 1, holeCorner = 6.2, holeSide = 5.58;
	std::vector<double> cushions; // ax, ay, bx, by, ...
	struct Jaw { int pocket; std::vector<Vec2> points; };
	std::vector<Jaw> jawOutlines;
	void setProfile(const std::string &g);
	double cornerOffset() const { return 0.2 * pocketScale; }
	double cornerRadius() const { return holeCorner - 0.35 * R; }
	double sideDepthHole() const { return sideDepth * 0.9; }
};

struct Ball {
	int id = 0;
	double x = 0, y = 0, vx = 0, vy = 0, ux = 0, uy = 0, side = 0;
	bool active = true;
	double potTime = -1;
	int pocket = -1;
	double rollX = 0, rollY = 0, twist = 0;
	double q[4] = {0, 1, 0, 0};
	int jawN = 0;
	double jawT = -1;
	int src = -1; // index of the input object (for passing extra fields through)
};

enum EventType { EV_CUE, EV_CONTACT, EV_RAIL, EV_POT, EV_SCRATCH };

struct Event {
	EventType type;
	double t = 0;
	int ball = 0, ball2 = 0; // contact: ball = c.id, ball2 = b.id
	double speed = 0;
	double x = 0, y = 0;         // contact point / rail impact point
	double nx = 0, ny = 0;       // rail normal
	bool jaw = false;
	double bx = 0, by = 0, vx = 0, vy = 0; // rail/pot: ball centre and velocity
	int pocket = -1;
	double p1[2], p2[2], v1[2], v2[2]; // contact: centres and velocities after impact
	int order = 0;
};

struct Frame { double t; std::vector<Ball> balls; };

struct Until {
	enum Kind { NONE, AIM_REF, GUIDE, COACH_POT, FIRST_HIT } kind = NONE;
	int pot = -1; // COACH_POT: the ball that should drop
	double objLen = 0, whiteLen = 0;
	bool bank = false;
	// state
	bool started = false; double sx = 0, sy = 0, dx = 1, dy = 0;
	bool hasHit = false; int hitIndex = -1; double o0x = 0, o0y = 0, w0x = 0, w0y = 0, tc = 0;
};

struct ShotInput {
	std::string game = "eight";
	double angle = 0, power = 40, top = 0, side = 0;
	bool record = true, fine = false, track = false;
	Until until;
};

struct ShotResult {
	std::vector<Frame> frames;
	std::vector<std::vector<Vec2>> paths;
	std::vector<Event> events;
	std::vector<std::vector<double>> tracks;
	std::vector<Ball> end;
	double distance = 0, duration = 0;
	bool partial = false;
};

class Sim {
public:
	Table table;
	// balls[0] is the cue ball (position, spin state and q as given); others are object balls.
	ShotResult simulate(const ShotInput &in, std::vector<Ball> balls);
	static double powerToSpeed(double p) { double c = p > 0 ? p : 0; return c * 6 + 0.035 * c * c; }
	int capturedPocket(const Ball &b) const;
private:
	std::vector<Ball> *cur = nullptr;
	bool rebound(Ball &b, Event &impact) const;
	double jawIntoHole(const Ball &b) const;
	int nearestPocket(const Ball &b) const;
	int escapedPocket(const Ball &b) const;
	bool packed(const Ball &c, const Ball &b) const;
	void collide(Ball &c, Ball &b, double nx, double ny, double rel, std::vector<Event> &events, double t) const;
	double grazed(double d, double pw, double ww, double h) const;
	bool untilCheck(Until &u, std::vector<Ball> &balls, const std::vector<Event> &events, double t) const;
};

} // namespace cuelab
