extends RefCounted
class_name AnomalyDetector
## Anomaly detector using Exponentially Weighted Moving Average (EWMA).

const ALPHA := 0.05
const K_SIGMA := 1.5
const MIN_MARGIN := {"cpu": 12.0, "ram": 8.0}
const MIN_RECENT_SAMPLES := 10
const ACCEPT_HEADROOM := 1.0
const ACCEPT_DECAY := 0.05
const ACCEPT_RESET_EPSILON := 0.1
const INIT_VAR := 25.0
const METRICS := ["cpu", "ram"]

var _state: Dictionary = {}


func _init() -> void:
	for m in METRICS:
		_state[m] = {"mean": -1.0, "var": INIT_VAR, "accepted": -1.0}


func evaluate(recent: Array) -> Dictionary:
	var result := {"state": "learning", "metrics": {}}
	if recent.size() < MIN_RECENT_SAMPLES:
		return result

	var any_bad := false
	for m in METRICS:
		var st: Dictionary = _state[m]
		var cur := _average_metric(recent, m)

		if float(st["mean"]) < 0.0:
			st["mean"] = cur
			result["metrics"][m] = {
				"current": cur,
				"baseline": cur,
				"threshold": cur + MIN_MARGIN[m],
				"suspicious": false,
			}
			continue

		var mean: float = float(st["mean"])
		var std := sqrt(maxf(float(st["var"]), 0.0))
		var threshold := mean + maxf(K_SIGMA * std, MIN_MARGIN[m])
		var acc: float = float(st["accepted"])
		if acc >= 0.0:
			threshold = maxf(threshold, acc + ACCEPT_HEADROOM)

		var bad := cur > threshold
		any_bad = any_bad or bad
		if not bad:
			_update_metric(m, cur)

		result["metrics"][m] = {
			"current": cur,
			"baseline": mean,
			"threshold": threshold,
			"suspicious": bad,
		}

	result["state"] = "suspicious" if any_bad else "ok"
	return result


func accept(status: Dictionary) -> void:
	if status.get("state") != "suspicious":
		return
	var metrics_dict: Dictionary = status.get("metrics", {})
	for m in METRICS:
		var info: Dictionary = metrics_dict.get(m, {})
		if bool(info.get("suspicious", false)):
			var st: Dictionary = _state[m]
			var current := float(info["current"])
			st["accepted"] = maxf(float(st["accepted"]), current)
			st["mean"] = current


func _average_metric(samples: Array, metric: String) -> float:
	var total := 0.0
	for s in samples:
		total += float(s[metric])
	return total / float(samples.size())


func _update_metric(m: String, val: float) -> void:
	var st: Dictionary = _state[m]
	var mean: float = float(st["mean"])
	var variance: float = maxf(float(st["var"]), 0.0)
	var diff := val - mean
	var new_mean := mean + ALPHA * diff
	st["mean"] = new_mean
	st["var"] = (1.0 - ALPHA) * (variance + ALPHA * diff * diff)

	var acc: float = float(st["accepted"])
	if acc >= 0.0:
		var decayed := lerpf(acc, new_mean, ACCEPT_DECAY)
		if absf(decayed - new_mean) <= ACCEPT_RESET_EPSILON:
			st["accepted"] = -1.0
		else:
			st["accepted"] = decayed
