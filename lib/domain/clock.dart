/// Abstraction over current UTC time for deterministic testing.
abstract interface class Clock {
  DateTime nowUtc();
}

/// Default [Clock] backed by [DateTime.now].
class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}
