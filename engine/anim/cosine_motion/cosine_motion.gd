extends RefCounted
## Interpolate positions using the owning animation's progress, without another clock.


static func weight(progress: float) -> float:
	return (1.0 - cos(PI * clampf(progress, 0.0, 1.0))) * 0.5


static func between(from: Vector2, to: Vector2, progress: float) -> Vector2:
	return from.lerp(to, weight(progress))
