#include "physics_core.h"
#include <algorithm>
#include <limits>

namespace cuelab {

static inline double clampd(double v, double a, double b) { return std::max(a, std::min(b, v)); }
static inline double hyp(double a, double b) { return std::sqrt(a * a + b * b); }
static inline double sgn(double v) { return v > 0 ? 1.0 : (v < 0 ? -1.0 : 0.0); }

static const double BALL_E = .92, SLIDE_DECEL = 150, ROLL_DECEL = 11, SPIN_DECEL = 24, PACKED_E = .5;

static std::vector<Vec2> makeJaw(double tip, double back, double depth, double r) {
	double len = hyp(back - tip, depth), k = std::min(.6, r * 1.4 / len);
	Vec2 p0{tip + r, 0}, p1{tip, 0}, p2{tip + (back - tip) * k, depth * k};
	std::vector<Vec2> pts;
	for (int i = 0; i <= 5; i++) {
		double t = i / 5.0, a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t;
		pts.push_back({a * p0.x + b * p1.x + c * p2.x, a * p0.y + b * p1.y + c * p2.y});
	}
	pts.push_back({back, depth});
	return pts;
}

void Table::setProfile(const std::string &g) {
	if (g == game && !cushions.empty()) return;
	game = g;
	bool snooker = g == "snooker";
	W = snooker ? 356.9 : 224; H = snooker ? 177.8 : 112; R = snooker ? 3.35 : 3.1;
	double bC = snooker ? 5.8 : 7.1, bB = 2.4, bD = snooker ? 4 : 4.7, bM = snooker ? 4.8 : 5.8, bT = snooker ? 5.4 : 7, bQ = snooker ? 3.5 : 4;
	double cornerBalls = snooker ? 1.6 : 1.5, sideBalls = snooker ? 1.5 : 1.4;
	pocketScale = cornerBalls * 2 * R / std::sqrt(2.0) / bC;
	double sideScale = sideBalls * R / bM;
	cornerMouth = bC * pocketScale; cornerBack = bB * pocketScale; cornerDepth = bD * pocketScale;
	sideHalf = bM * sideScale; sideBack = bT * sideScale; sideDepth = bQ * sideScale;
	cornerMouth -= .1 * R; cornerBack -= .1 * R; sideHalf += .2 * R; sideBack += .2 * R;
	sideBack = sideHalf - .25 * sideDepth;
	holeCorner = cornerBalls * R; holeSide = sideBalls * R;
	Vec2 P[6] = {{0, 0}, {W / 2, 0}, {W, 0}, {0, H}, {W / 2, H}, {W, H}};
	for (int i = 0; i < 6; i++) pockets[i] = P[i];
	double C = cornerMouth, B = cornerBack, D = cornerDepth, M = sideHalf, T = sideBack, Q = sideDepth;
	cushions.clear(); jawOutlines.clear();
	double rc = .7 * R, rs = .5 * R;
	auto cornerJaw = makeJaw(C, B, D, rc), sideJaw = makeJaw(M, T, Q, rs);
	auto add = [&](const std::vector<Vec2> &pts) { for (size_t i = 0; i + 1 < pts.size(); i++) { cushions.push_back(pts[i].x); cushions.push_back(pts[i].y); cushions.push_back(pts[i + 1].x); cushions.push_back(pts[i + 1].y); } };
	auto pocketIndex = [&](double x, double y) { for (int i = 0; i < 6; i++) if (pockets[i].x == x && pockets[i].y == y) return i; return -1; };
	Vec2 corners[4] = {{0, 0}, {W, 0}, {0, H}, {W, H}};
	for (auto &p : corners) {
		double sx = p.x == 0 ? 1 : -1, sy = p.y == 0 ? 1 : -1;
		std::vector<Vec2> along, down;
		for (auto &uv : cornerJaw) { along.push_back({p.x + sx * uv.x, p.y - sy * uv.y}); down.push_back({p.x - sx * uv.y, p.y + sy * uv.x}); }
		add(along); add(down);
		Jaw j{pocketIndex(p.x, p.y), along};
		for (int i = (int)down.size() - 1; i >= 0; i--) j.points.push_back(down[i]);
		jawOutlines.push_back(j);
	}
	for (double py : {0.0, H}) {
		double sy = py == 0 ? 1 : -1;
		std::vector<Vec2> left, right;
		for (auto &uv : sideJaw) { left.push_back({W / 2 - uv.x, py - sy * uv.y}); right.push_back({W / 2 + uv.x, py - sy * uv.y}); }
		add(left); add(right);
		Jaw j{pocketIndex(W / 2, py), left};
		for (int i = (int)right.size() - 1; i >= 0; i--) j.points.push_back(right[i]);
		jawOutlines.push_back(j);
	}
	for (double y : {0.0, H}) { double s[8] = {C + rc, y, W / 2 - M - rs, y, W / 2 + M + rs, y, W - C - rc, y}; cushions.insert(cushions.end(), s, s + 8); }
	for (double x : {0.0, W}) { double s[4] = {x, C + rc, x, H - C - rc}; cushions.insert(cushions.end(), s, s + 4); }
}

int Sim::capturedPocket(const Ball &b) const {
	const Table &t = table;
	double C = t.cornerMouth, T = t.sideBack, Q = t.sideDepth, k = t.pocketScale, offset = t.cornerOffset();
	double speed = hyp(b.vx, b.vy), hole = t.cornerRadius() * (1 - .1 * clampd((speed - 220) / 400, 0, 1));
	for (int i = 0; i < 6; i++) {
		double x = t.pockets[i].x, y = t.pockets[i].y;
		double v = y == 0 ? b.y : t.H - b.y;
		if (x == t.W / 2) {
			if ((v < -Q && std::abs(b.x - x) < T - t.R + .15) || hyp(b.x - x, v + t.sideDepthHole()) < t.holeSide) return i;
			continue;
		}
		double u = x == 0 ? b.x : t.W - b.x;
		if ((u + v < 2.5 * k && std::abs(u - v) < 6 * k && u < C && v < C) || hyp(u + offset, v + offset) < hole) return i;
	}
	return -1;
}

int Sim::nearestPocket(const Ball &b) const {
	int best = 0; double d = std::numeric_limits<double>::infinity();
	for (int i = 0; i < 6; i++) { double q = hyp(b.x - table.pockets[i].x, b.y - table.pockets[i].y); if (q < d) { d = q; best = i; } }
	return best;
}

int Sim::escapedPocket(const Ball &b) const {
	double m = 4 * table.R;
	if (b.x > -m && b.x < table.W + m && b.y > -m && b.y < table.H + m) return -1;
	return nearestPocket(b);
}

double Sim::jawIntoHole(const Ball &b) const {
	Vec2 best = table.pockets[0]; double bd = std::numeric_limits<double>::infinity();
	for (auto &q : table.pockets) { double d = hyp(b.x - q.x, b.y - q.y); if (d < bd) { bd = d; best = q; } }
	double tx = best.x - b.x, ty = best.y - b.y, v = hyp(b.vx, b.vy);
	return v < 1e-9 || bd < 1e-9 ? 1 : (b.vx * tx + b.vy * ty) / (v * bd);
}

bool Sim::rebound(Ball &b, Event &impact) const {
	const double R = table.R, W = table.W, H = table.H;
	if (b.x >= R && b.x <= W - R && b.y >= R && b.y <= H - R) return false;
	bool any = false;
	const auto &cu = table.cushions;
	for (size_t i = 0; i < cu.size(); i += 4) {
		double ax = cu[i], ay = cu[i + 1], bx = cu[i + 2], by = cu[i + 3];
		double ex = bx - ax, ey = by - ay, u = clampd(((b.x - ax) * ex + (b.y - ay) * ey) / (ex * ex + ey * ey), 0, 1);
		double dx = b.x - (ax + u * ex), dy = b.y - (ay + u * ey), d = hyp(dx, dy);
		if (d >= R) continue;
		double nx, ny;
		if (d < .00001) { double L = hyp(ex, ey); if (L == 0) L = 1; nx = -ey / L; ny = ex / L; if (nx * (W / 2 - b.x) + ny * (H / 2 - b.y) < 0) { nx = -nx; ny = -ny; } }
		else { nx = dx / d; ny = dy / d; }
		double vn = b.vx * nx + b.vy * ny;
		b.x += nx * (R - d); b.y += ny * (R - d);
		if (vn >= 0) continue;
		double speed = -vn; bool jaw = ax != bx && ay != by;
		impact.type = EV_RAIL; impact.x = b.x - nx * R; impact.y = b.y - ny * R; impact.nx = nx; impact.ny = ny; impact.speed = speed; impact.jaw = jaw;
		any = true;
		double restitution = jaw ? .08 + .52 * std::max(clampd((.7 - jawIntoHole(b)) / .7, 0, 1), .8 * clampd((speed - 60) / 200, 0, 1)) : clampd(.9 - .16 * speed / 500, .72, .9);
		double tx = -ny, ty = nx, vt = b.vx * tx + b.vy * ty, slip = vt + b.side;
		double maxJ = .14 * (1 + restitution) * speed, J = std::min(maxJ, std::abs(slip) / 3.5) * sgn(slip);
		b.vx += (1 + restitution) * speed * nx - J * tx; b.vy += (1 + restitution) * speed * ny - J * ty;
		b.side = b.side - 2.5 * J;
		double ut = b.ux * tx + b.uy * ty, vnAfter = b.vx * nx + b.vy * ny, unAfter = .3 * vnAfter;
		b.ux = unAfter * nx + ut * tx; b.uy = unAfter * ny + ut * ty;
	}
	return any;
}

static void spinQuat(double *q, double wx, double wy, double wz, double dt) {
	double a = q[0], b = q[1], c = q[2], d = q[3], h = .5 * dt;
	double na = a + h * (-wx * b - wy * c - wz * d), nb = b + h * (wx * a + wy * d - wz * c), nc = c + h * (wy * a + wz * b - wx * d), nd = d + h * (wz * a + wx * c - wy * b);
	double n = std::sqrt(na * na + nb * nb + nc * nc + nd * nd); if (n == 0) n = 1;
	q[0] = na / n; q[1] = nb / n; q[2] = nc / n; q[3] = nd / n;
}

static inline double ballFriction(double v) { return .35 * (.00995 + .108 * std::exp(-1.088 * v / 100)); }

bool Sim::packed(const Ball &c, const Ball &b) const {
	if (c.id == 0 || b.id == 0) return false;
	double lim = 2 * table.R + .15;
	for (const Ball &o : *cur) {
		if (&o == &c || &o == &b || !o.active) continue;
		if (std::abs(o.x - b.x) < lim && std::abs(o.y - b.y) < lim && hyp(o.x - b.x, o.y - b.y) < lim) return true;
	}
	return false;
}

void Sim::collide(Ball &c, Ball &b, double nx, double ny, double rel, std::vector<Event> &events, double t) const {
	double Jn = (1 + (packed(c, b) ? PACKED_E : BALL_E)) / 2 * rel;
	c.vx -= Jn * nx; c.vy -= Jn * ny; b.vx += Jn * nx; b.vy += Jn * ny;
	double tx = ny, ty = -nx, vrel = (c.vx - b.vx) * tx + (c.vy - b.vy) * ty + c.side + b.side;
	if (std::abs(vrel) > 1e-6) {
		double s = sgn(vrel), J = std::min(ballFriction(std::abs(vrel)) * Jn, std::abs(vrel) / 7);
		b.vx += s * J * tx; b.vy += s * J * ty; c.vx -= s * J * tx; c.vy -= s * J * ty;
		c.side = c.side - 2.5 * s * J; b.side = b.side - 2.5 * s * J;
	}
	Event e; e.type = EV_CONTACT; e.t = t; e.ball = c.id; e.ball2 = b.id; e.speed = rel; e.x = c.x + nx * table.R; e.y = c.y + ny * table.R;
	e.p1[0] = c.x; e.p1[1] = c.y; e.p2[0] = b.x; e.p2[1] = b.y; e.v1[0] = c.vx; e.v1[1] = c.vy; e.v2[0] = b.vx; e.v2[1] = b.vy;
	e.order = (int)events.size();
	events.push_back(e);
}

double Sim::grazed(double d, double pw, double ww, double h) const {
	if (pw <= 0 || ww < 1e-9) return 0;
	double R = table.R, disc = pw * pw - ww * (d * d - 4 * R * R);
	if (disc <= 0) return 0;
	double s = (pw + std::sqrt(disc)) / ww;
	return s <= h ? s : 0;
}

static inline bool settled(const Ball &b) { return !b.active || (hyp(b.vx, b.vy) < .1 && hyp(b.ux, b.uy) < .1); }

// The two stop rules of the live aim guide (app.mjs aimRefUntil, guide.mjs guideUntil).
bool Sim::untilCheck(Until &u, std::vector<Ball> &balls, const std::vector<Event> &events, double t) const {
	if (u.kind == Until::NONE) return false;
	// COACH quick tests (coach.mjs quickT / findKick): stop as soon as the answer is known.
	if (u.kind == Until::FIRST_HIT) {
		for (auto &e : events) if ((e.type == EV_CONTACT && (e.ball == 0 || e.ball2 == 0)) || e.type == EV_SCRATCH || (e.type == EV_POT && e.ball == 0)) return true;
		return false;
	}
	if (u.kind == Until::COACH_POT) {
		int far = 0; bool hitPot = false;
		for (auto &e : events) {
			if (e.type == EV_SCRATCH || (e.type == EV_POT && (e.ball == u.pot || e.ball == 0))) return true;
			if (e.type == EV_CONTACT && (e.ball == u.pot || e.ball2 == u.pot)) hitPot = true;
			if (e.type == EV_RAIL && e.ball == u.pot && !e.jaw) {
				double m = std::numeric_limits<double>::infinity();
				for (auto &q : table.pockets) m = std::min(m, hyp(q.x - e.x, q.y - e.y));
				if (m > 4 * table.R) far++;
			}
		}
		if (far > (u.bank ? 1 : 0)) return true;
		if (hitPot) for (auto &b : balls) if (b.id == u.pot) return b.active && hyp(b.vx, b.vy) < 4;
		return false;
	}
	Ball &w = balls[0];
	if (!u.started) { u.started = true; u.sx = w.x; u.sy = w.y; double v = hyp(w.vx, w.vy); if (v > 1e-9) { u.dx = w.vx / v; u.dy = w.vy / v; } else { u.dx = 1; u.dy = 0; } }
	const Event *c = nullptr;
	if (!u.hasHit) for (auto &e : events) if (e.type == EV_CONTACT && (e.ball == 0 || e.ball2 == 0)) { c = &e; break; }
	if (u.kind == Until::AIM_REF) {
		if (c) return true;
		if (!w.active || hyp(w.vx, w.vy) < .1) return true;
		return std::abs((w.x - u.sx) * u.dy - (w.y - u.sy) * u.dx) > 2.5;
	}
	double pad = 6 * table.R;
	if (!u.hasHit) {
		if (!c) {
			if (settled(w)) return true;
			return std::abs((w.x - u.sx) * u.dy - (w.y - u.sy) * u.dx) > 2.5;
		}
		int other = c->ball == 0 ? c->ball2 : c->ball;
		u.hitIndex = -1;
		for (size_t i = 0; i < balls.size(); i++) if (balls[i].id == other) { u.hitIndex = (int)i; break; }
		if (u.hitIndex < 0) return false;
		u.hasHit = true; u.o0x = balls[u.hitIndex].x; u.o0y = balls[u.hitIndex].y; u.w0x = w.x; u.w0y = w.y; u.tc = c->t;
	}
	Ball &hit = balls[u.hitIndex];
	auto done = [&](const Ball &b, double px, double py, double len) { return settled(b) || hyp(b.x - px, b.y - py) > len + pad; };
	auto bankDone = [&]() {
		if (!u.bank) return true;
		if (!hit.active) return t > (hit.potTime >= 0 ? hit.potTime : t) + .05;
		if (settled(hit)) return true;
		double r4 = std::numeric_limits<double>::infinity(), hb = std::numeric_limits<double>::infinity();
		int rails = 0;
		for (auto &e : events) if (e.type == EV_RAIL && !e.jaw && e.ball == hit.id && e.t > u.tc) { if (++rails == 4) { r4 = e.t; break; } }
		for (auto &e : events) if (e.type == EV_CONTACT && e.t > u.tc + .02 && (e.ball == hit.id || e.ball2 == hit.id)) { hb = e.t; break; }
		return t > std::min(r4, hb) + .15;
	};
	return done(hit, u.o0x, u.o0y, u.objLen) && done(w, u.w0x, u.w0y, u.whiteLen) && bankDone();
}

ShotResult Sim::simulate(const ShotInput &in, std::vector<Ball> balls) {
	table.setProfile(in.game);
	const double R = table.R;
	double angle = std::isfinite(in.angle) ? in.angle : 0, power = std::isfinite(in.power) ? clampd(in.power, 0, 100) : 0;
	double top = std::isfinite(in.top) ? in.top : 0, side = std::isfinite(in.side) ? in.side : 0;
	double a = angle * M_PI / 180, speed = powerToSpeed(power), offset = hyp(top, side), factor = offset > 2 ? 2 / offset : 1;
	top *= factor; side *= factor;
	double roll = speed * 2.5 * .85 / R, drawRoll = speed * 2.5 * .5 / R;
	double topEffect = sgn(top) * 2 * std::pow(std::min(2.0, std::abs(top)) / 2, .6);
	Ball &cb = balls[0];
	cb.vx = std::cos(a) * speed; cb.vy = std::sin(a) * speed; cb.ux = std::cos(a) * drawRoll * topEffect; cb.uy = std::sin(a) * drawRoll * topEffect;
	cb.side = roll * side; cb.active = true; cb.id = 0;
	for (size_t i = 1; i < balls.size(); i++) { Ball &b = balls[i]; b.vx = b.vy = b.ux = b.uy = b.side = 0; }
	for (Ball &b : balls) { b.potTime = -1; b.pocket = -1; b.jawN = 0; b.jawT = -1; }
	cur = &balls;
	ShotResult res;
	res.paths.resize(balls.size());
	std::vector<Event> &events = res.events;
	double distance = 0, dt = 1.0 / 240;
	if (speed > 0) { Event e; e.type = EV_CUE; e.t = 0; e.ball = 0; e.speed = speed; e.order = 0; events.push_back(e); }
	auto capture = [&](double t) {
		if (!in.record) return;
		res.frames.push_back({t, balls});
		for (size_t i = 0; i < balls.size(); i++) if (balls[i].active) res.paths[i].push_back({balls[i].x, balls[i].y});
	};
	capture(0);
	if (in.track) { res.tracks.resize(balls.size()); for (size_t i = 0; i < balls.size(); i++) res.tracks[i] = {0, balls[i].x, balls[i].y}; }
	Until until = in.until;
	double elapsed = 0; bool partial = false;
	const size_t nb = balls.size();
	const double twoR = 2 * R;
	struct Hit { int c, b; double s; int order; };
	std::vector<Hit> hits; hits.reserve(32);
	std::vector<char> collided(nb);
	for (int step = 1; step <= 7200; step++) {
		double vmax = 0;
		for (auto &b : balls) if (b.active) vmax = std::max(vmax, hyp(b.vx, b.vy));
		int subs = std::max(1, (int)std::ceil(vmax * dt / (R * .6)));
		double h = dt / subs;
		for (int sub = 1; sub <= subs; sub++) {
			elapsed = (step - 1) * dt + sub * h;
			for (size_t i = 0; i < nb; i++) {
				Ball &b = balls[i]; if (!b.active) continue;
				double slipX = b.vx - b.ux, slipY = b.vy - b.uy, slip = hyp(slipX, slipY);
				if (slip > .03) { double change = std::min(SLIDE_DECEL * h, slip / 3.5), dx = change * slipX / slip, dy = change * slipY / slip; b.vx -= dx; b.vy -= dy; b.ux += 2.5 * dx; b.uy += 2.5 * dy; }
				else { double v = hyp(b.vx, b.vy), scale = v > 0 ? std::max(0.0, 1 - ROLL_DECEL * h / v) : 0; b.vx *= scale; b.vy *= scale; b.ux = b.vx; b.uy = b.vy; }
				if (b.side != 0) { double s = std::abs(b.side), n = std::max(0.0, s - SPIN_DECEL * h - s * .25 * h); b.side = sgn(b.side) * (n < .05 ? 0 : n); }
				b.rollX += b.uy / R * h; b.rollY -= b.ux / R * h; b.twist += b.side / R * h;
				spinQuat(b.q, b.uy / R, -b.ux / R, -b.side / R, h);
				double dx = b.vx * h, dy = b.vy * h; b.x += dx; b.y += dy; if (i == 0) distance += hyp(dx, dy);
			}
			hits.clear();
			for (size_t i = 0; i < nb; i++) for (size_t j = i + 1; j < nb; j++) {
				Ball &c = balls[i], &b = balls[j]; if (!c.active || !b.active) continue;
				if (c.vx == 0 && c.vy == 0 && b.vx == 0 && b.vy == 0) continue;
				double wx = b.vx - c.vx, wy = b.vy - c.vy, reach = twoR + hyp(wx, wy) * h;
				double dx = b.x - c.x, dy = b.y - c.y; if (dx > reach || dx < -reach || dy > reach || dy < -reach) continue;
				double d = hyp(dx, dy); if (d <= 0) continue;
				double ww = wx * wx + wy * wy, pw = dx * wx + dy * wy;
				if (d < twoR) hits.push_back({(int)i, (int)j, pw < 0 && ww > 1e-9 ? clampd((pw + std::sqrt(std::max(0.0, pw * pw - ww * (d * d - 4 * R * R)))) / ww, 0, h) : grazed(d, pw, ww, h), (int)hits.size()});
				else { double s = grazed(d, pw, ww, h); if (s > 0) hits.push_back({(int)i, (int)j, s, (int)hits.size()}); }
			}
			std::stable_sort(hits.begin(), hits.end(), [](const Hit &p, const Hit &q) { return p.s > q.s; });
			std::fill(collided.begin(), collided.end(), 0);
			for (auto &ht : hits) {
				Ball &c = balls[ht.c], &b = balls[ht.b];
				double dx = b.x - c.x, dy = b.y - c.y, d = hyp(dx, dy); if (d <= 0) continue;
				double wx = b.vx - c.vx, wy = b.vy - c.vy, ww = wx * wx + wy * wy, pw = dx * wx + dy * wy;
				bool canRewind = !collided[ht.c] && !collided[ht.b];
				double graze = canRewind && (d >= twoR || pw > 0) ? grazed(d, pw, ww, h) : 0;
				if (d >= twoR && graze == 0) continue;
				if (canRewind && (graze != 0 || (pw < 0 && ww > 1e-9))) {
					double disc = pw * pw - ww * (d * d - 4 * R * R), s = graze != 0 ? graze : clampd((pw + std::sqrt(std::max(0.0, disc))) / ww, 0, h);
					c.x -= c.vx * s; c.y -= c.vy * s; b.x -= b.vx * s; b.y -= b.vy * s;
					dx = b.x - c.x; dy = b.y - c.y; d = hyp(dx, dy); if (d == 0) d = twoR;
					double nx = dx / d, ny = dy / d, rel = (c.vx - b.vx) * nx + (c.vy - b.vy) * ny;
					if (rel > 0) { collide(c, b, nx, ny, rel, events, elapsed - s); collided[ht.c] = collided[ht.b] = 1; }
					c.x += c.vx * s; c.y += c.vy * s; b.x += b.vx * s; b.y += b.vy * s;
					dx = b.x - c.x; dy = b.y - c.y; d = hyp(dx, dy);
				}
				if (d < twoR && d > 0) {
					double nx = dx / d, ny = dy / d, overlap = (twoR - d) / 2;
					c.x -= nx * overlap; c.y -= ny * overlap; b.x += nx * overlap; b.y += ny * overlap;
					double rel = (c.vx - b.vx) * nx + (c.vy - b.vy) * ny;
					if (rel > 0) { collide(c, b, nx, ny, rel, events, elapsed); collided[ht.c] = collided[ht.b] = 1; }
				}
			}
			for (size_t i = 0; i < nb; i++) {
				Ball &b = balls[i]; if (!b.active) continue;
				Event rail;
				if (rebound(b, rail)) {
					rail.ball = b.id; rail.t = elapsed; rail.bx = b.x; rail.by = b.y; rail.vx = b.vx; rail.vy = b.vy; rail.order = (int)events.size();
					events.push_back(rail);
					if (rail.jaw) { b.jawN = b.jawT >= 0 && elapsed - b.jawT < .3 ? b.jawN + 1 : 1; if (b.jawN == 1) b.jawT = elapsed; }
				}
				int pocket = capturedPocket(b);
				if (pocket == -1 && b.jawN >= 4) pocket = nearestPocket(b);
				if (pocket == -1) pocket = escapedPocket(b);
				if (pocket != -1) {
					b.active = false; b.potTime = elapsed; b.pocket = pocket;
					Event e; e.type = i == 0 ? EV_SCRATCH : EV_POT; e.ball = b.id; e.pocket = pocket; e.t = elapsed; e.speed = hyp(b.vx, b.vy); e.bx = b.x; e.by = b.y; e.order = (int)events.size();
					events.push_back(e);
				}
			}
			if (in.fine) capture(elapsed);
			if (in.track) for (size_t i = 0; i < nb; i++) {
				Ball &b = balls[i]; if (!b.active && b.potTime != elapsed) continue;
				auto &T = res.tracks[i]; size_t n = T.size();
				if (n >= 3 && T[n - 2] == b.x && T[n - 1] == b.y) continue;
				T.push_back(elapsed); T.push_back(b.x); T.push_back(b.y);
			}
		}
		if (!in.fine && step % 4 == 0) capture(elapsed);
		bool stopped = true;
		for (auto &b : balls) if (b.active && (hyp(b.vx, b.vy) >= .1 || hyp(b.ux, b.uy) >= .1)) { stopped = false; break; }
		if (stopped) { for (auto &b : balls) { b.vx = b.vy = b.ux = b.uy = 0; b.side = 0; } capture(elapsed); break; }
		if (untilCheck(until, balls, events, elapsed)) { partial = true; break; }
	}
	std::stable_sort(events.begin(), events.end(), [](const Event &p, const Event &q) { return p.t < q.t; });
	res.end = balls; res.distance = distance; res.duration = elapsed; res.partial = partial;
	cur = nullptr;
	return res;
}

} // namespace cuelab
