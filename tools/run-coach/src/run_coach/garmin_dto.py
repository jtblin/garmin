"""Convert domain WorkoutSpec models into verified Garmin Connect workout DTOs."""

from __future__ import annotations

from typing import Any

from run_coach.models import RepeatBlockSpec, WorkoutSpec, WorkoutStepSpec

_STEP_TYPES: dict[str, tuple[int, str]] = {
    "warmup": (1, "warmup"),
    "cooldown": (2, "cooldown"),
    "interval": (3, "interval"),
    "recovery": (4, "recovery"),
    "rest": (5, "rest"),
}


def _step_to_dto(step: WorkoutStepSpec, step_order: int) -> dict[str, Any]:
    if step.step_type not in _STEP_TYPES:
        raise ValueError(f"Unsupported step_type: {step.step_type!r}")
    type_id, type_key = _STEP_TYPES[step.step_type]

    dto: dict[str, Any] = {
        "type": "ExecutableStepDTO",
        "stepOrder": step_order,
        "stepType": {"stepTypeId": type_id, "stepTypeKey": type_key},
        "endCondition": {"conditionTypeId": 2, "conditionTypeKey": "time"},
        "endConditionValue": float(step.duration_sec),
    }
    if step.description:
        dto["description"] = step.description

    if step.pace_band is None:
        dto["targetType"] = {"workoutTargetTypeId": 1, "workoutTargetTypeKey": "no.target"}
    else:
        dto["targetType"] = {"workoutTargetTypeId": 6, "workoutTargetTypeKey": "pace.zone"}
        dto["targetValueOne"] = round(step.pace_band.fast_ms, 3)
        dto["targetValueTwo"] = round(step.pace_band.slow_ms, 3)

    return dto


def workout_to_garmin_dto(spec: WorkoutSpec) -> dict[str, Any]:
    """Serialize a WorkoutSpec into Garmin Connect's structured workout JSON payload."""
    workout_steps: list[dict[str, Any]] = []
    for order, item in enumerate(spec.steps, start=1):
        if isinstance(item, WorkoutStepSpec):
            workout_steps.append(_step_to_dto(item, order))
        elif isinstance(item, RepeatBlockSpec):
            child_dtos = [
                _step_to_dto(child, child_order)
                for child_order, child in enumerate(item.steps, start=1)
            ]
            workout_steps.append(
                {
                    "type": "RepeatGroupDTO",
                    "stepOrder": order,
                    "stepType": {"stepTypeId": 6, "stepTypeKey": "repeat"},
                    "numberOfIterations": item.iterations,
                    "smartRepeat": False,
                    "workoutSteps": child_dtos,
                }
            )
        else:
            raise TypeError(f"Unsupported workout step item: {type(item)!r}")

    return {
        "workoutName": spec.name,
        "description": spec.description,
        "sportType": {"sportTypeId": 1, "sportTypeKey": "running"},
        "workoutSegments": [
            {
                "segmentOrder": 1,
                "sportType": {"sportTypeId": 1, "sportTypeKey": "running"},
                "workoutSteps": workout_steps,
            }
        ],
    }
