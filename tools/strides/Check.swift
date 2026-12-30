import simd
import Foundation

/// Reconstruct FK from quantized local keys, including the contact that straddles the join.
func verify(_ fit: Fit, _ m: StrideInfo, _ frames: [Pose], _ q: [Q], _ library: Strides, log: Bool = true) -> Bool {
    let b = fit.body, r = fit.recording, c = r.cut, n = c.count, count = b.names.count
    let travel = flat(frames[n].p[0]-frames[0].p[0])
    // Rig.solve scales the root height from Clip.stands to this particular scan.
    let yScale = b.t[0].y/(b.sex == "f" ? 0.9194 : 0.8952)
    var fitted: Float = 0
    var slide: Float = 0, ground: Float = 0, seam: Float = 0, jerk: Float = 0, direction: Float = 0
    var closing: Float = 0, heelJump: Float = 0, excess: Float = 0
    var wrist: Float = 0, clasp: Float = 0, reflectedError: Float = 0, lift: Float = 0
    var knees = 0, elbows = 0, wrong = 0, timing: Float = 0, twice: Float = 0, worst = 0
    func sole(_ f: Pose,_ j: Int) -> [V] { b.sole(f.p[j],f.q[j]*b.rest[j].inverse,f.q[j+1]*b.rest[j+1].inverse) }
    // Half-frame FK with Rig's cubic rotation and linear root interpolation.
    func middle(_ i: Int) -> Pose {
        var keys = [Q]()
        let l = i == 0 && c.loop ? n-1 : max(0,i-1)
        let h = i+2 > n && c.loop ? 1 : min(n,i+2)
        for j in 0..<count {
            let a = q[i*count+j].vector
            func near(_ k: Int) -> SIMD4<Float> {
                let v = q[k*count+j].vector
                return simd_dot(a,v) < 0 ? -v : v
            }
            let d = 9*(a+near(i+1))-(near(l)+near(h))
            keys.append(Q(vector:simd_normalize(d)))
        }
        return b.world((frames[i].p[0]+frames[i+1].p[0])*0.5,keys[...])
    }
    let half = (0..<n).map(middle)
    for (k,j) in legs.enumerated() {
        let events = k == 0 ? m.left : m.right
        for (s,e) in events.enumerated() {
            let a = Int((e.heel*30).rounded()), h = Int((e.toe*30).rounded())
            var anchors = [V?](repeating:nil,count:3)
            for tick in (a*2)...(h*2) {
                let i = tick/2, index = i%n
                let p = tick%2 == 1 ? half[index] : frames[i>n ? i-n : i]
                let shoe = sole(p,j+2)
                let low = shoe.map(\.y).min()!
                ground = max(ground,abs(low))
                fitted = max(fitted,abs(low+p.p[0].y*(yScale-1)))
                for t in shoe.indices where abs(shoe[t].y) <= 0.004 {
                    let v = flat(shoe[t])+(tick>2*n ? travel : .zero)
                    if let p = anchors[t] { slide = max(slide,simd_distance(p,v)) } else { anchors[t] = v }
                }
            }
            if c.loop && !c.idle {
                let t = m.time(Float(s)+Float(k)*0.5)
                timing = max(timing,abs(e.heel-t)*30)
                // First ground crossing, to the nearest sample.
                var hit = a
                while hit > a-5 {
                    let f = frames[(hit-1+n)%n]
                    if sole(f,j+2).map(\.y).min()! > 0.001 { break }
                    hit -= 1
                }
                while hit < a+5 && sole(frames[(hit+n)%n],j+2).map(\.y).min()! > 0.003 { hit += 1 }
                timing = max(timing,Float(abs(a-hit)))
                let mirrored = m.time(Float(s)+Float(1-k)*0.5-(k == 0 ? 1 : 0),mirrored:true)
                timing = max(timing,abs(e.heel-mirrored)*30)
                var end = h
                while end < h+5 && sole(frames[(end+1)%n],j+2).map(\.y).min()! <= 0.001 { end += 1 }
                while end > h-5 && sole(frames[(end+n)%n],j+2).map(\.y).min()! > 0.003 { end -= 1 }
                lift = max(lift,Float(abs(end-h)))
            }
        }
    }
    for (i,f) in frames.enumerated() {
        let raw = r.original[i], ref = mapped(raw.q)
        for j in 0..<15 {
            if (7...9).contains(j) && m.hands[1] != .free || (11...13).contains(j) && m.hands[0] != .free { continue }
            let axis = j < 6 ? Y : (j == 6 ? Z : X)
            let v = (f.q[j]*b.rest[j].inverse).act(axis), w = ref[j].act(axis)
            let d = atan2(simd_length(simd_cross(v,w)),simd_dot(v,w))/rad
            if c.closing(i) { closing = max(closing,d) }
            else if d > direction { direction = d; worst = j }
        }
        for (k,j) in legs.enumerated() {
            ground = max(ground,-sole(f,j+2).map(\.y).min()!)
            if i < n { ground = max(ground,-sole(half[i],j+2).map(\.y).min()!) }
            let axis = unit(f.p[j+2]-f.p[j]), v = f.p[j+1]-f.p[j]
            if simd_dot(v-axis*simd_dot(axis,v),raw.q[j].act(Z)) < -0.001 { knees += 1 }
            let a = arms[k]+1
            if m.hands[k] != .free {
                let ref = m.hands[k] == .phone ? 6 : (m.style == "ArmsFolded" ? 4 : 0)
                let anchor = (raw.p[a+2]-raw.p[ref])*fit.scale
                wrist = max(wrist,simd_distance(f.p[a+2]-f.p[ref],anchor))
                if ["ArmsBehindBack","Monk","ArmsFolded"].contains(m.style) {
                    clasp = max(clasp,simd_distance(f.p[14]-f.p[10],(raw.p[14]-raw.p[10])*fit.scale))
                }
            }
            func bend(_ p: Pose) -> V {
                let l = unit(p.p[a+2]-p.p[a]), u = p.p[a+1]-p.p[a]
                return u-l*simd_dot(u,l)
            }
            if simd_dot(bend(f),bend(raw)) < -0.0002 { elbows += 1 }
        }
        if simd_dot(f.p[19]-f.p[15],raw.p[19]-raw.p[15]) <= 0 || simd_dot(f.p[12]-f.p[8],raw.p[12]-raw.p[8]) <= 0 { wrong += 1 }
    }
    if c.loop {
        for j in 0..<count {
            let a = q[j], z = q[n*count+j]
            seam = max(seam,angle(a,z)/rad)
            func jump(_ i: Int) -> Float {
                let l = q[(i+n-1)%n*count+j], m = q[i*count+j], r = q[(i+1)*count+j]
                return angle(m*l.inverse,r*m.inverse)/rad
            }
            let joins = c.joins, peak = joins.map(jump).max()!
            jerk = max(jerk,peak)
            heelJump = max(heelJump,jump(0))
            if peak >= 1.5 {
                var elsewhere: Float = 0
                for i in 1..<n where !c.closing(i) { elsewhere = max(elsewhere,jump(i)) }
                excess = max(excess,peak-elsewhere)
            }
        }
    }
    if let (reflected,roots) = library.samples(m.name,mirrored:true) {
        for (a,b) in zip(q,b.axes.reflected(reflected)) { twice = max(twice,angle(a,b)/rad) }
        let other = b.axes.other
        for i in frames.indices {
            let flipped = b.world(roots[i],reflected[(i*count)..<(i*count+count)])
            for j in 0..<count {
                let target = frames[i].p[other[j]]*V(-1,1,1)
                reflectedError = max(reflectedError,simd_distance(flipped.p[j],target))
            }
        }
    } else { wrong += 1 }
    let speedOK = c.kind.hasSuffix("walk") ? (0.35...2.2).contains(m.speed) : c.kind.hasSuffix("run") ? (2...6).contains(m.speed) : c.kind.hasSuffix("jog") ? (1...2.6).contains(m.speed) : true
    var passed = true
    if log { print(m.name) }
    func report(_ ok: Bool,_ label: String,_ value: Float) {
        if log { print(String(format:"  %@ %@ %.4f",ok ? "PASS" : "FAIL",label,value)) }; passed = passed && ok
    }
    report(slide <= 0.01,"stance slide cm",slide*100); report(ground <= 0.01,"ground cm",ground*100)
    report(fitted <= 0.01,"rig ground cm",fitted*100)
    if c.loop {
        report(seam <= 1.5,"seam degrees",seam)
        report(excess == 0,"velocity change deg/frame",jerk)
        if log { print(String(format:"  heel join %.4f excess over same bone outside overlap %.4f",heelJump,excess)) }
    }
    report(direction <= 4,"direction degrees "+b.names[worst],direction)
    if c.loop { report(closing <= 8,"closing direction degrees",closing) }
    if !c.idle && c.kind != "turn" {
        let m = arc(frames[...],0.90/b.leg,c.loop ? c.feet[0].count : 0)
        report(abs(m.lean-c.bias) <= 3,"mean lean degrees",m.lean)
        report(m.straight,"bend degrees",m.bend)
        if log { print(String(format:"  source bend %.2f lean %.2f roll %.2f bias %.2f curvature %.4f/m sway %.3fm",c.arc.bend,c.arc.lean,c.roll,c.bias,m.curvature,m.sway)) }
    }
    if c.kind == "turn" {
        let d = facing(frames[...],b.rest[0])
        report(abs(d) >= 89.99 && abs(d-(m.turnDegrees ?? 0)) < 0.05,"signed turn degrees",d)
    } else if c.idle {
        let drift = frames.map { simd_length(flat($0.p[0]-frames[0].p[0])) }.max()!
        report(drift < 0.30 && m.left.count == 1 && m.right.count == 1,"standing sway cm",drift*100)
    } else if !c.loop {
        let start = c.kind == "start", i = start ? 0 : n, d = start ? 1 : -1
        let rest = simd_length(flat(frames[i].p[0]-frames[i+d*3].p[0]))*9/b.leg
        let move = simd_length(flat(frames[n-i].p[0]-frames[n-i-d*12].p[0]))*2.25/b.leg
        let left = start ? m.left[0].toe < m.right[0].toe : m.left.last!.heel > m.right.last!.heel
        report(rest <= 0.21 && move >= 0.44 && m.foot == (left ? .left : .right),"pause m/s "+(m.foot?.rawValue ?? "?"),rest)
    }
    if m.hands.contains(where: { $0 != .free }) { report(wrist < 0.04,"wrist offset cm",wrist*100) }
    if ["ArmsBehindBack","Monk","ArmsFolded"].contains(m.style) { report(clasp < 0.02,"hand separation error cm",clasp*100) }
    report(knees == 0,"reversed knees",Float(knees)); report(elbows == 0,"reversed elbows",Float(elbows))
    report(wrong == 0,"wrong sides",Float(wrong)); report(twice < 0.01,"double mirror degrees",twice)
    report(reflectedError < 0.001,"reflected joints cm",reflectedError*100)
    if c.loop && !c.idle {
        report(timing <= 1,"heel error frames",timing); report(lift <= 1,"toe error frames",lift)
    }
    if log {
        func mean(_ metric: (Pose) -> Float) -> Float { frames.reduce(0) { $0+metric($1) }/Float(n+1) }
        func cm(_ i: Int, _ j: Int) -> Float { 100*mean { simd_distance($0.p[i],$0.p[j]) } }
        let ahead = mean { simd_dot(($0.p[10]+$0.p[14])*0.5-$0.p[0],($0.q[0]*b.rest[0].inverse).act(Z)) }
        print(String(format:"  wrist cm hips %.1f %.1f head %.1f %.1f apart %.1f forward %.1f",
                     cm(14,0),cm(10,0),cm(14,6),cm(10,6),cm(14,10),100*ahead))
    }
    report(speedOK,"speed m/s",m.speed)
    return passed
}
