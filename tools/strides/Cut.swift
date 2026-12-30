import Foundation
import simd

struct Plant { var a: Int, b: Int }
struct Cut {
    var kind: String, a: Int, b: Int, feet: [[Plant]]
    var cost: Float = 0, width = 14, phase = 0, arc = Arc(), bias: Float = 0, roll: Float = 0, turn: Float?, foot: StrideInfo.Side?
    var loop: Bool { !["start","stop","turn"].contains(kind) }
    var idle: Bool { kind == "idle" }
    var count: Int { b-a }
    /// Playback starts at the heel. The overlap may be elsewhere in the loop.
    var joins: [Int] { phase == 0 ? [0,count-1] : (phase == count-1 ? [0,1] : [0,count-phase-1,count-phase]) }
    func closing(_ i: Int) -> Bool {
        let k = (i+phase)%count
        return loop && (k < width || k >= count-width)
    }
}

/// Signed heading swept by the hip path and the bank of the feet-to-head line, in degrees.
struct Arc {
    var length: Float = 0, bend: Float = 0, lean: Float = 0, sway: Float = 0
    var curvature: Float { abs(bend)*rad/max(0.001,length) }
    var straight: Bool { curvature <= 1/12 && abs(bend) <= 8 && sway < 0.09 }
    var repairable: Bool { abs(bend) <= 8 && sway < 0.09 }
}

/// Average opposite phases to cancel pelvic sway. Fit the circle through three sections of the path.
func arc(_ f: ArraySlice<Pose>, _ scale: Float, _ steps: Int) -> Arc {
    let a = f.startIndex, n = f.count-1, b = a+n
    let chord = flat(f[b].p[0]-f[a].p[0]), forward = unit(chord), side = simd_cross(Y,forward)
    let half = steps == 0 ? 0 : Int((Float(n)/Float(2*steps)).rounded())
    let w = (n-half)/5
    func centre(_ i: Int) -> V {
        var p = V.zero
        for k in i...i+w { p += f[k].p[0]+f[k+half].p[0] }
        return flat(p)/Float(2*w+2)
    }
    let l = centre(a), m = centre(a+(n-half-w)/2), r = centre(b-half-w)
    let u = unit(m-l), v = unit(r-m), d = simd_length(chord)
    let curve = 2*simd_cross(u,v).y/max(0.001,simd_distance(l,r))
    var lean: Float = 0, sway: Float = 0
    for i in a..<b {
        let p = f[i].p, h = p[6]-(p[17]+p[21])*0.5
        lean += atan2(simd_dot(h,side),h.y)
        if i+half <= b {
            let t = (p[0]+f[i+half].p[0])*0.5-f[a].p[0]
            let x = simd_dot(t,side), z = simd_dot(t,forward)
            sway = max(sway,abs(x-0.5*curve*z*(z-d)))
        }
    }
    let bend = min(simd_dot(u,forward),simd_dot(v,forward)) < 0.75 ? 180 : curve*d/rad
    return Arc(length:d*scale,bend:bend,lean:lean/(Float(n)*rad),sway:sway*scale)
}

/// Unwrapped pelvis yaw, positive towards the actor's left.
func facing(_ f: ArraySlice<Pose>, _ rest: Q = I) -> Float {
    var last = yaw((f.first!.q[0]*rest.inverse).act(Z)), sum: Float = 0
    for p in f {
        let a = yaw((p.q[0]*rest.inverse).act(Z))
        sum += atan2(sin(a-last),cos(a-last)); last = a
    }
    return sum/rad
}

struct PathFrames {
    var f: [Pose], plants = [[Plant]]()
    let scale: Float
    init(_ take: Take, _ kind: String, _ offset: Int = 0) {
        f = stride(from:offset,to:take.frames.count,by:2).map { take.frames[$0] }; scale = 0.90/take.leg
        let end = f.count-1, run = kind.hasSuffix("run")
        for j in legs {
            let heel = f.map { $0.p[j+2]+$0.q[j+2].act(V(0,-0.11,-0.04)) }, toe = f.map { $0.p[j+3] }
            var spans = [Plant]()
            for i in 0...end {
                let l = max(0,i-1), h = min(end,i+1), rate = 30/Float(h-l)
                let v = min(simd_distance(heel[l],heel[h]),simd_distance(toe[l],toe[h]))*rate
                if v > (run ? 0.95 : 0.52) || min(heel[i].y,toe[i].y-0.012) > 0.055 { continue }
                if let s = spans.last, i-s.b <= 3 { spans[spans.count-1].b = i }
                else { spans.append(Plant(a:i,b:i)) }
            }
            plants.append(spans.filter { $0.b-$0.a >= (run ? 2 : 4) })
        }
    }

    func cut(_ kind: String, _ a: Int, _ b: Int) -> Cut {
        var feet = [[Plant]]()
        for p in plants {
            let steps = p.filter { ($0.b >= a) && $0.a < b }.map {
                Plant(a:max($0.a-a,0),b:min(b,$0.b)-a)
            }
            feet.append(steps)
        }
        return Cut(kind:kind,a:a,b:b,feet:feet)
    }

    /// Match the actual axes throughout the overlap, including wrists and gaze.
    func mismatch(_ c: Cut) -> Float {
        let q = Q(angle:-c.arc.bend*rad,axis:Y)
        var worst: Float = 0, sum: Float = 0
        for i in 0..<(2*c.width) {
            let r = i%2 == 0 ? i/2 : -(i+1)/2
            let a = f[max(0,c.a+r)], b = f[min(f.count-1,c.b+r)]
            let weight = smooth(0.5-abs(Float(r)+0.5)/Float(2*c.width))
            for j in parents.indices {
                let u = a.q[j], v = q*b.q[j]
                if j < 15 {
                    let axis = j < 6 ? Y : (j == 6 ? Z : X)
                    let d = simd_distance(u.act(axis),v.act(axis))*weight/rad
                    if d > 8.05 { return .infinity }
                    worst = max(worst,d)
                }
                if r == 0 { sum += angle(u,v)/rad }
            }
        }
        return worst+sum/80
    }

    /// Keep both feet where they stood. A shuffle needs its own contact or a shorter idle.
    func idle() -> Cut? {
        var best: Cut?, score = Float.infinity
        for l in plants[0] {
            for r in plants[1] {
                let lo = max(l.a,r.a), hi = min(l.b,r.b)
                guard hi-lo >= 90 else { continue }
                for a in stride(from:lo,through:hi-90,by:2) {
                    for b in stride(from:min(hi,a+300),through:a+90,by:-2) {
                        let cost = Float(max(0,240-b+a))*0.08+simd_distance(f[a].p[0],f[b].p[0])*30
                        if cost >= score { continue }
                        let c = cut("idle",a,b), s = cost+mismatch(c)
                        if s < score && (a...b).allSatisfy({ i in
                            legs.allSatisfy { simd_length(flat(f[i].p[$0+2]-f[a].p[$0+2]))*scale < 0.055 }
                        }) { best = c; score = s }
                    }
                }
            }
        }
        return best
    }

    /// Measure complete alternating strides before removing any turn. Keep the fastest good join.
    func loops(_ kind: String, _ key: String, _ bias: inout Float, _ grid: Int) -> [Cut] {
        let run = kind.hasSuffix("run"), l = plants[0], r = plants[1]
        let events = (l.map { ($0,0) }+r.map { ($0,1) }).sorted { $0.0.a < $1.0.a }
        var banks = [Float]()
        if grid == 0 && kind == "walk" && key.hasSuffix("_FW") {
            for i in l.indices where i+2 < l.count {
                let m = arc(f[l[i].a...l[i+2].a],scale,2)
                if m.straight { banks.append(m.lean) }
            }
            if banks.count >= 3 {
                let median = banks.sorted()[banks.count/2]
                if abs(median) > 3 && banks.filter({ abs($0-median) < 2 }).count*3 >= banks.count*2 { bias = median }
            }
        }
        var matches = [Cut](), fastest: Float = 0, longest = 0, strides = 0, upright = 0
        for i in events.indices where i > 0 {
            for k in 2...8 where i+2*k < events.count {
                let end = i+2*k, first = events[i].0.a, last = events[end].0.a
                if last-first > 330 { break }
                guard (i..<end).allSatisfy({ events[$0].1 != events[$0+1].1 }) else { break }
                let before = events[i-1].0.a, tail = events[end-1].0.a
                if first <= before || last <= tail || last-first < 24 { continue }
                // Close anywhere in the gait, then play from the first left heel.
                for a in max(first-45,before+1)...first {
                    let dt = Float(first-a)/Float(first-before)
                    let predicted = last-Int((dt*Float(last-tail)).rounded())
                    for b in (predicted-2)...(predicted+2) where b > tail && b <= last {
                        let n = b-a
                        if n < 24 || n > 305 { continue }
                        let m = arc(f[a...b],scale,k), bank = m.lean-bias, speed = m.length*30/Float(n)
                        if key.contains("_TR") {
                            let dir = unit(flat(f[b].p[0]-f[a].p[0]))
                            if [a,(a+b)/2,b].contains(where: { simd_dot(dir,unit(flat(f[$0].q[0].act(Z)))) < 0.8 }) { continue }
                            let flight = f[a..<b].filter { min($0.p[17].y,$0.p[21].y) > 0.16 }.count
                            if run {
                                if flight*12 < n || n > 32*k { continue }
                            } else {
                                // Both shoes must meet the floor between successive steps.
                                if flight > 0 || !(i..<end).allSatisfy({ events[$0].0.b >= events[$0+1].0.a }) { continue }
                            }
                            let mid = (a+b)/2, u = simd_length(flat(f[mid].p[0]-f[a].p[0]))
                            let v = simd_length(flat(f[b].p[0]-f[mid].p[0]))
                            if min(u,v) < max(u,v)*0.72 { continue }
                        }
                        let straight = m.straight && abs(bank) <= 3
                        if straight {
                            longest = max(longest,n); strides = max(strides,k); upright += 1
                        }
                        if !m.repairable || abs(bank) > 8 { continue }
                        fastest = max(fastest,speed)
                        if !(run ? (1...6) : (0.35...2.2)).contains(speed) { continue }
                        let cost = straight ? -speed*100 : 100+abs(m.bend)+abs(bank)
                        var c = Cut(kind:kind,a:a,b:b,feet:[[],[]],arc:m,bias:bias,roll:straight ? 0 : bank)
                        var error = Float.infinity
                        for w in [8,5,3,2] where w <= n/4 {
                            c.width = w; error = mismatch(c)
                            if error.isFinite { break }
                        }
                        if !error.isFinite { continue }
                        let s = cost+error*0.10+Float(abs(b-predicted))*0.1+Float(8-c.width)*0.25
                        let heel = events[i+(events[i].1 == 0 ? 0 : 1)].0.a
                        c.phase = heel-a
                        for j in i..<end {
                            let (p,side) = events[j]
                            let t = (p.a-heel+n)%n
                            var toe = p.b
                            if toe > b, j >= 2*k, events[j-2*k].1 == side {
                                toe = max(p.a,events[j-2*k].0.b+n)
                            }
                            c.feet[side].append(Plant(a:t,b:t+toe-p.a))
                        }
                        c.feet[1].sort { $0.a < $1.a }
                        guard c.feet[1][0].a > 0, (0...1).allSatisfy({ side in
                            let foot = c.feet[side]
                            return foot.indices.allSatisfy { t in
                                let next = t+1 == k ? n+foot[0].a : foot[t+1].a
                                return foot[t].b-foot[t].a >= 2 && next-foot[t].b >= 5
                            }
                        }) else { continue }
                        if run && speed < 2 { c.kind = kind.replacingOccurrences(of:"run",with:"jog") }
                        c.cost = s; matches.append(c)
                    }
                }
            }
        }
        print(String(format:"straight %@ %@ grid %d, %d windows, longest %.2fs, up to %d strides, fastest path %.3fm/s",key,kind,grid,upright,Float(longest)/30,strides,fastest))
        if matches.isEmpty {
            let reason = fastest == 0 ? "no path within 8 degrees" : fastest < (run ? 1 : 0.35) ? "too slow" : "no matching ends at street speed"
            print("skip",key,kind,reason)
        }
        return matches
    }

    /// Walk forward out of double support, or rewind an arrival to the same test.
    func transitions(_ bias: Float, _ style: String, turns: Bool) -> [Cut] {
        var result = [Cut]()
        guard f.count > 54 else { return [] }
        func speed(_ a: Int,_ b: Int) -> Float { simd_length(flat(f[b].p[0]-f[a].p[0]))*scale*30/Float(abs(b-a)) }
        // A look back or an evasive shoulder turn must actually occur in this cut.
        func distinct(_ a: Int, _ b: Int) -> Bool {
            if style != "Followed" && style != "CrowdAvoidance" && style != "Proud" { return true }
            let p = f[a...b]
            if style == "Proud" {
                let swing = p.map { simd_dot($0.p[14]-$0.p[10],$0.q[0].act(Z)) }
                return swing.max()!-swing.min()! > 0.38
            }
            return p.contains { pose in
                let head = unit(flat(pose.q[6].act(Z))), hips = unit(flat(pose.q[0].act(Z)))
                if style == "Followed" { return simd_dot(head,hips) < 0.55 }
                let chest = unit(flat(pose.q[4].act(Z)))
                return simd_dot(chest,hips) < 0.90 || simd_distance(pose.p[10],pose.p[14]) < 0.33
            }
        }
        for sign in [1,-1] {
            var win: Cut?, score = Float.infinity
            for l in plants[0] {
                for r in plants[1] {
                    let lo = max(l.a,r.a), hi = min(l.b,r.b)
                    guard hi-lo >= 3 else { continue }
                    for i in lo...hi {
                        if i < 1 || i+1 >= f.count || !(lo...hi).contains(i+3*sign) || speed(i,i+3*sign) > 0.21 || speed(i-sign,i+sign) > 0.20 { continue }
                        for n in 30...65 {
                            let j = i+n*sign, a = min(i,j), b = max(i,j)
                            if a < 0 || b >= f.count { break }
                            let rest = speed(i,i+6*sign), v = speed(j-12*sign,j)
                            if rest > 0.26 || v < 0.45 || v < rest*3 || speed(a,b) < 0.3 { continue }
                            let dir = unit(flat(f[b].p[0]-f[a].p[0]))
                            if abs(facing(f[a...b])) > 32 || [i,j,(i+j)/2].contains(where:{ simd_dot(dir,unit(flat(f[$0].q[0].act(Z)))) < 0.82 }) { continue }
                            let m = arc(f[a...b],scale,0), bank = m.lean-bias
                            if !m.repairable || abs(bank) > 8 { continue }
                            let straight = m.straight && abs(bank) <= 3
                            let cost = (straight ? -v : 20+abs(m.bend)+abs(bank))+rest*2
                            if cost >= score || !distinct(a,b) { continue }
                            var c = cut(sign > 0 ? "start" : "stop",a,b)
                            guard c.feet.allSatisfy({ !$0.isEmpty }) else { continue }
                            let lead = sign > 0 ? l.b-r.b : r.a-l.a
                            if lead == 0 || min(abs(i-(sign > 0 ? l.b : l.a)),abs(i-(sign > 0 ? r.b : r.a))) >= n-8 { continue }
                            c.foot = lead < 0 ? .left : .right
                            c.cost = cost; c.arc = m; c.bias = bias; c.roll = straight ? 0 : bank
                            score = cost; win = c
                        }
                    }
                }
            }
            if let c = win { result.append(c) }
        }
        if !turns { return result }
        var turn: Cut?, score = Float.infinity
        for a in 0..<(f.count-48) {
            let b = a+48, d = facing(f[a...b])
            if !(90...205).contains(abs(d)) { continue }
            let u = facing(f[a...a+8]), v = facing(f[b-8...b])
            let cost = abs(180-abs(d))+abs(u)+abs(v)+speed(a,b)*10
            if cost >= score || !distinct(a,b) { continue }
            var c = cut("turn",a,b)
            guard c.feet.allSatisfy({ !$0.isEmpty }), c.feet.flatMap({$0}).count >= 3 else { continue }
            c.turn = d; c.cost = cost; score = cost; turn = c
        }
        if let c = turn { result.append(c) }
        return result
    }
}

struct Recording {
    var poses: [Pose], original: [Pose], cut: Cut
    /// Undo one constant turn and roll around the ground line before fitting either shoe.
    init(_ track: PathFrames, _ c: Cut) {
        cut = c
        let a = c.a, b = c.b, n = c.count, moving = c.loop && !c.idle, f = track.f
        let y = yaw(c.idle ? f[a].q[0].act(Z) : flat(f[b].p[0]-f[a].p[0]))
        let distance = simd_length(flat(f[b].p[0]-f[a].p[0]))
        let align = Q(angle:-y,axis:Y), roll = Q(angle:c.roll*rad,axis:Z)
        func at(_ i: Int) -> Pose {
            let s = f[i], h = align.act(flat(s.p[0]-f[a].p[0]))
            let t = h.z/max(0.001,distance)
            let q = roll*Q(angle:c.arc.bend*rad*(0.5-t),axis:Y)*align
            let sag = 0.5*c.arc.bend*rad*h.z*(t-1)
            let root = roll.act(h-X*sag+Y*s.p[0].y)+X*(sin(c.roll*rad)*(f[b].p[0].y-f[a].p[0].y)*t)
            return Pose(p:s.p.map { root+q.act($0-s.p[0]) },q:s.q.map { q*$0 })
        }
        let travel = c.idle ? V.zero : Z*distance
        var out = [Pose](), raw = [Pose]()
        for i in 0...n {
            var p = at(a+i)
            raw.append(p)
            if c.loop {
                let r = i <= n/2 ? i : i-n, width = c.width
                if r >= -width && r < width {
                    let l = at(max(a+r,0)), h = at(min(b+r,f.count-1))
                    let u = smooth(0.5+(Float(r)+0.5)/Float(2*width))
                    let offset = i <= n/2 ? V.zero : travel
                    for k in parents.indices {
                        p.p[k] = mix(h.p[k]-travel,l.p[k],u)+offset
                        p.q[k] = simd_slerp(h.q[k],l.q[k],u)
                    }
                }
            }
            out.append(p)
        }
        if c.loop {
            func shifted(_ p: [Pose]) -> [Pose] {
                (0...n).map { i in
                    let t = i+c.phase
                    if t < n { return p[t] }
                    let s = p[t-n]
                    return Pose(p:s.p.map { $0+travel },q:s.q)
                }
            }
            raw = shifted(raw); out = shifted(out)
        }
        // Clip.even removes this component on load. Do it before pinning the feet.
        if moving && travel.z > 0.5*Float(n)/30 {
            var x: Float = 0, y: Float = 0
            for i in 0..<n {
                let t = Float(i)/Float(n), d = (out[i].p[0].z-travel.z*t)*2/Float(n)
                x += d*cos(2*Float.pi*t); y += d*sin(2*Float.pi*t)
            }
            for i in 0...n {
                let t = 2*Float.pi*Float(i)/Float(n), d = x*cos(t)+y*sin(t)
                for k in parents.indices { out[i].p[k].z -= d }
            }
        }
        poses = out; original = raw
    }
}
