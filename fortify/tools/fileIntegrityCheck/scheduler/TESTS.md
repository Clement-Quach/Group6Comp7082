# Scheduler tests

44 tests in two files. Run from this folder:

```powershell
python -m pytest -v        # or: python -m unittest -v
```

The tests never touch the real `user://` folder, the real Godot, or the real schedule. They use temp folders and fake runners.

| File | Tests | Module under test |
|---|---|---|
| `test_schedule_logic.py` | 17 | `schedule_logic.py` (when a check is due) |
| `test_integrity_scheduler.py` | 27 | `integrity_scheduler.py`, `godot_locator.py`, `user_dir.py`, `doctor.py` |

---

## `test_schedule_logic.py`: the schedule rules

**Target:** `schedule_logic.py`. Reads the schedule JSON and decides whether a check is due, without running anything.

| Class | Tests | What it checks |
|---|---|---|
| `ParseTests` | `test_all_and_lists` | `"all"` and explicit lists of months/days parse correctly |
| | `test_unknown_keys_ignored` | Extra keys in the JSON do not break loading |
| | `test_bad_values` | Bad time (`25:99`), unknown month or day raise `ConfigError` |
| `LatestDueTests` | `test_before_and_after_time_same_day` | Latest scheduled moment is today before/after the set time |
| | `test_non_matching_day_goes_back` | If today is not a selected day, goes back to the previous selected day |
| | `test_month_filter_crosses_year` | The month filter works across a year boundary (Dec → Jan) |
| | `test_midnight_boundary` | A schedule at 00:00 is handled correctly |
| `DueRunTests` | `test_fires_once_when_time_reached` | Runs when the scheduled time is reached |
| | `test_no_repeat_after_run` | Does not run again right after it already ran |
| | `test_next_scheduled_day_fires_again` | Runs again on the next scheduled day |
| | `test_many_missed_runs_collapse_to_one` | PC off for many days gives one catch-up run, not many |
| | `test_missed_weekend_only_catches_up_once` | Same catch-up rule with a weekday-only schedule |
| | `test_missed_but_nothing_due_in_between` | No run if no scheduled time passed during downtime |
| | `test_disabled` | A disabled schedule never runs |
| | `test_no_history_means_no_run` | No last-run record means no run |
| | `test_started_after_scheduled_time_does_not_fire_stale_run` | Starting after today's time does not fire a stale run |
| `FileTests` | `test_load_schedule_and_state` | Reading the schedule file and saving/loading the last-run state |

---

## `test_integrity_scheduler.py`: the monitor and its helpers

| Class | Target | Tests and what they check |
|---|---|---|
| `MonitorTests` | `Monitor.poll()` loop in `integrity_scheduler.py` | `test_first_start_seeds_and_does_not_run`: first ever start only begins tracking. `test_runs_once_at_scheduled_time`: runs once, not twice in the same minute. `test_catch_up_after_downtime_runs_once`: catches up once after downtime. `test_failed_run_not_retried_every_poll`: a failed run waits for the next scheduled time. `test_config_reload_and_errors`: an edited config is reloaded, an invalid one is survived. `test_missing_config_does_not_crash`: no config file means keep waiting. `test_disabled`: disabled means never runs |
| `CommandTests` | `build_command` / `run_godot` | `test_build_command`: the Godot command line (headless, project path, runner script, log path). `test_missing_exe_returns_none`: no usable Godot returns `None`, not a crash. `test_build_command_uses_resolved_exe`: the auto-detected exe is used |
| `GodotLocatorTests` | `godot_locator.py` (auto-detect Godot) | `test_configured_working_path_is_used`. `test_windows_broken_console_wrapper_falls_back_to_godot_exe`: the console wrapper missing its sibling exe is skipped. `test_windows_prefers_console_build_next_to_configured_editor`. `test_env_var_used_when_configured_missing`: `GODOT_PATH` fallback. `test_nothing_works_returns_none_with_reasons`: nothing found returns `None` plus the reasons |
| `UserDirTests` | `user_dir.py` (where `user://` is) | `test_windows_default_folder`: `%APPDATA%\Godot\app_userdata\<name>`. `test_custom_user_dir`: `use_custom_user_dir` in project.godot. `test_env_override_and_name_fallback`: `FORTIFY_USER_DIR` and a missing project name. `test_linux_layout`: Linux path (untested on a real machine) |
| `DoctorTests` | `doctor.py` (`--doctor`) | `test_missing_config_fails`. `test_valid_config_reports_next_run_and_no_godot_is_a_failure`. `test_invalid_config_fails` |
| `NextDueTests` | `schedule_logic.next_due` | `test_next_due`: the next scheduled run time shown by doctor |
| `IsRunningTests` | `--is-running` probe | `test_probe_reflects_lock`: exit 0 while a monitor holds the lock, 1 otherwise. Used by the Save button |
| `MigrationTests` | `migrate_legacy_config` | `test_copies_legacy_once`: old `scheduler/schedule.json` copied to `user://` once, never overwrites. `test_no_legacy_no_copy` |
| `LockTests` | `acquire_single_instance` | `test_second_instance_refused`: only one monitor can run |

---

## Not covered

- Real Godot runs (only a fake runner is used), and the Godot side (`scheduler_launcher.gd`, the dialog).
- The Windows Task Scheduler check in doctor and `install_task.ps1`.
- Log setup (`setup_logging`).
