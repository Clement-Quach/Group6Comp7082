extends RefCounted
class_name AnomalyDetector
## Detects resource anomalies using Exponentially Weighted Moving Average (EWMA).
##
## Tracks per-metric baselines and variance across a sliding window of recent
## samples, flagging values above a dynamic sigma/margin threshold while
## supporting user acceptance of elevated baselines that decay back over time.

# Smoothing factor for EWMA mean and variance updates on non-anomalous samples.
const ALPHA := 0.05
# Standard-deviation multiplier above the baseline mean for anomaly thresholds.
const K_SIGMA := 1.5
const MIN_MARGIN := {"cpu": 12.0, "ram": 8.0}
const MIN_RECENT_SAMPLES := 10
# Extra buffer added above an accepted spike so minor fluctuations re-trigger.
const ACCEPT_HEADROOM := 1.0
# Lerp factor pulling an accepted baseline back toward the EWMA mean each update.
const ACCEPT_DECAY := 0.05
# Distance threshold from the EWMA mean below which accepted state resets.
const ACCEPT_RESET_EPSILON := 0.1
const INIT_VAR := 25.0
const METRICS := ["cpu", "ram"]

var _state: Dictionary = {}


func _init() -> void:
	for m in METRICS:
		_state[m] = {"mean": -1.0, "var": INIT_VAR, "accepted": -1.0}


## Evaluates recent samples and classifies metric states as learning, ok, or suspicious.
##
## Returns `{"state": "learning", "metrics": {}}` when `recent` has fewer than
## `MIN_RECENT_SAMPLES` entries. Seeds baseline mean on first valid window;
## otherwise computes threshold from mean, `K_SIGMA * std`, `MIN_MARGIN`, and
## any accepted level plus `ACCEPT_HEADROOM`, updating EWMA state only for
## non-suspicious metrics.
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


## Accepts elevated values from a suspicious evaluation as the new baseline.
##
## Does nothing unless `status["state"] == "suspicious"`. For each metric marked
## `suspicious`, raises `accepted` to at least `current` and sets `mean` to
## `current`.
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


## Updates EWMA mean and variance for metric `m` and decays any accepted floor.
##
## Clears `accepted` (back to `-1.0`) once the decayed value is within
## `ACCEPT_RESET_EPSILON` of `new_mean`.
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
