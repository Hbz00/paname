import Foundation
import simd

/// Target bones in source order. Pelvis shares the root, thighs hang from Spine and clavicles from Neck.
struct Body {
    let sex: String, names: [String], parent: [Int], t: [V], rest: [Q], leg: Float, ankle: Float, ball: Float
    var axes: StrideAxes {
        StrideAxes(parent:parent,other:Array(0...6)+Array(11...14)+Array(7...10)+Array(19...22)+Array(15...18),rest:rest.map(\.vector))
    }
    init(_ model: ScanPack.Mdl) throws {
        sex = String(model.name.prefix(1))
        var list = ["Bip01","Bip01 Pelvis","Bip01 Spine","Bip01 Spine1","Bip01 Spine2","Bip01 Neck","Bip01 Head"]
        for limb in [["Clavicle","UpperArm","Forearm","Hand"],["Thigh","Calf","Foot","Toe0"]] {
            for side in ["R","L"] { for b in limb { list.append("Bip01 "+side+" "+b) } }
        }
        names = list
        var pp = [String:V](), qq = [String:Q](), par = [Int](), offsets = [V]()
        for b in model.bones {
            let key = b.parent < 0 ? "" : model.bones[b.parent].name
            let r = qq[key] ?? I, v = V(b.t[0],b.t[1],b.t[2])
            pp[b.name] = (pp[key] ?? .zero)+r.act(v)
            qq[b.name] = simd_normalize(r*Q(ix:b.r[0],iy:b.r[1],iz:b.r[2],r:b.r[3]))
        }
        var basis = [Q]()
        for (i,name) in list.enumerated() {
            guard let b = model.bones.first(where: { $0.name == name }), let p = pp[name], let q = qq[name] else { throw Bad(name) }
            let k = b.parent < 0 ? -1 : list.firstIndex(of:model.bones[b.parent].name) ?? -2
            guard k >= -1, k < i else { throw Bad("unexpected parent of "+name) }
            par.append(k); offsets.append(V(b.t[0],b.t[1],b.t[2]))
            func along(_ next: String, _ axis: V) -> Q { Q(from:unit(pp[next]!-p),to:axis)*q }
            let side = i == 11 || i == 12 || i == 13 || i == 14 ? X : -X
            switch i {
            case 1...5: basis.append(along(list[i+1],Y))
            case 7...9,11...13: basis.append(along(list[i+1],side))
            case 10,14: basis.append(along(String(name.dropLast(4))+"Finger2",side))
            case 15,16,19,20: basis.append(along(list[i+1],-Y))
            case 17,18,21,22:
                let j = i == 17 || i == 21 ? i : i-1
                basis.append(Q(angle:-yaw(pp[list[j+1]]!-pp[list[j]]!),axis:Y)*q)
            default: basis.append(q)
            }
        }
        parent = par; t = offsets; rest = basis
        leg = simd_length(t[20])+simd_length(t[21]); ankle = pp[list[21]]!.y
        ball = simd_length(flat(pp[list[22]]!-pp[list[21]]!))
    }
    func world(_ root: V, _ local: ArraySlice<Q>) -> Pose {
        var p = [V](), q = [Q]()
        for i in parent.indices {
            let k = parent[i], r = k < 0 ? I : q[k]
            p.append(k < 0 ? root : p[k]+r.act(t[i]))
            q.append(simd_normalize(r*local[local.startIndex+i]))
        }
        return Pose(p:p,q:q)
    }
    /// Heel, ball and tip, using the same anatomical pivots as Motion.
    func sole(_ anklePos: V, _ foot: Q, _ toe: Q) -> [V] {
        let h = anklePos+foot.act(V(0,-ankle,-0.045)), b = anklePos+foot.act(V(0,-ankle,ball))
        return [h,b,b+toe.act(Z*0.072)]
    }
}

func hands(_ style: String) -> [StrideInfo.Hand] {
    switch style {
    case "HandsInPockets": return [.pocket,.pocket]
    case "ArmsFolded","ArmsBehindBack","Monk","Akimbo": return [.held,.held]
    case "OnPhoneLeft": return [.phone,.free]
    case "OnPhoneRight": return [.free,.phone]
    case "WalkingStickLeft": return [.stick,.free]
    case "WalkingStickRight": return [.free,.stick]
    default: return [.free,.free]
    }
}

/// Distribute four chest channels across three spine segments, leaving the whole twist at the shoulders.
func mapped(_ q: [Q]) -> [Q] {
    var r = q
    r[1] = q[0]; r[2] = simd_slerp(q[1],q[2],0.25); r[3] = simd_slerp(q[2],q[3],0.55); r[4] = q[4]
    return r
}

struct Shoe { var p: V, q: Q, toe: Q, support: Float = 0 }
struct Fit {
    let body: Body, recording: Recording, style: String, scale: Float
    var root = [V](), rot = [Q]()
    init(_ b: Body, _ take: Take, _ r: Recording, _ s: String, smoothSeam: Bool) {
        body = b; recording = r; style = s; scale = b.leg/take.leg
        let n = r.cut.count, flags = hands(s)
        let shoes = [foot(0),foot(1)]
        var drop = [Float](), ideal = [Float](), aim = [[V](),[V]()]
        for i in 0...n {
            let pose = r.poses[i], q = mapped(pose.q)
            var p = pose.p[0]*scale
            p.y += b.ankle-0.114*scale
            var lower: Float = -1, wanted: Float = 0, sum: Float = 0.12
            for (k,j) in legs.enumerated() {
                let hip = p+(q[1]*b.rest[1]).act(b.t[2])+(q[2]*b.rest[2]).act(b.t[j])
                let shoe = shoes[k][i], v = hip-shoe.p, reach = b.leg*0.999
                let l = min(reach,simd_distance(pose.p[j],pose.p[j+2])*scale)
                func down(_ d: Float) -> Float { v.y-sqrt(max(0,d*d-simd_length_squared(flat(v)))) }
                let weight = shoe.support/(1+60*(reach-l))
                wanted += weight*down(l); sum += weight
                lower = max(lower,down(reach)-0.18*(1-shoe.support))
            }
            root.append(p); drop.append(lower); ideal.append(min(0.05,max(-0.035,wanted/sum)))
        }
        // A smooth upper envelope of required lowering avoids a snap at full extension.
        for i in 0...n {
            var d: Float = -1, avg: Float = 0
            for j in -4...4 {
                let h = r.cut.loop ? (i+j+n)%n : min(max(i+j,0),n)
                d = max(d,drop[h]-0.002*Float(j*j))
                avg += ideal[h]*Float(5-abs(j))/25
            }
            root[i].y -= max(d,avg)+log1p(exp(-abs(d-avg)*240))/240
            let pose = r.poses[i], q = mapped(pose.q)
            for (k,j) in legs.enumerated() {
                let h = root[i]+(q[1]*b.rest[1]).act(b.t[2])+(q[2]*b.rest[2]).act(b.t[j])
                let shoe = shoes[k][i], v = shoe.p-h
                let l = simd_distance(pose.p[j],pose.p[j+2])*scale
                let short = max(0,simd_length(v)-l)
                aim[k].append(v-unit(v)*short*(1-smooth(shoe.support)))
            }
        }
        // Filter flexion in angle space. Millimetres of tracking noise can otherwise snap a straight knee.
        var distance = [[Float](),[Float]()]
        for k in 0...1 {
            let u = simd_length(b.t[legs[k]+1]), v = simd_length(b.t[legs[k]+2])
            let angle = aim[k].map { acos(min(0.997,max(-1,(simd_length_squared($0)-u*u-v*v)/(2*u*v)))) }
            for i in 0...n {
                var a: Float = 0
                for j in -3...3 {
                    let h = r.cut.loop ? (i+j+n)%n : min(max(i+j,0),n)
                    a += angle[h]*[20,15,6,1][abs(j)]/64
                }
                let d = min(simd_length(aim[k][i]),b.leg*0.9995)
                let t = sqrt(max(0,u*u+v*v+2*u*v*cos(a)))
                let slack: Float = 0.0015+0.02*(1-shoes[k][i].support)
                let clearance = b.sole(shoes[k][i].p,shoes[k][i].q,shoes[k][i].toe).map(\.y).min()!
                distance[k].append(max(d-slack,min(t,d+min(slack,max(0,clearance)+0.0025))))
            }
        }
        for i in 0...n {
            let pose = r.poses[i], q = mapped(pose.q)
            var g = zip(q,b.rest).map { $0*$1 }, p = [root[i]]
            for j in 1..<parents.count { let a = b.parent[j]; p.append(p[a]+g[a].act(b.t[j])) }
            /// Rotate each segment by its swing correction, keeping the measured axial rotation.
            func solve(_ j: Int, _ target: V, _ pole: V) {
                let u = simd_length(b.t[j+1]), v = simd_length(b.t[j+2]), line = target-p[j], axis = unit(line,-Y)
                let l = max(abs(u-v)+0.001,min(simd_length(line),(u+v)*0.9995))
                let x = (u*u-v*v+l*l)/(2*l), y = sqrt(max(0,u*u-x*x))
                let normal = unit(pole-axis*simd_dot(pole,axis),unit(simd_cross(axis,X),Y))
                let first = axis*x+normal*y, second = axis*l-first
                g[j] = Q(from:unit(g[j].act(b.t[j+1])),to:unit(first))*g[j]
                g[j+1] = Q(from:unit(g[j+1].act(b.t[j+2])),to:unit(second))*g[j+1]
            }
            for (k,j) in legs.enumerated() {
                let shoe = shoes[k][i]
                let target = p[j]+unit(aim[k][i],-Y)*distance[k][i]
                solve(j,target,pose.q[j].act(Z))
                g[j+2] = shoe.q*b.rest[j+2]; g[j+3] = shoe.toe*b.rest[j+3]
            }
            // The taller chest and shorter arms need some reach from the collarbone.
            // Swing it towards the wrist only as far as needed for a soft elbow.
            var targets = [V](repeating:.zero,count:2)
            for (k,j) in arms.enumerated() where flags[k] != .free {
                let ref = flags[k] == .phone ? 6 : (s == "ArmsFolded" ? 4 : 0)
                targets[k] = p[ref]+(pose.p[j+3]-pose.p[ref])*scale
                let line = targets[k]-p[j], l = max(0.001,simd_length(line)), axis = unit(line)
                let u = simd_length(b.t[j+1]), v = (simd_length(b.t[j+2])+simd_length(b.t[j+3]))*0.991
                let dir = unit(p[j+1]-p[j]), want = (u*u+l*l-v*v)/(2*u*l)
                let diff = acos(min(1,max(-1,simd_dot(axis,dir))))-acos(min(1,max(-1,want)))
                let reach = Q(angle:min(0.68,max(0,diff)),axis:unit(simd_cross(dir,axis)))
                g[j] = reach*g[j]; p[j+1] = p[j]+g[j].act(b.t[j+1])
            }
            // A clasp moves as a pair even at the limit of one arm's reach.
            if ["ArmsBehindBack","Monk","ArmsFolded"].contains(s) {
                for _ in 0..<3 {
                    for (k,j) in arms.enumerated() {
                        let v = targets[k]-p[j+1], l = (simd_length(b.t[j+2])+simd_length(b.t[j+3]))*0.996
                        let d = unit(v)*max(0,simd_length(v)-l)
                        targets[0] -= d; targets[1] -= d
                    }
                }
            }
            for (k,j) in arms.enumerated() where flags[k] != .free {
                let u = pose.p[j+2]-pose.p[j+1], axis = unit(pose.p[j+3]-pose.p[j+1])
                solve(j+1,targets[k],u-axis*simd_dot(u,axis))
            }
            for j in parents.indices {
                let a = b.parent[j]
                rot.append(simd_normalize(a < 0 ? g[j] : g[a].inverse*g[j]))
            }
        }
        // Split the standing-height difference between the two ground planes.
        let yScale = b.t[0].y/(b.sex == "f" ? 0.9194 : 0.8952)
        for i in root.indices { root[i].y -= max(0,root[i].y*(yScale-1)*0.22) }
        /// Ease the heel and the two keys spanning the source join against the same bone elsewhere.
        if r.cut.loop {
            let count = b.names.count, travel = flat(root[n]-root[0])
            root[n] = root[0]+travel
            let joins = r.cut.joins
            for j in 0..<count {
                func at(_ i: Int) -> Int { (i+n)%n*count+j }
                func change(_ i: Int) -> Float {
                    let a = rot[at(i-1)], m = rot[at(i)], z = rot[at(i+1)]
                    return angle(m*a.inverse,z*m.inverse)/rad
                }
                rot[n*count+j] = rot[j]
                if !joins.contains(where:{ change($0) > 1.4 }) { continue }
                var limit: Float = 1.4
                for i in 1..<n where !r.cut.closing(i) { limit = max(limit,change(i)-0.08) }
                for _ in 0...6 {
                    for i in joins {
                        let jump = change(i), target: Float = smoothSeam && i == 0 ? 1.38 : limit
                        if jump <= target { continue }
                        let mid = simd_slerp(rot[at(i-1)],rot[at(i+1)],0.5)
                        rot[at(i)] = simd_slerp(rot[at(i)],mid,1-target/jump)
                    }
                }
                rot[n*count+j] = rot[j]
            }
        }
    }

    /// One fixed footprint per stance. Rock about the heel on landing, then the ball on departure.
    func foot(_ side: Int) -> [Shoe] {
        let c = recording.cut, n = c.count, j = legs[side]+2, b = body
        let travel = flat(recording.poses[n].p[0]-recording.poses[0].p[0])*scale
        let raw = recording.poses.map { f -> Shoe in
            var a = f.p[j]*scale; a.y += b.ankle-0.114*scale
            return Shoe(p:a,q:f.q[j],toe:f.q[j+1])
        }
        var out = raw, weight = [Float](repeating:0,count:n+1)
        for plant in c.feet[side] {
            let mid = (plant.a+plant.b)/2, m = raw[c.loop ? mid%n : mid]
            let yawQ = Q(angle:yaw(m.q.act(Z)),axis:Y)
            let pivot = flat(m.p)+(c.loop && mid >= n ? travel : .zero)
            for i in (plant.a-5)...(plant.b+5) {
                if !c.loop && !(0...n).contains(i) { continue }
                let k = c.loop ? (i+n)%n : i
                let w = smooth(1-Float(max(0,plant.a-i,i-plant.b))/6)
                if w <= weight[k] { continue }
                let shift = !c.loop ? V.zero : (i < 0 ? -travel : (i >= n ? travel : .zero))
                let f = raw[k], pitch = asin(max(-1,min(1,-f.q.act(Z).y)))
                let tilt = pitch*smooth((abs(pitch)-0.03)/0.25)
                let q = yawQ*Q(angle:tilt,axis:X), toe = tilt > 0 ? yawQ : q
                let v = V(0,-b.ankle,tilt > 0 ? b.ball : -0.045)
                let at = pivot-shift+Y*b.ankle+yawQ.act(v)-q.act(v)
                out[k] = Shoe(p:mix(f.p,at,w),q:simd_slerp(f.q,q,w),toe:simd_slerp(f.toe,toe,w),support:w*w*w)
                weight[k] = w
            }
        }
        for k in 0...n {
            let f = out[k], low = b.sole(f.p,f.q,f.toe).map(\.y).min()!
            out[k].p.y += max(0,0.023*(1-weight[k])-low)
        }
        if c.loop { out[n] = out[0]; out[n].p += travel }
        return out
    }
}
