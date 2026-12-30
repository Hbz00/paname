"""Add per-trial probes to a build copy of FallCheck. Leave the reference checks intact."""
from pathlib import Path

source = Path("Sources/FallCheck.swift").read_text()

def after(line, code):
    global source
    assert source.count(line) == 1, line
    source = source.replace(line, line + "\n" + code)


after("if final || phase == 2 { audit.load(b, limbs, hit, final, Pose.rising - left, supine) }", """
                    if final { Rest.record(id, b, skin, floor, supine) }
                    if phase == 2 && !supine {
                        let k = b.surface?.supportingKnee ?? 1
                        if b.bed.on == limbs.legs[1].calf && hit.gaps[9 + k] > 0.015 { print("bad knee", id, tick) }
                        if audit.handMiss > priorHands { print("bad hand", id, tick) }
                        priorHands = audit.handMiss
                    }""")
after("var seated = false", "                var priorHands = audit.handMiss")
after("let d = deep[i]", """
                    if d > (i % stride == parts.count ? 0.02 : limits[i / stride]) { print("bad depth", id, i, frames[i], d) }""")
after("cpu.sort()", """
        var bins = [Int](repeating: 0, count: 5001)
        for x in cpu { bins[min(5000, Int(x * 1000))] += 1 }
        print("usec", bins.map { String($0) }.joined(separator: " "))""")
Path(".out/lay/FallCheck.swift").write_text(source + "\n" + Path("tools/laycheck/Rest.swift").read_text())
