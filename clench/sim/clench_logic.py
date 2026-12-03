"""Executable specification of the hub-side logic (fusion + command state machine).

The Swift version in ../core/Sources/ClenchCore is a line-for-line port of this.
This file exists because the cloud container used to write the project has no Swift
toolchain: these tests ran here, the Swift tests have not been compiled yet.
Run:  python3 clench_logic.py
"""
from dataclasses import dataclass
from typing import Optional

LEFT, RIGHT, BOTH = "left", "right", "both"


@dataclass(frozen=True)
class BandEvent:
    side: str      # LEFT or RIGHT
    count: int     # 1..3
    age_ms: int    # ms since the group's first clench began, at send time


@dataclass(frozen=True)
class Gesture:
    hand: str
    count: int


class GestureFusion:
    """Combines the two bands' events into left / right / both gestures."""

    def __init__(self, both_window=0.2, wait_window=0.25):
        self.both_window = both_window  # first clenches this close together = same moment
        self.wait_window = wait_window  # how long to wait for the other band before acting
        self.pending = {LEFT: None, RIGHT: None}  # side -> (event, received_time)

    @staticmethod
    def _onset(p):
        ev, rx = p
        return rx - ev.age_ms / 1000.0

    def ingest(self, ev: BandEvent, now: float):
        other_side = RIGHT if ev.side == LEFT else LEFT
        other = self.pending[other_side]
        if other is not None and abs(self._onset(other) - (now - ev.age_ms / 1000.0)) <= self.both_window:
            self.pending[other_side] = None
            if other[0].count == ev.count:
                return [Gesture(BOTH, ev.count)]
            return ["ambiguous"]  # both hands moved but the counts disagree: do nothing risky
        self.pending[ev.side] = (ev, now)
        return []

    def poll(self, now: float):
        out = []
        for side in (LEFT, RIGHT):
            p = self.pending[side]
            if p is not None and now - p[1] >= self.wait_window:
                out.append(Gesture(side, p[0].count))
                self.pending[side] = None
        return out


# ---- command mode state machine ----
OFF, COMMAND, PAUSED = "off", "command", "paused"

DEFAULT_MAP = {
    Gesture(LEFT, 1): "no", Gesture(LEFT, 2): "repeatThat", Gesture(LEFT, 3): "saveForLater",
    Gesture(RIGHT, 1): "goAhead", Gesture(RIGHT, 2): "takePicture", Gesture(RIGHT, 3): "tellMeMore",
    Gesture(BOTH, 3): "cancelAll",
}


class CommandStateMachine:
    def __init__(self, idle_timeout=30.0, confirm_window=10.0):
        self.mode = OFF
        self.idle_timeout = idle_timeout
        self.confirm_window = confirm_window
        self.map = dict(DEFAULT_MAP)
        self.last_activity = 0.0
        self.sensitive_pending = False   # the hub sets this when Claude proposes sending/buying
        self._confirm_armed_at: Optional[float] = None

    def handle(self, g: Gesture, now: float):
        if self.mode == OFF:
            if g == Gesture(BOTH, 2):
                self.mode, self.last_activity = COMMAND, now
                return [("setMode", COMMAND), ("earcon", "on")]
            return []  # outside command mode everything but the "on" gesture is ignored
        if self.mode == PAUSED:
            if g == Gesture(BOTH, 1):
                self.mode, self.last_activity = COMMAND, now
                return [("resumeAudio",), ("muteMic", False), ("setMode", COMMAND), ("earcon", "on")]
            if g == Gesture(BOTH, 2):
                self.mode = OFF
                return [("resumeAudio",), ("muteMic", False), ("setMode", OFF), ("earcon", "off")]
            return []
        # command mode
        self.last_activity = now
        if g == Gesture(BOTH, 2):
            self.mode = OFF
            return [("setMode", OFF), ("earcon", "off")]
        if g == Gesture(BOTH, 1):
            self.mode = PAUSED  # audio stops first, without waiting for the AI
            return [("pauseAudio",), ("muteMic", True), ("setMode", PAUSED), ("earcon", "paused")]
        cmd = self.map.get(g)
        if cmd is None:
            return []
        if cmd == "goAhead" and self.sensitive_pending:
            armed = self._confirm_armed_at
            if armed is None or now - armed > self.confirm_window:
                self._confirm_armed_at = now
                return [("earcon", "confirm"), ("askToConfirm",)]
            self._confirm_armed_at = None
            self.sensitive_pending = False
        if cmd == "cancelAll":
            self.sensitive_pending = False
            self._confirm_armed_at = None
        return [("run", cmd)]

    def tick(self, now: float):
        if self.mode == COMMAND and now - self.last_activity > self.idle_timeout:
            self.mode = OFF
            return [("setMode", OFF), ("earcon", "off")]
        return []


# ---------------- tests ----------------
def _fuse(events, run_to):
    """events: list of (BandEvent, receive_time). Returns [(time, output)]."""
    f, out, t = GestureFusion(), [], 0.0
    queue = sorted(events, key=lambda e: e[1])
    step = 0.01
    while t <= run_to:
        while queue and queue[0][1] <= t + 1e-9:
            ev, rx = queue.pop(0)
            for o in f.ingest(ev, rx):
                out.append((rx, o))
        for o in f.poll(t):
            out.append((t, o))
        t += step
    return out


def test_fusion():
    # single hand: acted on after wait_window
    out = _fuse([(BandEvent(LEFT, 2, 700), 10.0)], 11)
    assert [o for _, o in out] == [Gesture(LEFT, 2)], out
    assert abs(out[0][0] - 10.25) < 0.02
    # both hands, same moment, same count -> one "both" gesture, no latency penalty
    out = _fuse([(BandEvent(LEFT, 2, 700), 10.00), (BandEvent(RIGHT, 2, 740), 10.03)], 11)
    assert [o for _, o in out] == [Gesture(BOTH, 2)], out
    # both hands but the counts disagree -> ambiguous, nothing else
    out = _fuse([(BandEvent(LEFT, 2, 700), 10.00), (BandEvent(RIGHT, 1, 730), 10.03)], 11)
    assert [o for _, o in out] == ["ambiguous"], out
    # left then right, a second apart -> two separate single-hand gestures
    out = _fuse([(BandEvent(LEFT, 1, 500), 10.0), (BandEvent(RIGHT, 1, 500), 11.0)], 12)
    assert [o for _, o in out] == [Gesture(LEFT, 1), Gesture(RIGHT, 1)], out
    # simultaneous onset even though right arrives 150 ms after left (its group was longer)
    out = _fuse([(BandEvent(LEFT, 1, 500), 10.0), (BandEvent(RIGHT, 2, 650), 10.15)], 11)
    assert [o for _, o in out] == ["ambiguous"], out  # 1 vs 2 clenches at the same moment


def test_state_machine():
    m = CommandStateMachine()
    t = 100.0
    assert m.handle(Gesture(RIGHT, 1), t) == []                      # ignored while off
    assert m.handle(Gesture(BOTH, 1), t) == []
    assert m.handle(Gesture(BOTH, 2), t) == [("setMode", COMMAND), ("earcon", "on")]
    assert m.handle(Gesture(RIGHT, 1), t + 1) == [("run", "goAhead")]
    assert m.handle(Gesture(LEFT, 3), t + 2) == [("run", "saveForLater")]
    # pause: audio stops first, only unpause / mode-off accepted
    acts = m.handle(Gesture(BOTH, 1), t + 3)
    assert acts[0] == ("pauseAudio",) and m.mode == PAUSED
    assert m.handle(Gesture(RIGHT, 1), t + 4) == []
    assert m.handle(Gesture(BOTH, 3), t + 4) == []
    assert m.handle(Gesture(BOTH, 1), t + 5)[0] == ("resumeAudio",) and m.mode == COMMAND
    # idle timeout
    assert m.tick(t + 5 + 29) == []
    assert m.tick(t + 5 + 31) == [("setMode", OFF), ("earcon", "off")]
    # sensitive action needs a second go-ahead
    m.handle(Gesture(BOTH, 2), 200)
    m.sensitive_pending = True
    assert m.handle(Gesture(RIGHT, 1), 201) == [("earcon", "confirm"), ("askToConfirm",)]
    assert m.handle(Gesture(RIGHT, 1), 203) == [("run", "goAhead")]
    # confirmation expires
    m.sensitive_pending = True
    m.handle(Gesture(RIGHT, 1), 210)
    assert m.handle(Gesture(RIGHT, 1), 225) == [("earcon", "confirm"), ("askToConfirm",)]
    # cancel everything clears pending sensitive action
    assert m.handle(Gesture(BOTH, 3), 226) == [("run", "cancelAll")] and not m.sensitive_pending


if __name__ == "__main__":
    test_fusion()
    test_state_machine()
    print("clench_logic: all tests passed")
