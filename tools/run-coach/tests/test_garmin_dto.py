"""Tests for Garmin pace.zone workout DTO serialization."""

from __future__ import annotations

from run_coach.garmin_dto import workout_to_garmin_dto
from run_coach.models import PaceBand, RepeatBlockSpec, WorkoutSpec, WorkoutStepSpec


def test_workout_to_garmin_dto_pace_zone_and_repeat() -> None:
    easy = PaceBand("easy_ef", fast_ms=2.800, slow_ms=2.528)
    sub_t = PaceBand("sub_t_short", fast_ms=3.383, slow_ms=3.267)
    spec = WorkoutSpec(
        name="[SC] Sub-T 3x4m",
        description="3x4m w/ 60s rest",
        category="sub_t_short",
        estimated_minutes=30,
        steps=(
            WorkoutStepSpec("warmup", 600, easy, "Easy warmup"),
            RepeatBlockSpec(
                iterations=3,
                steps=(
                    WorkoutStepSpec("interval", 240, sub_t, "Sub-T rep"),
                    WorkoutStepSpec("recovery", 60, None, "Easy float"),
                ),
            ),
            WorkoutStepSpec("cooldown", 300, None, "Easy cooldown"),
        ),
    )

    dto = workout_to_garmin_dto(spec)
    assert dto["workoutName"] == "[SC] Sub-T 3x4m"
    assert dto["sportType"] == {"sportTypeId": 1, "sportTypeKey": "running"}

    steps = dto["workoutSegments"][0]["workoutSteps"]
    assert len(steps) == 3

    warmup = steps[0]
    assert warmup["type"] == "ExecutableStepDTO"
    assert warmup["stepOrder"] == 1
    assert warmup["targetType"] == {"workoutTargetTypeId": 6, "workoutTargetTypeKey": "pace.zone"}
    assert warmup["targetValueOne"] == 2.8
    assert warmup["targetValueTwo"] == 2.528
    assert warmup["targetValueOne"] > warmup["targetValueTwo"]

    repeat = steps[1]
    assert repeat["type"] == "RepeatGroupDTO"
    assert repeat["stepOrder"] == 2
    assert repeat["stepType"] == {"stepTypeId": 6, "stepTypeKey": "repeat"}
    assert repeat["numberOfIterations"] == 3
    assert repeat["smartRepeat"] is False

    child_interval, child_recovery = repeat["workoutSteps"]
    assert child_interval["stepOrder"] == 1
    assert child_interval["targetType"]["workoutTargetTypeId"] == 6
    assert child_interval["targetValueOne"] > child_interval["targetValueTwo"]
    assert child_recovery["stepOrder"] == 2
    assert child_recovery["targetType"] == {
        "workoutTargetTypeId": 1,
        "workoutTargetTypeKey": "no.target",
    }

    cooldown = steps[2]
    assert cooldown["stepOrder"] == 3
    assert cooldown["stepType"] == {"stepTypeId": 2, "stepTypeKey": "cooldown"}
    assert cooldown["targetType"]["workoutTargetTypeId"] == 1
